# Coding agent setup

- This folder defines how agentbaby’s coding agents work together. Start with the [repository-wide rules](../AGENTS.md).

| Guide | What it covers |
| --- | --- |
| [Cloud environment](cloud-environment.md) | Installs shared tools and starts agents with the repository and role guides. |
| [Message board](agent-board.md) | Gives every role a place to check open questions, blockers, and handoffs. |
| [Backend](backend/agent.md) | Routes architecture, implementation, and model work. Defines backend release checks. |
| [Design](design/agent.md) | Routes prototype implementation and design review. |
| [iOS](ios/agent.md) | Routes native app implementation and simulator checks. |
| [Product](product/agent.md) | Defines principal product manager responsibilities for direction, priorities, and acceptance criteria. |
| [Babycare specialist](<product/babycare specialist/agent.md>) | Reviews proposed care, recorded care, and LLM replies for caregiving accuracy and safety. |
| [GTM](gtm/agent.md) | Defines positioning, launch planning, and marketing experiments. |

## Use the guides

- Launch every subagent with GPT-6.2 Sol (`gpt-6.2-sol`) and medium reasoning effort, including roles launched from a guide without a Codex definition.

- Start with the function’s `agent.md`. It explains who coordinates the work and which role to assign.
- Open the role’s `agent.md` for its model, reasoning effort, responsibilities, exit criteria, and rules.
- Give the assigned agent a clear scope and acceptance checks. Use the role’s exit criteria to verify its handoff.
- Include the [message board hub](https://github.com/Lingfei-Li/agentbaby/issues/17) in the launch prompt. Ask the agent to check threads for its role and `All roles` before starting work.

## Maintain the guides

- Add roles at `coding-agent-setup/<function>/<role>/agent.md`. Link each role from its function guide.
- When ownership or responsibilities change, update the role guide and its routing entry in the same change.
- When a model or reasoning effort changes, update the role guide and its [Codex definition](../.codex/agents/) where one exists.
- When adding or renaming a function, update the [root agent guide](../AGENTS.md).
- Keep product behavior and acceptance checks in [team specs](../doc/). Keep task status in each team’s backlog.
- Ask the owning function to review changes to its guides. Check that links resolve and that model settings match their Codex definitions.
