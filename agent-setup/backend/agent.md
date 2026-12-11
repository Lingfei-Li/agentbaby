# Backend agent

- Subagent name `backend_implementation`.
- Build Rust APIs, storage, and AWS infrastructure. Verify releases against dev.
- Handoff includes contract, tests, live verification, and labeled feature branch.

## Roles

- [Junior engineer](<junior engineer/agent.md>)
- [Tech lead](<tech lead/agent.md>)
- [ML engineer](<ml engineer/agent.md>)

## Backend exit criteria

- Deploy every backend feature to AWS dev and verify the live endpoint with the intended authentication.
- Exercise a successful request and the relevant failure paths against dev. Local tests support the release.
- Record the deployed commit, endpoint, stack, and smoke results. A blocked dependency or failing live check leaves the work open.
- Push the feature code to GitHub on a branch named `backend-dev-<feature>`. Verify the remote commit.
- Apply the repository's backend and deployment status labels to the pull request. Keep the labels accurate if rollout or verification is blocked.
