# Native iOS internationalization

## Scope and ownership

- Implement the existing [Product language requirements](../product/specs.md#p0--language-privacy-and-accessible-use) and [Design language requirements](../design/specs.md#language-and-regional-settings).
- Engineering owns locale resolution, catalogs, stored identifiers, speech integration, and automated checks.
- Product owns supported-language behavior and preserving record meaning.
- Design owns translated copy, layout, and accessibility review.
- Keep all first principles unchanged.
- Keep owner review pending until each owner records a decision in the PR.

## Language resolution

- Support English (`en`), Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), and Spanish (`es`).
- Offer System and each supported interface language in Settings.
- Resolve System from the ordered preferred languages using bundle language matching, including Chinese script and regional variants.
- Use English only when no preferred language matches a supported language.
- Persist explicit language selection locally and apply it to app-authored text, accessibility, and formatting.
- Keep language independent of region, time zone, recorded units, and care guidance eligibility.
- Keep speech selection independent; offer a default that follows the interface and show a localized typing fallback when on-device recognition is unavailable.
- Changing language must not rewrite care records, names, user messages, notes, timestamps, units, or technical identifiers.
- Preserve historical conversation text as authored; localize new app replies and current UI chrome.

## Copy and presentation

- Store app-authored copy in bundled String Catalogs with complete translations for every supported language.
- Cover navigation, forms, choices, empty states, alerts, errors, menus, accessibility, Developer chrome, and permission usage descriptions.
- Localize dynamic strings explicitly before passing them as String values to SwiftUI.
- Translate stored enum labels at presentation while keeping Codable and API values unchanged.
- Translate app-owned samples and starter content; preserve user-entered content and raw diagnostic payloads.
- Keep proper names, model names, identifiers, unit symbols, filenames, and verbatim API or trace payloads unchanged.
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
- Do not claim physical-device speech support from simulator results.

## Acceptance checks

| Check | Expected result |
| --- | --- |
| Catalog coverage | Every app-owned key has nonempty translations and matching placeholder types for all supported languages. |
| Locale resolution | Spanish regional tags and Chinese script or region tags resolve correctly; unsupported languages follow the ordered supported fallback. |
| Fresh launch | Chat, tabs, composer, samples, and Settings use one resolved language offline. |
| Language change | Current UI changes, the choice survives relaunch, and stored care and caregiver text remain unchanged. |
| Core care | Manual entry, save, receipt, correction, recall, and Undo work in all four languages. |
| Input safety | Questions, negated events, and ambiguous quantities never create unsupported care writes. |
| Secondary screens | Account, Guide availability, Memory, Developer lists, error states, and accessibility labels are localized. |
| Formatting | Spanish decimal input, localized times, Chinese script labels, and singular or plural counts render correctly. |
| Permissions and speech | Usage descriptions ship for each language; unavailable recognition preserves typing and draft content. |
| Build checks | Required model and Track safety gates pass; Debug and Release compile with all resources. |

## Evidence and limits

- Record exact commands, language coverage, simulator UDID, tested screens, and failures in the [audit](ios-i18n-audit.md).
- Keep physical-device recognition, OS-owned account UI, translation review, and untested layout cases explicit.
- Keep follow-ups in the [Engineering backlog](backlog.md#ios-internationalization).
