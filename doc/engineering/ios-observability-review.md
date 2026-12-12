# iOS observability review

## Scope and status

- Reviewed on December 12, 2026.
- Engineering owns this review and its follow-ups.
- The dedicated worktree starts at `add2ba566cb09c06e1f21a232f8d617c9c6189ab`.
- The [role guide](../../ios/observability/agent.md#isolated-workspace-and-simulator) records the worktree, branch, and dedicated simulator.
- The shared checkout was inspected read-only after moving this task into its own worktree.
- That checkout has an uncommitted SQLite migration in `app/AgentBaby/CareDatabase.swift` and related changes.
- Those changes were not copied into this branch or treated as shipped behavior.
- Findings below apply to the committed baseline unless the migration note says otherwise.
- This change delivers a role guide, routing entry, review, and backlog items.
- Runtime fixes remain proposed.
- No product principles or runtime specs changed.
- Engineering review of the new role and proposals remains pending.

## Existing coverage

| Component | What is already useful | Evidence |
| --- | --- | --- |
| Activity Log | Local Debug-only HTTP activity and successful ledger writes. | [Logger](../../app/AgentBaby/DebugActivityLog.swift), [ledger](../../app/AgentBaby/Care.swift) |
| Activity limits | Keeps 100 entries and replaces stored payloads over 32 KiB with a size summary. | [Logger](../../app/AgentBaby/DebugActivityLog.swift) |
| Account requests | Omits headers and replaces account request and response payloads. | [Account](../../app/AgentBaby/Account.swift), [logger](../../app/AgentBaby/DebugActivityLog.swift) |
| LLM traces | Local Debug-only model stages, prompts, output, provider timing, and final outcome. | [Traces](../../app/AgentBaby/PipTrace.swift), [model](../../app/AgentBaby/LocalPipModel.swift) |
| Trace clearing | Keeps 50 entries and rejects late results from a cleared trace session. | [Traces](../../app/AgentBaby/PipTrace.swift) |
| Data Inspector | Local files, records, action history, and paged presentation. | [Inspector](../../app/AgentBaby/DataInspector.swift) |
| Model privacy | Disables llama.cpp runtime logging because it can include token text. | [Model](../../app/AgentBaby/LocalPipModel.swift) |

## Components needing updates

| ID | Priority | Component and source evidence | Finding and impact | Proposed update |
| --- | --- | --- | --- | --- |
| OBS-01 | P1 | `CareStore.init` and `persist` in [Care.swift](../../app/AgentBaby/Care.swift) | Startup catches retain only `unavailable`. Write failures leave no diagnostic entry. The committed successful-write event lacks the status and elapsed time required by the debug activity spec. | Record content-free startup stages and read/write outcomes with error domain, code, and elapsed time. Preserve the original failure for local debugging. |
| OBS-02 | P1 | [App entry](../../app/AgentBaby/AgentBabyApp.swift), [logger](../../app/AgentBaby/DebugActivityLog.swift), [traces](../../app/AgentBaby/PipTrace.swift), [account](../../app/AgentBaby/Account.swift) | Detailed diagnostics compile only in Debug. No app-owned structured Release health events, signposts, or MetricKit subscriber were found. Logs disappear on process exit. | Define a small local diagnostic interface for Release. Add content-free lifecycle and failure events. Establish a symbolicated crash and hang review process before selecting any external reporting service. |
| OBS-03 | P1 | `sanitize`, `clear`, and `send` in [DebugActivityLog.swift](../../app/AgentBaby/DebugActivityLog.swift); reset paths in [AgentBabyApp.swift](../../app/AgentBaby/AgentBabyApp.swift) | Payload URLs are sanitized only when they have a query. A synthetic test retained a URL password and fragment without a query. Care resets clear LLM traces but leave old care payloads in Activity Log. HTTP completions can append after Activity Log is cleared. | Sanitize all URL values. Define reset retention explicitly. Give activity clearing the session guard already used by LLM traces. Keep detailed care payloads local and Debug-only. |
| OBS-04 | P1 | `reply` and `finish` in [PipTrace.swift](../../app/AgentBaby/PipTrace.swift), send and replay in [AgentBabyApp.swift](../../app/AgentBaby/AgentBabyApp.swift), generation in [LocalPipModel.swift](../../app/AgentBaby/LocalPipModel.swift) | Trace rows appear after the provider returns. Provider elapsed time stops before validation, durable save, and visible UI completion. Database and model events have no shared diagnostic operation ID. Existing p95 targets cannot be assessed from these measurements. | Measure submit, model load, generation, validation, commit, and visible completion separately. Correlate them with a local operation ID. Expose active and cancelled operations without recording private content in Release. |
| OBS-05 | P1 | [LiveCamera.swift](../../app/AgentBaby/LiveCamera.swift), [VoiceCapture.swift](../../app/AgentBaby/VoiceCapture.swift), [SimulatorCaptureClient.swift](../../app/AgentBaby/SimulatorCaptureClient.swift) | Camera setup collapses to a Boolean. Vision errors use `try?`. Speech failures become generic UI messages. Bridge disconnects lose the transport error. No app-owned capture timing or interruption diagnostic trail was found. | Record permission, setup, interruption, recognition, and bridge outcomes with stable error classes. Measure start-to-ready and first-result time. Exclude frames, transcripts, audio, and bridge credentials. |
| OBS-06 | P2 | [DebugActivityLog.swift](../../app/AgentBaby/DebugActivityLog.swift), [DevPipAPI.swift](../../app/AgentBaby/DevPipAPI.swift), [Account.swift](../../app/AgentBaby/Account.swift) | HTTP entries have status and duration but no logical attempt chain or retry timing. Redacted account bodies also remove the useful service error class. Keychain status is reduced to missing session or generic storage failure. | Add allowlisted service error classes, attempt numbers, cancellation state, and retry timing. Record Keychain OSStatus and operation without credential values. |
| OBS-07 | P2 | `InspectorReader`, `InspectorPage`, and file enumeration in [DataInspector.swift](../../app/AgentBaby/DataInspector.swift); `inspectLedger` in [Care.swift](../../app/AgentBaby/Care.swift) | Store failures use one generic message. Pagination happens after full records are loaded. Reads and JSON formatting run synchronously on the UI path. The activity size cap is applied after full sanitization and serialization. | Show a safe local diagnostic code. Measure large-store reads and formatting. Bound work before allocation where possible and move expensive inspection off the UI path. Add trace byte limits as well as entry limits. |
| OBS-08 | P1 | [DebugCenterTests.swift](../../app/AgentBabyUITests/DebugCenterTests.swift), [PipTraceTests.swift](../../app/AgentBabyUITests/PipTraceTests.swift), [ContractChecks.swift](../../app/DevAPITests/ContractChecks.swift) | Tests cover useful Debug flows and synthetic transport behavior. No focused redaction, clear-during-request, reset retention, failed-storage diagnostic, or Release privacy checks were found. | Add focused regression checks for those boundaries and run them as part of the native verification workflow. Keep simulator and physical-device evidence separate. |

## Migration notes

- The shared checkout's SQLite `persist` adds committed status and elapsed time to successful writes.
- Reuse that improvement when the migration lands.
- Its startup catch still reduces failures to `unavailable`.
- Its `recentChat`, `chatLine`, and unresolved-offer reads use `try?` and can present errors as empty or missing results.
- Its `CareDatabase.Failure` carries a numeric SQLite code without an operation or migration stage.
- Extend OBS-01 to distinguish an empty result from a failed read after the storage owner settles the migration.
- Verify SQLite open, migration, transaction failure, rollback, and protected-data recovery with the storage owner.

## Work order and review

- Start with OBS-01 and OBS-03 to improve failure evidence and close the reproduced redaction gap.
- Define the shared diagnostic interface for OBS-02 before adding events across the app.
- Add OBS-04 and OBS-05 timing at the real operation boundaries.
- Add OBS-08 regression checks alongside each fix.
- Follow with OBS-06 and measured OBS-07 improvements.
- Engineering reviews event fields, retention, storage integration, and the Release contract.
- ML Engineering and the Interaction Mode Engineer review inference and capture timing.
- Product and Design review any new caregiver controls, consent, or changed reset behavior.
- Put agreed behavior and acceptance checks in [Engineering specs](specs-overview.md) before runtime changes.
- Track implementation in the shared [Engineering backlog](backlog.md#ios-observability).

## Role and workspace checks

- Created `codex/ios-observability` in its own worktree.
- Attached that worktree to this chat.
- Created the dedicated iPhone 18 Pro simulator on iOS 27.2.
- Recorded simulator UDID `4ED029DC-7A57-4DB6-BAC7-82A71419F1F6` in the role guide.
- The simulator remains available for this role's app checks.

## App inspection checks

| Check | Result | Limit |
| --- | --- | --- |
| Synthetic Dev API contract executable | Passed fixture, replay, error, cancellation, manifest, and digest checks. | Stub transport; no live service calls. |
| Temporary logger probe | Passed newest-100 retention, nested credential redaction, signed query redaction, oversized payload summary, and clearing current entries. | Host Swift executable; no simulator UI. |
| Temporary URL redaction probe | Reproduced a retained password and fragment in a URL without a query. | Synthetic values only; no external disclosure observed. |
| Existing Debug UI tests | Inspected success, provider failure, and trace clearing assertions. | Not executed during this documentation review. |
| Capture and Release monitoring | Source inspected. | No camera, microphone, Release binary, crash, hang, or physical-device tests. |
| Latency targets | Instrumentation gaps recorded. | No p50 or p95 measurements claimed. |

- Temporary probes lived outside the repository.
- Proposed runtime fixes remain unimplemented and unverified.
