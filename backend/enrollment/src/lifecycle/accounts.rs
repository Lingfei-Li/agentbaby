use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::{
    Failure, Store, canonical_uuid, decode, decode_32, response,
    store::protocol::{Document, Key, Receipt},
};

use super::{Request, proof::Proof};

const MAX_RECIPIENTS: usize = 64;

#[derive(Clone, Default, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Account {
    pub active: BTreeMap<String, Device>,
    pub recovery: Option<Recovery>,
    pub revocation: u64,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct Recovery {
    pub recipient_id: String,
    pub signing_key: String,
    pub wrapping_key: String,
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Device {
    pub id: String,
    pub user_id: String,
    pub status: String,
    pub revision: u64,
    pub signing_key: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub wrapping_key: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub scope_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub grant_version: Option<u64>,
}

impl Device {
    pub(crate) fn approved(&self) -> bool {
        self.status == "approved"
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub(crate) struct SignedBinding {
    pub binding: Binding,
    signature: String,
}

// RFC 8785 object key order. All strings in this object are validated wire identifiers.
#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct Binding {
    pub device_id: String,
    expires_at: u64,
    pub purpose: String,
    pub scope_id: Option<String>,
    pub signing_key: String,
    pub user_id: String,
    version: u64,
    pub wrapping_key: String,
}

impl SignedBinding {
    pub(crate) fn validate(
        &self,
        user: &str,
        id: &str,
        scope: Option<&str>,
    ) -> Result<(), Failure> {
        let binding = &self.binding;
        if binding.version != 1
            || binding.user_id != user
            || binding.device_id != id
            || binding.scope_id.as_deref() != scope
            || binding.purpose
                != if scope.is_some() {
                    "household"
                } else {
                    "account"
                }
        {
            return Err(Failure::InvalidProof);
        }
        validate_pair(&binding.signing_key, &binding.wrapping_key)?;
        let canonical = serde_json::to_vec(binding).map_err(|_| Failure::InvalidRequest)?;
        super::proof::verify_signature(&binding.signing_key, &canonical, &self.signature)
    }

    pub(crate) fn fresh(&self, now: u64) -> Result<(), Failure> {
        let expires = self.binding.expires_at;
        if expires <= now || expires.saturating_sub(now) > 300 {
            return Err(Failure::InvalidProof);
        }
        Ok(())
    }

    pub(crate) fn device(&self, scope: Option<&str>, grant_version: Option<u64>) -> Device {
        let binding = &self.binding;
        Device {
            id: binding.device_id.clone(),
            user_id: binding.user_id.clone(),
            status: "approved".into(),
            revision: 1,
            signing_key: binding.signing_key.clone(),
            wrapping_key: Some(binding.wrapping_key.clone()),
            scope_id: scope.map(str::to_owned),
            grant_version,
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
struct Enrollment {
    mode: Mode,
    candidate: SignedBinding,
    recovery_kit: Option<Recovery>,
}

#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "lowercase")]
enum Mode {
    Bootstrap,
    Pair,
    Recover,
}

pub(crate) fn account_key(user: &str) -> Key {
    Key::new(format!("USER#{user}"), "TRUST#ACCOUNT")
}

pub(crate) fn device_key(user: &str, id: &str) -> Key {
    Key::new(format!("USER#{user}"), format!("TRUST#DEVICE#{id}"))
}

fn used_key(user: &str, key: &str) -> Key {
    Key::new(format!("USER#{user}"), format!("TRUST#USED#{key}"))
}

pub(crate) fn account_proof(account: &Account, proof: &Proof) -> Result<(), Failure> {
    if account
        .active
        .get(&proof.device)
        .is_some_and(|device| device.signing_key == proof.key)
    {
        Ok(())
    } else {
        Err(Failure::InvalidProof)
    }
}

fn validate_pair(signing: &str, wrapping: &str) -> Result<(), Failure> {
    let public = decode_32(signing)?;
    let dh = decode_32(wrapping)?;
    if public == dh || public == [0; 32] || dh == [0; 32] {
        return Err(Failure::InvalidRequest);
    }
    Ok(())
}

pub(crate) async fn account_record(
    store: &Store,
    user: &str,
) -> Result<Document<Account>, Failure> {
    store
        .protocol_get(&account_key(user))
        .await?
        .ok_or(Failure::NotFound)
}

pub(crate) async fn enroll(
    store: &Store,
    context: &Request<'_>,
    id: &str,
) -> Result<Value, Failure> {
    let input: Enrollment = decode(context.json_body()?)?;
    input.candidate.validate(context.user, id, None)?;
    let key = account_key(context.user);
    let old = store.protocol_get::<Account>(&key).await?;
    let expected = old.as_ref().map(|doc| doc.version);
    let mut account = old.map_or_else(Account::default, |doc| doc.data);
    let proof = context.proof()?;
    match input.mode {
        Mode::Bootstrap => {
            context.recent_authentication()?;
            if proof.device != id || proof.key != input.candidate.binding.signing_key {
                return Err(Failure::InvalidProof);
            }
            if expected.is_some() {
                account_proof(&account, &proof)?;
            }
        }
        Mode::Pair => account_proof(&account, &proof)?,
        Mode::Recover => {
            context.recent_authentication()?;
            if proof.device != id
                || !account
                    .recovery
                    .as_ref()
                    .is_some_and(|kit| kit.signing_key == proof.key)
            {
                return Err(Failure::InvalidProof);
            }
        }
    }
    if input.recovery_kit.is_some() && input.mode != Mode::Bootstrap {
        return Err(Failure::InvalidRequest);
    }
    store.reserve_proof(&proof, context.now).await?;
    let fingerprint = context.fingerprint()?;
    let operation = context.mutation(id, &fingerprint)?;
    if let Some(receipt) = store.protocol_receipt::<Device>(&operation).await? {
        return Ok(device_reply(receipt));
    }
    if input.mode == Mode::Bootstrap && expected.is_some() {
        return Err(Failure::StateConflict);
    }
    input.candidate.fresh(context.now)?;
    if account
        .recovery
        .as_ref()
        .is_some_and(|kit| kit.recipient_id == id)
    {
        return Err(Failure::StateConflict);
    }
    let device = input.candidate.device(None, None);
    let mut writes = vec![
        store.protocol_profile_check(context.user)?,
        store.protocol_write(&device_key(context.user, id), None, &device)?,
        store.protocol_write(&used_key(context.user, &device.signing_key), None, &true)?,
        store.protocol_write(
            &used_key(
                context.user,
                device
                    .wrapping_key
                    .as_deref()
                    .ok_or(Failure::InvalidRequest)?,
            ),
            None,
            &true,
        )?,
    ];
    if let Some(kit) = input.recovery_kit {
        validate_pair(&kit.signing_key, &kit.wrapping_key)?;
        if !canonical_uuid(&kit.recipient_id) || kit.recipient_id == id {
            return Err(Failure::InvalidRequest);
        }
        writes.push(store.protocol_write(
            &used_key(context.user, &kit.signing_key),
            None,
            &true,
        )?);
        writes.push(store.protocol_write(
            &used_key(context.user, &kit.wrapping_key),
            None,
            &true,
        )?);
        account.recovery = Some(kit);
    }
    let recipients = account.active.len() + usize::from(account.recovery.is_some());
    if recipients >= MAX_RECIPIENTS {
        return Err(Failure::StateConflict);
    }
    account.active.insert(id.to_owned(), device.clone());
    writes.push(store.protocol_write(&key, expected, &account)?);
    let receipt = Receipt {
        status: 201,
        data: device,
    };
    if store.protocol_commit(&operation, &receipt, writes).await? {
        return Ok(device_reply(receipt));
    }
    let latest = account_record(store, context.user).await?;
    if input.mode != Mode::Recover {
        account_proof(&latest.data, &proof)?;
    }
    store
        .protocol_receipt::<Device>(&operation)
        .await?
        .map(device_reply)
        .ok_or(Failure::StateConflict)
}

pub(crate) async fn list(store: &Store, context: &Request<'_>) -> Result<Value, Failure> {
    let proof = context.proof()?;
    let account = account_record(store, context.user).await?;
    account_proof(&account.data, &proof)?;
    store.reserve_proof(&proof, context.now).await?;
    let current = account_record(store, context.user).await?;
    account_proof(&current.data, &proof)?;
    let (limit, cursor) = context.page()?;
    let mut devices = current
        .data
        .active
        .into_values()
        .filter(|device| cursor.as_ref().is_none_or(|after| device.id > *after));
    let items = devices.by_ref().take(limit).collect::<Vec<_>>();
    let next = devices
        .next()
        .and_then(|_| items.last())
        .map(|device| context.cursor(&device.id));
    Ok(response(200, json!({"items":items,"nextCursor":next})))
}

pub(crate) async fn revoke(
    store: &Store,
    context: &Request<'_>,
    id: &str,
) -> Result<Value, Failure> {
    let mut account = account_record(store, context.user).await?;
    let proof = context.proof()?;
    if account
        .data
        .recovery
        .as_ref()
        .is_some_and(|kit| kit.signing_key == proof.key)
    {
        context.recent_authentication()?;
    } else {
        account_proof(&account.data, &proof)?;
    }
    store.reserve_proof(&proof, context.now).await?;
    let fingerprint = context.fingerprint()?;
    let operation = context.mutation(id, &fingerprint)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&operation).await? {
        let revision = receipt.data["revision"]
            .as_u64()
            .ok_or(Failure::Unavailable)?;
        return Ok(super::etag(
            response(receipt.status, receipt.data),
            revision,
        ));
    }
    let expected = context.revision()?;
    let mut device = store
        .protocol_get::<Device>(&device_key(context.user, id))
        .await?
        .ok_or(Failure::NotFound)?;
    if expected != device.data.revision {
        return Err(Failure::PreconditionFailed);
    }
    if !device.data.approved() {
        return Err(Failure::StateConflict);
    }
    if account.data.active.len() == 1 && account.data.recovery.is_none() {
        return Err(Failure::StateConflict);
    }
    account.data.active.remove(id);
    account.data.revocation += 1;
    device.data.status = "revoked".into();
    device.data.revision += 1;
    let receipt = Receipt {
        status: 200,
        data: json!({"id":id,"status":"revoked","revision":device.data.revision,"rotationRequired":true}),
    };
    let mut writes = vec![
        store.protocol_profile_check(context.user)?,
        store.protocol_write(
            &account_key(context.user),
            Some(account.version),
            &account.data,
        )?,
        store.protocol_write(
            &device_key(context.user, id),
            Some(device.version),
            &device.data,
        )?,
    ];
    writes.push(super::push::detach(store, context.user, id).await?);
    if store.protocol_commit(&operation, &receipt, writes).await? {
        return Ok(super::etag(
            response(200, receipt.data),
            device.data.revision,
        ));
    }
    Err(Failure::PreconditionFailed)
}

fn device_reply(receipt: Receipt<Device>) -> Value {
    let revision = receipt.data.revision;
    super::etag(response(receipt.status, json!(receipt.data)), revision)
}
