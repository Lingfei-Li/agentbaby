use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::{
    Failure, Store, canonical_uuid, decode, response,
    store::protocol::{Document, Key, Receipt},
};

use super::{
    Request, accounts,
    blobs::{self, Blob, CHUNK_BYTES, Reference},
    etag,
    feed::{self, Cipher},
    scopes::{self, Access, Scope},
};

const SESSION_BYTES: u64 = 256 * 1024 * 1024;
const CHUNKS: usize = 1024;
const WIRE_BYTES: usize = 2 * 1024 * 1024;

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct Session {
    scope_id: String,
    sync_id: String,
    state: Phase,
    base_generation: u64,
    revision: u64,
    count: usize,
    bytes: u64,
    generation: Option<u64>,
    baseline: Option<u64>,
    manifest: Option<Blob>,
    order: Vec<String>,
}

#[derive(Clone, Copy, Deserialize, Serialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Phase {
    Staging,
    Committed,
    Aborted,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Start {
    scope_id: String,
    base_generation: u64,
    consent_version: u64,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Manifest {
    envelope: Cipher,
    chunks: Vec<Reference>,
}

#[derive(Clone, Deserialize, Serialize)]
struct Chunk {
    blob: Blob,
    verified: bool,
}

fn session_key(user: &str, id: &str) -> Key {
    Key::new(format!("USER#{user}"), format!("SYNC#{id}"))
}
fn link_key(user: &str, id: &str) -> Key {
    Key::new(format!("USER#{user}"), format!("PRIVATE-SCOPE#{id}"))
}
fn chunk_pk(scope: &str) -> String {
    format!("SCOPE#{scope}")
}
fn chunk_prefix(sync: &str) -> String {
    format!("CHUNK#{sync}#")
}
fn chunk_key(scope: &str, sync: &str, id: &str) -> Key {
    Key::new(chunk_pk(scope), format!("{}{id}", chunk_prefix(sync)))
}
fn blob_path(scope: &str, sync: &str, id: &str) -> String {
    format!("scopes/{scope}/sessions/{sync}/{id}")
}

async fn session(store: &Store, user: &str, id: &str) -> Result<Document<Session>, Failure> {
    store
        .protocol_get(&session_key(user, id))
        .await?
        .ok_or(Failure::NotFound)
}

fn public(record: &Session, cursor: Option<String>) -> Value {
    let mut real = json!({"syncId":record.sync_id,"scopeId":record.scope_id,"state":record.state,
        "baseGeneration":record.base_generation,"revision":record.revision});
    if let Some(generation) = record.generation {
        real["generation"] = json!(generation);
    }
    if let Some(cursor) = cursor {
        real["baselineCursor"] = json!(cursor);
    }
    real
}

fn private(access: &Access) -> Result<(), Failure> {
    if access.scope.household.is_some() || !access.manager {
        Err(Failure::NotFound)
    } else {
        Ok(())
    }
}

fn reply(receipt: Receipt<Value>) -> Result<Value, Failure> {
    let revision = receipt.data["revision"]
        .as_u64()
        .ok_or(Failure::Unavailable)?;
    Ok(etag(response(receipt.status, receipt.data), revision))
}

pub(crate) async fn start(store: &Store, req: &Request<'_>, id: &str) -> Result<Value, Failure> {
    req.no_query()?;
    let input: Start = decode(req.json_body()?)?;
    if !canonical_uuid(&input.scope_id) || input.consent_version != 1 || input.base_generation != 0
    {
        return Err(Failure::InvalidRequest);
    }
    let proof = req.proof()?;
    let actor = accounts::account_record(store, req.user).await?;
    accounts::account_proof(&actor.data, &proof)?;
    store.reserve_proof(&proof, req.now).await?;
    if store
        .restore_denied(&crate::store::erasure::private_scope_marker(
            &input.scope_id,
        ))
        .await?
    {
        return Err(Failure::NotFound);
    }
    let prior_scope = store
        .protocol_get::<Scope>(&scopes::key(&input.scope_id))
        .await?;
    if prior_scope.as_ref().is_some_and(|doc| {
        doc.data.owner != req.user || doc.data.household.is_some() || doc.data.erased
    }) {
        return Err(Failure::NotFound);
    }
    let hash = req.fingerprint()?;
    let operation = req.mutation(id, &hash)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&operation).await? {
        return reply(receipt);
    }
    let prior_session = store
        .protocol_get::<Session>(&session_key(req.user, id))
        .await?;
    if prior_session.is_some() {
        return Err(Failure::StateConflict);
    }
    let prior = prior_scope.as_ref().map(|doc| doc.version);
    let mut scope = prior_scope.map_or_else(|| Scope::new(req.user, None), |doc| doc.data);
    if scope.active_session.is_some() || scope.generation != input.base_generation {
        return Err(Failure::StateConflict);
    }
    let mut writes = vec![
        store.protocol_profile_check(req.user)?,
        store.protocol_check(&accounts::account_key(req.user), Some(actor.version))?,
    ];
    if prior.is_none() {
        scope
            .revocations
            .insert(req.user.into(), actor.data.revocation);
        writes.push(store.protocol_write(
            &link_key(req.user, &input.scope_id),
            None,
            &input.scope_id,
        )?);
    }
    scope.active_session = Some(id.to_owned());
    scope.revision += 1;
    let record = Session {
        scope_id: input.scope_id,
        sync_id: id.into(),
        state: Phase::Staging,
        base_generation: input.base_generation,
        revision: 1,
        count: 0,
        bytes: 0,
        generation: None,
        baseline: None,
        manifest: None,
        order: Vec::new(),
    };
    writes.push(store.protocol_write(&scopes::key(&record.scope_id), prior, &scope)?);
    writes.push(store.protocol_write(&session_key(req.user, id), None, &record)?);
    let receipt = Receipt {
        status: 201,
        data: public(&record, None),
    };
    if store.protocol_commit(&operation, &receipt, writes).await? {
        reply(receipt)
    } else {
        scopes::access(store, req, &record.scope_id, &proof, false).await?;
        if let Some(saved) = store
            .protocol_replay_after_race::<Value>(&operation)
            .await?
        {
            return reply(saved);
        }
        Err(Failure::StateConflict)
    }
}

