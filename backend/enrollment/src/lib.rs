mod lifecycle;
mod preferences;
mod reads;
mod store;

use std::{
    env,
    time::{SystemTime, UNIX_EPOCH},
};

use aws_sdk_dynamodb::{
    Client,
    config::{Credentials, Region, SharedHttpClient},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use lambda_runtime::{Error, LambdaEvent, run, service_fn};
use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use uuid::Uuid;

use store::{Proposal, Store};

const MAX_BODY_BYTES: usize = 4096;
const MAX_SUBJECT_BYTES: usize = 255;
const PROVISION: &str = "PUT /v1/users/me";
const CREATE: &str = "POST /v1/households";
const ISSUE: &str = "POST /v1/households/{householdId}/invites";
const CLAIM: &str = "POST /v1/households/{householdId}/devices/claims";

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
enum Failure {
    Unauthenticated,
    InvalidRequest,
    UserProfileRequired,
    UserProfileUnavailable,
    HouseholdUnavailable,
    HouseholdConflict,
    InviteUnavailable,
    InviteConflict,
    ClaimConflict,
    IdempotencyConflict,
    PreconditionFailed,
    PreconditionRequired,
    UnsupportedMediaType,
    RequestTooLarge,
    NotFound,
    ProofRequired,
    InvalidProof,
    StateConflict,
    RotationRequired,
    RecipientSetChanged,
    ResyncRequired,
    ReauthenticationRequired,
    Unavailable,
}

impl Failure {
    fn response(self) -> Value {
        let (status, code) = self.status_code();
        response(status, json!({"error": code}))
    }

    fn protocol_response(self) -> Value {
        let (status, code) = self.status_code();
        let code = if self == Self::Unavailable {
            "temporarily_unavailable"
        } else {
            code
        };
        response(status, json!({"error": {"code": code}}))
    }

    fn status_code(self) -> (u16, &'static str) {
        match self {
            Self::Unauthenticated => (401, "authentication_required"),
            Self::InvalidRequest => (400, "invalid_request"),
            Self::UserProfileRequired => (409, "user_profile_required"),
            Self::UserProfileUnavailable => (404, "user_profile_unavailable"),
            Self::HouseholdUnavailable => (404, "household_unavailable"),
            Self::HouseholdConflict => (409, "household_conflict"),
            Self::InviteUnavailable => (404, "invite_unavailable"),
            Self::InviteConflict => (409, "invite_conflict"),
            Self::ClaimConflict => (409, "claim_conflict"),
            Self::IdempotencyConflict => (409, "idempotency_conflict"),
            Self::PreconditionFailed => (412, "revision_mismatch"),
            Self::PreconditionRequired => (428, "precondition_required"),
            Self::UnsupportedMediaType => (415, "unsupported_media_type"),
            Self::RequestTooLarge => (413, "request_too_large"),
            Self::NotFound => (404, "not_found"),
            Self::ProofRequired => (403, "device_not_trusted"),
            Self::InvalidProof => (403, "device_not_trusted"),
            Self::StateConflict => (409, "state_conflict"),
            Self::RotationRequired => (409, "rotation_required"),
            Self::RecipientSetChanged => (409, "recipient_set_changed"),
            Self::ResyncRequired => (410, "resync_required"),
            Self::ReauthenticationRequired => (403, "recent_auth_required"),
            Self::Unavailable => (503, "enrollment_unavailable"),
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EmptyRequest {}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct NewHousehold {
    household_id: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct NewInvite {
    target_subject: String,
    invite_token: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct DeviceClaim {
    invite_token: String,
    device_id: String,
    signing_public_key: String,
}

async fn dispatch(event: &Value, store: &Store, issuer: &str, now: u64) -> Result<Value, Failure> {
    let claims = &event["requestContext"]["authorizer"]["jwt"]["claims"];
    if claims["iss"].as_str() != Some(issuer) || claims["token_use"].as_str() != Some("access") {
        return Err(Failure::Unauthenticated);
    }
    let subject = claims["sub"]
        .as_str()
        .filter(|subject| valid_subject(subject))
        .ok_or(Failure::Unauthenticated)?;
    let principal = user_id(issuer, subject);

    let route = event["routeKey"].as_str();
    if event["isBase64Encoded"] != false {
        return Err(Failure::InvalidRequest);
    }
    if lifecycle::is_request(event) {
        return lifecycle::dispatch(event, store, &principal, now).await;
    }
    if preferences::is_request(event) {
        if store.erasure_blocked(&principal).await? {
            return Err(Failure::NotFound);
        }
        return preferences::dispatch(event, store, &principal, now).await;
    }
    if let Some(route) = route.and_then(reads::Route::from_route_key) {
        if store.erasure_blocked(&principal).await? {
            return Err(Failure::NotFound);
        }
        return reads::dispatch(route, event, store, &principal).await;
    }
    if route == Some(PROVISION) {
        match &event["body"] {
            Value::Null => {}
            Value::String(body) if body.len() <= MAX_BODY_BYTES => {
                if !body.is_empty() {
                    decode::<EmptyRequest>(body)?;
                }
            }
            _ => return Err(Failure::InvalidRequest),
        }
        let created = store.provision_user(&principal).await?;
        return Ok(response(status(created), json!({"userId": principal})));
    }
    let body = event["body"]
        .as_str()
        .filter(|body| body.len() <= MAX_BODY_BYTES)
        .ok_or(Failure::InvalidRequest)?;
    match route {
        Some(CREATE) => {
            let input: NewHousehold = decode(body)?;
            if !canonical_uuid(&input.household_id) {
                return Err(Failure::InvalidRequest);
            }
            let created = store
                .create_household(&input.household_id, &principal)
                .await?;
            Ok(response(
                status(created),
                json!({"householdId": input.household_id, "role": "owner"}),
            ))
        }
        Some(ISSUE) => {
            let household = household_id(event)?;
            let input: NewInvite = decode(body)?;
            if !valid_subject(&input.target_subject) {
                return Err(Failure::InvalidRequest);
            }
            let digest = digest(&input.invite_token)?;
            let target = user_id(issuer, &input.target_subject);
            let (created, expires_at) = store
                .issue_invite(household, &principal, &target, &digest, now)
                .await?;
            Ok(response(
                status(created),
                json!({"householdId": household, "expiresAt": expires_at}),
            ))
        }
        Some(CLAIM) => {
            let household = household_id(event)?;
            let input: DeviceClaim = decode(body)?;
            if !canonical_uuid(&input.device_id) {
                return Err(Failure::InvalidRequest);
            }
            decode_32(&input.signing_public_key)?;
            let digest = digest(&input.invite_token)?;
            if store.erasure_blocked(&principal).await? {
                return Err(Failure::NotFound);
            }
            let created = store
                .claim_device(Proposal {
                    household,
                    user_id: &principal,
                    digest: &digest,
                    device: &input.device_id,
                    public_key: &input.signing_public_key,
                    now,
                })
                .await?;
            Ok(response(
                status(created),
                json!({"householdId": household, "deviceId": input.device_id, "status": store::PENDING}),
            ))
        }
        _ => Err(Failure::InvalidRequest),
    }
}

fn decode<T: serde::de::DeserializeOwned>(body: &str) -> Result<T, Failure> {
    if !body.trim_start().starts_with('{') {
        return Err(Failure::InvalidRequest);
    }
    serde_json::from_str(body).map_err(|_| Failure::InvalidRequest)
}

fn canonical_uuid(value: &str) -> bool {
    if value.len() != 36 {
        return false;
    }
    Uuid::parse_str(value).is_ok_and(|uuid| {
        uuid.get_version_num() == 4
            && uuid.get_variant() == uuid::Variant::RFC4122
            && uuid.to_string() == value
    })
}

fn household_id(event: &Value) -> Result<&str, Failure> {
    event["pathParameters"]["householdId"]
        .as_str()
        .filter(|value| canonical_uuid(value))
        .ok_or(Failure::InvalidRequest)
}

fn valid_subject(subject: &str) -> bool {
    !subject.is_empty()
        && subject.len() <= MAX_SUBJECT_BYTES
        && subject.bytes().all(|byte| (b' '..=b'~').contains(&byte))
}

fn decode_32(value: &str) -> Result<[u8; 32], Failure> {
    if value.len() != 43 {
        return Err(Failure::InvalidRequest);
    }
    URL_SAFE_NO_PAD
        .decode(value)
        .ok()
        .and_then(|bytes| bytes.try_into().ok())
        .ok_or(Failure::InvalidRequest)
}

fn digest(token: &str) -> Result<String, Failure> {
    Ok(hex::encode(Sha256::digest(decode_32(token)?)))
}

fn user_id(issuer: &str, subject: &str) -> String {
    let mut hash = Sha256::new();
    hash.update(issuer.as_bytes());
    hash.update([0]);
    hash.update(subject.as_bytes());
    hex::encode(hash.finalize())
}

fn opaque_user_id(value: &str) -> bool {
    value.len() == 64
        && value
            .bytes()
            .all(|byte| byte.is_ascii_digit() || (b'a'..=b'f').contains(&byte))
}

fn status(created: bool) -> u16 {
    if created { 201 } else { 200 }
}

fn response(status: u16, body: Value) -> Value {
    json!({
        "statusCode": status,
        "headers": {"content-type": "application/json", "cache-control": "no-store"},
        "body": body.to_string()
    })
}

fn configured_store(http: Option<SharedHttpClient>) -> Result<Store, Error> {
    let credentials = Credentials::new(
        env::var("AWS_ACCESS_KEY_ID")?,
        env::var("AWS_SECRET_ACCESS_KEY")?,
        Some(env::var("AWS_SESSION_TOKEN")?),
        None,
        "LambdaExecutionRole",
    );
    let config = aws_sdk_dynamodb::Config::builder()
        .behavior_version_latest()
        .region(Region::new(env::var("AWS_REGION")?))
        .credentials_provider(credentials);
    let config = match http {
        Some(http) => config.http_client(http),
        None => config,
    };
    Ok(Store::new(
        Client::from_conf(config.build()),
        env::var("ENROLLMENT_TABLE")?,
    )
    .with_erasure_ledger(env::var("LIFECYCLE_ERASURE_LEDGER").ok()))
}

pub struct Enrollment {
    store: Store,
    lifecycle_enabled: bool,
    erasure_enabled: bool,
}

impl Enrollment {
    pub fn configured(http: SharedHttpClient) -> Result<Self, Error> {
        Ok(Self {
            store: configured_store(Some(http))?,
            lifecycle_enabled: env::var("LIFECYCLE_ENABLED").as_deref() == Ok("1"),
            erasure_enabled: env::var("LIFECYCLE_ERASURE_ENABLED").as_deref() == Ok("1"),
        })
    }

    pub async fn prime_dynamo(&self) {
        let start = std::time::Instant::now();
        let ok = tokio::time::timeout(std::time::Duration::from_secs(1), self.store.prime())
            .await
            .is_ok_and(|result| result.is_ok());
        eprintln!(
            "{}",
            json!({
                "event": "api_init", "stage": "dynamodb.prime",
                "ok": ok, "duration_ms": start.elapsed().as_secs_f64() * 1000.0
            })
        );
    }

    pub fn is_request(&self, event: &Value) -> bool {
        let Some(route) = event["routeKey"].as_str() else {
            return false;
        };
        if lifecycle::erasure::is_delete(route) || route == lifecycle::erasure::STATUS {
            return self.erasure_enabled;
        }
        matches!(route, PROVISION | CREATE | ISSUE | CLAIM)
            || reads::Route::from_route_key(route).is_some()
            || preferences::is_request(event)
            || (self.lifecycle_enabled && lifecycle::is_request(event))
    }

    pub async fn handle(
        &self,
        event: LambdaEvent<Value>,
        limiter: &agentbaby_rate_limit::Limiter,
        issuer: &str,
    ) -> Result<Value, Error> {
        let store = &self.store;
        let protocol =
            preferences::is_request(&event.payload) || lifecycle::is_request(&event.payload);
        let erase_status = event.payload["routeKey"].as_str() == Some(lifecycle::erasure::STATUS);
        let admission = if erase_status {
            let pepper = env::var("RATE_GUEST_PEPPER")?;
            limiter
                .admit_public(&event.payload, pepper.as_bytes())
                .await
        } else {
            limiter.admit_verified(&event.payload, issuer).await
        };
        if let Err(error) = admission {
            return Ok(if protocol {
                error.respond(|code| {
                    let code = if code == "rate_limiter_unavailable" {
                        "temporarily_unavailable"
                    } else {
                        code
                    };
                    json!({"error":{"code":code}})
                })
            } else {
                error.reply()
            });
        }
        let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
        let result = if erase_status {
            lifecycle::erasure::poll(store, &event.payload, now).await
        } else {
            dispatch(&event.payload, store, issuer, now).await
        };
        Ok(result.unwrap_or_else(|failure| {
            if protocol {
                failure.protocol_response()
            } else {
                failure.response()
            }
        }))
    }
}

pub async fn run_worker() -> Result<(), Error> {
    let store = configured_store(None)?;
    if env::var("LIFECYCLE_ERASURE_WORKER").as_deref() == Ok("1") {
        return run(service_fn(|_event: LambdaEvent<Value>| {
            let store = &store;
            async move {
                lifecycle::erasure::worker(store)
                    .await
                    .map_err(|_| std::io::Error::other("Erasure worker unavailable"))
            }
        }))
        .await;
    }
    if env::var("LIFECYCLE_PUSH_WORKER").as_deref() == Ok("1") {
        let provider = lifecycle::push::sender::Transport::new()?;
        return run(service_fn(|event: LambdaEvent<Value>| {
            let (store, provider) = (&store, &provider);
            async move {
                let now = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
                lifecycle::push::sender::worker(store, provider, &event.payload, now)
                    .await
                    .map_err(|_| -> Error {
                        std::io::Error::other("Change delivery unavailable").into()
                    })
            }
        }))
        .await;
    }
    Err(std::io::Error::other("No enrollment worker configured").into())
}

#[cfg(test)]
mod tests;
