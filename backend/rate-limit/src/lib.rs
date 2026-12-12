use std::{
    env,
    error::Error,
    io,
    net::IpAddr,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use aws_sdk_dynamodb::{
    Client,
    config::{Credentials, Region, SharedHttpClient, retry::RetryConfig, timeout::TimeoutConfig},
    types::{AttributeValue, Update},
};
use hmac::{Hmac, KeyInit, Mac};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

const MINUTE: u64 = 60;
const DAY: u64 = 86_400;

pub type SetupError = Box<dyn Error + Send + Sync>;

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum Actor {
    Guest(String),
    GuestInstallation(String),
    Account(String),
}

impl Actor {
    pub fn account(event: &Value, issuer: &str) -> Option<Self> {
        let claims = &event["requestContext"]["authorizer"]["jwt"]["claims"];
        if claims["iss"].as_str() != Some(issuer) || claims["token_use"].as_str() != Some("access")
        {
            return None;
        }
        Self::verified_account(issuer, claims["sub"].as_str()?)
    }

    pub fn verified_account(issuer: &str, subject: &str) -> Option<Self> {
        if !(1..=255).contains(&subject.len())
            || !subject.bytes().all(|b| (b' '..=b'~').contains(&b))
        {
            return None;
        }
        let mut hash = Sha256::new();
        hash.update(issuer);
        hash.update([0]);
        hash.update(subject);
        Some(Self::Account(hex::encode(hash.finalize())))
    }

    pub fn guest(event: &Value, pepper: &[u8], now: u64) -> Option<Self> {
        let address: IpAddr = event["requestContext"]["http"]["sourceIp"]
            .as_str()?
            .parse()
            .ok()?;
        let mut mac = Hmac::<Sha256>::new_from_slice(pepper).ok()?;
        mac.update(&(now / MINUTE).to_be_bytes());
        match address.to_canonical() {
            IpAddr::V4(ip) => {
                mac.update(b"guest-v4\0");
                mac.update(&ip.octets());
            }
            IpAddr::V6(ip) => {
                mac.update(b"guest-v6\0");
                mac.update(&ip.octets()[..8]);
            }
        }
        Some(Self::Guest(hex::encode(mac.finalize().into_bytes())))
    }
}

#[derive(Clone, Copy)]
pub struct Limits {
    pub guest_per_minute: u64,
    pub account_per_minute: u64,
    pub model_per_minute: u64,
    pub model_basic_per_day: u64,
    pub model_guest_per_day: u64,
    pub model_elevated_per_day: u64,
    pub model_global_per_day: u64,
}

impl Limits {
    fn configured() -> Result<Self, SetupError> {
        let limits = Self {
            guest_per_minute: limit("RATE_GUEST_PER_MINUTE")?,
            account_per_minute: limit("RATE_ACCOUNT_PER_MINUTE")?,
            model_per_minute: limit("RATE_MODEL_PER_MINUTE")?,
            model_basic_per_day: limit("RATE_MODEL_BASIC_PER_DAY")?,
            model_guest_per_day: limit("RATE_MODEL_GUEST_PER_DAY")?,
            model_elevated_per_day: limit("RATE_MODEL_ELEVATED_PER_DAY")?,
            model_global_per_day: limit("RATE_MODEL_GLOBAL_PER_DAY")?,
        };
        if limits.model_basic_per_day > limits.model_elevated_per_day {
            return Err(io::Error::other("Daily model limit exceeds elevated limit").into());
        }
        Ok(limits)
    }
}

fn limit(name: &str) -> Result<u64, SetupError> {
    let value = env::var(name)?.parse::<u64>()?;
    if value == 0 {
        return Err(io::Error::other("Rate limit must be positive").into());
    }
    Ok(value)
}

#[derive(Debug, Eq, PartialEq)]
pub enum Rejection {
    Limited(u64),
    Unavailable,
}

impl Rejection {
    pub fn reply(self) -> Value {
        self.respond(|code| json!({"error":code}))
    }

    pub fn respond(self, body: impl FnOnce(&str) -> Value) -> Value {
        let mut headers = json!({"content-type":"application/json", "cache-control":"no-store"});
        let (status, code) = match self {
            Self::Limited(seconds) => {
                headers["retry-after"] = json!(seconds.max(1).to_string());
                (429, "rate_limited")
            }
            Self::Unavailable => (503, "rate_limiter_unavailable"),
        };
        json!({"statusCode":status,"headers":headers,"body":body(code).to_string()})
    }
}

#[derive(Clone)]
pub struct Limiter {
    client: Client,
    table: String,
    entitlements: Option<String>,
    limits: Limits,
}

impl Limiter {
    pub fn configured(http: SharedHttpClient) -> Result<Self, SetupError> {
        let config = aws_sdk_dynamodb::Config::builder()
            .behavior_version_latest()
            .region(Region::new(env::var("AWS_REGION")?))
            .credentials_provider(Credentials::new(
                env::var("AWS_ACCESS_KEY_ID")?,
                env::var("AWS_SECRET_ACCESS_KEY")?,
                Some(env::var("AWS_SESSION_TOKEN")?),
                None,
                "LambdaExecutionRole",
            ))
            .http_client(http)
            // An uncertain UpdateItem outcome cannot be safely retried.
            .retry_config(RetryConfig::disabled())
            .timeout_config(
                TimeoutConfig::builder()
                    .operation_timeout(Duration::from_millis(800))
                    .build(),
            )
            .build();
        let mut limiter = Self::new(
            Client::from_conf(config),
            env::var("RATE_TABLE")?,
            Limits::configured()?,
        );
        limiter.entitlements = env::var("RATE_ENTITLEMENTS_TABLE").ok();
        Ok(limiter)
    }

    pub fn new(client: Client, table: String, limits: Limits) -> Self {
        Self {
            client,
            table,
            entitlements: None,
            limits,
        }
    }

    pub fn with_entitlements(mut self, table: String) -> Self {
        self.entitlements = Some(table);
        self
    }

    pub async fn admit(&self, actor: &Actor, now: u64) -> Result<(), Rejection> {
        let (scope, id, cap) = match actor {
            Actor::Guest(id) => ("request#guest", id, self.limits.guest_per_minute),
            Actor::GuestInstallation(id) => (
                "request#guest-installation",
                id,
                self.limits.guest_per_minute,
            ),
            Actor::Account(id) => ("request#account", id, self.limits.account_per_minute),
        };
        let counter = Counter::new(scope, id, now, MINUTE, cap);
        let result = agentbaby_telemetry::measure_result(
            "dynamodb.update_item",
            self.client
                .update_item()
                .table_name(&self.table)
                .key("pk", text(&counter.key))
                .condition_expression(Counter::CONDITION)
                .update_expression(Counter::UPDATE)
                .expression_attribute_values(":cap", number(counter.cap))
                .expression_attribute_values(":delete", number(counter.delete_at))
                .expression_attribute_values(":one", number(1))
                .send(),
        )
        .await;
        match result {
            Ok(_) => Ok(()),
            Err(error)
                if error
                    .as_service_error()
                    .is_some_and(|e| e.is_conditional_check_failed_exception()) =>
            {
                Err(Rejection::Limited(counter.retry_after(now)))
            }
            Err(_) => Err(Rejection::Unavailable),
        }
    }

    pub async fn admit_public(&self, event: &Value, pepper: &[u8]) -> Result<(), Rejection> {
        let now = epoch_seconds();
        let actor = Actor::guest(event, pepper, now).ok_or(Rejection::Unavailable)?;
        self.admit(&actor, now).await
    }

    pub async fn admit_verified(&self, event: &Value, issuer: &str) -> Result<(), Rejection> {
        if let Some(actor) = Actor::account(event, issuer) {
            self.admit(&actor, epoch_seconds()).await?;
        }
        Ok(())
    }

    pub async fn model_budget(&self, account: &str, now: u64) -> Result<ModelBudget, Rejection> {
        if account.starts_with("guest#") {
            return Ok(self.basic_model_budget(account, now, self.limits.model_guest_per_day));
        }
        let entitlement_table = self.entitlements.as_deref().ok_or(Rejection::Unavailable)?;
        let entitlement_key = format!("entitlement#{account}");
        let row = agentbaby_telemetry::measure_result(
            "dynamodb.get_item",
            self.client
                .get_item()
                .table_name(entitlement_table)
                .key("pk", text(&entitlement_key))
                .consistent_read(true)
                .send(),
        )
        .await
        .map_err(|_| Rejection::Unavailable)?;
        let elevated = match row.item() {
            None => false,
            Some(row) => match row
                .get("tier")
                .and_then(|value| value.as_s().ok())
                .map(String::as_str)
            {
                Some("basic") => false,
                Some("elevated") => true,
                _ => return Err(Rejection::Unavailable),
            },
        };
        let mut budget = self.basic_model_budget(account, now, self.limits.model_basic_per_day);
        if elevated {
            budget.day.cap = self.limits.model_elevated_per_day;
            budget.elevated_entitlement = Some((entitlement_table.to_owned(), entitlement_key));
        }
        Ok(budget)
    }

    fn basic_model_budget(&self, principal: &str, now: u64, daily_cap: u64) -> ModelBudget {
        ModelBudget {
            minute: Counter::new(
                "model#minute",
                principal,
                now,
                MINUTE,
                self.limits.model_per_minute,
            ),
            day: Counter::new("model#day", principal, now, DAY, daily_cap),
            global: Counter::new(
                "model#global",
                "dev",
                now,
                DAY,
                self.limits.model_global_per_day,
            ),
            elevated_entitlement: None,
        }
    }

    pub fn table(&self) -> &str {
        &self.table
    }
}

pub struct ModelBudget {
    pub minute: Counter,
    pub day: Counter,
    pub global: Counter,
    pub elevated_entitlement: Option<(String, String)>,
}

pub struct Counter {
    key: String,
    cap: u64,
    reset_at: u64,
    delete_at: u64,
}

impl Counter {
    const CONDITION: &str = "attribute_not_exists(hits) OR hits < :cap";
    const UPDATE: &str = "SET deleteAt = :delete ADD hits :one";

    fn new(scope: &str, id: &str, now: u64, period: u64, cap: u64) -> Self {
        let window = now / period;
        let reset_at = (window + 1) * period;
        Self {
            key: format!("{scope}#{id}#{window}"),
            cap,
            reset_at,
            delete_at: reset_at + MINUTE,
        }
    }

    pub fn retry_after(&self, now: u64) -> u64 {
        self.reset_at.saturating_sub(now).max(1)
    }

    pub fn transaction_update(&self, table: &str) -> Result<Update, Rejection> {
        Update::builder()
            .table_name(table)
            .key("pk", text(&self.key))
            .condition_expression(Self::CONDITION)
            .update_expression(Self::UPDATE)
            .expression_attribute_values(":cap", number(self.cap))
            .expression_attribute_values(":delete", number(self.delete_at))
            .expression_attribute_values(":one", number(1))
            .build()
            .map_err(|_| Rejection::Unavailable)
    }
}

pub fn guest_pepper() -> Result<Vec<u8>, SetupError> {
    let key = hex::decode(env::var("RATE_GUEST_PEPPER")?)?;
    if key.len() != 32 {
        return Err(io::Error::other("Invalid guest actor key").into());
    }
    Ok(key)
}

pub fn epoch_seconds() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs()
}

fn text(value: &str) -> AttributeValue {
    AttributeValue::S(value.into())
}

fn number(value: u64) -> AttributeValue {
    AttributeValue::N(value.to_string())
}
