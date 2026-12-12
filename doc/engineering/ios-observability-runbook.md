# iOS observability runbook

## Set up

- Use the worktree, simulator UDID, and DerivedData path in the [observability role guide](../../ios/observability/agent.md#isolated-workspace-and-simulator).
- Use synthetic care entries and maintain the normal privacy settings on the test device.
- Prepare the checked model inputs with `app/LocalModel/prepare.sh`.
- Use the shared local development bundle ID `agentbaby.cslilingfei.gmail.com` from the [signing handoff](https://github.com/Lingfei-Li/agentbaby/blob/main/coding-agent-setup/ios/dev-signing-handoff.md).
- Pass `AGENTBABY_BUNDLE_ID=agentbaby.cslilingfei.gmail.com` to local builds and check the built `Info.plist` before installation.
- The local development and canonical apps have separate data containers and sign-in sessions.
- Keep the health subsystem `com.agentbaby.ios.health` unchanged across these builds.
- Keep local reports, traces, and test output in the ignored DerivedData directory. Share counts, timings, safe error classes, and reviewed method names.
- Use Console on a connected device or `xcrun simctl spawn "$device" log show --last 10m --predicate 'subsystem == "com.agentbaby.ios.health" AND category == "event"'` on the assigned simulator.
- Group health events by process, then by operation ID. Start a new group when the process relaunches.
- Call `HealthDiagnostics.snapshot()` in a local debug session when you need the most recent 256 in-process events.
- Examine the older stage that first failed. A later failed receipt, rollback, or screen load can share the same root cause.

## Storage, turn, and capture

| Check | Evidence |
| --- | --- |
| Storage startup | Compare directory, open, migration, legacy import and state read outcomes. Preserve the first error. Reproduce interrupted migration or protected-data access with a new local fixture. |
| Storage write | Look for the committed transaction and applied-state events. Inspect rollback and original SQLite codes after a failure. |
| Turn and replay | Use submit-to-feedback and submit-to-reply with the same ID. Use provider, model load, generation, validation, commit and application durations to locate delays. |
| Camera and voice | Measure from start to readiness and first usable result. Check denied permission, interruption, and restart on hardware. Use the simulator bridge only for synthetic transport checks. |
| Account and API | Follow attempt numbers, HTTP status, allowed error classes and retry delay in milliseconds. Compare Keychain OSStatus only against published Security constants. |

- The `transaction` duration covers SQLite COMMIT. The `write` duration covers the full persistence call up to durable commit. The `applied` duration measures updating in-memory care and chat state.
- The `feedbackRow` and `replyRow` timings are cumulative from submission to an observed SwiftUI row. iOS 18 and later use the scroll viewport callback. Earlier supported versions use the view appearance callback.
- The 256-event buffer overwrites the oldest entries. A missing row event can mean the row never appeared during the active operation.
- Measure display latency separately with the Animation Hitches instrument or video timestamps on named physical devices. Record p50, p95, sample count, OS, app build, and cold or warm model conditions. Check the [beta latency targets](specs-overview.md#beta-checks).
- The inspector opens a read-only SQLite snapshot on a background task. It limits a snapshot to 50,000 rows, 32 MiB of SQLite text and blob values, and 512 KiB per row. These limits bound source values before Swift decoding. Swift records and presentation consume additional memory.
- An inspector `limit` code means that inspection stopped before returning an incomplete collection. Normal care uses its own database connection and existing storage limits.

## Crash and hang triage

- Archive the exact Release build with its dSYM. Record build number, source commit, OS version, and architecture. [Apple build symbols](https://developer.apple.com/documentation/xcode/building-your-app-to-include-debugging-information)
- Collect a local report from Xcode Device Hub → Reports → Crashes. Older Xcode versions surface device logs in Devices and Simulators. Use the matching app dSYM, plus framework symbols for any failing embedded framework. [Apple report collection](https://developer.apple.com/documentation/xcode/diagnosing-issues-using-crash-reports-and-device-logs)
- Compare `xcrun dwarfdump --uuid "$binary"` and `xcrun dwarfdump --uuid "$dsym"` to the report image UUID and architecture.
- Open the report in Xcode or resolve an app frame with `xcrun atos -arch arm64 -o "$dsym/Contents/Resources/DWARF/AgentBaby" -l "$loadAddress" "$frameAddress"`. Confirm a method name and line in the matching build. [Apple symbolication](https://developer.apple.com/documentation/xcode/adding-identifiable-symbol-names-to-a-crash-report/)
- For an unresponsive view, record the reproduction time and stage. Capture Instruments Time Profiler and Hangs on the matching build. Examine the main thread, blocked waits, and overlapping `Health stage` signposts. [Apple responsiveness guide](https://developer.apple.com/documentation/xcode/improving-app-responsiveness/)
- Record a separate result for a deliberate local crash probe, a controlled main-thread hang, and a shipped-device report. A MetricKit callback shows delivery of an aggregate count only.
- Keep raw crash reports, stack traces and OS logs locally. Before sharing an excerpt, remove absolute paths, account data, and any private identifiers. Share the method, safe classification and timing needed to reproduce the fault.

## Verification

- Run `app/ObservabilityTests/verify.sh "$device" "$derived"` on the dedicated simulator and use the paths from the role guide.
- The workflow defaults to `agentbaby.cslilingfei.gmail.com` and checks the Debug and Release bundle identifiers. Pass a third bundle ID argument only when explicitly testing another build.
- The workflow runs host Swift checks, eleven signed Debug UI tests, and a Release UI privacy check. It checks the Release binary for detailed diagnostic symbols and scans Release app-owned health events for synthetic private markers.
- The correlation gate separates controlled turns from the bundled-model run and verifies replay validation before its committed write.
- The Debug suite uses a controlled local provider to verify submission, feedback, provider completion, validation, durable writes, application, and viewport observation. Exercise the shipped model separately to verify generation and measure its latency.
- Run `app/ObservabilityTests/verify-bridge.sh "$device" "$derived"` after a Debug build to exercise denial, readiness, first result, and failure through a local synthetic WebSocket peer. It uses a generated one-pixel frame and synthetic text. It requires no camera or microphone.
- The bridge workflow reads the built bundle ID and uses it for installation, container lookup, and the Xcode test override.
- Keep checks and unverified device scenarios in the [Engineering backlog](backlog.md#ios-observability).

## Simulator evidence

- Integration source: `2439d8d`; verification workflow: `548352d`; main baseline: `20970b2`.
- Use the dedicated iPhone 18 Pro simulator on iOS 27.2 with Xcode 27.2.
- Use `agentbaby.cslilingfei.gmail.com` in both configurations.
- Keep normal simulator signing enabled with `CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-`.
- The Google cancellation check hung before browser presentation with signing disabled. The same check failed with the unchanged Account implementation from main. Normal simulator signing passed with the integrated code and recorded a cancelled account operation.
- The full signed workflow passed in worktree `.derivedData/observability.YKOZt0`: host checks, ten Debug UI tests, Release privacy, account cancellation, and turn correlation.
- The focused local-tracking replay test passed in `.derivedData/pr37-integration/replay-help-tests.xcresult` after correcting its validation timing.
- The log check confirmed validation before the committed replay write. Its negative fixture rejected a missing validation event.
- The capture bridge check passed in `.derivedData/observability-bridge.wEGFOk`. It verified denial, readiness, first camera and speech results, disconnect classification, and exclusion of the fixture transcript and credential from health events.
- The original implementation subagent reviewed the integrated storage, account, model, and capture boundaries. It found no merge blockers and confirmed the timing correction.
- A current Release SIGABRT report matched the arm64 app and dSYM UUID `EA512B91-AD7F-313E-85B4-EC3ED448B9AD`. The matching entry-point lookup resolved `main`. This idle abort report had no app stack frame; it does not establish app-frame crash symbolication for this run.
- [Sanitized measurements](measurements/ios-observability-2026-12-12.csv) contain three controlled turns and one bundled-model turn.
- The controlled provider waits one second. These samples verify stage boundaries and do not establish physical-device latency acceptance.

| Controlled stage | Samples | p50 | p95 |
| --- | --- | --- | --- |
| Submit to feedback row | 3 | 19.97 ms | 96.84 ms |
| Provider | 3 | 1,007.65 ms | 1,036.11 ms |
| Validation | 3 | 2.13 ms | 3.82 ms |
| Final write through commit | 3 | 2.03 ms | 8.22 ms |
| Apply saved state | 3 | 0.07 ms | 0.07 ms |
| Submit to reply row | 3 | 1,101.14 ms | 1,195.27 ms |

- The bundled-model sample observed 48,759.44 ms in the provider and 48,975.50 ms from submission to the reply row. Host load varied. This is one simulator sample.
- Preserve raw xcresults and logs locally in ignored DerivedData.
- Hardware timing, real permission interruptions, protected-data recovery, signed device sessions, MetricKit delivery, and hang profiling remain separate acceptance checks.

## Earlier simulator evidence

- These measurements describe the original PR branch before integration with the newer account and tracking implementation.

- Used Xcode 27.2 and the dedicated iPhone 18 Pro simulator on iOS 27.2.
- After the signing handoff, built, checked `CFBundleIdentifier`, installed, and launched `agentbaby.cslilingfei.gmail.com` on the same simulator. Its synthetic bridge check passed with its separate data container and the existing health subsystem. Full Release verification under the new ID and physical-device signing remain open.
- The Debug workflow passed the inspector read, detailed-log reset, failed-provider trace, and three successful synthetic turns. The first turn committed a wet diaper entry and its reply. The next two committed chat replies.
- Each synthetic turn used a deliberate one-second provider wait. These samples check the measurement boundaries on the simulator. Use a device trial for the beta targets.
- The small sample uses the median for p50 and the nearest-rank value for p95.

| Stage | Samples | p50 | p95 |
| --- | --- | --- | --- |
| Submit to feedback row | 3 | 71.56 ms | 205.90 ms |
| Provider | 3 | 1,024.92 ms | 1,038.69 ms |
| Validate and prepare reply | 3 | Under 0.01 ms | 1.25 ms |
| Final write through commit | 3 | 3.62 ms | 13.10 ms |
| Apply saved state | 3 | 0.10 ms | 0.17 ms |
| Submit to reply row | 3 | 1,230.50 ms | 1,388.62 ms |

- All five Data Inspector UI cases passed on the work leading to this implementation. They exercised seeded reset, the file list and photo preview, a persisted care entry, all 80 bundled sample records across pages, and preferences.
- Host verification read and prepared 12,000 synthetic chat rows in 15.59 ms. It formatted 20 details in 1.35 ms and rejected 100 requests to format a 4 MB field in 0.31 ms. These are host measurements.
- A separate host check saved and reopened a 1.9 MB synthetic care note and a nested draft. Activity Log gave a size omission for both writes. The saved values remained intact.
- The bundled-model diaper test reached feedback in 297.02 ms and loaded weights in 438.82 ms. It timed out before a receipt. A two-second process sample found the worker in llama.cpp BLAS and CPU graph compute and the main thread in its run loop.
- The synthetic p95 feedback observation exceeded 100 ms. Physical-device latency acceptance remains open.
- Release launched, submitted a synthetic private-marker message, and committed its initial write. Health logs omitted the message marker. The Release UI and binary omitted Activity Log and Traces.
- The Release executable and dSYM matched for arm64 and x86_64. A deliberate SIGABRT sent to the verified Release process on the assigned simulator produced a local EXC_CRASH report. The arm64 dSYM resolved its AgentBaby frame to `main`. Real-device reports and MetricKit delivery remain open.
- The same bundled-model care test passed on the merged baseline `7bd12cf` and on a repeat with this implementation. The XCTest took 31.08 seconds on baseline and 38.59 seconds on the repeat. Both confirmed one diaper record. Host load varied between runs.
- The successful bundled-model turn measured 73.48 ms to feedback, 193.74 ms for cold weights, 11,996.39 ms and 12,097.34 ms in the two generation calls, 1.59 ms for validation, 12.19 ms through the final write, and 24,484.28 ms from submission to the reply row. This is one simulator run. Continue checking inference latency on physical iPhones.
- The synthetic bridge verified camera and microphone denial, then delivered a one-pixel frame and speech fixture on retry. The camera first result arrived in 12.98 ms and the speech result in 22.51 ms. The socket disconnect recorded `transport/57`. The synthetic transcript and bridge credential were absent from health events.
- Physical camera and microphone access, system interruptions, and protected data recovery remain open. The unsigned simulator checked the Keychain read result. Signed session writes and refresh remain open.
