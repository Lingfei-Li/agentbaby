# littlewise repository standards

These instructions apply throughout this repository. Use the [product design](docs/superpowers/specs/2026-12-09-littlewise-design.html) for product decisions and the [interactive mock](docs/superpowers/specs/littlewise-prototype.html) to walk the current flows. The [README](README.md) carries the browser preview links. Update the relevant specification and mock when a product decision changes, and identify what has been demonstrated versus implemented.

## Brand and interaction

- Use lowercase **littlewise**. The brand accent is leaf green `#D8E9B7`, the primary action is deep pine `#17382C`, and the light surface is warm paper `#FBFBF5`. Use deep green-black `#18241E` for night surfaces. Reuse semantic color tokens and verify contrast in both appearances. Leaf green against warm paper needs a contrasting label and, where needed, a visible control boundary. The design document has the full palette.
- Keep the listening mark compact and make active recording unmistakable through a visible label, a Stop control, and accessible state. Only show live activity after capture starts. Keep voice capture explicit and foreground-only.
- Make every app control at least **48 × 48 pt** on iOS or **48 × 48 CSS px** in the mock, including secondary and icon-only controls. Keep each screen to **at most three editable inputs or questions**. Split optional details into a separate step and preserve the parent’s draft on return.
- Make **Tap to talk** the primary interaction. Keep Type and Log manually available. On first open, make logging or asking a question immediately useful, without requiring an account, profile, or unrelated permissions.
- Show at most one proactive **Next up** action with a plain reason. Offer a direct action, dismissal, and relevant reminder controls. Request notification access in context and honor the parent’s schedule, quiet hours, and system settings.
- Use plain and precise copy. Describe what was recorded, when, and what the parent can do. Keep the significant transition focused on listening, review, and a confirmed result. Use native navigation and motion, honor Reduce Motion, keep sound opt-in, and use optional haptics for discrete outcomes. Play the success haptic only after the action actually succeeds.

## Internationalization and care context

- Build native internationalization into the first SwiftUI target using String Catalogs, accessible localized labels, and Foundation formatting and parsing. Avoid assembled sentence fragments. Exercise text expansion, right-to-left layout, screen-reader order, and the three-input limit in other locales.
- Separate interface and speech languages, display formats, units, time zone, household care region, and current help region. Apply appropriate device defaults and let parents confirm or override them when needed. A locale change must preserve original event times, units, and quantities.
- Keep region profiles and reviewed content versioned with safe offline fallbacks. Use a reviewed language and region match for local instructions or help contacts. Keep core tracking available when a locale or region is unsupported. Test reminder behavior when a device or caregiver travels or the local clock changes.
- Protect child and caregiver information by default. Use synthetic fixtures in examples, walkthroughs, and testing. Ask before recording, sending sensitive context to a provider, or saving an agent-generated draft. Keep confirmed memories visible, editable, pausable, and forgettable. Link suggestions to the records or memories that informed them.
- Keep educational care guidance separate from logged facts. Care instructions and escalation content need a reviewed source with applicable age and region. Keep medical diagnosis, dosing, inferred emergencies from missing logs, and guessed local contact details out of the app. Keep timers, history, and manual editing available without the remote Guide.

## Changes and verification

- Keep each change scoped. Inspect current files and repository history, preserve user changes, and follow the established entry points. Keep the HTML document and mock usable as standalone files. Preserve relative links between them and update the README when paths change.
- For UI changes, walk the affected flow in the browser or on iOS at a narrow viewport and larger text sizes. Check keyboard or VoiceOver access, visible focus, light and dark appearances, large targets, input counts, and error, empty, offline, and interrupted states applicable to the change. Verify native recording, haptics, timer recovery, and notification delivery on hardware when those features are involved.
- For a change that depends on the whole core flow, verify voice or a simulated transcript → editable draft → confirmed local record, and check the relevant memory or reminder path. In documentation call out simulated behavior and separate it from verified native functionality.
- Before handing off, report the checks actually run and any limitations that affect the result. When asked to publish changes, verify the intended repository, branch, and resulting commit before reporting success.
