# Pip memory implementation plan

- **Status:** Proposed iOS and backend design. The current iOS prototype saves care and chat in a protected local file. Cloud memory sync and the APIs below are planned. [Current care store](../../app/AgentBaby/Care.swift) · [Deployed HTTP API](openapi.yaml)
- Start on-device without an account. Offer a one-way opt-in to end-to-end encrypted cloud sync. Keep the same records, IDs, history, and app screens when sync is enabled.
- The updated product requirement places new memory generation in the cloud. Earlier on-device derivation examples below describe the original plan. Direct edits and existing recall stay available offline. Real-family processing awaits privacy approval. [Cloud generation and push delivery](specs-push-sync.md)

## What to store

| Kind | Records and sources | Rules |
| --- | --- | --- |
| Episodic memory | Full user-visible conversation by caregiver and thread. Stable thread, turn and message IDs, role, content, order, time, revision, status, optional child and source references. | Save submitted messages immediately, including unanswered ones. Save each completed Pip reply once. Keep any visible interrupted fragment marked incomplete. Keep delivered reminders identifiable. Exclude raw audio, unsent text and internal model output. |
| Confirmed care history | Event ID, child, author, effective time and zone, original value/unit, revision, change operation. | Only confirmation writes a care fact. A conversation about a bottle can link to its eventual event. The timeline is authoritative for amounts and times. |
| Derived memory | Typed observations and summaries with scope, time window, rule version and source IDs/revisions. Examples: latest confirmed bottle, total logged volume over 24 hours, conversation recap. | Generate automatically from eligible sources. Show what supports each claim. Report missing amounts. A pattern becomes a saved routine only after caregiver approval. |
| Caregiver-managed memory | Approved preferences, routines, notes and overrides. Store a stable ID, author, scope, typed value, revision, approval and optional expiry. | Caregivers can add, edit, forget or pause use. Regeneration preserves their choices. Correct historical care values through the source event. |
| Active turn state | Private recovery checkpoint with turn ID/version, proposed actions, unresolved fields and expiry. | Keep on the originating device. On interruption, discard late output. Expire abandoned clarifications after 15 minutes. A checkpoint cannot create a care record. |

## One storage contract

| Proposed Swift interface | Guarantee for both adapters |
| --- | --- |
| `MemoryStore.apply(_ batch: MemoryBatch) async throws -> CommitReceipt` | Atomic domain changes with an operation ID and expected revisions. Identical retries return the same receipt. Conflicting reuse or stale edits return a conflict. |
| `MemoryStore.read(_ query: MemoryQuery, after: PageCursor?, limit: Int) async throws -> MemoryPage` | Authorized, ordered pages of records or revisions. The same inputs produce the same result for a given snapshot. |
| `MemoryStore.changes(in: MemoryScope, after: ChangeCursor?, limit: Int) async throws -> ChangePage` | Ordered committed changes and tombstones. A consumer advances its durable cursor only after applying the page. |

- Inject one store into care, chat and memory services. Use domain IDs, enums and opaque cursors in SwiftUI. Keep SQL, files, HTTP and provider tokens inside their adapters.
- **On-device adapter:** extend the existing atomic store for the first slice. Import existing chat and confirmed entries once. Preserve IDs and order. Mark unknown historical timestamps as unknown. Target encrypted SQLite for indexed history.
- **Cloud-backed adapter:** use the same protected local database with an encrypted upload queue and remote change feed. A local commit can succeed offline. Show pending uploads, conflicts and last sync separately.
- Keep derivation and retrieval independent of persistence and model generation. Preserve the existing [Pip reply interface](../../app/AgentBaby/PipReplyProvider.swift). Search across eligible history locally. Initially bound each prompt to eight recent turns and three relevant summaries under the model’s token budget.

## Updates, corrections and caregiver control

- Commit a confirmed care group, its receipt and its change record together. Undo, edits, imports and remote changes enter the same revision stream. Imports produce no new timers or reminders.
- Recompute affected observations from current authorized revisions. Commit the result and derivation checkpoint together. Resume after a crash. Refresh rolling windows when time advances, including on relaunch without a new event.
- For example, correcting a bottle from 2:10 to 2:20 updates its citation and a proposed 30-minute check-in from 2:40 to 2:50. The underlying confirmed event remains the same record.
- Preserve both caregivers’ edits on concurrent revision conflicts. Show what changed before accepting a resolution. An explicitly approved edit takes precedence over a regenerated suggestion.
- **Dismiss** hides the same suggestion for unchanged evidence. **Forget** removes the memory and suppresses equivalent regeneration until the caregiver reenables it. Keep only the minimum scoped suppression marker.
- **Delete message/thread** removes the selected content, cached search entries and dependent summaries. Recompute from remaining sources. Separately confirmed care entries retain their own history and deletion controls.
- **Pause personalization** keeps history and timers accessible while excluding saved memory from Pip’s personalized suggestions. A change to an accepted reminder needs caregiver confirmation before rescheduling.

## Enable cloud sync

