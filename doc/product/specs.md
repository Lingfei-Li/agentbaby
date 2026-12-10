# Product specs

## How Pip chooses the next step

- Remember the baby’s confirmed care records, the caregivers’ stated goals and approved routines, and active timers and check-ins.
- Use the current record and the family’s choices to offer one action with a reason. Let the caregiver dismiss it.
- Recompute the suggestion after a correction, a stopped timer, or a completed check-in.
- Maya’s parents want to check bottle supplies 30 minutes after her first overnight feed. Sam confirms that feed at 2:10 a.m.
- Pip asks, “I just had my first overnight bottle. You wanted to check supplies half an hour later. Set a check-in for 2:40?”
- Schedule the notification only if Sam agrees. The caregiver taking over can see and complete the check-in.
- A missing entry alone must never trigger a health judgment or alert.

## First pilot

- Recruit 24 first-time US families who share bottle feeds.
- Run a free four-week pilot through postpartum doulas and parent groups.
- Demo one overnight handoff on two phones.
- One parent points the camera at a bottle, reviews the amount, confirms the feed, and schedules a check-in.
- Their partner sees the entry, author, timer, and check-in.
- Count a handoff when the incoming caregiver uses the other caregiver’s confirmed entry, shared timer, or check-in to take over.
- Ask families which days they used handoff. Keep care details private.
- Expand if 10 families use handoff on two separate days in week two.
- Recruit through the channel with the most repeat users.

## Product scope

- P0: Verify a shared handoff before adding more camera labels.
- P0: Reconcile offline edits. Finish each shared timer or check-in once.
- Let caregivers review, correct, confirm, and undo care logged by camera, voice, or text.
- Show the author, pending edits, and last sync in the shared view.
- Keep care on-device by default. End-to-end encrypt entries shared with invited caregivers.
- Detect the caregiver’s spoken language and adapt when it changes. Verify supported speech languages on-device.
- The browser simulates shared care. Verify encrypted sync and native notifications on two phones before the pilot.
- Show the title, edition, and section for reviewed care guidance.

## P2 · Baby album and photo memories

- Ask permission to scan accessible photos on-device and suggest baby-related images using object detection.
- Group images by time. Match existing geotags to familiar places the parent chooses.
- Include photos without location data.
- Let parents review and correct matches before creating an album and editable memories from confirmed groups.
- Preserve the original photos and keep the album private by default.
