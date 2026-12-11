# Engineering backlog

- **P0 · Implemented · Local chat inference.** Simulator checks cover a generated reply, a confirmed-record lookup, grouped draft confirmation and Undo, and model unavailability. Physical-device performance is pending. [Chat inference spec](specs.md#chat-inference)

- **P0 · Deployed to dev · Pip agent turn API.** Live checks cover the Cognito gate, approved input, replay, conflict, and the unavailable response. Verify a successful Oregon Converse call after AWS grants runtime access. [Spec](specs.md#pip-agent-turns)

- **P1 · Implemented · Pinned Track prompts.** Verify horizontal paging, the 10-point preview, the one-third height limit, and dismissal at larger text sizes. [Track design](../design/specs.md)

- **P2 · Deployed to dev · App-help model check.** Input rejection, auth, and fallback passed. Direct Converse returned Error 002. Verify both topics after AWS grants runtime access. [Spec](specs.md#optional-app-help-model-check)
