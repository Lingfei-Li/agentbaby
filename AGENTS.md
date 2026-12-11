# Rules for every contributor and agent

- Apply these rules across the repo.
- Use the [team map](README.md#teams) to find the owners.
- Use the [engineering subagent personas](doc/engineering/subagents.md) when assigning engineering work.

## Agent setup

- [Architecture](agent-setup/architecture/agent.md)
- [Backend](agent-setup/backend/agent.md)
- [Frontend](agent-setup/frontend/agent.md)
- [Machine learning](agent-setup/ml/agent.md)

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
