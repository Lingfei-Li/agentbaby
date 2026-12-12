use std::{future::Future, pin::Pin, sync::Arc, task::Poll};

use futures_util::{Stream, stream};
use http::{HeaderMap, HeaderName, HeaderValue, StatusCode};
use lambda_runtime::{Error, FunctionResponse, LambdaEvent, MetadataPrelude, StreamResponse};
use serde_json::{Value, json};
use tokio::sync::mpsc;

use crate::Api;

const PATH: &str = "/v1/agent/turns";
const ROUTE: &str = "POST /v1/agent/turns";

type Body = Pin<Box<dyn Stream<Item = Result<String, Error>> + Send>>;
type Response = FunctionResponse<Value, Body>;

pub(crate) async fn handle(
    api: Arc<Api>,
    mut event: LambdaEvent<Value>,
) -> Result<Response, Error> {
    let request_id = event.context.request_id.clone();
    let Some(normalized) = normalize(&event.payload).filter(|_| api.stream_enabled) else {
        let reply = agentbaby_telemetry::request(event, "pip-stream", |_| async {
            Ok(json!({
                "statusCode": 404,
                "headers": {"content-type": "application/json", "cache-control": "no-store"},
                "body": r#"{"message":"Not Found"}"#
            }))
        })
        .await?;
        return json_stream(reply);
    };
    event.payload = normalized;
    let (previews, receiver) = mpsc::unbounded_channel();
    let operation = agentbaby_telemetry::request(event, "pip-stream", move |event| async move {
        let pip = api
            .pip
            .as_ref()
            .ok_or_else(|| Error::from("Pip streaming is unavailable"))?;
        Ok(pip
            .stream(
                &event.payload,
                &api.limiter,
                &api.issuer,
                &api.guest_pepper,
                // The provider's stream and output byte bounds also bound this queue.
                |text| {
                    let _ = previews.send(event_frame("delta", &json!({"text": text})));
                },
            )
            .await)
    });
    start_stream(operation, receiver, request_id).await
}

fn normalize(event: &Value) -> Option<Value> {
    let context = &event["requestContext"];
    let identity = &context["authorizer"];
    if event["httpMethod"] != "POST" || event["resource"] != PATH || context["stage"] != "dev" {
        return None;
    }
    let custom = match identity["principalId"].as_str() {
        Some("pip-turn") => json!({
            "identityType": identity["identityType"],
            "installation": identity["installation"],
            "issuer": identity["issuer"],
            "subject": identity["subject"],
        }),
        _ => Value::Null,
    };
    let content_type = match rest_header(event, "content-type") {
        Some(value) => json!({"content-type": value}),
        None => json!({}),
    };
    Some(json!({
        "routeKey": ROUTE,
        "requestContext": {
            "requestId": context["requestId"],
            "http": {"sourceIp": context["identity"]["sourceIp"]},
            "authorizer": {"lambda": custom},
        },
        "headers": content_type,
        "queryStringParameters": event.get("multiValueQueryStringParameters")
            .filter(|query| !query.is_null()).unwrap_or(&event["queryStringParameters"]),
        "body": event["body"],
        "isBase64Encoded": event["isBase64Encoded"],
    }))
}

fn rest_header<'a>(event: &'a Value, name: &str) -> Option<&'a str> {
    for group in ["multiValueHeaders", "headers"] {
        let Some(headers) = event[group].as_object() else {
            continue;
        };
        let mut matches = headers
            .iter()
            .filter(|(key, _)| key.eq_ignore_ascii_case(name));
        if let Some((_, value)) = matches.next() {
            if matches.next().is_some() {
                return None;
            }
            return match value {
                Value::Array(values) if values.len() == 1 => values[0].as_str(),
                Value::String(text) => Some(text),
                _ => None,
            };
        }
    }
    None
}

