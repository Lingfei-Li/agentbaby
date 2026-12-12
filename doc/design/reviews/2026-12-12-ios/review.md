# Native iOS design review · December 12, 2026

## Scope

- Review the native app for consistency with the existing Design and Product specs.
- Use the dedicated iOS design engineer worktree and simulator.
- Review base commit `add2ba5` on branch `codex/ios-design-engineer`.
- Exclude other contributors' uncommitted app changes from this build.
- Keep product code unchanged during this review.
- Treat this report as findings and proposals, not new design rules or team approval.

## References

- [Role and device](../../../../ios/design_eng/agent.md#current-review-workspace).
- [Design principles](../../first-principles.md).
- [Design specs](../../specs.md).
- [Product specs](../../../product/specs.md).
- [Engineering specs](../../../engineering/specs-overview.md).

## Observed strengths

- The composer stays available across all five tabs and Account.
- The keyboard moves the composer above it and reveals contextual suggestions.
- Nunito gives the primary screens and forms a consistent type family.
- Pip is centered above the name and switches to the listening artwork in capture.
- Timeline distinguishes sample events, uses category colors, and keeps reminders above the composer.
- Capture Back returns to conversation without saving care.
- Manual entry opens a bottle draft without writing a record.

## Captured steps

- Capture date: December 12, 2026, about 11:29–11:31 China time.
- Device: AgentBaby iOS Design Engineer, iPhone 18 Pro, iOS 27.2.
- State: fresh guest install, Forest appearance, bundled synthetic sample care, default text size.
- Each accepted screenshot was saved and inspected during this run.

| Step | Surface | Health | Finding and limit |
| --- | --- | --- | --- |
| 1 | Track | Needs polish | Composer, Pip, sample conversation, and optional profile prompt are visible. Bubble shape and opacity differ from the spec. VoiceOver is untested. |
| 2 | Timeline Day | Needs update | Event categories and reminders are clear. Pale event blocks and text show through bottom controls. Exact contrast is unmeasured. |
| 3 | Compact Week | Needs accessibility check | Seven lanes and night bands are visible. Thin marks need touch-bound and VoiceOver verification. |
| 4 | Guide | Needs P0 update | Care-instruction links are visible on a fresh install before any waiver review. This run did not open the external publisher pages. |
| 5 | Memory | Usable with polish | Starter memories and Save are available. The empty Routine field and headings look faint; contrast is unmeasured. No memory was saved. |
| 6 | Settings | Needs P0 update | Theme, baby details, account, and reset are reachable. A proactive toggle is present without guidance acknowledgment controls. Preferences were not changed. |
| 7 | Account | Needs update | Two sign-in fields and a clear return control are present. The selected Forest background disappears. Authentication was not attempted. |
| 8 | Shared composer and keyboard | Usable with target-size issue | Suggestions appear above the composer and keyboard. Source sets chips to 44 pt. Measured hit bounds remain untested. |
| 9 | Capture fallback | Needs update | Listening Pip, sensor status, Back, and Retry are visible. Text and manual fallback actions are absent. No hardware bridge was started. |
| 10 | Manual bottle draft | Needs update | Time, amount, unit, optional details, and confirmation are present. The unit control is difficult to read. Closing returns to chat with Resume review; no care was confirmed. |

## Components to update

| ID | Priority | Component | Evidence and impact | Owner | Completion check |
| --- | --- | --- | --- | --- | --- |
| IOS-D01 | P0 | Guide links and guidance settings | Steps 4 and 6 show guidance links and settings on the fresh install. The Guide source opens care instructions directly. Settings has a proactive toggle without waiver review or acknowledgment. This misses the Product guidance opt-in spec. | Product and counsel define approved content; Design and iOS implement the gate. | On a fresh guest install, keep care instructions and their links hidden until a valid local acknowledgment is saved. Decline and missing waiver states leave tracking usable. |
| IOS-D02 | P1 | Composer suggestion chips and capture Retry | Steps 8 and 9 show these controls. Source review confirms the shared chip builder and capture Retry use a 44 pt minimum height. The spec requires at least 48 × 48 pt. | iOS design engineer. | Keep the compact visible pill but provide a measurable 48 × 48 pt hit area. Check short labels, large text, and capture fallback. |
| IOS-D03 | P1 | Chat message surface | Step 1 shows the message surface. Source review confirms TrackTurnRow uses 88% fill opacity and an 18 pt corner radius. The spec calls for 80% opaque glass and fully rounded bubbles. A separate bubble helper uses 80% and 16 pt corners. | Design reviews the shared shape; iOS consolidates it. | Use the approved shared bubble surface for conversation and pending content. Check short and multiline messages over both themes and photos. |
| IOS-D04 | P1 | Timeline overlap behind the composer | Step 2 shows the pale nap block and its text behind the composer and tab bar. Event text competes with the placeholder. The required overlap softening is insufficient. | iOS design engineer. | Add the specified overlap softening while keeping first and last events reachable. Check bright events in Forest and Dusk. |
| IOS-D05 | P1 | Pip reduced-motion artwork | Steps 1 and 9 show the two artwork modes. Source-only risk: PipArtwork stops on the first GIF frame. It does not load the approved home.png or listening.png stills from the asset index. | iOS design engineer with Design artwork review. | Bundle and display the matching approved still for each mode under Reduce Motion. Verify the face, hat, and leaf at header size. |
| IOS-D06 | P2 | Tab naming | Steps 1–7 show that the native first tab says Track. The presentation spec names it Chat. Other docs and tests still use Track. | Design and Product resolve naming; iOS updates labels and checks. | Agree on one visible name. Align the tab, accessibility label, prototype, and affected docs without changing navigation behavior. |
| IOS-D07 | P1 | Account and pushed-page backgrounds | Step 7 drops the Forest gradient for a black system Form background. The composer and tabs also lose their green backdrop. The Design spec carries the theme across tabs and detail surfaces. | iOS design engineer. | Apply the shared page background to Account and inspect other pushed pages. Preserve native form semantics and check both themes. |
| IOS-D08 | P1 | Compact Week event access | Step 3 shows dense, thin time marks. Source review confirms visible time marks use event-sized buttons. Nearby-tap handling is hidden from accessibility. Small marks need a separate check for 48 pt targets and an accessible event list. | iOS design engineer. | Make each event independently reachable by touch and VoiceOver, including overlapping events at narrow widths. Keep the accessible list required by the backlog. |
| IOS-D09 | P1 | Bottle draft field contrast | Step 10 shows the mL picker in pale leaf green on the light review card. The amount placeholder is also faint. Global dark-theme tint survives the card's light color scheme. | iOS design engineer with Design contrast review. | Use readable semantic control colors on light review cards in either theme. Measure contrast for the unit, amount, validation, and primary action. |
| IOS-D10 | P1 | Unavailable-capture recovery | Step 9 shows Camera unavailable and Microphone paused with Retry and Back. Typing and manual entry are absent from that screen. This extends the existing recovery backlog item. | iOS design engineer. | Offer Type instead or Manual entry in the fallback. Preserve available details and stop sensors on exit. Check camera-only, mic-only, and both-unavailable states. |

## Source map

| Component | Source |
| --- | --- |
| Guide, Memory, Settings, composer, chips, capture Retry | [AgentBabyApp.swift](../../../../app/AgentBaby/AgentBabyApp.swift) |
| Message surface and fixed timestamp column | [TrackTimelineStyle.swift](../../../../app/AgentBaby/TrackTimelineStyle.swift) |
| Shared glass and reduced transparency | [CareGlassSurface.swift](../../../../app/AgentBaby/CareGlassSurface.swift) |
| Pip artwork and photo rotation | [TrackDesign.swift](../../../../app/AgentBaby/TrackDesign.swift) |
| Timeline grid, event buttons, and reminder cards | [CareCalendar.swift](../../../../app/AgentBaby/CareCalendar.swift) |
| Account form | [Account.swift](../../../../app/AgentBaby/Account.swift) |
| Nunito tokens and native control fonts | [CarePresentation.swift](../../../../app/AgentBaby/CarePresentation.swift) |

## Spec decisions needed

- Resolve the Chat versus Track label with Design and Product before changing navigation copy.
- Reconcile the Design live-completion amount extrapolation rule with Product's rule against extrapolating bottle amounts.
- Keep the existing conservative native amount behavior while the owners resolve that conflict.
- Use counsel-approved waiver content for IOS-D01; this review does not supply or approve legal wording.

## Verification results

| Check | Result |
| --- | --- |
| Dedicated worktree and branch | Pass; attached to this chat. |
| Dedicated simulator | Pass; installed and launched only this review build after isolation. |
| Native Debug build | Pass; Xcode reported BUILD SUCCEEDED. |
| Required Pip care checks | Pass; 22 of 22 synthetic care turns. |
| Required capability probes | Pass; 9 of 9 probes. |
| Required Track safety gate | Pass; retry, relaunch, interruption, persistence failure, and grouped Undo checks. |
| Five tabs and Account | Pass for navigation and composer visibility in the inspected states. |
| Capture exit | Pass for returning to Chat from the unavailable-sensor state. |
| Role and report links | Pass for local file targets. |
| Documentation format | Pass for bullet and table content. |
| Full app acceptance suite | Not run; this is an inspection with no product code changes. |

## Screenshot evidence

- Step 1 · Track: ![Track](01-track.png)
- Step 2 · Timeline Day: ![Timeline Day](02-timeline.png)
- Step 3 · Compact Week: ![Compact Week](03-compact-week.png)
- Step 4 · Guide: ![Guide](04-guide.png)
- Step 5 · Memory: ![Memory](05-memory.png)
- Step 6 · Settings: ![Settings](06-settings.png)
- Step 7 · Account: ![Account](07-account.png)
- Step 8 · Shared composer and keyboard: ![Composer and keyboard](08-composer-keyboard.png)
- Step 9 · Capture fallback: ![Capture fallback](09-capture-fallback.png)
- Step 10 · Manual bottle draft: ![Bottle draft](10-bottle-draft.png)

## Verification limits

- Screen captures alone cannot establish VoiceOver behavior, exact touch bounds, or accessibility compliance.
- Physical camera, microphone, local notification delivery, encrypted sharing, and device latency need hardware checks.
- Large text, right-to-left layout, Reduce Motion, reduced transparency, and photo backgrounds need dedicated runtime passes.
- No design principle or product behavior was changed by this review.
