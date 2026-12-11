use aws_sdk_dynamodb::types::{Get, Put, TransactGetItem, TransactWriteItem, Update};
use serde::Serialize;

use super::{
    Item, METADATA, OWNER, Result, Store, active_role, key, membership_key, n, number,
    partition_key, profile_key, s, string,
};
use crate::Failure;

const PREFERENCE_RECEIPT_LIFETIME: u64 = 30 * 24 * 60 * 60;

#[derive(Clone, Copy)]
pub(crate) enum Target<'a> {
    User,
    Household(&'a str),
}

impl Target<'_> {
    fn key(self, user: &str) -> Item {
        match self {
            Self::User => profile_key(user),
            Self::Household(household) => key(household, METADATA),
        }
    }

    fn scope(self) -> String {
        match self {
            Self::User => "USER".to_owned(),
            Self::Household(household) => format!("HOUSEHOLD#{household}"),
        }
    }
}

pub(crate) struct Patch<'a> {
    pub target: Target<'a>,
    pub user: &'a str,
    pub idempotency_key: &'a str,
    pub fingerprint: &'a str,
    pub expected: u64,
    pub locale: &'a str,
    pub now: u64,
}

#[derive(Serialize)]
pub(crate) struct Preference {
    locale: Option<String>,
    pub revision: u64,
}

struct Snapshot {
    revision: u64,
    replay: Option<Preference>,
}

impl Store {
    pub(crate) async fn get_preference(
        &self,
        target: Target<'_>,
        user: &str,
    ) -> Result<Preference> {
        let (state, _) = self.preference_rows(target, user, None, false).await?;
        Ok(state)
    }

    pub(crate) async fn patch_preference(&self, patch: Patch<'_>) -> Result<Preference> {
        let state = self.preference_snapshot(&patch).await?;
        if let Some(replay) = state.replay {
            return Ok(replay);
        }
        if state.revision != patch.expected {
            return Err(Failure::PreconditionFailed);
        }

        let next = patch.expected.checked_add(1).ok_or(Failure::Unavailable)?;
        let condition = if patch.expected == 0 {
            "attribute_exists(pk) AND attribute_not_exists(erasureJob) AND (attribute_not_exists(preferenceRevision) OR preferenceRevision = :expected)"
        } else {
            "attribute_not_exists(erasureJob) AND preferenceRevision = :expected"
        };
        let mut update = Update::builder()
            .table_name(&self.table)
            .set_key(Some(patch.target.key(patch.user)))
            .update_expression("SET preferenceLocale = :locale, preferenceRevision = :next")
            .expression_attribute_values(":expected", n(patch.expected))
            .expression_attribute_values(":next", n(next))
            .expression_attribute_values(":locale", s(patch.locale));
        update = match patch.target {
            Target::User => update.condition_expression(condition),
            Target::Household(_) => update
                .condition_expression(format!("ownerUserId = :owner AND ({condition})"))
                .expression_attribute_values(":owner", s(patch.user)),
        };
        let write = TransactWriteItem::builder()
            .update(update.build().map_err(|_| Failure::Unavailable)?)
            .build();
        let mut receipt = receipt_key(patch.target, patch.user, patch.idempotency_key);
        receipt.extend([
            ("fingerprint".into(), s(patch.fingerprint)),
            ("locale".into(), s(patch.locale)),
            ("revision".into(), n(next)),
            (
                "deleteAt".into(),
                n(patch.now + PREFERENCE_RECEIPT_LIFETIME),
            ),
        ]);
        let reserve = Put::builder()
            .table_name(&self.table)
            .set_item(Some(receipt))
            .condition_expression("attribute_not_exists(pk) OR deleteAt <= :now")
            .expression_attribute_values(":now", n(patch.now))
            .build()
            .map_err(|_| Failure::Unavailable)?;
        let reserve = TransactWriteItem::builder().put(reserve).build();

        let persisted = match patch.target {
            Target::User => self.transact([write, reserve]).await?,
            Target::Household(household) => {
                self.transact([
                    self.membership_check(household, patch.user)?,
                    self.protocol_profile_check(patch.user)?,
                    write,
                    reserve,
                ])
                .await?
            }
        };
        if persisted {
            return Ok(Preference {
                locale: Some(patch.locale.to_owned()),
                revision: next,
            });
        }

        let current = self.preference_snapshot(&patch).await?;
        if let Some(replay) = current.replay {
            return Ok(replay);
        }
        if current.revision != patch.expected {
            return Err(Failure::PreconditionFailed);
        }
        Err(Failure::Unavailable)
    }

    async fn preference_snapshot(&self, patch: &Patch<'_>) -> Result<Snapshot> {
        let receipt = receipt_key(patch.target, patch.user, patch.idempotency_key);
        let (current, receipt) = self
            .preference_rows(patch.target, patch.user, Some(receipt), true)
            .await?;
        let replay = match receipt {
            Some(receipt) if number(&receipt, "deleteAt")? > patch.now => {
                if string(&receipt, "fingerprint") != Some(patch.fingerprint) {
                    return Err(Failure::IdempotencyConflict);
                }
                let locale = string(&receipt, "locale").ok_or(Failure::Unavailable)?;
                Some(Preference {
                    locale: Some(locale.to_owned()),
                    revision: number(&receipt, "revision")?,
                })
            }
            _ => None,
        };
        Ok(Snapshot {
            revision: current.revision,
            replay,
        })
    }

    async fn preference_rows(
        &self,
        target: Target<'_>,
        user: &str,
        receipt_key: Option<Item>,
        owner_only: bool,
    ) -> Result<(Preference, Option<Item>)> {
        let mut keys = vec![target.key(user)];
        if let Target::Household(household) = target {
            if self
                .restore_denied(&super::erasure::household_marker(household))
                .await?
            {
                return Err(Failure::NotFound);
            }
            keys.push(membership_key(household, user));
        }
        let receipt_index = receipt_key.as_ref().map(|_| keys.len());
        keys.extend(receipt_key);
        let count = keys.len();
        let reads = keys
            .into_iter()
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
        if rows.len() != count {
            return Err(Failure::Unavailable);
        }
        let current = rows[0].item().ok_or(Failure::NotFound)?;
        if current.contains_key("erasureJob") {
            return Err(Failure::NotFound);
        }
        if let Target::Household(_) = target {
            let role = rows[1]
                .item()
                .and_then(active_role)
                .ok_or(Failure::NotFound)?;
            let owner = string(current, "ownerUserId").ok_or(Failure::NotFound)?;
            if (role == OWNER) != (owner == user) || (owner_only && role != OWNER) {
                return Err(Failure::NotFound);
            }
        }
        let view = if current.contains_key("preferenceRevision") {
            Preference {
                locale: Some(
                    string(current, "preferenceLocale")
                        .ok_or(Failure::Unavailable)?
                        .to_owned(),
                ),
                revision: number(current, "preferenceRevision")?,
            }
        } else {
            Preference {
                locale: None,
                revision: 0,
            }
        };
        let receipt = receipt_index.and_then(|index| rows[index].item().cloned());
        Ok((view, receipt))
    }
}

fn receipt_key(target: Target<'_>, user: &str, id: &str) -> Item {
    partition_key(
        &format!("USER#{user}"),
        &format!("IDEMPOTENCY#PREFERENCES#{}#{id}", target.scope()),
    )
}
