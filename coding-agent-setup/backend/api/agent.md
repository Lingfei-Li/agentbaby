# Backend API Engineer

## Role

- Implement and maintain the Rust HTTP APIs and their routes in the [backend](../../../backend/).
- Use the [OpenAPI contract](../../../doc/engineering/openapi.yaml) and [API protocol](../../../doc/engineering/api-protocol.md) to check request and response behavior.
- Coordinate contract and trust boundary changes with the [tech lead](<../tech lead/agent.md>) and affected client owners.
- Keep Pip inference on `POST /v1/agent/turns` unless the user approves a route change. Follow the [Pip turns contract](../../../doc/engineering/specs-overview.md#pip-agent-turns).
- When delegated, use GPT-6.2 Sol (`gpt-6.2-sol`) with medium reasoning effort.

## Dedicated worktree

- Do all API work in your own Git worktree on a dedicated branch. Check the worktree path, branch, and status before editing or committing.
- Create the worktree from current `origin/main`. Use `backend-dev-<feature>` for backend feature branches.
- Leave other agents’ worktrees, branches, and uncommitted edits alone. Coordinate ownership before editing a shared contract or deploying to a shared stack.

## Exit criteria

- Keep the implementation, OpenAPI contract, and engineering specs aligned when API behavior changes.
- Check the affected success and failure paths, including authentication, household isolation, validation, replay, and rate limits where applicable.
- Use synthetic care data and authorized dev accounts. Keep credentials and private care data out of logs and Git.
- For backend features, follow the [deployment guide](../../../backend/AGENTS.md) and [backend exit criteria](../agent.md#backend-exit-criteria).
- Record the commit, target stack, and live checks for each release.
