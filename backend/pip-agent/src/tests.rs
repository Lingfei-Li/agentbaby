use std::{collections::HashMap, sync::Mutex};

use aws_sdk_bedrockruntime::types::ContentBlock;

use super::*;
use crate::receipts::Lease;

const ISSUER: &str = "https://example.invalid/dev";
const INPUT: &str = "Describe how a prism separates light.";
const BODY: &str = r#"{"turnId":"sample","input":"Describe how a prism separates light."}"#;

#[derive(Default)]
struct Memory(Mutex<HashMap<String, (Lease, Option<Outcome>)>>);

impl Receipts for Memory {
    async fn claim(&self, key: String, fingerprint: String, now: u64) -> Result<Claim, ()> {
        let mut rows = self.0.lock().unwrap();
        if let Some((lease, result)) = rows.get(&key).filter(|(lease, _)| lease.expires_ms > now) {
            return Ok(Claim::Existing(lease.clone(), result.clone()));
        }
        let lease = Lease::new(key.clone(), fingerprint, now);
        rows.insert(key, (lease.clone(), None));
        Ok(Claim::Acquired(lease))
    }

    async fn finish(&self, lease: &Lease, outcome: Outcome) -> Result<Outcome, ()> {
        let mut rows = self.0.lock().unwrap();
        let (active, result) = rows.get_mut(&lease.key).ok_or(())?;
        if active.deadline_ms != lease.deadline_ms || active.fingerprint != lease.fingerprint {
            return Err(());
        }
        Ok(result.get_or_insert(outcome).clone())
    }
}

fn event(body: &str) -> Value {
    json!({
        "routeKey": ROUTE,
        "isBase64Encoded": false,
        "headers": {"content-type":"application/json","authorization":"synthetic-secret"},
        "body": body,
        "requestContext":{"authorizer":{"jwt":{"claims":{
            "iss":ISSUER,"sub":"synthetic-user","token_use":"access"
        }}}}
    })
}

fn approval() -> String {
    digest(json!(INPUT).to_string().as_bytes())
}

fn response_body(reply: &Value) -> Value {
    serde_json::from_str(reply["body"].as_str().unwrap()).unwrap()
}

