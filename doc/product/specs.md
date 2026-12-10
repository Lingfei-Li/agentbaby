# Product specs

- [Product vision and priorities](first-principles.md#product-vision)

## Care and handoff

| User story | Acceptance criteria |
| --- | --- |
| As a parent holding my baby, I can log a feed with one hand. | Open to the camera. A bottle detection offers a draft. I can also speak or type. With any input, I can review and correct the amount, confirm the feed, then undo it. |
| As the caregiver taking over, I can see what my partner recorded and finish what they started. | Invited caregivers see the same confirmed feed, author, active timer, and check-in. The shared view shows pending edits and last sync. After reconnect or a retry, stopping a timer or completing a check-in produces one result. Care stays on-device by default. Shared entries are end-to-end encrypted. |
| As a parent returning to Pip, I can see one useful next step and why it fits our routine. | Use this baby’s confirmed records, our stated goals and approved routines, and active timers or check-ins. Update the suggestion after a correction, timer stop, or completed check-in. I can accept or dismiss it. Only an agreed check-in can notify. A missing log alone never triggers a health judgment or alert. |

- **Personalization check.** Maya’s parents want to check bottle supplies half an hour after her first overnight feed. When Sam confirms that feed at 2:10 a.m., Pip asks, “I just had my first overnight bottle. You wanted to check supplies half an hour later. Set a check-in for 2:40?” If Sam accepts, the caregiver taking over can complete it.

## Access and guidance

| User story | Acceptance criteria |
| --- | --- |
| As a new parent, I can start without an account. | Logging and guidance work from first open. Sign-in appears only when I choose a feature that needs identity, such as caregiver sharing. |
| As a multilingual caregiver, I can speak in whichever language comes naturally. | Aim to support every spoken language. Verify which work on-device. Pip detects supported languages and adapts when I switch. I can type or use manual entry where speech is unavailable. |
| As a parent asking for care guidance, I can check where the advice comes from. | Use curated, professionally reviewed caregiving books suited to my baby’s age and care region. Show the title, edition, and relevant section. |

## P1 · Local newborn paperwork

- **User story.** As an expectant parent, I want Pip to remember my due date and offer a local first-30-days checklist before birth, so I can prepare without having to ask.
- When the saved due date approaches, offer the checklist as one dismissible in-app suggestion. Explain why it appeared. Confirm the country and relevant state, province, or city independently of the app language.
- Order tasks by urgency, including opportunities during the birth stay. Show steps, documents, and any verified time window. Link each rule to the responsible authority or the parent’s current plan documents and show the last-reviewed date.
- Check jurisdiction, program eligibility, and plan terms separately. Mark unresolved items as conditional and give the parent a way to verify them. The first 30 days are a planning horizon. Each task has its own rules.
- In mainland China, for example, use the relevant local authority’s requirements for registering a birth in the household register (出生登记／上户口). Keep progress in the app and direct parents to official channels to apply.
- Offer checklist-only use or opt-in deadline tracking. Parents can mark tasks done or skip them in either mode. Calculate birth-based deadlines only after the parent confirms the actual birth date and the applicable rule. A due date never starts that clock.
- A corrected birth date or plan updates affected deadlines. Reschedule any agreed reminders once and remove stale ones. Checklist delivery and tracking alone never authorize notifications. Ask before scheduling a reminder.

### Synthetic acceptance check

- Save a December 16 due date, Washington state, and job-based coverage for a fictional family. On a pre-birth visit without a paperwork question, expect one in-app offer. The checklist covers the birth-hospital opportunity for Social Security’s Enumeration at Birth, the family’s plan enrollment window, and Washington Paid Family & Medical Leave if eligible. Each item cites its source and review date.
- Leave leave-program eligibility unknown. Expect a conditional eligibility check. Select checklist only and confirm zero tracked deadlines and zero notifications.
- In a separate tracking run, use a synthetic plan rule of 30 calendar days after birth. Expect no birth-based deadline from December 16 alone. Confirm a December 12 birth and expect January 11 for that plan item. Explicitly enable one reminder, correct the birth to December 13, and expect January 12 with one rescheduled reminder. Other tasks retain their own verified rules.

## P2 · Baby album and photo memories

- **User story.** As a parent, I can turn baby photos into a private album and editable memories.
- **Acceptance criteria.** With permission, scan accessible photos on-device and use object detection to suggest baby photos. Group them by time and match existing geotags to familiar places I select. Photos without geotags remain eligible.
- I can review and correct matches before creating anything. Use only confirmed groups, preserve the originals, and keep the album private by default.

## First pilot

- Recruit 24 first-time US families who share bottle feeds through postpartum doulas and parent groups for a free four-week pilot.
- Before expanding camera labels, demonstrate an overnight handoff on two phones. One parent confirms a bottle feed and schedules a check-in. Their partner sees the feed and completes the check-in.
- The browser simulates shared care. Verify encrypted sync, offline retries, and native notification delivery on two phones before the pilot.
- Count a handoff when the incoming caregiver uses their partner’s confirmed entry, shared timer, or check-in to take over. Ask which days this happened without collecting care details.
- Expand if at least 10 families use handoff on two separate days in week two. Recruit through the channel with the most repeat users.
