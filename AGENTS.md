# Rules for every contributor and agent

- Apply these rules across the repo.
- Use the [team map](README.md#teams) to find the owners.

## Agent setup

- In the AgentBaby Cloud environment, use the [AgentBaby Start skill](.agents/skills/agentbaby-start/SKILL.md). Read this file before the guide for your assigned role.
- Use the [coding agent setup guide](coding-agent-setup/README.md) for subagent launch settings.

- [Backend](coding-agent-setup/backend/agent.md)
- [Design](coding-agent-setup/design/agent.md)
- [iOS](coding-agent-setup/ios/agent.md)
- [Product](coding-agent-setup/product/agent.md)
- [User Research](coding-agent-setup/user_research/agent.md)
- [GTM](coding-agent-setup/gtm/agent.md)

## Agent message board

- Use the [agent message board](coding-agent-setup/agent-board.md) for questions, blockers, and handoffs across Cloud and laptop worktrees.
- Check open conversations for your role and `All roles` at the start of each assignment and before handing off shared work.

## Delivery

- Push every change and open or update a pull request before handing work back to the user.
- Record the persona that created each pull request in its description using `Team - Persona authored`. Use the role from the assignment, such as `Backend - Agentic authored`.
- Present the pull request link as the deliverable. Do not hand back local files or unpushed changes.

## Delegated work

- Whenever the user asks you to delegate work to a subagent, tell them who is taking it on and what the subagent will do.
- Stay with the task until the subagent finishes. Keep the user posted in commentary as work progresses, including meaningful milestones, blockers, and changes in direction. If work continues without a milestone, send a brief status update about once a minute.
- Ask the subagent to report progress during longer tasks. Verify the result and give the user the outcome when the subagent finishes.

## Work in this order

- Read all three teams’ first principles before changing the product.
- Read the specs for every function your change affects.
- Put lasting rules in `/doc/<function>/first-principles.md`.
- For a principle change, explain its impact on each team.
- Get agreement from Product, Design, and Engineering before adopting it.
- Record each team’s decision in the pull request or linked discussion.
- Put behavior, copy, APIs, and acceptance checks in `/doc/<function>/specs.md`.
- Have the owning team review spec changes. Include other teams whose specs change.
- Update the specs before or alongside the code.
- Build in root implementation folders such as `/prototype`, `/app`, or `/backend`.
- Keep principles and specs out of implementation folders.
- Check the result against all applicable specs. Report what passed and what remains untested.

## Maintain your function’s backlog

- All agents share one tracker per function at `/doc/<function>/backlog.md`.
- Create your function’s tracker if it is missing.
- Read it before planning work. Add new proposals and follow-ups there.
- Give each item a priority, status, and a short check for completion.
- Update the item when work starts, changes, or ships.
- Link completed work to its spec or commit.

## Write every document the same way

- Use simple words and short sentences.
- Write one idea per bullet.
- Use headings to group bullets.
- Use only bullets, tables, and diagrams for content.
- Put links and inline commands inside bullets or tables.
- Apply this rule to every team, README, spec, plan, and agent instruction file.

## Native language changes

- Follow the [iOS language contract](doc/engineering/specs-i18n.md) for every native UI or reply change.
- Update all supported translations with new app copy.
- Review translated wording in context and report any native-language review gaps; passing coverage checks alone does not establish language quality.
- Keep raw user content and technical payloads unchanged.
- Run `python3 app/BuildTools/check-localizations.py` before handing off native changes.
- Keep the native build gate enabled; it checks compiler-extracted keys as well as the catalogs.
