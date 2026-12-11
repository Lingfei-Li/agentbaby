# Design specs

- [Design first principles](first-principles.md)
- [Capture prototype](../../prototype/index.html) · [Lock-screen prototype](../../prototype/push-notifications.html)

## P0 · Core interactions

- Launch in chat with the camera and microphone off.
- Tap the star to enter multimodal mode. Hide the conversation and open the foreground camera.
- Pin the speaking and capture prompt at the top. Show Pip wearing headphones at a monitor.
- Replace typing with a live microphone waveform. Align Back flush with the left edge. The waveform shows microphone activity.
- Merge object detections and spoken details into a pending record. Confirm saves once and keeps capture active.
- Back stops both sensors and returns to the previous view. Keep all five tabs visible. Selecting a tab stops capture and opens that tab. Discard unconfirmed details on exit.
- Extend the scrollable chat behind Pip and the composer. Fade and blur its top and bottom edges.
- On iOS 26 and later, blur scrolling content behind the Chat header. Reduce the blur radius from the status area to zero below the Pip title. Keep the bubbles visible through the blur.
- Open Chat at the newest message. Reveal older messages in pages as the caregiver scrolls up and keep the message they were reading in place.
- Pin Next up and the baby-details reminder beneath Pip on Track.
- Swipe horizontally between prompts. Show 10 points of the second card at the trailing edge on iOS and 10 CSS pixels in the prototype.
- Fit Pip and the pinned row within the top third when space permits.
- Keep the animated character centered above the name, including when the keyboard is open or text is enlarged.
- On every native screen and sheet, tap outside the active text input to dismiss the keyboard and keep the draft. Use a second tap to activate a control. Tapping another text input moves focus. Composer suggestions keep the composer focused.
- Match the character’s visible size to the Track prototype.
- Give each card enough height for its full border, text, and actions, including at large text sizes.
- Let oversized prompts scroll between Pip and the composer.
- Use 80% opaque glass for message bubbles.
- Place caregiver messages on the right and Pip’s replies on the left. Omit visible sender labels.
- Place one local timestamp beside each consecutive group of messages within the same minute. Keep the text readable without a filled background.
- Use fully rounded message bubbles and larger conversation text.
- Bold stated amounts, units, and durations in conversation.
- Use bold text for bubble actions. Underline the primary action. Add “Yesterday” or the month and day for older messages.
- Press Enter to send a message and show Pip’s reply in the conversation. Keep the composer available across tabs and detail pages. Preserve draft text when switching. Route a sent message to Chat. Let the model interpret sent messages and choose an action. Save valid logging actions without a review step. Show a receipt and offer Undo. Ask a focused question when details are unclear. Keep uploads (+), typing, and the AI star in one bar.
- Speak as the baby. “I spotted a bottle. Did I just have a feed?” Ask before logging.
- Limit each screen to three inputs or questions. Use touch targets of at least 48 × 48 pt on iOS and 48 × 48 CSS px in the prototype.
- At p95, acknowledge in 100 ms. Target 500 ms for local results and 2 s for assisted replies.
- Accept multiple events per turn. Allow spoken or typed interruptions. Preserve untouched draft fields.
- Ask one clarification at a time. Confirm the batch once, save each event once, and offer group Undo.
- Offer one next step. Explain its basis. Notify only for agreed reminders. Honor quiet hours and dismissal.
- Keep care data on-device. End-to-end encrypt sharing with invited caregivers. Show who logged care and what awaits sync.
- Use confirmed records for handoffs. Never infer hunger, illness or distress from a detection or missing log.

## P1 · Everyday use

- On launch, ask only for the missing name or birth date. Pin the prompt above new messages. “Later” lasts one launch.
- Stack each detected item once per capture session. Append messages. Reopening a push preserves the conversation.
- Show confirmed care and scheduled countdowns in Timeline. Keep History editable and Memory scrollable.
- Show live volume and Back inside the composer. Keep typing and manual entry available.
- Follow the caregiver’s language. Use reviewed, age- and region-appropriate care sources.
- Review imports before saving. Preserve original times and units.

## P2 · Presentation and prototyping

