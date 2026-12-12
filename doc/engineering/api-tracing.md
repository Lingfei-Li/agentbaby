# API dependency traces

- Use `x-agentbaby-request-id` from an HTTP response to find its Lambda invocation. Compare the structured `api_request` summary with Lambda's REPORT record for initialization, total duration, and memory.
- Query the function's existing CloudWatch log group for `api_span` records. Each record includes a fixed operation name, start offset in milliseconds, duration, completion, failure flag, Lambda request ID, gateway request ID, and X-Ray trace ID when present.
- Use the gateway request ID to correlate the guest authorizer and the HTTP handler. They can have separate Lambda request IDs and X-Ray traces.
- Open a sampled trace in the Oregon X-Ray console, or read it with `aws xray batch-get-traces --region us-west-2 --trace-ids TRACE_ID` using an authorized read profile.
- X-Ray follows Lambda's sampling decision. Structured stage timings are available for unsampled requests too.
- HTTP API Gateway does not offer the REST API's X-Ray tracing switch. Lambda subsegments cover application dependencies. Client network, gateway processing, and response delivery require client timing and gateway metrics.

## Reconstruct a timeline

- Run this query in CloudWatch Logs Insights after replacing the request ID.

```text
fields stage, start_ms, duration_ms, completion, failed, trace_id, parent_id, span_id
| filter event = "api_span" and request_id = "LAMBDA_REQUEST_ID"
| sort start_ms asc
```

- Compute each stage's end as `start_ms + duration_ms`. Durations are inclusive. A receipt claim includes its DynamoDB child operations, and the request span includes all stages. Summing parent and child durations double-counts elapsed time.
- Compare `fireworks.credentials` with any nested `secretsmanager.get_secret_value`. A credential cache hit has no Secrets Manager call.
- `fireworks.response_headers` includes connection setup, request delivery, and waiting for provider headers. `fireworks.response_body` covers reading and normalizing the buffered response. The provider's internal queue and generation timings require provider telemetry.
- SDK operation durations include serialization, local scheduling, network access, service response, and any configured SDK retries. Use those spans to locate the slow operation before adding deeper transport measurements.
- A returned operation can still represent an application rejection. SDK errors set the failure flag without recording exception text. Cancelled Rust futures emit cancelled spans, including inference timeout cancellation.
- Treat trace delivery as best effort. UDP export failures do not change API outcomes. Logs remain the fallback for reconstructing an invocation.

## Recorded data

- Record operation names, opaque request and trace IDs, elapsed times, completion, status codes, and failure flags.
- Keep payloads, prompts, model text, access tokens, proof bytes, signed URLs, secret ARNs, database keys, and user identifiers out of trace documents and timing logs.

## Dev verification

- Deployed runtime commit `4c9b942` to Oregon stack `agentbaby-dev` on 2026-12-12. CloudFormation reached `UPDATE_COMPLETE`. The deployed template matched the reviewed candidate. All nine HTTP and authorizer functions reported active tracing and successful updates.
- Verified health `200`, content manifest `200` after an initial `503`, guest challenge `201`, unprovisioned profile `404`, fresh inference `200`, identical replay `200`, and input rejection `403`. Every application response included its Lambda request ID. Deleted the synthetic Cognito account after the check.
- Verified the corresponding CloudWatch timing records and X-Ray dependency subsegments. Guest authorization recorded a separate correlated trace with a 222 ms handler, including a 187 ms JWKS lookup. Warm authorization took less than 1 ms.
- Treat these as individual synthetic samples immediately after deployment. They are not percentiles or steady-state performance targets.

| Fresh turn: offset from handler entry | Stage | Duration |
| --- | --- | --- |
| 0–697 ms | Admission DynamoDB update | 697 ms |
| 697–773 ms | Receipt claim, including two reads and a transaction | 76 ms |
| 773–825 ms | Credentials, including Secrets Manager lookup | 52 ms |
| 825–1,050 ms | Fireworks response headers | 225 ms |
| 1,050 ms | Buffered response body | Less than 1 ms |
| 1,050–1,054 ms | Receipt completion | 4 ms |

- Fresh inference took 3,277 ms at the Cloud client and 1,054 ms inside the handler. The remaining time includes authorization, Lambda startup and scheduling, gateway processing, and network transit. It is not all model latency. The Pip Lambda trace recorded a 132 ms initialization subsegment.
- Replay took 715 ms at the client and 6.6 ms inside the handler. It made no Fireworks call. Input rejection took 272 ms at the client and 4.2 ms inside the handler.
- The first manifest request spent 1,262 ms in its admission DynamoDB operation and returned `503`. Its retry spent 51 ms in admission and returned `200`. This locates the delay at the SDK operation boundary; finer transport or retry instrumentation is needed to distinguish its internal causes.
