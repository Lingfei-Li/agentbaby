# Design agent setup

| Subagent | Persona | Model and reasoning | Configuration |
| --- | --- | --- | --- |
| Junior Designer | Practical, detail-oriented prototype implementer | Sol (`gpt-6.2-sol`), medium | [Agent definition](../../.codex/agents/junior_designer.toml) |
| Principal Designer | Senior designer who uses industry experience and judgment to refine caregiver workflows | Sol (`gpt-6.2-sol`), medium | [Agent definition](../../.codex/agents/principal_designer.toml) |

## Roles

- [Junior designer](<junior designer/agent.md>)
- [Principal designer](<principal designer/agent.md>)
- [iOS design engineer](../../ios/design_eng/agent.md) owns native component consistency and checks the iOS app against shared Design specs.

## How they work together

- The Design Lead assigns scope, resolves design decisions, and coordinates shared releases.
- Agree on file ownership before editing. Coordinate changes when both agents need the same file.
- Update the design spec and backlog as work progresses. [Specs](../../doc/design/specs.md) · [Backlog](../../doc/design/backlog.md)
- Test the combined build before publishing. Report what passed and any limits.
- Follow the repo-wide agent rules. [AGENTS.md](../../AGENTS.md)

## Keep the user posted

- When the user asks for a subagent, tell them who is taking the task and what they will do.
- Report milestones and blockers in commentary. If work is still underway without news, give a brief status about once a minute.
- Stay with the task until every assigned subagent finishes. Verify the result and report the outcome.
- Follow the repo-wide [delegated work rule](../../AGENTS.md#delegated-work).

## Finish with a pull request

- Before returning completed work to the user, commit the changes and open or update a pull request.
- Apply this rule to design documents, specs, backlog updates, prototypes, and implementation changes.
- Include the pull request link in the final reply, with verification results and any remaining limits.
