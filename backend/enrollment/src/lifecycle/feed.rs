use std::env;

use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use hmac::{Hmac, KeyInit, Mac};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

use super::{
    Request,
    scopes::{self, Access},
};
use crate::{
    Failure, Store, decode, response,
    store::protocol::{Key, Receipt},
};

const CHANGE_BYTES: usize = 16 * 1024;
const PAGE_BYTES: usize = 256 * 1024;
const CURSOR_SECONDS: u64 = 30 * 24 * 60 * 60;

#[derive(Clone, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct Cipher {
    pub(crate) version: u64,
    pub(crate) epoch: u64,
    pub(crate) nonce: String,
    pub(crate) ciphertext: String,
    pub(crate) digest: String,
}

impl Cipher {
    pub(crate) fn bytes(&self, maximum: usize) -> Result<Vec<u8>, Failure> {
        if self.version != 1 || self.epoch == 0 {
            return Err(Failure::InvalidRequest);
        }
        let mut bytes = super::decoded_size(&self.nonce, 12, 12)?;
        let payload = super::decoded_size(&self.ciphertext, 16, maximum)?;
        bytes.extend_from_slice(&payload);
        if hex::encode(Sha256::digest(&bytes)) != self.digest {
            return Err(Failure::InvalidRequest);
        }
        Ok(bytes)
    }
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Change {
    operation_id: String,
    scope_id: String,
    envelope: Cipher,
}

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct FeedItem {
    sequence: u64,
    sender_device_id: String,
    change: Change,
}

#[derive(Deserialize, Serialize)]
struct Operation {
    user: String,
    hash: String,
    at: u64,
    result: Value,
}

#[derive(Serialize, Deserialize)]
struct Cursor {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    feed: Option<String>,
    scope: String,
    user: String,
    device: String,
    epoch: u64,
    grant: u64,
    after: u64,
    expires: u64,
}

fn scope_partition(id: &str) -> String {
    format!("SCOPE#{id}")
}
fn change_slot(sequence: u64) -> String {
    format!("CHANGE#{sequence:020}")
}

fn cursor_key() -> Result<Vec<u8>, Failure> {
    let value = env::var("LIFECYCLE_CURSOR_KEY").map_err(|_| Failure::Unavailable)?;
    let key = hex::decode(value).map_err(|_| Failure::Unavailable)?;
    if key.len() != 32 {
        return Err(Failure::Unavailable);
    }
    Ok(key)
}

fn cursor_sign(cursor: &Cursor, key: &[u8]) -> Result<String, Failure> {
    let data = serde_json::to_vec(cursor).map_err(|_| Failure::Unavailable)?;
    let mut signer = Hmac::<Sha256>::new_from_slice(key).map_err(|_| Failure::Unavailable)?;
    signer.update(&data);
    Ok(format!(
        "{}.{}",
        URL_SAFE_NO_PAD.encode(data),
        URL_SAFE_NO_PAD.encode(signer.finalize().into_bytes())
    ))
}

fn cursor_decode(token: &str, key: &[u8]) -> Result<Cursor, Failure> {
    if token.len() > 1024 {
        return Err(Failure::ResyncRequired);
    }
    let (data, sig) = token.split_once('.').ok_or(Failure::ResyncRequired)?;
    let data = URL_SAFE_NO_PAD
        .decode(data)
        .map_err(|_| Failure::ResyncRequired)?;
    let sig = URL_SAFE_NO_PAD
        .decode(sig)
        .map_err(|_| Failure::ResyncRequired)?;
    let mut signer = Hmac::<Sha256>::new_from_slice(key).map_err(|_| Failure::Unavailable)?;
    signer.update(&data);
    signer
        .verify_slice(&sig)
        .map_err(|_| Failure::ResyncRequired)?;
    serde_json::from_slice(&data).map_err(|_| Failure::ResyncRequired)
}

pub(crate) fn new_cursor(
    request: &Request<'_>,
    scope: &Access,
    grant: u64,
    after: u64,
) -> Result<String, Failure> {
    signed_cursor(request, scope, grant, after, None)
}

pub(crate) fn signed_cursor(
    request: &Request<'_>,
    scope: &Access,
    grant: u64,
    after: u64,
    feed: Option<&str>,
) -> Result<String, Failure> {
    cursor_sign(
        &Cursor {
            feed: feed.map(str::to_owned),
            scope: scope.scope_id.clone(),
            user: request.user.into(),
            device: scope.caller_device.clone(),
            epoch: scope.scope.epoch,
            grant,
            after,
            expires: request.now + CURSOR_SECONDS,
        },
        &cursor_key()?,
    )
}

pub(crate) async fn append(
    store: &Store,
    request: &Request<'_>,
    id: &str,
    household: Option<&str>,
) -> Result<Value, Failure> {
    request.no_query()?;
    let proof = request.proof()?;
    let state = scopes::access(store, request, id, &proof, false).await?;
    ensure_feed(&state, household)?;
    store.reserve_proof(&proof, request.now).await?;
    let change: Change = decode(request.json_body_limit(24 * 1024)?)?;
    let hash = request.fingerprint()?;
    let mutation = request.mutation(id, &hash)?;
    if change.scope_id != id || change.operation_id != mutation.id {
        return Err(Failure::InvalidRequest);
    }
    change.envelope.bytes(CHANGE_BYTES)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&mutation).await? {
        return Ok(response(receipt.status, receipt.data));
    }
    let operation = Key::new(
        scope_partition(id),
        format!("CHANGE-OP#{}", change.operation_id),
    );
    if let Some(record) = store.protocol_get::<Operation>(&operation).await? {
        if record.data.user != request.user || record.data.hash != hash {
            return Err(Failure::IdempotencyConflict);
        }
        if request.now.saturating_sub(record.data.at) >= CURSOR_SECONDS {
            return Err(Failure::ResyncRequired);
        }
        return Ok(response(201, record.data.result));
    }
    if !scopes::has_wrap(store, &state, change.envelope.epoch).await? {
        return Err(Failure::RotationRequired);
    }
    if change.envelope.epoch != state.scope.epoch {
        return Err(Failure::StateConflict);
    }
    let membership = scopes::recipients(store, &state.scope, state.scope.epoch).await?;
    if membership.rotation || state.scope.epoch == 0 {
        return Err(Failure::RotationRequired);
    }
    let mut next = state.scope.clone();
    next.head = next.head.checked_add(1).ok_or(Failure::Unavailable)?;
    let result = json!({"operationId":change.operation_id,"scopeId":id,"sequence":next.head});
    let record = Operation {
        user: request.user.into(),
        hash: hash.clone(),
        at: request.now,
        result: result.clone(),
    };
    let data = FeedItem {
        sequence: next.head,
        sender_device_id: proof.device.clone(),
        change,
    };
    let mut actions = scopes::access_checks(store, request, &state, true)?;
    actions.extend(scopes::recipient_checks(
        store,
        request,
        &state,
        &membership,
    )?);
    actions.extend([
        store.protocol_write(&operation, None, &record)?,
        store.protocol_write(
            &nonce_slot(id, data.change.envelope.epoch, &data.change.envelope.nonce),
            None,
            &true,
        )?,
        store.protocol_write(
            &Key::new(scope_partition(id), change_slot(next.head)),
            None,
            &data,
        )?,
        store.protocol_write(&scopes::key(id), Some(state.version), &next)?,
    ]);
    if super::push::enabled() {
        actions.push(super::push::intent(
            store,
            id,
            "source",
            &data.change.operation_id,
            next.epoch,
            request.now,
        )?);
    }
    let receipt = Receipt {
        status: 201,
        data: result,
    };
    if store.protocol_commit(&mutation, &receipt, actions).await? {
        return Ok(response(201, receipt.data));
    }
    if let Some(replay) = store.protocol_replay_after_race::<Value>(&mutation).await? {
        scopes::access(store, request, id, &proof, false).await?;
        return Ok(response(replay.status, replay.data));
    }
    Err(Failure::StateConflict)
}

