# Product specs

- [Product vision and priorities](first-principles.md) · [Interaction design](../design/specs.md) · [Engineering and release checks](../engineering/specs-overview.md)
- [Data management, bidirectional cloud sync, and memory generation](specs-data-sync.md)
- P0 covers the core care loop from first log to shared handoff. P1 and P2 additions are identified below. The stories describe expected behavior. The browser demonstrates flows with synthetic data. Hardware checks are still required for native capture, notification delivery, and encrypted sharing.

## P0 · First use and capture

| As a caregiver, I want to… | Acceptance criteria |
| --- | --- |
| Log the first feed while holding my baby. | On first open, show a welcome screen that explains Microphone and Speech Recognition. Let me enable voice input or continue with typing. Then open Chat with the camera and microphone off. The star starts camera-first capture in one tap. Keep the activity catalog off the launch screen. Logging works without a profile or account. Caregiving guidance is available to guests after [waiver acknowledgment](#p0--opt-in-to-caregiving-guidance). Ask for sign-in only when I choose a feature that needs identity, such as sharing. Keep the composer available during setup. |
| Show Pip a bottle or diaper without having to explain the whole event. | After camera permission, recognize possible items locally in the foreground. Ask what happened. A bottle on the counter creates zero records. Offer each item type once per capture session, in detection order. “Not now” dismisses the offer. |
| Finish logging with the camera unavailable or in a dark room. | Deny or revoke camera permission, or simulate unavailable hardware. From the same screen I can speak, type, or enter care manually. Leaving capture or hiding the app stops the camera. |
| Speak while my hands are full, or type while the baby sleeps. | Default to typing if either voice permission is missing. If access was denied, show instructions to re-enable it when I choose Hold to talk. Start voice only after my explicit gesture. Hold to talk uses on-device speech and sends the final transcript once on release. Silence or cancellation sends nothing. Show listening and microphone activity during capture. Stop foreground capture when interrupted. If local speech fails, keep any available partial transcript editable and offer retry, text, or manual entry. Replies are silent unless enabled. |
| Continue the same conversation after a camera observation. | In capture, combine the camera observation and spoken details in one pending record. Confirm once and keep capture active. Back stops the sensors and discards unconfirmed capture details. In chat, type follow-ups or review drafts in the thread. Put file and image selection under +. Canceling a picker leaves the chat draft intact. |

### Floating prompts while entering care

- **User story.** As I type or dictate a care event, I can choose the next relevant detail without leaving the composer or repeating what Pip already heard.
- Show one compact row immediately above the text input or live speech waveform. Update it as text changes and as partial speech transcripts arrive, before Send or Stop. Clear it when the input is empty or unrelated. Keep the input focused and the transcript editable.
- For “diaper,” offer Wet, Dirty, Both, and Dry check. “Checked and dry” keeps the observation separate from a change. Count a change only when the caregiver says or confirms a change happened.
- For “feed,” offer Breast and Bottle. After Breast, offer nursing details such as side. After Bottle, ask for amount consumed and unit if unknown. If “breed” is ambiguous, ask “Did you mean feed?” before showing feed choices.
- Offer a bottle amount such as 30 mL only when the caregiver supplied it or saved it as a template. Label a previous amount as “Last recorded” if shown. Never extrapolate a larger amount from feeding history or present a suggested amount as feeding advice.
- Tapping a prompt fills only the chosen detail in the pending input or draft. Preserve other events and fields. If a later transcript conflicts with an explicit choice, ask which value to keep. Ignore stale suggestions and late transcript updates after leaving the turn. Sending a clear care message saves it and opens the conversation. Ask before saving when details are unclear.
- **Acceptance check.** Type “diaper,” select Dry check, and confirm a check without a change. Expect zero diaper changes. In a fresh live transcript, revise “diaper” to “feed,” select Bottle, and choose a saved 30 mL template. A late “60 mL” transcript must ask which amount to keep. Choose 30 mL. Expect zero feeds before confirmation and one 30 mL feed after retrying confirmation.

### What we learned from the tracking screenshots

- Source: 58 screens in `baby tracking app screenshots.zip`. The screens show choices in forms and menus. Updating those choices above the composer during typing or live transcription is agentbaby’s proposal.

| Screenshot evidence | Decision for agentbaby |
| --- | --- |
| `IMG_1683.PNG` offers Wet, Dirty, Mixed, and Dry. `IMG_1724.PNG` calls the last option Clean. | Offer Wet, Dirty, Both, and Dry check when a caregiver mentions a diaper. A dry check counts as a change only if the caregiver confirms they changed the diaper. |
| Nara opens a feed menu with Breastfeed and Bottle Feed among its choices (`IMG_1699.PNG`). Its bottle form then asks for milk type and leaves the amount unset (`IMG_1700.PNG`). | Ask how the baby fed before surfacing details. For nursing, offer side. For a bottle, ask how much the baby drank and keep the amount blank until supplied or selected. |
| My Baby puts Sleep, Nursing, and Diaper shortcuts on its home screen (`IMG_1717.PNG`). Add Event opens a larger catalog grouped by activity (`IMG_1718.PNG`). | Keep frequent capture paths within reach. Put the full list of supported activities in searchable manual entry so occasional tasks stay discoverable. |

## P0 · Record, correct, and recall care

| As a caregiver, I want to… | Acceptance criteria |
| --- | --- |
| Record what I know, including a feed that happened earlier. | Support bottle amount and unit, nursing side and duration when known, sleep start and end, and wet, dirty, both, or unspecified diapers. Let me adjust the occurrence time. Preserve unknown optional fields and original units. |
| Describe several events in one breath. | Parse every event in spoken or typed input into separately editable drafts. Ask one question at a time. If both events share an ambiguous time, resolve it once. Show the group before a single tap or spoken confirmation. |
| Correct Pip mid-reply without starting over. | Interrupt by voice or text while Pip generates or speaks. Stop the old reply, ignore late results, and change only the requested field. Opening optional details or closing and resuming review preserves the drafts. Discard writes nothing. |
| Know whether my record was saved. | Clear care details sent in Chat save with Undo. Ask a focused question when details are unclear. Confirm pending capture and grouped drafts once. Show success only after local persistence succeeds. A failed save keeps the review available. Repeating confirmation writes each event once. Undo reverses a group together. |
| Find the last feed and fix a mistaken time. | History groups confirmed records by care date and supports category filtering, backfill, edits, deletion, and Undo. Recall answers link to the confirmed entry and show its time and amount if known. With no matching entry, say so. Keep History and manual edits available offline without Pip. |
| Understand what happened and what is still scheduled. | Lead Timeline with an active timer or agreed reminder when present, then show confirmed care by occurrence time. Keep category filters one tap away and omit empty sections for unused types. Chat preserves caregiver messages, Pip replies, and each delivered reminder in arrival order. Reopening or clearing a push keeps earlier messages and adds no duplicate. |

- **Batch check.** Enter “70 mL bottle and a wet diaper.” Interrupt with “Actually, 80 mL.” Inspect both drafts. Expect zero records before confirmation, exactly two after retrying confirmation, and neither after group Undo.

### Edit a sent message

- Let the caregiver edit a sent message when its action history supports a safe reversal.
- Cancel preserves the message and its actions. Saving reverses the original action and reprocesses the revised message.
- Apply a later correction to the existing care record.
- If a later edit changed a linked record, preserve that record. Direct the caregiver to edit the latest message or record instead.
- Offer copying for older messages without action history. [Chat interaction and checks](../design/specs.md#editing-chat-messages)

## Baby care tracking catalog

- **User story.** I can log a familiar activity immediately and find a less-used one when I need it.
- **Discovery.** Under + → Manual entry, let me search the supported activities. In chat, sending clear care details saves the entry and shows a receipt. Selecting a logging shortcut opens its draft directly. Only shipped activities appear in the picker.
- **Draft detail.** A bottle draft starts with time, amount consumed, and unit. Put milk type, amount offered, and notes under More details. Returning keeps the amount I entered. I can confirm without opening those fields.
- **Notifications.** Adding or first using a tracking type schedules zero alerts. A relevant in-app suggestion may offer one reminder. Only notify after the caregiver confirms its time and delivery.
- **Usability check.** Give a first-time caregiver three tasks with no navigation hints. Log an 80 mL bottle, find nursing in manual entry, then take over a shift with a running sleep timer. Pass when they save the bottle without browsing categories or opening More details, find nursing without coaching, and identify the timer on Timeline. Expect zero scheduled notifications.

### P0 · Daily care

| Track | What the caregiver can record |
| --- | --- |
| Bottle feed | Time, milk type if known (expressed milk, formula, or mixed), and amount consumed in mL or oz if known. An amount offered can be recorded separately. |
| Nursing | Start and end or elapsed duration, left or right side, and side switches when known. Start and finish a timer or enter a past session. |
| Sleep | Nap or overnight sleep, start and end, and elapsed duration. Keep a running timer visible during handoff. Record a missed start or wake time later. |
| Diaper change | Time and wet, dirty, both, or unspecified. Keep any caregiver observation as an optional note. |
| Care notes | Optional context on a confirmed entry, such as “stopped halfway through the bottle.” Keep the caregiver’s observation distinct from a recorded amount or event. |
| Care timers and reminders | Running or finished state, start or due time, purpose, and completion. Show who acted in shared care. A planned reminder stays separate from a completed care event. |

For a care entry, save the occurrence time separately from the time it was entered. Show caregiver attribution on shared entries. Keep unknown values blank, preserve original units, and let caregivers review, backfill, correct, and undo. Camera suggestions and running timers remain distinct from confirmed events.

### Candidate tracking categories beyond P0

These categories define potential records for later prioritization.

| Track | What the caregiver could record |
| --- | --- |
| Pumping | Session time and duration, side, and expressed volume per side or total. Keep expressed volume separate from what the baby drank. |
| Solids and allergens | Food, time, amount if known, and a caregiver-observed reaction. |
| Growth | Weight, length, and head circumference with measurement date and original units. |
| Health observations | Temperature with unit and measurement method, observed symptoms, and onset or observation time. Preserve uncertainty and the caregiver’s wording. |
| Medication and supplements | Name, amount, unit, and time actually given. Keep the record distinct from a planned reminder. |
| Appointments and immunizations | Visit or vaccine name, date, and scheduled or completed status. |
| Activities and milestones | Tummy time, bath, or a developmental milestone, with date or time, duration where relevant, and an optional note. |

## P0 · Bring history and take it with me

| As a caregiver, I want to… | Acceptance criteria |
| --- | --- |
| Bring another tracker’s history before setup or later. | Offer optional “Bring your history” on first open and “Import history” in History. Accept supported CSV mappings, pasted or spoken notes, and screenshot text. Review locally before writing. If a layout or local OCR is unsupported, offer another source or manual text. |
| Keep the right child, dates, and amounts when migrating. | Separate ready rows, exact duplicates, and rows needing review. Show source, occurrence time, amount, and unit. Ask about ambiguous date order, time zone, units, or mixed children. Let me correct, skip, or import just the clean rows. Never invent missing values. |
| Retry or undo a migration safely. | Cancel before confirmation and expect zero records. Import overlapping exports twice and expect one copy of each event. Undo the batch without removing unrelated entries or later edits. Historical events start no timers or reminders. Clear temporary audio and images on completion or cancellation. |
| Give someone a dated handoff or take a copy of my records. | Save a handoff snapshot with its author, time, latest confirmed care, active timer, shared activity, approved routine, and agreed reminders. Reopening the same note shows the same snapshot. Later edits leave that snapshot intact. Offer CSV export from History, with original times and units. Show the chosen destination. Exporting a snapshot grants no live access. |

## P0 · Opt in to caregiving guidance

- **User story.** As a caregiver, I can choose whether to receive caregiving recommendations or instructions. Before I see or hear the first one, I can read and explicitly acknowledge the applicable legal waiver. I can decline, skip, or close it and keep using tracking.
- **First use.** Keep guidance off by default for new and existing caregivers without a valid acknowledgment. Keep first launch and logging free of the waiver prompt. Offer the waiver from Settings or in response to a direct request for guidance. Show the applicable waiver in full before the caregiver acts. Require a separate affirmative acknowledgment with nothing preselected. Opening the app, asking a question, or dismissing the waiver leaves guidance off. After a decline or skip, leave the Settings control available and keep later requests neutral until the caregiver chooses to review the waiver again.
- **Coverage.** Gate Pip’s proactive care suggestions, answers that recommend a care action, and instructions for carrying it out. Apply the same requirement to text and spoken replies, cards and chips, tutorials in Chat or Guide, written and external tutorial fallbacks, and notification previews. Suppress previously generated guidance in the app while guidance is off, including cached items and results that arrive after it was turned off. For a mixed request, answer the factual portion and withhold the guidance portion.
- **Tracking remains available.** Keep logging, editing, history, factual recall from confirmed records, data-entry prompts, and timers usable. Let the caregiver create, receive, edit, and complete reminders or routines they explicitly set or approved. Repeating their agreed time or instructions is factual recall. A new care action or schedule proposed by Pip requires acknowledgment. Keep a reviewed local contact route to human help available offline, with any caregiving instructions behind the waiver.
- **Guest and offline use.** Allow review and acknowledgment without a profile, account, or network connection when the device has the applicable counsel-approved waiver. Save the acknowledged version and time in the current caregiver’s protected local scope before showing guidance. Keep a valid local acknowledgment across relaunches, including as a guest. Another caregiver or device starts with guidance off and can acknowledge independently. If the app cannot establish or display the applicable version, or the acknowledgment fails to save, keep guidance off and tracking usable.
- **Disable, re-enable, and updates.** In Settings, let the caregiver turn guidance off immediately. Require a fresh affirmative acknowledgment to re-enable it. When the app learns a new waiver version applies, stop guidance until the caregiver acknowledges that version. Relaunching, reconnecting, signing in, and changing household access never enable guidance by themselves.
- **Release gate.** Counsel owns waiver wording, applicability by jurisdiction and language, version and retention rules, and legal review. Release guidance only where counsel has approved the applicable waiver and acknowledgment flow.

### Guidance acceptance checks

| Test | Expected result |
| --- | --- |
| Start as a guest in airplane mode. Log an 80 mL feed, start a timer, and set a reminder with a chosen time. Ask when the last bottle was and what to do next. Decline, then retry in a separate run and skip or close the waiver. | Logging never opens the waiver. The factual answer links to the 80 mL record. The answer contains no care recommendation. The timer and reminder still work. After relaunch, visiting Chat, Timeline, and Guide shows no proactive advice or tutorial. A direct advice request leaves guidance off and offers a neutral way to review the waiver. |
| Open an upgraded app with saved care and no waiver acknowledgment. Ask for newborn care instructions by voice, then tap a direct tutorial link. Repeat with a cached recommendation, written tutorial fallback, or pending notification preview. | No spoken or written steps, tutorial playback or publisher link, cached advice, or advice preview appears. The caregiver can review the waiver. A reviewed human-help contact remains available offline for an urgent concern. |
| As a guest offline, open the applicable waiver from Settings. Check its contents and controls, then acknowledge it. Repeat the request and relaunch. Repeat with a failed acknowledgment save or missing waiver. | The full waiver appears with no acknowledgment preselected. Locally available reviewed guidance appears only after acknowledgment is saved. Opt-in survives relaunch. A failed save or missing waiver keeps guidance off. Each case keeps tracking usable without sign-in. |
| Turn guidance off during a reply, then reopen Chat and Guide. Try on a second caregiver’s device. Re-enable on the first device, then make a new version applicable and reconnect. | Guidance disappears from active surfaces. A late response stays hidden, and existing records and user-set reminders remain usable. The second caregiver starts with guidance off. Re-enabling and the version change each require an affirmative acknowledgment before guidance appears again. Reconnecting alone leaves guidance off. |

## P0 · Timers, reminders, and personal guidance

- Apply the [caregiving guidance opt-in](#p0--opt-in-to-caregiving-guidance) before presenting any recommendation or instructions in these stories.

| As a caregiver, I want to… | Acceptance criteria |
| --- | --- |
| Track a nap or nursing session across interruptions. | Show the timer kind and start time. Starting the same kind twice returns the running timer. Relaunch offline and resume from the saved start. A stop request with no active timer reports that state. Review and confirm the finish once. Ending it clears its related reminder. |
| Set a reminder without being interrupted unexpectedly. | Offer one next step with its reason. Ask before scheduling a notification or requesting notification permission. Honor quiet hours and system settings. When notifications are denied or revoked, retain the in-app reminder. Dismissal persists across visits. |
| Decide what happens to a tentative suggestion. | Accept to turn the same suggestion into one in-app reminder. Decline removes it. Save both decisions across relaunches. Require explicit consent before notification delivery. |
| Ask “Remind me later” and decide on the time. | Ask for the missing time. Show the reason, time, and delivery choice for confirmation. I can edit or cancel a saved reminder. Moving its time replaces the old alert. Canceling leaves the care history intact. |
| Act on a reminder when it arrives. | Show discreet lock-screen text. Open the current reminder, snooze it 15 minutes, or skip it. Snooze replaces the old due time. Skip closes the reminder without creating care. Opening a stale alert rechecks its status. |
| Have Pip remember what matters to our family. | Save a clearly requested private routine, show what changed, and offer Undo without a separate approval prompt. If the intent or scope is unclear, offer a draft or ask a focused question. Memory shows approved context and lets me edit, forget, or pause its use. Starter examples require approval. Editing or forgetting a routine changes future suggestions. Pausing memory leaves records and timers accessible. |
| Know why Pip suggests something now. | On return, surface one timely in-app action without a question from me. Name the confirmed event, approved routine, or active timer or reminder that made it relevant. Use only context available to this caregiver. Prefer an agreed reminder over a generic suggestion. Recompute after corrections or completion. I can turn off proactive suggestions. With no relevant context, keep capture available. If I ask what to do and context is missing, ask one focused question. A gap in tracking alone never prompts a care alert. |
| Get trustworthy postpartum guidance and reach human help. | Separate what was recorded from educational guidance. Use curated, professionally reviewed caregiving books for the baby’s age and care region. Show title, edition, and section. Confirm the care region before giving regional guidance. Ask for missing age or region before giving advice that depends on it. For an urgent concern, surface the reviewed local human-help route offline. When no local route is verified, avoid guessing a number. Keep diagnosis and dosing out of Pip’s replies. Treat detections and gaps in the log as insufficient evidence of hunger, illness, or distress. |

## P0 · Persistent personal agent

- These recommendation scenarios assume the caregiver has completed the [caregiving guidance opt-in](#p0--opt-in-to-caregiving-guidance).

| As a caregiver, I want to… | Acceptance criteria |
| --- | --- |
| Tell Pip a routine once and use it on later shifts. | “After Maya’s first overnight bottle, remind us to check supplies in 30 minutes” produces a routine preview with the trigger, delay, and who can use it. A clear private routine request saves with Undo and survives restart. Sharing requires an explicit choice. A one-off request creates only that reminder. Editing or forgetting the routine changes subsequent offers. |
| See what needs my attention when I take over. | On opening the app or when relevant confirmed activity changes while it is open, Pip evaluates authorized context and offers at most one current action without a prompt. An overdue agreed reminder takes precedence over a new routine offer. The card names the trigger and provides the relevant action and dismissal. Completing it on either device removes it when the other syncs. Unconfirmed suggestions generate no notification. |
| Get reminded when I need to do something. | Pip offers a reminder when an agreed task has a known due time or a trigger tied to a confirmed event. I can see what to do and why it is due. Once I confirm notification delivery, Pip alerts me when it is due even if the app is closed. I can complete, snooze, or dismiss it. If the task changes or is completed, Pip updates or clears the pending alert. |
| Trust what Pip tells me about my baby. | “When was her last bottle?” returns the latest confirmed, accessible bottle entry with its time and a link to the entry. Drafts and uncertain camera detections do not count. If shared data is stale, show when it last synced and describe the answer as the latest available record. If there is no record, say so. |
| Get a recommendation that fits our family tonight. | Use the baby’s confirmed records and age, the caregiver’s approved routines and preferences, and active timers or reminders. Explain the specific reason for the recommendation. Ask one focused question if a missing fact would change the action. For educational advice, show the reviewed source and distinguish it from the family’s own routine. |
| Correct Pip and see the correction take effect. | A confirmed edit or Undo updates later answers and replaces or withdraws dependent offers. If a correction changes a scheduled reminder, make the change visible and replace the previous alert when the caregiver confirms the revised time. Never recreate a dismissed action from the same unchanged trigger. |

### Acceptance scenarios

- **Overnight bottle.** Sam confirms Maya’s first overnight bottle at 2:10 a.m. Pip offers a 2:40 supplies reminder based on the family’s approved routine. Correct the feed to 2:20 before accepting. The offer becomes 2:50. An authorized incoming caregiver can complete the accepted reminder. A caregiver outside the routine’s sharing scope gets no routine-based offer.
- **Prioritize the handoff.** Open the app with an overdue agreed reminder and a new routine suggestion available. Pip surfaces the agreed item and explains who set it and when. Once the other caregiver completes it and the change syncs, Pip clears the item and reevaluates the next action.
- **Handle incomplete evidence.** Point the camera at an unused bottle, leave the draft unconfirmed, then ask when the last bottle happened. Pip uses the last confirmed entry or says none is available. It does not treat the draft or a gap in the log as evidence that Maya ate or needs to eat.

## P0 · Share the next shift

| As a caregiver, I want to… | Acceptance criteria |
| --- | --- |
| Choose who can see care and on which device. | Identify the invited person and sharing scope. A claimed invite leaves the device pending until approved. A declined, expired, or wrong-person invite grants no access. A used invite cannot enroll a second device. A retry of the same pending claim creates no second device. |
| See what my partner did without refreshing. | Approved devices automatically receive authorized entries, authors and edits, running timers, and reminder state. Keep private drafts local. Encrypt shared data end to end. Servers and staff have no care plaintext or decryption keys. |
| Trust the handoff when either phone loses its connection. | Show last sync and pending edits. Allow local logging and timer actions offline. On reconnect, reconcile retries, show conflicting edits that need review, and preserve authors. Two stops or reminder completions produce one shared outcome. |
| Remove a lost phone or recover onto a new phone. | Require approval by a trusted device or the approved user-held recovery method. Account sign-in alone grants no baby data. Revoking an offline phone blocks future updates after rekeying, including on reconnect. Explain that previously copied or exported data can remain. |

- **Two-phone check.** Enroll two devices. Start a timer on A and stop it on B. Repeat with B offline and both caregivers stopping the same timer. After reconnect, expect one attributed finish on both phones. Revoke B while offline, create new care on A, and verify B cannot decrypt it.

## P0 · Language, privacy, and accessible use

| As a caregiver, I want to… | Acceptance criteria |
| --- | --- |
| Speak in the language that comes naturally. | Aim to support every language. Verify on-device speech support by language and device. Detect supported language switches. Offer typing or manual entry when recognition is unavailable. Set speech language, interface language, units, care region, and current help region independently. |
| Travel without changing what a record means. | Parse local decimals, dates, and units. Changing locale, display units, or time zone preserves the original quantity, the original unit, and the event instant. Test reminders across a daylight-saving transition and a caregiver traveling to another zone. Each reminder fires at most once under its saved time-zone rule. |
| Log one-handed with large text, a screen reader, or reduced motion. | Keep controls at least 48 × 48 pt on iOS or CSS px in the browser. Limit each screen to three editable inputs or questions. At large text sizes and in right-to-left layouts, keep Save, Stop, and fallback controls reachable. Announce recording, failure, and success with a label. Verify focus order, keyboard access, light and dark contrast, and Reduce Motion. |
| Get a useful response while care is happening. | At p95, acknowledge the interaction within 100 ms. From end of speech or text submission, target 500 ms for an actionable local result and two seconds for a first useful assisted response on the reference connection. If processing stalls, offer cancel, retry, or manual entry. |
| Keep sensitive material on the device. | Process care, transcripts, attachments, imports, and direct memory edits locally. Cloud-generated memories require the separately reviewed processing boundary in the data sync spec. Keep raw audio session-only. Check that remote AI, diagnostics, analytics, crash reports, and plaintext backups receive no private content. Retain core logging, timer control, and reviewed help offline. |

## P1 · Optional baby details

- **User story.** I can fill in my baby’s profile a little at a time. Ask for the missing name or birth date in Chat. “Later” lasts one launch. Weight stays optional and editable. [Profile interaction](../design/specs.md#p1--everyday-use)

## Native sample care and reset

- On iOS, show the sample preview while the device has no saved Timeline records, handoffs, reminders, or running timer.
- Offer Reset to sample data under Settings → Developer in Debug builds.
- Confirm before replacing local care, chat, timers, reminders, and handoffs.
- Preserve existing profile, photos, routines, preferences, and account. Fill missing profile, routine, and bottle template data with sample values.
- After a confirmed reset, use the saved care, reminders, handoffs, and chat in Chat, Timeline, and Guide. Give them the same details and actions as other saved records. [Preview and reset design](../design/specs.md#timeline-and-handoffs)

## P1 · Newborn care tutorials

- **User story.** I can ask Pip “Show me how to change a newborn’s diaper” or “How do I burp my baby?” and follow a demonstration during care.
- Apply the [caregiving guidance opt-in](#p0--opt-in-to-caregiving-guidance) before showing a tutorial, its source link, or its written fallback.
- Treat a how-to question as a request to learn. Answer it without opening a logging draft or recording a care event.
- Choose a professionally reviewed tutorial from a credible publisher, such as a children’s hospital or public health service. Match the task and the baby’s age. Prefer the caregiver’s language or reviewed captions when available. Label the language if a match is unavailable.
- Show the tutorial title, publisher, and a direct link to the publisher’s tutorial. Let the parent play the video in the app when available. If embedding is unavailable, open the original video at its source. If the video is missing or fails to play, show reviewed written steps or link directly to the publisher’s written guide.
- **Acceptance check.** Ask the diaper question by voice and the burping question by text. With a matching reviewed video, expect the right demonstration, language label, publisher, and working source link. Repeat with embedding disabled, then with the video unavailable. Expect the source video in the first case and a reviewed written fallback in the second. All three paths leave History unchanged.

## P1 · Local newborn paperwork

- **User story.** As an expectant parent, I want Pip to remember my due date and offer a local first-30-days checklist before birth, so I can prepare without having to ask.
- **First acceptance criterion — verify every paperwork claim.** Cite the current responsible authority for the confirmed jurisdiction or the applicable plan document, with its last-reviewed date. Before stating eligibility or a deadline, verify the qualifying facts, triggering event, and time window against that source. If any part is missing, stale, or conflicting, mark the item conditional, name what needs checking, and link to the authority or plan administrator. Never invent a requirement, eligibility decision, or date.
- When the saved due date approaches, offer the checklist as one dismissible in-app suggestion. Explain why it appeared. Confirm the country and relevant state, province, or city independently of the app language.
- Order tasks by urgency, including opportunities during the birth stay. Show the steps, required documents, and verified time window for each task.
- Use the first 30 days as a planning horizon. Each task keeps its own verified rules.
- In mainland China, for example, use the relevant local authority’s requirements for registering a birth in the household register (出生登记／上户口). Keep progress in the app and direct parents to official channels to apply.
- Offer checklist-only use or opt-in deadline tracking. Parents can mark tasks done or skip them in either mode. Calculate birth-based deadlines only after the parent confirms the actual birth date and the applicable rule. A due date never starts that clock.
- A corrected birth date or plan updates affected deadlines. Reschedule any agreed reminders once and remove stale ones. Checklist delivery and tracking alone never authorize notifications. Ask before scheduling a reminder.

### Synthetic acceptance check

- Save a December 16 due date, Washington state, and job-based coverage for a fictional family. On a pre-birth visit without a paperwork question, expect one in-app offer. The checklist covers the birth-hospital opportunity for Social Security’s Enumeration at Birth, the family’s plan enrollment window, and Washington Paid Family & Medical Leave if eligible. Each item cites its source and review date.
- Keep the family’s leave-program eligibility unknown. Expect a conditional eligibility check and no calculated leave deadline. Replace the plan source with an expired edition and expect a request to verify the current window before calculating an enrollment date. Select checklist only and confirm zero tracked deadlines and zero notifications.
- In a separate tracking run, use a synthetic plan rule of 30 calendar days after birth. Expect no birth-based deadline from December 16 alone. Confirm a December 12 birth and expect January 11 for that plan item. Explicitly enable one reminder, correct the birth to December 13, and expect January 12 with one rescheduled reminder. Other tasks retain their own verified rules.

## P2 · Postpartum care for the recovering parent

- Apply the [caregiving guidance opt-in](#p0--opt-in-to-caregiving-guidance) before offering postpartum recommendations or instructions.

| As a recovering parent, I want to… | Acceptance criteria |
| --- | --- |
| Keep track of how I’m doing and what I need. | I can opt into private check-ins for recovery, mood, rest, and practical support. I can skip a check-in, correct or delete a note, and pause check-ins. Pip remembers the preferences I approve across visits. |
| Keep up with my own care plan while caring for the baby. | I can save follow-up appointments, questions for my care team, and reminders I choose. Pip can surface one timely next step and explain what prompted it. I confirm before it schedules a notification. |
| Know where to turn when I need help. | Pip cites reviewed postpartum resources appropriate to my recovery stage and region. For an urgent concern, it surfaces the applicable human-help route. Pip does not diagnose symptoms or change my clinician’s plan. |
| Ask for help without sharing my private notes. | Postpartum records stay on-device and outside the shared baby timeline by default. I can explicitly share a practical request, such as asking my partner to take the next shift so I can rest. The recipient sees the request alone. |

## P2 · Baby album and photo memories

- **User story.** As a parent, I can turn baby photos into a private album and editable memories.
- Offer optional baby photos for the profile. Store those photos on the device. [Profile presentation](../design/specs.md#p2--presentation-and-prototyping)
- **Acceptance criteria.** With permission, scan accessible photos on-device and use object detection to suggest baby photos. Group them by time and match existing geotags to familiar places I select. Photos without geotags remain eligible.
- I can review and correct matches before creating anything. Use only confirmed groups, preserve the originals, and keep the album private by default.

## P2 · Native voice shortcuts

- **User story.** With my hands full, I can use a supported iPhone shortcut to draft a bottle or diaper entry or start or stop a timer. Use the same review, confirmation, and retry rules as in the app.
- Require local device authentication before accessing records. For a missing unit, ambiguous child, or already-running timer, resolve the detail or report the existing state. Repeating an invocation creates no duplicate.
- Verify locked, unlocked, app-quit, and unsupported-language cases on hardware. Keep identifying details out of assistant suggestions and spoken replies. Where private on-device processing is unverified, expose only a generic shortcut to open agentbaby.
