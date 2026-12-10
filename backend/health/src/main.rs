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
    run(service_fn(health)).await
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
