use aws_sdk_dynamodb::error::ProvideErrorMetadata;
use aws_sdk_dynamodb::types::{AttributeValue, Put, TransactWriteItem, Update};

use super::{METADATA, Result, Store, key, n, partition_key, profile_key, s};
use crate::Failure;
use crate::store::protocol::Key;
use serde::{Deserialize, Serialize};

pub(crate) fn profile_marker(user: &str) -> Key {
    Key::new(format!("ERASED-USER#{user}"), "MARKER")
}

pub(crate) fn private_scope_marker(scope: &str) -> Key {
    Key::new(format!("ERASED-SCOPE#{scope}"), "MARKER")
}

pub(crate) fn household_marker(household: &str) -> Key {
    Key::new(format!("ERASED-HOUSEHOLD#{household}"), "MARKER")
}

#[derive(Deserialize, Serialize)]
pub(crate) struct EnrollmentReference {
    pub household: String,
    pub row: String,
}

pub(crate) fn enrollment_reference(user: &str, household: &str, row: &str) -> Key {
    Key::new(
        format!("USER#{user}"),
        format!("ERASE-XREF#{household}#{row}"),
    )
}

impl Store {
    pub(crate) fn durable_erasure_marker(&self, key: &Key, now: u64) -> Result<TransactWriteItem> {
        let table = self.erasure_ledger.as_deref().ok_or(Failure::Unavailable)?;
        let mut row = partition_key("RESTORE-SUPPRESSION", &key.pk);
        row.insert("erasedAt".into(), n(now));
        let put = Put::builder()
            .table_name(table)
            .set_item(Some(row))
            .condition_expression("attribute_not_exists(pk)")
            .build()
            .map_err(|_| Failure::Unavailable)?;
        Ok(TransactWriteItem::builder().put(put).build())
    }

    pub(crate) async fn restore_denied(&self, key: &Key) -> Result<bool> {
        let Some(table) = &self.erasure_ledger else {
            return Ok(false);
        };
        agentbaby_telemetry::measure_result(
            "dynamodb.get_item",
            self.client
                .get_item()
                .table_name(table)
                .set_key(Some(partition_key("RESTORE-SUPPRESSION", &key.pk)))
                .consistent_read(true)
                .send(),
        )
        .await
        .map(|output| output.item().is_some())
        .map_err(|_| Failure::Unavailable)
    }

    pub(crate) async fn erasure_blocked(&self, user: &str) -> Result<bool> {
        let marker = profile_marker(user);
        if self.read_item(marker.item()).await?.is_some() {
            return Ok(true);
        }
        self.restore_denied(&marker).await
    }

    pub(crate) fn close_profile(
        &self,
        user: &str,
        revision: u64,
        job: &str,
    ) -> Result<Vec<TransactWriteItem>> {
        let action = Update::builder()
            .table_name(&self.table)
            .set_key(Some(profile_key(user)))
            .update_expression("SET erasureJob = :job")
            .condition_expression(format!(
                "ownedHouseholds = :zero AND attribute_not_exists(erasureJob) AND {}",
                revision_condition(revision)
            ))
            .expression_attribute_values(":zero", n(0))
            .expression_attribute_values(":revision", n(revision))
            .expression_attribute_values(":job", s(job))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        Ok(vec![
            self.protocol_write(&profile_marker(user), None, &true)?,
            TransactWriteItem::builder().update(action).build(),
        ])
    }

    pub(crate) fn close_household(
        &self,
        household: &str,
        user: &str,
        revision: u64,
        job: &str,
        tracked: bool,
    ) -> Result<Vec<TransactWriteItem>> {
        let action = Update::builder()
            .table_name(&self.table)
            .set_key(Some(key(household, METADATA)))
            .update_expression("SET erasureJob = :job")
            .condition_expression(format!(
                "ownerUserId = :owner AND attribute_not_exists(erasureJob) AND {}",
                revision_condition(revision)
            ))
            .expression_attribute_values(":owner", s(user))
            .expression_attribute_values(":revision", n(revision))
            .expression_attribute_values(":job", s(job))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        let profile = if tracked {
            let update = Update::builder()
                .table_name(&self.table)
                .set_key(Some(profile_key(user)))
                .update_expression("ADD ownedHouseholds :minus")
                .condition_expression(
                    "ownedHouseholds > :zero AND attribute_not_exists(erasureJob)",
                )
                .expression_attribute_values(":zero", n(0))
                .expression_attribute_values(":minus", AttributeValue::N("-1".into()))
                .build()
                .map_err(|_| Failure::Unavailable)?;
            TransactWriteItem::builder().update(update).build()
        } else {
            self.protocol_profile_check(user)?
        };
        Ok(vec![
            profile,
            self.membership_check(household, user)?,
            self.protocol_write(&household_marker(household), None, &true)?,
            TransactWriteItem::builder().update(action).build(),
        ])
    }