async fn start_stream(
    operation: impl Future<Output = Result<Value, Error>> + Send + 'static,
    mut receiver: mpsc::UnboundedReceiver<String>,
    request_id: String,
) -> Result<Response, Error> {
    let mut operation = Box::pin(operation);
    let mut reply = None;
    let first = tokio::select! {
        biased;
        frame = receiver.recv() => frame,
        result = &mut operation => {
            reply = Some(result?);
            receiver.try_recv().ok()
        }
    };
    let Some(first) = first else {
        return json_stream(match reply {
            Some(reply) => reply,
            None => operation.await?,
        });
    };
    let mut first = Some(first);
    let mut done = false;
    // Drive the provider and durable receipt from the response body. Lambda keeps
    // invoking after a client disconnect. If the runtime itself stops polling,
    // the existing lease and deadline still prevent a second provider attempt.
    let body: Body = Box::pin(stream::poll_fn(move |cx| {
        if let Some(frame) = first.take() {
            return Poll::Ready(Some(Ok(frame)));
        }
        if done {
            return Poll::Ready(None);
        }
        if let Poll::Ready(Some(frame)) = receiver.poll_recv(cx) {
            return Poll::Ready(Some(Ok(frame)));
        }
        if reply.is_none() {
            match operation.as_mut().poll(cx) {
                Poll::Ready(Ok(result)) => reply = Some(result),
                Poll::Ready(Err(error)) => {
                    done = true;
                    return Poll::Ready(Some(Err(error)));
                }
                Poll::Pending => {
                    // The operation may have produced a preview during this poll.
                    return match receiver.poll_recv(cx) {
                        Poll::Ready(Some(frame)) => Poll::Ready(Some(Ok(frame))),
                        _ => Poll::Pending,
                    };
                }
            }
        }
        if let Ok(frame) = receiver.try_recv() {
            return Poll::Ready(Some(Ok(frame)));
        }
        let result = reply.take().expect("streaming operation completed");
        done = true;
        let name = if result["statusCode"] == 200 {
            "result"
        } else {
            "error"
        };
        let data = result["body"]
            .as_str()
            .and_then(|body| serde_json::from_str(body).ok())
            .unwrap_or_else(|| json!({"turnId":null,"error":{"code":"turn_unavailable"}}));
        Poll::Ready(Some(Ok(event_frame(name, &data))))
    }));

    let mut headers = HeaderMap::new();
    headers.insert(
        "content-type",
        HeaderValue::from_static("text/event-stream"),
    );
    headers.insert("cache-control", HeaderValue::from_static("no-store"));
    headers.insert("x-agentbaby-request-id", request_id.parse()?);
    Ok(stream_response(StatusCode::OK, headers, body))
}

fn event_frame(name: &str, data: &Value) -> String {
    format!("event: {name}\ndata: {data}\n\n")
}

fn json_stream(reply: Value) -> Result<Response, Error> {
    let status = u16::try_from(
        reply["statusCode"]
            .as_u64()
            .ok_or("Missing stream status")?,
    )?;
    let mut headers = HeaderMap::new();
    for (name, value) in reply["headers"]
        .as_object()
        .ok_or("Missing stream headers")?
    {
        headers.insert(
            HeaderName::try_from(name)?,
            value.as_str().ok_or("Invalid header")?.parse()?,
        );
    }
    let body = reply["body"].as_str().ok_or("Missing body")?.to_owned();
    Ok(stream_response(
        status.try_into()?,
        headers,
        Box::pin(stream::iter([Ok(body)])),
    ))
}