pub(crate) async fn list(
    store: &Store,
    request: &Request<'_>,
    id: &str,
    household: Option<&str>,
) -> Result<Value, Failure> {
    request.empty_body()?;
    let proof = request.proof()?;
    let state = scopes::access(store, request, id, &proof, false).await?;
    ensure_feed(&state, household)?;
    store.reserve_proof(&proof, request.now).await?;
    let roster = scopes::recipients(store, &state.scope, state.scope.epoch).await?;
    let (given, limit) = query(request, id, household.is_some())?;
    let start = if let Some(token) = given {
        cursor_after(
            token,
            request,
            &state,
            roster.revision,
            state.scope.head,
            None,
        )?
    } else {
        0
    };
    let after = change_slot(start);
    let (items, mut has_more) = store
        .protocol_query::<FeedItem>(&scope_partition(id), "CHANGE#", Some(&after), limit)
        .await?;
    let mut last = start;
    let mut used = 0usize;
    let mut page = Vec::new();
    let mut allowed_epochs = std::collections::HashMap::new();
    for (_, doc) in items {
        let item = doc.data;
        if item.sequence > state.scope.head {
            has_more = true;
            break;
        }
        if item.change.envelope.epoch < state.first_epoch {
            last = item.sequence;
            continue;
        }
        let epoch = item.change.envelope.epoch;
        let available = match allowed_epochs.get(&epoch) {
            Some(value) => *value,
            None => {
                let wrapped = scopes::has_wrap(store, &state, epoch).await?;
                allowed_epochs.insert(epoch, wrapped);
                wrapped
            }
        };
        if !available {
            last = item.sequence;
            continue;
        }
        let size = serde_json::to_vec(&item)
            .map_err(|_| Failure::Unavailable)?
            .len()
            + 1;
        if used + size > PAGE_BYTES {
            has_more = true;
            break;
        }
        used += size;
        last = item.sequence;
        page.push(item);
    }
    let current = scopes::access(store, request, id, &proof, false).await?;
    let current_roster = scopes::recipients(store, &current.scope, current.scope.epoch).await?;
    if current.scope.epoch != state.scope.epoch || current_roster.revision != roster.revision {
        return Err(Failure::ResyncRequired);
    }
    Ok(response(
        200,
        json!({"items":page,"nextCursor":new_cursor(request,&state,roster.revision,last)?,"hasMore":has_more}),
    ))
}

