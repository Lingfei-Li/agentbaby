use std::env;

use aws_lc_rs::rand::{SecureRandom, SystemRandom};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use hpke::{
    Deserializable, OpModeS, Serializable,
    aead::AesGcm256,
    kdf::HkdfSha256,
    kem::{Kem, X25519HkdfSha256},
    setup_sender,
};
use rand::rng;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::{
    Failure, Store, decode, opaque_user_id, response,
    store::protocol::{Document, Key, Receipt},
};

use super::{Request, feed, proof, push, scopes};

mod model;

pub(crate) const SUBMIT: &str = "POST /v1/memory/scopes/{scopeId}/generation-requests";
pub(crate) const STATUS: &str = "GET /v1/memory/scopes/{scopeId}/generation-requests/{jobId}";
pub(crate) const RESULTS: &str = "GET /v1/memory/scopes/{scopeId}/generation-results";
const INTENTS: &str = "GENERATION-INTENT";
const FEED: &str = "generation-results";
const LIFETIME_SECONDS: u64 = 24 * 60 * 60;
const LEASE_SECONDS: u64 = 20;
const MAX_ATTEMPTS: u64 = 3;
const DAILY_JOBS_PER_SCOPE: u64 = 20;

#[derive(Default, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
enum Action {
    #[default]
    Generate,
    Suppress,
}

#[derive(Clone, Copy, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
enum Fixture {
    BottleRecapV1,
    OvernightRoutineV1,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Submission {
    fixture: Fixture,
    #[serde(default)]
    action: Action,
    source_head: u64,
    scope_epoch: u64,
    consent_epoch: u64,
}

#[derive(Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
enum Status {
    Queued,
    Running,
    Published,
    Superseded,
    Failed,
}

#[derive(Serialize, Deserialize)]
struct Job {
    owner: String,
    origin_device: String,
    origin_key: String,
    fixture: Fixture,
    source_head: u64,
    epoch: u64,
    recipient_revision: u64,
    status: Status,
    attempt: u64,
    lease_until: u64,
    expires: u64,
}

#[derive(Serialize, Deserialize)]
struct Ticket {
    scope: String,
    expires: u64,
}

#[derive(Serialize, Deserialize)]
struct Publication {
    fixture: Fixture,
    job_id: String,
    sequence: u64,
    source_head: u64,
    epoch: u64,
    recipient_revision: u64,
    expires: u64,
    payloads: std::collections::BTreeMap<String, Cipher>,
}

#[derive(Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Cipher {
    enc: String,
    ciphertext: String,
}

fn enabled() -> bool {
    env::var("LIFECYCLE_GENERATION_ENABLED").as_deref() == Ok("1")
}

fn slot(scope: &str, key: impl Into<String>) -> Key {
    Key::new(format!("SCOPE#{scope}"), key)
}

fn publication_slot(sequence: u64) -> String {
    format!("GENERATED#{sequence:020}")
}

fn job_slot(scope: &str, job_id: &str) -> Key {
    slot(scope, format!("GENERATION#{job_id}"))
}

fn current(job: &Job, scope: &scopes::Scope, revision: u64) -> bool {
    job.source_head == scope.head
        && job.epoch == scope.epoch
        && job.recipient_revision == revision
        && !scope.rotation_required
}

pub(crate) async fn dispatch(
    store: &Store,
    request: &Request<'_>,
    scope_id: &str,
) -> Result<Value, Failure> {
    if !enabled() {
        return Err(Failure::NotFound);
    }
    let proof = request.proof()?;
    let state = scopes::access(store, request, scope_id, &proof, false).await?;
    let roster = scopes::recipients(store, &state.scope, state.scope.epoch).await?;
    if roster.rotation || !scopes::has_wrap(store, &state, state.scope.epoch).await? {
        return Err(Failure::RotationRequired);
    }
    store.reserve_proof(&proof, request.now).await?;
    match request.route {
        SUBMIT => submit(store, request, &proof, &state, &roster).await,
        STATUS => status(store, request, &state, roster.revision).await,
        RESULTS => results(store, request, &state, roster.revision).await,
        _ => Err(Failure::InvalidRequest),
    }
}

