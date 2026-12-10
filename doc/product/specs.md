# Product vision and specs

## Product vision

A first-time parent taking over the night shift should be able to let their partner sleep. agentbaby should tell them what the last caregiver confirmed, which timer is running, and whether there is a check-in they agreed to. Start with families who share bottle feeds.

Pip is the family's persistent personal agent. A parent can show Pip a bottle, tell it what happened, or type a question in the same conversation. Across visits, Pip remembers this baby's confirmed records, the parents' goals and approved routines, and any active timers or check-ins. When a caregiver corrects an entry or finishes a timer, Pip uses the updated state the next time someone asks what to do.

## Product priorities

1. **Make recording a feed easy with one hand.** Open to the camera. Spotting a bottle gives Pip a reason to offer a draft. The parent supplies or corrects the amount and confirms that a feed happened. In a dark room they can speak, and beside a sleeping baby they can type. All three paths allow review and Undo.
2. **Make the handoff dependable.** Invited caregivers should see the same confirmed feed, its author, and any shared timer or check-in. Either caregiver can finish a timer once. Show when changes are waiting to sync. Keep care data on-device by default and encrypt it end to end when shared.
3. **Offer one practical next step.** If the parent has chosen a routine, Pip can offer a check-in and explain which routine prompted it. The parent can accept or dismiss it. A notification requires confirmation. A gap in the log says nothing about the baby's health.

## Supplementary product principles

- **Start without an account.** Parents can log care and get guidance from first open. Ask them to sign in only when they choose a feature that requires identity, such as live caregiver sharing.
- **Speak any language.** Pip detects and adapts to the language the parent speaks, including when they switch languages. Support every language as the product goal, verify which languages work on-device, and offer text or manual entry where speech support is unavailable.
- **Ground guidance in professional caregiving books.** Build Pip’s care knowledge from curated, professionally reviewed books. Use recommendations appropriate to the baby’s age and care region, and make the title, edition, and relevant section available to parents.

## Near-term focus

Prove one overnight handoff on two phones before expanding camera recognition to more items. One caregiver confirms a bottle feed and chooses a check-in. The next caregiver sees both and can complete the check-in, even if a connection drops and retries. The browser prototype simulates shared care. Encrypted cross-device sync and native notification delivery still need device verification.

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

[Go-to-market plan](gtm-proposal.md)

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
