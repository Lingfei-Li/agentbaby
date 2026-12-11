use aws_lc_rs::constant_time::verify_slices_are_equal;
use aws_sdk_dynamodb::types::TransactWriteItem;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use super::{Request, accounts, blobs, cognito::Identity, households, proof, scopes};
use crate::store::{preferences::Target, protocol::Key};
use crate::{Failure, Store, canonical_uuid, decode_32, preferences::header, response};

pub(crate) const PROFILE: &str = "DELETE /v1/users/me";
pub(crate) const HOUSEHOLD: &str = "DELETE /v1/households/{householdId}";
pub(crate) const SCOPE: &str = "DELETE /v1/memory/scopes/{scopeId}";
pub(crate) const STATUS: &str = "GET /v1/erasures/{erasureId}";
const POLL_SECONDS: u64 = 30 * 24 * 60 * 60;
const JOBS: &str = "ERASURE-JOBS";

#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
enum State {
    Pending,
    Running,
    Completed,
    NeedsAttention,
}

#[derive(Clone, Serialize, Deserialize)]
struct Job {
    fingerprint: String,
    receipt_hash: String,
    actor: String,
    accepted_at: u64,
    household: Option<String>,
    scope: Option<String>,
    profile: bool,
    #[serde(default)]
    identity: Option<Identity>,
    state: State,
}

impl Job {
    fn reply(&self, id: &str, status: u16) -> Value {
        let mut result = response(
            status,
            json!({"erasureId":id,"state":self.state,"acceptedAt":self.accepted_at}),
        );
        if status == 202 {
            result["headers"]["location"] = json!(format!("/v1/erasures/{id}"));
        }
        result
    }
}

pub(crate) fn is_delete(route: &str) -> bool {
    matches!(route, PROFILE | HOUSEHOLD | SCOPE)
}

fn job_key(id: &str) -> Key {
    Key::new(JOBS, format!("JOB#{id}"))
}

fn receipt_hash(event: &Value) -> Result<String, Failure> {
    let encoded = header(event, "x-erasure-receipt")?.ok_or(Failure::InvalidRequest)?;
    decode_32(encoded)?;
    Ok(proof::digest(encoded.as_bytes()))
}

pub(crate) async fn poll(store: &Store, event: &Value, now: u64) -> Result<Value, Failure> {
    if event["isBase64Encoded"] != false
        || !(event["body"].is_null() || event["body"].as_str() == Some(""))
        || !event["rawQueryString"]
            .as_str()
            .unwrap_or_default()
            .is_empty()
    {
        return Err(Failure::InvalidRequest);
    }
    let id = event["pathParameters"]["erasureId"]
        .as_str()
        .filter(|id| canonical_uuid(id))
        .ok_or(Failure::InvalidRequest)?;
    let receipt = receipt_hash(event).map_err(|_| Failure::NotFound)?;
    let job = store
        .protocol_get::<Job>(&job_key(id))
        .await?
        .ok_or(Failure::NotFound)?;
    if verify_slices_are_equal(job.data.receipt_hash.as_bytes(), receipt.as_bytes()).is_err() {
        return Err(Failure::NotFound);
    }
    if now.saturating_sub(job.data.accepted_at) >= POLL_SECONDS {
        return Err(Failure::ResyncRequired);
    }
    Ok(job.data.reply(id, 200))
}