async fn submit(
    store: &Store,
    request: &Request<'_>,
    proof: &proof::Proof,
    state: &scopes::Access,
    roster: &scopes::Recipients,
) -> Result<Value, Failure> {
    request.no_query()?;
    let input: Submission = decode(request.json_body()?)?;
    if input.consent_epoch != 1 {
        return Err(Failure::InvalidRequest);
    }
    let scope = &state.scope_id;
    let hash = request.fingerprint()?;
    let mutation = request.mutation(scope, &hash)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&mutation).await? {
        return Ok(if receipt.status == 204 {
            no_content()
        } else {
            response(receipt.status, receipt.data)
        });
    }
    if input.action == Action::Suppress {
        return suppress(store, request, state, &mutation, input.fixture).await;
    }
    let suppression = input.fixture.suppression(scope);
    if store.protocol_get::<bool>(&suppression).await?.is_some() {
        return Err(Failure::StateConflict);
    }
    if input.source_head == 0
        || input.source_head != state.scope.head
        || input.scope_epoch != state.scope.epoch
    {
        return Err(Failure::StateConflict);
    }
    // The scope budget allows one bounded fixture job per committed feed head.
    let budget = slot(scope, format!("GENESIS#{:020}", input.source_head));
    if store.protocol_get::<bool>(&budget).await?.is_some() {
        return Err(Failure::StateConflict);
    }
    let day = request.now / LIFETIME_SECONDS;
    let quota = slot(scope, format!("GEN-DAY#{day}"));
    let prior_quota = store.protocol_get::<u64>(&quota).await?;
    let used = prior_quota.as_ref().map_or(0, |row| row.data);
    if used >= DAILY_JOBS_PER_SCOPE {
        return Err(Failure::StateConflict);
    }
    let mut random = [0; 32];
    SystemRandom::new()
        .fill(&mut random)
        .map_err(|_| Failure::Unavailable)?;
    let job_id = hex::encode(random);
    let expires = request.now + LIFETIME_SECONDS;
    let job = Job {
        owner: request.user.to_owned(),
        origin_device: proof.device.clone(),
        origin_key: proof.key.clone(),
        fixture: input.fixture,
        source_head: input.source_head,
        epoch: input.scope_epoch,
        recipient_revision: roster.revision,
        status: Status::Queued,
        attempt: 0,
        lease_until: 0,
        expires,
    };
    let ticket = Ticket {
        scope: scope.clone(),
        expires,
    };
    let receipt = Receipt {
        status: 202,
        data: json!({"jobId": job_id, "status": Status::Queued}),
    };
    let mut writes = scopes::access_checks(store, request, state, false)?;
    writes.extend(scopes::recipient_checks(store, request, state, roster)?);
    writes.extend([
        store.protocol_check(&suppression, None)?,
        store.protocol_write_expiring(&budget, None, &true, expires)?,
        store.protocol_write_expiring(
            &quota,
            prior_quota.map(|row| row.version),
            &(used + 1),
            (day + 2) * LIFETIME_SECONDS,
        )?,
        store.protocol_write_expiring(&job_slot(scope, &job_id), None, &job, expires)?,
        store.protocol_write_expiring(&Key::new(INTENTS, &job_id), None, &ticket, expires)?,
    ]);
    if store.protocol_commit(&mutation, &receipt, writes).await? {
        return Ok(response(receipt.status, receipt.data));
    }
    if let Some(replay) = store.protocol_replay_after_race::<Value>(&mutation).await? {
        return Ok(response(replay.status, replay.data));
    }
    Err(Failure::StateConflict)
}

async fn suppress(
    store: &Store,
    request: &Request<'_>,
    state: &scopes::Access,
    mutation: &crate::store::protocol::Mutation<'_>,
    fixture: Fixture,
) -> Result<Value, Failure> {
    if !state.manager {
        return Err(Failure::NotFound);
    }
    let slot = fixture.suppression(&state.scope_id);
    let previous = store.protocol_get::<bool>(&slot).await?;
    let mut writes = scopes::access_checks(store, request, state, false)?;
    if let Some(row) = previous {
        writes.push(store.protocol_check(&slot, Some(row.version))?);
    } else {
        writes.push(store.protocol_write(&slot, None, &true)?);
        if push::enabled() {
            writes.push(push::intent(
                store,
                &state.scope_id,
                "suppression",
                mutation.id,
                state.scope.epoch,
                request.now,
            )?);
        }
    }
    let receipt = Receipt {
        status: 204,
        data: Value::Null,
    };
    if store.protocol_commit(mutation, &receipt, writes).await?
        || store
            .protocol_replay_after_race::<Value>(mutation)
            .await?
            .is_some()
    {
        return Ok(no_content());
    }
    Err(Failure::StateConflict)
}

