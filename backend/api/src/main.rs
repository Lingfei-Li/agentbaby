use std::env;

use agentbaby_content_manifest::Manifest;
use agentbaby_enrollment::Enrollment;
use agentbaby_guide_help::Guide;
use agentbaby_pip_agent::Pip;
use agentbaby_rate_limit::{Limiter, guest_pepper};
use lambda_runtime::{Error, LambdaEvent, run, service_fn};
use serde_json::{Value, json};

struct Api {
    enrollment: Enrollment,
    guide: Option<Guide>,
    manifest: Manifest,
    pip: Option<Pip>,
    limiter: Limiter,
    guest_pepper: Vec<u8>,
    issuer: String,
}

impl Api {
    fn configured() -> Result<Self, Error> {
        let limiter = Limiter::configured()?;
        Ok(Self {
            enrollment: Enrollment::configured()?,
            guide: (env::var("GUIDE_ENABLED").as_deref() == Ok("1"))
                .then(Guide::configured)
                .transpose()?,
            manifest: Manifest::configured()?,
            pip: (env::var("PIP_ENABLED").as_deref() == Ok("1"))
                .then(|| Pip::configured(&limiter))
                .transpose()?,
            limiter,
            guest_pepper: guest_pepper()?,
            issuer: env::var("ENROLLMENT_ISSUER")?,
        })
    }

    async fn handle(&self, event: LambdaEvent<Value>) -> Result<Value, Error> {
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
                .handle(&event.payload, &self.limiter, &self.issuer)
                .await),
            _ if self.enrollment.is_request(&event.payload) => {
                self.enrollment
                    .handle(event, &self.limiter, &self.issuer, &self.guest_pepper)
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
    let api = Api::configured()?;
    run(service_fn(|event| api.handle(event))).await
}