pub(crate) async fn status(store: &Store, req: &Request<'_>, id: &str) -> Result<Value, Failure> {
    req.no_query()?;
    req.empty_body()?;
    let data = session(store, req.user, id).await?.data;
    let (access, proof) = authorize(store, req, &data.scope_id).await?;
    let after = session(store, req.user, id).await?.data;
    scopes::access(store, req, &after.scope_id, &proof, false).await?;
    let cursor = baseline(store, req, &access, &after).await?;
    Ok(etag(response(200, public(&after, cursor)), after.revision))
}

pub(crate) async fn abort(store: &Store, req: &Request<'_>, id: &str) -> Result<Value, Failure> {
    req.no_query()?;
    req.empty_body()?;
    let existing = session(store, req.user, id).await?;
    let (access, proof) = authorize(store, req, &existing.data.scope_id).await?;
    let hash = req.fingerprint()?;
    let operation = req.mutation(id, &hash)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&operation).await? {
        return reply(receipt);
    }
    if req.revision()? != existing.data.revision {
        return Err(Failure::PreconditionFailed);
    }
    if existing.data.state != Phase::Staging || access.scope.active_session.as_deref() != Some(id) {
        return Err(Failure::StateConflict);
    }
    let mut data = existing.data;
    data.state = Phase::Aborted;
    data.revision += 1;
    let mut scope = access.scope.clone();
    scope.active_session = None;
    scope.revision += 1;
    let mut writes = scopes::access_checks(store, req, &access, true)?;
    writes.push(store.protocol_write(
        &scopes::key(&scope_id(&data)),
        Some(access.version),
        &scope,
    )?);
    writes.push(store.protocol_write(&session_key(req.user, id), Some(existing.version), &data)?);
    let receipt = Receipt {
        status: 200,
        data: public(&data, None),
    };
    if store.protocol_commit(&operation, &receipt, writes).await? {
        reply(receipt)
    } else {
        scopes::access(store, req, &access.scope_id, &proof, false).await?;
        if let Some(saved) = store
            .protocol_replay_after_race::<Value>(&operation)
            .await?
        {
            return reply(saved);
        }
        Err(Failure::StateConflict)
    }
}

