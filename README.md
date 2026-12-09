[Open the interactive agentbaby prototype](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/agentbaby-prototype.html)

Open directly into capture. Pip can prompt for missing baby details while the floating bar stays available. Camera frames are classified locally. The + menu includes manual logging, handoff, and sample scenes. Use synthetic examples. Demo records stay in browser storage.

# agentbaby

agentbaby is a persistent personal agent for first-time parents. It makes baby-duty tracking as easy as possible with computer vision first, voice second, and text last. Across visits, it uses confirmed care records, caregiver-approved routines, and active timers to offer one timely, explainable next step. The beta also supports live shared care and virtual postpartum doula guidance.

- **Live shared care.** Invited caregivers see the latest shared records, running timers, and check-ins. A partner taking over can see who started a timer and finish it from their own device.
- **Proactive guidance and timers.** The Guide offers one practical next step and explains why it appeared. Caregivers choose when to start a timer or receive a check-in. Educational guidance uses reviewed sources.

The browser prototype simulates two caregivers on one screen. Cross-device encrypted sync and native notification delivery require verification on devices.

[Technical design RFC (rendered HTML)](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/2026-12-09-agentbaby-architecture-rfc.html)

The RFC is a draft. The product design’s on-device privacy and encrypted sharing requirements supersede its server-readable care paths.

[AWS backend execution plan](docs/superpowers/specs/2026-12-09-agentbaby-aws-backend-execution-plan.html) · [Rendered HTML](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/2026-12-09-agentbaby-aws-backend-execution-plan.html)

[Product design HTML](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/2026-12-09-agentbaby-design.html)

[Preview UX design HTML](https://htmlpreview.github.io/?https://github.com/Lingfei-Li/agentbaby/blob/main/docs/superpowers/specs/agentbaby-prototype.html)

## Native iOS development

Open [AgentBaby.xcodeproj](ios/AgentBaby.xcodeproj) in Xcode, select the **AgentBaby** scheme and an iPhone simulator, and run. The target requires iOS 17 or later and has no external dependencies. Use **Product → Test** to run the care logging and timer UI tests.

The app starts in Capture. The floating bar has typing, voice, the camera shutter, and **+** for manual entries, baby details, and the nap timer. Pip’s optional profile prompt can be dismissed across launches. Try “70 mL bottle and a wet diaper” in the bar, review both entries, and confirm them together. History and Undo remain available, and a running nap timer survives relaunch.

The foreground camera preview uses Vision to classify frames locally and puts a possible bottle or diaper into review when the shutter is tapped. When the scene is unclear or the camera is unavailable, typed and manual entry remain available. The simulator can exercise the fallback with an unavailable camera. Live recognition, interruption handling on hardware, and on-device speech require a separate iPhone check. For a personal-device build, choose your Apple development team in Signing & Capabilities and set a signing-compatible bundle identifier if Xcode requires one.

This milestone stores care records locally. Encrypted shared care, history import, regional guidance, and notifications remain beta work.
