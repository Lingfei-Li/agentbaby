use agentbaby_rate_limit::{Limiter, Rejection};
use lambda_runtime::{Error, LambdaEvent};
use serde_json::{Value, json};

async fn health(_event: LambdaEvent<Value>) -> Result<Value, Error> {
    Ok(json!({
        "statusCode": 200,
        "headers": {
            "content-type": "application/json",
            "cache-control": "no-store"
        },
        "body": r#"{"status":"ok"}"#
    }))
}

pub async fn handle(
    event: LambdaEvent<Value>,
    limiter: &Limiter,
    pepper: &[u8],
) -> Result<Value, Error> {
    if let Err(limit @ Rejection::Limited(_)) = limiter.admit_public(&event.payload, pepper).await {
        return Ok(limit.reply());
    }
    health(event).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn returns_fixed_liveness_response() {
        let event = LambdaEvent::new(
            json!({"rawQueryString": "synthetic=ignored", "body": "ignored"}),
            Default::default(),
        );
        let response = health(event).await.unwrap();
        assert_eq!(
            response,
            json!({
                "statusCode": 200,
                "headers": {
                    "content-type": "application/json",
                    "cache-control": "no-store"
                },
                "body": r#"{"status":"ok"}"#
            })
        );
    }
}
