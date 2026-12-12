use aws_sdk_dynamodb::types::{ConditionCheck, Put, TransactWriteItem};
use serde::{Deserialize, Serialize, de::DeserializeOwned};

use super::{Item, Result, Store, n, number, partition_key, s, string};
use crate::Failure;
use crate::lifecycle::proof::Proof;

const RECEIPT_SECONDS: u64 = 30 * 24 * 60 * 60;

#[derive(Clone)]
pub(crate) struct Key {
    pub pk: String,
    pub sk: String,
}

impl Key {
    pub fn new(pk: impl Into<String>, sk: impl Into<String>) -> Self {
        Self {
            pk: pk.into(),
            sk: sk.into(),
        }
    }

    pub(super) fn item(&self) -> Item {
        partition_key(&self.pk, &self.sk)
    }
}

pub(crate) struct Document<T> {
    pub version: u64,
    pub data: T,
}

#[derive(Deserialize, Serialize)]
pub(crate) struct Receipt<T> {
    pub status: u16,
    pub data: T,
}

pub(crate) struct Mutation<'a> {
    pub user: &'a str,
    pub route: &'a str,
    pub target: &'a str,
    pub id: &'a str,
    pub hash: &'a str,
    pub now: u64,
}

impl Mutation<'_> {
    fn key(&self) -> Key {
        Key::new(
            format!("USER#{}", self.user),
            format!("OP#{}#{}#{}", self.route, self.target, self.id),
        )
    }
}

impl Store {
    pub(crate) async fn protocol_get<T: DeserializeOwned>(
        &self,
        key: &Key,
    ) -> Result<Option<Document<T>>> {
        self.read_item(key.item())
            .await?
            .as_ref()
            .map(parse_doc)
            .transpose()
    }

    pub(crate) async fn protocol_receipt<T: DeserializeOwned>(
        &self,
        mutation: &Mutation<'_>,
    ) -> Result<Option<Receipt<T>>> {
        let Some(row) = self.read_item(mutation.key().item()).await? else {
            return Ok(None);
        };
        if number(&row, "deleteAt")? <= mutation.now {
            return Ok(None);
        }
        if string(&row, "fingerprint") != Some(mutation.hash) {
            return Err(Failure::IdempotencyConflict);
        }
        let body = string(&row, "payload").ok_or(Failure::Unavailable)?;
        Ok(Some(
            serde_json::from_str(body).map_err(|_| Failure::Unavailable)?,
        ))
    }

    pub(crate) async fn protocol_replay_after_race<T: DeserializeOwned>(
        &self,
        mutation: &Mutation<'_>,
    ) -> Result<Option<Receipt<T>>> {
        for wait in [0, 15, 40, 100] {
            if wait != 0 {
                tokio::time::sleep(std::time::Duration::from_millis(wait)).await;
            }
            if let Some(saved) = self.protocol_receipt(mutation).await? {
                return Ok(Some(saved));
            }
        }
        Ok(None)
    }

    pub(crate) fn protocol_write<T: Serialize>(
        &self,
        key: &Key,
        expected: Option<u64>,
        value: &T,
    ) -> Result<TransactWriteItem> {
        let mut item = key.item();
        item.insert("version".into(), n(expected.map_or(0, |value| value + 1)));
        item.insert(
            "payload".into(),
            s(&serde_json::to_string(value).map_err(|_| Failure::Unavailable)?),
        );
        self.protocol_put(item, expected)
    }

    pub(crate) fn protocol_write_expiring<T: Serialize>(
        &self,
        key: &Key,
        expected: Option<u64>,
        value: &T,
        expires: u64,
    ) -> Result<TransactWriteItem> {
        let mut item = key.item();
        let version = expected.map_or(Some(0), |value| value.checked_add(1));
        item.insert("version".into(), n(version.ok_or(Failure::Unavailable)?));
        item.insert("deleteAt".into(), n(expires));
        item.insert(
            "payload".into(),
            s(&serde_json::to_string(value).map_err(|_| Failure::Unavailable)?),
        );
        self.protocol_put(item, expected)
    }

