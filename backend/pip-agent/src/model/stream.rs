use reqwest::{
    Client,
    header::{CONTENT_TYPE, HeaderValue},
};
use serde::Deserialize;
use serde_json::{Value, json};

use super::{Completion, MAX_OUTPUT_BYTES, Model, Outcome, send};

const MAX_STREAM_BYTES: usize = 256 * 1024;

pub(super) async fn complete(
    client: &Client,
    endpoint: &str,
    authorization: &HeaderValue,
    model: Model,
    input: &str,
    mut preview: impl FnMut(&str),
) -> Completion {
    let mut request = model.request_body(input);
    request["stream"] = json!(true);
    let mut response = match send(client, endpoint, authorization, &request).await {
        Ok(response) => response,
        Err(completion) => return completion,
    };
    if !response
        .headers()
        .get(CONTENT_TYPE)
        .and_then(|value| value.to_str().ok())
        .is_some_and(|value| {
            value
                .split(';')
                .next()
                .is_some_and(|kind| kind.trim().eq_ignore_ascii_case("text/event-stream"))
        })
    {
        return Completion::Result(Outcome::InvalidModelResponse);
    }
    agentbaby_telemetry::measure("fireworks.response_body", async {
        let mut decoder = Decoder::default();
        loop {
            match response.chunk().await {
                Ok(Some(chunk)) => match decoder.push(&chunk, &mut preview) {
                    Ok(Some(output)) => return Completion::Result(Outcome::Output(output)),
                    Ok(None) => {}
                    Err(()) => return Completion::Result(Outcome::InvalidModelResponse),
                },
                Ok(None) => return Completion::Result(Outcome::InvalidModelResponse),
                Err(_) => {
                    eprintln!("pip_model_error class=provider_transport");
                    return Completion::Result(Outcome::ModelUnavailable);
                }
            }
        }
    })
    .await
}

#[derive(Default)]
struct Decoder {
    bytes: usize,
    pending: Vec<u8>,
    data: Vec<u8>,
    output: String,
    assistant: bool,
    stopped: bool,
}

impl Decoder {
    fn push(&mut self, chunk: &[u8], preview: &mut impl FnMut(&str)) -> Result<Option<String>, ()> {
        if chunk.len() > MAX_STREAM_BYTES - self.bytes {
            return Err(());
        }
        self.bytes += chunk.len();
        // Take the line buffer so frame processing can mutate the remaining decoder state.
        let mut pending = std::mem::take(&mut self.pending);
        pending.extend_from_slice(chunk);
        let mut start = 0;
        for (end, _) in pending
            .iter()
            .enumerate()
            .filter(|(_, byte)| **byte == b'\n')
        {
            let line = &pending[start..end];
            let line = line.strip_suffix(b"\r").unwrap_or(line);
            start = end + 1;
            if line.is_empty() {
                if self.data.is_empty() {
                    continue;
                }
                let data = std::mem::take(&mut self.data);
                if data == b"[DONE]" {
                    if !self.stopped || self.output.trim().is_empty() {
                        return Err(());
                    }
                    return Ok(Some(std::mem::take(&mut self.output)));
                }
                self.apply(&data, preview)?;
            } else if let Some(data) = line.strip_prefix(b"data:") {
                if !self.data.is_empty() {
                    self.data.push(b'\n');
                }
                self.data
                    .extend_from_slice(data.strip_prefix(b" ").unwrap_or(data));
            }
        }
        pending.drain(..start);
        self.pending = pending;
        Ok(None)
    }

    fn apply(&mut self, data: &[u8], preview: &mut impl FnMut(&str)) -> Result<(), ()> {
        let Frame { mut choices } = serde_json::from_slice(data).map_err(|_| ())?;
        if choices.is_empty() {
            return Ok(());
        }
        if choices.len() != 1 || self.stopped {
            return Err(());
        }
        let Choice {
            delta,
            finish_reason,
        } = choices.remove(0);
        if let Some(role) = &delta.role {
            if role != "assistant" {
                return Err(());
            }
            self.assistant = true;
        }
        if delta.refusal.is_some()
            || delta.tool_calls.is_some_and(|calls| !calls.is_empty())
            || delta.function_call.is_some()
        {
            return Err(());
        }
        if let Some(reason) = finish_reason {
            if reason != "stop" {
                return Err(());
            }
            self.stopped = true;
        }
        if let Some(text) = delta.content.filter(|text| !text.is_empty()) {
            if !self.assistant || text.len() > MAX_OUTPUT_BYTES - self.output.len() {
                return Err(());
            }
            self.output.push_str(&text);
            preview(&text);
        }
        Ok(())
    }
}

#[derive(Deserialize)]
struct Frame {
    choices: Vec<Choice>,
}

#[derive(Deserialize)]
struct Choice {
    delta: Delta,
    finish_reason: Option<String>,
}

#[derive(Deserialize)]
struct Delta {
    role: Option<String>,
    content: Option<String>,
    refusal: Option<Value>,
    tool_calls: Option<Vec<Value>>,
    function_call: Option<Value>,
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reassembles_frames_and_multibyte_text_split_across_network_reads() {
        let input = "data: {\"choices\":[{\"delta\":{\"role\":\"assistant\",\"content\":\"¡Hola!\"}}]}\r\n\r\n\
                     data: {\"choices\":[{\"delta\":{\"reasoning_content\":\"not visible\"}}]}\n\n\
                     data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"stop\"}]}\n\n\
                     data: [DONE]\n\n";
        let mut output = None;
        let mut previews = String::new();
        let mut decoder = Decoder::default();
        for byte in input.bytes() {
            output = decoder
                .push(&[byte], &mut |text| previews.push_str(text))
                .unwrap()
                .or(output);
        }
        assert_eq!(previews, "¡Hola!");
        assert_eq!(output.as_deref(), Some("¡Hola!"));
    }

    #[test]
    fn rejects_missing_stop_tool_calls_oversize_and_wrong_role() {
        let payloads: &[&[u8]] = &[
            b"data: [DONE]\n\n",
            b"data: {\"choices\":[{\"delta\":{\"role\":\"assistant\",\"tool_calls\":[{}]}}]}\n\n",
            b"data: {\"choices\":[{\"delta\":{\"role\":\"user\",\"content\":\"wrong role\"}}]}\n\n",
            b"data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}]}\n\n",
        ];
        for payload in payloads {
            let result = Decoder::default().push(payload, &mut |_| panic!("unexpected preview"));
            assert_eq!(result, Err(()));
        }
        let oversized = vec![b' '; MAX_STREAM_BYTES + 1];
        assert_eq!(Decoder::default().push(&oversized, &mut |_| {}), Err(()));
    }
}
