use std::env;

use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use serde_json::{Value, json};

use crate::{
    Failure, MAX_BODY_BYTES, Store, canonical_uuid, opaque_user_id, preferences::header,
    store::protocol::Mutation,
};

pub(crate) mod accounts;
pub(crate) mod blobs;
pub(crate) mod cognito;
pub(crate) mod erasure;
pub(crate) mod feed;
pub(crate) mod generation;
pub(crate) mod households;
pub(crate) mod proof;
pub(crate) mod push;
pub(crate) mod scopes;
mod secret;
pub(crate) mod sessions;

const ACCOUNT_ENROLL: &str = "PUT /v1/users/me/devices/{id}";
const ACCOUNT_LIST: &str = "GET /v1/users/me/devices";
const ACCOUNT_REVOKE: &str = "DELETE /v1/users/me/devices/{id}";
const DEVICE_STATUS: &str = "GET /v1/households/{householdId}/devices/{id}";
const DEVICE_APPROVE: &str = "POST /v1/households/{householdId}/devices/{id}/approve";
const DEVICE_REVOKE: &str = "DELETE /v1/households/{householdId}/devices/{id}/grant";
const HOUSEHOLD_FEED_GET: &str = "GET /v1/households/{householdId}/changes";
const HOUSEHOLD_FEED_POST: &str = "POST /v1/households/{householdId}/changes";
const MEMORY_FEED_GET: &str = "GET /v1/memory/scopes/{scopeId}/changes";
const MEMORY_FEED_POST: &str = "POST /v1/memory/scopes/{scopeId}/changes";
const SYNC_START: &str = "PUT /v1/memory/sync-sessions/{syncId}";
const SYNC_GET: &str = "GET /v1/memory/sync-sessions/{syncId}";
const SYNC_ABORT: &str = "DELETE /v1/memory/sync-sessions/{syncId}";
const CHUNK_PUT: &str = "PUT /v1/memory/sync-sessions/{syncId}/chunks/{chunkId}";
const CHUNK_GET: &str = "GET /v1/memory/sync-sessions/{syncId}/chunks/{chunkId}";
const SYNC_COMMIT: &str = "POST /v1/memory/sync-sessions/{syncId}/commit";
const SNAPSHOT_GET: &str = "GET /v1/memory/scopes/{scopeId}/snapshot";
const SCOPE_GET: &str = "GET /v1/memory/scopes/{scopeId}";
const SCOPE_LIST: &str = "GET /v1/memory/scopes";
const KEYS_GET: &str = "GET /v1/crypto/scopes/{scopeId}/keys";
const KEYS_PUT: &str = "PUT /v1/crypto/scopes/{scopeId}/epochs/{epoch}";

pub(crate) fn is_request(event: &Value) -> bool {
    matches!(
        event["routeKey"].as_str(),
        Some(
            ACCOUNT_ENROLL
                | ACCOUNT_LIST
                | ACCOUNT_REVOKE
                | DEVICE_STATUS
                | DEVICE_APPROVE
                | DEVICE_REVOKE
                | HOUSEHOLD_FEED_GET
                | HOUSEHOLD_FEED_POST
                | MEMORY_FEED_GET
                | MEMORY_FEED_POST
                | SYNC_START
                | SYNC_GET
                | SYNC_ABORT
                | CHUNK_PUT
                | CHUNK_GET
                | SYNC_COMMIT
                | SNAPSHOT_GET
                | SCOPE_GET
                | SCOPE_LIST
                | KEYS_GET
                | KEYS_PUT
                | generation::SUBMIT
                | generation::STATUS
                | generation::RESULTS
                | push::PUT
                | push::DELETE
                | erasure::PROFILE
                | erasure::HOUSEHOLD
                | erasure::SCOPE
                | erasure::STATUS
        )
    )
}

pub(crate) fn allowed_actor(user: &str, now: u64) -> Result<bool, Failure> {
    let expires = env::var("LIFECYCLE_DEV_ACTORS_EXPIRE_AT")
        .ok()
        .and_then(|value| value.parse::<u64>().ok())
        .ok_or(Failure::NotFound)?;
    if !(1..=72 * 60 * 60).contains(&expires.saturating_sub(now)) {
        return Ok(false);
    }
    queued_actor(user)
}

pub(crate) fn queued_actor(user: &str) -> Result<bool, Failure> {
    let allowed = env::var("LIFECYCLE_DEV_ACTORS").map_err(|_| Failure::NotFound)?;
    Ok(opaque_user_id(user) && allowed.split(',').any(|actor| actor == user))
}