fn no_content() -> Value {
    json!({"statusCode": 204, "headers": {"cache-control": "no-store"}})
}

async fn status(
    store: &Store,
    request: &Request<'_>,
    state: &scopes::Access,
    revision: u64,
) -> Result<Value, Failure> {
    request.no_query()?;
    request.empty_body()?;
    let id = request.event["pathParameters"]["jobId"]
        .as_str()
        .filter(|id| opaque_user_id(id))
        .ok_or(Failure::InvalidRequest)?;
    let row = store
        .protocol_get::<Job>(&job_slot(&state.scope_id, id))
        .await?
        .filter(|row| row.data.owner == request.user && row.data.expires > request.now)
        .ok_or(Failure::NotFound)?;
    let suppressed = store
        .protocol_get::<bool>(&row.data.fixture.suppression(&state.scope_id))
        .await?
        .is_some();
    let status = if !suppressed && current(&row.data, &state.scope, revision) {
        row.data.status
    } else {
        Status::Superseded
    };
    Ok(response(200, json!({"jobId": id, "status": status})))
}

async fn results(
    store: &Store,
    request: &Request<'_>,
    state: &scopes::Access,
    revision: u64,
) -> Result<Value, Failure> {
    request.empty_body()?;
    let (limit, token) = result_page(request.event)?;
    let counter = slot(&state.scope_id, "GENERATION-HEAD");
    let head = store
        .protocol_get::<u64>(&counter)
        .await?
        .map_or(0, |row| row.data);
    let mut after = match token {
        Some(token) => feed::cursor_after(token, request, state, revision, head, Some(FEED))?,
        None => 0,
    };
    let (rows, mut more) = store
        .protocol_query::<Publication>(
            &counter.pk,
            "GENERATED#",
            Some(&publication_slot(after)),
            limit,
        )
        .await?;
    let suppressed = suppressed_fixtures(store, &state.scope_id).await?;
    let mut items = Vec::new();
    for (_, mut row) in rows {
        let result = &mut row.data;
        if result.sequence > head {
            more = true;
            break;
        }
        after = result.sequence;
        if !suppressed.contains(&result.fixture)
            && result.expires > request.now
            && result.source_head == state.scope.head
            && result.epoch == state.scope.epoch
            && result.recipient_revision == revision
            && let Some(payload) = result.payloads.remove(&state.caller_device)
        {
            items.push(json!({
                "jobId": result.job_id,
                "sequence": result.sequence,
                "sourceHead": result.source_head,
                "scopeEpoch": result.epoch,
                "envelope": payload,
            }));
        }
    }
    let proof = request.proof()?;
    let rechecked = scopes::access(store, request, &state.scope_id, &proof, false).await?;
    let roster = scopes::recipients(store, &rechecked.scope, rechecked.scope.epoch).await?;
    if rechecked.scope.head != state.scope.head
        || rechecked.scope.epoch != state.scope.epoch
        || roster.revision != revision
        || roster.rotation
    {
        return Err(Failure::ResyncRequired);
    }
    Ok(response(
        200,
        json!({
            "sourceHead": state.scope.head,
        "suppressedFixtures": suppressed,
            "scopeEpoch": state.scope.epoch,
            "items": items,
            "nextCursor": feed::signed_cursor(request, state, revision, after, Some(FEED))?,
            "hasMore": more,
        }),
    ))
}

async fn suppressed_fixtures(store: &Store, scope: &str) -> Result<Vec<Fixture>, Failure> {
    let mut suppressed = Vec::new();
    for fixture in [Fixture::BottleRecapV1, Fixture::OvernightRoutineV1] {
        if store
            .protocol_get::<bool>(&fixture.suppression(scope))
            .await?
            .is_some()
        {
            suppressed.push(fixture);
        }
    }
    Ok(suppressed)
}

