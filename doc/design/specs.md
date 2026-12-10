# Design specs

## P0 · Core interactions

- Open directly to live capture. Start local detection after permission. Skip account setup.
- Keep chat and drafts over the camera. Use one bar for uploads (+), text, inline voice and Send (↑).
- Speak as the baby. “I spotted a bottle. Did I just have a feed?” Ask before logging.
- Limit each screen to three inputs or questions. Give every control a 48 × 48 pt target.
- At p95, acknowledge in 100 ms. Target 500 ms for local results and 2 s for assisted replies.
- Accept multiple events per turn. Allow spoken or typed interruptions. Preserve untouched draft fields.
- Ask one clarification at a time. Confirm the batch once, save each event once, and offer group Undo.
- Offer one next step. Explain its basis. Notify only for agreed check-ins. Honor quiet hours and dismissal.
- Keep care data on-device. End-to-end encrypt sharing with invited caregivers. Show who logged care and what awaits sync.
- Use confirmed records for handoffs. Never infer hunger, illness or distress from a detection or missing log.

## P1 · Everyday use

- Pin Pip’s missing birth-date or weight prompt above new messages. “Later” lasts one launch.
- Stack each detected item once per capture session. Append messages. Reopening a push preserves the conversation.
- Show confirmed care and scheduled countdowns in Timeline. Keep History editable and Memory scrollable over capture.
- Show live volume and Stop inside the composer. Keep typing and manual entry available.
- Follow the caregiver’s language. Use reviewed, age- and region-appropriate care sources.
- Review imports before saving. Preserve original times and units.

## P2 · Presentation and prototyping

- Use liquid-glass tabs with readable labels across phone sizes and folded or unfolded layouts.
- Give Memory editable starter examples. Save them only with caregiver approval.
- Provide sidebar detection and check-in triggers. Stack test pushes on a separate lock screen.

## Handoff

- Use lowercase **agentbaby**.
- Use leaf green `#D8E9B7`, deep pine `#17382C`, warm paper `#FBFBF5`, and night green `#18241E`.
- Keep all touch targets at least 48 × 48 CSS px in the prototype.
- Check large text, visible focus, dark mode, and reduced transparency.
- Keep the camera in the foreground. Stop capture when hidden.
- Show a live volume trace and Stop while recording.
- Preserve each draft when opening optional fields.
- Label pending edits and the last sync for shared care.
- Keep push copy discreet. Offer Snooze, Skip, and an action.
- Keep notification opens idempotent. Preserve conversation history.
- Use the original Pip avatar when the master PNG is available.
- Keep its face, hat, and leaf visible at header size.

| Capture | Review | Timeline | Lock screen |
| --- | --- | --- | --- |
| [Bottle observation](screens/capture.png) | [Feed draft](screens/review.png) | [Care entries](screens/timeline.png) | [Stacked pushes](screens/push.png) |

## Acceptance checks

- Log a bottle and diaper in one turn. Correct the amount while Pip replies.
- Confirm zero records before Save. Retry Save. Expect two records. Undo both.
- Trigger sleep, bottle, then sleep. Expect three actionable messages.
- Reopen a push twice. Clear the tray. Keep one message per delivery.
- Save only a birth date. Relaunch. Ask only for the missing weight.
- Verify quiet hours, denied permissions, text expansion, and right-to-left layouts.
- Preserve imported dates and units. Importing must never start timers or reminders.
- Test real microphones, camera recognition, notifications, and shared care on hardware.

- [Original research, regional rules, and review notes](https://github.com/Lingfei-Li/agentbaby/blob/ae98a76bddf8a618644103d2e17930db7a93cf52/docs/superpowers/specs/2026-12-09-agentbaby-design.html)
