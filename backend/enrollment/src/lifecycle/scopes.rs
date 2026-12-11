use std::collections::{BTreeMap, BTreeSet};

use aws_sdk_dynamodb::types::TransactWriteItem;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

use crate::{
    Failure, Store, canonical_uuid, decode, decode_32, response,
    store::protocol::{Document, Key, Receipt},
};

use super::{
    Request,
    accounts::{self, Account, Device},
    etag,
    proof::Proof,
};

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct Scope {
    pub owner: String,
    pub household: Option<String>,
    pub epoch: u64,
    pub revision: u64,
    pub recipient_set_revision: u64,
    pub rotation_required: bool,
    pub erased: bool,
    pub head: u64,
    pub generation: u64,
    pub active_session: Option<String>,
    pub committed_session: Option<String>,
    pub devices: BTreeMap<String, ScopedDevice>,
    pub revocations: BTreeMap<String, u64>,
    #[serde(default)]
    retired_devices: BTreeSet<String>,
    #[serde(default)]
    pub personal_roster_version: Option<u64>,
}

impl Scope {
    pub fn has_retired_device(&self, id: &str) -> bool {
        self.retired_devices.contains(id)
    }

    pub fn new(owner: &str, household: Option<&str>) -> Self {
        Self {
            owner: owner.to_owned(),
            household: household.map(str::to_owned),
            epoch: 0,
            revision: 0,
            recipient_set_revision: 0,
            rotation_required: true,
            erased: false,
            head: 0,
            generation: 0,
            active_session: None,
            committed_session: None,
            devices: BTreeMap::new(),
            revocations: BTreeMap::new(),
            retired_devices: BTreeSet::new(),
            personal_roster_version: None,
        }
    }
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct ScopedDevice {
    pub device: Device,
    pub first_epoch: u64,
}

pub(crate) fn key(scope: &str) -> Key {
    Key::new(format!("SCOPE#{scope}"), "META")
}
fn epoch_key(scope: &str, epoch: u64) -> Key {
    Key::new(format!("SCOPE#{scope}"), format!("EPOCH#{epoch:020}"))
}

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Wrap {
    recipient_id: String,
    enc: String,
    wrapped_key: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct EpochWrite {
    recipient_set_revision: u64,
    wraps: Vec<Wrap>,
}

pub(crate) struct Access {
    pub scope_id: String,
    pub scope: Scope,
    pub version: u64,
    pub caller_device: String,
    pub manager: bool,
    pub first_epoch: u64,
    pub(crate) account_version: Option<u64>,
}

pub(crate) async fn raw_scope(store: &Store, id: &str) -> Result<Document<Scope>, Failure> {
    if store
        .restore_denied(&crate::store::erasure::private_scope_marker(id))
        .await?
    {
        return Err(Failure::NotFound);
    }
    let document = store
        .protocol_get::<Scope>(&key(id))
        .await?
        .ok_or(Failure::NotFound)?;
    if document.data.erased {
        return Err(Failure::NotFound);
    }
    Ok(document)
}

pub(crate) async fn access(
    store: &Store,
    request: &Request<'_>,
    id: &str,
    proof: &Proof,
    recovery_allowed: bool,
) -> Result<Access, Failure> {
    if !store.has_profile(request.user).await? {
        return Err(Failure::NotFound);
    }
    let document = raw_scope(store, id).await?;
    let scope = document.data;
    let trusted = store
        .protocol_get::<Account>(&accounts::account_key(request.user))
        .await?;
    let account_version = trusted.as_ref().map(|doc| doc.version);
    let mut recipient = proof.device.clone();
    let mut recovery = false;
    let first_epoch;
    if let Some(household) = &scope.household {
        store
            .get_household(household, request.user)
            .await
            .map_err(|err| {
                if err == Failure::HouseholdUnavailable {
                    Failure::NotFound
                } else {
                    err
                }
            })?;
        let grant = scope
            .devices
            .get(&proof.device)
            .filter(|device| {
                device.device.approved()
                    && device.device.user_id == request.user
                    && device.device.signing_key == proof.key
            })
            .ok_or(Failure::NotFound)?;
        let global = store
            .protocol_get::<Device>(&accounts::device_key(request.user, &proof.device))
            .await?;
        if global.is_some_and(|doc| !doc.data.approved() || doc.data.signing_key != proof.key) {
            return Err(Failure::NotFound);
        }
        first_epoch = grant.first_epoch;
    } else {
        if scope.owner != request.user {
            return Err(Failure::NotFound);
        }
        let account = trusted.as_ref().ok_or(Failure::NotFound)?;
        if recovery_allowed
            && let Some(kit) = &account.data.recovery
            && kit.signing_key == proof.key
        {
            request.recent_authentication()?;
            recipient = kit.recipient_id.clone();
            recovery = true;
        } else {
            accounts::account_proof(&account.data, proof)?;
        }
        first_epoch = 1;
    }
    let manager = scope.owner == request.user && !recovery;
    Ok(Access {
        scope_id: id.to_owned(),
        scope,
        version: document.version,
        caller_device: recipient,
        manager,
        first_epoch,
        account_version,
    })
}

pub(crate) fn access_checks(
    store: &Store,
    request: &Request<'_>,
    access: &Access,
    scope_written: bool,
) -> Result<Vec<TransactWriteItem>, Failure> {
    let mut checks = vec![
        store.protocol_profile_check(request.user)?,
        store.protocol_check(&accounts::account_key(request.user), access.account_version)?,
    ];
    if !scope_written {
        checks.push(store.protocol_check(&key(&access.scope_id), Some(access.version))?);
    }
    if let Some(household) = &access.scope.household {
        checks.push(store.protocol_household_check(household, request.user, access.manager)?);
        checks.push(store.protocol_household_owner_check(household, &access.scope.owner)?);
    }
    Ok(checks)
}

pub(crate) struct Recipients {
    pub keys: BTreeMap<String, String>,
    pub revision: u64,
    pub rotation: bool,
    pub revocations: BTreeMap<String, u64>,
    pub account_versions: BTreeMap<String, Option<u64>>,
    pub active_members: BTreeSet<String>,
    pub personal_roster_version: Option<u64>,
}

pub(crate) async fn recipients(
    store: &Store,
    scope: &Scope,
    epoch: u64,
) -> Result<Recipients, Failure> {
    let mut result = Recipients {
        keys: BTreeMap::new(),
        revision: scope.recipient_set_revision,
        rotation: scope.rotation_required,
        revocations: BTreeMap::new(),
        account_versions: BTreeMap::new(),
        active_members: BTreeSet::new(),
        personal_roster_version: None,
    };
    if let Some(household) = &scope.household {
        for grant in scope
            .devices
            .values()
            .filter(|grant| grant.device.approved())
        {
            let device = &grant.device;
            if !result.account_versions.contains_key(&device.user_id) {
                let trusted = store
                    .protocol_get::<Account>(&accounts::account_key(&device.user_id))
                    .await?;
                let revoked = trusted.as_ref().map_or(0, |doc| doc.data.revocation);
                let prior = scope.revocations.get(&device.user_id).copied().unwrap_or(0);
                result.revision = result
                    .revision
                    .checked_add(revoked.saturating_sub(prior))
                    .ok_or(Failure::Unavailable)?;
                result.rotation |= revoked != prior;
                result.revocations.insert(device.user_id.clone(), revoked);
                result
                    .account_versions
                    .insert(device.user_id.clone(), trusted.map(|doc| doc.version));
            }
            let global = store
                .protocol_get::<Device>(&accounts::device_key(&device.user_id, &device.id))
                .await?;
            if global.is_some_and(|doc| {
                !doc.data.approved() || doc.data.signing_key != device.signing_key
            }) {
                continue;
            }
            if !store.has_profile(&device.user_id).await? {
                return Err(Failure::RotationRequired);
            }
            match store.get_household(household, &device.user_id).await {
                Ok(_) => {}
                Err(Failure::HouseholdUnavailable) => return Err(Failure::RotationRequired),
                Err(error) => return Err(error),
            }
            result.active_members.insert(device.user_id.clone());
            if grant.first_epoch <= epoch {
                result.keys.insert(
                    device.id.clone(),
                    device.wrapping_key.clone().ok_or(Failure::Unavailable)?,
                );
            }
        }
    } else {
        let account = accounts::account_record(store, &scope.owner).await?;
        let prior = scope.revocations.get(&scope.owner).copied().unwrap_or(0);
        result.revision = result
            .revision
            .checked_add(
                account
                    .version
                    .saturating_sub(scope.personal_roster_version.unwrap_or(0)),
            )
            .ok_or(Failure::Unavailable)?;
        result.personal_roster_version = Some(account.version);
        result.rotation |= account.data.revocation != prior;
        result
            .revocations
            .insert(scope.owner.clone(), account.data.revocation);
        result
            .account_versions
            .insert(scope.owner.clone(), Some(account.version));
        for device in account.data.active.values() {
            result.keys.insert(
                device.id.clone(),
                device.wrapping_key.clone().ok_or(Failure::Unavailable)?,
            );
        }
        if let Some(kit) = account.data.recovery {
            result.keys.insert(kit.recipient_id, kit.wrapping_key);
        }
    }
    Ok(result)
}

fn epoch_query(request: &Request<'_>, current: u64) -> Result<u64, Failure> {
    let query = &request.event["queryStringParameters"];
    if query.is_null() || query.as_object().is_some_and(|map| map.is_empty()) {
        return Ok(current);
    }
    if !query.as_object().is_some_and(|map| map.len() == 1) {
        return Err(Failure::InvalidRequest);
    }
    let epoch = query["epoch"]
        .as_str()
        .and_then(|value| value.parse::<u64>().ok())
        .filter(|epoch| *epoch > 0)
        .ok_or(Failure::InvalidRequest)?;
    if epoch > current {
        return Err(Failure::NotFound);
    }
    Ok(epoch)
}

pub(crate) async fn unlink_erased_caregiver(
    store: &Store,
    household: &str,
    actor: &str,
) -> Result<bool, Failure> {
    let Some(link) = store
        .protocol_get::<String>(&super::households::scope_link(household))
        .await?
    else {
        return Ok(true);
    };
    let slot = key(&link.data);
    let Some(scope) = store.protocol_get::<Scope>(&slot).await? else {
        return Err(Failure::Unavailable);
    };
    if scope.data.erased {
        return Ok(true);
    }
    if scope.data.household.as_deref() != Some(household) || scope.data.owner == actor {
        return Err(Failure::InvalidRequest);
    }
    let mut updated = scope.data;
    let recipients = updated
        .devices
        .iter()
        .filter(|(_, grant)| grant.device.user_id == actor)
        .map(|(id, _)| id.clone())
        .collect::<BTreeSet<_>>();
    if recipients.is_empty() {
        return Ok(true);
    }
    // Freeze current readers/writers and remove the recipient's key packages before the device link.
    // Packets already held by the former member are outside the service's deletion boundary.
    let mut after = None;
    loop {
        let (epochs, more) = store
            .protocol_query::<BTreeMap<String, Wrap>>(&slot.pk, "EPOCH#", after.as_deref(), 24)
            .await?;
        for (key, row) in &epochs {
            let mut wraps = row.data.clone();
            let prior = wraps.len();
            wraps.retain(|id, _| !recipients.contains(id));
            if wraps.len() != prior {
                let entry = Key::new(&slot.pk, key);
                let item = store.protocol_write(&entry, Some(row.version), &wraps)?;
                store.protocol_transact(vec![item]).await?;
                return Ok(false);
            }
        }
        if !more {
            break;
        }
        after = epochs.last().map(|(position, _)| position.clone());
        if after.is_none() {
            return Err(Failure::Unavailable);
        }
    }
    updated.devices.retain(|id, _| !recipients.contains(id));
    updated.retired_devices.extend(recipients);
    updated.revocations.remove(actor);
    updated.rotation_required = true;
    updated.revision = updated
        .revision
        .checked_add(1)
        .ok_or(Failure::Unavailable)?;
    updated.recipient_set_revision = updated
        .recipient_set_revision
        .checked_add(1)
        .ok_or(Failure::Unavailable)?;
    let update = store.protocol_write(&slot, Some(scope.version), &updated)?;
    store.protocol_transact(vec![update]).await?;
    Ok(false)
}

pub(crate) async fn get_keys(
    store: &Store,
    request: &Request<'_>,
    id: &str,
) -> Result<Value, Failure> {
    request.empty_body()?;
    let proof = request.proof()?;
    let initial = access(store, request, id, &proof, true).await?;
    store.reserve_proof(&proof, request.now).await?;
    let epoch = epoch_query(request, initial.scope.epoch)?;
    if epoch != 0 && epoch < initial.first_epoch {
        return Err(Failure::NotFound);
    }
    let actual = if epoch == 0 {
        None
    } else {
        store
            .protocol_get::<BTreeMap<String, Wrap>>(&epoch_key(id, epoch))
            .await?
    };
    let current = access(store, request, id, &proof, true).await?;
    if current.version != initial.version || epoch > current.scope.epoch {
        return Err(Failure::StateConflict);
    }
    let recipient_state =
        recipients(store, &current.scope, current.scope.epoch.saturating_add(1)).await?;
    let own = actual
        .as_ref()
        .and_then(|epoch| epoch.data.get(&current.caller_device));
    if !current.manager && own.is_none() {
        return Err(Failure::NotFound);
    }
    Ok(etag(
        response(
            200,
            delivery(
                &current.scope,
                id,
                epoch,
                &recipient_state,
                current.manager,
                own,
            ),
        ),
        current.scope.revision,
    ))
}

pub(crate) async fn put_epoch(
    store: &Store,
    request: &Request<'_>,
    id: &str,
    epoch: u64,
) -> Result<Value, Failure> {
    request.no_query()?;
    let proof = request.proof()?;
    let state = access(store, request, id, &proof, false).await?;
    if !state.manager {
        return Err(Failure::NotFound);
    }
    store.reserve_proof(&proof, request.now).await?;
    let fingerprint = super::proof::digest(
        format!("{}\n{}", request.fingerprint()?, proof.thumbprint).as_bytes(),
    );
    let context = request.mutation(id, &fingerprint)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&context).await? {
        return replay_epoch(store, &state, receipt).await;
    }
    if request.revision()? != state.scope.revision {
        return Err(Failure::PreconditionFailed);
    }
    let input: EpochWrite = decode(request.json_body_limit(24 * 1024)?)?;
    if epoch == 0
        || epoch > state.scope.epoch.saturating_add(1)
        || (state.scope.household.is_some() && epoch < state.scope.epoch)
    {
        return Err(Failure::StateConflict);
    }
    let mut recipient_state = recipients(store, &state.scope, epoch).await?;
    if input.recipient_set_revision != recipient_state.revision {
        return Err(Failure::RecipientSetChanged);
    }
    if input.wraps.is_empty() || input.wraps.len() > 64 {
        return Err(Failure::InvalidRequest);
    }
    let mut incoming = BTreeMap::new();
    for wrap in input.wraps {
        if !canonical_uuid(&wrap.recipient_id)
            || !recipient_state.keys.contains_key(&wrap.recipient_id)
        {
            return Err(Failure::RecipientSetChanged);
        }
        decode_32(&wrap.enc)?;
        if super::decoded_size(&wrap.wrapped_key, 48, 48).is_err()
            || incoming.insert(wrap.recipient_id.clone(), wrap).is_some()
        {
            return Err(Failure::InvalidRequest);
        }
    }
    let slot = epoch_key(id, epoch);
    let prior = store.protocol_get::<BTreeMap<String, Wrap>>(&slot).await?;
    let expected = prior.as_ref().map(|value| value.version);
    let mut wraps = prior.map_or_else(BTreeMap::new, |value| value.data);
    let mut scope = state.scope.clone();
    if epoch == scope.epoch.saturating_add(1) {
        let existing: BTreeSet<&str> = incoming.keys().map(String::as_str).collect();
        let required: BTreeSet<&str> = recipient_state.keys.keys().map(String::as_str).collect();
        if existing != required || expected.is_some() {
            return Err(Failure::RecipientSetChanged);
        }
        scope.epoch = epoch;
        scope.rotation_required = false;
        recipient_state.rotation = false;
        scope.revocations = recipient_state.revocations.clone();
        scope.recipient_set_revision = recipient_state.revision;
    } else {
        if recipient_state.rotation
            || wraps.is_empty()
            || incoming.keys().any(|id| wraps.contains_key(id))
        {
            return Err(Failure::RotationRequired);
        }
    }
    scope.personal_roster_version = recipient_state.personal_roster_version;
    scope.recipient_set_revision = recipient_state.revision;
    wraps.extend(incoming);
    scope.revision += 1;
    let output = delivery(
        &scope,
        id,
        epoch,
        &recipient_state,
        true,
        wraps.get(&state.caller_device),
    );
    let receipt = Receipt {
        status: 200,
        data: output,
    };
    let mut writes = access_checks(store, request, &state, true)?;
    writes.extend(recipient_checks(store, request, &state, &recipient_state)?);
    writes.push(store.protocol_write(&key(id), Some(state.version), &scope)?);
    writes.push(store.protocol_write(&slot, expected, &wraps)?);
    if store.protocol_commit(&context, &receipt, writes).await? {
        Ok(etag(response(200, receipt.data), scope.revision))
    } else {
        let active = access(store, request, id, &proof, false).await?;
        if let Some(saved) = store.protocol_replay_after_race::<Value>(&context).await? {
            return replay_epoch(store, &active, saved).await;
        }
        Err(Failure::StateConflict)
    }
}

async fn replay_epoch(
    store: &Store,
    current: &Access,
    receipt: Receipt<Value>,
) -> Result<Value, Failure> {
    let revision = receipt.data["revision"]
        .as_u64()
        .ok_or(Failure::Unavailable)?;
    let roster = recipients(store, &current.scope, current.scope.epoch).await?;
    if !current.manager
        || current.scope.revision != revision
        || Some(roster.revision) != receipt.data["recipientSetRevision"].as_u64()
        || Some(roster.rotation) != receipt.data["rotationRequired"].as_bool()
    {
        return Err(Failure::StateConflict);
    }
    Ok(etag(response(receipt.status, receipt.data), revision))
}

pub(crate) fn recipient_checks(
    store: &Store,
    request: &Request<'_>,
    access: &Access,
    recipients: &Recipients,
) -> Result<Vec<TransactWriteItem>, Failure> {
    let mut checks = Vec::new();
    for (user, version) in &recipients.account_versions {
        if user != request.user {
            checks.push(store.protocol_check(&accounts::account_key(user), *version)?);
        }
    }
    if let Some(household) = &access.scope.household {
        for user in &recipients.active_members {
            if user != request.user {
                checks.push(store.protocol_profile_check(user)?);
                checks.push(store.protocol_household_check(household, user, false)?);
            }
        }
    }
    Ok(checks)
}

fn delivery(
    scope: &Scope,
    id: &str,
    epoch: u64,
    recipients: &Recipients,
    manager: bool,
    own: Option<&Wrap>,
) -> Value {
    let mut value = json!({"scopeId":id,"epoch":epoch,"revision":scope.revision,"recipientSetRevision":recipients.revision,
        "rotationRequired":scope.rotation_required || recipients.rotation});
    if manager {
        value["recipients"] = Value::Array(
            recipients
                .keys
                .iter()
                .map(|(id, key)| json!({"recipientId":id,"wrappingKey":key}))
                .collect(),
        );
    }
    if let Some(own) = own {
        value["ownWrap"] = json!(own);
    }
    value
}

pub(crate) async fn has_wrap(store: &Store, access: &Access, epoch: u64) -> Result<bool, Failure> {
    if epoch < access.first_epoch || epoch > access.scope.epoch {
        return Ok(false);
    }
    recipient_has_wrap(store, &access.scope_id, epoch, &access.caller_device).await
}

pub(crate) async fn recipient_has_wrap(
    store: &Store,
    scope: &str,
    epoch: u64,
    device: &str,
) -> Result<bool, Failure> {
    let material = store
        .protocol_get::<BTreeMap<String, Wrap>>(&epoch_key(scope, epoch))
        .await?;
    Ok(material.is_some_and(|document| document.data.contains_key(device)))
}
