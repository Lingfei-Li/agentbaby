use std::{env, time::Duration};

use serde::Deserialize;
use serde_json::{Value, json};

use crate::{Failure, lifecycle::secret};

use super::Fixture;

const ENDPOINT: &str = "https://api.fireworks.ai/inference/v1/chat/completions";
const MODEL: &str = "accounts/fireworks/models/deepseek-v4p1-flash-1017";
const MAX_RESPONSE: usize = 16 * 1024;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Credential {
    #[serde(rename = "api-key")]
    api_key: String,
}

pub(super) async fn proposal(
    client: &reqwest::Client,
    fixture: Fixture,
) -> Result<&'static str, Failure> {
    let Ok(arn) = env::var("LIFECYCLE_GENERATION_FIREWORKS_ARN") else {
        return Ok("standard");
    };
    let raw = secret::current(&arn).await?;
    let credential: Credential = serde_json::from_str(&raw).map_err(|_| Failure::Unavailable)?;
    let mut reply = client
        .post(ENDPOINT)
        .timeout(Duration::from_secs(8))
        .bearer_auth(&credential.api_key)
        .json(&json!({
            "model": MODEL,
            "messages": [{"role": "user", "content": fixture.prompt()}],
            "max_tokens": 24,
            "reasoning_effort": "none"
        }))
        .send()
        .await
        .map_err(|_| Failure::Unavailable)?
        .error_for_status()
        .map_err(|_| Failure::Unavailable)?;
    let mut bytes = Vec::new();
    while let Some(chunk) = reply.chunk().await.map_err(|_| Failure::Unavailable)? {
        if bytes.len() + chunk.len() > MAX_RESPONSE {
            return Err(Failure::Unavailable);
        }
        bytes.extend_from_slice(&chunk);
    }
    let value: Value = serde_json::from_slice(&bytes).map_err(|_| Failure::Unavailable)?;
    decision(
        value["choices"][0]["message"]["content"]
            .as_str()
            .unwrap_or(""),
    )
}

fn decision(value: &str) -> Result<&'static str, Failure> {
    match value.trim() {
        "standard" => Ok("standard"),
        "brief" => Ok("brief"),
        _ => Err(Failure::Unavailable),
    }
}

impl Fixture {
    fn prompt(self) -> &'static str {
        match self {
            Self::BottleRecapV1 => {
                "For a synthetic app fixture, three bottle feeds were logged at 65, 80, and 70 mL. Choose the standard or brief recap template. Output exactly one word: standard or brief."
            }
            Self::OvernightRoutineV1 => {
                "For a synthetic app fixture, two overnight handoffs mention preparing the next bottle before shift change. Choose the standard or brief routine candidate label. Output exactly one word: standard or brief."
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn provider_can_only_select_a_reviewed_template() {
        assert_eq!(decision("brief\n"), Ok("brief"));
        assert_eq!(decision("standard"), Ok("standard"));
        assert_eq!(decision("brief, and a new fact"), Err(Failure::Unavailable));
    }
}
