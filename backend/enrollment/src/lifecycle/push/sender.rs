use std::{env, sync::Arc, time::Duration};

use aws_lc_rs::signature::{ECDSA_P256_SHA256_FIXED_SIGNING, EcdsaKeyPair};
use base64::engine::general_purpose::STANDARD;
use futures_util::{StreamExt, stream};
use tokio::{sync::Mutex, time::Instant};

use super::*;
use crate::{canonical_uuid, lifecycle::scopes, store::protocol::Document};

const COALESCE_SECONDS: u64 = 20;
const LEASE_SECONDS: u64 = 15;
const JWT_CACHE_SECONDS: u64 = 45 * 60;
const PAYLOAD: &str = r#"{"aps":{"content-available":1}}"#;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Credential {
    team_id: String,
    key_id: String,
    topic: String,
    private_key_der: String,
}

pub(crate) struct Transport {
    http: reqwest::Client,
    model: reqwest::Client,
    provider: Mutex<Option<(u64, Arc<Provider>)>>,
}

impl Transport {
    pub(crate) fn new() -> Result<Self, reqwest::Error> {
        let http = reqwest::Client::builder()
            .http2_prior_knowledge()
            .https_only(true)
            .no_proxy()
            .retry(reqwest::retry::never())
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(5))
            .build()?;
        let model = reqwest::Client::builder()
            .https_only(true)
            .no_proxy()
            .retry(reqwest::retry::never())
            .redirect(reqwest::redirect::Policy::none())
            .build()?;
        Ok(Self {
            http,
            model,
            provider: Mutex::new(None),
        })
    }

    async fn provider(&self, now: u64) -> Result<Arc<Provider>, Failure> {
        let mut cache = self.provider.lock().await;
        if let Some((expires, provider)) = &*cache
            && now < *expires
        {
            return Ok(provider.clone());
        }
        let provider = Arc::new(Provider::load(now).await?);
        *cache = Some((now + JWT_CACHE_SECONDS, provider.clone()));
        Ok(provider)
    }
}

struct Provider {
    topic: String,
    authorization: String,
    key: LessSafeKey,
}

#[derive(Deserialize, Serialize)]
struct Delivery {
    registration_id: String,
    version: u64,
}

enum Outcome {
    Sent,
    Invalid,
    Retry,
}

pub(crate) async fn worker(
    store: &Store,
    transport: &Transport,
    event: &Value,
    now: u64,
) -> Result<Value, Failure> {
    let records = event["Records"].as_array().ok_or(Failure::InvalidRequest)?;
    let mut failed = Vec::new();
    for record in records {
        let message = record["messageId"]
            .as_str()
            .ok_or(Failure::InvalidRequest)?;
        let body = record["body"].as_str().ok_or(Failure::InvalidRequest)?;
        let decoded = serde_json::from_str::<String>(body).ok();
        let id = decoded.as_deref().unwrap_or(body);
        if !opaque_user_id(id) || handle(store, transport, id, now).await.is_err() {
            failed.push(json!({"itemIdentifier": message}));
        }
    }
    Ok(json!({"batchItemFailures": failed}))
}

async fn handle(store: &Store, transport: &Transport, id: &str, now: u64) -> Result<(), Failure> {
    if crate::lifecycle::generation::work(store, &transport.model, id, now).await? || !enabled() {
        return Ok(());
    }
    let provider = transport.provider(now).await?;
    fanout(store, &transport.http, &provider, id, now).await
}

async fn fanout(
    store: &Store,
    client: &reqwest::Client,
    provider: &Provider,
    id: &str,
    now: u64,
) -> Result<(), Failure> {
    let Some(intent) = store.protocol_get::<Intent>(&Key::new(INTENTS, id)).await? else {
        return Ok(());
    };
    let intent = intent.data;
    if intent.expires <= now {
        return Ok(());
    }
    let state = match scopes::raw_scope(store, &intent.scope).await {
        Ok(state) => state.data,
        Err(Failure::NotFound) => return Ok(()),
        Err(error) => return Err(error),
    };
    if state.epoch != intent.epoch || state.rotation_required {
        return Ok(());
    }
    let devices = if state.household.is_some() {
        state
            .devices
            .into_values()
            .map(|grant| grant.device)
            .collect()
    } else {
        match accounts::account_record(store, &state.owner).await {
            Ok(account) => account.data.active.into_values().collect::<Vec<_>>(),
            Err(Failure::NotFound) => return Ok(()),
            Err(error) => return Err(error),
        }
    };
    let started = Instant::now();
    let outcomes = stream::iter(&devices)
        .map(|device| {
            let now = now + started.elapsed().as_secs();
            attempt(store, client, provider, &intent, id, device, now)
        })
        .buffer_unordered(8)
        .collect::<Vec<_>>()
        .await;
    if outcomes.into_iter().any(|result| result.is_err()) {
        Err(Failure::Unavailable)
    } else {
        Ok(())
    }
}

