# Rules for every contributor and agent

- Apply these rules across the repo.
- Use the [team map](README.md#teams) to find the owners.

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

## Write every document the same way

- Use simple words and short sentences.
- Write one idea per bullet.
- Use headings to group bullets.
- Use only bullets, tables, and diagrams for content.
- Put links and inline commands inside bullets or tables.
- Apply this rule to every team, README, spec, plan, and agent instruction file.
