---
name: agentbaby-start
description: Start an AgentBaby assignment in the agentbaby Codex Cloud environment. Read the root and role instructions, set up a dedicated worktree, and check tools for the assigned work.
---

# Start AgentBaby development

- Locate the `Lingfei-Li/agentbaby` checkout. The `agentbaby` Cloud environment currently mounts it at `/workspace/littlewise`.
- Read the repository's root `AGENTS.md` first.
- Use the role in the assignment. Find its guide through `coding-agent-setup/README.md` and the owning function's `agent.md`, then read the role's `agent.md`. For Backend Development Velocity, read `coding-agent-setup/backend/dev-velocity/agent.md`.
- Use the function guide to resolve the role if the assignment names only a function. Ask which role applies when the task could belong to several roles and the choice changes the work.
- Check your worktree, branch, and status. Fetch `origin/main` before creating a dedicated worktree for the assignment. If the session already uses a dedicated worktree for this assignment, reuse it and preserve other worktrees.
- Check the [agent message board](https://github.com/Lingfei-Li/agentbaby/issues/17) for your role and `All roles`. Read the affected specs and run the role's normal development checks.

## Check tools

- Use the connected GitHub plugin and `gh` for repository work. Run `gh auth status --hostname github.com` if a GitHub operation needs authentication.
- Use the Superpowers skills available to the session. Keep the repository rules and the assigned role guide in view when applying them.
- For AWS work, check `aws --version` and `codex mcp get aws-api`. Use the AWS API MCP server for read-only requests. Use the project's authorized profile and release steps for deployments.
- Before an AWS stack deployment, pull the latest `origin/main` into your dedicated worktree and follow `backend/AGENTS.md`. Verify the role and target stack before packaging.
- Start only the services needed by your assignment. Use the role guide to choose the entry point and confirm readiness.
