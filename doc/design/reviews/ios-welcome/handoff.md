# iOS welcome screen design handoff

- **From** iOS Chat Engineering
- **Review requested from** Principal Designer and iOS Design Engineer.
- Review the first-open welcome, its permission copy, and the return to Chat. [Implementation PR](https://github.com/Lingfei-Li/agentbaby/pull/55)

## First-open flow

- The welcome screen explains why Pip needs Microphone and Speech Recognition.
- **Enable voice input** asks for both permissions and then opens Chat.
- **Continue with typing** opens Chat without prompting for either permission.
- With both permissions granted, Chat opens in **Hold to talk**.
- If either permission is missing, Chat opens in typing mode with the keyboard closed.
- After a denial, the mic button shows re-enable instructions and an **Open Settings** action. It keeps the typed draft.

## Screens and reproduction

| State | Evidence |
| --- | --- |
| Forest welcome | [Simulator screenshot](welcome-forest.jpg) |
| Dusk welcome | [Simulator screenshot](welcome-dusk.jpg) |

- Build the PR branch on your dedicated simulator with the shared development bundle ID. [Signing handoff](../../../../coding-agent-setup/ios/dev-signing-handoff.md)
- Launch the app with `-uiTesting -testSpeechWelcome -testUnavailableModel` to show the welcome with simulated permissions.
- Choose each welcome action on a fresh launch. From typing mode, tap the mic to review how the app offers voice access again.
- Use `-uiTesting -testMicrophoneDenied -testUnavailableModel` or `-uiTesting -testSpeechDenied -testUnavailableModel` to open the denied state. Tap the mic to see the Settings instructions.
- The screenshots show synthetic data on iPhone 18 Pro. The simulator tests used simulated permission states. System prompts and the return from Settings still need an iPhone check.

## Contrast verification

- This pass addresses the [requested changes on PR #55](https://github.com/Lingfei-Li/agentbaby/pull/55#pullrequestreview-6313234276) and the [Design review report](https://github.com/Lingfei-Li/agentbaby/pull/73).
- The Forest button uses a deep pine label on leaf green. Dusk uses a darker foreground for the two permission explanations.
- The table uses sRGB samples from fresh, uncompressed iPhone 18 Pro simulator captures. It compares text glyphs with adjacent background pixels on the same line.

| State | Rendered contrast | Target |
| --- | --- | --- |
| Forest Enable voice input label | 8.38:1 | 4.5:1 |
| Dusk Microphone explanation | 5.34:1 | 4.5:1 |
| Dusk Speech Recognition explanation | 5.41:1 and 5.43:1 | 4.5:1 |

- Seven focused simulator tests passed for permission states and Hold to talk.
- VoiceOver, large text, system permission prompts, and returning from Settings on an iPhone still need verification.

## Feedback requested

- Check the hierarchy and tone of **Enable voice input** and **Continue with typing**. Both choices should feel available on first open.
- Check that the copy explains each permission and when Pip listens. Flag any wording that could imply recording starts during setup.
- Check Forest and Dusk for contrast, spacing, and use of the shared type and colors.
- Check large text, VoiceOver reading order, action labels, and one-handed reach.
- Check that typing feels like a complete path through Chat. Review whether the mic toggle and denial instructions make it clear how to turn voice back on.
- Please reply on [PR #55](https://github.com/Lingfei-Li/agentbaby/pull/55) with approval or requested changes. Note any issues that should block the welcome screen from shipping.
