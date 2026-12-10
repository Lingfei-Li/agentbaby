[Open the interactive agentbaby prototype](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/agentbaby-prototype.html)

Open directly into capture. Pip can prompt for missing baby details while the floating bar stays available. Camera frames are classified locally. The + menu includes manual logging, handoff, and sample scenes. Use synthetic examples. Demo records stay in browser storage.

# agentbaby

[Design principles](docs/design-principles.md)

[Engineering handoff, screen references and acceptance criteria](docs/handoff/README.md)

agentbaby is a persistent personal agent for first-time parents. It makes baby-duty tracking as easy as possible with computer vision first, voice second, and text last. Across visits, it uses confirmed care records, caregiver-approved routines, and active timers to offer one timely, explainable next step. The beta also supports live shared care and virtual postpartum doula guidance.

- **Live shared care.** Invited caregivers see the latest shared records, running timers, and check-ins. A partner taking over can see who started a timer and finish it from their own device.
- **Proactive guidance and timers.** The Guide offers one practical next step and explains why it appeared. Caregivers choose when to start a timer or receive a check-in. Educational guidance uses reviewed sources.

The browser prototype simulates two caregivers on one screen. Cross-device encrypted sync and native notification delivery require verification on devices.

[Technical design RFC (rendered HTML)](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/2026-12-09-agentbaby-architecture-rfc.html)

The RFC is a draft. The product design’s on-device privacy and encrypted sharing requirements supersede its server-readable care paths.

[AWS backend execution plan](docs/superpowers/specs/2026-12-09-agentbaby-aws-backend-execution-plan.html) · [Rendered HTML](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/2026-12-09-agentbaby-aws-backend-execution-plan.html)

[Product design HTML](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/2026-12-09-agentbaby-design.html)

[Preview UX design HTML](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/agentbaby-prototype.html)