fn scope_id(data: &Session) -> String {
    data.scope_id.clone()
}

pub(crate) async fn put_chunk(
    store: &Store,
    req: &Request<'_>,
    id: &str,
    chunk: &str,
) -> Result<Value, Failure> {
    req.no_query()?;
    let mut existing = session(store, req.user, id).await?;
    let (access, proof) = authorize(store, req, &existing.data.scope_id).await?;
    let blob: Cipher = decode(req.json_body_limit(WIRE_BYTES)?)?;
    let bytes = blob.bytes(CHUNK_BYTES)?.len() as u64;
    let hash = req.fingerprint()?;
    let target = format!("{id}#{chunk}");
    let op = req.mutation(&target, &hash)?;
    if let Some(replay) = store.protocol_receipt::<Reference>(&op).await? {
        return Ok(response(replay.status, json!(replay.data)));
    }
    let row = chunk_key(&existing.data.scope_id, id, chunk);
    if let Some(published) = store.protocol_get::<Chunk>(&row).await? {
        if published.data.blob.digest != blob.digest || published.data.blob.epoch != blob.epoch {
            return Err(Failure::IdempotencyConflict);
        }
        return Ok(response(201, json!(reference(chunk, &published.data.blob))));
    }
    if existing.data.state != Phase::Staging
        || access.scope.active_session.as_deref() != Some(id)
        || existing.data.count >= CHUNKS
        || blob.epoch != access.scope.epoch
    {
        return Err(Failure::StateConflict);
    }
    if !scopes::has_wrap(store, &access, blob.epoch).await?
        || scopes::recipients(store, &access.scope, blob.epoch)
            .await?
            .rotation
    {
        return Err(Failure::RotationRequired);
    }
    if existing.data.bytes.saturating_add(bytes) > SESSION_BYTES {
        return Err(Failure::RequestTooLarge);
    }
    let uploaded = blobs::configured()?
        .store(
            blob_path(&existing.data.scope_id, id, chunk),
            &blob,
            CHUNK_BYTES,
        )
        .await?;
    existing.data.count += 1;
    existing.data.bytes += bytes;
    existing.data.revision += 1;
    let receipt = Receipt {
        status: 201,
        data: reference(chunk, &uploaded),
    };
    let mut writes = scopes::access_checks(store, req, &access, false)?;
    writes.push(store.protocol_write(
        &session_key(req.user, id),
        Some(existing.version),
        &existing.data,
    )?);
    writes.push(store.protocol_write(
        &feed::nonce_slot(&existing.data.scope_id, blob.epoch, &blob.nonce),
        None,
        &true,
    )?);
    writes.push(store.protocol_write(
        &row,
        None,
        &Chunk {
            blob: uploaded,
            verified: false,
        },
    )?);
    if store.protocol_commit(&op, &receipt, writes).await? {
        Ok(response(201, json!(receipt.data)))
    } else {
        scopes::access(store, req, &access.scope_id, &proof, false).await?;
        if let Some(saved) = store.protocol_replay_after_race::<Reference>(&op).await? {
            return Ok(response(saved.status, json!(saved.data)));
        }
        Err(Failure::StateConflict)
    }
}

fn reference(id: &str, blob: &Blob) -> Reference {
    Reference {
        chunk_id: id.into(),
        version: blob.version.clone(),
        digest: blob.digest.clone(),
    }
}