pub(crate) fn cursor_after(
    token: &str,
    request: &Request<'_>,
    scope: &Access,
    grant: u64,
    head: u64,
    feed: Option<&str>,
) -> Result<u64, Failure> {
    let cursor = cursor_decode(token, &cursor_key()?)?;
    if cursor.feed.as_deref() != feed
        || cursor.scope != scope.scope_id
        || cursor.user != request.user
        || cursor.device != scope.caller_device
        || cursor.epoch != scope.scope.epoch
        || cursor.grant != grant
        || cursor.expires <= request.now
        || cursor.after > head
    {
        return Err(Failure::ResyncRequired);
    }
    Ok(cursor.after)
}

fn ensure_feed(state: &Access, household: Option<&str>) -> Result<(), Failure> {
    if state.scope.household.as_deref() != household {
        return Err(Failure::NotFound);
    }
    if household.is_none() && state.scope.generation == 0 {
        return Err(Failure::StateConflict);
    }
    Ok(())
}

fn query<'a>(
    request: &'a Request<'a>,
    id: &str,
    household: bool,
) -> Result<(Option<&'a str>, i32), Failure> {
    let mut cursor = None;
    let mut limit = 20;
    let mut selected = !household;
    let params = &request.event["queryStringParameters"];
    if params.is_null() && !household {
        return Ok((None, limit));
    }
    for (key, value) in params.as_object().ok_or(Failure::InvalidRequest)? {
        let value = value.as_str().ok_or(Failure::InvalidRequest)?;
        match key.as_str() {
            "scopeId" if household && value == id => selected = true,
            "cursor" => cursor = Some(value),
            "limit" => {
                limit = value
                    .parse()
                    .ok()
                    .filter(|value| (1..=100).contains(value))
                    .ok_or(Failure::InvalidRequest)?
            }
            _ => return Err(Failure::InvalidRequest),
        }
    }
    if selected {
        Ok((cursor, limit))
    } else {
        Err(Failure::InvalidRequest)
    }
}

pub(crate) fn nonce_slot(id: &str, epoch: u64, nonce: &str) -> Key {
    Key::new(scope_partition(id), format!("NONCE#{epoch:020}#{nonce}"))
}
