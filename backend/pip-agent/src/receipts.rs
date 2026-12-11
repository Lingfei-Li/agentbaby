use std::collections::HashMap;

use aws_sdk_dynamodb::{Client, types::AttributeValue};

use crate::{MODEL_MS, Outcome, REPLAY_MS};

#[derive(Clone, Debug)]
pub(crate) struct Lease {
    pub key: String,
    pub fingerprint: String,
    pub deadline_ms: u64,
    pub expires_ms: u64,
}

impl Lease {
    pub fn new(key: String, fingerprint: String, now: u64) -> Self {
        Self {
            key,
            fingerprint,
            deadline_ms: now + MODEL_MS,
            expires_ms: now + REPLAY_MS,
        }
    }
}

pub(crate) enum Claim {
    Acquired(Lease),
    Existing(Lease, Option<Outcome>),
}

pub(crate) trait Receipts {
    async fn claim(&self, key: String, fingerprint: String, now: u64) -> Result<Claim, ()>;
    async fn finish(&self, lease: &Lease, outcome: Outcome) -> Result<Outcome, ()>;
}

pub(crate) struct DynamoReceipts {
    client: Client,
    table: String,
}

impl DynamoReceipts {
    pub fn new(client: Client, table: String) -> Self {
        Self { client, table }
    }

    async fn read(&self, key: &str) -> Result<(Lease, Option<Outcome>), ()> {
        let response = self
            .client
            .get_item()
            .table_name(&self.table)
            .key("pk", string(key))
            .consistent_read(true)
            .send()
            .await
            .map_err(|_| ())?;
        let item = response.item().ok_or(())?;
        let lease = Lease {
            key: key.to_owned(),
            fingerprint: text(item, "fingerprint")?.to_owned(),
            deadline_ms: number(item, "deadlineMs")?,
            expires_ms: number(item, "expiresMs")?,
        };
        let outcome = item
            .get("outcomeJson")
            .map(|value| serde_json::from_str(value.as_s().map_err(|_| ())?).map_err(|_| ()))
            .transpose()?;
        Ok((lease, outcome))
    }
}

impl Receipts for DynamoReceipts {
    async fn claim(&self, key: String, fingerprint: String, now: u64) -> Result<Claim, ()> {
        let lease = Lease::new(key, fingerprint, now);
        match self
            .client
            .put_item()
            .table_name(&self.table)
            .item("pk", string(&lease.key))
            .item("fingerprint", string(&lease.fingerprint))
            .item("deadlineMs", integer(lease.deadline_ms))
            .item("expiresMs", integer(lease.expires_ms))
            .item("deleteAt", integer(lease.expires_ms.div_ceil(1000)))
            .condition_expression("attribute_not_exists(pk) OR expiresMs <= :now")
            .expression_attribute_values(":now", integer(now))
            .send()
            .await
        {
            Ok(_) => Ok(Claim::Acquired(lease)),
            Err(error)
                if error
                    .as_service_error()
                    .is_some_and(|error| error.is_conditional_check_failed_exception()) =>
            {
                let (existing, outcome) = self.read(&lease.key).await?;
                if existing.expires_ms <= now {
                    return Err(());
                }
                Ok(Claim::Existing(existing, outcome))
            }
            Err(_) => Err(()),
        }
    }

    async fn finish(&self, lease: &Lease, outcome: Outcome) -> Result<Outcome, ()> {
        let encoded = serde_json::to_string(&outcome).map_err(|_| ())?;
        match self.client.update_item()
            .table_name(&self.table)
            .key("pk", string(&lease.key))
            .condition_expression("deadlineMs = :deadline AND fingerprint = :fingerprint AND attribute_not_exists(outcomeJson)")
            .update_expression("SET outcomeJson = :outcome")
            .expression_attribute_values(":deadline", integer(lease.deadline_ms))
            .expression_attribute_values(":fingerprint", string(&lease.fingerprint))
            .expression_attribute_values(":outcome", string(&encoded))
            .send()
            .await
        {
            Ok(_) => Ok(outcome),
            Err(error) if error.as_service_error().is_some_and(|error| error.is_conditional_check_failed_exception()) => {
                let (existing, outcome) = self.read(&lease.key).await?;
                if existing.deadline_ms != lease.deadline_ms || existing.fingerprint != lease.fingerprint {
                    return Err(());
                }
                outcome.ok_or(())
            }
            Err(_) => Err(()),
        }
    }
}

fn string(value: &str) -> AttributeValue {
    AttributeValue::S(value.into())
}

fn integer(value: u64) -> AttributeValue {
    AttributeValue::N(value.to_string())
}

fn text<'a>(item: &'a HashMap<String, AttributeValue>, field: &str) -> Result<&'a str, ()> {
    item.get(field)
        .and_then(|value| value.as_s().ok())
        .map(String::as_str)
        .ok_or(())
}

fn number(item: &HashMap<String, AttributeValue>, field: &str) -> Result<u64, ()> {
    item.get(field)
        .and_then(|value| value.as_n().ok())
        .and_then(|value| value.parse().ok())
        .ok_or(())
}
