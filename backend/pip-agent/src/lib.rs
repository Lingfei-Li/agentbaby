mod input;
mod model;
mod receipts;

use std::{
    env,
    future::Future,
    time::{Duration, SystemTime, UNIX_EPOCH},
};

use agentbaby_rate_limit::{Actor, Limiter, Rejection, epoch_seconds};
use aws_sdk_dynamodb::config::{Credentials, Region, SharedHttpClient, timeout::TimeoutConfig};
use lambda_runtime::Error;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use tokio::time::timeout;

use model::Model;
use receipts::{Claim, DynamoReceipts, Receipts};

const ROUTE: &str = "POST /v1/agent/turns";
const MAX_BODY: usize = 16 * 1024;
const MODEL_MS: u64 = 5_000;
const REPLAY_MS: u64 = 600_000;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
struct Turn {
    turn_id: String,
    input: Value,
    #[serde(default)]
    model: Model,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
pub(crate) enum Outcome {
    Output(String),
    InvalidModelResponse,
    ModelUnavailable,
    TurnTimeout,
}

#[derive(Clone, Copy)]
enum Failure {
    AuthenticationRequired,
    InvalidRequest,
    RequestTooLarge,
    UnsupportedMediaType,
    InputRejected,
    TurnConflict,
    TurnUnavailable,
}

impl Failure {
    fn reply(self, turn: Option<&str>) -> Value {
        let (status, code) = match self {
            Self::AuthenticationRequired => (401, "authentication_required"),
            Self::InvalidRequest => (400, "invalid_request"),
            Self::RequestTooLarge => (413, "request_too_large"),
            Self::UnsupportedMediaType => (415, "unsupported_media_type"),
            Self::InputRejected => (403, "input_rejected"),
            Self::TurnConflict => (409, "turn_conflict"),
            Self::TurnUnavailable => (503, "turn_unavailable"),
        };
        error_response(status, code, turn)
    }
}

async fn dispatch<Call, Reply>(
    event: &Value,
    issuer: &str,
    receipts: &impl Receipts,
    call: Call,
) -> Value
where
    Call: FnOnce(Model, String) -> Reply,
    Reply: Future<Output = Outcome>,
{
    let Some((actor, subject)) = turn_actor(event, issuer) else {
        return Failure::AuthenticationRequired.reply(None);
    };
    let (request, body) = match parse_turn(event) {
        Ok(parsed) => parsed,
        Err(error) => return error.reply(None),
    };
    let id = Some(request.turn_id.as_str());

    if !input::is_allowed(&request.input) {
        return Failure::InputRejected.reply(id);
    }

    let (budget, key) = match actor {
        Actor::Account(account) => (
            account,
            digest(format!("{issuer}\0{subject}\0{}", request.turn_id).as_bytes()),
        ),
        Actor::GuestInstallation(installation) => (
            format!("guest#{installation}"),
            digest(format!("guest\0{installation}\0{}", request.turn_id).as_bytes()),
        ),
        Actor::Guest(_) => unreachable!("network buckets cannot authorize turns"),
    };
    let fingerprint = digest(body.as_bytes());
    let now = clock_ms();
    let claim = match agentbaby_telemetry::measure_result(
        "receipt.claim",
        receipts.claim(&budget, key, fingerprint.clone(), now),
    )
    .await
    {
        Ok(claim) => claim,
        Err(error @ Rejection::Limited(_)) => {
            return error.respond(|code| json!({"turnId":id,"error":{"code":code}}));
        }
        Err(Rejection::Unavailable) => return Failure::TurnUnavailable.reply(id),
    };
    let (lease, outcome) = match claim {
        Claim::Existing(lease, _) if lease.fingerprint != fingerprint => {
            return Failure::TurnConflict.reply(id);
        }
        Claim::Existing(_, Some(outcome)) => return turn_response(request.turn_id, outcome),
        Claim::Existing(lease, None) if clock_ms() < lease.deadline_ms => {
            return response(202, json!({"turnId": request.turn_id}), true);
        }
        Claim::Existing(lease, None) => (lease, Outcome::TurnTimeout),
        Claim::Acquired(lease) => {
            let remaining = lease.deadline_ms.saturating_sub(clock_ms());
            let outcome = if remaining == 0 {
                Outcome::TurnTimeout
            } else {
                let input = match request.input {
                    Value::String(text) => text,
                    other => other.to_string(),
                };
                timeout(Duration::from_millis(remaining), call(request.model, input))
                    .await
                    .unwrap_or(Outcome::TurnTimeout)
            };
            (lease, outcome)
        }
    };
    match agentbaby_telemetry::measure_result("receipt.finish", receipts.finish(&lease, outcome))
        .await
    {
        Ok(outcome) => turn_response(request.turn_id, outcome),
        Err(()) => Failure::TurnUnavailable.reply(id),
    }
}

fn turn_actor<'a>(event: &'a Value, issuer: &str) -> Option<(Actor, &'a str)> {
    let authorizer = &event["requestContext"]["authorizer"];
    let custom = &authorizer["lambda"];
    match custom["identityType"].as_str() {
        Some("guest") => {
            let id = custom["installation"].as_str()?;
            (id.len() == 64
                && id
                    .bytes()
                    .all(|byte| matches!(byte, b'0'..=b'9' | b'a'..=b'f')))
            .then(|| (Actor::GuestInstallation(id.to_owned()), id))
        }
        Some("account") if custom["issuer"].as_str() == Some(issuer) => {
            let subject = custom["subject"].as_str()?;
            Some((Actor::verified_account(issuer, subject)?, subject))
        }
        _ if custom.is_null() => {
            let subject = authorizer["jwt"]["claims"]["sub"].as_str()?;
            Some((Actor::account(event, issuer)?, subject))
        }
        _ => None,
    }
}

