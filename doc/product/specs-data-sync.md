# Data management and cloud sync

- **As a parent, I can record care even when my phone is offline.** The app saves my change on this device first. When connected, it automatically sends eligible changes and receives updates from my other devices and the caregivers I have authorized.
- **As a caregiver taking over, I can see the latest shared care for this baby.** Records, edits, running timers and reminder completions arrive without refreshing. Only items within my access appear. The app tells me when my copy may be behind.
- **As a parent returning to Pip, I can use memories already downloaded.** Only the cloud generates new agent memories. Without a connection, generation pauses; logging, timers, history, direct edits, and use of current locally available information continue. [Offline principle](first-principles.md) · [Memory evaluation](eval-memory-creation.md)

## What happens to each kind of data

| Data or action | On the originating device | Across devices |
| --- | --- | --- |
| Submitted chat, confirmed care, direct notes, preferences, timers, reminders, edits, Undo and deletion | Commit the user’s action to protected local storage before reporting success, online or offline. A failed local save leaves recovery available. | Once sync is enabled, queue the change with its stable identity, author, baby, audience and revision in the same local commit. Automatically upload as changes occur. A private chat stays in its private scope. |
| Explicit request such as “Remember that I prefer a quiet handoff” | Save the parent’s own words as private input immediately, show what was saved and offer Undo. A direct note or correction works offline. | Generating a new interpretation, summary, or inferred memory from those words is a cloud operation. Pending inputs never appear as completed generated memories. Saving a note alone grants neither household sharing nor notification permission. |
| New or revised cloud-generated memory | Receive the authorized result, check its sources and current revisions, and persist it locally before presenting it as available. Show what supports it. | The cloud publishes the result back to the eligible devices in its authorized scope. Processing can finish after the original edit has synced. Derived output preserves the source restrictions; it cannot turn a private observation into a household fact. |
| Drafts, unsent text and raw audio | Keep drafts local and raw microphone audio session-only. | These are ineligible for upload. Follow the current privacy rules for attachments, imports, and private transcripts; connection alone grants no processing access. |

## What the parent sees

| Situation | Required behavior |
| --- | --- |
| First use without an account | Start and keep using the app locally. Show cloud sync as off. No upload or cloud memory generation occurs. Enabling sync requires explicit choice and an authorized device. Explain what leaves the device and who can use it. Preserve local IDs and history during enrollment. Household invitations are separate. |
| Connected, sync enabled | After every eligible local save, send queued changes and receive remote changes automatically. Commit received records locally. Peers viewing the same baby see permitted changes while the app is active. Catch up on foreground if the OS suspended delivery. |
| Offline | Show “Saved on this device,” the number of pending changes, and last successful sync or “Never synced.” In Memory show “New memories paused while offline.” Keep downloaded, still-valid memories usable. A deleted source, local correction, forgotten memory or paused personalization takes effect locally at once. |
| Reconnecting | Resume both sending and receiving automatically from the last acknowledged progress. Keep capture available. Clear a pending change only when the service acknowledges it. Advance the download position only after the change is safely stored locally. |
| Data synced, memory still processing | Show “Care is synced. New memories are processing.” On a processing failure, show that new memories are delayed and retry eligible work safely. Keep existing valid memories available. Never suggest the user re-enter a saved event. |
| Ready | Present a generated memory only after it arrives and passes checks for this baby, audience, source versions and caregiver edits. A later result based on corrected or forgotten information cannot overwrite a correction or bring a forgotten memory back. |

## Shared handoff and conflict rules

- Preserve occurrence time, original unit, author and edit history. Use change revisions to reconcile delivery order; phone clocks and the time a packet arrived do not establish which edit supersedes another. Display care in occurrence order even when an earlier feed arrives late.
- Use one stable operation ID per change. A repeated upload, download, timer stop, or reminder completion produces one logical result. Preserve independent edits. If two caregivers change the same field from the same version, retain both values and authors for review.
- Restrict every upload, download, generated memory and source reference to the current caregiver, approved device, baby and sharing scope. On reconnect check access before applying queued transfers. Explain a blocked shared edit and preserve the author’s permitted local work without publishing it.
- **Proposed handoff target:** on two online foreground phones with current grants and a healthy reference connection, at least 95% of shared changes appear within five seconds of successful local save. Measure create, edit and completion separately. Track generation time separately; an unfinished summary must never delay delivery of care.

