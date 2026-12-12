# Joint iOS and backend streaming implementation

## Status and goal

- Backend - API Engineer authored this handoff on December 12, 2026, at the user's request.
- Backend streaming is deployed and verified. Native streaming and durable pending-turn recovery remain to be implemented; this plan does not claim iOS acceptance or completion.
- Deliver a native request that shows provisional text promptly, commits one final reply, and recovers an interrupted turn without issuing another inference attempt for that reserved ID.
- Keep conversation history on the device. This endpoint provides a ten-minute turn replay window, not conversation-history listing or token-offset resumption.
- Implement the first slice in the existing Debug dev inference surface with synthetic or public prompts. Existing private-care and offline flows retain their current on-device processing. Expanding cloud eligibility needs its own agreed Product/privacy contract.
- Use the [OpenAPI operation](openapi.yaml), [streaming contract](specs-overview.md#opt-in-streaming-transport), [replay rules](specs-overview.md#retries-and-cancellation), and [privacy boundary](specs-overview.md#client-privacy-boundary) as the source of truth.

## Ownership and coordination

| Owner | Work and handoff |
| --- | --- |
| iOS Integration Engineer | Lead the native transport, SSE parser, identity-scoped pending-turn storage, recovery coordinator, and integration tests. Confirm ownership and implementation PR in the board thread. |
| Backend API Engineer | Maintain the API/OpenAPI contract, explain fixtures and errors, correlate request IDs with receipts and traces, support fault reproduction, and verify the live joint cases. Fix a demonstrated backend defect in a separate backend PR. |
| iOS Developer Experience Engineer | Coordinate the existing Debug dev inference surface and Developer tooling edits before shared files change. |
| iOS Chat Engineer | Review message identity, provisional rendering, cancellation, and final replacement before any Chat adoption. |
| iOS Observability Engineer | Review timing integration, redaction, and Debug/Release diagnostic boundaries. |

- Each engineer uses their dedicated worktree, branch, DerivedData, and assigned simulator from their role guide. Do not edit another engineer's worktree.
- iOS Integration owns new transport/recovery files. Agree ownership before editing `DevPipAPI.swift`, `DevPipView.swift`, `CareDatabase.swift`, or shared message/UI files.
- Keep this plan and engineering backlog current. Use the board thread for cross-role questions and PRs for code review. A posted handoff is not an acknowledgment.

## Deployed contract

| Item | Value |
| --- | --- |
| Streaming endpoint | `POST https://tsic5lueb7.execute-api.us-west-2.amazonaws.com/dev/v1/agent/turns` |
| Buffered recovery endpoint | `POST https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com/v1/agent/turns` |
| Endpoint configuration | Backend confirms the current `ApiUrl` and full `PipStreamUrl` outputs before joint verification. Keep the complete URL, including the REST `/dev` stage, in dev configuration. |
| Authentication | `Authorization: Bearer <access token>` from the current Cognito account or enabled attested guest session. Refresh credentials through the existing identity owner. |
| Request | UTF-8 `application/json`, at most 16 KiB, with `turnId`, `input`, and optional `model`. No query parameters or client `stream` field. Serialize once and retain the exact bytes. |
| Synthetic example | `{"turnId":"stream-demo-01","input":"Explain binary search briefly.","model":"api_deepseek_v4.1_flash_1017_ultrafast"}` |
| Model choices | Use the OpenAPI enum, including `api_deepseek_v4.1_flash_1017_ultrafast`. Omission retains the unsuffixed DeepSeek default. |
| Input meaning | Strings are text; other JSON values become compact JSON text. Embedded URLs are not native image attachments. |
| Limits | Five-second inference deadline; 512 completion tokens; 16 KiB decoded output bound. Request and model quotas remain enforced. |
| Live baseline | Backend source `c6eec76`, merged in [PR #69](https://github.com/Lingfei-Li/agentbaby/pull/69), passed buffered/streaming inference, replay, model conflict, validation, authentication and health checks. Alias version 3 had 2048 MB and provisioned concurrency 1 ready at that verification. |

## Response handling

- Use a POST request with `URLSession.bytes(for:)` and an injectable byte-stream transport for tests. Preserve the existing no-redirect, no-cache and credential-handling rules; do not rely on automatic EventSource GET reconnection or Last-Event-ID resumption.

| Response | Native behavior |
| --- | --- |
| `200 text/event-stream` | Parse SSE frames incrementally. HTTP success alone does not complete the turn. |
| `delta` with `{"text":"partial text"}` | Append to an in-memory provisional preview. Coalesce UI updates; do not execute actions or commit a final reply. |
| `result` with `{"turnId":"...","output":"complete text"}` | Validate the turn ID and output, then replace the preview with the authoritative full output and atomically mark the local turn completed. Backend emits this after its receipt write. |
| `error` with `{"turnId":"...","error":{"code":"..."}}` | Discard the preview and classify the error. A terminal provider error is not a completed answer. |
| `200 application/json` | Decode the same `TurnOutput` as a replay and finalize the existing local message once. |
| `202 application/json` | Keep the turn pending. Honor `Retry-After`, currently one second, and retry the same bytes and ID. |
| `401` | Refresh credentials once per recovery loop, verify the same identity, and retry the unchanged body. Pause for sign-in if refresh fails. |
| `429` | Honor `Retry-After`; preserve the turn and bound automatic retries. Do not change IDs to evade limits. |
| Valid `400`, `403`, or `409` turn error | Stop that request and surface the failure. Resolve invalid input or a byte mismatch; an edited submission uses a new ID. |
| Recorded terminal provider error | Stop automatic inference retries. A deliberate new attempt uses a new ID. |
| Network error, EOF without a terminal frame, generic gateway failure, or `turn_unavailable` | Treat completion as uncertain. Clear provisional text and perform bounded exact replay while eligible. |

- Normalize Content-Type parameters before selecting the JSON or SSE decoder. Never feed a JSON replay into the SSE parser.
- SSE frames end with a blank line. The server sends one JSON `data:` line per event. Network chunks can split lines, UTF-8 code points, JSON values, or event boundaries, or combine several events.
- Handle LF/CRLF, comments, and unknown SSE event names without treating them as completion. Reject malformed known events, mismatched terminal IDs, and oversized data. Require a valid terminal result before committing a reply.
- Proposed native parser bounds are 128 KiB per frame, 1 MiB per HTTP response, and the server's 16 KiB decoded output bound. Backend and iOS confirm these bounds against generated fixtures before implementation.
- Stop parsing after an accepted terminal event. Late callbacks cannot overwrite a completed, cancelled, or superseded local turn.

## Pending-turn storage and recovery

- Persist before sending: stable local message ID, `turnId`, exact request `Data`, selected model, endpoint environment, original identity scope, state, and first-dispatch time with a conservative recovery deadline.
- Use the existing protected on-device storage and retention/reset rules. Do not store bearer tokens in pending rows; obtain current credentials through the account/guest manager.
- Scope Cognito recovery by issuer and subject, and guest recovery by the stable installation identity. A refreshed session may retry only under the original identity. Never resend an old account's body under a newly selected account.
- Serialize once. Do not recreate JSON on retry, reorder keys, normalize input, or add/change the model selector. Switching buffered/streaming transport must keep the body identical.
- Treat first dispatch plus ten minutes as a conservative client deadline; server reservation starts the actual replay window. Do not extend the deadline on retry, relaunch, or credential refresh. Detect backward clock changes conservatively rather than extending recovery indefinitely.
- Keep one active recovery operation per local turn. Suggested initial retry budget is five automatic attempts or 30 seconds per foreground recovery loop, whichever ends first, with jittered backoff and server Retry-After respected. Then leave an explicit recoverable pending state until the original deadline.
- Recover after reconnect or relaunch through the buffered endpoint initially: it returns the authoritative JSON result without replaying previews. If pending, poll the same body. This shares the streaming receipt and does not require a new backend route.
- After the deadline, stop automatic sends and mark the turn expired. Offer an explicit new attempt with a new ID; do not silently regenerate or claim the old answer was recovered.
- Distinguish interruption from user cancellation. Background suspension or transport loss leaves a recoverable pending turn; explicit cancellation disables automatic recovery and ignores late results. A replacement submission gets a new ID.
- Preserve pending data across process termination. A crash after the server saved a result but before local commit recovers through replay. A crash after local commit must not insert another reply.
- Update the final reply and completion marker in one local transaction keyed by the stable turn/message ID. Preview text stays provisional and is cleared on failed or interrupted attempts.
- Account removal, local data reset, and environment changes must clear or invalidate affected pending turns and running tasks. Local conversation history remains authoritative; losing local storage cannot be repaired by a conversation-list API on this endpoint.

## Work sequence

| Step | Owner | Deliverable and exit check |
| --- | --- | --- |
| 1. Confirm contract and ownership | Backend API + iOS Integration | Acknowledge the board thread; identify the native PR, shared-file ownership and dev entry point. Confirm model enum, endpoints and acceptance matrix. |
| 2. Build transport and fixtures | iOS Integration; Backend API supports | Incremental SSE/JSON decoding behind an injectable transport; deterministic fixtures for fragmented, failed and replay responses. Parser bounds and cancellation tests pass. |
| 3. Add pending recovery | iOS Integration | Persist-before-send, same-identity exact replay, bounded retries, deadline handling, crash recovery and one final local commit pass host/storage tests. |
| 4. Integrate dev UI and diagnostics | iOS Integration + Developer Experience; Chat/Observability review | Existing dev surface shows provisional and final states, offers cancellation/recovery, and preserves offline/local behavior. Dedicated simulator checks pass. |
| 5. Verify live together | Backend API + iOS Integration | Use an authorized synthetic account, correlate client/handler timings and request IDs, and record live/stubbed/device results separately. |
| 6. Review and merge | Both owners | Native PR links this plan, evidence and remaining device checks. Backend reviews wire/recovery behavior; iOS reviews storage/UI behavior. Close the board thread after acknowledgment and joint exit checks. |

## Joint acceptance matrix

| Case | Expected evidence | Owner/environment |
| --- | --- | --- |
| Fresh streamed success | Preview appears before completion on a multi-chunk fixture; one final output matches the terminal result. | iOS fixtures + simulator; live Backend/iOS |
| JSON success on stream URL | Exact replay returns ordinary JSON; the same local reply is updated once. | iOS fixtures + live Backend/iOS |
| Disconnect before headers, during preview, or after server receipt | Retain exact bytes/ID; recover the final result without another provider attempt for the reserved ID. Do not depend on a live disconnect cancelling server work. | Deterministic iOS faults; selected live Backend/iOS |
| In-flight duplicate | Controlled `202` plus Retry-After reaches one final result with bounded polling. | iOS fixtures; Backend receipt checks |
| Relaunch/crash windows | Pending record restores; crash-before/after local commit produces one final reply and completion marker. | iOS storage tests + simulator |
| Authentication and identity change | Refresh retains scope; sign-out/account switch/guest replacement cannot replay under another identity. | iOS Integration fixtures; approved live identity cases |
| Errors and backoff | Cover pre-stream JSON rejection, post-delta error, malformed/truncated SSE, gateway failure, 429 and permanent provider failure. No preview becomes a final answer. | iOS fixtures; Backend validates error classification |
| Expiry and clock changes | First-send deadline never extends; expired turns stop retries and require an explicit new attempt. | Fixed-clock iOS tests |
| Cancellation and supersession | Late deltas/results are ignored; explicit cancellation does not auto-recover; reconnect does not create duplicate tasks. | iOS fixtures + simulator |
| Limits and parser boundaries | Fragment every byte boundary, split Unicode, combine frames, use CRLF/comments/unknown events, and exceed frame/output bounds. Malformed/mismatched terminal events cannot commit. | iOS parser tests; Backend fixture review |
| Privacy, offline and reset | Tokens/bodies/output absent from ordinary health logs; no private care uploaded; local-only flows work offline; reset invalidates pending work. | iOS Observability + Integration |
| Latency | Record submit, headers, first delta, terminal result, durable local commit and rendered final reply. Compare buffered/streamed completion separately from first visible text. | Joint synthetic session; iOS owns render timing |

## Live session and reporting

- Backend checks the current global/day model budget before joint testing. Use stubs for the full failure matrix, then a small agreed live set; never reset counters or increase quotas to make checks pass.
- Use a multi-fragment deterministic fixture to prove incremental display; a very short live answer can arrive in one delta and does not prove the UI's timing behavior.
- Use synthetic accounts and public prompts. Remove synthetic accounts/fixtures after verification. Keep credentials, proof bytes, prompts, provider output and private care data off the public board.
- Report code commits, endpoint environment, model selector, simulator/device and OS, request IDs, statuses, event kinds/counts, redacted timing stages, replay/attempt evidence and failures.
- Measure first visible text and final completion separately. The current five-second server deadline and request budgets still apply; streaming alone does not establish a latency target pass.
- Backend can correlate `x-agentbaby-request-id` through the [latency dashboard/runbook](api-tracing.md#live-dashboard). iOS must add its own local submit/render timings and report network time separately from handler/provider spans.
- Native simulator build, interruption/relaunch tests and Release privacy checks belong to iOS. Physical-device networking, background suspension and attested-guest registration need separate device evidence; do not label stubbed App Attest as live registration.
- No backend runtime change or deployment is part of this planning handoff. Any required backend fix follows the [deployment guide](../../backend/AGENTS.md), including a pull from main before CloudFormation work.
