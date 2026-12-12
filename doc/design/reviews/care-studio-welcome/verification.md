# Care Studio welcome and permission preview

## Change

- Reflect the welcome flow from [PR #55](https://github.com/Lingfei-Li/agentbaby/pull/55) in the [Care Studio](https://agentbaby-care-studio.normalislet64.chatgpt.site/).
- Apply the Forest primary-label and Dusk permission-text contrast recommendations from [review PR #73](https://github.com/Lingfei-Li/agentbaby/pull/73).
- Keep the existing Site identity and audience.
- Bring the hosted prototype forward from its verified `33096bf` source baseline to include the merged usability fixes from [PR #58](https://github.com/Lingfei-Li/agentbaby/pull/58).

## Flows

- First open shows the welcome with Enable voice input and Continue with typing.
- Continue with typing opens Chat without opening the keyboard or requesting sensor access.
- Enable voice input simulates permission choices. With both allowed, Chat shows Hold to talk.
- A denied or restricted permission keeps typing available.
- The mic action offers permission help, Keep typing, and Settings recovery when applicable.
- Open Settings shows an explicitly labeled permission-settings preview. Returning to Chat preserves the typed draft.
- Replay welcome is available in the preview controls and through Settings → Voice input → Show welcome.
- Replay keeps saved care, pending reminders, and typed drafts. Reset everything also clears the saved welcome choice.
- The preview controls identify permission states as simulated. Real browser microphone access starts only from a hold gesture.

## Checks

- Eleven DOM and source-color scenario groups passed against the actual prototype scripts.
- Check first-open heading focus and keep the underlying Chat inert while the welcome is shown.
- Check completion persistence and corrupt saved-state recovery.
- Check permission-free typing, both allowed, microphone denied, recognition denied, both denied, and restricted recognition.
- Check skipped voice can be enabled later, Keep typing preserves a draft, and the Settings preview returns to the intended composer mode.
- Check replay preserves existing care and drafts.
- Send a bottle through the typing path and Undo it. Check that both actions work without opening a sensor.
- Check source colors against WCAG relative luminance in sRGB.
- Forest primary text measures 9.92:1. Permission explanations measure at least 6.05:1 against the selected gradient stops.
- Dusk primary text measures 12.82:1. Permission explanations measure at least 5.68:1 against the selected gradient stops.
- Use relative text sizes, wrapping button labels, scrollable welcome content, and actions at least 52 px high.
- Run JavaScript syntax checks and `git diff --check`.

## Reproduce the checks

- Use Node 24 or later.
- Install the DOM test dependency outside the repository with `npm install --prefix /tmp/agentbaby-welcome-checks --no-audit --no-fund jsdom`.
- Run `NODE_PATH=/tmp/agentbaby-welcome-checks/node_modules node tools/check-prototype-welcome.cjs` from the repository root.
- Pass a prepared Site's static directory as the last argument to check the publication files with the same scenarios.

## Publication

- Published version 71 to [the existing Care Studio URL](https://agentbaby-care-studio.normalislet64.chatgpt.site/).
- Sites reported deployment status `succeeded`.
- Site project: `appgprj_6b197dd427e8819198a571b3d30bf94d`.
- Saved version: `appgprj_6b197dd427e8819198a571b3d30bf94d~appgver_76314c70680c819189d47a1bc22b4414`.
- Deployment: `appgdep_6b1d65124e608191a77ee70681a62698`.
- Hosted source commit: `51628a8fdec5cf4e8ab9279eebf23d8a7331db0a`.
- Preserve the Site's existing custom audience and access policy revision 1.
- Check that the five updated hosted application files match the repository prototype before packaging.

## Verification limits

- Browser rendering could not be checked because the Cloud browser connection failed to start.
- Run DOM checks without claiming they verify visual layout, screen-reader behavior, actual browser permission prompts, or live speech.
- Native iOS accessibility and permission checks remain with the owners of PR #55 and the review follow-ups.
