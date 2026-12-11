# Engineering specs

## Entities

### Identity and enrollment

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
| Roster and household list | Roster: query household pk and MEMBER# prefix. My households: MembershipByUser index by user, ordered by household. | Dev list APIs. Page results. Recheck base membership before protected reads. |
| DynamoDB relay | Household feed by sequence. Atomically check grant/epoch and write envelope, sequence and receipt. | Proposed · bounded pages and offline retry window. |
| Versioned S3 | Private bucket. Immutable bundles/{sha256}.json + object version. | Dev · checksum-verified public content |
| Device storage | Web prototype: browser localStorage. Swift prototype: atomic, backup-excluded JSON with iOS file protection. | Native target: encrypted SQLite ledger + OS-protected keys. |

## Services

| Service | Responsibility | Status |
| --- | --- | --- |
| Web frontend | HTML/CSS/JavaScript capture UI. Node.js serves the prototype and proxies public content. Service worker caches the shell. | Prototype · synthetic data, simulated sharing |
| iOS client | SwiftUI, AVFoundation, Vision and on-device Speech. Group draft, save, timer and Undo. | Native prototype · device release checks pending |
| Regional HTTP API | API Gateway routes public and Cognito-authorized calls to Rust Lambda. | AWS dev |
| Enrollment / content | Separate Lambda handlers for identity and household writes, health, and regional manifests. | AWS dev |
| Encrypted relay | Check grant and epoch, relay ciphertext, return receipt. Approved clients decrypt and reconcile. | Proposed |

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
- Content Lambdaversioned download URLPrivate S3 bundle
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
| `POST /v1/agent/turns` | Run or replay an approved synthetic turn. | Dev |
| `POST /v1/guide/help` | Request predefined app help. The provider may return `503`. | Dev |
| `GET {H}/devices/{id}` · `POST {H}/devices/{id}/approve` · `DELETE {H}/devices/{id}/grant` | Read enrollment status, approve verified keys, revoke grant. Device protocol pending review. | Proposed |
| `POST / GET {H}/changes` | Append ciphertext with stable operation ID or pull a bounded page after cursor. | Proposed |

### Enrollment API details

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

## Low-level design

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
- Use bundled skill examples to guide model selection and extraction for feeds, diaper observations, and recent confirmed care. Follow the [Product care requirements](../product/specs.md).
- Check bottle amounts and units, nursing side when supplied, dry checks, mixed diaper changes, and recall from confirmed records. Verify a care question can leave history untouched.
- Run SmolLM2-360M-Instruct Q4_K_M in the app process with llama.cpp. The build preparation script verifies the public model and runtime checksums. Bundle both for offline use. Show an error if inference fails. Discard late results when the caregiver interrupts.
- Pass selected composer chips to the provider as context. Clear selections when the caregiver edits the text directly.
- Keep the provider contract independent of SwiftUI, model tokens, storage and transport. A future service adapter needs its own privacy design before receiving care data.

## Native prototype checks

