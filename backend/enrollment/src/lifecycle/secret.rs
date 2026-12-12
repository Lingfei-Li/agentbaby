use std::{env, time::Duration};

use aws_sdk_secretsmanager::{
    Client,
    config::{Credentials, Region, retry::RetryConfig, timeout::TimeoutConfig},
};

use crate::Failure;

pub(crate) async fn current(secret: &str) -> Result<String, Failure> {
    let credentials = Credentials::new(
        env::var("AWS_ACCESS_KEY_ID").map_err(|_| Failure::Unavailable)?,
        env::var("AWS_SECRET_ACCESS_KEY").map_err(|_| Failure::Unavailable)?,
        Some(env::var("AWS_SESSION_TOKEN").map_err(|_| Failure::Unavailable)?),
        None,
        "LambdaExecutionRole",
    );
    let config = aws_sdk_secretsmanager::Config::builder()
        .behavior_version_latest()
        .region(Region::new(
            env::var("AWS_REGION").map_err(|_| Failure::Unavailable)?,
        ))
        .credentials_provider(credentials)
        .retry_config(RetryConfig::disabled())
        .timeout_config(
            TimeoutConfig::builder()
                .operation_timeout(Duration::from_secs(2))
                .build(),
        )
        .build();
    let secret = agentbaby_telemetry::measure_result(
        "secretsmanager.get_secret_value",
        Client::from_conf(config)
            .get_secret_value()
            .secret_id(secret)
            .version_stage("AWSCURRENT")
            .send(),
    )
    .await
    .map_err(|_| Failure::Unavailable)?;
    secret
        .secret_string()
        .map(str::to_owned)
        .ok_or(Failure::Unavailable)
}