async fn authorized(
    store: &Store,
    intent: &Intent,
    device: &accounts::Device,
    now: u64,
) -> Result<bool, Failure> {
    if !device.approved()
        || !canonical_uuid(&device.id)
        || !super::super::allowed_actor(&device.user_id, now).unwrap_or(false)
    {
        return Ok(false);
    }
    let account = match accounts::account_record(store, &device.user_id).await {
        Ok(account) => account.data,
        Err(Failure::NotFound) => return Ok(false),
        Err(error) => return Err(error),
    };
    let Some(approved) = account.active.get(&device.id) else {
        return Ok(false);
    };
    if approved.signing_key != device.signing_key || !approved.approved() {
        return Ok(false);
    }
    let ignored_event = Value::Null;
    let request = Request {
        event: &ignored_event,
        user: &device.user_id,
        now,
        origin: "",
        route: "",
    };
    let proof = proof::Proof {
        key: device.signing_key.clone(),
        device: device.id.clone(),
        thumbprint: String::new(),
        jti: String::new(),
        expires_at: 0,
    };
    let state = match scopes::access(store, &request, &intent.scope, &proof, false).await {
        Ok(state) => state,
        Err(Failure::NotFound | Failure::InvalidProof) => return Ok(false),
        Err(error) => return Err(error),
    };
    if state.scope.epoch != intent.epoch || state.scope.rotation_required {
        return Ok(false);
    }
    scopes::has_wrap(store, &state, intent.epoch).await
}

async fn attempt(
    store: &Store,
    client: &reqwest::Client,
    provider: &Provider,
    intent: &Intent,
    id: &str,
    device: &accounts::Device,
    now: u64,
) -> Result<(), Failure> {
    let slot = device_slot(&device.user_id, &device.id);
    let Some(mut registration) = store.protocol_get::<Registration>(&slot).await? else {
        return Ok(());
    };
    if registration.data.expires <= now
        || registration.data.token_ciphertext.is_none()
        || !authorized(store, intent, device, now).await?
    {
        return Ok(());
    }
    let receipt = Key::new(
        format!("PUSH-DELIVERY#{id}"),
        proof::digest(format!("{}\n{}", device.user_id, device.id).as_bytes()),
    );
    let delivery = if let Some(record) = store.protocol_get::<Delivery>(&receipt).await? {
        record.data
    } else {
        registration.data.dirty = registration
            .data
            .dirty
            .checked_add(1)
            .ok_or(Failure::Unavailable)?;
        let delivery = Delivery {
            registration_id: registration.data.registration_id.clone(),
            version: registration.data.dirty,
        };
        let writes = vec![
            store.protocol_write_expiring(&receipt, None, &delivery, intent.expires)?,
            update(store, &slot, &registration)?,
        ];
        if !store.protocol_transact(writes).await? {
            return Err(Failure::StateConflict);
        }
        registration.version += 1;
        delivery
    };
    let current = &registration.data;
    if delivery.registration_id != current.registration_id || delivery.version <= current.delivered
    {
        return Ok(());
    }
    if now < current.send_after || now < current.lease_until {
        return Err(Failure::StateConflict);
    }
    registration.data.lease_until = now + LEASE_SECONDS;
    if !store
        .protocol_transact(vec![update(store, &slot, &registration)?])
        .await?
    {
        return Err(Failure::StateConflict);
    }
    let observed = registration.data.dirty;
    let registration_id = &registration.data.registration_id;
    let binding = associated_data(
        &device.user_id,
        &device.id,
        registration_id,
        registration.data.environment,
    );
    let token = open(
        registration
            .data
            .token_ciphertext
            .as_deref()
            .ok_or(Failure::Unavailable)?,
        &provider.key,
        &binding,
    )?;
    let unchanged = store
        .protocol_get::<Registration>(&slot)
        .await?
        .is_some_and(|row| {
            row.data.registration_id == *registration_id
                && row.data.token_ciphertext.is_some()
                && row.data.lease_until == registration.data.lease_until
        });
    let outcome = if unchanged && authorized(store, intent, device, now).await? {
        provider.send(client, &registration.data, &token).await
    } else {
        Outcome::Retry
    };
    let Some(mut current) = store.protocol_get::<Registration>(&slot).await? else {
        return Ok(());
    };
    if current.data.registration_id != *registration_id
        || current.data.token_ciphertext.is_none()
        || current.data.lease_until != registration.data.lease_until
    {
        return Ok(());
    }
    current.data.lease_until = 0;
    match outcome {
        Outcome::Sent => {
            current.data.delivered = observed;
            current.data.send_after = now + COALESCE_SECONDS;
        }
        Outcome::Invalid => {
            current.data.token_ciphertext = None;
        }
        Outcome::Retry => {
            if !store
                .protocol_transact(vec![update(store, &slot, &current)?])
                .await?
            {
                return Err(Failure::StateConflict);
            }
            return Err(Failure::Unavailable);
        }
    }
    if !store
        .protocol_transact(vec![update(store, &slot, &current)?])
        .await?
    {
        return Err(Failure::StateConflict);
    }
    Ok(())
}

