# API dependency traces

## Live dashboard

- Open the [Oregon API latency dashboard](https://us-west-2.console.aws.amazon.com/cloudwatch/home?region=us-west-2#dashboards/dashboard/agentbaby-dev-api-latency) while signed into the AgentBaby AWS account. The stack also publishes `ApiLatencyDashboardUrl`.
- Start with the six-hour range and a five-minute refresh. Log widgets run Logs Insights queries and scan the selected time range.
- Compare HTTP gateway latency with integration latency and successful turn handler latency. Native gateway metrics cover all HTTP routes. The handler service table separates the Rust APIs, and the guest bootstrap has its own panel.
- Use the successful fresh/replay table to separate model inference from stored responses. `provider_calls: 1` means a fresh provider attempt; `0` means replay. The grouping uses invocation IDs and includes only `200` outcomes, so validation errors and pending duplicates are not counted as replay.
- Provider duration sums response-header and response-body timings per invocation and separates buffered and streaming transports. The provider panels aggregate model selections. They do not isolate provider queue time from generation or network access.
- The database panel includes operations from all Rust API routes. Parent receipt spans include their children, and independent reads can overlap.
- Compare credential-access counts with secret-fetch counts to see cache misses. Authorization, signing-key lookup, and guest-session reads have their own panel.
- Application status counts and Lambda runtime fault counts describe different failures. HTTP errors can occur while Lambda itself succeeds.
- Watch provisioned utilization and spillover. Utilization measures active use, not configured capacity or readiness. Use the Lambda concurrency settings to check readiness. `cold_start` in the slow-request table marks a process's first invocation, even when provisioned initialization happened earlier.
- The dashboard does not measure the client, device, or proxy path. Streaming gateway timing is not completed-reply latency. Check sample counts before interpreting p95/p99 at low traffic.
- Dashboard configuration lives in `backend/template.yaml`. The execution role can manage only the named dev dashboard; runtime roles do not receive dashboard write access.
- Deployment verification: commit `4fddfe3` on `agentbaby-dev` and the scoped prerequisite on `agentbaby-dev-app-deployment` both reached `UPDATE_COMPLETE` in `us-west-2`. CloudWatch readback matched all 20 panels, all 11 log queries returned data, and all seven native metric charts rendered. API health returned `200`; an unsigned turn returned `401`. Existing application resources were unchanged. [PR #61](https://github.com/Lingfei-Li/agentbaby/pull/61)

## Find an individual request

- Use `x-agentbaby-request-id` from an HTTP response to find its Lambda invocation. Compare the structured `api_request` summary with Lambda's REPORT record for initialization, total duration, and memory.
- Query CloudWatch for `api_span` records. Each record includes a fixed operation name, start offset in milliseconds, duration, completion, failure flag, Lambda request ID, gateway request ID, and X-Ray trace ID when present.
- Query `/agentbaby/agentbaby-dev/api` for all current Rust HTTP handlers, including buffered and streaming Pip. Use the previous function groups for requests sent before the cutover.
- Query `/agentbaby/agentbaby-dev/guest-identity` for App Attest bootstrap and `/agentbaby/agentbaby-dev/pip-guest-authorizer` for turn authorization.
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
- `fireworks.response_headers` includes connection setup, request delivery, and waiting for provider headers. `fireworks.response_body` covers reading and normalizing the buffered response or reading and validating the provider stream. The provider's internal queue and generation timings require provider telemetry.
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

## Oregon API latency release

- Deployed application source `c267e5f` and runtime binary built from `af21bf6` to `agentbaby-dev` on 2026-12-12. The final executor update used `16e648f` and restricted deployment permissions to the generated REST API ID. [Release PR](https://github.com/Lingfei-Li/agentbaby/pull/39)
- Verified the cutover stack reached `UPDATE_COMPLETE`. The Rust API, guest bootstrap, and turn authorizer each reported 2,048 MB, active tracing, and one provisioned execution in `READY`. Read back all 46 HTTP routes and their `live` alias integrations after cleanup. Verified that the REST integration uses `STREAM` and that the turn authorizers invoke their `live` alias with cache TTL zero.
- The cleanup stack update reached `UPDATE_COMPLETE` and matched the reviewed template. It removed seven legacy Rust HTTP functions, six runtime roles, and their old invoke permissions. The final stack contained three API-facing functions and two background workers. The workers and Cognito resources matched their pre-rollout definitions.
- Passed 21 synthetic profile requests covering public reads, guest challenge, protected reads, fresh Cognito turns, byte-identical replays, rejected prompts, missing authentication, and two concurrent replay requests. Matched HTTP response request IDs to timing logs and collected sampled X-Ray traces.
- A seeded synthetic guest session returned `200` for a fresh HTTP turn and a byte-identical REST replay. The account profile returned `401`. After the stored session expired, both turn gateways returned `403`. The fixture was deleted after verification. Live App Attest coverage was limited to challenge creation.
- In separate checks, a disconnect and a slow reader both left a successful terminal receipt before any replay. The buffered endpoint returned that stored result on exact retry. A concurrent duplicate used the same receipt, and changed request bytes returned a conflict.
- The first slow-reader assertion used the Python client's ISO-8859-1 default for the event stream. Decoding the stream as UTF-8 corrected the assertion and the full proof passed.
- Local verification passed 47 Rust and nine Python tests, the 46-route configuration comparison, CloudFormation lint, and OpenAPI validation.

| Individual synthetic sample | Cloud client | Lambda handler | Observed stages |
| --- | --- | --- | --- |
| Previous buffered turn, `4c9b942` | 3,277 ms | 1,054 ms | Admission 697 ms. Receipt claim 76 ms. Credentials 52 ms. Fireworks response headers 225 ms. Receipt finish 4 ms. |
| New short buffered turn | 759 ms | 402 ms | Admission 4.28 ms. Receipt claim 67.03 ms. Credentials refreshed after the 60-second cache window and took 41.12 ms. Fireworks response headers 283.35 ms. Receipt finish 5.55 ms. |
| New warm longer buffered turn | 1,642 ms | 1,377 ms | Fireworks headers and body took about 1,341 ms. About 36 ms remained for the other handler stages. |
| New longer streamed turn | First text 1,593 ms. Complete 2,894 ms. | 1,598 ms | Provider headers arrived 294 ms after handler entry. Reading the provider body took 1,298 ms. The final frame followed the receipt write. |
| Two concurrent buffered replays | 299 ms and 779 ms | 7.9 ms each | Both returned `200` from the stored receipt. |
| Three warm health checks | 687–906 ms | 4.7–5.8 ms | Admission took 4.5–5.6 ms. |

- These are individual synthetic results from the cloud runner. The cloud proxy and network path add time, and the gap between client and handler also includes gateway and authorization work. Use an on-device run to measure device latency and repeated samples to estimate percentiles.
- An earlier warm Cloud client observation was about 270 ms. The later health samples show that client timings can rise while the Lambda handler stays below 6 ms.
- In four HTTP API one-minute buckets with matching sample counts, average gateway latency exceeded integration latency by 18.0–18.8 ms. A sampled health request spent 14 ms in the Lambda service and 5.8 ms in the handler, with 862 ms measured at the Cloud client. The aggregate gateway metrics and the sampled trace show different parts of the path.