pub(crate) async fn read_chunk(
    store: &Store,
    req: &Request<'_>,
    id: &str,
    chunk: &str,
) -> Result<Value, Failure> {
    req.empty_body()?;
    let values = req.event["queryStringParameters"]
        .as_object()
        .filter(|values| values.len() == 1)
        .ok_or(Failure::InvalidRequest)?;
    let version = values
        .get("version")
        .and_then(Value::as_str)
        .filter(|s| !s.is_empty() && s.len() <= 1024)
        .ok_or(Failure::InvalidRequest)?;
    let existing = session(store, req.user, id).await?;
    let (access, proof) = authorize(store, req, &existing.data.scope_id).await?;
    if existing.data.state == Phase::Aborted
        || (existing.data.state == Phase::Committed
            && !existing.data.order.iter().any(|value| value == chunk))
    {
        return Err(Failure::NotFound);
    }
    let key = chunk_key(&existing.data.scope_id, id, chunk);
    let mut record = store
        .protocol_get::<Chunk>(&key)
        .await?
        .ok_or(Failure::NotFound)?;
    if record.data.blob.version != version
        || !scopes::has_wrap(store, &access, record.data.blob.epoch).await?
    {
        return Err(Failure::NotFound);
    }
    let result = blobs::configured()?.read(&record.data.blob).await?;
    let current = scopes::access(store, req, &existing.data.scope_id, &proof, false).await?;
    if !scopes::has_wrap(store, &current, result.epoch).await? {
        return Err(Failure::NotFound);
    }
    let current_session = session(store, req.user, id).await?;
    if current_session.data.state == Phase::Aborted {
        return Err(Failure::NotFound);
    }
    if existing.data.state == Phase::Staging && !record.data.verified {
        record.data.verified = true;
        let mut actions = scopes::access_checks(store, req, &current, false)?;
        actions
            .push(store.protocol_check(&session_key(req.user, id), Some(current_session.version))?);
        actions.push(store.protocol_write(&key, Some(record.version), &record.data)?);
        if !store.protocol_transact(actions).await? {
            let latest = store
                .protocol_get::<Chunk>(&key)
                .await?
                .ok_or(Failure::NotFound)?;
            if !latest.data.verified || latest.data.blob.version != version {
                return Err(Failure::StateConflict);
            }
        }
    }
    Ok(response(200, json!(result)))
}

pub(crate) async fn commit(store: &Store, req: &Request<'_>, id: &str) -> Result<Value, Failure> {
    req.no_query()?;
    let mut previous = session(store, req.user, id).await?;
    let (access, proof) = authorize(store, req, &previous.data.scope_id).await?;
    let manifest: Manifest = decode(req.json_body_limit(WIRE_BYTES)?)?;
    let hash = req.fingerprint()?;
    let op = req.mutation(id, &hash)?;
    if let Some(replay) = store.protocol_receipt::<Value>(&op).await? {
        return reply(replay);
    }
    if req.revision()? != previous.data.revision {
        return Err(Failure::PreconditionFailed);
    }
    if previous.data.state != Phase::Staging
        || access.scope.active_session.as_deref() != Some(id)
        || access.scope.generation != previous.data.base_generation
        || manifest.envelope.epoch != access.scope.epoch
    {
        return Err(Failure::StateConflict);
    }
    let members = scopes::recipients(store, &access.scope, access.scope.epoch).await?;
    if members.rotation || !scopes::has_wrap(store, &access, access.scope.epoch).await? {
        return Err(Failure::RotationRequired);
    }
    if manifest.chunks.len() != previous.data.count || manifest.chunks.len() > CHUNKS {
        return Err(Failure::StateConflict);
    }
    let rows = chunks(store, &previous.data.scope_id, id).await?;
    let mut seen = BTreeSet::new();
    let mut list = Vec::new();
    for item in manifest.chunks {
        if !canonical_uuid(&item.chunk_id) || !seen.insert(item.chunk_id.clone()) {
            return Err(Failure::InvalidRequest);
        }
        let original = rows.get(&item.chunk_id).ok_or(Failure::StateConflict)?;
        if !original.verified
            || original.blob.version != item.version
            || original.blob.digest != item.digest
            || original.blob.epoch != access.scope.epoch
        {
            return Err(Failure::StateConflict);
        }
        list.push(item.chunk_id);
    }
    let uploaded = blobs::configured()?
        .store(
            blob_path(&previous.data.scope_id, id, "manifest"),
            &manifest.envelope,
            CHUNK_BYTES,
        )
        .await?;
    let mut scope = access.scope.clone();
    scope.generation += 1;
    scope.revision += 1;
    scope.active_session = None;
    scope.committed_session = Some(id.into());
    previous.data.baseline = Some(scope.head);
    previous.data.generation = Some(scope.generation);
    previous.data.revision += 1;
    previous.data.state = Phase::Committed;
    previous.data.manifest = Some(uploaded);
    previous.data.order = list;
    let bookmark = feed::new_cursor(req, &access, members.revision, scope.head)?;
    let receipt = Receipt {
        status: 200,
        data: public(&previous.data, Some(bookmark)),
    };
    let mut writes = scopes::access_checks(store, req, &access, true)?;
    writes.push(store.protocol_write(
        &feed::nonce_slot(
            &previous.data.scope_id,
            manifest.envelope.epoch,
            &manifest.envelope.nonce,
        ),
        None,
        &true,
    )?);
    writes.push(store.protocol_write(
        &scopes::key(&previous.data.scope_id),
        Some(access.version),
        &scope,
    )?);
    writes.push(store.protocol_write(
        &session_key(req.user, id),
        Some(previous.version),
        &previous.data,
    )?);
    if store.protocol_commit(&op, &receipt, writes).await? {
        reply(receipt)
    } else {
        scopes::access(store, req, &access.scope_id, &proof, false).await?;
        if let Some(saved) = store.protocol_replay_after_race::<Value>(&op).await? {
            return reply(saved);
        }
        Err(Failure::StateConflict)
    }
}

