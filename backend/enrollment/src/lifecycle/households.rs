use std::collections::BTreeSet;

use serde::Deserialize;
use serde_json::{Value, json};

use crate::{
    Failure, Store, canonical_uuid, decode, response,
    store::protocol::{Key, Receipt},
};

use super::{
    Request,
    accounts::{self, Device, SignedBinding},
    etag,
    scopes::{self, Scope, ScopedDevice},
};

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Approval {
    mode: Mode,
    candidate: SignedBinding,
    scope_id: String,
}

#[derive(Deserialize, PartialEq)]
#[serde(rename_all = "snake_case")]
enum Mode {
    OwnerBootstrap,
    ApproveClaim,
}

pub(crate) fn scope_link(household: &str) -> Key {
    Key::new(format!("HOUSEHOLD#{household}"), "TRUST#SCOPE")
}

pub(crate) async fn scope_id(store: &Store, household: &str) -> Result<String, Failure> {
    store
        .protocol_get::<String>(&scope_link(household))
        .await?
        .map(|doc| doc.data)
        .ok_or(Failure::NotFound)
}

pub(crate) async fn status(
    store: &Store,
    request: &Request<'_>,
    household: &str,
    id: &str,
) -> Result<Value, Failure> {
    request.no_query()?;
    request.empty_body()?;
    let owner = store.protocol_owner(household, request.user).await?;
    if let Some(link) = store.protocol_get::<String>(&scope_link(household)).await? {
        let scope = scopes::raw_scope(store, &link.data).await?;
        if let Some(grant) = scope.data.devices.get(id) {
            if !owner && grant.device.user_id != request.user {
                return Err(Failure::NotFound);
            }
            let mut device = grant.device.clone();
            if store
                .protocol_get::<Device>(&accounts::device_key(&device.user_id, id))
                .await?
                .is_some_and(|personal| !personal.data.approved())
            {
                device.status = "revoked".into();
            }
            return Ok(etag(response(200, json!(device)), device.revision));
        }
    }
    let candidate = store
        .protocol_candidate(household, id)
        .await?
        .ok_or(Failure::NotFound)?;
    let user = store
        .protocol_attribute(&candidate, "targetUserId")
        .ok_or(Failure::NotFound)?;
    if (!owner && user != request.user)
        || store.protocol_attribute(&candidate, "candidateStatus") != Some("pending_owner_review")
        || store.protocol_attribute_number(&candidate, "deleteAt")? <= request.now
    {
        return Err(Failure::NotFound);
    }
    let signing = store
        .protocol_attribute(&candidate, "signingPublicKey")
        .ok_or(Failure::NotFound)?;
    Ok(etag(
        response(
            200,
            json!({"id":id,"userId":user,"status":"pending_owner_review","revision":0,"signingKey":signing}),
        ),
        0,
    ))
}

