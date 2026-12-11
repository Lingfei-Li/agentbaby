use super::*;

const ISSUER: &str = "https://example.invalid/dev";

fn event(body: &str) -> LambdaEvent<Value> {
    LambdaEvent::new(
        json!({
            "routeKey": "POST /v1/guide/help",
            "isBase64Encoded": false,
            "body": body,
            "headers": {"authorization": "synthetic-header"},
            "requestContext": {
                "authorizer": {"jwt": {"claims": {
                    "iss": ISSUER,
                    "token_use": "access",
                    "sub": "synthetic-user"
                }}}
            }
        }),
        Default::default(),
    )
}

fn body(response: &Value) -> Value {
    serde_json::from_str(response["body"].as_str().unwrap()).unwrap()
}

#[tokio::test]
async fn rejects_arbitrary_inputs_without_invoking_model() {
    for input in [
        r#"{"schemaVersion":1,"topic":"my baby has a fever"}"#,
        r#"{"schemaVersion":1,"topic":"track_overview","text":"synthetic private text"}"#,
        r#"{"schemaVersion":1,"topic":"track_overview","profile":{}}"#,
        r#"{"schemaVersion":2,"topic":"track_overview"}"#,
        r#"{"schemaVersion":1,"topic":"track_overview","topic":"draft_confirmation"}"#,
        r#"[1,"track_overview"]"#,
    ] {
        let response = guide(event(input), ISSUER, |_| async { panic!("model called") })
            .await
            .unwrap();
        assert_eq!(response["statusCode"], 400);
        assert_eq!(body(&response), json!({"error": "invalid_request"}));
    }

    let mut oversized = event(r#"{"schemaVersion":1,"topic":"track_overview"}"#);
    oversized.payload["body"] = json!(format!(
        "{}{}",
        " ".repeat(MAX_BODY),
        oversized.payload["body"].as_str().unwrap()
    ));
    let mut query = event(r#"{"schemaVersion":1,"topic":"track_overview"}"#);
    query.payload["queryStringParameters"] = json!({"text": "synthetic private text"});
    let mut encoded = event(r#"{"schemaVersion":1,"topic":"track_overview"}"#);
    encoded.payload["isBase64Encoded"] = json!(true);
    for request in [oversized, query, encoded] {
        let response = guide(request, ISSUER, |_| async { panic!("model called") })
            .await
            .unwrap();
        assert_eq!(response["statusCode"], 400);
    }
}

#[tokio::test]
async fn requires_access_token_from_configured_issuer() {
    let mut request = event(r#"{"schemaVersion":1,"topic":"track_overview"}"#);
    request.payload["requestContext"]["authorizer"]["jwt"]["claims"]["token_use"] = json!("id");
    let response = guide(request, ISSUER, |_| async { panic!("model called") })
        .await
        .unwrap();
    assert_eq!(response["statusCode"], 401);
    let response = guide(
        event(r#"{"schemaVersion":1,"topic":"track_overview"}"#),
        "https://example.invalid/wrong-issuer",
        |_| async { panic!("model called") },
    )
    .await
    .unwrap();
    assert_eq!(response["statusCode"], 401);
}

#[tokio::test]
async fn model_gets_only_server_authored_input_and_returns_curated_copy() {
    let response = guide(
        event(r#"{"schemaVersion":1,"topic":"track_overview"}"#),
        ISSUER,
        |topic| async move {
            assert_eq!(topic, Topic::TrackOverview);
            let prompt = topic.prompt();
            assert!(prompt.contains("Where do I start in Track?"));
            assert!(prompt.contains(TRACK[0].id) && prompt.contains(TRACK[1].id));
            assert!(!prompt.contains("synthetic-user"));
            assert!(!prompt.contains("synthetic-header"));
            assert!(!prompt.contains(ISSUER));
            Some("track_capture\n".into())
        },
    )
    .await
    .unwrap();
    assert_eq!(response["statusCode"], 200);
    assert_eq!(response["headers"]["cache-control"], "no-store");
    assert_eq!(
        body(&response),
        json!({"schemaVersion": 1, "replyId": TRACK[0].id, "text": TRACK[0].text})
    );

    let response = guide(
        event(r#"{"schemaVersion":1,"topic":"draft_confirmation"}"#),
        ISSUER,
        |_| async { Some("draft_edit".into()) },
    )
    .await
    .unwrap();
    assert_eq!(body(&response)["text"], DRAFT[1].text);
}

#[tokio::test]
async fn provider_errors_unknown_output_and_timeout_use_stable_fallback() {
    for selection in [
        None,
        Some("track_capture".into()),
        Some("generated free text".into()),
    ] {
        let response = guide(
            event(r#"{"schemaVersion":1,"topic":"draft_confirmation"}"#),
            ISSUER,
            |_| async { selection },
        )
        .await
        .unwrap();
        assert_eq!(response["statusCode"], 503);
        assert_eq!(body(&response), json!({"error": "guide_unavailable"}));
    }
    let response = guide(
        event(r#"{"schemaVersion":1,"topic":"draft_confirmation"}"#),
        ISSUER,
        |_| std::future::pending(),
    )
    .await
    .unwrap();
    assert_eq!(response["statusCode"], 503);
    assert_eq!(body(&response), json!({"error": "guide_unavailable"}));
}
