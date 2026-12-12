use agentbaby_rate_limit::{Limiter, Rejection, guest_pepper};
use lambda_runtime::{Error, LambdaEvent, run, service_fn};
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

#[tokio::main(flavor = "current_thread")]
async fn main() -> Result<(), Error> {
    let limiter = Limiter::configured()?;
    let pepper = guest_pepper()?;
    run(service_fn(|event: LambdaEvent<Value>| {
        let (limiter, pepper) = (&limiter, &pepper);
        agentbaby_telemetry::request(event, "health", move |event| async move {
            if let Err(limit @ Rejection::Limited(_)) =
                limiter.admit_public(&event.payload, pepper).await
            {
                return Ok(limit.reply());
            }
            health(event).await
        })
    }))
    .await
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
