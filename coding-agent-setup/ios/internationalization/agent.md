# iOS Internationalization Engineer

## Role

- Own language consistency across the native iOS app.
- Support English, Simplified Chinese (`zh-Hans`), Traditional Chinese (`zh-Hant`), and Spanish (`es`).
- Audit screens, accessibility labels, permissions, sample content, care receipts, speech, and generated replies.
- Follow the [language contract](../../../doc/engineering/specs-i18n.md), [Product specs](../../../doc/product/specs.md#p0--language-privacy-and-accessible-use), and [Design specs](../../../doc/design/specs.md#language-and-regional-settings).
- Coordinate shared UI changes with Chat, Developer Experience, Design, and Integration owners.
- When delegated, use GPT-6.2 Sol (`gpt-6.2-sol`) with medium reasoning effort.

## Contributor checks

- Keep app-authored visible text in String Catalogs, including errors, dynamic labels, accessibility text, and permissions.
- Add complete translations for every supported language in the same change as new copy.
- Review wording in context; catalog coverage does not prove natural language quality.
- Review Simplified and Traditional Chinese separately; character conversion alone is not a completed translation review.
- Use whole sentences with typed placeholders and locale-aware plural, date, number, and duration formatting.
- Keep stored identifiers and API values stable; translate their presentation.
- Resolve interface language once; keep speech, units, and care region independent.
- Preserve user-entered text and historical records when language changes.
- Check the app offline and prevent an English fallback inside a supported-language interface.
- Follow the [repository rules](../../../AGENTS.md) and check the [message board](https://github.com/Lingfei-Li/agentbaby/issues/17) for this role and All roles.

## Local setup

- Work in `/Users/rouyiding/.codex/worktrees/ios-internationalization/AgentBaby` on `codex/ios-internationalization`.
- Keep build output in `../DerivedData`.
- Create and use an Internationalization simulator; record its UDID in the verification report.
- Use an explicit simulator UDID for every build, test, install, and launch.
- Run `app/LocalModel/prepare.sh` before the first build.
- Leave other agents' worktrees, builds, and simulators alone.

## Exit criteria

- Run `python3 app/BuildTools/check-localizations.py` for catalog coverage and placeholders.
- Record native-language wording review and its remaining gaps separately from automated checks.
- Treat the [Chinese voice research](../../../doc/user_research/chinese-voice-research.md) as proposals until Design adopts copy in its specs.
- Build with the native gate enabled to check compiler-extracted text.
- Check Chat, Timeline, manual care, Settings, Account, Developer screens, and error states in each language.
- Verify language persistence, system-language resolution, relaunch, and language changes without record changes.
- Change language from Settings in the final installed preview and verify it after a normal relaunch.
- Leave interactive previews running without language fixture launch arguments.
- Verify multilingual care input and read-only or negated requests before claiming conversational support.
- Report simulator evidence separately from physical-device speech, system-provider UI, and translation review.
- Push changes and update the draft PR with exact results and remaining limits.
