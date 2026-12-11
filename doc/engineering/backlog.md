# Engineering backlog

- **P0 · Implemented · Local chat inference.** Simulator checks cover a generated reply, a confirmed-record lookup, grouped draft confirmation and Undo, and model unavailability. Physical-device performance is pending. [Chat inference spec](specs.md#chat-inference)

- **P0 · Deployed to dev · Pip Fireworks provider.** Live checks passed for auth, approved input, replay, and conflicts. Fireworks returned `401`. Verify a successful response after the provider accepts the dev credential. [Spec](specs.md#pip-agent-turns)

- **P1 · Implemented · Pinned Track prompts.** Verify horizontal paging, the 10-point preview, the one-third height limit, and dismissal at larger text sizes. [Track design](../design/specs.md)

- **P2 · Deployed to dev · App-help model check.** Input rejection, auth, and fallback passed. Direct Converse returned Error 002. Verify both topics after AWS grants runtime access. [Spec](specs.md#optional-app-help-model-check)

- **P0 · Implemented · Simulator capture and native prototype update.** Live Mac audio produced a bottle and diaper draft. Simulator checks cover contextual chips, dedicated tabs, a saved correction, and its dated handoff. Physical iPhone verification is pending. [Native checks](specs.md#native-prototype-checks)

- **P1 · Implemented · Edge-to-edge Track conversation.** Simulator checks cover both screen edges, card bounds, the 10-point preview, and prompt actions at large text sizes. [Track layout](../design/specs.md)

- **P1 · Implemented · Consistent native typography.** Verified bundled Nunito faces and equal-width digits. Simulator checks passed for suggestions, navigation, pinned prompts, and accessibility text sizes. [Presentation spec](../design/specs.md#p2--presentation-and-prototyping)