## Cloud generation and privacy decision

- The earlier engineering plan puts memory generation on approved devices and gives the cloud ciphertext only. The product requirement now puts **all new agent-memory generation in the cloud**. Other on-device intelligence, local lookup and retrieval stay available offline. Cloud storage alone does not implement generation. [Current engineering plan](../engineering/specs-memory.md) · [Sharing requirements](specs.md#p0--share-the-next-shift)
- **Open before release:** identify which component, if any, may decrypt each input and output; who holds the keys; what a processing provider or operator can read; how authorization, retention, deletion and revocation work; and exactly what the caregiver consents to. Validate claims for both processing and storage. Device-to-device sharing still requires end-to-end encryption.
- Until that boundary is resolved and tested, use synthetic data to test generation. Do not send readable family data to an inference service or claim that existing encrypted sync supports private cloud inference. Continue local use and authorized encrypted relay independently.

## Acceptance checks

| Test | What to do | Pass condition |
| --- | --- | --- |
| First open in airplane mode | Without signing in, record an 80 mL feed, start a timer, save a private note, and restart. | All three survive locally. No network request or generated memory. The parent can edit or Undo. Enrolling later preserves the original IDs and never shares the private note with another caregiver by default. |
| Save before upload | With sync enabled, disconnect before saving, then kill the app after local success but before upload. Separately simulate a local write failure. | After restart the successful record and pending change both exist. The failed save shows no success and produces no outbound change. |
| Two-way reconnect | While A is offline, A logs an earlier feed and B changes an existing diaper entry for the same baby. Restore A’s connection without refreshing either phone. Drop an acknowledgement and redeliver a page. | Both devices converge to one copy of each authorized revision, displayed by occurrence time. Units, author and edits survive. A retries safely and the pending count reaches zero. |
| Online handoff | On two authorized phones run at least 100 changes per type on a named connection. Log on A, edit on B, and finish a shared timer or reminder on either. | Measure local-save-to-visible p50 and p95. Meet the proposed foreground target in both directions. No manual refresh or duplicate completion. After backgrounding one phone, it catches up on return. |
| Conflicting and reordered edits | A and B change the same bottle amount offline. Deliver a later revision before its predecessor. Also retry two stops for one timer. | Neither value disappears silently. Both phones converge after the caregiver resolves the amount. One timer finish remains. A replay cannot restore an obsolete revision. |
| Generation delay and restart | Begin with one downloaded memory. Go offline, log care, and return to Memory. Reconnect, acknowledge the care upload, and hold the generation result. Restart; release the result, then deliver it twice. | Offline Memory reports the pause and shows the prior valid memory. During processing the care entry is already visible to the authorized partner. The new memory appears once after receipt on each eligible device. A generation failure leaves care and sync intact. |
| Correct or forget before delivery | Generate from a 2:10 feed, correct it to 2:20 before the result arrives, then deliver the old result. In another run forget the memory while offline. | Suppress the stale result, request generation from current authorized inputs when connected, and keep a forgotten memory suppressed after retry. No alert is scheduled by generation. |
| Revocation and household isolation | Grant Jo access to Maya’s care records only. Keep Sam’s note private and use another baby’s records as controls. Revoke Jo while Jo is offline, edit Maya’s record, then reconnect Jo with a queued edit. | Jo never receives private or other-baby data, including through generated wording. Old permission cannot publish the queued edit or decrypt future updates. Previously downloaded copies may remain. |
| Processing boundary | Use synthetic markers in sensitive fields and inspect connected/offline network traffic, generation access, telemetry, backups and recipient permissions. | Only explicitly authorized inputs reach the approved processing boundary. Private data and keys stay out of logs and plaintext backups. Before that boundary is approved, real-family cloud generation remains unavailable. |

- These are product acceptance checks and a proposed latency target. Record implementation status, device results, measured sync and generation delays, and privacy review separately. [Engineering sync and release checks](../engineering/specs-overview.md)