    pub(crate) fn record_erasure_reference(
        &self,
        user: &str,
        household: &str,
        row: &str,
    ) -> Result<TransactWriteItem> {
        self.protocol_write(
            &enrollment_reference(user, household, row),
            None,
            &EnrollmentReference {
                household: household.into(),
                row: row.into(),
            },
        )
    }

    pub(crate) async fn delete_shared_enrollment_row(
        &self,
        actor: &str,
        household: &str,
        row: &str,
    ) -> Result<()> {
        let recipient = format!("MEMBER#{actor}");
        let mut delete = self
            .client
            .delete_item()
            .table_name(&self.table)
            .set_key(Some(key(household, row)));
        delete = if row == recipient {
            delete
                .condition_expression("attribute_not_exists(pk) OR memberRole = :caregiver")
                .expression_attribute_values(":caregiver", s("caregiver"))
        } else if row.starts_with("DEVICE#") || row.starts_with("INVITE#") {
            delete
                .condition_expression("attribute_not_exists(pk) OR targetUserId = :actor")
                .expression_attribute_values(":actor", s(actor))
        } else {
            return Err(Failure::InvalidRequest);
        };
        delete.send().await.map(|_| ()).map_err(|error| {
            cleanup_error(
                "scoped row deletion",
                error.as_service_error().and_then(|e| e.code()),
            )
        })
    }

    pub(crate) async fn tracked_owned_households(&self, user: &str) -> Result<Option<u64>> {
        let profile = self
            .read_item(profile_key(user))
            .await?
            .ok_or(Failure::NotFound)?;
        profile
            .contains_key("ownedHouseholds")
            .then(|| super::number(&profile, "ownedHouseholds"))
            .transpose()
    }

    pub(crate) async fn protocol_delete_document(&self, key: &Key, version: u64) -> Result<()> {
        agentbaby_telemetry::measure_result(
            "dynamodb.delete_item",
            self.client
                .delete_item()
                .table_name(&self.table)
                .set_key(Some(key.item()))
                .condition_expression("#v = :version")
                .expression_attribute_names("#v", "version")
                .expression_attribute_values(":version", n(version))
                .send(),
        )
        .await
        .map(|_| ())
        .map_err(|error| {
            cleanup_error(
                "version-checked row deletion",
                error.as_service_error().and_then(|e| e.code()),
            )
        })
    }

    pub(crate) async fn erase_partition_page(
        &self,
        pk: &str,
        preserve: Option<&str>,
    ) -> Result<bool> {
        let request = self
            .client
            .query()
            .table_name(&self.table)
            .key_condition_expression("pk = :pk")
            .expression_attribute_values(":pk", s(pk))
            .projection_expression("sk, targetUserId")
            .consistent_read(true)
            .limit(24);
        let output = request.send().await.map_err(|error| {
            cleanup_error(
                "partition query",
                error.as_service_error().and_then(|e| e.code()),
            )
        })?;
        let mut deleted = false;
        for row in output.items() {
            let sk = super::string(row, "sk").ok_or(Failure::Unavailable)?;
            // DynamoDB Query filter expressions cannot reference primary-key attributes.
            if preserve == Some(sk) {
                continue;
            }
            if let Some(household) = pk.strip_prefix("HOUSEHOLD#") {
                let recipient = sk
                    .strip_prefix("MEMBER#")
                    .or_else(|| super::string(row, "targetUserId"));
                if let Some(user) = recipient.filter(|id| crate::opaque_user_id(id)) {
                    // Keep the source row until its exact reverse lookup has been removed.
                    self.erase_closed_row(enrollment_reference(user, household, sk).item())
                        .await?;
                }
            }
            self.erase_closed_row(partition_key(pk, sk)).await?;
            deleted = true;
        }
        Ok(!deleted && output.last_evaluated_key().is_none())
    }

    async fn erase_closed_row(&self, key: super::Item) -> Result<()> {
        agentbaby_telemetry::measure_result(
            "dynamodb.delete_item",
            self.client
                .delete_item()
                .table_name(&self.table)
                .set_key(Some(key))
                .send(),
        )
        .await
        .map(|_| ())
        .map_err(|error| {
            cleanup_error(
                "closed partition deletion",
                error.as_service_error().and_then(|e| e.code()),
            )
        })
    }
}

fn cleanup_error(stage: &str, code: Option<&str>) -> Failure {
    eprintln!(
        "Erasure {stage} failed: {}",
        code.unwrap_or("transport_or_timeout")
    );
    Failure::Unavailable
}

fn revision_condition(revision: u64) -> &'static str {
    if revision == 0 {
        "(attribute_not_exists(preferenceRevision) OR preferenceRevision = :revision)"
    } else {
        "preferenceRevision = :revision"
    }
}