pub(crate) async fn dispatch(
    event: &Value,
    store: &Store,
    user: &str,
    now: u64,
) -> Result<Value, Failure> {
    if !allowed_actor(user, now)? {
        return Err(Failure::NotFound);
    }
    let origin = env::var("LIFECYCLE_ORIGIN").map_err(|_| Failure::NotFound)?;
    let route = event["routeKey"].as_str().ok_or(Failure::InvalidRequest)?;
    let context = Request {
        event,
        user,
        now,
        origin: &origin,
        route,
    };
    if erasure::is_delete(route) {
        return erasure::accept(store, &context).await;
    }
    if !store.has_profile(user).await? {
        return Err(Failure::NotFound);
    }
    match route {
        ACCOUNT_ENROLL => {
            context.no_query()?;
            accounts::enroll(store, &context, context.id("id")?).await
        }
        ACCOUNT_LIST => {
            context.empty_body()?;
            accounts::list(store, &context).await
        }
        ACCOUNT_REVOKE => {
            context.no_query()?;
            context.empty_body()?;
            accounts::revoke(store, &context, context.id("id")?).await
        }
        DEVICE_STATUS => {
            households::status(
                store,
                &context,
                context.id("householdId")?,
                context.id("id")?,
            )
            .await
        }
        DEVICE_APPROVE => {
            households::approve(
                store,
                &context,
                context.id("householdId")?,
                context.id("id")?,
            )
            .await
        }
        DEVICE_REVOKE => {
            households::revoke(
                store,
                &context,
                context.id("householdId")?,
                context.id("id")?,
            )
            .await
        }
        HOUSEHOLD_FEED_GET | HOUSEHOLD_FEED_POST => {
            let household = context.id("householdId")?;
            let scope = households::scope_id(store, household).await?;
            if route == HOUSEHOLD_FEED_GET {
                feed::list(store, &context, &scope, Some(household)).await
            } else {
                feed::append(store, &context, &scope, Some(household)).await
            }
        }
        MEMORY_FEED_GET => feed::list(store, &context, context.id("scopeId")?, None).await,
        MEMORY_FEED_POST => feed::append(store, &context, context.id("scopeId")?, None).await,
        SYNC_START => sessions::start(store, &context, context.id("syncId")?).await,
        SYNC_GET => sessions::status(store, &context, context.id("syncId")?).await,
        SYNC_ABORT => sessions::abort(store, &context, context.id("syncId")?).await,
        CHUNK_PUT => {
            sessions::put_chunk(
                store,
                &context,
                context.id("syncId")?,
                context.id("chunkId")?,
            )
            .await
        }
        CHUNK_GET => {
            sessions::read_chunk(
                store,
                &context,
                context.id("syncId")?,
                context.id("chunkId")?,
            )
            .await
        }
        SYNC_COMMIT => sessions::commit(store, &context, context.id("syncId")?).await,
        SNAPSHOT_GET => sessions::snapshot(store, &context, context.id("scopeId")?).await,
        SCOPE_GET => sessions::scope_status(store, &context, context.id("scopeId")?).await,
        SCOPE_LIST => sessions::list_scopes(store, &context).await,
        generation::SUBMIT | generation::STATUS | generation::RESULTS => {
            generation::dispatch(store, &context, context.id("scopeId")?).await
        }
        push::PUT | push::DELETE => {
            push::registration(store, &context, context.id("deviceId")?).await
        }
        KEYS_GET => scopes::get_keys(store, &context, context.id("scopeId")?).await,
        KEYS_PUT => {
            let epoch = context.event["pathParameters"]["epoch"]
                .as_str()
                .and_then(|value| value.parse::<u64>().ok())
                .filter(|value| *value > 0)
                .ok_or(Failure::InvalidRequest)?;
            scopes::put_epoch(store, &context, context.id("scopeId")?, epoch).await
        }
        _ => Err(Failure::InvalidRequest),
    }
}

pub(crate) struct Request<'a> {
    pub event: &'a Value,
    pub user: &'a str,
    pub now: u64,
    pub origin: &'a str,
    pub route: &'a str,
}

