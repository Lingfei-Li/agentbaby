# iOS language audit

## Baseline

- Audited `origin/main` at `20970b2` on 12 December 2026.
- Used an isolated worktree because the shared checkout has unrelated uncommitted changes.
- Read Product, Design, and Engineering first principles and the existing language, tracking, guidance, sample, and native presentation contracts.
- Recorded the [Internationalization Engineer](../../coding-agent-setup/ios/internationalization/agent.md).

## Findings and required changes

| Area | Evidence in baseline | Required change |
| --- | --- | --- |
| Catalog | `app/AgentBaby/Localizable.xcstrings` contains 247 keys and zero localization entries. | Extract missing strings and translate the full active catalog into all three requested languages. |
| Bundle | `app/AgentBaby.xcodeproj/project.pbxproj` declares only English and Base regions. | Declare and bundle the supported localizations. |
| Settings | `AppPreference.swift` has theme and model preferences but no language preference. | Persist a resolved interface language; provide independent speech selection. |
| Dynamic UI | String values, enum raw values, and constructed labels reach UI throughout `AgentBabyApp.swift`, `Care.swift`, and Developer screens. | Resolve dynamic app-owned text through the catalog; keep stored values stable. |
| Samples | `SampleCareWeek.swift` builds English chat pairs and reads English fixture labels. | Translate app-owned sample display content without changing fixture IDs or care meaning. |
| Conversation | `PipConversation.swift` has localized receipt calls but English-only question, negation, help, and care patterns. | Add multilingual interpretation and injected-action safety checks; keep receipts in the resolved language. |
| Validation | `PipReplyProvider.swift` validates English nursing sides and storage labels. | Match multilingual evidence to stable values and preserve strict quantity checks. |
| Speech | `VoiceCapture.swift` uses `Locale.current` for device and bridge speech. | Use explicit speech selection; preserve localized unavailable-speech fallbacks. |
| Permissions | `Build.xcconfig` contains English camera, microphone, and speech usage descriptions. | Bundle translated InfoPlist strings. |
| Formats | Constructed amounts, durations, enum labels, and relative dates need a shared locale. | Use Foundation formatters and whole translated templates; verify Spanish decimals. |
| Debug tools | Developer controls mix localizable chrome with raw technical strings. | Translate app-owned controls while preserving exact payloads, file paths, and identifiers. |
| Guidance | The build has no applicable approved waiver. | Translate availability copy and preserve the guidance gate in every language. |

## Principle decisions and team impact

| Team | Decision | Impact |
| --- | --- | --- |
| Product | Product reviewer approved both Engineering language principles as written. | Complete supported-language behavior and preserve record meaning. |
| Design | Principal Designer approved both Engineering language principles as written. | Keep text, expanded layouts, and accessibility consistent. |
| Engineering | Tech Lead and implementation coordinator approved both principles as written. | Use one locale path, complete catalogs, and build coverage checks. |

- The principles apply to preference changes; deliberate care-record corrections remain available.
- Copy review, rendered accessibility, and physical-device evidence remain separate from principle approval.

## Contributor rules