pub(crate) async fn approve(
    store: &Store,
    request: &Request<'_>,
    household: &str,
    id: &str,
) -> Result<Value, Failure> {
    request.no_query()?;
    if !store.protocol_owner(household, request.user).await? {
        return Err(Failure::NotFound);
    }
    let input: Approval = decode(request.json_body()?)?;
    if !canonical_uuid(&input.scope_id) {
        return Err(Failure::InvalidRequest);
    }
    let link = store.protocol_get::<String>(&scope_link(household)).await?;
    let bootstrap = input.mode == Mode::OwnerBootstrap;
    let proof = request.proof()?;
    let mut actions = vec![store.protocol_profile_check(request.user)?];
    let mut original = None;
    let mut owner_account = None;
    if bootstrap {
        let account = accounts::account_record(store, request.user).await?;
        accounts::account_proof(&account.data, &proof)?;
        if proof.device != id
            || proof.key != input.candidate.binding.signing_key
            || account.data.active[id].wrapping_key.as_deref()
                != Some(input.candidate.binding.wrapping_key.as_str())
        {
            return Err(Failure::InvalidProof);
        }
        owner_account = Some(account.data.revocation);
        actions.extend([
            store.protocol_household_owner_check(household, request.user)?,
            store.protocol_household_check(household, request.user, true)?,
            store.protocol_check(&accounts::account_key(request.user), Some(account.version))?,
        ]);
    } else {
        if link.as_ref().map(|doc| doc.data.as_str()) != Some(input.scope_id.as_str()) {
            return Err(Failure::NotFound);
        }
        let scope = scopes::access(store, request, &input.scope_id, &proof, false).await?;
        if !scope.manager || scope.scope.household.as_deref() != Some(household) {
            return Err(Failure::NotFound);
        }
        actions = scopes::access_checks(store, request, &scope, true)?;
        original = Some(scope);
    }
    store.reserve_proof(&proof, request.now).await?;
    let fingerprint = request.fingerprint()?;
    let target = format!("{household}#{id}");
    let operation = request.mutation(&target, &fingerprint)?;
    if let Some(receipt) = store.protocol_receipt::<Device>(&operation).await? {
        return Ok(etag(
            response(receipt.status, json!(receipt.data)),
            receipt.data.revision,
        ));
    }
    if request.revision()? != 0 {
        return Err(Failure::PreconditionFailed);
    }
    if bootstrap && link.is_some() {
        return Err(Failure::StateConflict);
    }
    let target_user = if bootstrap {
        request.user.to_owned()
    } else {
        let row = store
            .protocol_candidate(household, id)
            .await?
            .ok_or(Failure::NotFound)?;
        if store.protocol_attribute(&row, "candidateStatus") != Some("pending_owner_review")
            || store.protocol_attribute_number(&row, "deleteAt")? <= request.now
            || store.protocol_attribute(&row, "signingPublicKey")
                != Some(input.candidate.binding.signing_key.as_str())
        {
            return Err(Failure::NotFound);
        }
        store
            .protocol_attribute(&row, "targetUserId")
            .ok_or(Failure::NotFound)?
            .to_owned()
    };
    input
        .candidate
        .validate(&target_user, id, Some(household))?;
    input.candidate.fresh(request.now)?;
    let existing_version = original.as_ref().map(|current| current.version);
    let mut scope = original.map_or_else(
        || Scope::new(request.user, Some(household)),
        |current| current.scope,
    );
    // Each distinct account requires transaction fences for its profile, account and membership.
    let roster = scope
        .devices
        .values()
        .filter(|grant| grant.device.approved())
        .map(|grant| grant.device.user_id.as_str())
        .collect::<BTreeSet<_>>();
    if (!roster.contains(target_user.as_str()) && roster.len() >= 28)
        || scope.devices.contains_key(id)
        || scope.has_retired_device(id)
        || scope.devices.values().any(|grant| {
            grant.device.signing_key == input.candidate.binding.signing_key
                || grant.device.wrapping_key.as_deref()
                    == Some(input.candidate.binding.wrapping_key.as_str())
        })
        || scope
            .devices
            .values()
            .filter(|grant| grant.device.approved())
            .count()
            >= 64
    {
        return Err(Failure::StateConflict);
    }
    if let Some(revocation) = owner_account {
        scope
            .revocations
            .insert(request.user.to_owned(), revocation);
        actions.push(store.protocol_write(&scope_link(household), None, &input.scope_id)?);
    } else {
        if let Some(global) = store
            .protocol_get::<Device>(&accounts::device_key(&target_user, id))
            .await?
        {
            if !global.data.approved()
                || global.data.signing_key != input.candidate.binding.signing_key
                || global.data.wrapping_key.as_deref()
                    != Some(&input.candidate.binding.wrapping_key)
            {
                return Err(Failure::InvalidProof);
            }
            actions.push(store.protocol_check(
                &accounts::device_key(&target_user, id),
                Some(global.version),
            )?);
        } else {
            actions.push(store.protocol_check(&accounts::device_key(&target_user, id), None)?);
        }
        actions.push(store.protocol_activate_candidate(
            household,
            &target_user,
            id,
            &input.candidate.binding.signing_key,
            request.now,
        )?);
        actions.push(store.protocol_profile_check(&target_user)?);
        actions.push(store.protocol_activate_membership(household, &target_user)?);
        let member_row = format!("MEMBER#{target_user}");
        let link =
            crate::store::erasure::enrollment_reference(&target_user, household, &member_row);
        if store
            .protocol_get::<crate::store::erasure::EnrollmentReference>(&link)
            .await?
            .is_none()
        {
            actions.push(store.record_erasure_reference(&target_user, household, &member_row)?);
        }

        let today = store
            .protocol_get::<accounts::Account>(&accounts::account_key(&target_user))
            .await?;
        actions.push(store.protocol_check(
            &accounts::account_key(&target_user),
            today.as_ref().map(|doc| doc.version),
        )?);
        scope
            .revocations
            .entry(target_user.clone())
            .or_insert(today.map_or(0, |doc| doc.data.revocation));
    }
    scope.recipient_set_revision += 1;
    scope.revision += 1;
    scope.rotation_required = true;
    let device = input
        .candidate
        .device(Some(&input.scope_id), Some(scope.recipient_set_revision));
    scope.devices.insert(
        id.to_owned(),
        ScopedDevice {
            device: device.clone(),
            first_epoch: scope.epoch + 1,
        },
    );
    actions.push(store.protocol_write(&scopes::key(&input.scope_id), existing_version, &scope)?);
    let receipt = Receipt {
        status: 200,
        data: device,
    };
    if store.protocol_commit(&operation, &receipt, actions).await? {
        Ok(etag(
            response(200, json!(receipt.data)),
            receipt.data.revision,
        ))
    } else {
        if bootstrap {
            if !store.protocol_owner(household, request.user).await? {
                return Err(Failure::NotFound);
            }
            let account = accounts::account_record(store, request.user).await?;
            accounts::account_proof(&account.data, &proof)?;
        } else if !scopes::access(store, request, &input.scope_id, &proof, false)
            .await?
            .manager
        {
            return Err(Failure::NotFound);
        }
        if let Some(saved) = store
            .protocol_replay_after_race::<Device>(&operation)
            .await?
        {
            return Ok(etag(
                response(saved.status, json!(saved.data)),
                saved.data.revision,
            ));
        }
        Err(Failure::StateConflict)
    }
}