impl Request<'_> {
    pub fn proof(&self) -> Result<proof::Proof, Failure> {
        proof::verify(self.event, self.origin, self.now)
    }

    pub fn id(&self, name: &str) -> Result<&str, Failure> {
        self.event["pathParameters"][name]
            .as_str()
            .filter(|value| canonical_uuid(value))
            .ok_or(Failure::InvalidRequest)
    }

    pub fn mutation<'a>(&'a self, target: &'a str, hash: &'a str) -> Result<Mutation<'a>, Failure> {
        let id = header(self.event, "idempotency-key")?
            .filter(|value| canonical_uuid(value))
            .ok_or(Failure::InvalidRequest)?;
        Ok(Mutation {
            user: self.user,
            route: self.route,
            target,
            id,
            hash,
            now: self.now,
        })
    }

    pub fn revision(&self) -> Result<u64, Failure> {
        let tag = header(self.event, "if-match")?.ok_or(Failure::PreconditionRequired)?;
        crate::preferences::etag_revision(tag).ok_or(Failure::InvalidRequest)
    }

    pub fn fingerprint(&self) -> Result<String, Failure> {
        let method = self.event["requestContext"]["http"]["method"]
            .as_str()
            .ok_or(Failure::InvalidRequest)?;
        let path = self.event["rawPath"]
            .as_str()
            .ok_or(Failure::InvalidRequest)?;
        let digest = proof::request_digest(self.event)?;
        Ok(proof::digest(
            format!("{method}\n{path}\n{digest}").as_bytes(),
        ))
    }

    pub fn recent_authentication(&self) -> Result<(), Failure> {
        let claim = &self.event["requestContext"]["authorizer"]["jwt"]["claims"]["auth_time"];
        let signed_in_at = claim
            .as_u64()
            .or_else(|| claim.as_str().and_then(|s| s.parse::<u64>().ok()));
        if signed_in_at.is_some_and(|at| at <= self.now && self.now - at <= 300) {
            Ok(())
        } else {
            Err(Failure::ReauthenticationRequired)
        }
    }

    pub fn empty_body(&self) -> Result<(), Failure> {
        if self.event["body"].is_null() || self.event["body"].as_str() == Some("") {
            Ok(())
        } else {
            Err(Failure::InvalidRequest)
        }
    }

    pub fn no_query(&self) -> Result<(), Failure> {
        let query = &self.event["queryStringParameters"];
        if query.is_null() || query.as_object().is_some_and(|values| values.is_empty()) {
            Ok(())
        } else {
            Err(Failure::InvalidRequest)
        }
    }

    pub fn json_body(&self) -> Result<&str, Failure> {
        self.json_body_limit(MAX_BODY_BYTES)
    }

    pub fn json_body_limit(&self, limit: usize) -> Result<&str, Failure> {
        let media = header(self.event, "content-type")?.ok_or(Failure::UnsupportedMediaType)?;
        if !media
            .split(';')
            .next()
            .is_some_and(|value| value.trim().eq_ignore_ascii_case("application/json"))
        {
            return Err(Failure::UnsupportedMediaType);
        }
        let body = self.event["body"].as_str().ok_or(Failure::InvalidRequest)?;
        if body.len() > limit {
            return Err(Failure::RequestTooLarge);
        }
        Ok(body)
    }

    pub fn page(&self) -> Result<(usize, Option<String>), Failure> {
        let query = &self.event["queryStringParameters"];
        let mut limit = 20;
        let mut cursor = None;
        if query.is_null() {
            return Ok((limit, cursor));
        }
        for (key, value) in query.as_object().ok_or(Failure::InvalidRequest)? {
            let value = value.as_str().ok_or(Failure::InvalidRequest)?;
            match key.as_str() {
                "limit" => {
                    limit = value
                        .parse::<usize>()
                        .ok()
                        .filter(|n| (1..=100).contains(n))
                        .ok_or(Failure::InvalidRequest)?
                }
                "cursor" => {
                    if value.len() > 1024 {
                        return Err(Failure::InvalidRequest);
                    }
                    let decoded = URL_SAFE_NO_PAD
                        .decode(value)
                        .map_err(|_| Failure::InvalidRequest)?;
                    let (actor, id): (String, String) =
                        serde_json::from_slice(&decoded).map_err(|_| Failure::InvalidRequest)?;
                    if actor != self.user || !canonical_uuid(&id) {
                        return Err(Failure::InvalidRequest);
                    }
                    cursor = Some(id);
                }
                _ => return Err(Failure::InvalidRequest),
            }
        }
        Ok((limit, cursor))
    }

    pub fn cursor(&self, last: &str) -> String {
        URL_SAFE_NO_PAD.encode(json!([self.user, last]).to_string())
    }
}

pub(crate) fn etag(mut reply: Value, revision: u64) -> Value {
    reply["headers"]["etag"] = json!(format!("\"{revision}\""));
    reply
}

pub(crate) fn decoded_size(
    encoded: &str,
    minimum: usize,
    maximum: usize,
) -> Result<Vec<u8>, Failure> {
    if encoded.len() > maximum.saturating_mul(4).div_ceil(3) {
        return Err(Failure::RequestTooLarge);
    }
    let bytes = URL_SAFE_NO_PAD
        .decode(encoded)
        .map_err(|_| Failure::InvalidRequest)?;
    if bytes.len() < minimum || bytes.len() > maximum {
        return Err(Failure::InvalidRequest);
    }
    Ok(bytes)
}