- Use Nunito throughout the native interface, including the composer, suggestions, tab labels, forms, and sheets. Use Medium for regular text and Bold for emphasis.
- Keep timestamps and measurements aligned with Nunito’s equal-width digits.

- Offer an optional name alongside birth date and weight.
- Offer baby photos in the profile. Store them on-device and rotate the chat background every ten seconds.
- Use the shared green gradient before photos are added. Hold a single photo when reduced motion is enabled.
- Keep the camera quiet while searching for items.
- Center Pip at the top. Show the saved baby name underneath with contrast over the active background. Default to “agentbaby”.
- Use five liquid-glass tabs in order: Chat, Timeline, Guide, Memory, Settings.
- Open Timeline, Guide, Memory, and Settings as separate pages. Keep the Chat conversation when switching tabs.
- Put the gear in Settings. Keep the tab labels readable on narrow and unfolded screens.
- Give Memory editable starter examples. Save them only with caregiver approval.
- Use the selected Forest or Dusk gradient behind chat. Give the composer a neutral, translucent glass surface with a visible rim.
- Use the same 42–44 px glass shell for Hold to talk, typing, and the waveform. Keep its edges and distance from the tab bar fixed across modes.
- Draw the plus, AI, and capture Back controls as 40 px circles. Align them to the bar edges and preserve 48 px touch areas.
- Open the shared composer on “Hold to talk”. Hold it to start on-device speech.
- Center Hold to talk and Listening… between the composer controls.
- Show a temporary outgoing bubble with microphone activity during a hold. Use a status label if audio levels are unavailable.
- Replace the waveform with the live transcript in that bubble. Send the final transcript once on release.
- Drop the temporary bubble on silent release or cancellation. Stop recognition and the local volume display.
- Show words as they arrive. Release to send finalized speech once. Slide off or press Escape to cancel.
- Show a keyboard beside the AI star. In typing mode, show a microphone there. Keep typed drafts when switching.
- Offer typing if local speech or microphone access is unavailable.
- Center the typing placeholder “ask or log anything”. Use Nunito Medium and a soft translucent gray. Align typed text at the start.
- Provide Reset everything in the sidebar. Confirm before clearing the baby profile and all local prototype data.
- Keep preview device, Light or Dark appearance, and push notifications in the left sidebar. Keep device and appearance reachable on small screens.
- Sync the sidebar theme with Settings and remember it after reload. Carry the theme gradient across tabs. Keep photos and live capture visible on their own backgrounds.
- Show a Dynamic Island on the iPhone 18 Pro and Pro Max previews. Keep app headers below it.
- Use the browser safe area on phones with a native inset. Skip the simulated island there.
- Keep the Duo previews clear of a simulated island. Keep Fit clear of all simulated hardware.
- Reserve space under the composer and tabs for the home indicator. Use the native safe area when available. Hide the simulated indicator while the keyboard is open.
- Enable camera and voice test controls only during multimodal capture.
- Replaying a detection must preserve the draft and avoid duplicate logs.
- Each in-app reminder trigger adds one actionable message. Stack test pushes on a separate lock screen.

## Handoff

- Use the [Pip app icon](../../assets/app-icon.png) for the launcher. Let the platform mask the square master.
- Get shared artwork and typography from the [asset index](../../assets/README.md).

- Use **AgentBaby** as the iOS launcher name.
- Keep all native screens and sheets in upright portrait when the device rotates.
- Use lowercase **agentbaby** in the interface.
- Use leaf green `#D8E9B7`, deep pine `#17382C`, warm paper `#FBFBF5`, and night green `#18241E`.
- Check large text, visible focus, dark mode, and reduced transparency.
- Keep the camera in the foreground. Stop capture when hidden.
- Preserve each draft when opening optional fields.
- Label pending edits and the last sync for shared care.
- Keep push copy discreet. Offer Snooze, Skip, and an action.
- Show [standing Pip](../../assets/pip/home-clear.gif) on Track.
- Keep the area around Pip transparent on both the home and camera backgrounds.
- Switch to [headphones Pip](../../assets/pip/listening-clear.gif) during multimodal capture. Restore standing Pip on exit.
- Use the matching [standing still](../../assets/pip/home.png) or [listening still](../../assets/pip/listening.png) when Reduce Motion is on.
- Treat the avatar as decorative when a message already names Pip.
- Keep its face, hat, and leaf visible at header size.

