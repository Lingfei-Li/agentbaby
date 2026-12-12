use std::{env, sync::OnceLock, time::Duration};

use aws_sdk_cognitoidentityprovider::{
    Client,
    config::{Credentials, Region, retry::RetryConfig, timeout::TimeoutConfig},
};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::{Failure, preferences::header, valid_subject};

static PROVIDER: OnceLock<Option<Cognito>> = OnceLock::new();

#[derive(Clone, Deserialize, Serialize)]
pub(crate) struct Identity {
    username: String,
    subject: String,
}

impl Identity {
    pub fn from_verified_access(event: &Value) -> Result<Self, Failure> {
        let claims = &event["requestContext"]["authorizer"]["jwt"]["claims"];
        let username = claims["username"]
            .as_str()
            .filter(|name| synthetic_username(name))
            .ok_or(Failure::NotFound)?;
        let subject = claims["sub"]
            .as_str()
            .filter(|id| valid_subject(id))
            .ok_or(Failure::Unauthenticated)?;
        Ok(Self {
            username: username.into(),
            subject: subject.into(),
        })
    }

    pub async fn delete_self(&self, event: &Value) -> Result<(), Failure> {
        let account = Self::from_verified_access(event)?;
        if self.username != account.username || self.subject != account.subject {
            return Err(Failure::NotFound);
        }
        let token = header(event, "authorization")?
            .and_then(|value| value.split_once(' '))
            .filter(|(scheme, token)| scheme.eq_ignore_ascii_case("bearer") && !token.is_empty())
            .map(|(_, token)| token)
            .ok_or(Failure::Unauthenticated)?;
        let service = configured()?;
        service
            .client
            .delete_user()
            .access_token(token)
            .send()
            .await
            .map(|_| ())
            .map_err(|_| Failure::Unavailable)
    }

    pub async fn deletion_verified(&self) -> Result<bool, Failure> {
        if !synthetic_username(&self.username) || !valid_subject(&self.subject) {
            return Err(Failure::InvalidRequest);
        }
        let service = configured()?;
        match agentbaby_telemetry::measure_result(
            "cognito.admin_get_user",
            service
                .client
                .admin_get_user()
                .user_pool_id(&service.pool)
                .username(&self.username)
                .send(),
        )
        .await
        {
            Ok(user) => {
                let subject = user
                    .user_attributes()
                    .iter()
                    .find(|attribute| attribute.name() == "sub")
                    .and_then(|attribute| attribute.value())
                    .ok_or(Failure::Unavailable)?;
                Ok(subject != self.subject)
            }
            Err(error)
                if error
                    .as_service_error()
                    .is_some_and(|e| e.is_user_not_found_exception()) =>
            {
                Ok(true)
            }
            Err(_) => Err(Failure::Unavailable),
        }
    }
}

fn synthetic_username(value: &str) -> bool {
    const PREFIX: &str = "agentbaby-erasure-smoke-";
    value.strip_prefix(PREFIX).is_some_and(|id| {
        id.len() == 32
            && id
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    })
}

struct Cognito {
    client: Client,
    pool: String,
}

impl Cognito {
    fn from_env() -> Option<Self> {
        let config = aws_sdk_cognitoidentityprovider::Config::builder()
            .behavior_version_latest()
            .region(Region::new(env::var("AWS_REGION").ok()?))
            .credentials_provider(Credentials::new(
                env::var("AWS_ACCESS_KEY_ID").ok()?,
                env::var("AWS_SECRET_ACCESS_KEY").ok()?,
                Some(env::var("AWS_SESSION_TOKEN").ok()?),
                None,
                "LambdaExecutionRole",
            ))
            .retry_config(RetryConfig::disabled())
            .timeout_config(
                TimeoutConfig::builder()
                    .operation_timeout(Duration::from_secs(4))
                    .build(),
            )
            .build();
        Some(Self {
            client: Client::from_conf(config),
            pool: env::var("LIFECYCLE_ERASURE_POOL").ok()?,
        })
    }
}

fn configured() -> Result<&'static Cognito, Failure> {
    PROVIDER
        .get_or_init(Cognito::from_env)
        .as_ref()
        .ok_or(Failure::Unavailable)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_synthetic_erasure_usernames_can_be_bound() {
        let mut event = serde_json::json!({"requestContext":{"authorizer":{"jwt":{"claims":{
            "username":"agentbaby-erasure-smoke-00000000bbbbbbbbccccccccdddddddd",
            "sub":"opaque-synthetic-verifier"
        }}}}});
        assert!(Identity::from_verified_access(&event).is_ok());
        event["requestContext"]["authorizer"]["jwt"]["claims"]["username"] =
            "ordinary-test-account".into();
        assert!(matches!(
            Identity::from_verified_access(&event),
            Err(Failure::NotFound)
        ));
    }
}
