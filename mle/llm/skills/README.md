# Pip’s on-device skills

- Edit [pip-skills.json](pip-skills.json) to change a skill.
- Xcode copies this file into the app for offline use.
- Debug → Pip Tools & Skills reads the same file as the model.
- The [tool catalog](../../../app/AgentBaby/pip-tools.json) lists the actions implemented by the app.

## What each skill does

- **Conversation** answers everyday messages in [Pip’s voice](../../pip-voice.md).
- **Clarification** asks one question when care details are missing.
- **Care detail extraction** turns a report into fields the app can validate.
- **Record a feed** distinguishes bottle feeds from nursing and preserves stated units, side, and duration.
- **Record a diaper check or change** distinguishes a dry observation from a wet, dirty, or mixed diaper.
- **Find the last confirmed care** chooses a local history lookup for the requested kind of care.

## How examples work

- Give a skill a stable `id`, a display `name`, and a short `description`.
- Use synthetic caregiver text in each example’s `message`.
- Set `action` to an implemented route, such as `logBottle` or `latestFeed`.
- Add a `result` string when the example teaches extraction. Use the JSON array the app expects.
- Keep example order stable. The model reads the examples in their listed order.
- On a matching turn, the router uses examples from one skill to help the model choose an action.
- After action selection, the extractor uses examples for that action to fill its arguments.
- The app validates proposed changes and resolves lookups against confirmed local records.

## Verify a change

- Run `app/LocalModel/prepare.sh` from the repository root to fetch the model and runtime if needed.
- Run `mle/evals/run-care-skills.sh` on macOS to exercise the [synthetic care turns](../../evals/CareSkillChecks.swift).
- Rebuild the iOS app and open Settings → Debug → Pip Tools & Skills to check the catalog.
