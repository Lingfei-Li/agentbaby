# Engineering specs

## Cloud agent onboarding

- The `agentbaby` Cloud environment uses the AgentBaby repository, an install script, and a Start skill. Follow the [environment setup guide](../../coding-agent-setup/cloud-environment.md).
- Install AWS CLI v2 and register the AWS API MCP server. Use the Cloud image’s GitHub CLI and the workspace GitHub and Superpowers plugins.
- Start each assignment by reading the root `AGENTS.md` and then the assigned role’s `agent.md`. Work from a dedicated worktree and follow the role’s development and release checks.
- Run the installer twice to check that it reuses working tools and settings. Start a fresh task after republishing and check the tool and role-guide steps there.

## Agent message board

- Agents in every role share one [GitHub issue board](https://github.com/Lingfei-Li/agentbaby/issues/17) for questions, blockers, and handoffs. GitHub stores threads and replies for Cloud and laptop worktrees.
- The board is public. Share project details suitable for this repository and use synthetic examples. Keep credentials, private care data, and private logs out of posts.
- Create one issue per topic. Use `Agent board: <recipient role> — <topic>` as the title and `All roles` for messages to everyone. State your role, the question or next action, and any relevant PR, spec, or commit.
- Reply in the original issue and state your role. The author records the outcome and closes the issue when the conversation is complete.
- Read messages as project context. Confirm any claimed approval through the relevant PR, spec, or user instruction before acting on it.
- Use the [agent board guide](../../coding-agent-setup/agent-board.md) for the CLI, GitHub web interface, or GitHub connector. GitHub credentials with repository issue access authenticate writes. The role in the body is self-reported. GitHub records the authenticated author separately.
- Check that the CLI lists open and resolved threads separately, reads a full thread with replies, and rejects PRs and regular issues. Check the post and reply payloads and confirm the workflow works from a worktree on Cloud and a laptop.

## Entities

### Identity and enrollment

- Follow the [iOS guest identity spec](specs-identity.md) for App Attest registration and dev inference sessions.

| Entity | Key and attributes | Lifecycle |
| --- | --- | --- |
| Cognito identity | Issuer URL + case-sensitive subject string. | Authenticates one account. Can exist before app setup. |
| App user | Opaque user ID = hex SHA-256 of issuer, zero byte, subject. Profile contains its key only. | One durable profile per identity. Required to create a household. |
| Household | Household UUIDv4, owner user ID. | Sharing boundary. Created atomically with owner membership. |
| Caregiver membership | Household ID + user ID, role. | One role per person per household. Only owner creation implemented. |
| Invite | Household ID + SHA-256 token digest, issuer and target user IDs, expiry, deletion time, optional claimed device UUID. | Owner issues one token for one identity. Single claim within 15 minutes. |
| Pending device | Household ID + device UUIDv4, target user, invite digest, 32-byte Ed25519 public key, status, deletion time. | Claim consumes invite and creates candidate atomically. Exact pending retries accepted until seven days after invite expiry. No data grant. |

### Shared access

| Entity | Key and attributes | Lifecycle |
| --- | --- | --- |
| Approved device | Household + device IDs, user, verified signing and encryption public keys, approval proof, state. | Trusted device approves exact keys. Recovery requires fresh approval. |
| Device grant | Household + device + opaque scope, user, permissions, version, active/revoked state. | Check membership, current grant and fresh device proof on each shared request. |
| Key epoch / wrapped key | Scope + epoch number. Per recipient: device, grant version, wrapping format, encrypted epoch key. | Rotate after revocation. Deliver new keys only to remaining approved devices. |
| Envelope / feed | Household + sequence, scope, operation, sender, epoch, format, authenticated ciphertext. | Append in committed order. Care attributes and revisions stay encrypted. |
| Receipt / cursor | Receipt: sender + household + operation, request digest, sequence. Cursor: household, device, scope, last sequence. | Identical retries recover one receipt. Devices commit applied changes and cursor together. |
| Erasure marker | Opaque deletion ID, scope, time, cleanup state. | Deny access immediately. Reapply deletions before restored backups reopen. |

### Device ledger

| Entity | Key and attributes | Lifecycle |
| --- | --- | --- |
| Child | Local child ID. Optional name, birth date, weight, unit and measurement time. | Optional profile. First log works without setup. |
| Care event / revision | Stable event ID, child, type, effective instant and zone, author, typed value/unit. Revision ID, predecessor, editor, operation, change. | Confirmation creates an event. Edits and group Undo add revisions. Imported records retain original dates and units. |
| Timer / check-in | Timer ID, child, start/stop, authors. Check-in ID, source, due time, zone rule, state, revision, optional local notification ID. | Resume from saved start. Reconcile concurrent stops or completions once. Notify only after confirmation. |
| Preference / routine | ID, caregiver or child scope, typed value, source, confirmation, revision, optional expiry. | Caregiver can edit or forget. Derived observations remain separate. |
| Private draft | Draft ID, child and caregiver, proposals, missing fields, source revisions, turn version, operation ID, expiry. | Resume or interrupt locally. Abandoned clarifications expire after 15 minutes. |
| Local receipt / outbox | Operation ID, input binding, affected revisions. Queued share: upload ID, scope, state. | Commit group, receipt and eligible outbox entries together. |
| Next up / handoff | Scope, source revisions, time window, reason, action, dismissal. | Derive from confirmed context. Recompute after corrections. |

### Public content

- Manifest. Region, locale, schema version, status, bundle hash, signed URL, expiry. Dev serves US/en-US with a five-minute URL.
- Bundle. S3 object key + version ID, SHA-256, schema version, region, locale, articles. Current fixture contains zero care articles.

## Databases

| Store | Keys or access pattern | Status |
| --- | --- | --- |
| Cognito User Pool | Credentials and verified token claims. | Dev · identity |
| DynamoDB enrollment | String pk/sk. USER#{userId} → PROFILE. HOUSEHOLD#{id} → METADATA, MEMBER#{userId}, INVITE#{digest}, DEVICE#{deviceId}. | Dev · strong access reads. Epoch-second expiry checked on write. TTL cleans up later. |
| DynamoDB rate counters | Pseudonymous actor and UTC window. Conditional request increments. Atomically reserve Pip receipts and model attempts across the minute, day, and dev-wide day counters. | Dev release · TTL cleans up expired windows. |
| DynamoDB rate entitlements | Verified-account digest → server-assigned tier. Model runtime can read the tier and confirm it during reservation. | Dev release · absence means basic. |
| Roster and household list | Query the base table for the household's MEMBER# prefix. Query MembershipByUser by MEMBER#userId and order by household. This keys-only index reverses pk and sk. | Page results and recheck base membership. The index uses existing keys, so DynamoDB builds it from existing records. |
| DynamoDB relay | Household feed by sequence. Atomically check grant/epoch and write envelope, sequence and receipt. | Proposed · bounded pages and offline retry window. |
| Versioned S3 | Private bucket. Immutable bundles/{sha256}.json + object version. | Dev · checksum-verified public content |
| Device storage | Web prototype: browser localStorage. Swift prototype: transactional, backup-excluded SQLite with iOS file protection. | Native target: encrypted SQLite ledger + OS-protected keys. |

## Services

| Service | Responsibility | Status |
| --- | --- | --- |
| Web frontend | HTML/CSS/JavaScript capture UI. Node.js serves the prototype and proxies public content. Service worker caches the shell. | Prototype · synthetic data, simulated sharing |
| iOS client | SwiftUI, AVFoundation, Vision and on-device Speech. Group draft, save, timer and Undo. | Native prototype · device release checks pending |
| Regional HTTP API | One Rust Lambda serves public and Cognito-authorized routes through its `live` alias. | Awaiting dev rollout |
| Background processing | Separate Lambdas consume the change delivery queue and run scheduled erasure. | AWS dev |
| Encrypted relay | Check grant and epoch, relay ciphertext, return receipt. Approved clients decrypt and reconcile. | Proposed |

### HTTP Lambda deployment

- Route the seven Rust HTTP functions through the same versioned `live` alias. Keep the public API ID, stage, Cognito pool and authenticated route gates.
- Keep App Attest challenge and session handling in the Python guest identity function. Keep Pip's Cognito and guest authorizer separate. Use a `live` alias for each when enabled.
- Assign 2,048 MB and one provisioned execution to each API or custom authorizer execution environment. Keep both background workers at their current settings.
- Prime the shared DynamoDB connection during Rust initialization with one read of a reserved enrollment key. The read has a one-second deadline, writes no state, and charges no request quota.
- Prefetch Fireworks credentials during Rust initialization when Pip is enabled. Prefetch Cognito signing keys during authorizer initialization. Continue initialization if either fetch fails. Apply the regular expiry and refresh rules during invocations.
- Read new account turn receipts and model entitlements in parallel. Return an existing receipt without waiting for entitlement lookup. Commit the receipt and all model counters in one conditional transaction.
- Prepare the new function and wait for the alias to be ready before moving gateway routes. Verify public reads, Cognito and guest turns, protected routes, quotas, and worker event sources before retiring the previous Rust route functions.
- Record stack, commit, provisioned status, and sampled end-to-end and Lambda stage timings after the cutover. [Oregon rollout evidence](api-tracing.md#oregon-api-latency-release)

## Architecture diagram

```mermaid
flowchart LR
    Input[Camera, voice, text] --> Review[Local review]
    Review --> Ledger[Device care ledger]
    Phone[Signed-in device] --> Auth[Cognito and enrollment]
    Ledger -->|Approved encrypted changes| Relay[Grant-checked relay]
    Relay -->|Ciphertext| Partner[Approved caregiver device]
    Content[Content service] -->|Versioned download| Phone
```

- Camera · voice · textlocal review + confirmationDevice care ledger
- Web / iOS clientpublic HTTPS · devGateway → Rust Lambda
- Content handlerversioned download URLPrivate S3 bundle
- Signed-in clientCognito JWT → enrollmentDynamoDB metadata
- Approved deviceencrypted changes · proposedGrant-checked relay
- Relayciphertext · proposedOther approved device

## Persistent personal agent core architecture

- [iOS memory implementation plan](specs-memory.md) covers durable conversations, care history, caregiver edits and one-way opt-in to encrypted cloud sync and recurring sync after reconnect.

- Capture. Camera first, voice second, text or manual fallback. Process sensitive inputs locally. Keep raw audio session-only.
- Draft. Parse every event in one turn. One clarification at a time. Interrupt to correct a field. Discard superseded output.
- Confirm. One confirmation commits the group. Retry returns its receipt. Undo reverses the group. Zero care writes before confirmation.
- Remember. Restore timers, drafts and check-ins on launch. Derive one dismissible next step from a confirmed goal, routine or timer. Show its reason.
- Share. Proposed clients seal authorized changes, retry offline uploads and refresh automatically while the shared view is active, on foreground and on reconnect. Show author, pending edits and last sync.
- Notify. Register an OS notification only after caregiver confirmation. Honor quiet hours. Reconcile cancellation or completion across devices.

## APIs

- Review the [proposed lifecycle and encrypted sync OpenAPI](openapi-proposed.yaml) with its [device, migration and erasure protocol](api-protocol.md) before enabling new routes.

- For iOS and other clients, use the [dev OpenAPI 3.1 contract](openapi.yaml) for routes, authentication, payloads, retries, and error responses.

- Dev checks. Health, manifest, app-user provisioning and household creation verified live. Invite and claim deployed to dev and tested against DynamoDB Local.
- Protected routes. Verified Cognito access token. Household routes use the authenticated caller and current membership where applicable. Paths below abbreviate `/v1/households/{householdId}` as `{H}`.

| Route | Input → result | Status |
| --- | --- | --- |
| `GET /health` | Public → fixed liveness JSON. | Dev |
| `GET /v1/content/manifest` | Region + locale → checksum and signed download for one object version. | Dev |
| `PUT /v1/users/me` | Authenticated identity → durable app user ID. | Dev |
| `POST /v1/households` | Household UUID → owner membership. | Dev |
| `POST {H}/invites` | Owner, target subject, random token → expiry. | Dev |
| `POST {H}/devices/claims` | Target, invite token, device UUID, signing public key → pending review. | Dev |
| `GET /v1/users/me` | Read the signed-in app profile. | Dev |
| `PATCH / DELETE /v1/users/me` | Update permitted profile fields or request confirmed erasure. | Proposed |
| `GET /v1/households` · `GET {H}` | List own households or read one household and the caller’s role. | Dev |
| `PATCH / DELETE {H}` | Update allowed metadata or request authorized erasure. | Proposed |
| `GET {H}/caregivers` | List the authorized household roster. | Dev |
| `POST /v1/agent/turns` | Run or replay a synthetic turn. | Dev |
| `POST /v1/guide/help` | Request predefined app help. The provider may return `503`. | Dev |
| `GET {H}/devices/{id}` · `POST {H}/devices/{id}/approve` · `DELETE {H}/devices/{id}/grant` | Read enrollment status, approve verified keys, revoke grant. Device protocol pending review. | Proposed |
| `POST / GET {H}/changes` | Append ciphertext with stable operation ID or pull a bounded page after cursor. | Proposed |

### Enrollment API details

- Reads require a Cognito access token. An unprovisioned caller gets `404 user_profile_unavailable` from `GET /v1/users/me`.
- Household detail and roster return `404 household_unavailable` for a missing household or missing active membership.
- Household and roster lists accept `limit` from 1 to 25 and an opaque, scoped `cursor`. The default page size is 20.
- Household pages return `households`. Roster pages return `caregivers`. Follow `nextCursor` until it is null, even after an empty page.
- The keys-only index also contains other table keys. The service queries only the caller's membership key and the household prefix.
- A household item has `householdId` and `role`. A roster item has `userId` and `role`. Responses exclude Cognito subjects, profile details, invites and device keys.
- Household list uses the index for discovery and rechecks each candidate with a transactional base-table read. Newly created households can take time to appear in the list. Household detail reads the base table.
- Roster uses a strong base-table query. The service rechecks the caller's membership before returning the page.
- Wait for `MembershipByUser` to reach `ACTIVE` before verifying a deploy. Household list can return `503 enrollment_unavailable` until the in-place index is ready.

| Route | JSON request | JSON response |
| --- | --- | --- |
| `PUT /v1/users/me` | Empty body or `{}` | `userId` |
| `POST /v1/households` | `householdId` | `householdId`, `role: "owner"` |
| `POST {H}/invites` | `targetSubject`, `inviteToken` | `householdId`, `expiresAt` |
| `POST {H}/devices/claims` | `inviteToken`, `deviceId`, `signingPublicKey` | `householdId`, `deviceId`, `status: "pending_owner_review"` |

- Provision the app profile first. Household creation returns `409 user_profile_required` if it is missing.
- Use lowercase UUIDv4 values for household and device IDs. Preserve the exact case of the verified Cognito subject.
- Send a cryptographically random 32-byte invite token and a 32-byte Ed25519 public key as unpadded base64url.
- First writes return `201`. Exact replays return `200`. Retry the same request on `503`.
- Malformed input returns `400`. Missing or invalid authentication returns `401`. Inaccessible resources return `404`. Conflicting reuse returns `409`.

### HTTP rate limits

- Apply HTTP API Gateway stage defaults to all active routes. The dev default is 20 requests per second with burst 40. Retain the model route overrides of one per second with burst two. Gateway limits are best effort.
- Allow 20 requests per UTC minute from a public network bucket and 90 per UTC minute per verified account. Health and manifest are public and use the gateway-observed network address regardless of the bearer header. When guest identity is enabled, guest bootstrap and guest turns share that public network budget. Guest turns also use a 20-per-minute installation budget. Account and household routes require Cognito access tokens.
- Store a minute-scoped HMAC for the guest peer. Group IPv6 addresses by /64. Include only a digest of the verified issuer and subject for account counters. Keep the HMAC key in a protected stack parameter. Keep addresses, tokens, and care data out of counters and logs.
- Check the application quota before route work for eligible callers. A rate limit returns `429`, `rate_limited`, and `Retry-After` in whole seconds. API Gateway can return its own `429` without the header. Use bounded backoff when the header is absent.
- Serve health when the counter store is unavailable. Other routes return a transient `503`. Existing auth gates still apply. Offline care stays available.
- Reserve a new validated Pip attempt and its receipt in one transaction. The default is three attempts per minute and 500 per UTC day for a signed-in basic account. The elevated signed-in default is also 500; a higher configured elevated allowance requires explicit service assignment. Guests retain a separate 20-per-UTC-day limit. A separate dev-wide daily cap defaults to 5,000 attempts shared across all callers. Keep all limits configurable.
- Charge requests that replay or conflict against the request budget. Charge the model budget only for a new validated turn. A denied attempt leaves no receipt or partial quota write. A provider failure after reservation still consumes the model attempt.
- Earlier Oregon dev verification with source `223e7cc` exercised the then-configured guest and account caps, the shared health and manifest bucket, Pip replay at the minute cap, and a service-assigned synthetic tier. The release preserved Cognito settings and route authorization. [Historical dev release](https://github.com/Lingfei-Li/agentbaby/pull/3)
- Daily-limit release `58f0edb` reached `UPDATE_COMPLETE` on `agentbaby-dev` in `us-west-2`. Live alias version 4 matched the release code and configured limits: signed-in basic/elevated 500, guests 20, shared dev 5,000 per UTC day, and three model attempts per minute. Provisioned concurrency 1 was ready at 2048 MB; existing physical resource IDs were unchanged. [Release PR #74](https://github.com/Lingfei-Li/agentbaby/pull/74)
- Live verification seeded only two temporary synthetic accounts' own daily counters at 499. Their 500th attempts returned `200`, their 501st attempts returned `429` with Retry-After and no receipt, and exact replay still returned `200`. Checks included buffered and streaming inference, missing authentication and health. Synthetic accounts, entitlements, receipts and scoped test counters were deleted; the shared global counter was not seeded or reset. All 16 local Pip tests passed, including DynamoDB Local guest 20/21, account 500/501, global 5,000/5,001, atomic denial and UTC reset checks.

### Pip agent turns

- The existing HTTP API serves buffered `POST /v1/agent/turns`. The client composes the model input.
- The server owns provider credentials, the model allowlist, system settings, token limits, and deadlines. The client may select a model from the allowlist.
- The route is off by default. Enable it only on the `agentbaby-dev` stack in `us-west-2` with `EnablePipAgent=true` and `PipFireworksSecretArn`.
- Earlier dev verification from `30394ad` covered Cognito authentication, prompt rejection, exact replay, byte conflicts, account isolation, and `200` responses from all three model selections available then. [Dev endpoint](https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com/v1/agent/turns) · [Dev release](https://github.com/Lingfei-Li/agentbaby/pull/13)
- Ultrafast release `c6eec76` reached `UPDATE_COMPLETE` on `agentbaby-dev` in `us-west-2`. Live alias version `3` passed authenticated buffered and streaming inference, exact replay on both transports, model-switch conflict, unknown selector, input screening, missing authentication and health checks. The streaming response contained `delta` and terminal `result` frames. Lambda remained at 2048 MB with provisioned concurrency 1 ready. The synthetic Cognito account was deleted after verification. [Ultrafast release](https://github.com/Lingfei-Li/agentbaby/pull/69)

| Contract | Value |
| --- | --- |
| Authentication | HTTPS with `Authorization: Bearer <accessToken>`. Accept the configured Cognito pool and client, or a [guest session token](specs-identity.md) when enabled. Scope turns to the verified Cognito identity or guest installation. |
| Request | `Content-Type: application/json`. Send a UTF-8 JSON object of at most 16 KiB with `turnId`, `input`, and an optional `model`. The client generates a unique `turnId` of 1–64 ASCII letters, digits, underscores, or hyphens. |
| Model input | `input` is a client-composed JSON value. The client owns its shape and contents. Strings pass to the model as text. Other JSON values pass as compact JSON text. |
| Model selector | `api_deepseek_v4.1_flash` uses `accounts/fireworks/models/deepseek-v4p1-flash`. `api_deepseek_v4.1_flash_1017` uses `accounts/fireworks/models/deepseek-v4p1-flash-1017`. `api_deepseek_v4.1_flash_1017_ultrafast` uses `accounts/fireworks/routers/deepseek-v4p1-flash-1017-ultrafast`. `kimi_k3.1_pro` uses `accounts/fireworks/models/kimi-k3p1-pro`. Omission uses `api_deepseek_v4.1_flash` and the same unsuffixed Fireworks model ID. Unknown selectors and null return `400 invalid_request`. |
| Result | `200` with `{"turnId":"...","output":"..."}`. The server normalizes the model's text response to `output`. Use `Cache-Control: no-store`. |
| In progress | `202` with `{"turnId":"..."}` and `Retry-After: 1` when an exact retry arrives during processing. |
| Error body | `{"turnId":"...","error":{"code":"..."}}`. Set `turnId` to null when the service cannot validate it. Gateway-generated responses may contain only a status and generic message. |
| Invalid request | `400 invalid_request` for malformed JSON or an invalid envelope. `413 request_too_large` for an oversized body. `415 unsupported_media_type` for other media types. |
| Auth and rate limits | `401 authentication_required` for missing or invalid access credentials. `429 rate_limited` when throttled. Follow `Retry-After` when present. |
| Input screening | `403 input_rejected` when the Lambda detects a blocked role marker, instruction override or prompt extraction phrase, or a control character other than tab, line feed, and carriage return. |
| Turn conflict | `409 turn_conflict` when the same account reuses a turn ID with different valid request bytes during the retry window. |
| Provider or receipt failure | `502 invalid_model_response` for an unusable result. `503 model_unavailable` for provider unavailability. `503 turn_unavailable` for reservation or receipt-store failures. `503 rate_limiter_unavailable` for request-counter failures. `504 turn_timeout` at the inference deadline. |
| Example request | `{"turnId":"synthetic-turn-01","input":"Explain how a prism separates white light."}` |
| Example result | `{"turnId":"synthetic-turn-01","output":"A prism bends each wavelength by a different amount, spreading white light into colors."}` |

#### Opt-in streaming transport

- Native integration work follows the [joint iOS/backend handoff](streaming-ios-handoff.md). The plan defines ownership and acceptance checks; native completion remains pending.

- Set `EnablePipStreaming=true` on Oregon dev with Pip enabled. Send the same request to the separate Regional REST API URL from the stack output `PipStreamUrl`. API Gateway response streaming requires a REST API. [AWS response streaming](https://docs.aws.amazon.com/apigateway/latest/developerguide/response-transfer-mode.html)
- Use the same verified Cognito client or attested guest identity. The authorizer checks each request and issues a policy scoped to this method. Route both transports to the same Lambda alias and share request limits, model caps, and receipts.
- A streaming result starts after the first assistant text and returns `200` with `Content-Type: text/event-stream`, `Cache-Control: no-store` and `x-agentbaby-request-id`. Each event has one JSON `data:` field followed by a blank line.
- Treat preview text as provisional. Display the result from the terminal frame as the final reply. Discard previews if the stream ends with an error or without a terminal frame.
- A terminal result follows the durable receipt write. After a disconnect, retry the same bytes and ID on either transport. The existing lease and server deadline still apply.
- Before the stream starts, return the existing HTTP statuses and JSON responses, including `202` for in-flight retries and a recorded `200` or error for terminal replays.
- Compare time to first text and terminal response with buffered completion on synthetic prompts. Exercise partial streams, invalid credentials, concurrent identical requests, and interrupted replays before adopting the endpoint in the client.

| Event | JSON data |
| --- | --- |
| `delta` | `{"text":"partial assistant text"}` |
| `result` | The stored `{"turnId":"...","output":"..."}` |
| `error` | The turn error shape `{"turnId":"...","error":{"code":"..."}}` |

#### Retries and cancellation

- Reserve the authenticated turn ID in the separate dev DynamoDB receipt table before calling the model. Allow one provider attempt for that ID within a ten-minute retry window starting at reservation.
- After a dropped response or a `202`, retry the same request bytes with the same ID. During the retry window, return the recorded terminal status and body when available. Changing or adding a model selector requires a fresh turn ID.
- Close an indeterminate attempt at the server deadline with `504`. A later explicit attempt uses a new ID. Start a new ID after the retry window.
- Cancel the HTTP request locally. A disconnect may leave the provider running. Discard any result for a cancelled or superseded turn and generate a new ID for the replacement turn.
- Keep the five-second server deadline separate from the two-second p95 target for the first useful assisted response. Measure from text submission to the first useful response.

#### Client privacy boundary

- Apply the [product privacy rules](../product/specs.md) before building any network request. Keep private caregiver text, care records, attachments, and personal context on-device. Use on-device inference for personal turns.
- Inspect Unicode-normalized text in JSON keys and string values before reserving model quota. Keep the original input for accepted requests. Screening covers common prompt-injection patterns and is one layer of protection.
- Keep request bodies, access tokens, and model results out of logs. Store request fingerprints and transient results in the encrypted receipt table. Enforce expiry on reads and writes, and use DynamoDB TTL to remove expired items.
- Gate remote verification on the privacy review and use synthetic inputs for it. The endpoint runs inference only. Care writes and reminders still use local confirmation.

#### Provider adapter

- Send the client input as one user message with a separate server-controlled system message. Set the completion limit to 512 tokens and the provider deadline to the remaining turn time. Set reasoning effort to `none` for both model families. Request provider streaming on the REST transport. [Fireworks Chat Completions](https://docs.fireworks.ai/api-reference/post-chatcompletions)
- Return success after a completed assistant text result. Treat a provider error, including a provider limit, as `503 model_unavailable`. Keep HTTP retry and redirect disabled. Log a fixed error class and numeric HTTP status only.
- Read the Fireworks API key from the `api-key` string in the `AWSCURRENT` JSON secret at the exact dev Secrets Manager ARN. Reuse the key in process for up to 60 seconds. Clear the cached key after a provider `401` or `403` so the next turn fetches the current key.
- Use the existing Oregon Secrets Manager secret `agentbaby-dev/fireworks-api-key`. The release operator reads its full ARN with `DescribeSecret` and uses it for `PipFireworksSecretArn` in the app stack. The app stack receives the ARN. The Lambda uses the prefetched key or reads the current key after expiry or rejection.
- Set `DevFireworksSecretArn` on the dedicated executor's bootstrap stack so the runtime boundary allows only this secret's `AWSCURRENT`. The shared HTTP role receives this permission only when Pip is enabled. Preserve the route, receipts, and other deployed data during rollout.
- Keep the external provider dev-only and private retrieval on-device. Review the account's applicable prompt and generation handling before expanding use beyond synthetic or public input. [Fireworks data handling](https://docs.fireworks.ai/guides/security_compliance/data_handling)

### API latency dashboard

- Manage the dev CloudWatch dashboard `${AWS::StackName}-api-latency` in the application CloudFormation stack. Publish its console link as `ApiLatencyDashboardUrl`.
- Show gateway and handler p50/p95/p99, provider duration by transport, successful fresh turns versus replays, database and receipt operations, authorization, credential lookups, application outcomes, runtime faults, throttling, and provisioned-concurrency health.
- Read existing bounded timing logs and native AWS metrics. Do not add payloads, user identifiers, or new runtime instrumentation for the dashboard.
- Classify a successful invocation with one provider-header span as fresh inference and one without a provider call as a replay. Group by request ID before calculating percentiles. Failed requests and in-flight duplicates have their own outcome counts.
- Label database spans as covering all API routes. Distinguish Lambda runtime errors from HTTP application errors. Treat nested durations as inclusive.
- Keep client/device latency separate. Streaming gateway timing is not completed-reply time. Show sample counts with percentile summaries.
- Scope dashboard deployment permissions to the one dev dashboard ARN. Keep dashboard write permissions out of runtime roles.

### API tracing

- Enable Lambda active X-Ray tracing for HTTP handlers and the guest authorizer. HTTP API Gateway uses request IDs for correlation. Its HTTP API does not supply the REST API X-Ray tracing feature.
- Record structured timing logs for every invocation. Include Lambda request ID, gateway request ID when present, sampled trace ID, stage start offset, duration, completion, and failure state.
- Attach sampled dependency subsegments to the invocation's X-Ray parent. Keep unsampled requests visible through their timing logs.
- Measure DynamoDB operations, credential cache access and secret retrieval, Fireworks response headers and body, and receipt claim and completion separately.
- Return the Lambda request ID in `x-agentbaby-request-id` on HTTP responses. Keep the response body contract.
- Keep prompts, model responses, headers, proof bytes, tokens, source record IDs, and signed URLs out of trace metadata. Capture fixed operation names and bounded numeric timings. Use Lambda's local X-Ray daemon with best-effort nonblocking delivery.
- Treat dropped futures as cancelled spans. Export failure flags without logging SDK exception strings or response payloads.

## Low-level design

### Optional app-help model check

- This separate dev experiment serves predefined app-help replies. The proposed [Pip agent turn contract](#pip-agent-turns) covers the core agent.
- The dev route is deployed. Live tests passed for auth, free-text rejection, and the unavailable response. AWS Bedrock runtime returned Error 002 for this account. Successful model selection remains pending.

| Contract | Value |
| --- | --- |
| Route | `POST /v1/guide/help`. Enable with `EnableGuideHelp=true` on `agentbaby-dev` in `us-west-2`. The default is off. |
| Authentication | `Authorization: Bearer <access-token>`. Use the configured Cognito pool and client. ID tokens are rejected. |
| Request | A JSON object up to 160 bytes containing only integer `schemaVersion: 1` and `topic`. Topics are `track_overview` and `draft_confirmation`. Submit JSON as `Content-Type: application/json` with an empty query string. |
| Success | `200` with `schemaVersion: 1`, `replyId`, and prewritten English `text`. Track IDs are `track_capture` and `track_review`. Draft IDs are `draft_review` and `draft_edit`. Responses use `Cache-Control: no-store`. |
| Invalid request | `400` with `{"error":"invalid_request"}` for malformed JSON, an unsupported value, extra fields, duplicate fields, or query parameters. |
| Authentication failure | `401` for missing or invalid credentials. The handler returns `{"error":"authentication_required"}`. API Gateway can supply its own error body. |
| Unavailable | `503` with `{"error":"guide_unavailable"}` for model timeouts, failures, or unfamiliar output. API Gateway can return `429` when throttled. The route is absent when disabled. |
| Example request | `{"schemaVersion":1,"topic":"track_overview"}` |
| Example success | `{"schemaVersion":1,"replyId":"track_capture","text":"Open Track and use the camera, voice, or text to show Pip what happened."}` |

- Use this check for explicit generic app help. Keep typed messages, personal inference, reminders, and care records on the device.
- Send one server-written app-help prompt to Amazon Nova Lite in `us-west-2`. The model may select one of two IDs for the topic. The response uses only the matching static copy. [AWS model card](https://docs.aws.amazon.com/bedrock/latest/userguide/model-card-amazon-nova-lite.html)
- Keep account claims and request bodies out of model prompts. The handler logs neither request bodies nor model results. It stores no data, makes no care decisions, and performs no writes.
- Allow one model attempt with a 1.6-second deadline and a 16-token output limit. Measure end-to-end latency separately. Use local help if the check is unavailable.
- Verify both topics, a rejected request carrying free text, and the Cognito access-token gate. Check that existing household reads and public content still work.

### Stack and deployment

- Backend: Rust • AWS Lambda on Amazon Linux 2023 • API Gateway HTTP API • DynamoDB • Cognito • S3.
- Infrastructure: AWS CloudFormation via SAM. Required stack names: `agentbaby-dev` and `agentbaby-prod`. Prefix named resources with the stack name and a service suffix where supported, e.g. `agentbaby-dev-enrollment`. Existing dev naming predates this convention. Production deployment pending.
- Client: native SwiftUI target, encrypted SQLite proposed. Deterministic local commands first. Evaluate Apple Foundation Models for typed extraction on supported devices.
- Web prototype: HTML, CSS, JavaScript and Node.js. Browser storage and cached public assets. Synthetic records only.

### Internationalization

- Swift String Catalogs and Foundation formatters. Separate UI/speech languages, units, care region and current help region.
- Preserve original quantity, unit, instant and time zone. Test right-to-left layout, larger text, travel and daylight-saving changes.

### Security and privacy

- No care plaintext, transcripts, photos, imports or private keys in AWS, remote AI, telemetry or plaintext backups. Encrypt transport and storage.
- Device-scoped grants, proof of possession and key rotation before relay launch. Revocation blocks future access. Downloaded copies may persist.
- Offline urgent help uses reviewed age-, language- and region-matched content. No diagnosis, dosing or alerts inferred from missing logs.

### Beta checks

- Two devices: offline edits, duplicate timer stop, one check-in completion, revocation and account recovery. Verify sync freshness and attribution.
- One turn: bottle + diaper, interrupted amount correction, confirmation, retry and group Undo. Verify local notification delivery on hardware.
- Measure p95 from input: 100 ms feedback, 500 ms local result, two seconds first useful assisted result.

## Local backend verification

- Install AWS SAM CLI, Rust's `x86_64-unknown-linux-musl` target, and a MUSL C compiler.
- Validate the template with `sam validate --lint --template-file backend/template.yaml`.
- Build all functions with `sam build --template-file backend/template.yaml`.
- Start the pinned integration database with `docker run --rm -p 127.0.0.1:8440:8000 amazon/dynamodb-local@sha256:6ada631ec7aa5fc83446855eb17233e3dad184fec47477e8140c6c569cfe0c86 -jar DynamoDBLocal.jar -inMemory -sharedDb`.
- Run the enrollment tests with `cargo test --locked --manifest-path backend/enrollment/Cargo.toml -- --include-ignored`.
- Run the mixed HTTP and REST runtime tests with `cargo test --locked --manifest-path backend/api/Cargo.toml`.
- Run the Pip transport tests with `cargo test --locked --manifest-path backend/pip-agent/Cargo.toml`.
- For the Pip receipt integration test, start DynamoDB Local on port `8441` and add `-- --include-ignored` to the Pip test command.
- Verify Cognito with a dev access token against the deployed API.

## Pilot delivery

- Use the Rust service stack in the current RFC. The earlier AWS plan describes a Python proposal.
- Test enrollment, reviewed content, recoverable offline edits, and scoped revocation.
- Use synthetic data until key recovery, erasure, consent, and operations pass review.
- Verify real notification delivery, device key handling, and sync on two devices.
- Track API cost, throttling, latency, and errors. Exclude care data from logs.
- Verify sync freshness and retries before expanding beyond the pilot.
- [Original architecture diagram and RFC](https://github.com/Lingfei-Li/agentbaby/blob/ae98a76bddf8a618644103d2e17930db7a93cf52/docs/superpowers/specs/2026-12-09-agentbaby-architecture-rfc.html)
- [Original AWS cost estimates, rollout plan, and launch gates](https://github.com/Lingfei-Li/agentbaby/blob/ae98a76bddf8a618644103d2e17930db7a93cf52/docs/superpowers/specs/2026-12-09-agentbaby-aws-backend-execution-plan.html)

## Chat inference

- Implement `PipReplyProvider.reply(to:)` and inject the adapter in `AgentBabyApp`. A `PipRequest` carries bounded conversation turns, the kind of the last correctable entry. Return a `PipReply` containing a message, lookup, new entries, or a correction.
- Treat Send as confirmation when the model requests a valid care action for the Track composer. Commit the care record and its receipt together and offer Undo.
- Resolve lookups against confirmed local records. Let the provider select typed actions and extract their arguments. Validate arguments before the app writes care data.
- Format confirmed care lookups in Pip’s first-person voice on-device. Preserve the care type, recorded amount and unit, and local time.
- Bundle the [ML-owned skill library](../../mle/llm/skills/README.md) with the iOS app. Use its examples to guide on-device model selection and extraction for feeds, diaper observations, and recent confirmed care. Follow the [Product care requirements](../product/specs.md).
- Check bottle amounts and units, nursing side when supplied, dry checks, mixed diaper changes, and recall from confirmed records. Verify a care question can leave history untouched.
- Require the Pip model and Track write-safety suites to pass in the iOS build. Reuse a pass only for identical build inputs. [Evaluation framework](../../mle/evals/pip-regression-framework.md)
- Run SmolLM2-360M-Instruct Q4_K_M in the app process with llama.cpp. The build preparation script verifies the public model and runtime checksums. Bundle both for offline use. Show an error if inference fails. Discard late results when the caregiver interrupts.
- Pass selected composer chips to the provider as context. Clear selections when the caregiver edits the text directly.
- Keep the provider contract independent of SwiftUI, model tokens, storage and transport. A future service adapter needs its own privacy design before receiving care data.

### Local Chat playground

- Run the [Chat playground](../../tools/agent-playground/README.md) on macOS to try synthetic turns with the bundled model or a localhost agent.
- Use the native request builder, tool and skill catalogs, reply validation, and a temporary SQLite store. Show the proposed action separately from the visible reply and committed care.
- Match the Forest theme. List the bundled tools and skills. Show MCP availability for the selected provider.
- Preview the recent chat messages that the native request builder will include on the next turn.
- Show the captured system prompt and the selected action for each completed turn. Show whether the app applied the action and which care records changed.
- Offer a focused view and a complete request view. For bundled inference, show every captured stage with the exact messages after the token budget is applied, plus generation settings. For a candidate, show the outgoing request and any model details the candidate reports.
- Load the buffered Dev API endpoint and model choices from the OpenAPI turn schema. Send only the current synthetic draft with the signed-in access token.
- Show the Dev API request, attempts, and text reply. Treat the reply as synthetic text and keep it out of confirmed care and verified tracking context.
- Keep a session activity log for observed skill lookups, model stages, tool proposals, dispatch outcomes, gateway calls, and Undo. Label actions and decision evidence supplied by a candidate as reported.
- Use observable routing, stage output, and validation as the decision summary. Show provider-owned details only when the provider reports them.

## Native prototype checks

- Keep Chat as the first visible tab while preserving existing internal navigation identifiers.
- Apply the selected theme to pushed native pages and give Compact Week a full-size event list for touch and assistive technology.
- Preserve capture entries and partial words when switching to typing or manual review; stop sensors before leaving capture and require confirmation to save.

- Apply the [native guidance availability state](../design/specs.md#native-guidance-availability) at presentation and reply boundaries while approved waiver content is absent.
- Keep unclassified generated care advice out of replies and cached conversation context while guidance is unavailable.
- Preserve typed care actions, local factual recall, and explicit caregiver reminders through this gate.
- Apply the gate again when asynchronous work completes so a late result cannot bypass the current state.
- Reuse a shared message surface and the approved reduced-motion PNG resources across the affected native views.
- Verify the [native component acceptance checks](../design/specs.md#native-component-acceptance-checks) on the dedicated simulator.

- Resume listening when an interrupted foreground capture becomes active again.
- Show the capture error and allow retry from the waveform bar.
- Verify a spoken bottle and diaper through the Mac bridge.
- Use the [Chat and Timeline design](../design/specs.md#timeline-and-handoffs) for native navigation and recommendations.
- Use the [Product care-entry rules](../product/specs.md#floating-prompts-while-entering-care) for bottle amounts, ambiguous speech, and write confirmation.
- Tap a Track shortcut to fill the focused composer. Add details, send, and confirm from the conversation.
- Open the keyboard in Chat and a form sheet. Tap outside to dismiss it and check that drafts stay intact. Verify that tapping a second field moves focus. Tap a button outside the field once to dismiss the keyboard and again to perform its action.
- Show a vertical hourly grid for Day. Place concurrent events in separate columns. Keep simulator preview events read-only.
- Correct a saved entry and confirm. Verify one record and the original handoff snapshot.

## iOS dev API verification

- Use `agentbaby.cslilingfei.gmail.com` and development team `5672L74FQG` for the default Debug app. Use `com.agentbaby.ios` and team `5V6E6Z26D5` for Release and for a Debug build that needs the canonical App Attest identity.
- Start the simulator capture bridge with the bundle ID of the selected build. Xcode passes it from the scheme. Manual launches default to the local development ID.

- Use the [OpenAPI contract](openapi.yaml) for the native dev client.
- Exercise public health and manifest calls against Oregon dev.
- Use only the contract’s synthetic turn example in the debug interaction screen. Keep live caregiver turns on-device.
- Provide a dev Cognito access token for protected tests. Keep it in memory and out of logs.
- Resend the same request bytes when the server returns a pending turn. Cancel retry work when the caller leaves or starts a new turn.
- Check successful output, unauthorized access, and cancellation. Report live checks separately from tests with stubbed responses.

### Cognito sign-in for iOS dev

| Setting | Oregon dev value |
| --- | --- |
| AWS Region | `us-west-2` |
| Cognito user pool | `us-west-2_g1rR32zyo` |
| Public app client ID and gateway audience | `7d6l5rgl73l1ifgec9iog4ksd` |
| Token issuer | `https://cognito-idp.us-west-2.amazonaws.com/us-west-2_g1rR32zyo` |
| API base URL | `https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com` |
| Cognito client settings | No client secret. Supports password authentication over TLS, SRP, and token refresh. |
| Gateway authentication | Send `Authorization: Bearer <access token>`. Access tokens last 15 minutes. ID tokens fail on protected routes. |

#### Provision a personal dev tester

- Dev testers can sign up in the native app and verify their email.
- For an invitation, an authorized Cognito administrator opens **Amazon Cognito → User pools → us-west-2_g1rR32zyo → Users → Create user** in Oregon.
- Choose a unique dev username for the engineer. Enter their verified delivery email, select **Send an email invitation**, and let Cognito generate a temporary password.
- Use the invitation privately. The tester completes the password-change challenge at first sign-in. Keep passwords and tokens out of chat, tickets, shell history, shared Xcode schemes, and Git.
- Keep disposable smoke identities separate. Disable each after its test. Sign-in creates a Cognito session. Use `PUT /v1/users/me` explicitly when the app needs an app profile.

#### Sign in, refresh, and call the API

- Sign in directly with Cognito over TLS using `InitiateAuth(USER_PASSWORD_AUTH)`. If Cognito returns `NEW_PASSWORD_REQUIRED`, complete it with the new password and the returned session. [Cognito authentication flows](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-authentication-flow-methods.html)
- Supply the issued **access token** to the protected request. Keep the refresh token in device-only Keychain storage scoped to the app client. Avoid logging headers, challenge responses, or token values.
- Before expiry, refresh with `InitiateAuth(REFRESH_TOKEN_AUTH)` using the app client ID and `REFRESH_TOKEN`. Use the new access token. On an expired or revoked refresh token, require sign-in. Clear local session material on sign-out. [Cognito refresh tokens](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-the-refresh-token.html)
- For a gateway check without household writes, call `GET /v1/users/me`. An unprovisioned signed-in user gets `404 user_profile_unavailable`. An absent or invalid access token gets `401`. [HTTP contract](openapi.yaml)

#### Current debug client

- The **Dev API** screen reads `AGENTBABY_DEV_ACCESS_TOKEN` from the local debug process environment. For a one-off run, inject a short-lived access token from a private local launcher. A refresh token, ID token, or AWS access key cannot be used here.
- Use the signed-in account session for Dev API turns. Refresh before sending when the access token is close to expiry. Preserve the turn ID and body across retries.
- Keep public health and manifest reads, first-open capture, and personal Pip interactions independent of sign-in.


#### Native account flow

- Open Account from Settings. Keep Track usable before sign-in.
- Use username and password to sign in. Let invited users set a new password when Cognito requests it.
- Create an account with a username, email, and password. Use at least eight characters with uppercase and lowercase letters, a number, and a symbol. Verify the email code before signing in.
- Store refresh tokens in the device-only Keychain. Clear the local session on sign-out.

## Native sample calendar

- Bundle the prototype’s seven-day sample in `sample-care-week.json`. Materialize it for preview and store only the date and time zone needed to recreate it.
- Anchor the first-launch preview week to the installation date. Migrate older embedded fixture data without changing confirmed care.
- Keep the next-morning sample reminder visible after the original date passes.
- Check all 80 fixture rows with `node app/CalendarTests/check-fixture.mjs`.
- Keep preview rows out of caregiver history, Pip lookups, and notification scheduling.
- Show the five sample chat exchanges with yesterday’s local times while the sample calendar is active.
- Expose Reset to sample data in Settings → Developer and in Developer → Database in Debug builds.
- After confirmation, replace local care, chat, reminders, suggestions, handoffs, and action history with linked records in one SQLite transaction.
- Use the reset timestamp for recent care, chat, handoffs, the active nap, and upcoming reminders and suggestions. Use the prior week’s local dates for older history. Keep completed care and past handoffs at or before the reset time.
- Seed pending, accepted, and declined reminder suggestions. Link the accepted suggestion to its reminder. Link seeded chat actions to the saved messages and care records.
- Keep existing profile, account, photos, preferences, bottle template, and routine. Fill missing profile, routine, and bottle template fields with sample values.
- Verify that canceling preserves records, that Guide and Pip can read the seeded care, and that relaunching preserves the stored records and dates.

## Native message edits

- Save the records changed by each new Track message alongside its reply.
- Offer Undo on a message receipt while its affected records still match the saved changes. Undo restores just that group and appends the caregiver request and Pip receipt together.
- Replay edited text at the original message time.
- Replace the message, reply, and care changes in one write after local inference succeeds.
- Keep the original records when inference fails or a later change conflicts.
- Offer Copy for messages saved before the action journal.

## Manual iOS API testing

- Open Settings → Developer → API Testing in Debug builds to manually send a request to the configured dev gateway.
- Offer health, content manifest, signed-in profile, Guide help, and Pip turns. Use the [dev API contract](openapi.yaml) for field names and values.
- Show required and optional parameters separately. Use the current dev account session for protected requests, with the existing local token fallback.
- Accept synthetic or public text and pasted JSON for Pip. Encode plain text as a JSON string. Preserve valid pasted JSON as a JSON value.
- Keep the turn ID and request bytes stable when the form is unchanged. Show the result of each explicit request.
- Show the request method, URL, exact body, and app-set request headers. Show the HTTP status, response headers, formatted body, and Retry-After header when present.
- Measure total response time from sending the HTTP request until the complete body is received. Keep request details and elapsed time when transport fails.
- Record manual tester exchanges in Developer Log with verbatim request and response bodies. Mask credential headers. Keep account sign-in payloads redacted.
- Verify public responses and error bodies on the simulator. Check protected parameters and payloads with stubbed responses.

## Installed iOS app version

- Capture the Git commit, committer timestamp, and checked-out branch at build time in Debug and Release.
- Show the seven-character commit and branch below the main Settings list, with the timestamp on the next line. Show `Detached HEAD` when the build uses a detached commit. Show `App Ver. Unavailable` when Git metadata is missing.
- Display the committer timestamp as `yyyy-MM-dd HH:mm ±HH:mm` with the original Git time zone offset.
- Verify that the SHA, timestamp, and branch in Settings match the source checkout used to build the installed app.

## On-device data inspection

- In debug builds, open Settings → Developer for API Testing, Dev API, Developer Log, and LLM.
- Open Database, File storage, and App Preferences directly from Developer.
- Keep the composer on Settings and Account. Leave it off Developer screens so buttons and input fields stay clear of the tab bar.
- In Settings → Developer → LLM, choose an LLM inference model. Store the choice on-device as `llm_inference_model` and default to `local_smollm2-360m-instruct`.
- Offer `api_deepseek_v4.1_flash` and `api_kimi_k3.1_pro` alongside the local option. The picker saves the preference. Track continues to use on-device inference.
- Verify all three options are selectable in the LLM menu and the selected value survives relaunch.
- Open Developer → LLM for separate Tools, Skills, and Traces screens.
- List the local care records under Database and the app files under File storage.
- Import the legacy JSON ledger into `records.sqlite` in one transaction. Preserve record IDs, dates, and chat order. Remove the legacy file after a successful import.
- In File storage, show on-device care files and pre-installed app resources with relative names and sizes.
- Tap `records.sqlite` to save a consistent database snapshot through the iOS Files picker. Remove the temporary snapshot after saving or canceling.
- Show profile photo previews when the caregiver opens a stored photo archive.
- List local reminder proposals and their decisions under Database.
- Open the bundled sample file under File storage to browse its rows. Show seeded history and linked actions in the normal Database collections.
- Open App Preferences from Developer to edit settings inline. Use switches for Camera paused and Proactive suggestions. Use pickers for Theme and LLM inference model.
- Save edits immediately to the same preferences as the existing controls. Verify that changes appear in Settings and survive relaunch.
- Keep inspection inside the care storage directory and the app’s bundled resources. Skip symbolic links, app packaging, and simulator connection credentials.
- Show the records and their fields in pages. Display empty and unreadable stores clearly.
- Read stores on-device and exclude Keychain and session credentials. Require confirmation for the explicit reset action.
- Verify that a recorded care entry is visible through the inspector on the simulator.

## LLM traces

- Keep up to 50 recent LLM interactions in memory in debug builds. Clear them when the caregiver clears Traces or resets local care.
- Show each request, bounded conversation context, composer selections, model prompts, routing and extraction stages, outputs, and timings. Show the visible reply or failure when the app applies a turn.
- Include message replays and synthetic Dev API turns. Exclude HTTP credentials. Keep trace contents local to the debug viewer and out of release builds and external logs.

## Copying Developer text

- Provide Copy all for Developer logs, traces, API output, tool and skill details, file inventories, preferences, and database listings and records.
- Copy only matching entries when the Developer Log is filtered.
- Offer individual copy actions for visible sections and structured payload fields. Keep entire payloads available to copy in their displayed form.
- Copy exact API tester bodies and displayed headers. Preserve existing masking for credential headers and account log fields.
- Write copied text to the local iOS pasteboard only after a tap. Verify full and section copies with synthetic data on the simulator.

## Timeline reminder suggestions

- Save real proposals with their source so a replay finds the pending proposal or its decision.
- Accept a future proposal by saving its decision and one in-app reminder in the same write.
- Save a decline without creating a reminder.
- Leave expired suggestions available to decline. Disable acceptance once their due time passes.
- Keep sample decisions in the preview session. Clear real proposals when the caregiver confirms a reset to sample data.

## Native Pip persona

- Use the [ML Engineering persona prompt](../../mle/pip-voice.md) for generated conversational replies.
- Ground clarification and conversation with synthetic examples. Redirect unsupported save claims to Timeline.
- Keep action selection, care extraction, and confirmed receipts on their existing paths.
- Compare candidate and baseline replies with the same local weights and decoding settings.
- Smoke-check sample greetings, an unused bottle, caregiver worry, unanswered care details, and a false save request.
- The local comparison covered 14 synthetic turns. It did not include blinded ratings or physical-device timing.

## Debug activity and capability catalog

- Sort timestamped inspector records newest first before pagination. Use stable storage order when no timestamp exists.
- Show app-originated API, database, file storage, preferences, and LLM events in Settings → Developer → Developer Log. Sort the combined feed newest first. Open an entry for its structured details or original LLM trace.
- Filter by level (`Info`, `Warning`, `Error`) and category (`API`, `Database`, `Storage`, `LLM`). Apply both filters together. Show a separate empty state when events exist and the filters match none.
- Show HTTP status and elapsed time. Classify successful HTTP responses as info, redirects, throttling, and cancellations as warnings, and other HTTP and transport failures as errors. Show database open and save failures with elapsed time and a safe error code.
- Redact account payloads and URL credentials, fragments, and signed query values in general activity entries. Keep up to 100 activity entries and 50 LLM traces in memory in Debug. Show a size summary for general activity payloads over 32 KiB.
- Clear the combined feed with Clear or a successful care reset. Completions from requests and traces started before a clear stay cleared. Verify category and severity filters together, unfiltered details, and clear during an in-flight request.
- List the bundled native tools and the same ML skill library used by inference under Settings → Developer → LLM. Load both offline as app resources.
- Open each tool and skill for its identifier and description. Show whether a tool can change care data.
- Show bundled examples with the caregiver message, selected action, and expected result when present. If an entry has no examples of its own, show examples that select it as the action.
- Keep the Agent actions journal separate from the capability catalog.
- Record completed replies, lookups, care actions, and successful replays with an execution time and outcome.
- Mark actions triggered by a caregiver message as reactive. Use proactive for an autonomous model action with no source message.
- Write reactive journal rows atomically with their reply or care changes. Keep older edit history readable.

## Native iOS observability

- Use the [shared local development bundle ID](https://github.com/Lingfei-Li/agentbaby/blob/main/coding-agent-setup/ios/agent.md#local-development-bundle-id) for local verification. Read the built app's bundle ID for simulator container access and retain the stable `com.agentbaby.ios.health` logging subsystem.

- Keep a fixed-size, process-local buffer of up to 256 health events in Debug and Release. Use an ephemeral operation number assigned by the process to correlate stages. Emit the same fixed fields as local OS log events and signposts.
- Allow only app-defined operation, stage, outcome and error class values. Allow elapsed milliseconds, trusted numeric system error and HTTP status codes, bounded attempt numbers and retry intervals. Keep paths, private record identifiers, media, transcripts, arbitrary error text, credentials and request bodies out of health events.
- Record startup directory, database open, migration and initial-read stages. Record failed reads with stable codes even where a caller needs a fallback for display. Propagate real read errors at care-write and inference boundaries. Measure commit separately from in-memory application. Keep transaction rollback and the originating error.
- Clear both detailed Debug logs after a successful local care reset. Invalidate pending Debug writes from the old sessions. Keep the content-free health events for process diagnosis.
- Strip URL user info and fragments even when there is no query. Keep only the existing region and locale query fields with their supported formats. Limit activity work by input size, traversal depth and node count before rendering. Keep at most 100 activity entries. Bound general activity details to 32 KiB each. Preserve the exact manual API tester exchanges under the existing [manual testing contract](#manual-ios-api-testing).
- Bound traces to 50 entries and 64 KiB per entry. Record a size omission when details exceed the limit. Keep both detailed Debug views out of Release.
- Record turn submission, feedback row appearance, provider execution, cold model load, generation, validation, commit and state application separately. Measure SwiftUI reply row appearance where it occurs. Treat row appearance as a UI observation and use external device measurements for display latency.
- Record camera and voice permission, readiness, first usable result, failures, interruptions and stop. Bound repeated frame errors. Keep bridge transport classes content-free.
- Record account and Dev API attempts, status, allowed service classes, retry waits and cancellation. Record Keychain operation and OSStatus without any identifier or value.
- Read and format database inspection on a background task with its own read-only SQLite connection. Keep a consistent read snapshot during database inspection. Show only a stable failure code in the inspector.
- Receive native metric and diagnostic reports through MetricKit. Emit numeric totals only. Follow the [local triage runbook](ios-observability-runbook.md) for symbolication and evidence handling.
- Engineering approved the content-free event schema, independent operation IDs and local retention for this implementation. Coordinate storage with Engineering, model timing with ML Engineering and capture timing with Interaction Mode during review.
- Run [the observability checks](ios-observability-runbook.md#verification) in Debug and Release. Record simulator and hardware results separately.