fn stream_response(status_code: StatusCode, headers: HeaderMap, stream: Body) -> Response {
    FunctionResponse::StreamingResponse(StreamResponse {
        metadata_prelude: MetadataPrelude {
            status_code,
            headers,
            cookies: Vec::new(),
        },
        stream,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use futures_util::{FutureExt, StreamExt};
    use tokio::sync::oneshot;

    fn reply(status: u16, body: Value) -> Value {
        json!({
            "statusCode": status,
            "headers": {"content-type":"application/json", "retry-after":"1"},
            "body": body.to_string(),
        })
    }

    #[test]
    fn uses_gateway_identity_and_exact_request_bytes() {
        let event = json!({
            "httpMethod":"POST", "resource":"/v1/agent/turns",
            "body":" { \"turnId\": \"sample\" }", "isBase64Encoded":false,
            "headers":{"Content-Type":"application/json", "x-forwarded-for":"192.0.2.5"},
            "requestContext":{
                "stage":"dev", "requestId":"gateway",
                "identity":{"sourceIp":"192.0.2.1"},
                "authorizer":{"principalId":"pip-turn","identityType":"guest","installation":"fixture"}
            }
        });
        let request = normalize(&event).unwrap();
        assert_eq!(request["requestContext"]["http"]["sourceIp"], "192.0.2.1");
        assert_eq!(
            request["requestContext"]["authorizer"]["lambda"]["installation"],
            "fixture"
        );
        assert_eq!(request["body"], event["body"]);
        assert_eq!(
            request["headers"],
            json!({"content-type":"application/json"})
        );
        let mut wrong = event.clone();
        wrong["requestContext"]["authorizer"]["principalId"] = json!("different");
        assert!(normalize(&wrong).unwrap()["requestContext"]["authorizer"]["lambda"].is_null());
        wrong["requestContext"]["stage"] = json!("other");
        assert!(normalize(&wrong).is_none());
    }

    #[tokio::test]
    async fn previews_are_visible_before_the_receipt_finishes() {
        let (sender, receiver) = mpsc::unbounded_channel();
        let (persisted, wait_for_receipt) = oneshot::channel();
        let operation = async move {
            sender
                .send(event_frame("delta", &json!({"text":"hello"})))
                .unwrap();
            drop(sender);
            // A provider may close after its final delta while the receipt is still being written.
            wait_for_receipt.await.unwrap();
            Ok(reply(200, json!({"turnId":"sample", "output":"hello"})))
        };
        let FunctionResponse::StreamingResponse(mut response) =
            start_stream(operation, receiver, "request".into())
                .await
                .unwrap()
        else {
            panic!("expected Lambda streaming envelope")
        };
        assert_eq!(response.metadata_prelude.status_code, StatusCode::OK);
        assert_eq!(
            response.metadata_prelude.headers["content-type"],
            "text/event-stream"
        );
        assert_eq!(
            response.metadata_prelude.headers["x-agentbaby-request-id"],
            "request"
        );
        assert_eq!(
            response.stream.next().await.unwrap().unwrap(),
            "event: delta\ndata: {\"text\":\"hello\"}\n\n"
        );
        assert!(response.stream.next().now_or_never().is_none());
        persisted.send(()).unwrap();
        assert_eq!(
            response.stream.next().await.unwrap().unwrap(),
            "event: result\ndata: {\"output\":\"hello\",\"turnId\":\"sample\"}\n\n"
        );
        assert!(response.stream.next().await.is_none());
    }

    #[tokio::test]
    async fn no_preview_preserves_http_status_content_type_and_retry_header() {
        let (sender, receiver) = mpsc::unbounded_channel();
        let operation = async move {
            drop(sender);
            Ok(reply(202, json!({"turnId":"sample"})))
        };
        let FunctionResponse::StreamingResponse(mut response) =
            start_stream(operation, receiver, "request".into())
                .await
                .unwrap()
        else {
            panic!("expected Lambda streaming envelope")
        };
        assert_eq!(response.metadata_prelude.status_code, StatusCode::ACCEPTED);
        assert_eq!(
            response.metadata_prelude.headers["content-type"],
            "application/json"
        );
        assert_eq!(response.metadata_prelude.headers["retry-after"], "1");
        assert_eq!(
            response.stream.next().await.unwrap().unwrap(),
            r#"{"turnId":"sample"}"#
        );
        assert!(response.stream.next().await.is_none());
    }
}
