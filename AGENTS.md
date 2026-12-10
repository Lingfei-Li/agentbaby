# agentbaby repository standards

Follow the prioritized [Design principles](docs/design-principles.md) for all UX changes.

These instructions apply throughout this repository. Use the [product design](docs/superpowers/specs/2026-12-09-agentbaby-design.html) for product decisions and the [interactive mock](docs/superpowers/specs/agentbaby-prototype.html) to walk the current flows. The [README](README.md) carries the browser preview links. Update the relevant specification and mock when a product decision changes, and identify what has been demonstrated versus implemented.

## Required beta behavior

agentbaby is a persistent personal agent for first-time parents. It makes baby-duty tracking as easy as possible with computer vision first, voice second, and text last. Across visits, it uses confirmed care records, caregiver-approved routines, and active timers to offer one timely, explainable next step.

Apply these principles to product decisions, design, implementation, and review across this repository.

- **Live shared care is P0.** Give explicitly invited caregivers a common view of authorized entries, active timers, and check-ins that updates automatically. Identify who made a change and show pending edits and last sync when offline. After reconnect, reconcile concurrent actions so stopping a shared timer or completing a check-in produces one result. Enforce sharing scope and revocation on each device using the encryption requirements below.
- **Act as a virtual postpartum doula.** Surface one practical next step with its reason, based on a stated goal, confirmed routine, or active timer. Offer a relevant timer or check-in that the caregiver can accept, manage, or dismiss. Require confirmation before scheduling a notification. Use reviewed, region-appropriate education and human-help routes. A gap in tracking alone must never trigger a health judgment or care alert.
- **Verify changes to either flow.** Exercise a shared timer from start on one caregiver’s device to stop on another, including offline recovery and duplicate actions. For guidance, verify why the suggestion appeared, that dismissal works, and that only a confirmed check-in can notify. Report simulations separately from native release checks.

## Supplementary product principles

- **Start without an account.** Parents can log care and get guidance from first open. Ask them to sign in only when they choose a feature that requires identity, such as live caregiver sharing.
- **Speak any language.** Pip detects and adapts to the language the parent speaks, including when they switch languages. Support every language as the product goal, verify which languages work on-device, and offer text or manual entry where speech support is unavailable.
- **Ground guidance in professional caregiving books.** Build Pip’s care knowledge from curated, professionally reviewed books. Use recommendations appropriate to the baby’s age and care region, and make the title, edition, and relevant section available to parents.

## Required interaction rules