async fn admit_turn(
    event: &Value,
    issuer: &str,
    limiter: &Limiter,
    pepper: Option<&[u8]>,
) -> Result<(), Rejection> {
    if let Some((actor, _)) = turn_actor(event, issuer) {
        if matches!(actor, Actor::GuestInstallation(_)) {
            limiter
                .admit_public(event, pepper.ok_or(Rejection::Unavailable)?)
                .await?;
        }
        limiter.admit(&actor, epoch_seconds()).await?;
    }
    Ok(())
}

fn parse_turn(event: &Value) -> Result<(Turn, &str), Failure> {
    let query = &event["queryStringParameters"];
    if event["routeKey"] != ROUTE
        || event["isBase64Encoded"] != false
        || (!query.is_null() && !query.as_object().is_some_and(|query| query.is_empty()))
    {
        return Err(Failure::InvalidRequest);
    }
    let content_type = event["headers"]
        .as_object()
        .and_then(|headers| {
            headers
                .iter()
                .find(|(name, _)| name.eq_ignore_ascii_case("content-type"))
        })
        .and_then(|(_, value)| value.as_str());
    if !content_type.is_some_and(|value| {
        value
            .split(';')
            .next()
            .unwrap_or_default()
            .trim()
            .eq_ignore_ascii_case("application/json")
    }) {
        return Err(Failure::UnsupportedMediaType);
    }
    let body = event["body"].as_str().ok_or(Failure::InvalidRequest)?;
    if body.len() > MAX_BODY {
        return Err(Failure::RequestTooLarge);
    }
    if !body.trim_start().starts_with('{') {
        return Err(Failure::InvalidRequest);
    }
    let request: Turn = serde_json::from_str(body).map_err(|_| Failure::InvalidRequest)?;
    if !(1..=64).contains(&request.turn_id.len())
        || !request
            .turn_id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_'))
    {
        return Err(Failure::InvalidRequest);
    }
    Ok((request, body))
}

fn turn_response(id: String, outcome: Outcome) -> Value {
    match outcome {
        Outcome::Output(output) => response(200, json!({"turnId":id,"output":output}), false),
        Outcome::InvalidModelResponse => error_response(502, "invalid_model_response", Some(&id)),
        Outcome::ModelUnavailable => error_response(503, "model_unavailable", Some(&id)),
        Outcome::TurnTimeout => error_response(504, "turn_timeout", Some(&id)),
    }
}

fn error_response(status: u16, code: &str, id: Option<&str>) -> Value {
    response(status, json!({"turnId":id,"error":{"code":code}}), false)
}

fn response(status: u16, body: Value, retry: bool) -> Value {
    let mut headers = json!({"content-type":"application/json","cache-control":"no-store"});
    if retry {
        headers["retry-after"] = json!("1");
    }
    json!({"statusCode": status, "headers": headers, "body": body.to_string()})
}

fn clock_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

fn digest(bytes: &[u8]) -> String {
    hex::encode(Sha256::digest(bytes))
}

pub struct Pip {
    receipts: DynamoReceipts,
    fireworks: model::Fireworks,
}

impl Pip {
    pub fn configured(limiter: &Limiter, http: SharedHttpClient) -> Result<Self, Error> {
        let credentials = Credentials::new(
            env::var("AWS_ACCESS_KEY_ID")?,
            env::var("AWS_SECRET_ACCESS_KEY")?,
            Some(env::var("AWS_SESSION_TOKEN")?),
            None,
            "LambdaExecutionRole",
        );
        let region = Region::new(env::var("AWS_REGION")?);
        let dynamo = aws_sdk_dynamodb::Config::builder()
            .behavior_version_latest()
            .region(region.clone())
            .credentials_provider(credentials.clone())
            .http_client(http)
            .timeout_config(
                TimeoutConfig::builder()
                    .operation_timeout(Duration::from_secs(1))
                    .build(),
            )
            .build();
        let receipts = DynamoReceipts::new(
            aws_sdk_dynamodb::Client::from_conf(dynamo),
            env::var("PIP_TURNS_TABLE")?,
            limiter.clone(),
        );
        let fireworks =
            model::Fireworks::new(credentials, region, env::var("PIP_FIREWORKS_SECRET_ARN")?)?;
        Ok(Self {
            receipts,
            fireworks,
        })
    }

    pub async fn prefetch(&self) {
        self.fireworks.prefetch().await;
    }

    pub async fn stream(
        &self,
        event: &Value,
        limiter: &Limiter,
        issuer: &str,
        pepper: &[u8],
        preview: impl FnMut(&str) + Send,
    ) -> Value {
        self.complete_turn(event, limiter, issuer, pepper, |model, input| {
            self.fireworks.stream(model, input, preview)
        })
        .await
    }

    pub async fn handle(
        &self,
        event: &Value,
        limiter: &Limiter,
        issuer: &str,
        pepper: &[u8],
    ) -> Value {
        self.complete_turn(event, limiter, issuer, pepper, |model, input| {
            self.fireworks.respond(model, input)
        })
        .await
    }

    async fn complete_turn<Call, Reply>(
        &self,
        event: &Value,
        limiter: &Limiter,
        issuer: &str,
        pepper: &[u8],
        call: Call,
    ) -> Value
    where
        Call: FnOnce(Model, String) -> Reply,
        Reply: Future<Output = Outcome>,
    {
        if let Err(error) = admit_turn(event, issuer, limiter, Some(pepper)).await {
            return error.respond(|code| json!({"turnId":null,"error":{"code":code}}));
        }
        dispatch(event, issuer, &self.receipts, call).await
    }
}

#[cfg(test)]
mod tests;
