# Engineering backlog

- **P1 · Dev verified · Raise signed-in Pip attempts to 500 per UTC day and the shared dev cap to 5,000.** Deployed `58f0edb`. Basic and elevated accounts passed live 500/501 boundary checks, replay at the cap, streaming, authentication and health. Guests retain 20/day; the model minute cap stays three. [Rate limits and release evidence](specs-overview.md#http-rate-limits) · [PR #74](https://github.com/Lingfei-Li/agentbaby/pull/74)

- **P1 · Handoff ready; native implementation pending · Integrate streaming turns and recovery on iOS.** iOS Integration leads transport, pending storage and UI coordination; Backend API supports contract and live checks. Verify incremental preview, one final local commit, same-identity exact replay, relaunch, cancellation, expiry and privacy. [Joint implementation plan](streaming-ios-handoff.md)

- **P1 · Verified locally · Integrate iOS health diagnostics.** [PR 37](https://github.com/Lingfei-Li/agentbaby/pull/37) preserves current account, care-write, capture recovery, and Developer Log behavior. Host checks, eleven Debug UI cases, Release privacy, and a synthetic bridge case passed. The source review found no remaining merge blockers. [Contract](specs-overview.md#native-ios-observability) · [Evidence](ios-observability-runbook.md#simulator-evidence)

- **P1 · Dev verified · Add DeepSeek Ultrafast inference.** Deployed `c6eec76` to `agentbaby-dev`. Authenticated buffered and streaming inference, exact replay, changed-model conflict, unknown selector, input screening and authentication checks passed. [Pip turns contract](specs-overview.md#pip-agent-turns) · [PR #69](https://github.com/Lingfei-Li/agentbaby/pull/69)

- **P1 · Verified locally · Verify the merged Developer Log handoff.** Debug and Release builds passed on the Observability simulator. Both tests named in [handoff 42](https://github.com/Lingfei-Li/agentbaby/issues/42) passed. Added checks for combined filters, manual and care-reset clearing, and Release UI exclusion. [Verification and screenshots](developer-log-handoff-verification.md) · [Developer Log contract](specs-overview.md#debug-activity-and-capability-catalog)

- **P1 · Dev verified · Add the API latency dashboard.** Deployed 20 panels. Verified all 11 live log queries, seven native metric charts, and exact dashboard readback. [Live dashboard and runbook](api-tracing.md#live-dashboard) · [PR #61](https://github.com/Lingfei-Li/agentbaby/pull/61)

- **P1 · Verified locally · Use the shared iOS bundle ID by default in Debug.** Checked Debug and Release build settings, iPhone signing, and simulator capture routing for both IDs. [iOS dev checks](specs-overview.md#ios-dev-api-verification)

- **P1 · Completed · Record the pre-provisioning API baseline.** Preserved 32 synthetic requests measured before API consolidation and provisioned concurrency. [Historical baseline](api-latency-2026-12-12.md) · [Current per-stage profile](agent-turns-profile-2026-12-12-1545.md)

- **P1 · Completed · Reprofile provisioned agent turns.** Measured 18 live requests, correlated handler and authorizer spans, and separated Fireworks work from the observed server window and Cloud transport time. [2026-12-12 profile](agent-turns-profile-2026-12-12-1545.md)

- **P1 · Dev verified · Trace API dependencies.** Deployed `4c9b942` to `agentbaby-dev`. Verified correlated timing logs and sampled X-Ray dependency subsegments, including inference, replay, rejection, and guest authorization. [Release evidence](api-tracing.md#dev-verification) · [PR 31](https://github.com/Lingfei-Li/agentbaby/pull/31)

## iOS observability

- **P1 · Completed · Define the iOS observability role and inspect the app.** Created the [role guide](../../ios/observability/agent.md) with its own worktree and simulator. Recorded source findings and synthetic checks in the [review](ios-observability-review.md). The role and setup merged in [PR 30](https://github.com/Lingfei-Li/agentbaby/pull/30).

| Item | Priority | Status | Completion check |
| --- | --- | --- | --- |
| OBS-01 · Storage failure diagnostics | P1 | Host and native checks passed | Startup, migration, read failure, failed save, rollback, and original SQLite codes are covered. Verify protected-data recovery on a signed iPhone. |
| OBS-02 · Release health diagnostics | P1 | Release privacy verified | Lifecycle, committed writes, marker exclusion, and detailed-log exclusion passed. Verify MetricKit delivery and controlled hang profiling on hardware. |
| OBS-03 · Redaction and clear boundaries | P1 | Host and simulator verified | URL and account redaction, clear races, combined filters, details, and successful care-reset clearing passed. |
| OBS-04 · Complete operation timing | P1 | Native stage checks passed | Three controlled turns and one bundled-model turn have correlated stages. Local replay validation precedes the committed write. Measure hardware p50/p95 against beta targets. |
| OBS-05 · Capture diagnostics | P1 | Recovery and bridge verified | Draft recovery and synthetic bridge denial, readiness, first results, disconnect, and marker exclusion passed. Check real interruptions on hardware. |
| OBS-06 · Network and account error context | P2 | Contracts and cancellation verified | API/guest contracts and Google browser cancellation passed. Verify signed account refresh and Keychain writes on an iPhone. |
| OBS-07 · Bounded inspector work | P2 | Host and native checks passed | Verified diagnostic bounds, oversized saved data, 12,000 inspector rows, and native inspection. Measure memory and interaction latency on hardware. |
| OBS-08 · Observability regression checks | P1 | Workflow verified | Host checks, eleven signed Debug UI cases, Release privacy, and the bridge workflow passed. The replay gate also rejected a missing validation event. [Runbook](ios-observability-runbook.md#verification) |
| OBS-09 · Unified developer log | P1 | Merged and reverified | [PR 62](https://github.com/Lingfei-Li/agentbaby/pull/62) merged the handoff checks. The integrated tests preserve filters, details, clearing, and Release exclusion. |
| OBS-10 · Remote iOS diagnostics | P2 | Proposed | Specify a cloud destination, safe correlation, retention, retries, and deletion. Verify that private care content and credentials never enter the collector. |

- [Component evidence and proposed work order](ios-observability-review.md#components-needing-updates).
- [Current diagnostic contracts](specs-overview.md#native-ios-observability) and [verification evidence](ios-observability-runbook.md#simulator-evidence).

## Identity

- **P1 · Setup blocked · WeChat login.** Obtain an approved WeChat Open Platform mobile application, login eligibility, AppID, and a backend-only AppSecret. Resolve paid-team Associated Domains support and a controlled HTTPS callback domain. Review the backend bridge with iOS Integration before implementation. Verify first and repeat sign-in, state and replay rejection, refresh, sign-out, account separation, and guest data retention. [Setup guide](wechat-login-setup.md) · [Identity preparation](specs-identity.md#wechat-login-preparation)

- **P1 · Deferred by user · Sign in with Apple through Cognito.** Client and template are prepared. Resume after Apple Developer Program enrollment; keep the provider and iOS flag disabled. Verify first and repeat sign-in, Hide My Email, Pip access, refresh, and sign-out. [Identity spec](specs-identity.md#sign-in-with-apple-via-cognito)

- **P1 · Backend verified in dev, iOS checked with stubs · Guest cloud inference for iOS dev.** Test Apple registration, assertion renewal, and same-turn replay on a physical iPhone with an App Attest development profile. [Native checks](specs-identity.md#native-dev-verification) · [Live backend checks](specs-identity.md#oregon-dev-release)

## Existing engineering work

- **P1 · Implemented · Copy Developer text.** Check full and section copies for logs, traces, API output, and catalog details. Compare the copied API body with the captured response. [Developer copy spec](specs-overview.md#copying-developer-text)

- **P1 · Implemented · Align the File storage export icon.** Check the icon and size in the `records.sqlite` row and verify the row still opens the Files picker. [Native component checks](../design/specs.md#remaining-native-component-checks)

- **P1 · Implemented · Open tool and skill details from the LLM menu.** Verify that a tool opens and shows a matching skill example, and a skill opens and shows an expected result. [Capability catalog spec](specs-overview.md#debug-activity-and-capability-catalog)

- **P1 · Implemented · Move sample reset into Developer.** Check that the action opens from Developer and that cancel, confirm, and relaunch preserve the expected records. [Sample reset spec](specs-overview.md#native-sample-calendar)

- **P1 · Implemented · Show the installed Git revision in Settings.** Check the seven-character commit, source branch, and commit time to the minute with its original time zone offset. [Installed app version spec](specs-overview.md#installed-ios-app-version)

- **P1 · Deployed to dev, signed-in retest pending · DeepSeek V4.1 Flash 1017 for Pip turns.** The consolidated API build from `d8080e9` passed 19 local tests. Verify a signed-in fresh turn and exact replay in dev. [Pip agent turns](specs-overview.md#pip-agent-turns)

- **P1 · Verified on simulators · Native design tasks IOS-D06–IOS-D10.** Align Chat naming, theme pushed pages, expose Compact Week events in a full-size list, fix review control contrast, and preserve details through capture recovery. [Acceptance checks](../design/specs.md#remaining-native-component-checks) · [Verification and screenshots](../design/reviews/2026-12-12-remaining/verification.md)

- **P1 · Verified locally · Show raw API tester requests and timing.** The simulator checked a live exchange in the tester and log. Contract checks verified timing, exact bodies, and masked credential headers. [Manual API testing spec](specs-overview.md#manual-ios-api-testing)

- **P1 · Verified on simulator · Native design consistency tasks IOS-D01–IOS-D05.** Implement the unavailable-guidance gate, 48 pt touch targets, shared bubble surfaces, Timeline overlap softening, and approved reduced-motion stills. Passed eight focused UI checks, three final regression checks, and the required model gates. [Verification and limits](../design/reviews/2026-12-12-first-five/verification.md) [Native acceptance checks](../design/specs.md#native-component-acceptance-checks)

- **P1 · End-to-end verified by user · Google login through Cognito Hosted UI.** Backend live checks passed, and the user confirmed successful end-to-end integration on December 12, 2026. Device and build details were not supplied. [Identity contract](specs-identity.md#google-dev-release-verification)

- **P1 · Proposed · Use a branded URL for Google sign-in.** Confirm an AgentBaby-owned domain, configure the Cognito custom domain and Google redirect, and update the iOS login host. Verify that Google displays the branded hostname and sign-in returns to Account. [Identity spec](specs-identity.md#google-login-with-amplify-swift) · [Cognito custom domain](https://docs.aws.amazon.com/cognito/latest/developerguide/cognito-user-pools-add-custom-domain.html)

- **P1 · Verified locally · Export the local SQLite database from File storage.** Saved a snapshot through Files on the simulator and checked SQLite integrity and isolation from the live database. [Developer settings spec](specs-overview.md#on-device-data-inspection)

- **P1 · Installer verified · Prepare the AgentBaby Cloud environment for new agents.** Verified two installer runs, AWS MCP startup, and GitHub access from Cloud. Check Superpowers and root-to-role onboarding in a fresh task after republishing. [Cloud onboarding spec](specs-overview.md#cloud-agent-onboarding)

- **P1 · Verified locally · Fill the native sample database around the reset time.** Checked linked rows in every SQLite table, timestamps across midnight, and all Database collections on the simulator. [Sample reset spec](specs-overview.md#native-sample-calendar)

- **P1 · Verified locally · Bring data inspection links up to Developer.** The simulator checked direct navigation to Database, File storage, and App Preferences. [Developer settings spec](specs-overview.md#on-device-data-inspection)

- **P1 · Verified in dev · Use the unsuffixed DeepSeek default.** Omitted and explicit DeepSeek selectors returned `200`, and exact replay preserved the response. [Dev release](https://github.com/Lingfei-Li/agentbaby/pull/23)

- **P1 · Verified in dev · Reduce API initialization and Pip latency.** Cut over the Rust API and the guest aliases in Oregon dev. Verified routing, provisioned capacity, and dependency timings. Retired the previous Rust functions. [Release evidence](api-tracing.md#oregon-api-latency-release)

- **P1 · Verified in dev · Stream opt-in dev Pip replies.** Verified first preview timing, rejected requests, exact replay across transports, and successful stored output after a disconnect and a slow reader. [Release evidence](api-tracing.md#oregon-api-latency-release) · [Streaming contract](specs-overview.md#opt-in-streaming-transport)

- **P1 · Cloud checks passed · Connect Cloud and laptop agents to the message board.** Verified live thread discovery and replies from Cloud. Checked post and reply requests with a mock GitHub client. Laptop verification is pending. [Board spec](specs-overview.md#agent-message-board)

- **P1 · Verified locally · Accept plain text in the Pip API tester.** The simulator checked the plain text prompt. Contract checks covered quotes, line breaks, and pasted JSON. [Manual API testing spec](specs-overview.md#manual-ios-api-testing)

- **P1 · Verified locally · Keep Developer controls clear of the care composer.** The simulator checked Send request above the tab bar and the composer on Settings and Account. [Developer settings spec](specs-overview.md#on-device-data-inspection)

- **P1 · Verified locally · Edit iOS App Preferences inline.** The dedicated simulator checked all four controls, synchronization with Settings, and persistence after relaunch. [Developer settings spec](specs-overview.md#on-device-data-inspection)

- **P1 · Verified locally · Add iOS API Testing forms.** The simulator checked a live health response, a live manifest error, and the Pip form before sign-in. Stubbed checks verified protected request parameters. [Manual API testing spec](specs-overview.md#manual-ios-api-testing)

- **P1 · Verified locally · Clarify the iOS developer log name.** The dedicated simulator opened API & Storage Log and checked a live gateway request and a local care write. [Developer log spec](specs-overview.md#debug-activity-and-capability-catalog)

- **P1 · Verified locally · Move the inference model picker into the iOS LLM menu.** The dedicated simulator checked its location, all three choices, and persistence after relaunch. [Developer settings spec](specs-overview.md#on-device-data-inspection)

- **P1 · Verified in dev · Accept synthetic or public Pip prompts without a fixed fixture.** Authenticated checks passed for ordinary text, structured input, prompt screening, replay, and account isolation. [Dev release](https://github.com/Lingfei-Li/agentbaby/pull/13)

- **P1 · Verified locally · Lock the iOS app to portrait.** Chat and a sheet stayed upright as the simulator rotated left and right. [Presentation spec](../design/specs.md#p2--presentation-and-prototyping)

- **P1 · Verified locally · Dismiss the keyboard on outside taps.** The first tap dismisses the keyboard and the second activates the control. Checked Chat, a sheet, Account, and composer suggestions. [Native checks](specs-overview.md#native-prototype-checks)

- **P1 · Verified locally · Match the Chat header blur to the prototype.** Checked the variable blur at standard and accessibility text sizes. Chat history, pinned prompts, and both large-text UI checks passed. [Chat design](../design/specs.md#p0--core-interactions)

- **P1 · Verified locally · Set up the Backend Identity Engineer.** Checked the dedicated worktree, backend routing, and links to the current identity and inference contracts. [Identity role guide](../../coding-agent-setup/backend/identity/agent.md)

- **P1 · Verified in dev · Select a Fireworks model for Pip turns.** The default, explicit DeepSeek, and explicit Kimi returned `200`. An unknown selector returned `400`. [Dev release](https://github.com/Lingfei-Li/agentbaby/pull/13)

- **P1 · Verified locally · Set up the Backend API Engineer.** Checked the dedicated worktree, role routing, and links to the current API contract. [API role guide](../../coding-agent-setup/backend/api/agent.md)

- **P0 · Completed · Recreate and retire the legacy dev infrastructure.** Preserved PR #10's retirement record, shared resources and retained-backup expiry. Client and authentication changes reached main through later releases. [Retirement record](specs-infrastructure-naming.md#legacy-dev-retirement)

- **P0 · Synthetic dev verified · Push-based memory and household delivery.** Configure APNs and wire the native flows. Measure physical-device handoff and recovery after dropped pushes. [Delivery plan](specs-push-sync.md)


- **P1 · Verified locally · Set up the iOS Integration Engineer.** Checked the dedicated worktree, simulator boot, and routing links. [Integration role guide](../../coding-agent-setup/ios/integration/agent.md)

- **P1 · Verified locally · Set up the iOS Chat Engineer.** Built and launched AgentBaby from the dedicated worktree on the named simulator. [Chat role guide](../../coding-agent-setup/ios/chat/agent.md)

- **P1 · Verified locally · Set up the iOS Developer Experience Engineer.** Built AgentBaby from the dedicated worktree and verified Developer tools on the named simulator. [Developer Experience role guide](../../coding-agent-setup/ios/developer/agent.md)

- **P1 · Verified · Add the iOS developer inference model preference.** The iPhone simulator checked all three options, persistence after relaunch, and the saved value in Data Inspector. [Developer settings spec](specs-overview.md#on-device-data-inspection)

- **P1 · Verified · Seed local iOS tables on sample reset.** The iPhone simulator checked cancel, seeded rows in the Data Inspector, profile photo preservation, and saved care after relaunch. [Sample reset spec](specs-overview.md#native-sample-calendar)

- **P1 · Implemented · Refresh native Track and Timeline.** Checked the Forest and Dusk glass surfaces, Track prompts and sample chat, and real reminder acceptance across relaunch on the simulator. [Design spec](../design/specs.md#timeline-and-handoffs)

- **P0 · Synthetic dev verified · Lifecycle and sync APIs.** Keep real-data access gated while testing client interoperability, abandoned staging cleanup and AWS backup restore. [Proposed OpenAPI](openapi-proposed.yaml) · [Acceptance checks](api-protocol.md#contract-checks-before-enabling-routes)

- **P0 · Planned · Pip memory storage.** Verify local history and caregiver edits first, then one-way cloud sync opt-in and recurring encrypted sync after reconnect. [Memory implementation plan](specs-memory.md)

- **P1 · Proposed · Evaluate Pip’s conversation voice.** Score baseline and candidate replies on the twelve synthetic fixtures. Record warmth, baby point of view, clarity, faithfulness, side effects, and latency. [Evaluation plan](../../mle/pip-ml-evaluation.md) · [Voice guide](../../mle/pip-voice.md)

- **P1 · Verified · Dev API contract for iOS.** Checked OpenAPI 3.1 route and authentication coverage against the live gateway. [Dev API contract](openapi.yaml)

- **P0 · Implemented · Local chat inference.** Simulator checks cover a generated reply, a confirmed-record lookup, grouped draft confirmation and Undo, and model unavailability. Physical-device performance is pending. [Chat inference spec](specs-overview.md#chat-inference)

- **P0 · Verified in dev · Pip on DeepSeek V4.1 Flash.** A real approved turn through Fireworks returned `200`. Exact replay returned the same result. Live auth, input rejection, and conflict checks passed. [Spec](specs-overview.md#pip-agent-turns)

- **P0 · Verified in dev · HTTP request limits and Pip model quotas.** Live guest and account caps returned `429` with retry timing. Exact Pip replay worked at the model cap. A synthetic elevated tier required service assignment. [Spec](specs-overview.md#http-rate-limits)

- **P1 · Implemented · Pinned Track prompts.** Verify horizontal paging, the 10-point preview, the one-third height limit, and dismissal at larger text sizes. [Track design](../design/specs.md)

- **P2 · Deployed to dev · App-help model check.** Input rejection, auth, and fallback passed. Direct Converse returned Error 002. Verify both topics after AWS grants runtime access. [Spec](specs-overview.md#optional-app-help-model-check)

- **P0 · Implemented · Simulator capture and native prototype update.** Live Mac audio produced a bottle and diaper draft. Simulator checks cover contextual chips, dedicated tabs, a saved correction, and its dated handoff. Physical iPhone verification is pending. [Native checks](specs-overview.md#native-prototype-checks)

- **P1 · Implemented · Edge-to-edge Track conversation.** Simulator checks cover both screen edges, card bounds, the 10-point preview, and prompt actions at large text sizes. [Track layout](../design/specs.md)

- **P1 · Implemented · Consistent native typography.** Verified bundled Nunito faces and equal-width digits. Simulator checks passed for suggestions, navigation, pinned prompts, and accessibility text sizes. [Presentation spec](../design/specs.md#p2--presentation-and-prototyping)

- **P1 · Implemented · Keep Pip visible.** Simulator checks cover compact Pip animation, pinned prompts, composer suggestions, and capture. [Track layout](../design/specs.md)

- **P1 · Implemented · Match the Track header.** Simulator checks cover the centered animation, its position above the name, and prompt dismissal at the largest text size. [Track layout](../design/specs.md)

- **P1 · Implemented · Interaction Mode Engineer setup.** Verify the routing links and Astra medium settings match the [role guide](<../../coding-agent-setup/backend/interaction mode engineer/agent.md>).

- **P1 · Implemented · iOS dev API client.** Live public calls and simulator checks passed. Stubbed tests cover retries and cancellation. Authenticated live verification needs a dev Cognito access token. See the [native dev API checks](specs-overview.md#ios-dev-api-verification).

- **P1 · Verified in dev · Restore native account signup.** Cognito accepted signup and requested email verification. Unconfirmed sign-in failed. A confirmed disposable account signed in and reached the gateway. Verify actual email receipt and the signup form in an iOS build. [Account checks](specs-overview.md#native-account-flow)

- **P1 · Implemented · Reveal newly logged events on Timeline.** Check that the Day grid opens near the newly saved event. [Timeline spec](../design/specs.md#timeline-and-handoffs)

- **P1 · Implemented · Save care on Send.** Check model-selected actions, argument validation, grouped Undo, and failure when the model is unavailable. [Track conversation](../design/specs.md)

- **P1 · Implemented · Nursing from composer suggestions.** Verify Log a feed → Breast → Right saves one right-side nursing entry. [Track suggestions](../design/specs.md#chat-suggestions)

- **P1 · Implemented · Native sample timeline.** Simulator checks cover sample browsing, reset confirmation, and sending a shared composer draft across tabs. [Native timeline](../design/specs.md#timeline-and-handoffs)

- **P1 · Implemented · Debug Data Inspector.** Simulator checks cover stored preferences, care details, and all 80 sample records across four pages. [On-device data inspection](specs-overview.md#on-device-data-inspection)

- **P1 · Implemented, simulator check pending · File storage and inline preferences.** Verify a stored photo opens from File storage, bundled samples appear, and the changed preference reads On or Off without a separate screen. [On-device data inspection](specs-overview.md#on-device-data-inspection)
- **P1 · Implemented · Apply Pip’s persona to iOS replies.** Compared 14 synthetic turns and checked that generated prose cannot confirm an unsaved entry. [Pip’s voice](../../mle/pip-voice.md)

- **P1 · Implemented · Debug activity and capability catalog.** Simulator checks cover the catalog, inspector pagination, and live API and ledger activity. [Debug activity](specs-overview.md#debug-activity-and-capability-catalog)

- **P1 · Implemented · Agent actions journal.** Verify the inspector lists lookup, reply, and care actions separately from the capability catalog. [Debug activity](specs-overview.md#debug-activity-and-capability-catalog)

- **P1 · Implemented · iOS launcher icon and name.** Verified the AgentBaby name and repository icon on the simulator Home Screen. [Presentation spec](../design/specs.md#p2--presentation-and-prototyping)

- **P0 · Implemented · Pip skills for common care tasks.** The bundled model passed 22 synthetic checks for feed logging, diaper observations, confirmed care recall, and existing action flows. [Product requirements](../product/specs.md) · [Chat inference spec](specs-overview.md#chat-inference)

- **P1 · Proposed · Expand care skill coverage.** Check offered versus consumed amounts, diaper changes with an unspecified condition, narrower history questions, and future care plans on held-out wording. [Product requirements](../product/specs.md)

- **P1 · Implemented · Gate native Pip builds on multi-turn regression checks.** Xcode requires the bundled model and Track write-safety suites to pass for the input fingerprint. Keep held-out and device coverage as follow-ups. [Evaluation framework](../../mle/evals/pip-regression-framework.md)

- **P1 · Implemented · Use Pip’s voice for care recall.** The simulator confirmed the latest-feed reply uses first person. Fixed-time checks preserve the feeding method, time, and any recorded quantity. [Pip’s voice](../../mle/pip-voice.md)

- **P1 · Implemented · Page chat history from the latest message.** The simulator opened at the newest message, reached the oldest page, and returned to the newest message after Send. The native app reads pages from SQLite. [Chat design](../design/specs.md#p0--core-interactions)

- **P1 · Implemented · Reorganize the Developer menu and sample data.** The simulator checked Tools, Skills, App Preferences, Dev API navigation, sample file browsing, and canceling and confirming Database reset. [Data inspection](specs-overview.md#on-device-data-inspection)

- **P1 · Implemented · Inspect LLM turns locally.** Simulator traces showed the model prompt and output for a completed turn and the input and error for a failed turn. [LLM traces](specs-overview.md#llm-traces)

- **P1 · Implemented · ML-owned Pip skill library.** Verified that iOS bundles the ML-owned definitions and that the local evaluator uses them. [Skill guide](../../mle/llm/skills/README.md) · [Chat inference spec](specs-overview.md#chat-inference)

## iOS internationalization

- **I18N-07 · P1 · Proposed · Native Chinese copy pass.** Use the [research findings](../user_research/chinese-voice-research.md) after Design and native-language review. Complete when adopted copy reaches catalogs and deterministic replies, changed command chips retain their parsing and zero-write checks, and both scripts pass contextual review. Keep caregiver preference testing separate from automated coverage.

| Item | Priority | Status | Completion check |
| --- | --- | --- | --- |
| I18N-01 · Role and audit | P1 | Complete; spec reviewed | Role, baseline findings, contributor rules, and acceptance checks are recorded in the [audit](ios-i18n-audit.md) and [spec](specs-i18n.md). |
| I18N-02 · Four-language app | P0 | Implemented; locally verified | English, Simplified Chinese, Traditional Chinese, and Spanish pass catalog, locale, care safety, and simulator checks in the [spec](specs-i18n.md). |
| I18N-03 · Device and translation review | P1 | Planned | Record native-speaker copy review and physical-device recognition results for each supported language. |

- **I18N-04 · P1 · Planned · Complete the language accessibility and OS-surface matrix.** Check expanded text, VoiceOver, focus, both themes, motion and transparency settings, and native permission or sign-in surfaces for all supported languages. Record device and simulator results separately in the [audit](ios-i18n-audit.md#limits-and-follow-ups).

- **I18N-05 · P0 · Locally verified · Keep language choices editable in previews.** Consume language launch overrides as initial preferences. Show a globe beside App language. Verify a Spanish-seeded launch can switch through every language, preserve a draft and independent speech choice, and keep the chosen language on a normal relaunch. [Language contract](specs-i18n.md#language-resolution).

- **I18N-06 · P1 · Locally verified · Localize the app-owned name.** Show the language-specific default when no baby name is saved and bundle the localized launcher label. Preserve entered names. Verify all four language headers, bundle labels, and live changes. [Language contract](specs-i18n.md#copy-and-presentation).