fn result_page(event: &Value) -> Result<(i32, Option<&str>), Failure> {
    let mut limit = 20;
    let mut cursor = None;
    if let Some(query) = event["queryStringParameters"].as_object() {
        for (key, value) in query {
            let value = value.as_str().ok_or(Failure::InvalidRequest)?;
            match key.as_str() {
                "cursor" => cursor = Some(value),
                "limit" => {
                    limit = value
                        .parse()
                        .ok()
                        .filter(|n| (1..=50).contains(n))
                        .ok_or(Failure::InvalidRequest)?;
                }
                _ => return Err(Failure::InvalidRequest),
            }
        }
    } else if !event["queryStringParameters"].is_null() {
        return Err(Failure::InvalidRequest);
    }
    Ok((limit, cursor))
}

pub(crate) async fn work(
    store: &Store,
    client: &reqwest::Client,
    id: &str,
    now: u64,
) -> Result<bool, Failure> {
    if !enabled() {
        return Ok(false);
    }
    let Some(ticket) = store.protocol_get::<Ticket>(&Key::new(INTENTS, id)).await? else {
        return Ok(false);
    };
    if ticket.data.expires > now {
        run_job(store, client, &ticket.data.scope, id, now).await?;
    }
    Ok(true)
}

async fn run_job(
    store: &Store,
    client: &reqwest::Client,
    scope: &str,
    id: &str,
    now: u64,
) -> Result<(), Failure> {
    let job_key = job_slot(scope, id);
    let Some(mut row) = store.protocol_get::<Job>(&job_key).await? else {
        return Ok(());
    };
    if row.data.status == Status::Failed {
        return Err(Failure::Unavailable);
    }
    if !matches!(row.data.status, Status::Queued | Status::Running) || row.data.expires <= now {
        return Ok(());
    }
    if row.data.lease_until > now {
        return Err(Failure::StateConflict);
    }
    if row.data.attempt >= MAX_ATTEMPTS {
        finalize(store, &job_key, row, Status::Failed).await?;
        return Err(Failure::Unavailable);
    }
    if !super::allowed_actor(&row.data.owner, now).unwrap_or(false) {
        return finalize(store, &job_key, row, Status::Superseded).await;
    }
    row.data.status = Status::Running;
    row.data.attempt += 1;
    row.data.lease_until = now + LEASE_SECONDS;
    let lease =
        store.protocol_write_expiring(&job_key, Some(row.version), &row.data, row.data.expires)?;
    if !store.protocol_transact(vec![lease]).await? {
        return Err(Failure::StateConflict);
    }
    row.version += 1;
    let origin_proof = proof::Proof {
        key: row.data.origin_key.clone(),
        device: row.data.origin_device.clone(),
        thumbprint: String::new(),
        jti: String::new(),
        expires_at: 0,
    };
    let ignored_event = Value::Null;
    let context = Request {
        event: &ignored_event,
        user: &row.data.owner,
        route: "",
        origin: "",
        now,
    };
    let state = match scopes::access(store, &context, scope, &origin_proof, false).await {
        Ok(state) => state,
        Err(Failure::NotFound | Failure::InvalidProof) => {
            return finalize(store, &job_key, row, Status::Superseded).await;
        }
        Err(error) => return Err(error),
    };
    let roster = match scopes::recipients(store, &state.scope, state.scope.epoch).await {
        Ok(roster) => roster,
        Err(Failure::RotationRequired | Failure::NotFound) => {
            return finalize(store, &job_key, row, Status::Superseded).await;
        }
        Err(error) => return Err(error),
    };
    if !current(&row.data, &state.scope, roster.revision)
        || roster.rotation
        || !scopes::has_wrap(store, &state, row.data.epoch).await?
    {
        return finalize(store, &job_key, row, Status::Superseded).await;
    }
    let suppression = row.data.fixture.suppression(scope);
    if store.protocol_get::<bool>(&suppression).await?.is_some() {
        return finalize(store, &job_key, row, Status::Superseded).await;
    }
    let decision = model::proposal(client, row.data.fixture).await?;
    let payload = row.data.fixture.generate(decision);
    let mut writes = scopes::access_checks(store, &context, &state, false)?;
    writes.extend(scopes::recipient_checks(store, &context, &state, &roster)?);
    let counter = slot(scope, "GENERATION-HEAD");
    let prior = store.protocol_get::<u64>(&counter).await?;
    let sequence = prior
        .as_ref()
        .map_or(0, |row| row.data)
        .checked_add(1)
        .ok_or(Failure::Unavailable)?;
    writes.push(store.protocol_check(&suppression, None)?);
    let mut payloads = std::collections::BTreeMap::new();
    for (recipient, wrapping_key) in roster.keys {
        if scopes::recipient_has_wrap(store, scope, row.data.epoch, &recipient).await? {
            let info = json!([1, scope, row.data.epoch, id, recipient]).to_string();
            payloads.insert(
                recipient,
                encrypt(&payload, &wrapping_key, info.as_bytes())?,
            );
        }
    }
    let expires = row.data.expires;
    let publication = Publication {
        fixture: row.data.fixture,
        job_id: id.to_owned(),
        sequence,
        source_head: row.data.source_head,
        epoch: row.data.epoch,
        recipient_revision: row.data.recipient_revision,
        expires,
        payloads,
    };
    row.data.status = Status::Published;
    row.data.lease_until = 0;
    writes.extend([
        store.protocol_write(&counter, prior.map(|row| row.version), &sequence)?,
        store.protocol_write_expiring(
            &slot(scope, publication_slot(sequence)),
            None,
            &publication,
            expires,
        )?,
        store.protocol_write_expiring(&job_key, Some(row.version), &row.data, expires)?,
    ]);
    if push::enabled() {
        writes.push(push::intent(
            store,
            scope,
            "generation",
            id,
            row.data.epoch,
            now,
        )?);
    }
    if store.protocol_transact(writes).await? {
        Ok(())
    } else {
        Err(Failure::StateConflict)
    }
}

