use std::{env, sync::OnceLock, time::Duration};

use aws_sdk_s3::{
    Client,
    config::{Credentials, Region, retry::RetryConfig, timeout::TimeoutConfig},
    primitives::ByteStream,
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use super::feed::Cipher;
use crate::Failure;

pub(crate) const CHUNK_BYTES: usize = 1024 * 1024;
static STORE: OnceLock<Option<Blobs>> = OnceLock::new();

#[derive(Clone, Deserialize, Serialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub(crate) struct Reference {
    pub chunk_id: String,
    pub version: String,
    pub digest: String,
}

#[derive(Clone, Deserialize, Serialize)]
pub(crate) struct Blob {
    pub key: String,
    pub version: String,
    pub digest: String,
    pub epoch: u64,
    pub bytes: u64,
}

pub(crate) struct Blobs {
    client: Client,
    bucket: String,
}

pub(crate) fn configured() -> Result<&'static Blobs, Failure> {
    STORE
        .get_or_init(Blobs::from_env)
        .as_ref()
        .ok_or(Failure::Unavailable)
}

impl Blobs {
    fn from_env() -> Option<Self> {
        let config = aws_sdk_s3::Config::builder()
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
            bucket: env::var("LIFECYCLE_CIPHERTEXT_BUCKET").ok()?,
        })
    }

    pub(crate) async fn store(
        &self,
        key: String,
        cipher: &Cipher,
        maximum: usize,
    ) -> Result<Blob, Failure> {
        let body = cipher.bytes(maximum)?;
        let size = body.len() as u64;
        let result = agentbaby_telemetry::measure_result(
            "s3.put_object",
            self.client
                .put_object()
                .bucket(&self.bucket)
                .key(&key)
                .if_none_match("*")
                .content_type("application/octet-stream")
                .metadata("sha256", &cipher.digest)
                .body(ByteStream::from(body))
                .send(),
        )
        .await;
        let version = match result {
            Ok(output) => output.version_id().map(str::to_owned),
            Err(error)
                if error
                    .raw_response()
                    .is_some_and(|response| matches!(response.status().as_u16(), 409 | 412)) =>
            {
                let object = self
                    .client
                    .head_object()
                    .bucket(&self.bucket)
                    .key(&key)
                    .send()
                    .await
                    .map_err(|_| Failure::Unavailable)?;
                if object.metadata().and_then(|meta| meta.get("sha256")) != Some(&cipher.digest)
                    || object.content_length() != Some(size as i64)
                {
                    return Err(Failure::IdempotencyConflict);
                }
                object.version_id().map(str::to_owned)
            }
            Err(_) => return Err(Failure::Unavailable),
        }
        .filter(|id| !id.is_empty() && id != "null" && id.len() <= 1024)
        .ok_or(Failure::Unavailable)?;
        Ok(Blob {
            key,
            version,
            digest: cipher.digest.clone(),
            epoch: cipher.epoch,
            bytes: size,
        })
    }

    pub(crate) async fn read(&self, blob: &Blob) -> Result<Cipher, Failure> {
        if !(28..=(CHUNK_BYTES + 12) as u64).contains(&blob.bytes) {
            return Err(Failure::Unavailable);
        }
        let object = agentbaby_telemetry::measure_result(
            "s3.get_object",
            self.client
                .get_object()
                .bucket(&self.bucket)
                .key(&blob.key)
                .version_id(&blob.version)
                .send(),
        )
        .await
        .map_err(|_| Failure::Unavailable)?;
        if object.version_id() != Some(blob.version.as_str())
            || object.content_length() != Some(blob.bytes as i64)
        {
            return Err(Failure::Unavailable);
        }
        let bytes = object
            .body
            .collect()
            .await
            .map_err(|_| Failure::Unavailable)?
            .into_bytes();
        if bytes.len() as u64 != blob.bytes || hex::encode(Sha256::digest(&bytes)) != blob.digest {
            return Err(Failure::Unavailable);
        }
        Ok(Cipher {
            version: 1,
            epoch: blob.epoch,
            digest: blob.digest.clone(),
            nonce: URL_SAFE_NO_PAD.encode(&bytes[..12]),
            ciphertext: URL_SAFE_NO_PAD.encode(&bytes[12..]),
        })
    }

    pub(crate) async fn erase_one_page(&self, prefix: &str) -> Result<bool, Failure> {
        let page = agentbaby_telemetry::measure_result(
            "s3.list_object_versions",
            self.client
                .list_object_versions()
                .bucket(&self.bucket)
                .prefix(prefix)
                .max_keys(16)
                .send(),
        )
        .await
        .map_err(|_| Failure::Unavailable)?;
        let versions = page
            .versions()
            .iter()
            .map(|entry| (entry.key(), entry.version_id()))
            .chain(
                page.delete_markers()
                    .iter()
                    .map(|entry| (entry.key(), entry.version_id())),
            );
        let mut removed = false;
        for (key, version) in versions {
            let (key, version) = key.zip(version).ok_or(Failure::Unavailable)?;
            if !key.starts_with(prefix) {
                return Err(Failure::Unavailable);
            }
            agentbaby_telemetry::measure_result(
                "s3.delete_object",
                self.client
                    .delete_object()
                    .bucket(&self.bucket)
                    .key(key)
                    .version_id(version)
                    .send(),
            )
            .await
            .map_err(|_| Failure::Unavailable)?;
            removed = true;
        }
        Ok(!removed)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use aws_sdk_s3::types::{BucketVersioningStatus, VersioningConfiguration};

    #[tokio::test]
    #[ignore = "requires an S3 emulator at 127.0.0.1:8441"]
    async fn erase_versions_keeps_other_scope_and_removes_delete_markers() {
        let config = aws_sdk_s3::Config::builder()
            .behavior_version_latest()
            .region(Region::new("us-east-1"))
            .credentials_provider(Credentials::new("fixture", "fixture", None, None, "test"))
            .endpoint_url("http://127.0.0.1:8441")
            .force_path_style(true)
            .build();
        let client = Client::from_conf(config);
        let bucket = format!("erasure-fixture-{}", agentbaby_rate_limit::epoch_seconds());
        let blobs = Blobs { client, bucket };
        blobs
            .client
            .create_bucket()
            .bucket(&blobs.bucket)
            .send()
            .await
            .unwrap();
        let versioning = VersioningConfiguration::builder()
            .status(BucketVersioningStatus::Enabled)
            .build();
        blobs
            .client
            .put_bucket_versioning()
            .bucket(&blobs.bucket)
            .versioning_configuration(versioning)
            .send()
            .await
            .unwrap();

        const DELETE: &str = "scopes/erased/sessions/synthetic/chunk";
        const KEEP: &str = "scopes/erased-other/sessions/synthetic/chunk";
        let mut version = None;
        for key in std::iter::repeat_n(DELETE, 18).chain([KEEP]) {
            let output = blobs
                .client
                .put_object()
                .bucket(&blobs.bucket)
                .key(key)
                .body(ByteStream::from_static(b"synthetic opaque bytes"))
                .send()
                .await
                .unwrap();
            if key == KEEP {
                version = output.version_id;
            }
        }
        blobs
            .client
            .delete_object()
            .bucket(&blobs.bucket)
            .key(DELETE)
            .send()
            .await
            .unwrap();
        assert!(!blobs.erase_one_page("scopes/erased/").await.unwrap());
        assert!(!blobs.erase_one_page("scopes/erased/").await.unwrap());
        assert!(blobs.erase_one_page("scopes/erased/").await.unwrap());
        let remaining = blobs
            .client
            .list_object_versions()
            .bucket(&blobs.bucket)
            .send()
            .await
            .unwrap();
        assert_eq!(remaining.versions().len(), 1);
        assert!(remaining.delete_markers().is_empty());
        assert_eq!(remaining.versions()[0].key(), Some(KEEP));
        assert_eq!(remaining.versions()[0].version_id(), version.as_deref());
    }
}