    pub(crate) fn protocol_put(
        &self,
        item: Item,
        expected: Option<u64>,
    ) -> Result<TransactWriteItem> {
        let mut put = Put::builder().table_name(&self.table).set_item(Some(item));
        put = match expected {
            Some(version) => put
                .condition_expression("#v = :version")
                .expression_attribute_names("#v", "version")
                .expression_attribute_values(":version", n(version)),
            None => put.condition_expression("attribute_not_exists(pk)"),
        };
        Ok(TransactWriteItem::builder()
            .put(put.build().map_err(|_| Failure::Unavailable)?)
            .build())
    }

    pub(crate) fn protocol_check(
        &self,
        key: &Key,
        expected: Option<u64>,
    ) -> Result<TransactWriteItem> {
        let mut check = ConditionCheck::builder()
            .table_name(&self.table)
            .set_key(Some(key.item()));
        check = match expected {
            Some(version) => check
                .condition_expression("#v = :version")
                .expression_attribute_names("#v", "version")
                .expression_attribute_values(":version", n(version)),
            None => check.condition_expression("attribute_not_exists(pk)"),
        };
        Ok(TransactWriteItem::builder()
            .condition_check(check.build().map_err(|_| Failure::Unavailable)?)
            .build())
    }

    pub(crate) fn protocol_profile_check(&self, user: &str) -> Result<TransactWriteItem> {
        let check = ConditionCheck::builder()
            .table_name(&self.table)
            .set_key(Some(super::profile_key(user)))
            .condition_expression("attribute_exists(pk) AND attribute_not_exists(erasureJob)")
            .build()
            .map_err(|_| Failure::Unavailable)?;
        Ok(TransactWriteItem::builder().condition_check(check).build())
    }

    pub(crate) async fn protocol_commit<T: Serialize>(
        &self,
        mutation: &Mutation<'_>,
        receipt: &Receipt<T>,
        mut items: Vec<TransactWriteItem>,
    ) -> Result<bool> {
        let mut item = mutation.key().item();
        item.extend([
            ("fingerprint".into(), s(mutation.hash)),
            (
                "payload".into(),
                s(&serde_json::to_string(receipt).map_err(|_| Failure::Unavailable)?),
            ),
            ("deleteAt".into(), n(mutation.now + RECEIPT_SECONDS)),
        ]);
        let put = Put::builder()
            .table_name(&self.table)
            .set_item(Some(item))
            .condition_expression("attribute_not_exists(pk) OR deleteAt <= :now")
            .expression_attribute_values(":now", n(mutation.now))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        items.push(TransactWriteItem::builder().put(put).build());
        self.protocol_transact(items).await
    }

    pub(crate) async fn protocol_transact(&self, items: Vec<TransactWriteItem>) -> Result<bool> {
        match agentbaby_telemetry::measure_result(
            "dynamodb.transact_write_items",
            self.client
                .transact_write_items()
                .set_transact_items(Some(items))
                .send(),
        )
        .await
        {
            Ok(_) => Ok(true),
            Err(error)
                if error
                    .as_service_error()
                    .is_some_and(|e| e.is_transaction_canceled_exception()) =>
            {
                Ok(false)
            }
            Err(_) => Err(Failure::Unavailable),
        }
    }

    pub(crate) async fn reserve_proof(&self, proof: &Proof, now: u64) -> Result<()> {
        let mut item = Key::new(format!("DEVICE-PROOF#{}", proof.thumbprint), &proof.jti).item();
        item.insert("deleteAt".into(), n(proof.expires_at));
        match agentbaby_telemetry::measure_result(
            "dynamodb.put_item",
            self.client
                .put_item()
                .table_name(&self.table)
                .set_item(Some(item))
                .condition_expression("attribute_not_exists(pk) OR deleteAt <= :now")
                .expression_attribute_values(":now", n(now))
                .send(),
        )
        .await
        {
            Ok(_) => Ok(()),
            Err(error)
                if error
                    .as_service_error()
                    .is_some_and(|e| e.is_conditional_check_failed_exception()) =>
            {
                Err(Failure::InvalidProof)
            }
            Err(_) => Err(Failure::Unavailable),
        }
    }
}

pub(crate) fn parse_doc<T: DeserializeOwned>(item: &Item) -> Result<Document<T>> {
    let data = serde_json::from_str(string(item, "payload").ok_or(Failure::Unavailable)?)
        .map_err(|_| Failure::Unavailable)?;
    Ok(Document {
        version: number(item, "version")?,
        data,
    })
}

impl Store {
    pub(crate) async fn protocol_owner(&self, household: &str, user: &str) -> Result<bool> {
        self.is_owner(household, user).await
    }

