use std::{collections::HashMap, time::Duration};

use agentbaby_rate_limit::{Limiter, Rejection};
use aws_sdk_dynamodb::{
    Client,
    types::{AttributeValue, ConditionCheck, Put, TransactWriteItem},
};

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
    async fn claim(
        &self,
        account: &str,
        key: String,
        fingerprint: String,
        now: u64,
    ) -> Result<Claim, Rejection>;
    async fn finish(&self, lease: &Lease, outcome: Outcome) -> Result<Outcome, ()>;
}

pub(crate) struct DynamoReceipts {
    client: Client,
    table: String,
    limiter: Limiter,
}

impl DynamoReceipts {
    pub fn new(client: Client, table: String, limiter: Limiter) -> Self {
        Self {
            client,
            table,
            limiter,
        }
    }

    async fn read(&self, key: &str) -> Result<Option<(Lease, Option<Outcome>)>, ()> {
        let response = agentbaby_telemetry::measure_result(
            "dynamodb.get_item",
            self.client
                .get_item()
                .table_name(&self.table)
                .key("pk", string(key))
                .consistent_read(true)
                .send(),
        )
        .await
        .map_err(|_| ())?;
        let Some(item) = response.item() else {
            return Ok(None);
        };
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
        Ok(Some((lease, outcome)))
    }
}

impl Receipts for DynamoReceipts {
    async fn claim(
        &self,
        account: &str,
        key: String,
        fingerprint: String,
        now: u64,
    ) -> Result<Claim, Rejection> {
        let budget = self.limiter.model_budget(account, now / 1000);
        let receipt = self.read(&key);
        tokio::pin!(budget, receipt);
        // A replay only needs the receipt, including when the entitlement read fails.
        let (existing, ready_budget) = tokio::select! {
            biased;
            existing = &mut receipt => (existing, None),
            budget = &mut budget => (receipt.await, Some(budget)),
        };
        let existing = existing.map_err(|_| Rejection::Unavailable)?;
        if let Some((lease, outcome)) = existing.filter(|(lease, _)| lease.expires_ms > now) {
            return Ok(Claim::Existing(lease, outcome));
        }

        let budget = match ready_budget {
            Some(result) => result?,
            None => budget.await?,
        };
        let lease = Lease::new(key.clone(), fingerprint, now);
        let now_seconds = now / 1000;
        let counters = [&budget.minute, &budget.day, &budget.global];
        let limiter_table = self.limiter.table();
        let receipt = Put::builder()
            .table_name(&self.table)
            .item("pk", string(&lease.key))
            .item("fingerprint", string(&lease.fingerprint))
            .item("deadlineMs", integer(lease.deadline_ms))
            .item("expiresMs", integer(lease.expires_ms))
            .item("deleteAt", integer(lease.expires_ms.div_ceil(1000)))
            .condition_expression("attribute_not_exists(pk) OR expiresMs <= :now")
            .expression_attribute_values(":now", integer(now))
            .build()
            .map_err(|_| Rejection::Unavailable)?;
        let mut items = vec![TransactWriteItem::builder().put(receipt).build()];
        for counter in counters {
            items.push(
                TransactWriteItem::builder()
                    .update(counter.transaction_update(limiter_table)?)
                    .build(),
            );
        }
        if let Some((table, key)) = budget.elevated_entitlement {
            let check = ConditionCheck::builder()
                .table_name(table)
                .key("pk", string(&key))
                .condition_expression("tier = :elevated")
                .expression_attribute_values(":elevated", string("elevated"))
                .build()
                .map_err(|_| Rejection::Unavailable)?;
            items.push(TransactWriteItem::builder().condition_check(check).build());
        }
        for attempt in 0..3 {
            let result = agentbaby_telemetry::measure_result(
                "dynamodb.transact_write_items",
                self.client
                    .transact_write_items()
                    .set_transact_items(Some(items.clone()))
                    .send(),
            )
            .await;
            let error = match result {
                Ok(_) => return Ok(Claim::Acquired(lease)),
                Err(error) => error,
            };
            let Some(aws_sdk_dynamodb::operation::transact_write_items::TransactWriteItemsError::TransactionCanceledException(cancelled)) =
                error.as_service_error()
            else { return Err(Rejection::Unavailable) };
            let reasons = cancelled.cancellation_reasons();
            let reason = |index: usize| reasons.get(index).and_then(|reason| reason.code());
            if reason(0) == Some("ConditionalCheckFailed") {
                return self
                    .read(&lease.key)
                    .await
                    .map_err(|_| Rejection::Unavailable)?
                    .filter(|(existing, _)| existing.expires_ms > now)
                    .map(|(existing, outcome)| Claim::Existing(existing, outcome))
                    .ok_or(Rejection::Unavailable);
            }
            if let Some(retry_after) = counters
                .iter()
                .enumerate()
                .filter(|(index, _)| reason(index + 1) == Some("ConditionalCheckFailed"))
                .map(|(_, counter)| counter.retry_after(now_seconds))
                .max()
            {
                return Err(Rejection::Limited(retry_after));
            }
            if attempt == 2
                || !reasons
                    .iter()
                    .any(|reason| reason.code() == Some("TransactionConflict"))
            {
                return Err(Rejection::Unavailable);
            }
            tokio::time::sleep(Duration::from_millis(12 * (attempt + 1))).await;
        }
        Err(Rejection::Unavailable)
    }

    async fn finish(&self, lease: &Lease, outcome: Outcome) -> Result<Outcome, ()> {
        let encoded = serde_json::to_string(&outcome).map_err(|_| ())?;
        match agentbaby_telemetry::measure_result("dynamodb.update_item", self.client.update_item()
            .table_name(&self.table)
            .key("pk", string(&lease.key))
            .condition_expression("deadlineMs = :deadline AND fingerprint = :fingerprint AND attribute_not_exists(outcomeJson)")
            .update_expression("SET outcomeJson = :outcome")
            .expression_attribute_values(":deadline", integer(lease.deadline_ms))
            .expression_attribute_values(":fingerprint", string(&lease.fingerprint))
            .expression_attribute_values(":outcome", string(&encoded))
            .send()
            ).await
        {
            Ok(_) => Ok(outcome),
            Err(error) if error.as_service_error().is_some_and(|error| error.is_conditional_check_failed_exception()) => {
                let (existing, outcome) = self.read(&lease.key).await?.ok_or(())?;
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
