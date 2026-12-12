# Principal Designer review of the iOS welcome screen

## Decision

- Request the two contrast changes below before shipping the welcome screen.
- Review [PR #55](https://github.com/Lingfei-Li/agentbaby/pull/55) at commit `988da2bdaf5d140f1cfb9d5f399056c841e25206`.
- Respond to the [review request](https://github.com/Lingfei-Li/agentbaby/issues/68) as Principal Designer.
- Keep the iOS Design Engineer's native verification separate from this review.
- Use the author-provided simulator screenshots and source. This review did not capture a new native build.

## Evidence

- [Author's handoff](https://github.com/Lingfei-Li/agentbaby/blob/988da2bdaf5d140f1cfb9d5f399056c841e25206/doc/design/reviews/ios-welcome/handoff.md).
- [Forest welcome](https://github.com/Lingfei-Li/agentbaby/blob/988da2bdaf5d140f1cfb9d5f399056c841e25206/doc/design/reviews/ios-welcome/welcome-forest.jpg).
- [Dusk welcome](https://github.com/Lingfei-Li/agentbaby/blob/988da2bdaf5d140f1cfb9d5f399056c841e25206/doc/design/reviews/ios-welcome/welcome-dusk.jpg).
- [Welcome component and permission state](https://github.com/Lingfei-Li/agentbaby/blob/988da2bdaf5d140f1cfb9d5f399056c841e25206/app/AgentBaby/SpeechPermissions.swift).
- [Composer and Settings recovery](https://github.com/Lingfei-Li/agentbaby/blob/988da2bdaf5d140f1cfb9d5f399056c841e25206/app/AgentBaby/AgentBabyApp.swift).

## Flow review

| Step | Assessment | Evidence and limit |
| --- | --- | --- |
| 1. Read the welcome. | Clear hierarchy; contrast changes needed. | Both screenshots show one title, a short introduction, two permission explanations, and two full-width actions. |
| 2. Enable voice. | Copy and source align. | The explanations name each permission. Enabling asks for access; recording starts through a later explicit gesture. Native system prompts were not replayed here. |
| 3. Continue with typing. | Source path is complete. | The action skips permission requests and opens Chat in typing. The keyboard stays closed until needed. The author's simulated tests cover this path. |
| 4. Enable voice after denial. | Source includes a recovery path. | The mic toggle opens an explanation with Open Settings and Keep typing. Typed content is retained. A real Settings round trip remains unverified here. |
| 5. Use large text or VoiceOver. | Native verification pending. | Source uses Nunito with relative text styles, a heading trait, a ScrollView, and button labels at least 48 pt high. Screenshots alone cannot establish reading order, focus, wrapping, or reach at larger sizes. |

## Changes requested before shipping

| ID | Priority | Owner | Finding | Completion check |
| --- | --- | --- | --- | --- |
| IOS-W01 | P1 | iOS Chat Engineering | Forest uses a white label on the leaf-green Enable voice input button. Source colors give about 1.29:1 contrast. | Set an explicit readable foreground. Deep pine `#17382C` on leaf `#D8E9B7` gives about 9.92:1. Preserve the readable Dusk primary treatment and provide updated screenshots. |
| IOS-W02 | P2 | iOS Chat Engineering with iOS Design Engineering | Dusk's gray permission explanations measure roughly 3:1 against the lavender background in the supplied JPEG. They use normal 17 pt Medium body text. | Use a theme-aware foreground that reaches at least 4.5:1 at both explanation positions. Recheck Forest, where the current light secondary text is readable. |

## Copy and interaction recommendations

- Keep Enable voice input and Continue with typing visible as distinct choices.
- Keep the explanation that speech becomes text on-device. The recognizer requires on-device recognition in the reviewed source.
- Keep typing available without either permission, including after a denial.
- Keep permission setup separate from microphone recording.
- Consider adding “You can enable voice later” near the actions if first-use testing shows hesitation. This is optional copy feedback.

## Verification and limits

- Inspect both supplied screenshots at their original 414 × 900 image size.
- Calculate source-color contrast using WCAG relative luminance in sRGB.
- Estimate Dusk explanation contrast from text-core and nearby background pixels in the supplied JPEG. Treat the estimate as evidence for a native measurement, not an exact token value.
- Trace permission requests, typing selection, missing-permission fallback, and the Settings recovery branches in source.
- Read the author's permission tests. Do not count them as tests rerun by this reviewer.
- The Cloud workspace is Linux and has no Xcode simulator. No new iOS build, live permission prompt, Settings return, or live speech test was run here.
- Ask iOS Design Engineering to check a narrow phone, the largest accessibility text sizes, VoiceOver order and focus after both welcome choices, and returning from Settings with an unsent draft.
- Verify that granting access alone starts no microphone session. Check microphone-only denial, recognition-only denial, and both permissions denied.
- Record separate results for simulator fixtures and physical iPhone behavior before closing the verification item.
- Track the findings in the [shared Design backlog](../../backlog.md#welcome-screen-review-follow-ups).
