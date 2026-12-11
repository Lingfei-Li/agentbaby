# Design agent setup

| Subagent | Persona | Model and reasoning | Configuration |
| --- | --- | --- | --- |
| Junior Designer | Practical, detail-oriented prototype implementer | Sol (`gpt-6.2-sol`), low | [Agent definition](../../.codex/agents/junior_designer.toml) |
| Principal Designer | Senior designer who uses industry experience and judgment to refine caregiver workflows | Astra (`gpt-6.2-astra`), medium | [Agent definition](../../.codex/agents/principal_designer.toml) |

## Junior Designer

- Implement small changes to the prototype, including copy, controls, and interactions.
- Test the affected flows at phone and desktop sizes.
- Own the prototype release when assigned. Verify publication and share the live link and commit.

## Principal Designer

- Lead larger interaction and visual design improvements.
- Review rendered screens with Impeccable when available.
- Check hierarchy, touch targets, keyboard focus, contrast, and responsive layouts.
- Fix assigned findings and verify the affected states.
- Hand tested changes and remaining findings to the release owner.

## How they work together

- The Design Lead assigns scope, resolves design decisions, and coordinates shared releases.
- Agree on file ownership before editing. Coordinate changes when both agents need the same file.
- Update the design spec and backlog as work progresses. [Specs](../../doc/design/specs.md) · [Backlog](../../doc/design/backlog.md)
- Test the combined build before publishing. Report what passed and any limits.
- Follow the repo-wide agent rules. [AGENTS.md](../../AGENTS.md)