async fn finalize(
    store: &Store,
    key: &Key,
    mut row: Document<Job>,
    status: Status,
) -> Result<(), Failure> {
    row.data.status = status;
    row.data.lease_until = 0;
    let write =
        store.protocol_write_expiring(key, Some(row.version), &row.data, row.data.expires)?;
    if store.protocol_transact(vec![write]).await? {
        Ok(())
    } else {
        Err(Failure::StateConflict)
    }
}

fn encrypt(payload: &[u8], key: &str, info: &[u8]) -> Result<Cipher, Failure> {
    let key = crate::decode_32(key)?;
    let key =
        <X25519HkdfSha256 as Kem>::PublicKey::from_bytes(&key).map_err(|_| Failure::Unavailable)?;
    let (enc, mut context) = setup_sender::<AesGcm256, HkdfSha256, X25519HkdfSha256, _>(
        &OpModeS::Base,
        &key,
        info,
        &mut rng(),
    )
    .map_err(|_| Failure::Unavailable)?;
    let ciphertext = context
        .seal(payload, b"")
        .map_err(|_| Failure::Unavailable)?;
    Ok(Cipher {
        enc: URL_SAFE_NO_PAD.encode(enc.to_bytes()),
        ciphertext: URL_SAFE_NO_PAD.encode(ciphertext),
    })
}

impl Fixture {
    fn suppression(self, scope: &str) -> Key {
        let name = match self {
            Self::BottleRecapV1 => "bottle_recap_v1",
            Self::OvernightRoutineV1 => "overnight_routine_v1",
        };
        slot(scope, format!("GEN-SUPPRESS#{name}"))
    }

    fn generate(self, decision: &str) -> Vec<u8> {
        let value = match self {
            Self::BottleRecapV1 => {
                let amounts = [65, 80, 70];
                json!({
                    "kind": "recap",
                    "count": amounts.len(),
                    "totalMl": amounts.iter().sum::<u64>(),
                    "template": decision,
                    "evidence": ["fixture-feed-1", "fixture-feed-2", "fixture-feed-3"]
                })
            }
            Self::OvernightRoutineV1 => json!({
                "kind": "routine_candidate",
                "label": if decision == "brief" { "Prepare the next bottle" } else { "Prepare the next bottle before handoff" },
                "requiresApproval": true,
                "evidence": ["fixture-handoff-1", "fixture-handoff-2"]
            }),
        };
        value.to_string().into_bytes()
    }
}
