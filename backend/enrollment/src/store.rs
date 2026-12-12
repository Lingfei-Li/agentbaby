pub(crate) mod erasure;
pub(crate) mod preferences;
pub(crate) mod protocol;

use std::collections::HashMap;

use aws_sdk_dynamodb::{
    Client,
    types::{AttributeValue, ConditionCheck, Get, Put, TransactGetItem, TransactWriteItem, Update},
};
use serde::Serialize;

use crate::{Failure, canonical_uuid, opaque_user_id};

const INVITE_LIFETIME: u64 = 15 * 60;
const RECEIPT_LIFETIME: u64 = 7 * 24 * 60 * 60;
const METADATA: &str = "METADATA";
const OWNER: &str = "owner";
const CAREGIVER: &str = "caregiver";
const HOUSEHOLD_PREFIX: &str = "HOUSEHOLD#";
const MEMBER_PREFIX: &str = "MEMBER#";
const MEMBERSHIP_INDEX: &str = "MembershipByUser";
pub const PENDING: &str = "pending_owner_review";

type Item = HashMap<String, AttributeValue>;
type Result<T> = std::result::Result<T, Failure>;

pub struct Store {
    client: Client,
    table: String,
    erasure_ledger: Option<String>,
}

pub struct Proposal<'a> {
    pub household: &'a str,
    pub user_id: &'a str,
    pub digest: &'a str,
    pub device: &'a str,
    pub public_key: &'a str,
    pub now: u64,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HouseholdView {
    household_id: String,
    role: &'static str,
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CaregiverView {
    user_id: String,
    role: &'static str,
}

pub struct Page<T> {
    pub items: Vec<T>,
    pub after: Option<String>,
}

impl Store {
    pub(crate) async fn prime(&self) -> Result<()> {
        // This reserved key belongs to no user or household and is never written.
        self.client
            .get_item()
            .table_name(&self.table)
            .key("pk", s("API_INIT"))
            .key("sk", s("API_INIT"))
            .projection_expression("pk")
            .send()
            .await
            .map(|_| ())
            .map_err(|_| Failure::Unavailable)
    }

    pub fn new(client: Client, table: String) -> Self {
        Self {
            client,
            table,
            erasure_ledger: None,
        }
    }

    pub(crate) fn with_erasure_ledger(mut self, ledger: Option<String>) -> Self {
        self.erasure_ledger = ledger.filter(|name| name != &self.table);
        self
    }

    pub async fn has_profile(&self, user_id: &str) -> Result<bool> {
        if self
            .restore_denied(&erasure::profile_marker(user_id))
            .await?
        {
            return Ok(false);
        }
        Ok(self
            .read_item(profile_key(user_id))
            .await?
            .is_some_and(|row| !row.contains_key("erasureJob")))
    }

    pub async fn get_household(&self, household: &str, user_id: &str) -> Result<HouseholdView> {
        if self
            .restore_denied(&erasure::household_marker(household))
            .await?
        {
            return Err(Failure::HouseholdUnavailable);
        }
        self.household_views(&[household.to_owned()], user_id)
            .await?
            .pop()
            .ok_or(Failure::HouseholdUnavailable)
    }

    pub async fn list_households(
        &self,
        user_id: &str,
        limit: i32,
        after: Option<&str>,
    ) -> Result<Page<HouseholdView>> {
        let result = agentbaby_telemetry::measure_result(
            "dynamodb.query",
            self.client
                .query()
                .table_name(&self.table)
                .index_name(MEMBERSHIP_INDEX)
                .key_condition_expression("sk = :member AND begins_with(pk, :households)")
                .expression_attribute_values(":member", s(&format!("{MEMBER_PREFIX}{user_id}")))
                .expression_attribute_values(":households", s(HOUSEHOLD_PREFIX))
                .set_exclusive_start_key(after.map(|household| membership_key(household, user_id)))
                .limit(limit)
                .send(),
        )
        .await
        .map_err(|_| Failure::Unavailable)?;
        let household_position =
            |item: &Item| index_position(item, "pk", HOUSEHOLD_PREFIX, canonical_uuid);
        let households = result
            .items()
            .iter()
            .map(household_position)
            .collect::<Result<Vec<_>>>()?;
        Ok(Page {
            items: self.household_views(&households, user_id).await?,
            after: result
                .last_evaluated_key
                .as_ref()
                .filter(|key| !key.is_empty())
                .map(household_position)
                .transpose()?,
        })
    }

    pub async fn list_caregivers(
        &self,
        household: &str,
        user_id: &str,
        limit: i32,
        after: Option<&str>,
    ) -> Result<Page<CaregiverView>> {
        self.get_household(household, user_id).await?;
        let result = agentbaby_telemetry::measure_result(
            "dynamodb.query",
            self.client
                .query()
                .table_name(&self.table)
                .key_condition_expression("pk = :household AND begins_with(sk, :members)")
                .expression_attribute_values(
                    ":household",
                    s(&format!("{HOUSEHOLD_PREFIX}{household}")),
                )
                .expression_attribute_values(":members", s(MEMBER_PREFIX))
                .set_exclusive_start_key(
                    after.map(|member_id| membership_key(household, member_id)),
                )
                .consistent_read(true)
                .limit(limit)
                .send(),
        )
        .await
        .map_err(|_| Failure::Unavailable)?;
        let member_position =
            |item: &Item| index_position(item, "sk", MEMBER_PREFIX, opaque_user_id);
        let items = result
            .items()
            .iter()
            .filter_map(|item| {
                let role = active_role(item)?;
                Some(member_position(item).map(|user_id| CaregiverView { user_id, role }))
            })
            .collect::<Result<Vec<_>>>()?;
        self.get_household(household, user_id).await?;
        Ok(Page {
            items,
            after: result
                .last_evaluated_key
                .as_ref()
                .filter(|key| !key.is_empty())
                .map(member_position)
                .transpose()?,
        })
    }

    async fn household_views(
        &self,
        households: &[String],
        user_id: &str,
    ) -> Result<Vec<HouseholdView>> {
        if households.is_empty() {
            return Ok(Vec::new());
        }
        let reads = households
            .iter()
            .flat_map(|household| [key(household, METADATA), membership_key(household, user_id)])
            .map(|key| {
                let get = Get::builder()
                    .table_name(&self.table)
                    .set_key(Some(key))
                    .build()
                    .map_err(|_| Failure::Unavailable)?;
                Ok(TransactGetItem::builder().get(get).build())
            })
            .collect::<Result<Vec<_>>>()?;
        let result = self
            .client
            .transact_get_items()
            .set_transact_items(Some(reads))
            .send()
            .await
            .map_err(|_| Failure::Unavailable)?;
        let rows = result.responses();
        if rows.len() != households.len() * 2 {
            return Err(Failure::Unavailable);
        }
        let candidates = households
            .iter()
            .zip(rows.chunks_exact(2))
            .filter_map(|(id, fields)| {
                let metadata = fields[0].item()?;
                if metadata.contains_key("erasureJob") {
                    return None;
                }
                let role = active_role(fields[1].item()?)?;
                let owner = string(metadata, "ownerUserId")?;
                if (role == OWNER) != (owner == user_id) {
                    return None;
                }
                Some(HouseholdView {
                    household_id: id.clone(),
                    role,
                })
            })
            .collect::<Vec<_>>();
        if self.erasure_ledger.is_none() {
            return Ok(candidates);
        }
        let mut allowed = Vec::with_capacity(candidates.len());
        for candidate in candidates {
            if !self
                .restore_denied(&erasure::household_marker(&candidate.household_id))
                .await?
            {
                allowed.push(candidate);
            }
        }
        Ok(allowed)
    }

    pub async fn provision_user(&self, user_id: &str) -> Result<bool> {
        if self
            .restore_denied(&erasure::profile_marker(user_id))
            .await?
        {
            return Err(Failure::UserProfileUnavailable);
        }
        let mut profile = profile_key(user_id);
        profile.insert("ownedHouseholds".into(), n(0));
        let marker = self.protocol_check(&erasure::profile_marker(user_id), None)?;
        if self.transact([marker, self.put_new(profile)?]).await? {
            return Ok(true);
        }
        if self.erasure_blocked(user_id).await? {
            return Err(Failure::UserProfileUnavailable);
        }
        if self.has_profile(user_id).await? {
            return Ok(false);
        }
        Err(Failure::Unavailable)
    }

    pub async fn create_household(&self, household: &str, user_id: &str) -> Result<bool> {
        if self
            .restore_denied(&erasure::household_marker(household))
            .await?
        {
            return Err(Failure::HouseholdConflict);
        }
        let profile = self
            .read_item(profile_key(user_id))
            .await?
            .filter(|row| !row.contains_key("erasureJob"))
            .ok_or(Failure::UserProfileRequired)?;
        let owner_checkpoint = if profile.contains_key("ownedHouseholds") {
            let update = Update::builder()
                .table_name(&self.table)
                .set_key(Some(profile_key(user_id)))
                .update_expression("ADD ownedHouseholds :one")
                .condition_expression(
                    "attribute_exists(ownedHouseholds) AND attribute_not_exists(erasureJob)",
                )
                .expression_attribute_values(":one", n(1))
                .build()
                .map_err(|_| Failure::Unavailable)?;
            TransactWriteItem::builder().update(update).build()
        } else {
            self.protocol_profile_check(user_id)?
        };
        let mut metadata = key(household, METADATA);
        metadata.insert("ownerUserId".into(), s(user_id));
        let mut member = membership_key(household, user_id);
        member.insert("memberRole".into(), s(OWNER));
        if self
            .transact([
                owner_checkpoint,
                self.protocol_check(&erasure::household_marker(household), None)?,
                self.put_new(metadata)?,
                self.put_new(member)?,
            ])
            .await?
        {
            return Ok(true);
        }

        if !self.has_profile(user_id).await? {
            return Err(Failure::UserProfileRequired);
        }
        let Some(metadata) = self.read(household, METADATA).await? else {
            if self
                .protocol_get::<bool>(&erasure::household_marker(household))
                .await?
                .is_some()
            {
                return Err(Failure::HouseholdConflict);
            }
            return Err(Failure::Unavailable);
        };
        if metadata.contains_key("erasureJob") || string(&metadata, "ownerUserId") != Some(user_id)
        {
            return Err(Failure::HouseholdConflict);
        }
        if self.is_member_owner(household, user_id).await? {
            Ok(false)
        } else {
            Err(Failure::HouseholdConflict)
        }
    }

    pub async fn issue_invite(
        &self,
        household: &str,
        issuer: &str,
        target: &str,
        digest: &str,
        now: u64,
    ) -> Result<(bool, u64)> {
        let sort_key = format!("INVITE#{digest}");
        let expires = now + INVITE_LIFETIME;
        let mut item = key(household, &sort_key);
        item.extend([
            ("issuerUserId".into(), s(issuer)),
            ("targetUserId".into(), s(target)),
            ("expiresAt".into(), n(expires)),
            ("deleteAt".into(), n(expires + RECEIPT_LIFETIME)),
        ]);
        match self
            .transact([
                self.owner_check(household, issuer)?,
                self.membership_check(household, issuer)?,
                self.protocol_profile_check(issuer)?,
                self.protocol_check(&erasure::profile_marker(target), None)?,
                self.record_erasure_reference(target, household, &sort_key)?,
                self.put_new(item)?,
            ])
            .await?
        {
            true => Ok((true, expires)),
            false => {
                if !self.is_owner(household, issuer).await? {
                    return Err(Failure::HouseholdUnavailable);
                }
                let Some(invite) = self.read(household, &sort_key).await? else {
                    return Err(Failure::Unavailable);
                };
                if string(&invite, "issuerUserId") != Some(issuer)
                    || string(&invite, "targetUserId") != Some(target)
                    || number(&invite, "deleteAt")? <= now
                {
                    return Err(Failure::InviteConflict);
                }
                Ok((false, number(&invite, "expiresAt")?))
            }
        }
    }

    pub async fn claim_device(&self, proposal: Proposal<'_>) -> Result<bool> {
        let Proposal {
            household,
            user_id,
            digest,
            device,
            public_key,
            now,
        } = proposal;
        let invite_key = format!("INVITE#{digest}");
        let device_key = format!("DEVICE#{device}");
        let invite = self
            .read_invite(household, &invite_key, user_id, now)
            .await?;
        let issuer = string(&invite, "issuerUserId").ok_or(Failure::Unavailable)?;
        if let Some(claimed_device) = string(&invite, "claimedDevice") {
            return self
                .replay(&proposal, issuer, &device_key, claimed_device)
                .await;
        }
        if number(&invite, "expiresAt")? <= now {
            return Err(Failure::InviteUnavailable);
        }

        let update = Update::builder()
            .table_name(&self.table)
            .set_key(Some(key(household, &invite_key)))
            .condition_expression("targetUserId = :target AND issuerUserId = :issuer AND expiresAt > :now AND attribute_not_exists(claimedDevice)")
            .update_expression("SET claimedDevice = :device")
            .expression_attribute_values(":target", s(user_id))
            .expression_attribute_values(":issuer", s(issuer))
            .expression_attribute_values(":now", n(now))
            .expression_attribute_values(":device", s(device))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        let mut item = key(household, &device_key);
        item.extend([
            ("targetUserId".into(), s(user_id)),
            ("inviteDigest".into(), s(digest)),
            ("signingPublicKey".into(), s(public_key)),
            ("candidateStatus".into(), s(PENDING)),
            ("deleteAt".into(), n(number(&invite, "deleteAt")?)),
        ]);
        if self
            .transact([
                self.owner_check(household, issuer)?,
                self.membership_check(household, issuer)?,
                TransactWriteItem::builder().update(update).build(),
                self.protocol_check(&erasure::profile_marker(user_id), None)?,
                self.record_erasure_reference(user_id, household, &device_key)?,
                self.put_new(item)?,
            ])
            .await?
        {
            return Ok(true);
        }

        let current = self
            .read_invite(household, &invite_key, user_id, now)
            .await?;
        if let Some(claimed_device) = string(&current, "claimedDevice") {
            return self
                .replay(&proposal, issuer, &device_key, claimed_device)
                .await;
        }
        if !self.is_owner(household, issuer).await? || number(&current, "expiresAt")? <= now {
            return Err(Failure::InviteUnavailable);
        }
        if self.read(household, &device_key).await?.is_some() {
            return Err(Failure::ClaimConflict);
        }
        Err(Failure::Unavailable)
    }

    async fn read_invite(
        &self,
        household: &str,
        invite: &str,
        user_id: &str,
        now: u64,
    ) -> Result<Item> {
        let invite = self
            .read(household, invite)
            .await?
            .ok_or(Failure::InviteUnavailable)?;
        if string(&invite, "targetUserId") != Some(user_id) || number(&invite, "deleteAt")? <= now {
            return Err(Failure::InviteUnavailable);
        }
        Ok(invite)
    }

    async fn replay(
        &self,
        proposal: &Proposal<'_>,
        issuer: &str,
        device_key: &str,
        claimed_device: &str,
    ) -> Result<bool> {
        if !self.is_owner(proposal.household, issuer).await? {
            return Err(Failure::InviteUnavailable);
        }
        if claimed_device != proposal.device {
            return Err(Failure::ClaimConflict);
        }
        let candidate = self
            .read(proposal.household, device_key)
            .await?
            .ok_or(Failure::ClaimConflict)?;
        if string(&candidate, "candidateStatus") == Some(PENDING)
            && string(&candidate, "targetUserId") == Some(proposal.user_id)
            && string(&candidate, "inviteDigest") == Some(proposal.digest)
            && string(&candidate, "signingPublicKey") == Some(proposal.public_key)
            && number(&candidate, "deleteAt")? > proposal.now
        {
            Ok(false)
        } else {
            Err(Failure::ClaimConflict)
        }
    }

    async fn read(&self, household: &str, sort_key: &str) -> Result<Option<Item>> {
        self.read_item(key(household, sort_key)).await
    }

    async fn read_item(&self, key: Item) -> Result<Option<Item>> {
        agentbaby_telemetry::measure_result(
            "dynamodb.get_item",
            self.client
                .get_item()
                .table_name(&self.table)
                .set_key(Some(key))
                .consistent_read(true)
                .send(),
        )
        .await
        .map(|output| output.item)
        .map_err(|_| Failure::Unavailable)
    }

    async fn is_owner(&self, household: &str, user_id: &str) -> Result<bool> {
        if self
            .restore_denied(&erasure::household_marker(household))
            .await?
        {
            return Ok(false);
        }
        if self
            .read(household, METADATA)
            .await?
            .as_ref()
            .filter(|item| !item.contains_key("erasureJob"))
            .and_then(|item| string(item, "ownerUserId"))
            != Some(user_id)
        {
            return Ok(false);
        }
        self.is_member_owner(household, user_id).await
    }

    async fn is_member_owner(&self, household: &str, user_id: &str) -> Result<bool> {
        Ok(self
            .read_item(membership_key(household, user_id))
            .await?
            .as_ref()
            .and_then(|member| string(member, "memberRole"))
            == Some(OWNER))
    }

    fn owner_check(&self, household: &str, user_id: &str) -> Result<TransactWriteItem> {
        let check = ConditionCheck::builder()
            .table_name(&self.table)
            .set_key(Some(key(household, METADATA)))
            .condition_expression("ownerUserId = :owner AND attribute_not_exists(erasureJob)")
            .expression_attribute_values(":owner", s(user_id))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        Ok(TransactWriteItem::builder().condition_check(check).build())
    }

    fn membership_check(&self, household: &str, user_id: &str) -> Result<TransactWriteItem> {
        let check = ConditionCheck::builder()
            .table_name(&self.table)
            .set_key(Some(membership_key(household, user_id)))
            .condition_expression("memberRole = :role")
            .expression_attribute_values(":role", s(OWNER))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        Ok(TransactWriteItem::builder().condition_check(check).build())
    }

    fn put_new(&self, item: Item) -> Result<TransactWriteItem> {
        let put = Put::builder()
            .table_name(&self.table)
            .set_item(Some(item))
            .condition_expression("attribute_not_exists(pk)")
            .build()
            .map_err(|_| Failure::Unavailable)?;
        Ok(TransactWriteItem::builder().put(put).build())
    }

    async fn transact<const N: usize>(&self, items: [TransactWriteItem; N]) -> Result<bool> {
        match agentbaby_telemetry::measure_result(
            "dynamodb.transact_write_items",
            self.client
                .transact_write_items()
                .set_transact_items(Some(items.into()))
                .send(),
        )
        .await
        {
            Ok(_) => Ok(true),
            Err(error)
                if error
                    .as_service_error()
                    .is_some_and(|error| error.is_transaction_canceled_exception()) =>
            {
                Ok(false)
            }
            Err(_) => Err(Failure::Unavailable),
        }
    }
}

fn key(household: &str, sort_key: &str) -> Item {
    partition_key(&format!("{HOUSEHOLD_PREFIX}{household}"), sort_key)
}

fn profile_key(user_id: &str) -> Item {
    partition_key(&format!("USER#{user_id}"), "PROFILE")
}

fn membership_key(household: &str, user_id: &str) -> Item {
    key(household, &format!("{MEMBER_PREFIX}{user_id}"))
}

fn partition_key(partition: &str, sort_key: &str) -> Item {
    HashMap::from([("pk".into(), s(partition)), ("sk".into(), s(sort_key))])
}

fn s(value: &str) -> AttributeValue {
    AttributeValue::S(value.into())
}

fn n(value: u64) -> AttributeValue {
    AttributeValue::N(value.to_string())
}

fn string<'a>(item: &'a Item, attribute: &str) -> Option<&'a str> {
    item.get(attribute)?.as_s().ok().map(String::as_str)
}

fn number(item: &Item, attribute: &str) -> Result<u64> {
    item.get(attribute)
        .and_then(|value| value.as_n().ok())
        .and_then(|value| value.parse().ok())
        .ok_or(Failure::Unavailable)
}

fn active_role(member: &Item) -> Option<&'static str> {
    match string(member, "memberRole")? {
        OWNER => Some(OWNER),
        CAREGIVER => Some(CAREGIVER),
        _ => None,
    }
}

fn index_position(item: &Item, key: &str, prefix: &str, valid: fn(&str) -> bool) -> Result<String> {
    string(item, key)
        .and_then(|key| key.strip_prefix(prefix))
        .filter(|position| valid(position))
        .map(str::to_owned)
        .ok_or(Failure::Unavailable)
}
