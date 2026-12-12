# First five native design fixes

## Scope

- Implement IOS-D01 through IOS-D05 from the [native design review](../2026-12-12-ios/review.md).
- Build from merged setup PR [#28](https://github.com/Lingfei-Li/agentbaby/pull/28).
- Use branch `codex/ios-design-first-five` in the dedicated iOS design worktree.
- Share simulator `3828F7D0-6A53-4250-9DF5-A3DDBEAC7554` between the delegated iOS engineer and the parent reviewer, with one operator at a time.
- Parent owns design acceptance, independent quality checks, and the final PR.
- Keep tasks IOS-D06 through IOS-D10 for a later pass.

## Acceptance

| Task | Required result |
| --- | --- |
| IOS-D01 | Guidance stays unavailable without approved waiver content. Logging, factual recall, timers, and caregiver-set reminders stay usable. |
| IOS-D02 | Suggestion chips and capture Retry have touch areas of at least 48 × 48 pt. |
| IOS-D03 | Conversation and pending cards use the shared 80% opaque glass surface with rounded corners and readable content. |
| IOS-D04 | Timeline content softens behind fixed controls, while boundary events remain reachable. |
| IOS-D05 | Reduce Motion shows the approved standing and listening PNGs with transparent edges and consistent alignment. |

## Approved scope decisions

- The user approved a guidance gate that stays unavailable until approved waiver content is supplied.
- This change does not invent waiver text or enable guidance without it.
- The user accepted Chat as the future first-tab name; the rename remains in IOS-D06.
- Product owns bottle-amount behavior; Design now links to Product's supplied and saved amount rules.
- No first principle changes are proposed.

## Review record

- The delegated iOS engineer implemented the five tasks and completed the automated checks.
- The parent reviewed the source changes, migration, reply boundaries, and rendered evidence.
- Review fixes cover legacy pending drafts, asynchronous reply and edit application, factual timer recaps, question detection, and past-tense logging.
- The parent checked Forest and Dusk Timeline controls and the shared conversation surface.
- The parent enabled the simulator's actual Reduce Motion setting and checked both approved PNG states.
- Reduce Motion was restored to its original off setting after review.
- Review used synthetic care data on December 12, 2026, on iPhone 18 Pro with iOS 27.2.

## Automated checks

| Check | Result | Evidence |
| --- | --- | --- |
| Focused native UI checks | 8 passed; no failures | `.build/first-five-tests.xcresult` |
| Final native regression checks | 3 passed; no failures | `.build/first-five-final.xcresult` |
| Synthetic care evaluation | 22 of 22 passed on final source | `.build/first-five-final.log` |
| Capability probes | 9 of 9 passed on final source | `.build/first-five-final.log` |
| Track safety checks | Passed | Includes version 1 database migration, persisted reply provenance, context suppression, guidance questions, mixed logging and advice, and safe clarification. |
| Message edit checks | Passed | Preserves confirmed records through message edits. |
| Diff whitespace | Passed | `git diff --check` |

- UI checks cover large text, touch target bounds, Day and Compact sample access, first and last Timeline events, unavailable capture, factual logging and recall, and explicit reminders after relaunch.
- The final three checks cover boundary events, unavailable-camera logging, and guidance suppression across relaunch.
- Result bundles and logs stay in the ignored local build folder.

## Local development bundle handoff

- Adopt the [shared signing handoff](../../../../coding-agent-setup/ios/dev-signing-handoff.md) from main.
- Build with `PRODUCT_BUNDLE_IDENTIFIER=agentbaby.cslilingfei.gmail.com` on the same dedicated simulator.
- The simulator build passed, and the built `Info.plist` matched the requested identifier before installation.
- Installation and launch passed for `agentbaby.cslilingfei.gmail.com` on simulator `3828F7D0-6A53-4250-9DF5-A3DDBEAC7554`.
- The earlier UI checks and screenshots used the canonical `com.agentbaby.ios` bundle; the local bundle received a build and launch check.
- App source is unchanged by this handoff; the shared identifier is a build override.
- App data and sign-in state are separate for the two bundles.
- Canonical Oregon App Attest signing remains a separate physical-device check.
- The build log is `.build/local-bundle-build.log`.

## Screenshot evidence

- [Forest Timeline](01-forest-timeline.png): event content stays readable around fixed controls and the composer.
- [Dusk Timeline](02-dusk-timeline.png): the stronger bottom wash and lighter reminder wash preserve hierarchy.
- [Conversation glass](03-chat-glass.png): shared rounded bubbles remain readable against the theme.
- [Standing Pip with Reduce Motion](04-standing-reduce-motion.png): approved home PNG has transparent edges and aligned placement.
- [Listening Pip with Reduce Motion](05-listening-reduce-motion.png): approved listening PNG retains its headphones and monitor artwork.

## Limits and follow-ups

- Guidance remains unavailable because approved waiver content has not been supplied.
- A future release must implement and review the full waiver flow before enabling guidance.
- Generic unclassified model prose is replaced with deterministic tracking replies in this release.
- Old unclassified assistant prose remains stored but is hidden from caregiver chat and inference context.
- Developer diagnostics retain raw model output; this change gates caregiver guidance presentation.
- Photo backgrounds and the system Reduce Transparency setting were reviewed in source but were not checked at runtime.
- VoiceOver, right-to-left layout, physical-device performance, and physical capture permissions remain untested.
- Tasks IOS-D06 through IOS-D10 remain in the shared backlog.
- Product, Design, and Engineering owners should review the linked spec changes in the PR; this report does not record their approval.
