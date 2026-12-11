# Cloud memory and household change delivery

- A caregiver’s save starts two independent flows. Eligible devices can receive a shared care change before Pip finishes generating a memory.
- Cloud generation starts with synthetic fixtures. Real-family processing requires a decision on consent, decryption, operator and provider access, retention and revocation. Encrypted storage opt-in alone gives no processing permission. [Product requirements](../product/specs-data-sync.md#cloud-generation-and-privacy-decision)
- Push tells a device when to read. The authorized encrypted feed holds the changes and repairs gaps. No idle polling or caregiver-visible alert is required.

## From save to publication

| Step | Proposed behavior |
| --- | --- |
| Capture offline | Commit the edit and its outbox item together. Keep logging, direct notes, edits and existing recall available. Show pending generation until an authorized result arrives. |
| Select inputs | Accept confirmed care revisions and eligible conversation history in bounded thread windows. Include submitted caregiver messages and completed visible replies. Preserve incomplete fragments as incomplete history. Exclude drafts, raw audio and internal model output. Private threads stay private. |
| Submit | The approved device prepares a separate encrypted processing capsule. Bind scope, consent epoch and current source revisions to the request. Keep source references inside the encrypted manifest. Device-to-device sync keeps its existing keys. |
| Generate | A conditional DynamoDB write records the job and outbox. Streams and SQS wake a Rust Lambda worker. A bounded lease permits retry after crashes. Rules compute counts and totals. The model proposes evidence-linked recaps or routines. Caregiver approval saves an inferred routine. |
| Publish | At commit, recheck authorization, source revisions, suppression and epoch. Store one encrypted result for eligible recipients and a durable notification intent atomically. A correction supersedes stale work. Forget suppresses regeneration. Manual overrides take precedence. |
| Recover | Reuse the same request ID on retry. Bound transient retries and send exhausted jobs to a dead-letter queue with opaque job IDs. Protect publication against duplicate execution. Track ambiguous provider attempts for cost accounting. |

- Use versioned private S3 for encrypted capsules and DynamoDB for opaque job leases, receipts, sequences and publication state. Bound retention for all object versions and backups. Keep plaintext, keys and APNs tokens out of logs and queue messages.
- Prototype the Fireworks adapter with allowlisted synthetic fixtures. Evaluate an attested processor with short-lived processing keys and a self-hosted model before proposing real-family access. Document any managed provider access separately.
- A caregiver’s private conversation can support a private recap. Household visibility requires eligible household evidence and current grants. Mixed-source results inherit the narrowest applicable audience.

## Wake and catch up

| Device state | How changes arrive |
| --- | --- |
| Foreground | Initially use APNs plus catch-up on activation and reconnect. For the five-second household handoff target, open one authenticated WebSocket per active device. Reuse it for memory. The socket sends a generic invalidation. |
| Background | Send one coalesced silent APNs notification per device. Use one app-wide collapse ID, priority 5, push type `background` and body `{"aps":{"content-available":1}}`. Exclude IDs, scope, content, cursors, badges and alerts. |
| Suspended or offline | iOS can delay or discard a wake, especially after force quit. Resume from local cursors on activation or reconnect. Use background refresh when iOS grants time. Background execution is best effort. [Apple background delivery](https://developer.apple.com/documentation/usernotifications/pushing-background-updates-to-your-app) |
| Any wake | Run one catch-up at a time. Fetch bounded pages for authorized household, personal and result feeds. Verify grants, key epoch, provenance and suppression. Commit each page and its cursor together. Retry failed feeds independently. |

- Deliver each publication intent via DynamoDB Streams, SQS and a sender Lambda. Recheck recipients before fanout. Mark each device dirty with a monotonically increasing version. A sender clears only the version it observed. Retry transient failures with jitter; queue exhausted opaque intents for redrive.
- Prefer a healthy acknowledged foreground socket. On failed or unacknowledged delivery, fall back to coalesced APNs. Reconnect sockets with jitter, expire presence and close on background. Every reconnect repairs the cursor gap.
- Encrypt APNs tokens, bind each installation to its account, approved device and sandbox/production environment, and refresh registrations at launch or token change. Detach on logout, revocation or account switch. Invalidate a rejected token only if its registration version still matches. Store the provider credential in Secrets Manager with sender-only read access.
- Manage API Gateway WebSocket, DynamoDB, S3, Streams mappings, SQS queues, Lambda and alarms with CloudFormation. Bound concurrency, model tokens and per-scope spending. Limit WebSocket connections and messages per device.

## APIs

| Status | Operation | Purpose |
| --- | --- | --- |
| Existing dev | GET /v1/households/{householdId}/changes and GET /v1/memory/scopes/{scopeId}/changes | Read encrypted changes with the existing cursor and access checks. [Dev contract](openapi.yaml) |
| Synthetic dev | POST /v1/memory/scopes/{scopeId}/generation-requests | Accept an allowlisted fixture with source binding and an idempotency key. Return 202 and a stable job ID. |
| Synthetic dev | GET /v1/memory/scopes/{scopeId}/generation-requests/{jobId} | Inspect job progress or a terminal error when needed. |
| Synthetic dev | GET /v1/memory/scopes/{scopeId}/generation-results | Read ordered encrypted results and invalidations after a cursor. |
| Dev routes gated | PUT or DELETE /v1/users/me/devices/{deviceId}/push-registration | Register or remove the current device’s APNs token. |
| Proposed | POST /v1/users/me/devices/{deviceId}/live-sync-ticket | Issue a short-lived, single-use socket ticket bound to the approved device. Consume once at connect. Redact ticket material from logs. |

- Require a verified access token and approved-device proof on proposed HTTP operations. Recheck scope authorization on each read. Apply shared rate limits and bounded page sizes. Keep stable IDs across reconnect and retry.

## Phases and acceptance

| Phase | Release check |
| --- | --- |
| 1 · Synthetic generation and APNs | With two physical devices, delay the worker and verify care arrives independently. Correct a source mid-job and forget a result offline. After restart, replay jobs and pushes twice. Each authorized device applies one current result. Verify private results never enter household feeds. |
| 2 · Foreground household handoff | Run at least 100 creates, edits and completions per type in both directions on a named healthy connection. Measure local save to peer display. Add the foreground socket before handoff release if the APNs path misses p95 of five seconds. Repeat under socket loss and reconnect. [Handoff acceptance](../product/specs-data-sync.md) |
| 3 · Recovery and privacy | Drop every hint, disable background refresh, force quit, roll a token and revoke a recipient mid-flight. Verify convergence on next authorized launch, durable cursors and blocked revoked reads. Inspect synthetic markers in payloads, logs, dead letters and backup restores. |
| 4 · Operations and release | Measure memory publication-to-display separately from generation latency and care handoff. Track queue age, coalesced hints, empty reads, reconnects, battery and costs per thousand changes, including model attempts, Lambda calls and socket minutes. Release real-family generation only after privacy review and deletion/recovery verification. |

## Synthetic backend pilot

- Gate the five HTTP operations behind the protected lifecycle actor allowlist and the independent dev flags for generation and APNs. The server accepts only the two fixture IDs defined in the [pilot API contract](openapi-proposed.yaml).
- For generation, submit a fixture ID, current encrypted feed head, scope epoch and synthetic consent epoch 1. The server selects a built-in fixture. Client-provided content and processing capsules require the later privacy-reviewed protocol.
- Use one job per source feed version, up to 20 jobs per scope per day, three worker attempts and one day of job and result retention. Record the attempt before calling the provider so a timeout still uses one attempt. Give Fireworks only a static fixture prompt with a 24-token ceiling when enabled.
- Compute counts and amounts in Rust. Fireworks may select one of two reviewed templates. A routine candidate needs caregiver approval before saving.
- Recheck the source feed head, epoch, grants and suppression on publication. Any change to the feed head supersedes earlier pilot results. A scope owner can suppress a fixture through the same generation endpoint. Return suppressed fixture IDs and current source head on every result page so devices can retire cached results.
- Encrypt per recipient with base-mode HPKE X25519/HKDF-SHA256/AES-256-GCM. Use canonical JSON info of `[1, scopeId, scopeEpoch, jobId, deviceId]` and empty associated data. Use only the returned envelope for the requesting device.
- APNs accepts an independently enabled sender credential in the same account. The current secret stores the Apple team identifier, signing key identifier, app topic and base64 PKCS#8 signing key as `teamId`, `keyId`, `topic` and `privateKeyDer`. Keep the credential sender-only. Use the NoEcho deployment parameter for the independent token encryption key.
- Enable the administrator-reviewed dev executor and runtime boundary permissions before enabling the delivery stack. Preserve the deployed content digest and bundle version. Verify that the enrollment table keeps its existing identity and index when enabling its keys-only stream.
- A single coalesced background hint uses collapse ID `agentbaby-sync`. Fetch authorized feeds when the process is woken and on activation or reconnect. APNs and protected API smoke checks require a dev actor window, synthetic account devices and APNs tokens from physical iPhones.
- The foreground WebSocket, native outbox and catch-up integration, physical-device measurements and the real-data processing capsule remain release work.

## Dev verification

- Deployed backend commit `775f07d` to `agentbaby-health-dev` in `us-west-2` on December 11, 2026. [Active dev health endpoint](https://lb3evmmyz9.execute-api.us-west-2.amazonaws.com/health)
- Ran 42 signed and negative smoke requests across two synthetic Cognito accounts. The encrypted care change reached the peer before generation. A repeated submission returned one job. Each approved device decrypted one result. Suppression, stale-result handling and revoked access passed.
- Observed one generation publication in 3.194 seconds from submission through a status read. The physical-device handoff and background delivery measurements remain open.
- Removed both synthetic Cognito identities and their scoped DynamoDB records. Restored the pre-smoke actor allowlist.
- Verified the existing routes and resource IDs, active membership index, keys-only stream, running pipe, enabled queue mapping, public health and content bundle digest.
- The backend uses the built-in synthetic generator in dev. The Fireworks generation and APNs flags are off. The APNs provider secret still needs to be configured.
