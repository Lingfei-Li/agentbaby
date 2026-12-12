# Remaining native design tasks

## Scope

- Implement IOS-D06 through IOS-D10 from the [native component review](../2026-12-12-ios/review.md).
- Start from merged first-five PR [#34](https://github.com/Lingfei-Li/agentbaby/pull/34).
- Use branch `codex/ios-design-remaining` and the dedicated worktree in the [role guide](../../../../ios/design_eng/agent.md).
- Build `agentbaby.cslilingfei.gmail.com` on AgentBaby iOS Design Engineer, iPhone 18 Pro with iOS 27.2.
- Use simulator `3828F7D0-6A53-4250-9DF5-A3DDBEAC7554` and synthetic care data.
- Keep internal Track identifiers stable while changing visible navigation to Chat.
- No first principle changes are proposed.

## Results

| Task | Implementation | Check |
| --- | --- | --- |
| IOS-D06 | Chat is the visible first tab in native UI, the string catalog, tests, specs, and prototype copy. Internal Track identifiers stay stable. | Tab order and return navigation passed. |
| IOS-D07 | Shared page backgrounds cover Account, Developer, Data Inspector, traces, catalogs, and nested details. Account placeholders use readable theme colors. | Forest and Dusk Account and Inspector screenshots were inspected. |
| IOS-D08 | Each Compact Week lane opens a day event list. Each event has its own full-size row and spoken description. | Three near-concurrent saved events open independently; the 375 pt sample list and its scoped accessibility audit passed. |
| IOS-D09 | Light review cards use deep pine controls, a readable amount prompt, and a distinct error color. | Both theme validation screenshots were inspected; color ratios are below. |
| IOS-D10 | Type instead and Manual entry preserve captured entries and words before stopping sensors. | Synthetic camera-only, microphone-only, and both-unavailable checks passed; captured entries still save once after confirmation. |

- Nine regressions passed on the primary simulator, including the handoff identity case and typed draft recovery.
- After the short-screen review fix, four targeted regressions passed again, including prompt restoration and both theme forms.
- Four narrow-device checks passed, including manual bottle entry with a shortened review header.

## Verification runs

| Check | Result | Local evidence |
| --- | --- | --- |
| Primary-device regressions | 9 passed; no failures | `.build/remaining-release-check.xcresult` |
| Final review-header and restoration checks | 4 passed; no failures | `.build/remaining-prompt-recheck.xcresult` |
| Narrow-device capture and calendar checks | 4 passed; no failures | `.build/remaining-small-verified.xcresult` |
| Other focused native checks | Account form, tab order, large-text capture, and microphone-only recovery passed | `.build/remaining-recheck.xcresult` and `.build/remaining-final.xcresult` |
| Required Pip gates | 22 care cases, 9 capability probes, and Track write-safety checks passed | Build gate reuses a pass only for the same inputs. |
| Static checks | String catalog parses; edited document links resolve; diff whitespace passes | `git diff --check` |

- Use the separate 375 × 667 pt iPhone SE simulator `00BA50C4-2A31-4E59-93ED-90BA086EB382` for narrow checks.
- Date: December 12, 2026; both simulators run iOS 27.2.
- Fixes from early trials were checked again; early failed result bundles remain in the ignored local build folder.
- Keep result bundles and raw test logs local; commit the accepted screenshots and this report.

## Quality review

- Review source changes against the native component checks and Product capture and logging rules.
- Keep the visible 48 pt Compact switch separate from its decorative label so taps select the intended mode.
- Keep the drawn time bars outside the accessible button labels; expose one named lane control.
- Preserve the original start date in overnight-event list rows and their spoken labels.
- Give calendar marks separate care, reminder, and handoff identities.
- A saved handoff can use its source care ID in storage; the calendar must still show both records independently.
- The regression found one persisted corrected bottle represented twice in Week because those view identities collided.
- Preserve recently saved event scrolling through the separate care-record ID.
- Keep amount field accessibility names stable when the visible placeholder changes.
- Defer pinned profile and Next up prompts during care review so they do not cover an amount field on short screens. Restore them when review closes.
- Use fixture sensor states for independent failure combinations; do not treat these checks as hardware evidence.

## Review colors

- Use deep pine `#17382C` for review text and controls, muted pine `#414E44` for placeholders, and `#962F25` for errors.
- Keep explicit amount labels and allow an unknown amount.
- Measure the palette against warm paper and a conservative 80% warm paper over black background.
- Measure primary action text against its leaf or pine fill.
- Runtime screenshots supplement the calculated color checks; these checks do not establish full accessibility compliance.

| Review content | Warm paper | 80% paper over black |
| --- | --- | --- |
| Amount and unit | 12.34:1 | 7.71:1 |
| Amount placeholder | 8.43:1 | 5.27:1 |
| Validation error | 7.41:1 | 4.63:1 |
| Forest primary action | 9.92:1 against leaf | Same opaque action fill |
| Dusk primary action | 12.82:1 against pine | Same opaque action fill |

## Screenshot evidence

- [Forest Account](01-forest-account.png).
- [Dusk Account](02-dusk-account.png).
- [Forest bottle validation](03-forest-bottle.png).
- [Dusk bottle validation](04-dusk-bottle.png).
- [Forest Data Inspector](05-forest-inspector.png).
- [375 pt Compact event list](06-compact-375.png).
- [375 pt capture recovery](07-capture-375.png).
- [375 pt recovered bottle details](08-recovered-375.png).
- [Separate saved care and handoff rows](09-corrected-handoff.png).

## Limits

- Accessibility checks cover event row bounds and sufficient descriptions in the native accessibility tree.
- Full VoiceOver gesture and speech testing, right-to-left layout, and physical-device sensor permissions remain untested.
- Photos and runtime Reduce Transparency coverage remain as recorded in the [first-five report](../2026-12-12-first-five/verification.md#limits-and-follow-ups).
- Guidance remains unavailable until the approved waiver content and acknowledgment flow are supplied.
- Design, Product, and Engineering review of the changed specs remains pending in the PR.