    pub(crate) fn protocol_household_check(
        &self,
        household: &str,
        user: &str,
        owner: bool,
    ) -> Result<TransactWriteItem> {
        let mut check = ConditionCheck::builder()
            .table_name(&self.table)
            .set_key(Some(super::membership_key(household, user)))
            .expression_attribute_values(":owner", s("owner"));
        check = if owner {
            check.condition_expression("memberRole = :owner")
        } else {
            check
                .condition_expression("memberRole IN (:owner, :caregiver)")
                .expression_attribute_values(":caregiver", s("caregiver"))
        };
        Ok(TransactWriteItem::builder()
            .condition_check(check.build().map_err(|_| Failure::Unavailable)?)
            .build())
    }

    pub(crate) fn protocol_household_owner_check(
        &self,
        household: &str,
        user: &str,
    ) -> Result<TransactWriteItem> {
        self.owner_check(household, user)
    }

    pub(crate) async fn protocol_candidate(
        &self,
        household: &str,
        device: &str,
    ) -> Result<Option<Item>> {
        self.read(household, &format!("DEVICE#{device}")).await
    }

    pub(crate) fn protocol_activate_candidate(
        &self,
        household: &str,
        user: &str,
        id: &str,
        signing: &str,
        now: u64,
    ) -> Result<TransactWriteItem> {
        let operation=aws_sdk_dynamodb::types::Update::builder().table_name(&self.table)
            .set_key(Some(super::key(household,&format!("DEVICE#{id}"))))
            .condition_expression("targetUserId = :user AND signingPublicKey = :key AND candidateStatus = :pending AND deleteAt > :now")
            .update_expression("SET candidateStatus = :approved REMOVE deleteAt")
            .expression_attribute_values(":user",s(user))
            .expression_attribute_values(":key",s(signing))
            .expression_attribute_values(":pending",s(super::PENDING))
            .expression_attribute_values(":approved",s("approved"))
            .expression_attribute_values(":now",n(now)).build().map_err(|_|Failure::Unavailable)?;
        Ok(TransactWriteItem::builder().update(operation).build())
    }

    pub(crate) fn protocol_activate_membership(
        &self,
        household: &str,
        user: &str,
    ) -> Result<TransactWriteItem> {
        let operation = aws_sdk_dynamodb::types::Update::builder()
            .table_name(&self.table)
            .set_key(Some(super::membership_key(household, user)))
            .condition_expression("attribute_not_exists(pk) OR memberRole = :member")
            .update_expression("SET memberRole = :member")
            .expression_attribute_values(":member", s("caregiver"))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        Ok(TransactWriteItem::builder().update(operation).build())
    }

    pub(crate) fn protocol_attribute<'a>(&self, item: &'a Item, name: &str) -> Option<&'a str> {
        string(item, name)
    }

    pub(crate) fn protocol_attribute_number(&self, item: &Item, name: &str) -> Result<u64> {
        number(item, name)
    }
}

impl Store {
    pub(crate) async fn protocol_query<T: DeserializeOwned>(
        &self,
        pk: &str,
        prefix: &str,
        after: Option<&str>,
        limit: i32,
    ) -> Result<(Vec<(String, Document<T>)>, bool)> {
        let lower = after.unwrap_or(prefix);
        let end = format!("{prefix}\u{10ffff}");
        let result = agentbaby_telemetry::measure_result(
            "dynamodb.query",
            self.client
                .query()
                .table_name(&self.table)
                .key_condition_expression("pk = :pk AND sk BETWEEN :begin AND :end")
                .expression_attribute_values(":pk", s(pk))
                .expression_attribute_values(":begin", s(lower))
                .expression_attribute_values(":end", s(&end))
                .set_exclusive_start_key(after.map(|key| partition_key(pk, key)))
                .limit(limit)
                .consistent_read(true)
                .send(),
        )
        .await
        .map_err(|_| Failure::Unavailable)?;
        let more = result
            .last_evaluated_key
            .as_ref()
            .is_some_and(|key| !key.is_empty());
        let items = result
            .items()
            .iter()
            .map(|item| {
                Ok((
                    string(item, "sk").ok_or(Failure::Unavailable)?.to_owned(),
                    parse_doc(item)?,
                ))
            })
            .collect::<Result<Vec<_>>>()?;
        Ok((items, more))
    }
}