- Resume listening when an interrupted foreground capture becomes active again.
- Show the capture error and allow retry from the waveform bar.
- Verify a spoken bottle and diaper through the Mac bridge.
- Use the [Track and Timeline design](../design/specs.md#timeline-and-handoffs) for native navigation and recommendations.
- Use the [Product care-entry rules](../product/specs.md#floating-prompts-while-entering-care) for bottle amounts, ambiguous speech, and write confirmation.
- Tap a Track shortcut to fill the focused composer. Add details, send, and confirm from the conversation.
- Show a vertical hourly grid for Day. Place concurrent events in separate columns. Keep simulator preview events read-only.
- Correct a saved entry and confirm. Verify one record and the original handoff snapshot.

## iOS dev API verification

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
| Cognito user pool | `us-west-2_L5vC9vKwd` |
| Public app client ID and gateway audience | `uitiajod8jvlp1n2bm43itppd` |
| Token issuer | `https://cognito-idp.us-west-2.amazonaws.com/us-west-2_L5vC9vKwd` |
| API base URL | `https://ed8d6brgn5.execute-api.us-west-2.amazonaws.com` |
| Cognito client settings | No client secret. The current deployment supports SRP and token refresh. The updated template also enables direct password authentication over TLS. |
| Gateway authentication | Send `Authorization: Bearer <access token>`. Access tokens last 15 minutes. ID tokens fail on protected routes. |

#### Provision a personal dev tester

- An authorized Cognito administrator opens **Amazon Cognito → User pools → us-west-2_L5vC9vKwd → Users → Create user** in Oregon.
- Choose a unique dev username for the engineer. Enter their verified delivery email, select **Send an email invitation**, and let Cognito generate a temporary password. The pool allows administrator-created users only.
- Use the invitation privately. The tester completes the password-change challenge at first sign-in. Keep passwords and tokens out of chat, tickets, shell history, shared Xcode schemes, and Git.
- Keep disposable smoke identities separate. Disable each after its test. Sign-in creates a Cognito session. Use `PUT /v1/users/me` explicitly when the app needs an app profile.

#### Sign in, refresh, and call the API

- Configure a Cognito-capable Swift SDK for the existing user pool and public client above. Use pool authentication directly. The gateway needs a user-pool access token.
- Start `InitiateAuth(USER_SRP_AUTH)` with the username and SDK-generated SRP value. Let the SDK answer `PASSWORD_VERIFIER`. If Cognito returns `NEW_PASSWORD_REQUIRED`, complete it with the new password, required attributes if requested, and the returned session. [Cognito authentication flows](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-authentication-flow-methods.html)
- Supply the issued **access token** to the protected request. Keep the refresh token in the SDK’s device-only Keychain storage. Avoid logging headers, challenge responses, or token values.
- Before expiry, refresh through the SDK using `InitiateAuth(REFRESH_TOKEN_AUTH)` with the app client ID and `REFRESH_TOKEN`. Use the new access token. On an expired or revoked refresh token, require sign-in. Clear local session material on sign-out. [Cognito refresh tokens](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-the-refresh-token.html)
- For a gateway check without household writes, call `GET /v1/users/me`. An unprovisioned signed-in user gets `404 user_profile_unavailable`. An absent or invalid access token gets `401`. [HTTP contract](openapi.yaml)

#### Current debug client

- The **Dev API** screen reads `AGENTBABY_DEV_ACCESS_TOKEN` from the local debug process environment. For a one-off run, inject a short-lived access token from a private local launcher. A refresh token, ID token, or AWS access key cannot be used here.
- Use the signed-in account session for Dev API turns. Refresh before sending when the access token is close to expiry. Preserve the turn ID and body across retries.
- Keep public health and manifest reads, first-open capture, and personal Pip interactions independent of sign-in.


#### Native account flow

- Open Account from Settings. Keep Track usable before sign-in.
- Use username and password to sign in. Let invited users set a new password when Cognito requests it.
- Create an account with a username, email, and password. Verify the email code before signing in.
- Store refresh tokens in the device-only Keychain. Clear the local session on sign-out.
- Deploy the updated Cognito settings before testing live signup or native password sign-in.

## Native sample calendar

- Store the prototype’s seven local dates as a separate sample week on the device.
- Anchor the week to the installation or confirmed reset date.
- Keep the next-morning sample reminder visible after the original date passes.
- Check all 80 fixture rows with `node app/CalendarTests/check-fixture.mjs`.
- Keep samples out of caregiver history, Pip lookups, and notification scheduling.
- Replace care records, timers, handoffs, reminders, and chat in one local write after confirmation in Settings.
- Verify that canceling preserves records and that relaunching preserves the stored dates.

## Native message edits

- Save the records changed by each new Track message alongside its reply.
- Replay edited text at the original message time.
- Replace the message, reply, and care changes in one write after local inference succeeds.
- Keep the original records when inference fails or a later change conflicts.
- Offer Copy for messages saved before the action journal.

## On-device data inspection

- Open Settings → Debug → Data Inspector in debug builds.
- List the local care ledger, its photo store, and the app’s preferences.
- Show the records and their fields in pages. Display empty and unreadable stores clearly.
- Read stores on-device. Keep inspection read-only and exclude Keychain and session credentials.
- Verify that a recorded care entry is visible through the inspector on the simulator.

## Native Pip persona

- Use the [ML Engineering persona prompt](../../mle/pip-voice.md) for generated conversational replies.
- Ground clarification and conversation with synthetic examples. Redirect unsupported save claims to Timeline.
- Keep action selection, care extraction, and confirmed receipts on their existing paths.
- Compare candidate and baseline replies with the same local weights and decoding settings.
- Smoke-check sample greetings, an unused bottle, caregiver worry, unanswered care details, and a false save request.
- The local comparison covered 14 synthetic turns. It did not include blinded ratings or physical-device timing.

## Debug activity and capability catalog

- Sort timestamped inspector records newest first before pagination. Use stable storage order when no timestamp exists.
- Show app-originated HTTP requests and completed database writes in Debug → Activity Log. Include status, elapsed time, and pretty-printed structured values.
- Redact account payloads, credentials, and signed URL query values. Keep the newest 100 entries in memory. Show a size summary for activity payloads over 32 KiB.
- Store the implemented Pip tools and skills in the bundled `pip-capabilities.json` catalog and list them in Debug → Pip Tools & Skills.
- Keep the Agent actions journal separate from the capability catalog.
- Record completed replies, lookups, care actions, and successful replays with an execution time and outcome.
- Mark actions triggered by a caregiver message as reactive. Use proactive for an autonomous model action with no source message.
- Write reactive journal rows atomically with their reply or care changes. Keep older edit history readable.
