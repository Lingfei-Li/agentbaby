# Agent turns latency profile

- Measured the buffered `POST /v1/agent/turns` endpoint on Oregon `agentbaby-dev` on 2026-12-12, from 15:45:09 to 15:45:48 Asia/Shanghai.
- Used current deployed application source `c267e5f`. The Rust API alias remained version `1`, and the authorizer alias remained version `2` throughout the run. Both had 2,048 MB and one provisioned execution in `READY`.
- Checked current main `9c8ec0a` and the agent board. Changed no API code, infrastructure, runtime settings, or model selectors.
- Sent six fresh synthetic turns, six exact replays, three additional curl replays, one blocked input, one invalid envelope, and one unauthenticated request. All 18 returned their expected statuses. Deleted both temporary Cognito accounts and private curl credential files.
- The short prompt requested the number of sides of a square as one digit. The longer prompt requested an explanation of binary search in at most 80 words. DeepSeek omitted the model selector. Kimi used `kimi_k3.1_pro`.
- Reused the Python HTTP session. Spaced calls to respect the existing request and model limits. Six fresh attempts used the existing global budget; no limits were raised.
- Matched application response IDs to CloudWatch timing records and 34 sampled X-Ray traces. [Per-request CSV](measurements/agent-turns-2026-12-12-1545.csv) · [Trace workflow](api-tracing.md)

## Fresh inference results

| Workload | Calls | Output words | Cloud client | API handler | Fireworks | Other handler work |
| --- | --- | --- | --- | --- | --- | --- |
| DeepSeek, short | 2 | 1 each | 1,059–1,242 ms | 310–372 ms | 251–277 ms | 33–122 ms |
| DeepSeek, longer | 1 | 53 | 1,371 ms | 716 ms | 684 ms | 33 ms |
| Kimi, short | 2 | 1 each | 1,010–1,465 ms | 628–738 ms | 598–704 ms | 31–34 ms |
| Kimi, longer | 1 | 58 | 2,402 ms | 2,107 ms | 2,072 ms | 35 ms |

- These are individual synthetic samples. They do not establish production percentiles or a stable model ranking. The longer replies differed in length.
- All sampled handlers reported `cold_start: false`. Provisioned concurrency stayed ready and the deployed versions did not change.
- The first request refreshed credentials in 44.5 ms and claimed its receipt in 64.0 ms. Its non-model handler work totaled 121.6 ms. The five later fresh turns spent 30.6–35.5 ms outside the provider call, with credential cache hits.
- The authorizer took 26.3 ms on the first request, including a 25.6 ms signing-key lookup. Later authorizer handlers took 0.7–1.0 ms. Provisioned concurrency does not prevent bounded credential and key cache refreshes after idle periods.
- Fireworks timing includes connection setup, request upload, provider queuing and generation, and receipt of response headers. This buffered transport receives the completed model reply before returning success. Provider internals are not separately visible.

## Representative warm DeepSeek timeline

| Offset from API handler entry | Work | Duration |
| --- | --- | --- |
| 0–4 ms | Admission DynamoDB update | 3.7 ms |
| 4–28 ms | Receipt claim | 23.7 ms |
| Within claim | Parallel receipt and entitlement reads, then atomic reservation | Reads 3.3 and 5.1 ms; transaction 18.1 ms |
| 28 ms | Cached credential access | Less than 0.1 ms |
| 28–304 ms | Fireworks response headers | 276.5 ms |
| 304 ms | Response body normalization | Less than 0.1 ms |
| 305–310 ms | Persist terminal receipt | 4.9 ms |

- This call took 1,059.5 ms at the Cloud client. Its API handler took 309.6 ms and its authorizer handler took 0.8 ms.
- The X-Ray Lambda service envelopes show 7 ms for authorization, a 12 ms gap before API invocation, and 317 ms for the API invocation. The window from authorization service start to API service end was 336 ms.
- The remaining 723.5 ms lies outside that observed server window. It includes the client/proxy/network path and gateway processing before authorization or after the API invocation. The available traces cannot split those pieces per request.
- Nested dependency durations are inclusive. Do not sum receipt claim and its child reads and transaction.

## Replay and transport results

| Check | Calls | Cloud client | API handler |
| --- | --- | --- | --- |
| Python exact replay | 6 | 284–924 ms | 6.2–9.3 ms |
| curl exact replay | 3 | 290–327 ms | 6.7–42.9 ms |
| Blocked input | 1 | 312.6 ms | 4.2 ms |
| Invalid envelope | 1 | 309.0 ms | 4.1 ms |
| Missing token | 1 | 230.0 ms | Gateway rejection; no Lambda invocation |

- Replays made no Fireworks call. The 42.9 ms curl replay spent 31.8 ms in admission and 10.7 ms in receipt lookup.
- The slowest replay took 923.9 ms at the client, but its observed Lambda service sequence took 35 ms. Its API handler took 8.35 ms and its authorizer handler took 0.94 ms.

| curl connection sample | New connections | DNS lookup | TCP connected | TLS ready | First response byte | Complete |
| --- | --- | --- | --- | --- | --- | --- |
| First | 1 | 0.3 ms | 0.7 ms | 29.9 ms | 326.5 ms | 326.7 ms |
| Reused | 0 | Reused | Reused | Reused | 289.6 ms | 289.8 ms |
| Reused | 0 | Reused | Reused | Reused | 315.0 ms | 315.1 ms |

- Curl columns are cumulative offsets from each transfer's start. Connection measurements use the inherited Cloud proxy, so DNS and TCP timings describe that configured path. They are not direct origin-network measurements.
- The traced replay service windows were 31–68 ms. Their client time outside those windows ranged from 222 to 889 ms. Client latency remained variable even with connection reuse.
- Measure the same request IDs on an iPhone to determine device latency. This Cloud profile cannot assign its client/proxy delay to an iPhone or treat it as model execution time.

## Findings

- Lambda cold initialization did not contribute in this run.
- Warm application work outside Fireworks was about 31–35 ms for fresh turns. The initial cache refresh added work without a cold start.
- Fireworks dominated fresh-turn server time, particularly the longer Kimi reply.
- The variable client/proxy/network path accounted for a large part of measured end-to-end time, including slow replays that needed less than 10 ms in the API handler.
- No server change was deployed for this profiling assignment.
