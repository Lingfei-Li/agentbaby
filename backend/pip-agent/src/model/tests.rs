use std::time::Duration;

use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::TcpListener,
    time::timeout,
};

use super::*;

const SYNTHETIC_INPUT: &str = "Explain how a prism separates white light.";
const SUCCESS: &str = r#"{
    "id":"provider-fixture",
    "choices":[{
        "index":0,
        "finish_reason":"stop",
        "message":{"role":"assistant","content":"A prism bends colors by different amounts."}
    }]
}"#;

#[test]
fn sends_only_the_key_from_the_existing_secret_schema() {
    let header = secret_bearer(r#"{"api-key":"synthetic-key_1"}"#).unwrap();
    assert_eq!(header, "Bearer synthetic-key_1");
    assert!(header.is_sensitive());
    for invalid in [
        "synthetic-key",
        r#"{"other":"synthetic-key"}"#,
        r#"{"api-key":"synthetic-key","other":"ignored"}"#,
        r#"{"api-key":"one","api-key":"two"}"#,
        r#"{"api-key":false}"#,
        r#"{"api-key":""}"#,
        r#"{"api-key":"Bearer synthetic-key"}"#,
        r#"{"api-key":"synthetic,key"}"#,
    ] {
        assert!(secret_bearer(invalid).is_none());
    }
}

async fn complete_against_fixture(status: &str, headers: &str, body: &str) -> Completion {
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let endpoint = format!(
        "http://{}/inference/v1/chat/completions",
        listener.local_addr().unwrap()
    );
    let http = client_builder().build().unwrap();
    let authorization = bearer("synthetic-provider-key").unwrap();
    let server = async {
        let (mut connection, _) = listener.accept().await.unwrap();
        let mut request = Vec::new();
        let mut buffer = [0_u8; 2048];
        let (header_size, body_size) = loop {
            let size = connection.read(&mut buffer).await.unwrap();
            assert!(size > 0);
            request.extend_from_slice(&buffer[..size]);
            if let Some(end) = request.windows(4).position(|bytes| bytes == b"\r\n\r\n") {
                let header_size = end + 4;
                let headers = std::str::from_utf8(&request[..header_size]).unwrap();
                assert!(headers.starts_with("POST /inference/v1/chat/completions HTTP/1.1\r\n"));
                assert!(headers.contains("authorization: Bearer synthetic-provider-key\r\n"));
                assert!(headers.contains("content-type: application/json\r\n"));
                let body_size = headers
                    .lines()
                    .find_map(|line| line.strip_prefix("content-length: "))
                    .unwrap()
                    .parse::<usize>()
                    .unwrap();
                break (header_size, body_size);
            }
        };
        while request.len() < header_size + body_size {
            let size = connection.read(&mut buffer).await.unwrap();
            assert!(size > 0);
            request.extend_from_slice(&buffer[..size]);
        }
        assert_eq!(
            serde_json::from_slice::<Value>(&request[header_size..]).unwrap(),
            json!({
                "model":"accounts/fireworks/models/deepseek-v4p1-flash",
                "messages":[
                    {"role":"system","content":SYSTEM_MESSAGE},
                    {"role":"user","content":SYNTHETIC_INPUT}
                ],
                "max_tokens":512,
                "reasoning_effort":"none"
            })
        );
        let wire = format!(
            "HTTP/1.1 {status}\r\ncontent-type: application/json\r\ncontent-length: {}\r\nconnection: close\r\n{headers}\r\n{body}",
            body.len()
        );
        connection.write_all(wire.as_bytes()).await.unwrap();
    };
    let (_, completion) = timeout(Duration::from_secs(3), async {
        tokio::join!(
            server,
            complete(
                &http,
                &endpoint,
                &authorization,
                Model::DeepSeekFlash,
                SYNTHETIC_INPUT
            )
        )
    })
    .await
    .unwrap();
    completion
}

#[tokio::test]
async fn sends_one_approved_text_message_and_returns_assistant_text() {
    assert_eq!(
        complete_against_fixture("200 OK", "", SUCCESS).await,
        Completion::Result(Outcome::Output(
            "A prism bends colors by different amounts.".into()
        ))
    );
    assert_eq!(
        complete_against_fixture("429 Too Many Requests", "", "{}").await,
        Completion::Result(Outcome::ModelUnavailable)
    );
    for status in ["401 Unauthorized", "403 Forbidden"] {
        assert_eq!(
            complete_against_fixture(status, "", "{}").await,
            Completion::CredentialRejected
        );
    }
    assert_eq!(
        complete_against_fixture(
            "307 Temporary Redirect",
            "location: https://example.invalid/\r\n",
            ""
        )
        .await,
        Completion::Result(Outcome::ModelUnavailable)
    );
    assert_eq!(
        complete_against_fixture("200 OK", "", &"x".repeat(MAX_RESPONSE_BYTES + 1)).await,
        Completion::Result(Outcome::InvalidModelResponse)
    );
}

#[test]
fn uses_allowlisted_fireworks_ids_and_model_specific_options() {
    let deepseek = Model::DeepSeekFlash.request_body(SYNTHETIC_INPUT);
    assert_eq!(Model::default().request_body(SYNTHETIC_INPUT), deepseek);
    assert_eq!(
        deepseek["model"],
        "accounts/fireworks/models/deepseek-v4p1-flash"
    );
    assert_eq!(deepseek["reasoning_effort"], "none");

    let mut deepseek_1017 = deepseek;
    deepseek_1017["model"] = json!("accounts/fireworks/models/deepseek-v4p1-flash-1017");
    assert_eq!(
        Model::DeepSeekFlash1017.request_body(SYNTHETIC_INPUT),
        deepseek_1017
    );
    deepseek_1017["model"] = json!("accounts/fireworks/routers/deepseek-v4p1-flash-1017-ultrafast");
    assert_eq!(
        Model::DeepSeekFlash1017Ultrafast.request_body(SYNTHETIC_INPUT),
        deepseek_1017
    );

    let kimi = Model::KimiPro.request_body(SYNTHETIC_INPUT);
    assert_eq!(
        kimi,
        json!({
            "model": "accounts/fireworks/models/kimi-k3p1-pro",
            "messages": [
                {"role": "system", "content": SYSTEM_MESSAGE},
                {"role": "user", "content": SYNTHETIC_INPUT}
            ],
            "max_tokens": 512,
            "reasoning_effort": "none"
        })
    );
}

#[test]
fn rejects_nonfinal_or_unusable_output_and_keeps_bearer_sensitive() {
    for body in [
        "{}".into(),
        SUCCESS.replace("\"stop\"", "\"length\""),
        SUCCESS.replace("\"assistant\"", "\"user\""),
        SUCCESS.replace("\"content\":", "\"refusal\":\"declined\",\"content\":"),
        SUCCESS.replace("\"content\":", "\"tool_calls\":[{}],\"content\":"),
        SUCCESS.replace("A prism bends colors by different amounts.", " "),
        SUCCESS.replace(
            "A prism bends colors by different amounts.",
            &"x".repeat(MAX_OUTPUT_BYTES + 1),
        ),
    ] {
        assert_eq!(normalize(body.as_bytes()), Outcome::InvalidModelResponse);
    }
    assert!(bearer("fake-key").unwrap().is_sensitive());
    assert!(bearer("").is_none());
    assert!(bearer("fake-key\n").is_none());
}