async fn chunks(
    store: &Store,
    scope: &str,
    sync: &str,
) -> Result<BTreeMap<String, Chunk>, Failure> {
    let mut rows = BTreeMap::new();
    let prefix = chunk_prefix(sync);
    let mut after = None;
    loop {
        let (page, more) = store
            .protocol_query::<Chunk>(&chunk_pk(scope), &prefix, after.as_deref(), 100)
            .await?;
        if page.is_empty() || rows.len() + page.len() > CHUNKS {
            if more {
                return Err(Failure::Unavailable);
            }
            break;
        }
        after = page.last().map(|(key, _)| key.clone());
        for (key, entry) in page {
            let id = key.strip_prefix(&prefix).ok_or(Failure::Unavailable)?;
            rows.insert(id.to_owned(), entry.data);
        }
        if !more {
            break;
        }
    }
    Ok(rows)
}

pub(crate) async fn snapshot(
    store: &Store,
    req: &Request<'_>,
    scope: &str,
) -> Result<Value, Failure> {
    req.no_query()?;
    req.empty_body()?;
    let (access, proof) = authorize(store, req, scope).await?;
    let id = access
        .scope
        .committed_session
        .as_deref()
        .ok_or(Failure::NotFound)?;
    let session = session(store, req.user, id).await?.data;
    let blob = session.manifest.as_ref().ok_or(Failure::NotFound)?;
    if !scopes::has_wrap(store, &access, blob.epoch).await? {
        return Err(Failure::NotFound);
    }
    let encrypted = blobs::configured()?.read(blob).await?;
    let rows = chunks(store, scope, id).await?;
    let references = session
        .order
        .iter()
        .map(|key| {
            let chunk = rows.get(key).ok_or(Failure::Unavailable)?;
            Ok(reference(key, &chunk.blob))
        })
        .collect::<Result<Vec<_>, Failure>>()?;
    let current = scopes::access(store, req, scope, &proof, false).await?;
    if !scopes::has_wrap(store, &current, blob.epoch).await? {
        return Err(Failure::NotFound);
    }
    let cursor = baseline(store, req, &current, &session)
        .await?
        .ok_or(Failure::Unavailable)?;
    Ok(response(
        200,
        json!({"scopeId":scope,"syncId":id,"generation":session.generation,
        "baselineCursor":cursor,"manifest":{"envelope":encrypted,"chunks":references}}),
    ))
}