pub(crate) async fn accept(store: &Store, req: &Request<'_>) -> Result<Value, Failure> {
    req.empty_body()?;
    req.no_query()?;
    req.recent_authentication()?;
    let target = match req.route {
        PROFILE => req.user,
        HOUSEHOLD => req.id("householdId")?,
        SCOPE => req.id("scopeId")?,
        _ => return Err(Failure::InvalidRequest),
    };
    if header(req.event, "x-confirm-erasure")? != Some(target) {
        return Err(Failure::InvalidRequest);
    }
    let receipt = receipt_hash(req.event)?;
    let expected = req.revision()?;
    let fingerprint = req.fingerprint()?;
    let mutation = req.mutation(target, &fingerprint)?;
    let key = job_key(mutation.id);
    if let Some(saved) = store.protocol_get::<Job>(&key).await? {
        let accepted = replay(&saved.data, req, mutation.id, &fingerprint)?;
        delete_identity(&saved.data, req).await;
        return Ok(accepted);
    }
    let mut job = Job {
        fingerprint: fingerprint.clone(),
        receipt_hash: receipt,
        actor: req.user.to_owned(),
        accepted_at: req.now,
        household: None,
        scope: None,
        profile: false,
        identity: None,
        state: State::Pending,
    };
    let mut actions = match req.route {
        PROFILE => {
            if store.tracked_owned_households(req.user).await? != Some(0) {
                return Err(Failure::StateConflict);
            }
            check_metadata(store, Target::User, req.user, expected).await?;
            job.profile = true;
            job.identity = Some(Identity::from_verified_access(req.event)?);
            let mut writes = store.close_profile(req.user, expected, mutation.id)?;
            let account_key = accounts::account_key(req.user);
            let version = if let Some(account) = store
                .protocol_get::<accounts::Account>(&account_key)
                .await?
            {
                let proof = req.proof()?;
                accounts::account_proof(&account.data, &proof)?;
                store.reserve_proof(&proof, req.now).await?;
                Some(account.version)
            } else {
                None
            };
            writes.push(store.protocol_check(&account_key, version)?);
            writes
        }
        HOUSEHOLD => {
            if !store.protocol_owner(target, req.user).await? {
                return Err(Failure::NotFound);
            }
            check_metadata(store, Target::Household(target), req.user, expected).await?;
            let tracked = store.tracked_owned_households(req.user).await?.is_some();
            let mut writes =
                store.close_household(target, req.user, expected, mutation.id, tracked)?;
            let link_key = households::scope_link(target);
            let link = store.protocol_get::<String>(&link_key).await?;
            writes.push(store.protocol_check(&link_key, link.as_ref().map(|row| row.version))?);
            if let Some(link) = link {
                writes.extend(close_scope(store, req, &link.data, true, None).await?);
                job.scope = Some(link.data);
            }
            job.household = Some(target.to_owned());
            writes
        }
        SCOPE => {
            let writes = close_scope(store, req, target, false, Some(expected)).await?;
            job.scope = Some(target.to_owned());
            writes
        }
        _ => return Err(Failure::InvalidRequest),
    };
    use crate::store::erasure::{household_marker, private_scope_marker, profile_marker};
    let marker = match req.route {
        PROFILE => profile_marker(target),
        HOUSEHOLD => household_marker(target),
        SCOPE => private_scope_marker(target),
        _ => return Err(Failure::InvalidRequest),
    };
    actions.push(store.durable_erasure_marker(&marker, req.now)?);
    actions.push(store.protocol_write(&key, None, &job)?);
    if store.protocol_transact(actions).await? {
        delete_identity(&job, req).await;
        return Ok(job.reply(mutation.id, 202));
    }
    if let Some(saved) = store.protocol_get::<Job>(&key).await? {
        let accepted = replay(&saved.data, req, mutation.id, &fingerprint)?;
        delete_identity(&saved.data, req).await;
        return Ok(accepted);
    }
    Err(Failure::StateConflict)
}

async fn delete_identity(job: &Job, req: &Request<'_>) {
    if let Some(identity) = &job.identity {
        // Provisioning is already blocked. A failed call leaves the durable job open for verification.
        let _ = identity.delete_self(req.event).await;
    }
}

async fn check_metadata(
    store: &Store,
    target: Target<'_>,
    user: &str,
    expected: u64,
) -> Result<(), Failure> {
    if store.get_preference(target, user).await?.revision != expected {
        return Err(Failure::PreconditionFailed);
    }
    Ok(())
}

async fn close_scope(
    store: &Store,
    req: &Request<'_>,
    id: &str,
    household: bool,
    expected: Option<u64>,
) -> Result<Vec<TransactWriteItem>, Failure> {
    let current = scopes::raw_scope(store, id).await?;
    if current.data.owner != req.user || current.data.household.is_some() != household {
        return Err(Failure::NotFound);
    }
    if expected.is_some_and(|revision| revision != current.data.revision) {
        return Err(Failure::PreconditionFailed);
    }
    let mut writes = Vec::new();
    if current.data.epoch != 0 || !household {
        let proof = req.proof()?;
        let access = scopes::access(store, req, id, &proof, false).await?;
        if access.version != current.version || !access.manager {
            return Err(Failure::StateConflict);
        }
        store.reserve_proof(&proof, req.now).await?;
        if household {
            writes.push(
                store.protocol_check(&accounts::account_key(req.user), access.account_version)?,
            );
        } else {
            writes.extend(scopes::access_checks(store, req, &access, true)?);
        }
    }
    let mut marker = scopes::Scope::new("", None);
    marker.erased = true;
    writes.push(store.protocol_write(&scopes::key(id), Some(current.version), &marker)?);
    Ok(writes)
}

fn replay(job: &Job, req: &Request<'_>, id: &str, fingerprint: &str) -> Result<Value, Failure> {
    if job.actor != req.user || job.fingerprint != fingerprint {
        return Err(Failure::IdempotencyConflict);
    }
    let mut accepted = job.clone();
    accepted.state = State::Pending;
    Ok(accepted.reply(id, 202))
}

