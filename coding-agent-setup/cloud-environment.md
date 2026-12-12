# AgentBaby Cloud environment

- Use the saved `agentbaby` environment. It was previously named `littlewise` and still mounts `Lingfei-Li/agentbaby` at `/workspace/littlewise` from `main`.
- The [install script](../tools/install-agentbaby-cloud) installs AWS CLI v2 and the AWS API MCP server in the Cloud user's local directories. It checks the base image's GitHub CLI and registers the MCP server with Codex.
- GitHub and Superpowers are workspace plugins. Keep them enabled for the account launching Cloud tasks. Use the existing GitHub connection for repository access.
- Supply AWS access through the environment's approved identity or the profile in the [backend deployment guide](../backend/AGENTS.md). Install and validate the tools before adding AWS credentials.

## Save the environment setup

| Setting | Value |
| --- | --- |
| Repository | `Lingfei-Li/agentbaby`, branch `main`, mount `littlewise` |
| Install script | `bash /workspace/littlewise/tools/install-agentbaby-cloud` |
| Start skill | Contents of [AgentBaby Start](../.agents/skills/agentbaby-start/SKILL.md) |

- In Codex, open **Settings → Codex Cloud → Environments**, choose **Edit** for `agentbaby`, and apply the fields above once the files are available on `main`.
- Run the install script in the setup environment. Save the draft and select **Republish** so new tasks start from the prepared files.
- Start a new task in `agentbaby` and name its role. Check that the agent opens `AGENTS.md` before the role's `agent.md`, works from its own worktree, and sees the expected tools.
- Run `aws --version`, `codex mcp get aws-api`, and `gh --version` in the new task. Check GitHub and Superpowers in the workspace plugin list. Use an authorized AWS identity for live AWS requests.