fn update(
    store: &Store,
    slot: &Key,
    registration: &Document<Registration>,
) -> Result<TransactWriteItem, Failure> {
    store.protocol_write_expiring(
        slot,
        Some(registration.version),
        &registration.data,
        registration.data.expires,
    )
}

impl Provider {
    async fn load(now: u64) -> Result<Self, Failure> {
        let secret = env::var("LIFECYCLE_APNS_SECRET_ARN").map_err(|_| Failure::Unavailable)?;
        let secret = crate::lifecycle::secret::current(&secret).await?;
        let credential: Credential = decode(&secret)?;
        let authorization = credential.authorization(now)?;
        Ok(Self {
            topic: credential.topic,
            authorization,
            key: token_key()?,
        })
    }

    async fn send(
        &self,
        client: &reqwest::Client,
        registration: &Registration,
        token: &str,
    ) -> Outcome {
        let host = match registration.environment {
            Environment::Sandbox => "api.sandbox.push.apple.com",
            Environment::Production => "api.push.apple.com",
        };
        let response = client
            .post(format!("https://{host}/3/device/{token}"))
            .bearer_auth(&self.authorization)
            .header("apns-topic", &self.topic)
            .header("apns-push-type", "background")
            .header("apns-priority", "5")
            .header("apns-collapse-id", "agentbaby-sync")
            .header("apns-expiration", "0")
            .header("content-type", "application/json")
            .body(PAYLOAD)
            .send()
            .await;
        let Ok(response) = response else {
            return Outcome::Retry;
        };
        match response.status().as_u16() {
            200 => Outcome::Sent,
            400 | 410 => {
                let reason = response.json::<Value>().await.ok();
                match reason.as_ref().and_then(|v| v["reason"].as_str()) {
                    Some("Unregistered" | "BadDeviceToken" | "DeviceTokenNotForTopic") => {
                        Outcome::Invalid
                    }
                    _ => Outcome::Retry,
                }
            }
            _ => Outcome::Retry,
        }
    }
}

impl Credential {
    fn authorization(&self, now: u64) -> Result<String, Failure> {
        let key = STANDARD
            .decode(&self.private_key_der)
            .map_err(|_| Failure::Unavailable)?;
        let signer = EcdsaKeyPair::from_pkcs8(&ECDSA_P256_SHA256_FIXED_SIGNING, &key)
            .map_err(|_| Failure::Unavailable)?;
        let header = URL_SAFE_NO_PAD.encode(json!({"alg":"ES256","kid":self.key_id}).to_string());
        let claims = URL_SAFE_NO_PAD.encode(json!({"iss":self.team_id,"iat":now}).to_string());
        let input = format!("{header}.{claims}");
        let signature = signer
            .sign(&SystemRandom::new(), input.as_bytes())
            .map_err(|_| Failure::Unavailable)?;
        Ok(format!(
            "{input}.{}",
            URL_SAFE_NO_PAD.encode(signature.as_ref())
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn apns_wire_payload_is_only_a_silent_wake() {
        assert_eq!(
            serde_json::from_str::<Value>(PAYLOAD).unwrap(),
            json!({"aps": {"content-available": 1}})
        );
    }
}