pub(crate) async fn run_cleanup(
    store: &Store,
    after: Option<&str>,
) -> Result<Option<String>, Failure> {
    let (jobs, more) = store.protocol_query::<Job>(JOBS, "JOB#", after, 10).await?;
    let now = agentbaby_rate_limit::epoch_seconds();
    for (key, row) in &jobs {
        let mut job = row.data.clone();
        if !super::queued_actor(&job.actor)? {
            continue;
        }
        let new_state = match job.state {
            State::Pending => State::Running,
            // Drain in-flight upload requests before deleting the versioned object prefix.
            State::Running if now.saturating_sub(job.accepted_at) < 60 => continue,
            State::Running => match cleanup_step(store, &job).await {
                Ok(true) if job.profile => match &job.identity {
                    Some(identity) if identity.deletion_verified().await == Ok(true) => {
                        State::Completed
                    }
                    _ if now.saturating_sub(job.accepted_at) >= 24 * 60 * 60 => {
                        State::NeedsAttention
                    }
                    _ => continue,
                },
                Ok(true) => State::Completed,
                Err(Failure::Unavailable)
                    if now.saturating_sub(job.accepted_at) >= 24 * 60 * 60 =>
                {
                    State::NeedsAttention
                }
                Ok(false) | Err(Failure::Unavailable) => continue,
                Err(_) => State::NeedsAttention,
            },
            State::Completed | State::NeedsAttention => continue,
        };
        job.state = new_state;
        let action = store.protocol_write(&Key::new(JOBS, key), Some(row.version), &job)?;
        store.protocol_transact(vec![action]).await?;
    }
    Ok(if more {
        jobs.last().map(|(sort_key, _)| sort_key.clone())
    } else {
        None
    })
}

pub(crate) async fn worker(store: &Store) -> Result<(), Failure> {
    let key = Key::new(JOBS, "WORKER");
    let cursor = store.protocol_get::<Option<String>>(&key).await?;
    let next = run_cleanup(store, cursor.as_ref().and_then(|row| row.data.as_deref())).await?;
    let expected = cursor.map(|row| row.version);
    let update = store.protocol_write(&key, expected, &next)?;
    if !store.protocol_transact(vec![update]).await? {
        return Err(Failure::Unavailable);
    }
    Ok(())
}

async fn cleanup_step(store: &Store, job: &Job) -> Result<bool, Failure> {
    if let Some(id) = &job.scope {
        if !cleanup_scope(store, id).await? {
            return Ok(false);
        }
        if job.household.is_none()
            && !super::sessions::purge_scope_discovery(store, &job.actor, id).await?
        {
            return Ok(false);
        }
    }
    if let Some(id) = &job.household {
        if !canonical_uuid(id) {
            return Err(Failure::InvalidRequest);
        }
        return store
            .erase_partition_page(&format!("HOUSEHOLD#{id}"), None)
            .await;
    }
    if job.profile {
        let partition = format!("USER#{}", job.actor);
        let (references, _) = store
            .protocol_query::<crate::store::erasure::EnrollmentReference>(
                &partition,
                "ERASE-XREF#",
                None,
                1,
            )
            .await?;
        if let Some((position, row)) = references.into_iter().next() {
            if !canonical_uuid(&row.data.household) {
                return Err(Failure::InvalidRequest);
            }
            if row.data.row.starts_with("MEMBER#")
                && !scopes::unlink_erased_caregiver(store, &row.data.household, &job.actor).await?
            {
                return Ok(false);
            }
            store
                .delete_shared_enrollment_row(&job.actor, &row.data.household, &row.data.row)
                .await?;
            store
                .protocol_delete_document(&Key::new(&partition, position), row.version)
                .await?;
            return Ok(false);
        }
        let (links, _) = store
            .protocol_query::<String>(&partition, "PRIVATE-SCOPE#", None, 1)
            .await?;
        if let Some((link, scope)) = links.into_iter().next() {
            let id = &scope.data;
            if !canonical_uuid(id) {
                return Err(Failure::InvalidRequest);
            }
            let key = scopes::key(id);
            let row = store
                .protocol_get::<scopes::Scope>(&key)
                .await?
                .ok_or(Failure::InvalidRequest)?;
            if !row.data.erased {
                if row.data.owner != job.actor || row.data.household.is_some() {
                    return Err(Failure::InvalidRequest);
                }
                let mut marker = scopes::Scope::new("", None);
                marker.erased = true;
                let action = store.protocol_write(&key, Some(row.version), &marker)?;
                store.protocol_transact(vec![action]).await?;
                return Ok(false);
            }
            if cleanup_scope(store, id).await? {
                store
                    .protocol_delete_document(&Key::new(partition, link), scope.version)
                    .await?;
            }
            return Ok(false);
        }
        return store.erase_partition_page(&partition, None).await;
    }
    Ok(true)
}

async fn cleanup_scope(store: &Store, id: &str) -> Result<bool, Failure> {
    if !canonical_uuid(id) {
        return Err(Failure::InvalidRequest);
    }
    if !blobs::configured()?
        .erase_one_page(&format!("scopes/{id}/"))
        .await?
    {
        return Ok(false);
    }
    store
        .erase_partition_page(&format!("SCOPE#{id}"), Some("META"))
        .await
}
