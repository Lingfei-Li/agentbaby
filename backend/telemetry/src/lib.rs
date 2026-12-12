use std::{
    env,
    future::Future,
    net::{SocketAddr, UdpSocket},
    sync::atomic::{AtomicBool, Ordering},
    time::{Instant, SystemTime, UNIX_EPOCH},
};

use lambda_runtime::{Error, LambdaEvent};
use serde_json::{Value, json};

tokio::task_local! {
    static CONTEXT: Context;
}

static FIRST_REQUEST: AtomicBool = AtomicBool::new(true);

#[derive(Clone)]
struct Context {
    request_id: String,
    gateway_id: Option<String>,
    trace: Option<Trace>,
    origin: Instant,
}

#[derive(Clone, Debug)]
struct Trace {
    root: String,
    parent: String,
    sampled: bool,
}

impl Trace {
    fn parse(header: &str) -> Option<Self> {
        let parts = header
            .split(';')
            .filter_map(|part| part.trim().split_once('='))
            .collect::<std::collections::HashMap<_, _>>();
        let root = *parts.get("Root")?;
        let parent = *parts.get("Parent")?;
        let hex = |s: &str| s.bytes().all(|b| b.is_ascii_hexdigit());
        if root.len() != 35
            || !root.starts_with("1-")
            || root.as_bytes()[10] != b'-'
            || !hex(&root[2..10])
            || !hex(&root[11..])
            || parent.len() != 16
            || !hex(parent)
        {
            return None;
        }
        Some(Self {
            root: root.into(),
            parent: parent.into(),
            sampled: parts.get("Sampled") == Some(&"1"),
        })
    }
}

struct Span {
    context: Context,
    name: &'static str,
    id: String,
    start: Instant,
    wall_start: f64,
    returned: bool,
    failed: bool,
}

impl Span {
    fn new(context: Context, name: &'static str) -> Self {
        Self {
            context,
            name,
            id: format!("{:016x}", rand::random::<u64>()),
            start: Instant::now(),
            wall_start: wall_time(),
            returned: false,
            failed: false,
        }
    }

    fn document(&self) -> Option<Value> {
        let trace = self.context.trace.as_ref().filter(|trace| trace.sampled)?;
        Some(json!({
            "name": self.name,
            "id": self.id,
            "trace_id": trace.root,
            "parent_id": trace.parent,
            "type": "subsegment",
            "start_time": self.wall_start,
            "end_time": self.wall_start + self.start.elapsed().as_secs_f64(),
            "fault": self.failed || !self.returned,
            "annotations": {"completion": if self.returned {"returned"} else {"cancelled"}}
        }))
    }
}

impl Drop for Span {
    fn drop(&mut self) {
        let timing = json!({
            "event": "api_span",
            "request_id": self.context.request_id,
            "gateway_request_id": self.context.gateway_id,
            "trace_id": self.context.trace.as_ref().map(|trace| &trace.root),
            "span_id": self.id,
            "parent_id": self.context.trace.as_ref().map(|trace| &trace.parent),
            "stage": self.name,
            "start_ms": self.start.duration_since(self.context.origin).as_secs_f64() * 1000.0,
            "duration_ms": self.start.elapsed().as_secs_f64() * 1000.0,
            "completion": if self.returned {"returned"} else {"cancelled"},
            "failed": self.failed
        });
        eprintln!("{timing}");
        if let Some(document) = self.document()
            && let Ok(address) = env::var("AWS_XRAY_DAEMON_ADDRESS")
        {
            export(&document, &address);
        }
    }
}

fn export(document: &Value, address: &str) {
    // Lambda's local X-Ray daemon owns delivery and sampling.
    if let Ok(address) = address.parse::<SocketAddr>()
        && let Ok(socket) = UdpSocket::bind(if address.is_ipv6() {
            "[::]:0"
        } else {
            "0.0.0.0:0"
        })
        && socket.set_nonblocking(true).is_ok()
    {
        let packet = format!("{{\"format\":\"json\",\"version\":1}}\n{document}");
        let _ = socket.send_to(packet.as_bytes(), address);
    }
}

fn wall_time() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f64()
}

pub async fn measure<T>(name: &'static str, work: impl Future<Output = T>) -> T {
    measured(name, work, |_| false).await
}

pub async fn measure_result<T, E>(
    name: &'static str,
    work: impl Future<Output = Result<T, E>>,
) -> Result<T, E> {
    measured(name, work, Result::is_err).await
}

async fn measured<T>(
    name: &'static str,
    work: impl Future<Output = T>,
    failed: impl FnOnce(&T) -> bool,
) -> T {
    let Ok(context) = CONTEXT.try_with(Clone::clone) else {
        return work.await;
    };
    let mut span = Span::new(context.clone(), name);
    let mut child = context;
    if let Some(trace) = &mut child.trace {
        trace.parent = span.id.clone();
    }
    let result = CONTEXT.scope(child, work).await;
    span.returned = true;
    span.failed = failed(&result);
    result
}

