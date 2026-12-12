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
| Product | Pending review of supported-language behavior and preservation rules. |
| Design | Pending translated-copy, layout, and accessibility review. |
| Engineering | Pending implementation and verification review. |

## Verification

- Baseline catalog inventory confirmed 247 keys with no translated values.
- Implementation checks are pending.
- Physical-device speech and native-speaker translation review are pending.
