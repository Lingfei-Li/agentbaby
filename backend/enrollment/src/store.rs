use std::collections::HashMap;

use aws_sdk_dynamodb::{
    Client,
    types::{AttributeValue, ConditionCheck, Put, TransactWriteItem, Update},
};

use crate::Failure;

const INVITE_LIFETIME: u64 = 15 * 60;
const RECEIPT_LIFETIME: u64 = 7 * 24 * 60 * 60;
const METADATA: &str = "METADATA";
const OWNER: &str = "owner";
pub const PENDING: &str = "pending_owner_review";

type Item = HashMap<String, AttributeValue>;
type Result<T> = std::result::Result<T, Failure>;

pub struct Store {
    client: Client,
    table: String,
}

pub struct Proposal<'a> {
    pub household: &'a str,
    pub user_id: &'a str,
    pub digest: &'a str,
    pub device: &'a str,
    pub public_key: &'a str,
    pub now: u64,
}

impl Store {
    pub fn new(client: Client, table: String) -> Self {
        Self { client, table }
    }

    pub async fn provision_user(&self, user_id: &str) -> Result<bool> {
        match self
            .client
            .put_item()
            .table_name(&self.table)
            .set_item(Some(profile_key(user_id)))
            .condition_expression("attribute_not_exists(pk)")
            .send()
            .await
        {
            Ok(_) => Ok(true),
            Err(error)
                if error
                    .as_service_error()
                    .is_some_and(|error| error.is_conditional_check_failed_exception()) =>
            {
                Ok(false)
            }
            Err(_) => Err(Failure::Unavailable),
        }
    }

    pub async fn create_household(&self, household: &str, user_id: &str) -> Result<bool> {
        let profile = ConditionCheck::builder()
            .table_name(&self.table)
            .set_key(Some(profile_key(user_id)))
            .condition_expression("attribute_exists(pk)")
            .build()
            .map_err(|_| Failure::Unavailable)?;
        let mut metadata = key(household, METADATA);
        metadata.insert("ownerUserId".into(), s(user_id));
        let mut member = membership_key(household, user_id);
        member.insert("memberRole".into(), s(OWNER));
        if self
            .transact([
                TransactWriteItem::builder()
                    .condition_check(profile)
                    .build(),
                self.put_new(metadata)?,
                self.put_new(member)?,
            ])
            .await?
        {
            return Ok(true);
        }

        if self.read_item(profile_key(user_id)).await?.is_none() {
            return Err(Failure::UserProfileRequired);
        }
        let Some(metadata) = self.read(household, METADATA).await? else {
            return Err(Failure::Unavailable);
        };
        if string(&metadata, "ownerUserId") != Some(user_id) {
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
        self.client
            .get_item()
            .table_name(&self.table)
            .set_key(Some(key))
            .consistent_read(true)
            .send()
            .await
            .map(|output| output.item)
            .map_err(|_| Failure::Unavailable)
    }

    async fn is_owner(&self, household: &str, user_id: &str) -> Result<bool> {
        if self
            .read(household, METADATA)
            .await?
            .as_ref()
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
            .condition_expression("ownerUserId = :owner")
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
        match self
            .client
            .transact_write_items()
            .set_transact_items(Some(items.into()))
            .send()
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
    partition_key(&format!("HOUSEHOLD#{household}"), sort_key)
}

fn profile_key(user_id: &str) -> Item {
    partition_key(&format!("USER#{user_id}"), "PROFILE")
}

fn membership_key(household: &str, user_id: &str) -> Item {
    key(household, &format!("MEMBER#{user_id}"))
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