pub async fn request<F, Fut>(
    event: LambdaEvent<Value>,
    service: &'static str,
    handle: F,
) -> Result<Value, Error>
where
    F: FnOnce(LambdaEvent<Value>) -> Fut,
    Fut: Future<Output = Result<Value, Error>>,
{
    let request_id = event.context.request_id.clone();
    let context = Context {
        request_id: request_id.clone(),
        gateway_id: event.payload["requestContext"]["requestId"]
            .as_str()
            .map(str::to_owned),
        trace: event
            .context
            .xray_trace_id
            .as_deref()
            .and_then(Trace::parse),
        origin: Instant::now(),
    };
    let cold = FIRST_REQUEST.swap(false, Ordering::Relaxed);
    let trace_id = context.trace.as_ref().map(|trace| trace.root.clone());
    let start = Instant::now();
    let result = CONTEXT
        .scope(context, measure(service, handle(event)))
        .await;
    let status = result.as_ref().ok().and_then(|v| v["statusCode"].as_u64());
    eprintln!(
        "{}",
        json!({
            "event":"api_request", "service":service, "request_id":request_id,
            "trace_id":trace_id, "cold_start":cold, "status":status,
            "runtime_error":result.is_err(), "duration_ms":start.elapsed().as_secs_f64()*1000.0
        })
    );
    result.map(|mut reply| {
        if reply.get("statusCode").is_some()
            && let Some(headers) = reply.get_mut("headers").and_then(Value::as_object_mut)
        {
            headers.insert("x-agentbaby-request-id".into(), json!(request_id));
        }
        reply
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    const HEADER: &str =
        "Root=1-12345678-123456789012345678901234;Parent=0123456789abcdef;Sampled=1";

    #[test]
    fn validates_trace_headers_and_sampling() {
        assert!(Trace::parse(HEADER).unwrap().sampled);
        assert!(
            !Trace::parse(&HEADER.replace("Sampled=1", "Sampled=0"))
                .unwrap()
                .sampled
        );
        for invalid in [
            "",
            "Root=malformed;Parent=0;Sampled=1",
            &HEADER.replace("0123456789abcdef", "not-hexadecimal!"),
        ] {
            assert!(Trace::parse(invalid).is_none());
        }
    }

    #[tokio::test]
    async fn nests_subsegments_and_keeps_ids_out_of_other_requests() {
        let context = Context {
            request_id: "fixture".into(),
            gateway_id: None,
            trace: Trace::parse(HEADER),
            origin: Instant::now(),
        };
        CONTEXT
            .scope(context, async {
                measure("outer", async {
                    let current = CONTEXT.with(Clone::clone);
                    assert_ne!(current.trace.as_ref().unwrap().parent, "0123456789abcdef");
                    let mut span = Span::new(current, "dependency");
                    assert!(span.document().unwrap()["fault"].as_bool().unwrap());
                    span.returned = true;
                    let doc = span.document().unwrap();
                    assert_eq!(doc["trace_id"], "1-12345678-123456789012345678901234");
                    assert_eq!(doc["annotations"]["completion"], "returned");
                    assert!(doc.get("metadata").is_none());
                })
                .await;
                assert_eq!(
                    CONTEXT.with(|c| c.trace.as_ref().unwrap().parent.clone()),
                    "0123456789abcdef"
                );
            })
            .await;
        assert!(CONTEXT.try_with(|_| ()).is_err());
        assert_eq!(measure("outside-request", async { 42 }).await, 42);
    }

    #[test]
    fn emits_the_xray_udp_protocol() {
        let socket = UdpSocket::bind("127.0.0.1:0").unwrap();
        socket
            .set_read_timeout(Some(std::time::Duration::from_secs(1)))
            .unwrap();
        let c = Context {
            request_id: "fixture".into(),
            gateway_id: None,
            trace: Trace::parse(HEADER),
            origin: Instant::now(),
        };
        let span = Span::new(c, "fixture");
        let doc = span.document().unwrap();
        export(&doc, &socket.local_addr().unwrap().to_string());
        let mut bytes = [0; 2048];
        let length = socket.recv(&mut bytes).unwrap();
        let packet = std::str::from_utf8(&bytes[..length]).unwrap();
        let (header, body) = packet.split_once('\n').unwrap();
        assert_eq!(
            serde_json::from_str::<Value>(header).unwrap(),
            json!({"format":"json","version":1})
        );
        assert_eq!(serde_json::from_str::<Value>(body).unwrap(), doc);
        export(&doc, "invalid-address");
    }

    #[test]
    fn unsampled_spans_keep_timing_without_xray_export() {
        let c = Context {
            request_id: "fixture".into(),
            gateway_id: None,
            trace: Trace::parse(&HEADER.replace("Sampled=1", "Sampled=0")),
            origin: Instant::now(),
        };
        assert!(Span::new(c, "dependency").document().is_none());
    }
}
