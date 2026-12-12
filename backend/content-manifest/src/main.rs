use std::{env, time::Duration};

use agentbaby_rate_limit::{Limiter, guest_pepper};
use aws_sdk_s3::{
    Client,
    config::{Credentials, Region, ResponseChecksumValidation, retry::RetryConfig},
    presigning::PresigningConfig,
};
use lambda_runtime::{Error, LambdaEvent, run, service_fn};
use serde_json::{Value, json};

const REGION: &str = "US";
const LOCALE: &str = "en-US";
const DOWNLOAD_TTL: Duration = Duration::from_secs(300);

struct Bundle {
    client: Client,
    bucket: String,
    sha256: String,
    version_id: String,
}

impl Bundle {
    fn configured() -> Result<Option<Self>, Error> {
        let sha256 = env::var("CONTENT_BUNDLE_SHA256").unwrap_or_default();
        if sha256.is_empty() {
            return Ok(None);
        }

        // Lambda provides the temporary execution-role credentials to the runtime.
        let credentials = Credentials::new(
            env::var("AWS_ACCESS_KEY_ID")?,
            env::var("AWS_SECRET_ACCESS_KEY")?,
            Some(env::var("AWS_SESSION_TOKEN")?),
            None,
            "LambdaExecutionRole",
        );
        Ok(Some(Self {
            client: s3_signer(env::var("AWS_REGION")?, credentials),
            bucket: env::var("CONTENT_BUCKET")?,
            sha256,
            version_id: env::var("CONTENT_BUNDLE_VERSION_ID")?,
        }))
    }

    async fn download_url(&self) -> Result<String, Error> {
        let signed = self
            .client
            .get_object()
            .bucket(&self.bucket)
            .key(format!("bundles/{}.json", self.sha256))
            .version_id(&self.version_id)
            .presigned(PresigningConfig::expires_in(DOWNLOAD_TTL)?)
            .await?;
        Ok(signed.uri().to_string())
    }
}

fn s3_signer(region: String, credentials: Credentials) -> Client {
    let config = aws_sdk_s3::Config::builder()
        .behavior_version_latest()
        .region(Region::new(region))
        .credentials_provider(credentials)
        .retry_config(RetryConfig::disabled())
        .response_checksum_validation(ResponseChecksumValidation::WhenRequired)
        .build();
    Client::from_conf(config)
}

async fn manifest(event: LambdaEvent<Value>, bundle: Option<&Bundle>) -> Result<Value, Error> {
    let query = &event.payload["queryStringParameters"];
    let (Some(region), Some(locale)) = (query["region"].as_str(), query["locale"].as_str()) else {
        return Ok(response(
            400,
            json!({"error": "region_and_locale_required"}),
        ));
    };

    if region.is_empty() || locale.is_empty() || region.contains(',') || locale.contains(',') {
        return Ok(response(400, json!({"error": "invalid_region_or_locale"})));
    }
    if region != REGION || locale != LOCALE {
        return Ok(content_unavailable(404));
    }
    let Some(bundle) = bundle else {
        return Ok(content_unavailable(503));
    };
    // Keep SDK errors and signed URLs out of execution logs.
    let Ok(url) =
        agentbaby_telemetry::measure_result("s3.presign_content", bundle.download_url()).await
    else {
        return Ok(content_unavailable(503));
    };

    Ok(response(
        200,
        json!({
            "schemaVersion": 1,
            "region": REGION,
            "locale": LOCALE,
            "status": "synthetic",
            "bundle": {
                "schemaVersion": 1,
                "sha256": bundle.sha256,
                "url": url,
                "expiresInSeconds": DOWNLOAD_TTL.as_secs()
            }
        }),
    ))
}

fn content_unavailable(status: u16) -> Value {
    response(status, json!({"error": "content_unavailable"}))
}

fn response(status: u16, body: Value) -> Value {
    json!({
        "statusCode": status,
        "headers": {
            "content-type": "application/json",
            "cache-control": "no-store"
        },
        "body": body.to_string()
    })
}

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Error> {
    let bundle = Bundle::configured()?;
    let limiter = Limiter::configured()?;
    let pepper = guest_pepper()?;
    run(service_fn(|event: LambdaEvent<Value>| {
        let (limiter, pepper, bundle) = (&limiter, &pepper, bundle.as_ref());
        agentbaby_telemetry::request(event, "content-manifest", move |event| async move {
            if let Err(error) = limiter.admit_public(&event.payload, pepper).await {
                return Ok(error.reply());
            }
            manifest(event, bundle).await
        })
    }))
    .await
}

#[cfg(test)]
mod tests {
    use super::*;
    use url::Url;

    fn event(query: Value) -> LambdaEvent<Value> {
        LambdaEvent::new(json!({"queryStringParameters": query}), Default::default())
    }

    fn body(response: &Value) -> Value {
        serde_json::from_str(response["body"].as_str().unwrap()).unwrap()
    }

    #[tokio::test]
    async fn returns_fallback_without_a_matching_available_bundle() {
        for (query, status) in [
            (json!({"region": "US"}), 400),
            (json!({"region": "US", "locale": "en-US,en-US"}), 400),
            (json!({"region": "GB", "locale": "en-GB"}), 404),
            (json!({"region": "US", "locale": "en-US"}), 503),
        ] {
            let result = manifest(event(query), None).await.unwrap();
            assert_eq!(result["statusCode"], status);
            if status != 400 {
                assert_eq!(body(&result), json!({"error": "content_unavailable"}));
            }
        }
    }

    #[tokio::test]
    async fn returns_a_synthetic_manifest_with_a_bounded_versioned_download() {
        let bundle = Bundle {
            client: s3_signer(
                "us-east-1".into(),
                Credentials::new("access-id", "secret", Some("token".into()), None, "test"),
            ),
            bucket: "fixture-bucket".into(),
            sha256: "0123456789abcdef".repeat(4),
            version_id: "fixture/+version=".into(),
        };

        let result = manifest(
            event(json!({"region": "US", "locale": "en-US"})),
            Some(&bundle),
        )
        .await
        .unwrap();
        assert_eq!(result["statusCode"], 200);
        assert_eq!(result["headers"]["cache-control"], "no-store");

        let body = body(&result);
        assert_eq!(body["status"], "synthetic");
        assert_eq!(body["schemaVersion"], 1);
        assert_eq!(body["bundle"]["schemaVersion"], 1);
        assert_eq!(body["bundle"]["sha256"], bundle.sha256);
        assert_eq!(body["bundle"]["expiresInSeconds"], 300);

        let url = Url::parse(body["bundle"]["url"].as_str().unwrap()).unwrap();
        assert_eq!(url.scheme(), "https");
        assert_eq!(
            url.host_str(),
            Some("fixture-bucket.s3.us-east-1.amazonaws.com")
        );
        assert_eq!(url.path(), format!("/bundles/{}.json", bundle.sha256));
        let query: std::collections::HashMap<_, _> = url.query_pairs().into_owned().collect();
        assert_eq!(query["versionId"], bundle.version_id);
        assert_eq!(query["X-Amz-Expires"], "300");
        assert_eq!(query["X-Amz-SignedHeaders"], "host");
        assert_eq!(query["X-Amz-Security-Token"], "token");
        assert!(!query["X-Amz-Signature"].is_empty());
    }
}