| Capture | Review | Timeline | Lock screen |
| --- | --- | --- | --- |
| [Bottle observation](screens/capture.png) | [Feed draft](screens/review.png) | [Care entries](screens/timeline.png) | [Stacked pushes](screens/push.png) |

- [Listening Pip, waveform, and a pending record](screens/multimodal.png)

## Language and regional settings

- Set speech language, display units, and care region separately.
- Ask parents to confirm the care region before giving regional guidance.
- Preserve original quantities and times when a family travels or changes language.
- Use reviewed local help routes. Keep urgent guidance available offline.

## Timeline and handoffs

- Open a caregiver handoff note on Timeline. Focus its saved event.
- Open the event to read the snapshot. Keep Timeline selected.
- Save the author, time, latest care details, timer, shared activity, routine, and scheduled reminders.
- Reopening the same note keeps one snapshot. Later edits leave its contents intact.
- Show day and Monday-to-Sunday week views. Use local dates.
- Show relative time alongside event timestamps. Refresh it each minute.
- Mark the current local time on today’s position in Day and Week. Refresh the marker every minute.
- Swipe left in Day to see the next day. Swipe right for the previous day. Keep vertical scrolling and event taps available.
- Read Day from top to bottom on an hourly grid. Color blocks by category. Place overlapping events side by side.
- Keep the event title and start time readable in short Day blocks. Offer full timing and other details when opened.
- In the prototype, default to Mock data. Use the sidebar to switch to No data or Saved care. Remember the chosen mode after reload.
- On iOS, show the sample preview while the device has no saved timeline records, handoffs, reminders, or running timer.
- In Settings, offer Reset to sample data. Confirm before replacing local care, chat, timers, reminders, and handoffs. Preserve the profile, photos, routines, preferences, and account.
- After a confirmed reset, use the saved care, reminders, handoffs, and chat in Track, Timeline, and Guide. Show the same details and actions as for other saved records.
- Label events in the sample preview. Open saved handoffs with their recorded care details.
- Omit the reminder creation button below the Timeline calendar.
- Show seven days of sample care ending today. Include overnight sleep and varied short and long naps. Include bottle and nursing feeds, diaper changes, shift handoffs, and reminders.
- Place point events on the time axis. Span sleep bars from start to end across days.
- Put Day, Week, and Compact above the event filters.
- Toggle Feeds, Sleep, or Diapers. Choose Handoffs, Reminders, Suggestions, or All events in More. Keep one filter active.
- In Compact Week, fill the calendar area with seven day bars. Plot events on a shared time axis.
- Shade 6 PM to 6 AM on the Week time bars. Keep grid lines and event colors visible.
- Keep sample selection in the prototype sidebar. Label sample event details when opened.
- Show Next up on Track.
- Float up to three upcoming reminder cards above the Timeline composer. Swipe sideways to browse.
- In Mock data, include a future sample when there are no upcoming saved reminders. Identify samples in event details.
- Use one tinted, translucent glass surface for the entire reminder card. Let the calendar show through and make the whole card a button.
- Put the bell before Next up and the countdown beside it. Show the reminder title and scheduled time below.
- Mark reminder events with a bell in Day and Week.
- Show Pip’s tentative suggestions with a dashed outline in Day, Week, and Compact Week.
- Accept a suggestion to change that event into an in-app reminder. Decline removes it. Save real decisions across reloads.
- Include a sample suggestion in Mock data. Its acceptance and decline affect the preview only. Offer Replay a suggestion in prototype controls.
- Format durations of an hour or more in hours and minutes.
- Use Nunito Medium for Track’s Next up description.
- Use subtle medium-weight text for grouped chat timestamps. Wrap long dates on narrow screens.
- Left-align chat and prompt actions. Use compact bold text and underline the primary action.
- Open the reminder from its card. Hide the row when there are no upcoming reminders or the preview shows No data.
- Scroll Timeline behind the top controls and bottom composer. Soften overlap with gradient blur and keep the first and last events reachable.
- Show the selected date or week range beside the navigation arrows. Offer Today when browsing another period.
- Open Day near its first event. Bring a newly confirmed event into view when it falls within the selected day and filter. Keep keyboard focus on the calendar controls when the period changes.
- Label scheduled reminders. Keep current suggestions separate from recorded events.