| State | User experience | Safe persistence and recovery |
| --- | --- | --- |
| On-device | Capture and history work offline. Settings offers **Enable cloud sync**. | A stable private local scope exists before sign-in. Linking it to the authenticated caregiver preserves record and thread IDs. |
| Preparing initial sync | Show which records will sync, who can decrypt, how recovery works, and that enabling cloud sync is one-way. Require explicit consent and a verified device. | Bind preparation to the caregiver, approved device, scope and initial sync ID. Create an encrypted snapshot at local revision S. Continue recording later writes in a durable ordered outbox. |
| Uploading and verifying | Show progress. Keep chat and edits available. Allow cancellation before commitment. | Upload resumable encrypted chunks and deltas through a fenced high-water mark. Verify ciphertext hashes, then fetch, decrypt and verify the authenticated manifest against local record IDs, revisions, tombstones and counts on-device. A retry reuses the initial sync ID. |
| Committing | Show completion only after the server acknowledges the verified manifest and the device saves its committed state. | Conditional commit publishes one active generation for the scope. Persist the intent before sending. If the response is lost, read initial sync status first. Restore the committed sync setting after restart. Abort only when the server confirms it has not committed. Queue writes beyond the fence for normal sync. |
| Cloud sync enabled | Same history and controls. Show queued offline changes and last sync. Cloud sync remains enabled while offline. | Persist the mode decision on server and device. Apply queue receipts idempotently. Reinstallation or local cache repair restores the committed mode after authorization. Erasure is a separate confirmed operation. |

- Authenticate the initial sync status read. While commit is in doubt, keep local edits durable and show verification pending. A stale device cannot create another active generation by replaying an old initial sync session.
- Before cloud sync is committed, cancellation conditionally aborts the initial sync session, expires staged objects and leaves the original ledger authoritative. An abort racing commit must resolve to one terminal state.
- Personal scope belongs to the caregiver. Enabling cloud sync keeps the caregiver’s conversation history private. A separate explicit grant selects child records or caregiver-managed memories for household sharing.
- Authenticate each cloud request with caregiver identity plus proof of possession from an approved device. Bind encrypted records to scope, key epoch and revision. Store private keys locally. AWS sees opaque routing metadata and ciphertext.
- A new device needs trusted approval or a separately reviewed recovery mechanism to obtain keys. Cognito sign-in alone cannot decrypt history. Explain the risk of losing the last usable key before consent.
- Revocation blocks future transfers and rotates the scope key. A household member may retain previously downloaded content. Erasure removes live ciphertext, staged objects, indexes and eligible caches. Keep opaque erasure markers through backup expiry and reapply them before a restore serves users.

## Ongoing sync

- Commit edits to local storage first. Save the domain write and its outbox entry atomically so chat, logging, and edits work offline.
- When connectivity returns, send queued encrypted operations with stable IDs and pull changes since the last cursor. Also sync on foreground and while the app is active when the OS permits.
- Advance the download cursor only after applying the page locally. Keep queued writes until the server acknowledges them. Retry interrupted transfers without duplicating records.
- Show pending changes, conflicts, and last successful sync. A failed transfer leaves local changes available and queued. The cloud sync setting stays enabled.
- Reconcile edits by record revision. Preserve concurrent caregiver edits for review. Apply deletions on all approved devices and invalidate summaries that use deleted sources.

## Proposed AWS transport

- [Machine-readable proposed API](openapi-proposed.yaml) · [Key handling, initial sync, restore and erasure](api-protocol.md)

| Routes | Server responsibility |
| --- | --- |
| `PUT /v1/memory/sync-sessions/{syncId}` · `GET` on the same path | Start idempotently or read state. Bind the initial sync session to its authorized private scope and base generation. |
| `PUT /v1/memory/sync-sessions/{syncId}/chunks/{chunkId}` | Accept an immutable encrypted chunk and digest. Identical retries succeed. Conflicting digests fail. |
| `POST /v1/memory/sync-sessions/{syncId}/commit` · `DELETE /v1/memory/sync-sessions/{syncId}` | Commit the verified encrypted manifest or abort staging. Enforce expected generation and state. |
| `POST /v1/memory/scopes/{scopeId}/changes` · `GET` on the same path | Append opaque encrypted operations or pull bounded cursor pages. Recheck grants and key epoch. Commit sequence, envelope and retry receipt atomically. |
| `DELETE /v1/memory/scopes/{scopeId}` | Confirm authorized erasure, deny access immediately and track asynchronous cleanup. |

- Proposed Rust handlers on API Gateway and Lambda. CloudFormation manages storage and permissions. Apply shared API limits to every route; put byte, chunk, and total staging limits on uploads.
- DynamoDB holds scope generation, initial sync status, grants/epochs, ordered envelope references and receipts. Private, versioned S3 holds encrypted snapshot chunks. Bind each manifest entry to an immutable object version and digest.
- For each sync write, persist an opaque operation ID, scope ID, authorizing device, epoch, sequence and ciphertext digest. The device decrypts the domain mutation and checks its expected record revision. An upload receipt confirms server storage only.
- Keep care facts, message text, source references, stable child IDs and keys that decrypt memory outside AWS-readable fields. Shared edits use encrypted envelopes. Build search indexes and summaries on approved devices.

## Delivery and acceptance

| Slice | Verification |
| --- | --- |
| 1 · On-device first | Import existing chat once. Save a caregiver message, interrupt Pip, relaunch and verify order and status. Confirm a bottle twice under one operation ID and verify one care event and one derived update. |
| 2 · Caregiver controls | Add a note, approve a routine, correct a bottle time, Undo and delete a conversation. Check citations and suggestions after each change. Verify manual edits and forget/pause survive rebuilding. [Memory evaluation](../product/eval-memory-creation.md) |
| 3 · Adapter parity | Run the same domain contract tests on the protected file adapter, encrypted SQLite and cloud-backed cache. Cover scoped pagination, duplicate operations, stale revisions, cross-child access, crash recovery and bounded retrieval. |
| 4 · Cloud opt-in | Interrupt each upload phase. Edit during initial sync. Lose the commit response. Race cancellation with commit. Reopen offline, make an edit, reconnect, and verify automatic sync with stable IDs, preserved deletions, and no duplicates. |
| 5 · Cloud release gates | Verify new-device key approval, revocation, erasure after restore, offline edits and conflict resolution. Inspect synthetic traffic and storage for private plaintext. Release cloud mode only after the recovery protocol and these checks pass. |
