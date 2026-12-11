use std::env;

use aws_lc_rs::{
    aead::{AES_256_GCM, Aad, LessSafeKey, Nonce, UnboundKey},
    rand::{SecureRandom, SystemRandom},
};
use aws_sdk_dynamodb::types::TransactWriteItem;
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::{
    Failure, Store, decode, opaque_user_id, response,
    store::protocol::{Key, Receipt},
};

use super::{Request, accounts, proof};

pub(crate) mod sender;

pub(crate) const PUT: &str = "PUT /v1/users/me/devices/{deviceId}/push-registration";
pub(crate) const DELETE: &str = "DELETE /v1/users/me/devices/{deviceId}/push-registration";
const INTENTS: &str = "PUSH-INTENT";
const INTENT_SECONDS: u64 = 24 * 60 * 60;
const REGISTRATION_SECONDS: u64 = 30 * 24 * 60 * 60;

#[derive(Clone, Copy, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
enum Environment {
    Sandbox,
    Production,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Token {
    token: String,
    environment: Environment,
}

#[derive(Clone, Deserialize, Serialize)]
struct Registration {
    registration_id: String,
    token_ciphertext: Option<String>,
    environment: Environment,
    expires: u64,
    dirty: u64,
    delivered: u64,
    #[serde(default)]
    lease_until: u64,
    send_after: u64,
}

#[derive(Deserialize, Serialize)]
struct Intent {
    scope: String,
    epoch: u64,
    expires: u64,
}

pub(crate) fn enabled() -> bool {
    env::var("LIFECYCLE_PUSH_ENABLED").as_deref() == Ok("1")
}

fn device_slot(user: &str, device: &str) -> Key {
    Key::new(format!("USER#{user}"), format!("PUSH#{device}"))
}

pub(crate) fn intent(
    store: &Store,
    scope: &str,
    origin: &str,
    operation: &str,
    epoch: u64,
    now: u64,
) -> Result<TransactWriteItem, Failure> {
    let id = proof::digest(format!("v1\n{origin}\n{scope}\n{operation}").as_bytes());
    let expires = now + INTENT_SECONDS;
    store.protocol_write_expiring(
        &Key::new(INTENTS, id),
        None,
        &Intent {
            scope: scope.to_owned(),
            epoch,
            expires,
        },
        expires,
    )
}

fn valid_token(token: &str) -> bool {
    (32..=256).contains(&token.len())
        && token.len().is_multiple_of(2)
        && token
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn token_key() -> Result<LessSafeKey, Failure> {
    let secret = env::var("LIFECYCLE_PUSH_TOKEN_KEY").map_err(|_| Failure::Unavailable)?;
    let secret = hex::decode(secret).map_err(|_| Failure::Unavailable)?;
    let key = UnboundKey::new(&AES_256_GCM, &secret).map_err(|_| Failure::Unavailable)?;
    Ok(LessSafeKey::new(key))
}

fn associated_data(
    user: &str,
    device: &str,
    registration: &str,
    environment: Environment,
) -> String {
    let name = match environment {
        Environment::Sandbox => "sandbox",
        Environment::Production => "production",
    };
    format!("agentbaby-apns-v1\n{user}\n{device}\n{registration}\n{name}")
}

fn seal(token: &str, key: &LessSafeKey, binding: &str) -> Result<String, Failure> {
    let mut nonce = [0; 12];
    SystemRandom::new()
        .fill(&mut nonce)
        .map_err(|_| Failure::Unavailable)?;
    let mut bytes = token.as_bytes().to_vec();
    key.seal_in_place_append_tag(
        Nonce::assume_unique_for_key(nonce),
        Aad::from(binding),
        &mut bytes,
    )
    .map_err(|_| Failure::Unavailable)?;
    Ok(URL_SAFE_NO_PAD.encode([nonce.as_slice(), &bytes].concat()))
}

fn open(ciphertext: &str, key: &LessSafeKey, binding: &str) -> Result<String, Failure> {
    let mut bytes = URL_SAFE_NO_PAD
        .decode(ciphertext)
        .map_err(|_| Failure::Unavailable)?;
    let (nonce, content) = bytes.split_at_mut_checked(12).ok_or(Failure::Unavailable)?;
    let nonce = Nonce::try_assume_unique_for_key(nonce).map_err(|_| Failure::Unavailable)?;
    let content = key
        .open_in_place(nonce, Aad::from(binding), content)
        .map_err(|_| Failure::Unavailable)?;
    std::str::from_utf8(content)
        .ok()
        .filter(|token| valid_token(token))
        .map(str::to_owned)
        .ok_or(Failure::Unavailable)
}

pub(crate) async fn registration(
    store: &Store,
    request: &Request<'_>,
    device: &str,
) -> Result<Value, Failure> {
    if !enabled() {
        return Err(Failure::NotFound);
    }
    request.no_query()?;
    let proof = request.proof()?;
    if proof.device != device {
        return Err(Failure::InvalidProof);
    }
    let account = accounts::account_record(store, request.user).await?;
    accounts::account_proof(&account.data, &proof)?;
    store.reserve_proof(&proof, request.now).await?;
    let hash = request.fingerprint()?;
    let mutation = request.mutation(device, &hash)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&mutation).await? {
        return Ok(registration_response(receipt.status));
    }
    let slot = device_slot(request.user, device);
    let previous = store.protocol_get::<Registration>(&slot).await?;
    let (token_ciphertext, environment) = if request.route == PUT {
        let input: Token = decode(request.json_body()?)?;
        if !valid_token(&input.token) {
            return Err(Failure::InvalidRequest);
        }
        let binding = associated_data(request.user, device, mutation.id, input.environment);
        (
            Some(seal(&input.token, &token_key()?, &binding)?),
            input.environment,
        )
    } else {
        request.empty_body()?;
        (None, Environment::Sandbox)
    };
    let expires = request.now + REGISTRATION_SECONDS;
    let new = Registration {
        registration_id: mutation.id.to_owned(),
        token_ciphertext,
        environment,
        expires,
        dirty: 0,
        delivered: 0,
        lease_until: 0,
        send_after: previous.as_ref().map_or(0, |row| row.data.send_after),
    };
    let receipt = Receipt {
        status: 204,
        data: Value::Null,
    };
    let actions = vec![
        store.protocol_profile_check(request.user)?,
        store.protocol_check(&accounts::account_key(request.user), Some(account.version))?,
        store.protocol_write_expiring(&slot, previous.map(|row| row.version), &new, expires)?,
    ];
    if store.protocol_commit(&mutation, &receipt, actions).await? {
        return Ok(registration_response(receipt.status));
    }
    if let Some(replay) = store.protocol_replay_after_race::<Value>(&mutation).await? {
        return Ok(registration_response(replay.status));
    }
    Err(Failure::StateConflict)
}

fn registration_response(status: u16) -> Value {
    if status == 204 {
        json!({"statusCode": 204, "headers": {"cache-control": "no-store"}})
    } else {
        response(status, Value::Null)
    }
}

pub(crate) async fn detach(
    store: &Store,
    user: &str,
    device: &str,
) -> Result<TransactWriteItem, Failure> {
    let key = device_slot(user, device);
    let Some(mut row) = store.protocol_get::<Registration>(&key).await? else {
        return store.protocol_check(&key, None);
    };
    if row.data.token_ciphertext.take().is_none() {
        return store.protocol_check(&key, Some(row.version));
    }
    store.protocol_write_expiring(&key, Some(row.version), &row.data, row.data.expires)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn token_ciphertext_binds_user_device_registration_and_environment() {
        let key = LessSafeKey::new(UnboundKey::new(&AES_256_GCM, &[4; 32]).unwrap());
        let token = "ab".repeat(32);
        let context = associated_data("alice", "phone", "v1", Environment::Sandbox);
        let ciphertext = seal(&token, &key, &context).unwrap();
        assert_eq!(open(&ciphertext, &key, &context), Ok(token));
        for context in [
            associated_data("bob", "phone", "v1", Environment::Sandbox),
            associated_data("alice", "tablet", "v1", Environment::Sandbox),
            associated_data("alice", "phone", "v2", Environment::Sandbox),
            associated_data("alice", "phone", "v1", Environment::Production),
        ] {
            assert_eq!(open(&ciphertext, &key, &context), Err(Failure::Unavailable));
        }
    }
}