async fn authorize(
    store: &Store,
    req: &Request<'_>,
    scope: &str,
) -> Result<(Access, super::proof::Proof), Failure> {
    let proof = req.proof()?;
    let access = scopes::access(store, req, scope, &proof, false).await?;
    private(&access)?;
    store.reserve_proof(&proof, req.now).await?;
    Ok((access, proof))
}

async fn baseline(
    store: &Store,
    req: &Request<'_>,
    scope: &Access,
    record: &Session,
) -> Result<Option<String>, Failure> {
    let Some(sequence) = record.baseline else {
        return Ok(None);
    };
    let members = scopes::recipients(store, &scope.scope, scope.scope.epoch).await?;
    Ok(Some(feed::new_cursor(
        req,
        scope,
        members.revision,
        sequence,
    )?))
}

pub(crate) async fn purge_scope_discovery(
    store: &Store,
    user: &str,
    scope_id: &str,
) -> Result<bool, Failure> {
    let partition = format!("USER#{user}");
    let mut after = None;
    loop {
        let (rows, more) = store
            .protocol_query::<Session>(&partition, "SYNC#", after.as_deref(), 24)
            .await?;
        if let Some((sort_key, document)) =
            rows.iter().find(|(_, doc)| doc.data.scope_id == scope_id)
        {
            store
                .protocol_delete_document(&Key::new(&partition, sort_key), document.version)
                .await?;
            return Ok(false);
        }
        if !more {
            break;
        }
        after = rows.last().map(|(sort_key, _)| sort_key.clone());
        if after.is_none() {
            return Err(Failure::Unavailable);
        }
    }
    let link = link_key(user, scope_id);
    if let Some(document) = store.protocol_get::<String>(&link).await? {
        if document.data != scope_id {
            return Err(Failure::InvalidRequest);
        }
        store
            .protocol_delete_document(&link, document.version)
            .await?;
        return Ok(false);
    }
    Ok(true)
}

pub(crate) async fn scope_status(
    store: &Store,
    req: &Request<'_>,
    id: &str,
) -> Result<Value, Failure> {
    req.no_query()?;
    req.empty_body()?;
    let (access, proof) = authorize(store, req, id).await?;
    let members = scopes::recipients(store, &access.scope, access.scope.epoch).await?;
    scopes::access(store, req, id, &proof, false).await?;
    Ok(etag(
        response(200, scope_view(id, &access.scope, members.rotation)),
        access.scope.revision,
    ))
}

pub(crate) async fn list_scopes(store: &Store, req: &Request<'_>) -> Result<Value, Failure> {
    req.empty_body()?;
    let proof = req.proof()?;
    let account = accounts::account_record(store, req.user).await?;
    accounts::account_proof(&account.data, &proof)?;
    store.reserve_proof(&proof, req.now).await?;
    let (limit, after) = req.page()?;
    let cursor = after.map(|id| format!("PRIVATE-SCOPE#{id}"));
    let (links, more) = store
        .protocol_query::<String>(
            &format!("USER#{}", req.user),
            "PRIVATE-SCOPE#",
            cursor.as_deref(),
            limit as i32,
        )
        .await?;
    let next = if more {
        links.last().map(|(_, row)| req.cursor(&row.data))
    } else {
        None
    };
    let mut items = Vec::new();
    for (_, link) in links {
        match scopes::access(store, req, &link.data, &proof, false).await {
            Ok(scope) if scope.scope.household.is_none() => {
                let members = scopes::recipients(store, &scope.scope, scope.scope.epoch).await?;
                items.push(scope_view(&link.data, &scope.scope, members.rotation));
            }
            Ok(_) | Err(Failure::NotFound) => {}
            Err(error) => return Err(error),
        }
    }
    let current = accounts::account_record(store, req.user).await?;
    accounts::account_proof(&current.data, &proof)?;
    Ok(response(200, json!({"items":items,"nextCursor":next})))
}

fn scope_view(id: &str, scope: &Scope, rotation: bool) -> Value {
    let state = if scope.generation == 0 {
        "staging"
    } else if rotation {
        "rotation_required"
    } else {
        "active"
    };
    json!({"scopeId":id,"revision":scope.revision,"generation":scope.generation,"epoch":scope.epoch,"state":state})
}