#[tokio::test]
async fn rejects_bad_envelopes_and_unapproved_inputs_before_claim_or_provider() {
    let store = Memory::default();
    let approved = approval();
    for (mut request, code) in [
        (event(r#"{"turnId":"sample"}"#), 400),
        (
            event(r#"{"turnId":"sample","input":null,"model":"other"}"#),
            400,
        ),
        (event(r#"{"turnId":"sample","input":"x","input":"y"}"#), 400),
        (event(r#"["sample","content"]"#), 400),
        (event(r#"{"turnId":"../sample","input":"x"}"#), 400),
        (event(&"x".repeat(MAX_BODY + 1)), 413),
        (
            event(r#"{"turnId":"sample","input":"unapproved synthetic text"}"#),
            403,
        ),
    ] {
        let reply = dispatch(&request, ISSUER, &approved, &store, |_| async {
            panic!("invalid request reached provider")
        })
        .await;
        assert_eq!(reply["statusCode"], code, "{reply}");
        request["headers"]["content-type"] = json!("text/plain");
        let reply = dispatch(&request, ISSUER, &approved, &store, |_| async {
            panic!("wrong media type reached provider")
        })
        .await;
        assert_eq!(reply["statusCode"], 415);
    }
    let mut request = event(BODY);
    request["requestContext"]["authorizer"]["jwt"]["claims"]["token_use"] = json!("id");
    let reply = dispatch(&request, ISSUER, &approved, &store, |_| async {
        panic!("ID token reached provider")
    })
    .await;
    assert_eq!(reply["statusCode"], 401);
    assert!(store.0.lock().unwrap().is_empty());
}

#[tokio::test]
async fn returns_buffered_result_and_replays_it_without_another_attempt() {
    let store = Memory::default();
    let req = event(BODY);
    let approved = approval();
    let reply = dispatch(&req, ISSUER, &approved, &store, |input| async move {
        assert_eq!(input, INPUT);
        Outcome::Output("A prism bends light.".into())
    })
    .await;
    assert_eq!(reply["statusCode"], 200);
    assert_eq!(
        response_body(&reply),
        json!({"turnId":"sample","output":"A prism bends light."})
    );
    let result = dispatch(&req, ISSUER, &approved, &store, |_| async {
        panic!("replayed provider call")
    })
    .await;
    assert_eq!(result, reply);
    let result = dispatch(
        &event(&format!(" {BODY}")),
        ISSUER,
        &approved,
        &store,
        |_| async { panic!("reused id with new bytes") },
    )
    .await;
    assert_eq!(result["statusCode"], 409);

    let mut another = event(BODY);
    another["requestContext"]["authorizer"]["jwt"]["claims"]["sub"] =
        json!("another-synthetic-user");
    assert_eq!(
        dispatch(&another, ISSUER, &approved, &store, |_| async {
            Outcome::InvalidModelResponse
        })
        .await["statusCode"],
        502
    );
}

#[tokio::test]
async fn accepts_generic_client_json_and_preserves_bounded_normalized_errors() {
    let input = json!({"example":[1,{"arbitraryField":true}]});
    let request = event(&json!({"turnId":"structured","input":input}).to_string());
    let approved = digest(input.to_string().as_bytes());
    let store = Memory::default();
    let reply = dispatch(&request, ISSUER, &approved, &store, |payload| async move {
        assert_eq!(
            serde_json::from_str::<Value>(&payload).unwrap(),
            json!({"example":[1,{"arbitraryField":true}]})
        );
        Outcome::ModelUnavailable
    })
    .await;
    assert_eq!(reply["statusCode"], 503);
    assert_eq!(
        response_body(&reply),
        json!({"turnId":"structured","error":{"code":"model_unavailable"}})
    );
    assert_eq!(
        dispatch(&request, ISSUER, &approved, &store, |_| async {
            panic!("retried known error")
        })
        .await,
        reply
    );
    assert_eq!(
        model::normalize(&[ContentBlock::Text("provider text".into())]),
        Outcome::Output("provider text".into())
    );
    assert_eq!(
        model::normalize(&[ContentBlock::Text(" ".into())]),
        Outcome::InvalidModelResponse
    );
}

#[tokio::test]
async fn in_progress_and_abandoned_reservations_never_restart_provider() {
    let request = event(BODY);
    let approved = approval();
    let store = Memory::default();
    let key = digest(format!("{ISSUER}\0synthetic-user\0sample").as_bytes());
    let fingerprint = digest(BODY.as_bytes());
    let Claim::Acquired(lease) = store
        .claim(key.clone(), fingerprint.clone(), clock_ms())
        .await
        .unwrap()
    else {
        panic!("new lease missing")
    };
    let pending = dispatch(&request, ISSUER, &approved, &store, |_| async {
        panic!("duplicate in-flight invocation")
    })
    .await;
    assert_eq!(pending["statusCode"], 202);
    assert_eq!(pending["headers"]["retry-after"], "1");
    assert_eq!(
        store
            .finish(&lease, Outcome::Output("completed".into()))
            .await,
        Ok(Outcome::Output("completed".into()))
    );
    assert_eq!(
        store.finish(&lease, Outcome::TurnTimeout).await,
        Ok(Outcome::Output("completed".into()))
    );

    let abandoned = Memory::default();
    let Claim::Acquired(lease) = abandoned
        .claim(key, fingerprint, clock_ms() - MODEL_MS - 1)
        .await
        .unwrap()
    else {
        panic!("new lease missing")
    };
    let timeout = dispatch(&request, ISSUER, &approved, &abandoned, |_| async {
        panic!("abandoned turn restarted")
    })
    .await;
    assert_eq!(timeout["statusCode"], 504);
    assert_eq!(
        abandoned
            .finish(&lease, Outcome::Output("late".into()))
            .await,
        Ok(Outcome::TurnTimeout)
    );
    assert_eq!(
        dispatch(&request, ISSUER, &approved, &abandoned, |_| async {
            panic!("timed-out turn restarted")
        })
        .await,
        timeout
    );
}

#[tokio::test]
#[ignore = "requires DynamoDB Local on 127.0.0.1:8441"]
async fn dynamo_reservations_and_terminal_results_are_conditional() {
    use aws_sdk_dynamodb::{
        Client,
        types::{AttributeDefinition, BillingMode, KeySchemaElement, KeyType, ScalarAttributeType},
    };
    let config = aws_sdk_dynamodb::Config::builder()
        .behavior_version_latest()
        .credentials_provider(Credentials::new("fixture", "fixture", None, None, "test"))
        .region(Region::new("us-west-2"))
        .endpoint_url("http://127.0.0.1:8441")
        .build();
    let client = Client::from_conf(config);
    let table = format!("agentbaby-pip-test-{}", clock_ms());
    client
        .create_table()
        .table_name(&table)
        .attribute_definitions(
            AttributeDefinition::builder()
                .attribute_name("pk")
                .attribute_type(ScalarAttributeType::S)
                .build()
                .unwrap(),
        )
        .key_schema(
            KeySchemaElement::builder()
                .attribute_name("pk")
                .key_type(KeyType::Hash)
                .build()
                .unwrap(),
        )
        .billing_mode(BillingMode::PayPerRequest)
        .send()
        .await
        .unwrap();
    let store = DynamoReceipts::new(client.clone(), table.clone());
    let request = event(BODY);
    let approved = approval();
    let key = digest(format!("{ISSUER}\0synthetic-user\0sample").as_bytes());
    let fingerprint = digest(BODY.as_bytes());
    let now = clock_ms();
    let (first, other) = tokio::join!(
        store.claim(key.clone(), fingerprint.clone(), now),
        store.claim(key.clone(), fingerprint.clone(), now)
    );
    let lease = match (first.unwrap(), other.unwrap()) {
        (Claim::Acquired(lease), Claim::Existing(_, None))
        | (Claim::Existing(_, None), Claim::Acquired(lease)) => lease,
        _ => panic!("expected one conditional write"),
    };
    let pending = dispatch(&request, ISSUER, &approved, &store, |_| async {
        panic!("provider repeated")
    })
    .await;
    assert_eq!(pending["statusCode"], 202);
    let (positive, timeout) = tokio::join!(
        store.finish(&lease, Outcome::Output("buffered".into())),
        store.finish(&lease, Outcome::TurnTimeout)
    );
    assert_eq!(positive, timeout);
    let replay = dispatch(&request, ISSUER, &approved, &store, |_| async {
        panic!("completed provider repeated")
    })
    .await;
    assert_eq!(replay, turn_response("sample".into(), positive.unwrap()));
    let Claim::Acquired(new) = store
        .claim(key, fingerprint, now + REPLAY_MS)
        .await
        .unwrap()
    else {
        panic!("expired receipt was retained")
    };
    assert_ne!(new.deadline_ms, lease.deadline_ms);
    assert_eq!(
        store.finish(&lease, Outcome::ModelUnavailable).await,
        Err(())
    );
    client
        .delete_table()
        .table_name(table)
        .send()
        .await
        .unwrap();
}
