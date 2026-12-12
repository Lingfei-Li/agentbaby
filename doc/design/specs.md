# Design specs

- [Design first principles](first-principles.md) · [Product behavior and policy](../product/specs.md)
- [Capture prototype](../../prototype/index.html) · [Lock-screen prototype](../../prototype/push-notifications.html)

## P0 · Core interactions

- Start with the Chat view. [First-use and sensor rules](../product/specs.md#p0--first-use-and-capture)
- Tap the star to enter multimodal mode. Hide the conversation and open the foreground camera.
- Pin the speaking and capture prompt at the top. Show Pip wearing headphones at a monitor.
- Replace typing with a live microphone waveform. Align Back flush with the left edge. The waveform shows microphone activity.
- Show camera and speech details in one pending card. Keep capture visible after confirmation. [Capture and save rules](../product/specs.md#p0--first-use-and-capture)
- Keep all five tabs visible during capture. Back opens the previous view. A tab opens its own view and exits capture.
- Extend the scrollable chat behind Pip and the composer. Fade and blur its top and bottom edges.
- On iOS 26 and later, blur scrolling content behind the Chat header. Reduce the blur radius from the status area to zero below the Pip title. Keep the bubbles visible through the blur.
- Open Chat at the newest message. Reveal older messages in pages as the caregiver scrolls up and keep the message they were reading in place.
- Pin Next up and the baby-details reminder beneath Pip on Chat.
- Swipe horizontally between prompts. Show 10 points of the second card at the trailing edge on iOS and 10 CSS pixels in the prototype.
- Fit Pip and the pinned row within the top third when space permits.
- Keep the animated character centered above the name, including when the keyboard is open or text is enlarged.
- On every native screen and sheet, tap outside the active text input to dismiss the keyboard and keep the draft. Use a second tap to activate a control. Tapping another text input moves focus. Composer suggestions keep the composer focused.
- Match the character’s visible size to the Chat prototype.
- Give each card enough height for its full border, text, and actions, including at large text sizes.
- Let oversized prompts scroll between Pip and the composer.
- Use 80% opaque glass for message bubbles.
- Place caregiver messages on the right and Pip’s replies on the left. Omit visible sender labels.
- Place one local timestamp beside each consecutive group of messages within the same minute. Keep the text readable without a filled background.
- Use fully rounded message bubbles and larger conversation text.
- Bold stated amounts, units, and durations in conversation.
- Use bold text for bubble actions. Underline the primary action. Add “Yesterday” or the month and day for older messages.
- Keep uploads (+), typing, and the AI star in one bar across tabs and details. Preserve drafts when switching.
- Press Enter to send and open the reply in Chat. Show receipts and Undo in the thread. [Logging, correction, and recall rules](../product/specs.md#p0--record-correct-and-recall-care)
- Speak as the baby. “I spotted a bottle. Did I just have a feed?”
- Limit each screen to three inputs or questions. Use touch targets of at least 48 × 48 pt on iOS and 48 × 48 CSS px in the prototype.
- Keep each event in a separate editable draft. Show one clarification at a time and one action for the batch. [Batch rules](../product/specs.md#p0--record-correct-and-recall-care)
- Show why Next up appeared. [Recommendation, reminder, and guidance rules](../product/specs.md#p0--timers-reminders-and-personal-guidance)
- Show the caregiver and pending sync state on shared care. [Sharing rules](../product/specs.md#p0--share-the-next-shift)
- Follow [response targets and privacy rules](../product/specs.md#p0--language-privacy-and-accessible-use).

## P1 · Everyday use

- Pin the baby-details prompt above new messages. [Profile fields and Later](../product/specs.md#p1--optional-baby-details)
- Stack camera offers in detection order. Show each received reminder in the chat thread. [Capture sessions](../product/specs.md#p0--first-use-and-capture) · [Delivery and history](../product/specs.md#p0--record-correct-and-recall-care)
- Show confirmed care and scheduled countdowns in Timeline. Keep History editable and Memory scrollable.
- Show live volume and Back inside the composer. Keep typing and manual entry available.
- Show import dates, amounts, and units during review. [Import rules](../product/specs.md#p0--bring-history-and-take-it-with-me)

## P2 · Presentation and prototyping

- Use Nunito throughout the native interface, including the composer, suggestions, tab labels, forms, and sheets. Use Medium for regular text and Bold for emphasis.
- Keep timestamps and measurements aligned with Nunito’s equal-width digits.

- Place photos beside the profile fields. Rotate the chat background every ten seconds. Hold a single photo when Reduce Motion is on.
- Keep the camera quiet while searching for items.
- Center Pip at the top. Show the saved baby name underneath with contrast over the active background. Default to “agentbaby”.
- Use five liquid-glass tabs in order: Chat, Timeline, Guide, Memory, Settings.
- Open Timeline, Guide, Memory, and Settings as separate pages. Keep the Chat conversation when switching tabs.
- Put the gear in Settings. Keep the tab labels readable on narrow and unfolded screens.
- Place `App Ver. <short commit> · <branch>` below the main Settings list. Show the commit date, 24-hour time to the minute, and time zone offset beneath it.
- Keep both lines readable above the Settings composer at the bottom of the scroll area.
- Give native Developer pages the full space above the tab bar. Hide the shared care composer while the Developer pages are open.
- Show editable starter examples in Memory. [Memory approval rules](../product/specs.md#p0--timers-reminders-and-personal-guidance)
- Use the selected Forest or Dusk gradient behind chat until photos are added. Give the composer a neutral, translucent glass surface with a visible rim.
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
- Use discreet lock-screen copy. Label the main action, Snooze, and Skip. [Reminder delivery rules](../product/specs.md#p0--timers-reminders-and-personal-guidance)
- Show [standing Pip](../../assets/pip/home-clear.gif) on Chat.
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

- Give language, units, and region separate controls in Settings. [Language and travel rules](../product/specs.md#p0--language-privacy-and-accessible-use)
- Show a focused confirmation for the care region. Keep the reviewed help route reachable. [Guidance eligibility](../product/specs.md#p0--opt-in-to-caregiving-guidance) · [Reviewed sources](../product/specs.md#p0--timers-reminders-and-personal-guidance)

## Native guidance availability

- Keep care guidance unavailable while the app has no applicable approved waiver.
- Show the guidance state in Guide and Settings.
- Use neutral availability copy and keep factual history reachable.
- Keep care-instruction links, proactive guidance, and tentative care suggestions hidden in this state.
- Keep logging prompts, confirmed care recall, timers, and caregiver-set reminders available.
- Show a neutral reply for a guidance request; asking does not enable guidance.
- Hide previously generated guidance and exclude it from later conversation context.
- Do not offer an acknowledgment control when approved waiver content is unavailable.
- Follow the [Product guidance policy](../product/specs.md#p0--opt-in-to-caregiving-guidance) when approved content becomes available.

## Native component acceptance checks

- Verify guidance stays unavailable on a fresh guest install and after relaunch.
- Verify a clear care entry and confirmed-record lookup work while guidance is unavailable.
- Verify a guidance request shows no instructions, source link, or tentative suggestion.
- Verify suggestion chips and capture Retry have touch areas of at least 48 × 48 pt.
- Use the same 80% opaque glass treatment for conversation and pending cards.
- Round bubble corners to suit the card height without clipping multiline content or actions.
- Check both themes, photo backgrounds, large text, and Reduce Transparency for affected bubble content.
- Soften Timeline content behind the header, reminder row, composer, and tabs without obscuring the active controls.
- Keep the first and last Timeline events reachable by scrolling.
- Verify Reduce Motion uses the approved standing and listening PNGs with transparent edges and the same artwork alignment.

## Remaining native component checks

- Use Chat as the first visible tab and accessibility name; keep internal identifiers stable.
- Carry Forest or Dusk behind Account and pushed native pages, including developer lists and detail views.
- In File storage, center the database export icon next to the file size and give them separate space in the row.
- Put Copy all in the Developer content page toolbar. Put Copy beside section titles and use Copy section for fields in a raw payload.
- In Compact Week, tap a day lane to open its event list; keep the date button's Day navigation.
- Keep the current category filter in that list.
- Give each event list row a touch area at least 48 pt high and a spoken label with its date, time, category, details, and sample state.
- Keep every overlapping event available in the list without relying on thin markers or nearby taps.
- Keep care events and handoffs separate in the calendar when a handoff refers to the same care record.
- Use deep pine controls and readable secondary text on warm paper review cards in either theme.
- Give amount inputs a visible label and a readable placeholder; keep errors distinct and readable.
- While a care review is open, keep Pip visible and defer the profile and Next up prompts so they cannot cover the form fields. Restore applicable prompts when review closes or confirmation finishes.
- In capture, keep Type instead and Manual entry available beside the sensor status.
- Stop capture before recovery, keep unconfirmed entries for review, and keep any available transcript in the composer.
- Type instead opens editable captured details when an entry exists; otherwise focus the typed composer.
- Manual entry opens captured entries for review when present; otherwise open the activity picker.
- Recovery alone saves no care. Verify camera-only, microphone-only, and both-unavailable states with synthetic fixtures; report hardware coverage separately.

## Timeline and handoffs

- Open a caregiver handoff note on Timeline. Focus its saved event.
- Open the event to read the snapshot. Keep Timeline selected.
- Show the snapshot with its recorded author and time. [Handoff scope and snapshot rules](../product/specs.md#p0--bring-history-and-take-it-with-me)
- Show day and Monday-to-Sunday week views. Use local dates.
- Show relative time alongside event timestamps. Refresh it each minute.
- Mark the current local time on today’s position in Day and Week. Refresh the marker every minute.
- Swipe left in Day to see the next day. Swipe right for the previous day. Keep vertical scrolling and event taps available.
- Read Day from top to bottom on an hourly grid. Color blocks by category. Place overlapping events side by side.
- Keep the event title and start time readable in short Day blocks. Offer full timing and other details when opened.
- In the prototype, default to Mock data. Use the sidebar to switch to No data or Saved care. Remember the chosen mode after reload.
- On iOS, place Reset to sample data in its own section at the bottom of Developer and confirm in a dialog. [Sample eligibility and reset scope](../product/specs.md#native-sample-care-and-reset)
- Label events in the sample preview. Open saved handoffs with their recorded care details.
- Omit the reminder creation button below the Timeline calendar.
- Show seven days of sample care ending today. Include overnight sleep and varied short and long naps. Include bottle and nursing feeds, diaper changes, shift handoffs, and reminders.
- Place point events on the time axis. Span sleep bars from start to end across days.
- Put Day, Week, and Compact above the event filters.
- Toggle Feeds, Sleep, or Diapers. Choose Handoffs, Reminders, Suggestions, or All events in More. Keep one filter active.
- In Compact Week, fill the calendar area with seven day bars. Plot events on a shared time axis.
- Shade 6 PM to 6 AM on the Week time bars. Keep grid lines and event colors visible.
- Keep sample selection in the prototype sidebar. Label sample event details when opened.
- Show Next up on Chat.
- Float up to three upcoming reminder cards above the Timeline composer. Swipe sideways to browse.
- In Mock data, include a future sample when there are no upcoming saved reminders. Identify samples in event details.
- Use one tinted, translucent glass surface for the entire reminder card. Let the calendar show through and make the whole card a button.
- Put the bell before Next up and the countdown beside it. Show the reminder title and scheduled time below.
- Mark reminder events with a bell in Day and Week.
- Show Pip’s tentative suggestions with a dashed outline in Day, Week, and Compact Week.
- Show Accept and Decline in the suggestion detail. [Decision and reminder rules](../product/specs.md#p0--timers-reminders-and-personal-guidance)
- Include a sample suggestion in Mock data. Its acceptance and decline affect the preview only. Offer Replay a suggestion in prototype controls.
- Format durations of an hour or more in hours and minutes.
- Use Nunito Medium for Chat’s Next up description.
- Use subtle medium-weight text for grouped chat timestamps. Wrap long dates on narrow screens.
- Left-align chat and prompt actions. Use compact bold text and underline the primary action.
- Open the reminder from its card. Hide the row when there are no upcoming reminders or the preview shows No data.
- Scroll Timeline behind the top controls and bottom composer. Soften overlap with gradient blur and keep the first and last events reachable.
- Show the selected date or week range beside the navigation arrows. Offer Today when browsing another period.
- Open Day near its first event. Bring a newly confirmed event into view when it falls within the selected day and filter. Keep keyboard focus on the calendar controls when the period changes.
- Label scheduled reminders. Keep current suggestions separate from recorded events.

## Live care completions

- Update chips as a caregiver types or speaks. Use partial speech when available.
- Show the relevant chips above the active input. Tap a chip to fill the draft.
- Follow [Product’s chip choices, amount rules, and confirmation checks](../product/specs.md#floating-prompts-while-entering-care).

## Editing Chat messages

- Long-press a sent message to open Copy and Edit. Right-click or press Enter on the focused message to open the same menu.
- Mark a saved edit Edited. Show Copy alone when editing is unavailable.
- Keep the composer draft intact. [Edit and conflict rules](../product/specs.md#edit-a-sent-message)

## Sample conversations

- In Mock data, show sample Chat exchanges about a feed, diaper, nap, reminder, and handoff.
- Place examples above real conversations. Label the sample group for assistive technology.
- Keep sample turns read-only and out of the care log. Hide them in Saved care and No data.
- Switch sample modes in the prototype sidebar without leaving Chat.

## Chat suggestions

- Show Pip’s recommendations above the shared composer in Hold to talk and Type, including when idle.
- Place a scrollable row of pill buttons directly above the composer and keyboard.
- Keep the row visible when focus leaves the input. Hide it when Pip returns no actions.
- In the prototype sidebar, choose a care context and a maximum of one to four suggestions.
- Automatic mode uses a running timer, scheduled reminders, or the latest recorded feed to pick the context.
- Tap a suggested action to fill the focused composer. Keep the conversation and scroll position intact.
- Refresh the chips immediately. Tap “Log a diaper” then “Wet” to compose “Log a diaper Wet”. Press Enter to send.
- Invite free-form replies in any order. Use a short clarification message when a time is unclear.
- Show a short receipt with Undo in the bubble. [Send and edit rules](../product/specs.md#p0--record-correct-and-recall-care)
- Treat in-app status notices as Pip messages. Send a new caregiver message when they tap Undo, then show Pip’s reply.
- Keep earlier messages in Chat when applying a correction.
- Turn off browser autocomplete, autocorrect, and spellcheck in the Chat composer.
- Send “What should I do now?” for a next step from Pip.
- Send “What’s in the next 30 minutes?” to see active reminders due within that window.
- Say when the window is empty. Keep each question and answer in chat.

## Prototype usability refinements

- Keep text actions in chat and pinned prompts at least 48 × 48 CSS px before device-preview scaling.
- Keep a short pinned prompt within the top third when it fits. Let a taller prompt use the space between the header and composer while retaining at least 96 px for conversation.
- Let oversized prompt cards scroll vertically. Keep horizontal swiping between prompts available.
- Title a saved feed review “Edit bottle” or “Edit nursing”. Name the original occurrence time and explain that Save changes updates this entry.
- Present a saved handoff's last recorded feed, running sleep timer, and next agreed reminder together before other care details.
- Label the handoff as a saved snapshot with its author and capture time. Keep later record changes out of that snapshot.
- Keep “Type instead” reachable in multimodal capture, including when microphone access or on-device recognition fails.
- Type capture details in the same bottom composer. Keep pending cards visible and require Confirm to save them.
- When camera access fails, explain that typing and available voice input still work.
- When Hold to talk fails after speech arrives, keep the recognized words in the typing composer. Let the caregiver check and send them.
- Check a 375 px Fit preview, desktop device previews, both themes, and enlarged text.
- Check a saved feed edit, a handoff with no timer or reminder, and unavailable capture with an existing pending card.

## Care Studio voice welcome

- Show the voice welcome on first open. Keep Enable voice input and Continue with typing available without an account or profile.
- Keep the camera and microphone off during the welcome and permission preview.
- Continue with typing opens Chat with the keyboard closed. Keep the existing care composer draft.
- Simulate Microphone and Speech Recognition states in the prototype controls. Identify the simulation in the preview controls.
- Open Hold to talk when both simulated permissions are allowed. Keep typing when either is missing, denied, or restricted.
- From the mic action, explain missing permissions. Offer Keep typing and, when appropriate, a labeled Settings preview.
- Preserve the draft while reviewing permissions and returning to Chat.
- Use deep pine text on Forest's leaf primary action. Keep permission explanations at least 4.5:1 against both theme backgrounds.
- Give the welcome a focused heading and keep the underlying app inert until a choice is made.
- Let the welcome scroll and its buttons wrap at enlarged text sizes. Keep actions at least 48 × 48 CSS px before preview scaling.
- Offer Replay welcome in the preview controls and Show welcome under Settings → Voice input. Keep saved care and drafts.
- Reset everything clears the welcome preference along with other prototype settings.
- Follow the [flow checks and publishing record](reviews/care-studio-welcome/verification.md).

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
