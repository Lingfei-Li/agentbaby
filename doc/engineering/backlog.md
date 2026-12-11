# Engineering backlog

- **P0 · Planned · Pip memory storage.** Verify local history and caregiver edits first, then resumable one-way migration and encrypted cloud sync. [Memory implementation plan](memory.md)

- **P1 · Proposed · Evaluate Pip’s conversation voice.** Score baseline and candidate replies on the twelve synthetic fixtures. Record warmth, baby point of view, clarity, faithfulness, side effects, and latency. [Evaluation plan](../../mle/pip-ml-evaluation.md) · [Voice guide](../../mle/pip-voice.md)

- **P1 · Verified · Dev API contract for iOS.** Checked OpenAPI 3.1 route and authentication coverage against the live gateway. [Dev API contract](openapi.yaml)

- **P0 · Implemented · Local chat inference.** Simulator checks cover a generated reply, a confirmed-record lookup, grouped draft confirmation and Undo, and model unavailability. Physical-device performance is pending. [Chat inference spec](specs.md#chat-inference)

- **P0 · Verified in dev · Pip on DeepSeek V4.1 Flash.** A real approved turn through Fireworks returned `200`. Exact replay returned the same result. Live auth, input rejection, and conflict checks passed. [Spec](specs.md#pip-agent-turns)

- **P0 · Verified in dev · HTTP request limits and Pip model quotas.** Live guest and account caps returned `429` with retry timing. Exact Pip replay worked at the model cap. A synthetic elevated tier required service assignment. [Spec](specs.md#http-rate-limits)

- **P1 · Implemented · Pinned Track prompts.** Verify horizontal paging, the 10-point preview, the one-third height limit, and dismissal at larger text sizes. [Track design](../design/specs.md)

- **P2 · Deployed to dev · App-help model check.** Input rejection, auth, and fallback passed. Direct Converse returned Error 002. Verify both topics after AWS grants runtime access. [Spec](specs.md#optional-app-help-model-check)

- **P0 · Implemented · Simulator capture and native prototype update.** Live Mac audio produced a bottle and diaper draft. Simulator checks cover contextual chips, dedicated tabs, a saved correction, and its dated handoff. Physical iPhone verification is pending. [Native checks](specs.md#native-prototype-checks)

- **P1 · Implemented · Edge-to-edge Track conversation.** Simulator checks cover both screen edges, card bounds, the 10-point preview, and prompt actions at large text sizes. [Track layout](../design/specs.md)

- **P1 · Implemented · Consistent native typography.** Verified bundled Nunito faces and equal-width digits. Simulator checks passed for suggestions, navigation, pinned prompts, and accessibility text sizes. [Presentation spec](../design/specs.md#p2--presentation-and-prototyping)

- **P1 · Implemented · Keep Pip visible.** Simulator checks cover compact Pip animation, pinned prompts, composer suggestions, and capture. [Track layout](../design/specs.md)

- **P1 · Implemented · Match the Track header.** Simulator checks cover the centered animation, its position above the name, and prompt dismissal at the largest text size. [Track layout](../design/specs.md)

- **P1 · Implemented · Interaction Mode Engineer setup.** Verify the routing links and Astra medium settings match the [role guide](<../../coding-agent-setup/backend/interaction mode engineer/agent.md>).

- **P1 · Implemented · iOS dev API client.** Live public calls and simulator checks passed. Stubbed tests cover retries and cancellation. Authenticated live verification needs a dev Cognito access token. See the [native dev API checks](specs.md#ios-dev-api-verification).

- **P1 · Implemented · Native account flow.** Verify the Settings entry point and form. Live sign-up and sign-in require the Cognito template rollout. [Account checks](specs.md#native-account-flow)

- **P1 · Implemented · Reveal newly logged events on Timeline.** Check that the Day grid opens near the newly saved event. [Timeline spec](../design/specs.md#timeline-and-handoffs)
