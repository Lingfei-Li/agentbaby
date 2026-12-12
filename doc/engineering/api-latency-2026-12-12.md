# API latency measurements

- Measured the Oregon `agentbaby-dev` API on December 12, 2026, from 10:42 to 10:44 Asia/Shanghai.
- Used synthetic data, one temporary Cognito account, and sequential requests through the Cloud executor's configured network proxy. Deleted the Cognito account after the test.
- The deployed code includes the unsuffixed DeepSeek default from [PR #23](https://github.com/Lingfei-Li/agentbaby/pull/23). Seven separate HTTP functions serve the gateway. Their provisioned concurrency configurations are empty. The consolidated function in [PR #22](https://github.com/Lingfei-Li/agentbaby/pull/22) is awaiting its IAM prerequisite.
- Captured 32 application calls and six additional public network checks. The HTTP session reused connections. The first request to each function could encounter a cold environment.
- Client duration includes the response body. Lambda duration comes from CloudWatch REPORT entries. Matched each application sample to the single report for its function during that request's time interval. This matching uses time windows and assumes no overlapping request to the same function.
- Store the per-request results in the [measurement CSV](measurements/api-latency-2026-12-12.csv). Times in that file use UTC.

## Observed request times

| Request | Calls | Client median | Client range | Lambda median |
| --- | --- | --- | --- | --- |
| Health | 6 | 689 ms | 270–2,458 ms | 5.7 ms |
| Content manifest | 6 | 277 ms | 240–1,939 ms | 9.5 ms |
| Profile creation | 1 | 1,502 ms | One sample | 777.7 ms |
| Profile read | 6 | 334 ms | 316–766 ms | 14.9 ms |
| Household list | 4 | 327 ms | 302–338 ms | 13.8 ms |
| DeepSeek new turn | 1 | 1,755 ms | One sample | 1,109.5 ms |
| DeepSeek replay | 2 | 299 ms | 297–301 ms | 9.0 ms |
| Kimi new turn | 1 | 1,106 ms | One sample | 795.9 ms |
| Kimi replay | 2 | 281 ms | 266–297 ms | 8.8 ms |
| Blocked prompt | 3 | 296 ms | 290–330 ms | 5.7 ms |

- Every request had its expected status except the first manifest request. It returned `503 rate_limiter_unavailable`. The five subsequent manifest requests returned `200`.
- These sample sizes describe this run. They do not establish production p95 latency or a model speed ranking.

## Latency sources

| Layer | Evidence | Interpretation |
| --- | --- | --- |
| Lambda initialization | First reports for health, manifest, enrollment, and Pip include 102, 127, 141, and 124 ms of Init Duration. | Each separate function can pay initialization overhead. |
| First handler invocation | First health and manifest Lambda durations were 1,353 and 1,326 ms, excluding Init Duration. Subsequent warm health calls took 5–49 ms. | Initialization of the Lambda runtime accounts for only part of the first-request delay. |
| Rate-limit dependency | The first manifest response was `rate_limiter_unavailable`. The manifest handler returns immediately when DynamoDB admission fails. Health also awaits admission before returning its fixed response. | The failed manifest request spent its handler time in admission or its surrounding processing. That failure happened before content signing. Exact DNS, TLS, scheduling, and DynamoDB service components require spans. |
| Model attempt | New Pip turns took 1,109 and 796 ms inside Lambda. Replay took about 9 ms. | The additional work includes quota reservation, credential retrieval when needed, the Fireworks call, and recording the result. Current logs cannot divide those components. |
| Gateway overhead | Across three one-minute metric buckets, average Latency minus average IntegrationLatency was approximately 1.5, 40.8, and 1.6 ms. | Gateway and authorization overhead varies by bucket. These are aggregate differences, with matching sample counts, and do not identify an individual request. |
| Client-to-AWS path | Three fresh curl health requests took 270–310 ms. Reused connections took 243–253 ms. Fresh connection DNS/TCP/TLS reached completion in 15–21 ms. | There is substantial latency outside the warm handler. The Cloud proxy is part of this path. Measurements from an iPhone may differ. |
| Response download | Header-to-complete time was below 1 ms on most requests. The failed manifest took about 8 ms. | Response body transfer was a small portion of this run. |

- Lambda memory settings are 128 MB for manifest, 256 MB for enrollment and Pip, and 128 MB for health. REPORT peak memory during these samples was 26–29 MB. CPU sensitivity needs a controlled memory-size comparison.
- API Gateway access logging and detailed route metrics are disabled. The current Lambda logs expose overall duration and cold initialization.

## Further measurements needed

- Add a request correlation ID and bounded timing fields for rate-limit admission, receipt claim, credential lookup, provider headers and body, receipt completion, and total handler duration.
- Record only operation names, durations, status classes, cold initialization, and request identifiers. Keep prompts, model output, tokens, signed URLs, and personal identifiers out of profiling logs.
- Compare the same synthetic requests after the provisioned alias is ready, including its first real DynamoDB and Fireworks operations. Provisioning alone does not prove those connections are already established.
- Profile the iOS client with the same request IDs to measure its network and response-processing contribution.