pub(crate) async fn revoke(
    store: &Store,
    request: &Request<'_>,
    household: &str,
    id: &str,
) -> Result<Value, Failure> {
    request.no_query()?;
    request.empty_body()?;
    let scope_id = scope_id(store, household).await?;
    let proof = request.proof()?;
    let active = scopes::access(store, request, &scope_id, &proof, false).await?;
    if !active.manager || active.scope.household.as_deref() != Some(household) {
        return Err(Failure::NotFound);
    }
    store.reserve_proof(&proof, request.now).await?;
    let fingerprint = request.fingerprint()?;
    let target = format!("{household}#{id}");
    let operation = request.mutation(&target, &fingerprint)?;
    if let Some(receipt) = store.protocol_receipt::<Value>(&operation).await? {
        let revision = receipt.data["revision"]
            .as_u64()
            .ok_or(Failure::Unavailable)?;
        return Ok(etag(response(receipt.status, receipt.data), revision));
    }
    let mut scope = active.scope.clone();
    let grant = scope.devices.get_mut(id).ok_or(Failure::NotFound)?;
    if request.revision()? != grant.device.revision {
        return Err(Failure::PreconditionFailed);
    }
    if !grant.device.approved() {
        return Err(Failure::StateConflict);
    }
    grant.device.status = "revoked".into();
    grant.device.revision += 1;
    scope.recipient_set_revision += 1;
    scope.revision += 1;
    scope.rotation_required = true;
    grant.device.grant_version = Some(scope.recipient_set_revision);
    let revision = grant.device.revision;
    let receipt = Receipt {
        status: 200,
        data: json!({"id":id,"status":"revoked","revision":revision,"rotationRequired":true}),
    };
    let mut writes = scopes::access_checks(store, request, &active, true)?;
    writes.push(store.protocol_write(&scopes::key(&scope_id), Some(active.version), &scope)?);
    if store.protocol_commit(&operation, &receipt, writes).await? {
        Ok(etag(response(200, receipt.data), revision))
    } else {
        if !scopes::access(store, request, &scope_id, &proof, false)
            .await?
            .manager
        {
            return Err(Failure::NotFound);
        }
        if let Some(saved) = store
            .protocol_replay_after_race::<Value>(&operation)
            .await?
        {
            let revision = saved.data["revision"]
                .as_u64()
                .ok_or(Failure::Unavailable)?;
            return Ok(etag(response(saved.status, saved.data), revision));
        }
        Err(Failure::StateConflict)
    }
}
