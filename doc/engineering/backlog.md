# Engineering backlog

| Priority | Item | Status | Completion check |
| --- | --- | --- | --- |
| P0 | Local chat inference | Implemented | Simulator checks cover generated replies, confirmed-record lookup, grouped draft confirmation and Undo, and model unavailability. Physical-device performance is pending. [Chat inference spec](specs.md#chat-inference) |
| P0 | Pip agent turn API | Implemented locally. Live verification blocked | Local tests cover strict transport, approved synthetic input, provider errors, and DynamoDB Local replay. Verify a successful Oregon Converse call after AWS restores runtime access. [Spec](specs.md#pip-agent-turns) |
| P2 | Optional app-help model integration check | Deployed to dev. Provider access blocked | Dev checks passed for input rejection, auth, and fallback. Verify both topics after AWS enables Bedrock runtime access for the account. Direct Converse returned Error 002. [Spec](specs.md#optional-app-help-model-check) |