## Live care completions

- Update chips as a caregiver types or speaks. Use partial speech when available.
- For a diaper, offer Wet, Dry, Dirty, and Mixed. For a feed, offer a volume, Breast, and Bottle.
- Treat “breed” as a feed cue in the prototype.
- Estimate a logging shortcut from the last two measured feeds. Add the last positive difference to the latest amount.
- With one measured feed, reuse its amount and unit. With none, offer 30 mL.
- Tapping a chip fills the draft. Sending text or confirming voice capture records the entry.

## Editing Track messages

- Long-press a sent message to open Copy and Edit. Right-click or press Enter on the focused message to open the same menu.
- Cancel leaves the message and its actions intact.
- Save an edit to undo the original action and rerun Pip with the revised text. Mark the message Edited.
- Preserve unrelated care records. Ask the caregiver to edit the latest message or record if it changed later.
- Offer Copy for older messages that have no action history.

## Sample conversations

- In Mock data, show sample Track exchanges about a feed, diaper, nap, reminder, and handoff.
- Place examples above real conversations. Label the sample group for assistive technology.
- Keep sample turns read-only and out of the care log. Hide them in Saved care and No data.
- Switch sample modes in the prototype sidebar without leaving Track.

## Track suggestions

- Show Pip’s recommendations above the shared composer in Hold to talk and Type, including when idle.
- Place a scrollable row of pill buttons directly above the composer and keyboard.
- Keep the row visible when focus leaves the input. Hide it when Pip returns no actions.
- In the prototype sidebar, choose a care context and a maximum of one to four suggestions.
- Automatic mode uses a running timer, scheduled reminders, or the latest recorded feed to pick the context.
- Tap a suggested action to fill the focused composer. Keep the conversation and scroll position intact.
- Refresh the chips immediately. Tap “Log a diaper” then “Wet” to compose “Log a diaper Wet”. Press Enter to send.
- Invite free-form replies in any order. Keep details across messages and accept corrections.
- Ask for unclear times. Sending the details saves the entry. Show a short receipt in chat and offer Undo in the bubble.
- Treat in-app status notices as Pip messages. Send a new caregiver message when they tap Undo, then show Pip’s reply.
- Apply later corrections to the same entry. Keep earlier messages in chat.
- Turn off browser autocomplete, autocorrect, and spellcheck in the Track composer.
- Send “What should I do now?” for a next step from Pip.
- Send “What’s in the next 30 minutes?” to see active reminders due within that window.
- Say when the window is empty. Keep each question and answer in chat.

## Acceptance checks

- Test “breast milk”, then “30 mL”, then “left”. Confirm one record and stay in capture.
- The prototype simulates intent extraction locally. Provide a camera sample and an editable, prefilled voice sample in the sidebar.
- Detect a bottle. Enter 80 mL. Check that only Save adds the feed to Timeline and History.
- Log a bottle and diaper in one turn. Correct the amount while Pip replies.
- Confirm zero records before Save. Retry Save. Expect two records. Undo both.
- Trigger sleep, bottle, then sleep. Expect three actionable messages.
- Reopen a push twice. Clear the tray. Keep one message per delivery.
- Launch without a profile. Ask for name and birth date.
- Save either field on its own. Relaunch. Ask only for the other field.
- Save both fields. Relaunch. Hide the reminder even if weight is missing.
- Verify quiet hours, denied permissions, text expansion, and right-to-left layouts.
- Preserve imported dates and units. Importing must never start timers or reminders.
- Test real microphones, camera recognition, notifications, and shared care on hardware.

- [Original research, regional rules, and review notes](https://github.com/Lingfei-Li/agentbaby/blob/ae98a76bddf8a618644103d2e17930db7a93cf52/docs/superpowers/specs/2026-12-09-agentbaby-design.html)

- Place the timestamp beside the last message in each consecutive group sent in the same minute.
