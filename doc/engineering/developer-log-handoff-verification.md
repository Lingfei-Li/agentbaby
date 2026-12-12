# Developer Log handoff verification

## Scope

- Verify the native work left in [handoff 42](https://github.com/Lingfei-Li/agentbaby/issues/42).
- Test merged [Developer tools PR 24](https://github.com/Lingfei-Li/agentbaby/pull/24) and [Developer Log PR 38](https://github.com/Lingfei-Li/agentbaby/pull/38) together.
- Use source commit `9485a2ce5f34aa8cc25908ab4568d227ef90e646` plus the UI checks in this pull request.
- Follow the [Developer Log contract](specs-overview.md#debug-activity-and-capability-catalog) and [LLM trace contract](specs-overview.md#llm-traces).
- Preserve the separate observability instrumentation in [draft PR 37](https://github.com/Lingfei-Li/agentbaby/pull/37).

## Environment

| Resource | Value |
| --- | --- |
| Verification date | 2026-12-12 · Asia/Shanghai |
| Xcode | 27.2 · 27B52 |
| Simulator | AgentBaby iOS Observability · iPhone 18 Pro · iOS 27.2 |
| Simulator UDID | `4ED029DC-7A57-4DB6-BAC7-82A71419F1F6` |
| Installed bundle ID | `agentbaby.cslilingfei.gmail.com` |
| Worktree | `/Users/rouyiding/.codex/worktrees/ios-observability/AgentBaby` |
| DerivedData | Worktree `.derivedData` |

## Checks

| Check | Result |
| --- | --- |
| Host severity, account and URL redaction, clear race, manual exchange, and retention checks | Passed |
| Debug simulator build and required Pip regression gate | Passed |
| Live health request and database details | Passed · HTTP 200 and stored bottle details |
| Failed provider trace and API/LLM filtering | Passed · input, model, error, and visible failure retained |
| Combined filters, empty states, manual clear, and care reset | Passed · both activity and trace stores cleared |
| Original LLM details opened from the combined feed | Passed · synthetic input, model, and failure retained |
| Release simulator build and developer UI exclusion | Passed · Settings hides Developer, Developer Log, and Traces |

## Evidence and reproduction

- Run `DebugCenterTests.testLogsDatabaseWriteAndLiveHealthRequest`, `PipTraceTests.testFailedProviderRetainsInputAndError`, and `PipTraceTests.testDeveloperLogFilterCombinationsAndCareReset` in Debug.
- Run `DebugCenterTests.testDeveloperLogIsUnavailableInRelease` in Release.
- UI filter coverage includes Info, Error, All levels, API, Database, Storage, LLM, and All categories.
- Warning classification is covered by the host checks.
- Visually checked the synthetic screenshot attachments below. Resized copies are included for review; originals remain in the test result bundle.
- ![Combined API and database entries](evidence/developer-log-handoff/combined-api-database.jpg)
- ![Error level with the LLM category](evidence/developer-log-handoff/error-llm.jpg)
- ![Info level with no matching LLM entries](evidence/developer-log-handoff/info-llm-empty.jpg)
- Keep raw build logs and test results in worktree `.derivedData/developer-log-handoff/`.
- `debug-tests.xcresult` contains three passed tests and no failures or skips.
- `release-tests.xcresult` contains one passed test and no failures or skips.
- `debug-details-tests.xcresult` contains the passed rerun with the combined-feed detail assertions.
- Run host checks with `xcrun swiftc -DDEBUG app/AgentBaby/DebugActivityLog.swift app/DevAPITests/DebugLogChecks.swift -o .derivedData/developer-log-handoff/debug-log-checks` and the resulting executable.
- Use `app/AgentBaby.xcodeproj`, scheme `AgentBaby`, and the simulator UDID above for native checks.
- Pass `-parallel-testing-enabled NO`, `-skipPackageUpdates`, `-onlyUsePackageVersionsFromResolvedFile`, and `-skipPackagePluginValidation` to headless Xcode commands.
- Keep package versions pinned to the checked-in `Package.resolved`.
- Use `CODE_SIGNING_ALLOWED=NO` and `ONLY_ACTIVE_ARCH=YES` for simulator builds.
- Set `AGENTBABY_BUNDLE_ID=agentbaby.cslilingfei.gmail.com` explicitly for Release so both configurations use the shared local app identity.
- Check `CFBundleIdentifier` in the built app before installation.

## Boundaries

- This handoff verifies local Debug diagnostics and their exclusion from Release.
- Detailed Developer Log and LLM trace payloads remain in memory on the device.
- This change adds no cloud collector or user-session trace dashboard.
- Broader storage, capture, operation timing, and Release health work remains in draft PR 37 and the [observability backlog](backlog.md#ios-observability).
- Physical-device checks, symbolicated crash evidence, and hang investigations remain outside this simulator handoff.
