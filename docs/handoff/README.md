# agentbaby engineering handoff

[Design principles](../design-principles.md)

Start with one complete interaction. Launch into the camera, trigger a bottle detection, accept Pip’s offer, enter 80 mL, and save. Before Save there is a message and a draft. After Save there is one confirmed feed in Timeline and History. The screens below capture this flow with synthetic data from the first-person Pip prototype.

| Detection on Today | Editable feed draft | Scheduled and confirmed care | Expanded notification stack |
| --- | --- | --- | --- |
| ![Pip offers to log a bottle alongside the baby details reminder](screens/capture.png) | ![A bottle draft with an editable amount and Save feed button](screens/review.png) | ![Timeline shows an upcoming check-in and a confirmed 80 mL feed](screens/timeline.png) | ![Two individually selectable notifications on the simulated lock screen](screens/push.png) |

## Run the reference

From the repository root, run the following command and open the capture and push pages in the same browser profile. Both pages share the conversation journal on the same origin. The right sidebar and preview-device selector are test controls.

```sh
python3 -m http.server 8000 --bind 127.0.0.1 --directory docs
```

[Capture on localhost](http://localhost:8000/superpowers/specs/agentbaby-prototype.html) · [Lock screen on localhost](http://localhost:8000/superpowers/specs/push-notifications.html) · [Hosted prototype](https://agentbaby-care-studio.normalislet64.chatgpt.site)

## Interaction contract

Pip speaks as the baby. Use “I”, “me” and “my” in character messages. Ask the caregiver to confirm observations. For an explicitly scheduled feed, use the chosen interval (“I’ll remind you to feed me in 35 minutes”). Keep clinical guidance factual and lock-screen messages discreet. Never attribute hunger, pain or other feelings to the baby from a detection or a gap in tracking.

| Surface | Build and acceptance criteria |
| --- | --- |
| Capture and profile | Launch into capture. Request foreground camera access and keep manual input available when denied. If birth date or current weight is missing, Pip asks for just the missing fields. The reminder survives new messages. Later defers it for this launch. A partial save prompts for the remaining field on the next launch. |
| Detection | Say what Pip saw and offer a choice. Stack distinct observations in arrival order, once per item type per capture session. Replaying the manual trigger can resurface the offer. Decline leaves care records untouched. Accept opens an editable draft over the camera. |
| Shared composer | Keep +, editable text, microphone and upward Send arrow in one bar. Put file/photo selection under +. Microphone starts explicit foreground capture and shows a live volume trace and Stop inline. If local speech processing is unavailable, keep typing available. New messages and draft review stay in the camera view. |
| Conversation | Append caregiver messages, Pip’s replies and delivered notifications. An in-app care-check-in preview appends one actionable message per trigger. Reopening a delivered push returns to its existing message. Keep earlier messages across refresh and tray clearing. |
| Timeline and History | Timeline shows scheduled check-ins with time remaining, then confirmed care with occurrence times. Use a caregiver-approved schedule for upcoming care. History provides the editable care ledger. Saving or undoing a record updates both views. |
| Memory | Show routines in a scrollable overlay with the shared composer. Distinguish starter examples from caregiver-approved memories. Support review and removal. |
| Reminders | Explain why a check-in is due. Support action, snooze and skip. Confirm scheduling and respect quiet hours. Keep lock-screen copy discreet. Use a stable delivery identity so repeat opens do not duplicate conversation entries. |

For implementation, keep the message identifier, draft identifier, confirmed care identifier and reminder occurrence distinct. A bottle observation, its follow-up message and a confirmed feed have different lifecycles. Use the same confirmed care identifier for History edits, Timeline updates and Undo. Keep the original occurrence time separate from message delivery time.

## Visual and accessibility details

Use leaf green `#D8E9B7` for accents, deep pine `#17382C` for primary actions, warm paper `#FBFBF5` for light surfaces and `#18241E` for night surfaces. Keep Today, Timeline, History and Memory in a liquid-glass tab bar with fixed-size icons and visible text. Verify labels at large text sizes, with reduced transparency, and in the narrow and unfolded presets. The prototype device names describe simulated viewports.

**Pip artwork.** The supplied character is a cream sprout wearing a forest-green hat and wrap, with a leaf above the brim. The master is named `Chibi Sprout in Forest Green.png`. Asset delivery is pending. The screenshots show the earlier CSS character. Use the original master for the production avatar, preserve its proportions, and check that the face, hat and leaf read at header size. In a labeled Pip message, treat the adjacent illustration as decorative for VoiceOver. Keep the microphone’s recording indicator distinct from the avatar.

Each interactive target is at least 48 × 48 pt. Limit a step to three editable fields or questions. Preserve draft values when moving through optional details. For performance, measure interaction acknowledgement at p95 within 100 ms, actionable local response within 500 ms and first useful assisted response within two seconds. [Full interaction rules](../superpowers/specs/2026-12-09-agentbaby-design.html#core-interaction-rules)

## Build and verify

1. **Capture through confirmed care.** Implement the shared camera shell, composer, profile reminder, observation deduplication, editable drafts and durable local records. Try a bottle and diaper in one turn. Interrupt with “Actually, 80 mL.” Resolve a shared time ambiguity once. Verify zero writes before confirmation, exactly two after retry, and zero after group Undo.
2. **Conversation, reminders and retrieval.** Add the append-only journal, Timeline, History, Memory and lock-screen routing. Schedule a feeding in 35 minutes. Trigger sleep, bottle, then sleep previews. Open a push twice, clear the tray and relaunch. Verify every distinct message is retained once, the planned feed remains upcoming, and detection alone adds zero confirmed care events.
3. **Native and shared-care checks.** Exercise denied and revoked camera/mic permissions, backgrounding, offline relaunch, local transcription, real notification delivery and accessibility on devices. Start a shared timer on one invited device, stop it on another, reconnect after an offline edit, and verify one outcome with caregiver attribution. Verify device revocation and end-to-end encryption before release. Measure latency on the target devices.
4. **Import and guidance.** Import a tracker export or screenshot, review ambiguous rows, confirm, retry and undo. Import must preserve units and occurrence times without scheduling notifications. Validate region-specific educational content and escalation routes with the appropriate reviewers.

The browser demonstrates interaction and local persistence. Its lock screen and shared caregivers are simulations. The bundled classifier uses generic ImageNet classes, with infant-care accuracy still to be validated. The draft architecture needs reconciliation with the product requirement for on-device processing and encrypted caregiver sharing before implementing server data paths.

[Product design](../superpowers/specs/2026-12-09-agentbaby-design.html) · [Repository implementation rules](../../AGENTS.md) · [Architecture RFC](../superpowers/specs/2026-12-09-agentbaby-architecture-rfc.html) · [Backend execution plan](../superpowers/specs/2026-12-09-agentbaby-aws-backend-execution-plan.html) · [Model source and limitations](../superpowers/specs/vision/SOURCES.md)
