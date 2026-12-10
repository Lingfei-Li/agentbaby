# agentbaby product vision

A first-time parent taking over the night shift should be able to let their partner sleep. agentbaby should tell them what the last caregiver confirmed, which timer is running, and whether there is a check-in they agreed to. Start with families who share bottle feeds.

## How Pip works

Pip is the family's persistent personal agent. A parent can show Pip a bottle, tell it what happened, or type a question in the same conversation. Across visits, Pip remembers this baby's confirmed records, the parents' goals and approved routines, and any active timers or check-ins. When a caregiver corrects an entry or finishes a timer, Pip uses the updated state the next time someone asks what to do.

Pip looks for one action that connects the baby's current record to something the parents asked for. Maya's parents have asked to check their bottle supplies 30 minutes after her first overnight feed. When Sam confirms that feed at 2:10 a.m., Pip asks, “You usually check supplies half an hour after this feed. Set a check-in for 2:40?” If Sam accepts, the parent taking over can see and complete it.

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

## P2 · Baby album and photo memories

With permission, Pip scans the photo library on-device, finds baby-related photos, and groups them by time and familiar places. Parents review the groups before Pip creates an album and turns them into editable memories.

## Success measure

In the four-week pilot, look for at least 10 of 24 families to use agentbaby for a handoff on two separate days in week two. Count a handoff when the incoming caregiver uses the other person's confirmed entry, shared timer, or check-in to take over care. Ask families to report those days without collecting the contents of their care records. [Go-to-market plan](../../docs/gtm-proposal.md)
