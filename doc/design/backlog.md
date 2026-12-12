# Design backlog

## Current design work

- **P1 · Review the iOS welcome screen · Reviewed; changes requested**
  - Reviewed the supplied Forest and Dusk screenshots and PR #55 at `988da2bd` as Principal Designer.
  - Requested readable Forest primary text and stronger Dusk permission text before shipping.
  - Keep native verification assigned to iOS Design Engineering.
  - [Decision, evidence, and completion checks](reviews/ios-welcome/principal-review.md).

- **P1 · Review rendered Chat and Timeline · Done in prototype**
  - Check hierarchy, readability, touch targets, and one-handed use in the current prototype.
  - Check phone and desktop layouts, large text, light and dark themes, and keyboard focus.
  - Complete when findings have current screenshots, scoped fixes, and verification results.
  - Fixed text action targets, prompt clipping, dark hover contrast, and enlarged preview layout.
  - [Review, screenshots, and verification](usability-review-2026-12-12.md).
- **P1 · Clarify feed entry and correction · In progress**
  - Refine the existing draft, saved receipt, correction target, and Undo presentation.
  - Complete when parents can tell what they are editing, what was saved, and how to undo it.
  - Keep behavior within the [recording and correction rules](../product/specs.md#p0--record-correct-and-recall-care).
  - Implemented an explicit saved-event heading and original time. Checked receipt, correction, Save changes, and Undo.
  - Next: simplify the primary amount and unit fields against the approved tracking catalog.
  - [Prototype acceptance checks](specs.md#prototype-usability-refinements).
- **P1 · Improve handoff readability · Done in prototype**
  - Make the last feed, running timer, and next agreed reminder easy to scan in existing handoff views.
  - Complete when amount, time, author, and reminder status remain readable at phone width and large text.
  - Follow the [handoff design](specs.md#timeline-and-handoffs).
  - Grouped feed, timer, and next reminder in one overview. Checked empty and populated states and snapshot preservation.
  - [Review and screenshots](usability-review-2026-12-12.md#reviewed-flow).
- **P1 · Design capture interruptions and fallbacks · In progress**
  - Cover denied permissions, failed speech, and switching to typing without losing captured details.
  - Complete when each state has clear copy, a reachable next action, and a checked prototype flow.
  - Coordinate with the existing denied-permissions item below.
  - Implemented typing during capture without dropping pending cards. Checked confirmation and unknown input recovery.
  - Kept recognized words in typing after a simulated speech failure.
  - Next: verify separate permission failures and interruption states on hardware.
  - [Prototype acceptance checks](specs.md#prototype-usability-refinements).
- **P1 · Review native presentation and accessibility · Planned**
  - Compare native Chat and Timeline with this [prototype pass](usability-review-2026-12-12.md).
  - Complete when native large text, screen readers, right-to-left layouts, and capture interruptions have recorded results.

## P0

- **Keep new feeds separate from corrections · Proposed**
  - Log 60 mL. Two hours later, send “80 mL formula just now”. Expect two entries.
  - Send “Actually, make that 90 mL”. Update only the second entry.

- **Bottle feed draft · Proposed**
  - Show amount with unit, milk type, and time in the chat draft.
  - Keep notes optional.
  - Try “60 mL formula, 20 minutes ago.” Sending the details records all three.
- **Catch me up · Proposed**
  - Offer one handoff bubble on Track with the last confirmed bottle, active timer, and next agreed reminder.
  - Show the feed time and caregiver. Let parents tap each fact to open its record.
  - Test with a second caregiver. They can find the amount, time, and author without scrolling.
  - Correct the feed amount. Verify the handoff and daily total both update.
  - For the next 30 minutes, list only agreed reminders. Say when none are scheduled.

## P1

- **iOS component consistency review · Done**
  - Inspect the current native app against shared typography, surfaces, interactions, and accessibility specs.
  - Captured ten states on the dedicated simulator and recorded component owners and completion checks.
  - Product fixes remain proposed in the review follow-ups below.
  - [Review and screenshots](reviews/2026-12-12-ios/review.md)
  - [Design specs](specs.md) · [iOS design engineer](../../ios/design_eng/agent.md)

- **Hold to talk · Done**
  - [Hold, release, cancel, and switch to typing](specs.md).

- **Recover from denied capture permissions · Proposed**
  - Describe the available input. Offer “Type instead” and keep any captured details.
  - Test camera only, microphone only, and both denied.
- **Keep the hour in view · Proposed**
  - Toggle Compact or filter events. Keep the viewed hour within 15 minutes.
  - At 375 px wide, show the amount on an overlapping feed. Open it for full details.
- **Compare seven days at a glance · Proposed**
  - Use one lane per day on a shared time axis. Tap a lane to open Day.
  - Fit all seven lanes at 375 × 667. Keep every event reachable in an accessible list.

- **Diaper draft · Proposed**
  - Offer Wet, Dirty, Both, and Dry in one tap. Allow an unknown type.
  - Default the time to now. Save a dry change and verify it stays distinct from an unknown type.
- **Sleep timer · Proposed**
  - Show “Asleep since” and a “Woke up” action on Track while the timer runs.
  - Tap “Woke up” to review the start and end before saving.
  - Verify parents can also record both times after a nap.
- **Daily timeline totals · Proposed**
  - Show bottle count, recorded volume, and diaper count above confirmed entries.
  - Tap a total to see its entries. Show upcoming reminders separately.
  - Save a bottle with an unknown amount. Verify only the count increases.

## P2

- **iOS design engineer role · Done**
  - Define native design ownership, review checks, and handoff requirements.
  - Link the role from the Design agent guide.
  - [Role guide](../../ios/design_eng/agent.md) · [Design routing](../../coding-agent-setup/design/agent.md#roles)

- **Pip app icon artwork · Done**
  - Check the [icon](../../assets/app-icon.png) at 29, 40, and 60 px.

- **Personal shortcuts · Proposed**
  - Let caregivers pin up to three frequent Track actions.
  - Offer customization after launch. Verify the chosen shortcuts persist on return.

## Completed in the prototype

- **P0 · Contextual Track suggestions and dedicated tab pages · Done**
  - Focus Track’s input to see recommendations. Switch tabs to open a separate page.
  - [Design spec](specs.md#chat-suggestions)

- **P0 · Conversational feed and diaper prompts · Done**
  - Reply in any order on Track. Sending details logs once. Later corrections update that entry.
  - [Design spec](specs.md#chat-suggestions)

- **P0 · Timeline calendar and handoff snapshots · Done**
  - Open the same handoff twice. Verify one event with the original details.
  - Switch day and week, filter events, and toggle compact rows and recommendations.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Pinned Track prompts · Done**
  - Scroll chat and swipe between Next up and baby details. Check the one-third cap and 10 px peek.
  - [Design spec](specs.md#p0--core-interactions)

- **P1 · Live care completions · Done in prototype**
  - Type or speak a care cue. Tap a detail and verify the draft updates before saving.
  - [Design spec](specs.md#live-care-completions)

- **P1 · Composer autocomplete and vertical day calendar · Done in prototype**
  - Select a prompt and a detail. Verify the thread stays in place until Send.
  - Switch between mock and empty days. Verify saved care remains intact.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Calendar and prototype controls · Done in prototype**
  - Verified day swipes, device selection, and capture controls in both modes.
  - Reviewed Track and Timeline with Impeccable.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Calendar sample week · Done in prototype**
  - Browse seven days of example care. Open an overnight sleep and a shift handoff.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Dynamic Island and top safe area · Done in prototype**
  - Check Track, capture, and Timeline under both iPhone Pro presets. Verify the native mobile inset is applied once.
  - [Design spec](specs.md#p2--presentation-and-prototyping)

- **P2 · Impeccable review fixes · Done in prototype**
  - Verified Track’s 16 px leading inset and 10 px next-card peek.
  - Checked capture offers, calendar headings, and time-axis marks.
  - Reran the nine-state review. Impeccable reported zero warnings.

- **P1 · Track profile reminder · Done in prototype**
  - Ask for missing name and birth date only. Keep weight available in the profile.
  - [Design spec](specs.md#p1--everyday-use)

- **P1 · Timeline samples and shared composer · Done in prototype**
  - Launch Timeline with varied sample naps and overnight sleep. Verify the sidebar mode survives reload.
  - Start an input draft in Track, switch tabs, and send it. Verify the sent message opens in Track.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Full-height Timeline and compact glass composer · Done in prototype**
  - Browse both calendar views behind the controls. Check the first and last events.
  - Verify the compact composer in light and night themes.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Shorter composer and seven-day compact calendar · Done in prototype**
  - Check button alignment and touch targets. Swipe Day both ways and open an event in Compact Week.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Timeline night shading and quick filters · Done in prototype**
  - Compare the night bands in Week and Compact Week. Toggle one event filter and clear it.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Floating Timeline reminders · Done in prototype**
  - Open an upcoming reminder from above the composer. Verify the row clears when no reminders are due ahead.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Copy and edit Track messages · Done in prototype**
  - Edit a logged feed and a confirmed memory after sending. Verify the revised inference applies once.
  - [Design spec](specs.md#editing-chat-messages)

- **P1 · Round composer controls and matching waveform shell · Done in prototype**
  - Compare text, active microphone, and unavailable microphone at phone and desktop widths.
  - [Design spec](specs.md#p2--presentation-and-prototyping)
- **P1 · Implemented · Native Track and Timeline refresh.** Simulator checks cover sample browsing, reset confirmation, and sending a shared composer draft across tabs. [Native timeline](../design/specs.md#timeline-and-handoffs)

- **P1 · Sample Track conversations · Done in prototype**
  - Switch data modes and reload. Verify examples come and go while saved messages and care records stay available.
  - [Design spec](specs.md#sample-conversations)

- **P1 · In-chat receipts and Undo prompts · Done in prototype**
  - Log a diaper and tap Undo in Pip’s reply. Verify a caregiver turn, a Pip reply, and removal of the correct entry.
  - [Design spec](specs.md#chat-suggestions)

- **P1 · Shared preview appearance and Timeline reminder cards · Done in prototype**
  - Switch appearance across tabs and reload. Check the home indicator, keyboard clearance, and single reminder button.
  - [Design spec](specs.md#p2--presentation-and-prototyping)

- **P1 · Bubble timestamps, calendar legibility and tentative suggestions · Done in prototype**
  - Check narrow chat and dense Day dates. Accept and decline suggestions, reload, and verify sample decisions leave saved care intact.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Floating Day date strip · Removed from prototype**
  - Verify Day navigation by swiping or using the arrows.
  - [Design spec](specs.md#timeline-and-handoffs)

- **P1 · Live voice preview during Hold to talk · Done in prototype**
  - Hold and speak. Verify live text replaces the waveform. Release once. Cancel or release silently to discard the preview.
  - [Design spec](specs.md#p2--presentation-and-prototyping)

## Native iOS review follow-ups · December 12, 2026

- Use the [component review](reviews/2026-12-12-ios/review.md#components-to-update) for evidence, owners, and checks.
- Keep one shared Design tracker; the report is supporting evidence.

| ID | Priority | Status | Work | Completion check |
| --- | --- | --- | --- | --- |
| IOS-D01 | P0 | Implemented; simulator checked | Gate Guide links and guidance controls. | Guidance stays unavailable without approved waiver content; logging and factual recall remain usable. |
| IOS-D02 | P1 | Implemented; simulator checked | Expand chip and Retry touch targets. | Verify at least 48 × 48 pt with short labels and large text. |
| IOS-D03 | P1 | Implemented; simulator checked | Unify conversation bubble surfaces. | Match the approved shape and 80% opacity over both themes and photos. |
| IOS-D04 | P1 | Implemented; simulator checked | Soften Timeline overlap. | Event text no longer competes with the composer; boundary events remain reachable. |
| IOS-D05 | P1 | Implemented; simulator checked | Use approved reduced-motion stills. | Both capture and home show the matching PNG when Reduce Motion is on. |
| IOS-D06 | P2 | Implemented; simulator checked | Resolve Chat versus Track naming. | Use the approved Chat name; visible labels and affected specs match. |
| IOS-D07 | P1 | Implemented; simulator checked | Keep the theme on Account and pushed pages. | Forest and Dusk continue behind page content and shared controls. |
| IOS-D08 | P1 | Implemented; simulator checked | Verify Compact Week event access. | Every overlapping event is independently reachable by touch and VoiceOver. |
| IOS-D09 | P1 | Implemented; simulator checked | Fix bottle draft control contrast. | Measure readable unit, amount, error, and action colors in both themes. |
| IOS-D10 | P1 | Implemented; simulator checked | Add text or manual fallback in unavailable capture. | Keep details through camera-only, mic-only, and both-unavailable recovery. |

- [First-five implementation checks and remaining coverage](reviews/2026-12-12-first-five/verification.md) apply to IOS-D01 through IOS-D05.

- [Remaining-task implementation checks and coverage limits](reviews/2026-12-12-remaining/verification.md) apply to IOS-D06 through IOS-D10.

## Welcome screen review follow-ups

- Use the [Principal Designer review](reviews/ios-welcome/principal-review.md) for evidence and the reviewed commit.
- Keep the implementation and response on [PR #55](https://github.com/Lingfei-Li/agentbaby/pull/55).

| ID | Priority | Status | Owner | Work | Completion check |
| --- | --- | --- | --- | --- | --- |
| IOS-W01 | P1 | Requested before shipping | iOS Chat Engineering | Fix Forest primary-button text contrast. | Use an explicit readable label color and provide an updated screenshot with at least 4.5:1 text contrast. |
| IOS-W02 | P2 | Requested before shipping | iOS Chat Engineering with iOS Design Engineering | Strengthen Dusk permission explanations. | Measure at least 4.5:1 at both body-text positions and preserve readable Forest text. |
| IOS-W03 | P1 | Pending native verification | iOS Design Engineering | Check welcome accessibility and permission recovery. | Record large-text and VoiceOver results, denial paths, draft preservation through Settings, and separate simulator and iPhone coverage. |
