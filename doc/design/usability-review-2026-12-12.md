# Chat and Timeline usability review

## Scope

- Review the current browser prototype's existing care flow.
- Refine readability, touch targets, edit context, handoff hierarchy, and capture recovery.
- Keep care parsing, confirmation policy, and saved handoff semantics within the existing product scope.
- Use synthetic care data only.
- Capture and inspect screenshots from this review run.
- Follow the [design acceptance checks](specs.md#prototype-usability-refinements).

## Reviewed flow

| Step | Task | Result | Current screenshot |
| --- | --- | --- | --- |
| 1 | Send a bottle entry, read its receipt, correct it, and Undo. | Passed. Text actions have 48 px targets in Fit. The normal pinned prompt shows its full action row. | [Chat receipt](screens/usability-2026-12-12/01-feed-after.png) |
| 2 | Open the saved bottle for review. | Passed. The heading names the event and the copy identifies its original time. Save changes keeps one record. Dark hover text remains readable. | [Edit bottle](screens/usability-2026-12-12/03-feed-edit-after.png) |
| 3 | Find the entry on Timeline and switch tabs with a composer draft. | Passed. The saved entry opens, and the shared composer keeps its text and keyboard focus. | [Phone Timeline](screens/usability-2026-12-12/02-timeline-after.png) · [Desktop Dusk](screens/usability-2026-12-12/07-desktop-dusk-after.png) |
| 4 | Read a saved handoff with empty and populated timer and reminder states. | Passed. The last feed, timer, and next agreed reminder appear together. Later feed corrections leave the snapshot intact. | [Empty timer and reminders](screens/usability-2026-12-12/04-handoff-after.png) · [Populated handoff](screens/usability-2026-12-12/10-populated-handoff-after.png) |
| 5 | Recover from unavailable capture and interrupted speech. | Passed with unavailable devices and simulated recognition failure. Typing keeps pending details. Confirm saves once. Failed speech moves recognized words into the composer without saving. | [Unavailable capture](screens/usability-2026-12-12/05-capture-unavailable-after.png) · [Typed details](screens/usability-2026-12-12/06-capture-typing-after.png) · [Speech recovery](screens/usability-2026-12-12/09-speech-recovery-after.png) |

## Findings and changes

- **Chat actions were too small.** The starting Fit layout used 36 px action heights. Set these actions to at least 48 × 48 CSS px before preview scaling.
- **The ordinary Next up card cut across its action row.** Vertical scrolling was available, but a caregiver had to discover it to reveal the full buttons. Let taller cards use available space above the composer. Retain vertical scrolling for oversized content and the horizontal next-card peek.
- **Saved entry review needed a clearer target.** Name the event in its heading and retain the original occurrence time in its explanation while fields are edited.
- **Dark hover styling hid feed details.** Keep the row background dark and its text light while hovered.
- **Handoff facts were scattered.** Put the recorded feed amount, time, and author together with the saved timer state and earliest agreed reminder. Retain other care and additional reminders below.
- **Capture failure had no direct typing action.** Add Type instead to both active and unavailable capture. Keep the camera and pending cards in place while typing.
- **Unrecognized typed capture text needs recovery.** Keep the input and explain the missing care category instead of clearing it.
- **Interrupted speech needs review.** Move available recognized words into typing after a recognition error. Save nothing until the caregiver sends them.
- **Enlarged text exposed preview layout problems.** Observe changes to the preview controls' height when fitting the device. Let tab labels wrap inside their own buttons.

## Starting evidence

- [Receipt and clipped prompt before changes](screens/usability-2026-12-12/feed-before.png).
- [Handoff before changes](screens/usability-2026-12-12/handoff-before.png).
- [Unavailable capture before changes](screens/usability-2026-12-12/capture-before.png).

## Verification

- Nine browser scenario groups passed with no browser runtime errors.
- Check 375 × 812 Fit and 1440 × 1000 desktop with the iPhone Pro preset.
- Check Forest and Dusk themes.
- Check 200% root text size, visible keyboard focus, prompt scrolling, tab label wrapping, and bottom control visibility. [Enlarged text](screens/usability-2026-12-12/08-large-text-after.png).
- Check the handoff at 200% text. Its facts wrap without horizontal overflow, and the next reminder stays reachable by scrolling.
- Check feed correction and Undo, saved edit identity, immutable handoffs, empty and populated handoffs, capture typing, pending card identity, confirmation, unknown input, shared drafts, and partial speech recovery.
- Check whitespace with `git diff --check`.

## Remaining work

- Simplify the bottle draft's primary amount and unit fields against the approved [tracking catalog](../product/specs.md#baby-care-tracking-catalog).
- Verify camera-only denial, microphone-only denial, revoked permissions, and app interruption on real devices.
- Review native Chat and Timeline against the refined presentation.
- Check screen readers and right-to-left layouts separately.
- Treat the 200% text check as browser text reflow evidence. It does not establish native Dynamic Type or full accessibility compliance.
- Keep the existing [new feed versus correction](backlog.md#p0) item open. This pass clarifies presentation and does not change that parser behavior.
- Publish no shared release from this review.
