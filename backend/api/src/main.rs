mod streaming;

use std::{env, sync::Arc};

use agentbaby_content_manifest::Manifest;
use agentbaby_enrollment::Enrollment;
use agentbaby_guide_help::Guide;
use agentbaby_pip_agent::Pip;
use agentbaby_rate_limit::{Limiter, guest_pepper};
use aws_smithy_http_client::{
    Builder,
    tls::{Provider, rustls_provider::CryptoMode},
};
use lambda_runtime::{Error, LambdaEvent, run, service_fn};
use serde_json::{Value, json};

struct Api {
    enrollment: Enrollment,
    guide: Option<Guide>,
    manifest: Manifest,
    pip: Option<Pip>,
    stream_enabled: bool,
    limiter: Limiter,
    guest_pepper: Vec<u8>,
    issuer: String,
}

impl Api {
    fn configured() -> Result<Self, Error> {
        let http = Builder::new()
            .tls_provider(Provider::Rustls(CryptoMode::AwsLc))
            .build_https();
        let limiter = Limiter::configured(http.clone())?;
        Ok(Self {
            enrollment: Enrollment::configured(http.clone())?,
            guide: (env::var("GUIDE_ENABLED").as_deref() == Ok("1"))
                .then(Guide::configured)
                .transpose()?,
            manifest: Manifest::configured()?,
            pip: (env::var("PIP_ENABLED").as_deref() == Ok("1"))
                .then(|| Pip::configured(&limiter, http))
                .transpose()?,
            stream_enabled: env::var("PIP_STREAM_ENABLED").as_deref() == Ok("1"),
            limiter,
            guest_pepper: guest_pepper()?,
            issuer: env::var("ENROLLMENT_ISSUER")?,
        })
    }

    async fn warm(&self) {
        tokio::join!(self.enrollment.prime_dynamo(), async {
            if let Some(pip) = &self.pip {
                pip.prefetch().await;
            }
        });
    }

    fn service(&self, event: &Value) -> &'static str {
        match event["routeKey"].as_str() {
            Some("GET /health") => "health",
            Some("GET /v1/content/manifest") => "content-manifest",
            Some("POST /v1/guide/help") => "guide-help",
            Some("POST /v1/agent/turns") => "pip-agent",
            _ if self.enrollment.is_request(event) => "enrollment",
            _ => "api",
        }
    }

    async fn handle(&self, event: LambdaEvent<Value>) -> Result<Value, Error> {
        let service = self.service(&event.payload);
        agentbaby_telemetry::request(event, service, |event| self.dispatch(event)).await
    }

    async fn dispatch(&self, event: LambdaEvent<Value>) -> Result<Value, Error> {
        match event.payload["routeKey"].as_str() {
            Some("GET /health") => {
                agentbaby_health::handle(event, &self.limiter, &self.guest_pepper).await
            }
            Some("GET /v1/content/manifest") => {
                self.manifest
                    .handle(event, &self.limiter, &self.guest_pepper)
                    .await
            }
            Some("POST /v1/guide/help") if let Some(guide) = &self.guide => {
                guide.handle(event, &self.limiter, &self.issuer).await
            }
            Some("POST /v1/agent/turns") if let Some(pip) = &self.pip => Ok(pip
                .handle(
                    &event.payload,
                    &self.limiter,
                    &self.issuer,
                    &self.guest_pepper,
                )
                .await),
            _ if self.enrollment.is_request(&event.payload) => {
                self.enrollment
                    .handle(event, &self.limiter, &self.issuer)
                    .await
            }
            _ => Ok(json!({
                "statusCode": 404,
                "headers": {"content-type": "application/json", "cache-control": "no-store"},
                "body": r#"{"message":"Not Found"}"#
            })),
        }
    }
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Error> {
    let api = Arc::new(Api::configured()?);
    api.warm().await;
    run(service_fn(|event: LambdaEvent<Value>| {
        let api = Arc::clone(&api);
        async move {
            if event.payload.get("httpMethod").is_some() {
                streaming::handle(api, event).await
            } else {
                api.handle(event)
                    .await
                    .map(lambda_runtime::FunctionResponse::BufferedResponse)
            }
        }
    }))
    .await
}