Every design, implementation, and review affecting a core flow must satisfy the [seven interaction rules](docs/superpowers/specs/2026-12-09-agentbaby-design.html#core-interaction-rules). Treat a violation as a defect. Check the applicable rules before handoff and report any unverified behavior.

- Limit each screen to three editable inputs or questions total. Preserve the draft across optional steps. Every control needs a minimum hit area of 48 × 48 pt on iOS or 48 × 48 CSS px in the mock.
- Measure feedback from the interaction (100 ms at p95). Measure from end of speech or text submission to an actionable local result (500 ms target at p95) or first useful assisted response (two-second target at p95 on the reference connection).
- Show at most one proactive Next up action with a reason and dismissal. Obtain permission for notifications in context.
- Present spoken care events in an editable draft. Require tap or spoken confirmation before writing and offer Undo after success.
- Accept voice or typed interruption while the Guide is generating or speaking. Stop superseded output, discard late results, preserve the current draft, and apply only the requested correction. Interrupting must never commit a care event.
- Parse all care events in one spoken or typed turn. Ask at most one clarification at a time and resolve shared ambiguity once. Allow individual edits, one confirmation for the group, retry without duplicates, and group Undo.
- For conversation changes, exercise a bottle and diaper in one turn, interrupt with an amount correction, and check both drafts before confirmation. Verify zero care writes before confirmation, exactly two after a retry, and neither entry remaining after Undo.

## Brand and interaction

Pip speaks as the baby. Use “I”, “me” and “my” in character messages. Ask the caregiver to confirm observations. For an explicitly scheduled feed, use the chosen interval (“I’ll remind you to feed me in 35 minutes”). Keep clinical guidance factual and lock-screen messages discreet. Never attribute hunger, pain or other feelings to the baby from a detection or a gap in tracking.

- Use lowercase **agentbaby**. The brand accent is leaf green `#D8E9B7`, the primary action is deep pine `#17382C`, and the light surface is warm paper `#FBFBF5`. Use deep green-black `#18241E` for night surfaces. Reuse semantic color tokens and verify contrast in both appearances. Leaf green against warm paper needs a contrasting label and, where needed, a visible control boundary. The design document has the full palette.
- Keep the listening mark compact and make active recording unmistakable through a visible label, a Stop control, and accessible state. Only show live activity after capture starts. Keep voice capture explicit and foreground-only.
- Make every app control at least **48 × 48 pt** on iOS or **48 × 48 CSS px** in the mock, including secondary and icon-only controls. Keep each screen to **at most three editable inputs or questions**. Split optional details into a separate step and preserve the parent’s draft on return.
- Open directly into capture on every launch. On every launch, Pip prompts for any missing birth date or current weight. Keep one profile reminder visible alongside detections and above the conversation. “Later” defers it for this launch. Stop prompting once both fields are saved. Keep profile entry optional and accessible under +. On Today, start a foreground camera preview after browser permission and recognize possible care items locally. Stop the camera when hidden or leaving Today. Keep the conversation on the capture homepage. Show Pip’s replies and editable drafts in a dismissible overlay, preserving the live camera stream through follow-ups. Use the same floating composer for conversation and capture. Put file and image uploads under +, typing inline, and an inline microphone alongside the upward Send arrow. Preserve manual fallback and require confirmation before writing.
- Offer **Bring your history** on first open and **Import history** in History. Support tracker exports, pasted or spoken notes, and screenshot text. Show a review before writing, preserve dates and units, expose ambiguous rows, and make retries and undo safe. Imported history must not trigger reminders or start timers.
- Treat response speed as P0. Acknowledge interactions within 100 ms at p95 and target an actionable local result within 500 ms. Aim for the first useful assisted response within two seconds on the reference connection. Offer a fallback when it is slow, and keep urgent routing and core logging available offline.
- Show at most one proactive **Next up** action with a plain reason. Offer a direct action, dismissal, and relevant reminder controls. Request notification access in context and honor the parent’s schedule, quiet hours, and system settings.
- Use plain and precise copy. Describe what was recorded, when, and what the parent can do. Keep the significant transition focused on listening, review, and a confirmed result. Use native navigation and motion, honor Reduce Motion, keep sound opt-in, and use optional haptics for discrete outcomes. Play the success haptic only after the action actually succeeds.

## Internationalization and care context

- Build native internationalization into the first SwiftUI target using String Catalogs, accessible localized labels, and Foundation formatting and parsing. Avoid assembled sentence fragments. Exercise text expansion, right-to-left layout, screen-reader order, and the three-input limit in other locales.
- Separate interface and speech languages, display formats, units, time zone, household care region, and current help region. Apply appropriate device defaults and let parents confirm or override them when needed. A locale change must preserve original event times, units, and quantities.
- Keep region profiles and reviewed content versioned with safe offline fallbacks. Use a reviewed language and region match for local instructions or help contacts. Keep core tracking available when a locale or region is unsupported. Test reminder behavior when a device or caregiver travels or the local clock changes.
- Keep baby data on-device by default. Process sensitive prompts, voice, screenshots, imports, and agent memory locally. Keep personal data out of remote AI, analytics, diagnostics, crash reports, and plaintext backups. If local processing is unavailable, use text or manual flows. Use synthetic data in browser previews and tests.
- Share data only with specifically approved caregiver devices via end-to-end encryption. Servers and staff must have no decryption keys or plaintext access. Require encrypted transport and server-side encryption at rest as additional layers. Review key enrollment, recovery, and revocation before enabling sharing or claiming that agentbaby cannot read the data.
- Keep educational care guidance separate from logged facts. Care instructions and escalation content need a reviewed source with applicable age and region. Keep medical diagnosis, dosing, inferred emergencies from missing logs, and guessed local contact details out of the app. Keep timers, history, and manual editing available without the Guide.

## Changes and verification

- Keep each change scoped. Inspect current files and repository history, preserve user changes, and follow the established entry points. Keep the HTML document and mock usable as standalone files. Preserve relative links between them and update the README when paths change.
- For UI changes, walk the affected flow in the browser or on iOS at a narrow viewport and larger text sizes. Check keyboard or VoiceOver access, visible focus, light and dark appearances, large targets, input counts, and error, empty, offline, and interrupted states applicable to the change. Verify native recording, haptics, timer recovery, and notification delivery on hardware when those features are involved.
- For a change that depends on the whole core flow, verify voice or a simulated transcript → editable draft → confirmed local record, and check the relevant memory or reminder path. In documentation call out simulated behavior and separate it from verified native functionality.
- Before handing off, report the checks actually run and any limitations that affect the result. When asked to publish changes, verify the intended repository, branch, and resulting commit before reporting success.

Use inline microphone capture throughout. Show real input volume, a listening label and Stop in the current input bar. The homepage composer ends with an upward Send arrow. Keep detection messages in arrival order and offer each item type once per capture session.

The Timeline tab shows scheduled care check-ins with time remaining and confirmed care records with their recorded times. Keep draft events, detections, messages, and notification deliveries in the append-only conversation with Pip. Reopening a notification must preserve the conversation. The manual detection trigger can resurface an offer for testing without appending a duplicate message or recording care.
