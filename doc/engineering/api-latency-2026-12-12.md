# Historical API latency baseline

- This historical baseline predates the provisioned API rollout in [PR #39](https://github.com/Lingfei-Li/agentbaby/pull/39). Use the [later per-stage profile](agent-turns-profile-2026-12-12-1545.md) for the current deployment.
- Measured the Oregon `agentbaby-dev` API on December 12, 2026, from 10:42 to 10:44 Asia/Shanghai.
- Used synthetic data, one temporary Cognito account, and sequential requests through the Cloud executor's configured network proxy. Deleted the Cognito account after the test.
- At measurement time, the deployed code included the unsuffixed DeepSeek default from [PR #23](https://github.com/Lingfei-Li/agentbaby/pull/23). Seven separate HTTP functions served the gateway without provisioned concurrency. The later consolidated rollout shipped in [PR #39](https://github.com/Lingfei-Li/agentbaby/pull/39).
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
| Model attempt | New Pip turns took 1,109 and 796 ms inside Lambda. Replay took about 9 ms. | The additional work includes quota reservation, credential retrieval when needed, the Fireworks call, and recording the result. The logs collected for this baseline did not divide those components. |
| Gateway overhead | Across three one-minute metric buckets, average Latency minus average IntegrationLatency was approximately 1.5, 40.8, and 1.6 ms. | Gateway and authorization overhead varies by bucket. These are aggregate differences, with matching sample counts, and do not identify an individual request. |
| Client-to-AWS path | Three fresh curl health requests took 270–310 ms. Reused connections took 243–253 ms. Fresh connection DNS/TCP/TLS reached completion in 15–21 ms. | There is substantial latency outside the warm handler. The Cloud proxy is part of this path. Measurements from an iPhone may differ. |
| Response download | Header-to-complete time was below 1 ms on most requests. The failed manifest took about 8 ms. | Response body transfer was a small portion of this run. |

- At measurement time, Lambda memory settings were 128 MB for manifest, 256 MB for enrollment and Pip, and 128 MB for health. REPORT peak memory during these samples was 26–29 MB. CPU sensitivity needs a controlled memory-size comparison.
- At measurement time, API Gateway access logging and detailed route metrics were disabled. The collected Lambda logs exposed overall duration and cold initialization.

## Follow-up status

- Completed request correlation and dependency timing, including DynamoDB, credential lookup, Fireworks, receipt handling, and guest authorization. [Tracing release](https://github.com/Lingfei-Li/agentbaby/pull/31) · [Tracing runbook](api-tracing.md)
- Completed API consolidation, provisioned concurrency, and startup warmup checks. [Latency release](https://github.com/Lingfei-Li/agentbaby/pull/39)
- Reprofiled the provisioned endpoint with matched request IDs and X-Ray timelines. [Current per-stage profile](agent-turns-profile-2026-12-12-1545.md)
- Device network and response-processing time still require an on-device profile with the same request IDs.
