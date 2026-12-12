# Native iOS internationalization

## Scope and ownership

- Implement the existing [Product language requirements](../product/specs.md#p0--language-privacy-and-accessible-use) and [Design language requirements](../design/specs.md#language-and-regional-settings).
- Engineering owns locale resolution, catalogs, stored identifiers, speech integration, and automated checks.
- Product owns supported-language behavior and preserving record meaning.
- Design owns translated copy, layout, and accessibility review.
- Follow the approved [Engineering language principles](first-principles.md).
- A units preference changes presentation; an intentional record correction can still change the record.
- Keep owner review pending until each owner records a decision in the PR.

## Language resolution

- Support English (`en`), Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), and Spanish (`es`).
- Offer System and each supported interface language in Settings.
- Show a globe beside the App language label. Keep its accessible name as App language.
- Apply a language choice immediately without restarting or clearing the current draft.
- Treat interface and speech launch overrides as initial preferences; consume those overrides before views read them so later menu choices remain editable.
- Resolve System from the ordered preferred languages using bundle language matching, including Chinese script and regional variants.
- Use English only when no preferred language matches a supported language.
- Persist explicit language selection locally and apply it to app-authored text, accessibility, and formatting.
- Keep interface language, speech language, units, care region, current help region, and time zone independent.
- A language switch cannot silently change either region or its reviewed human-help route.
- Keep speech selection independent; offer a default that follows the interface and show a localized typing fallback when on-device recognition is unavailable.
- Changing language must not rewrite care records, names, user messages, notes, timestamps, units, or technical identifiers.
- Preserve historical conversation text as authored in storage; localize new app replies and current UI chrome.
- Keep cached and historical guidance hidden whenever the current language or region has no applicable approved waiver. Recheck this boundary for late asynchronous replies.

## Copy and presentation

- Store app-authored copy in bundled String Catalogs with complete translations for every supported language.
- Cover navigation, forms, choices, empty states, alerts, errors, menus, accessibility, Developer chrome, and permission usage descriptions.
- Localize dynamic strings explicitly before passing them as String values to SwiftUI.
- Translate stored enum labels at presentation while keeping Codable and API values unchanged.
- Translate app-owned samples and starter content; preserve user-entered content and raw diagnostic payloads.
- Keep caregiver-entered names, Pip’s character name, model names, identifiers, unit symbols, filenames, and verbatim API or trace payloads unchanged.
- Localize the default app name under Pip when the saved baby name is absent or empty.
- Use `agentbaby` in English, `宝宝特工队` in Simplified Chinese, `寶寶特工隊` in Traditional Chinese, and `Escuadrón Bebé` in Spanish.
- A saved baby name stays verbatim, including a name that happens to equal `agentbaby`.
- Bundle the localized launcher name as `CFBundleDisplayName`; its language follows iOS. The in-app header follows App language.
- Use whole sentences with placeholders; avoid translated fragments joined with English grammar.
- Use locale-aware decimals, dates, relative times, durations, and plural forms.
- Preserve the original amount and unit; language changes alone do not convert units.
- Keep technical Git timestamp formatting required by the installed-version contract.
- Allow translated labels to wrap and retain reachable controls at large text sizes.

## Pip and speech

- Carry the resolved reply language through local requests and produce app-authored receipts and factual responses in that language.
- Keep structured tool identifiers and validated storage values language independent.
- Recognize supported-language care terms without removing amount, negation, question, correction, or confirmation checks.
- Ask for clarification when local extraction is unsupported or ambiguous; never show a successful receipt without a committed record.
- Cover common Simplified Chinese, Traditional Chinese, and Spanish bottle, diaper, nursing, and nap inputs with synthetic cases.
- Verify read-only questions and negated events produce zero writes in every supported language.
- Preserve guidance availability and on-device privacy boundaries in every language.
- Use the selected speech language for device recognition and the simulator bridge.
- Apply Follow interface to the next capture session after a language change.
- Keep automatic supported-language switch detection pending until its language and device scope is verified on physical devices. Explicit speech selection alone does not satisfy that Product requirement.
- Do not claim physical-device speech support from simulator results.

## Acceptance checks

| Check | Expected result |
| --- | --- |
| Catalog coverage | Every app-owned key has nonempty translations and matching placeholder types for all supported languages. |
| Locale resolution | Spanish regional tags and Chinese script or region tags resolve correctly; unsupported languages follow the ordered supported fallback. |
| Fresh launch | Chat, tabs, composer, samples, and Settings use one resolved language offline. |
| Language change | Current UI changes, the choice survives relaunch, and stored care and caregiver text remain unchanged. |
| Preview language change | Start with Spanish from a launch argument. Switch through English, both Chinese scripts, and Spanish in the running app. Preserve the draft and speech choice. Remove fixture arguments and relaunch; retain the last selected language. |
| Independent speech | Choose Spanish UI and Traditional Chinese speech. Change the UI and relaunch; speech selection, region, and units stay fixed. Follow interface uses the new language on the next capture. |
| Core care | Manual entry, save, receipt, correction, recall, and Undo work in all four languages. |
| Input safety | Questions, negated events, plans, and ambiguous quantities never create unsupported care writes. A diaper check cannot become a change. A sleep duration without an occurrence anchor cannot invent an end time. |
| Numeric evidence | Full-width Chinese digits remain consistent through extraction and validation. Ambiguous Spanish separators such as `1.000 mL` require clarification. Injected actions cannot change the stated amount, unit, side, or duration. |
| Secondary screens | Account, Guide availability, Memory, Developer lists, error states, and accessibility labels are localized. |
| Region independence | Change interface and speech languages. Verify care region, current help region, recorded units, and reviewed human-help route are unchanged. |
| Guidance applicability | Switch from a synthetic applicable-waiver state to a language or region with none. Historical or cached guidance and late replies stay hidden; factual recall, logging, and existing reviewed human-help access remain available. The current build remains guidance unavailable. |
| Formatting | Spanish decimal input, localized times, Chinese script labels, and singular or plural counts render correctly. |
| Accessibility and layout | Exercise Settings and primary Chat and care flows on narrow portrait at default and accessibility text sizes in all languages. Keep essential labels unclipped and Save, Stop, and typing or manual fallbacks reachable with 48 × 48 pt targets. Verify VoiceOver labels and selected values, recording/failure/success status, focus and keyboard order, and both-theme contrast. |
| Presentation regressions | Follow [Product accessible use](../product/specs.md#p0--language-privacy-and-accessible-use) and [Design handoff](../design/specs.md#handoff) for Reduce Motion, reduced transparency, and right-to-left checks. Report untested combinations separately. |
| Permissions and speech | Usage descriptions ship for each language; unavailable recognition preserves typed and captured drafts and keeps typing and manual entry reachable. |
| Build checks | Required model and Track safety gates pass; Debug and Release compile with all resources. |

## Evidence and limits

- Record exact commands, language coverage, simulator UDID, tested screens, and failures in the [audit](ios-i18n-audit.md).
- Keep physical-device recognition, OS-owned account UI, translation review, and untested layout cases explicit.
- Keep follow-ups in the [Engineering backlog](backlog.md#ios-internationalization).