- Follow the [language contract](specs-i18n.md) and [root contribution rules](../../AGENTS.md#native-language-changes).
- Include all supported translations whenever app-authored copy changes.
- Use typed whole-sentence placeholders and locale-aware formatting.
- Keep stored identifiers, original measurements, dates, and user text unchanged.
- Test mixed-language regressions across UI, samples, receipts, errors, accessibility, and permissions.
- Require multilingual negative and read-only cases whenever changing care input interpretation.

## Review status

| Owner | Decision |
| --- | --- |
| Product | Approved revised spec through the Product reviewer subagent. Implementation, translation, and physical-device verification remain separate. |
| Design | Approved revised spec through the Principal Designer subagent. Rendered UI and native-speaker review remain pending. |
| Engineering | Pending implementation and verification review. |

## Verification

- Used the dedicated iPhone 18 Pro simulator on iOS 27.2: `953C3903-DD9F-4E88-AB01-D28835D67F6B`.
- Verified the [implementation commit](https://github.com/Lingfei-Li/agentbaby/commit/58ccb941242b243797758ee1c0dda209265cae2d).
- The implementation subagent made the app changes; the coordinating engineer reviewed the diff, catalogs, documentation, and test output.
- The Tech Lead used independent Swift and SQLite probes for full-width digits, negative input, and correction identity, occurrence time, and reopen behavior.
- A separate reviewer audited Account and Developer dynamic copy.
- A standalone Foundation probe confirmed that an explicit `LocalizedStringResource.locale` selects translated text while the process language stays English.

| Check | Result |
| --- | --- |
| Catalog coverage and placeholders | Passed for 669 UI keys and 3 permission descriptions in all four languages. |
| Runtime fixture coverage | Passed for 69 bundled tool and skill labels or examples. |
| Compiler extraction | Passed for 535 Debug keys and 370 Release keys; the native build rejects missing translations. |
| Existing care model | Passed 22 synthetic turns and 9 capability probes. |
| Existing Track safety | Passed retry, relaunch, interruption, failed persistence, grouped Undo, and guidance checks. |
| Locale and speech preference | Passed 10 ordered locale-resolution cases, Chinese scripts and regional variants, independent speech selection, and Spanish decimals. |
| Multilingual care | Passed 18 committed turns, including three grouped examples, 26 zero-write probes, and three corrections. |
| Read-only recall chips | Passed five routes, including Spanish opening question marks. |
| Native UI | All six tests passed on the dedicated simulator. |
| Release build | Passed for both simulator architectures at implementation commit `58ccb94`. |
| Final Debug build | Passed at implementation commit `58ccb94`; installed and launched on the dedicated simulator in Spanish. |
| Document links and format | Passed for the role, contribution rules, principles, language spec, and audit. |

## Native UI coverage

- Ran `AgentBabyUITests/LocalizationTests` with parallel testing disabled.
- Passed English, Simplified Chinese, Traditional Chinese, and Spanish surface tests.
- Checked Chat navigation, Timeline samples, guidance-unavailable copy, manual entry, translated diaper labels and selection, saved receipt, Account sign-in label, and Developer entry.
- Passed live interface changes and relaunch with independently selected Traditional Chinese speech.
- Passed unavailable-speech recovery with a Spanish typed draft preserved.
- The UI run preceded a parser-only recall refinement; final Debug and Release gates verified that refinement and its five added routes.
- Used standard text size and the default theme in portrait.
- The coordinating engineer visually checked fresh Spanish and Traditional Chinese Chat samples, dates, composer, and tab labels. Essential text remained visible at this size.

## Reproduce the checks

- Prepare local inference inputs with `app/LocalModel/prepare.sh`.
- Run catalog checks with `python3 app/BuildTools/check-localizations.py`.
- Run the host suites with `bash mle/evals/run-care-skills.sh`.
- Build the `AgentBaby` scheme in `app/AgentBaby.xcodeproj` with the dedicated simulator and `-derivedDataPath ../DerivedData`.
- For the UI suite, pass `-parallel-testing-enabled NO -only-testing:AgentBabyUITests/LocalizationTests test`.
- Keep the native regression gate enabled; it checks the target's compiler extraction and current model inputs.
- This run used a private copy of dependencies with identical resolved pins at `../PreparedSourcePackages`.

## Limits and follow-ups

- Native-speaker copy review remains pending for each new language.
- Physical-device speech recognition and automatic language-switch detection remain unverified.
- Explicit speech selection and Follow app language do not establish automatic detection.
- OS-owned permission and sign-in surfaces follow iOS language behavior; their match after an in-app-only language change remains a device check.
- The full matrix for large text, VoiceOver and status announcements, keyboard focus, both themes, reduced motion, reduced transparency, right-to-left regression, and each failure state remains pending.
- Local conversational parsing uses a finite set of supported statements; unsupported or ambiguous wording asks for details or manual entry.
- User-authored text, historical conversations, and raw technical payloads retain their original wording.
- New generated sample labels retain provenance for language changes; older unflagged saved text retains its wording because its origin is ambiguous.
- New freeform milk values retain their authored text; older values identical to built-in names have ambiguous origin, while the stored values remain unchanged.
- No live backend, real account, clinical-content approval, or physical-device verification is claimed by these checks.
- Track the remaining work in the [Engineering backlog](backlog.md#ios-internationalization).

## Follow-up · Editable language picker

- The installed Spanish preview used `-interface_language es`. The argument domain took priority over later saved choices and kept the interface in Spanish.
- Consume valid interface and speech launch overrides before views read them. Save them as initial preferences and remove only those override keys.
- Show the native globe beside App language; retain the existing translated accessible name and independent speech control.
- Reconcile current main's observability work while retaining locale context, diagnostic spans, bounded traces, and speech-locale selection.
- The host test verifies that a Spanish launch seed becomes editable, that speech is independent, and that unrelated launch options remain intact.
- The four language surface tests and Spanish speech fallback passed on the merged Debug build.
- The focused live-switch test passed from a Spanish launch seed through English, Spanish, Simplified Chinese, and Traditional Chinese. It preserves an unsent draft and verifies independent speech and normal relaunch.
- The coordinating engineer inspected the captured Settings screen and confirmed the globe and unclipped translated label.
- Model, capability, Track safety, catalog, and localization checks passed again.
- Independent Debug health checks passed for redaction, clear races, bounded traces, and storage after integration.
- The active-architecture Release simulator build passed with the same app sources as [the follow-up fix](https://github.com/Lingfei-Li/agentbaby/commit/8a241c78adab8d00dceadb40fed05a525f419674).
- Debug passed at commit `8a241c7` and was installed on the dedicated simulator.
- Seeded Spanish once, then relaunched normally with no language fixture arguments. The running process has no launch overrides and the stored language is Spanish.
- The globe and editable language control are ready in the installed preview.

## Follow-up · Localized app name

- Use the requested Simplified Chinese name `宝宝特工队` and Traditional Chinese `寶寶特工隊`.
- Use `Escuadrón Bebé` in Spanish and `agentbaby` for the English default header.
- Resolve the default header through the active app language when no baby name is saved.
- Preserve saved names verbatim, including a caregiver-entered `agentbaby`.
- Update app-owned account error copy and bundle the localized iOS launcher label as `CFBundleDisplayName`.
- The header follows App language; the launcher follows iOS language selection.
- The English launcher remains `AgentBaby` under the existing English launcher style.
- Catalog coverage passed for 669 UI keys, three permission descriptions, one bundle label, and 536 Debug compiler-extracted keys.
- All four compiled launcher names match the language contract.
- Host checks passed for saved-name preservation in all four languages and the existing care-safety suites.
- All six native localization tests passed, including each language’s default header and a live change to `宝宝特工队` with the draft retained.
- Debug at `2fc7ff5` was installed and launched normally in Simplified Chinese without language arguments. The header visibly shows `宝宝特工队` without clipping at the standard text size.
- Release passed at source commit `2fc7ff5` with 371 compiler-extracted keys. All four compiled Release launcher labels match the contract.
