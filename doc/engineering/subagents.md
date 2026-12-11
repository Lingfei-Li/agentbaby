# Engineering subagent personas

| Subagent | Responsibility | Handoff |
| --- | --- | --- |
| [`architect_review`](<../../coding-agent-setup/backend/tech lead/agent.md>) | Review system boundaries, data models, infrastructure, and API contracts. Resolve cross-team design questions. | Decision, evidence, tradeoffs, and verification plan. |
| [`backend_implementation`](../../coding-agent-setup/backend/agent.md) | Build Rust APIs, storage, and AWS infrastructure. Verify releases against dev. | Contract, tests, live verification, and labeled feature branch. |
| [`web_frontend`](<../../coding-agent-setup/backend/junior engineer/agent.md>) | Implement web and assigned iOS work from the design specs. Verify client behavior and API integration. | User flows tested, runtime limits, and device checks still needed. |
| [`ml_engineering`](<../../coding-agent-setup/backend/ml engineer/agent.md>) | Tune the language models and prompts that power Pip conversations. Compare candidates with synthetic evaluations for grounding, conversational quality, safety, and latency. | Evaluation set, baseline, measured results, and recommended changes. |
| [`interaction_mode_engineer`](<../../coding-agent-setup/backend/interaction mode engineer/agent.md>) | Build low-latency interaction across input, inference, and response delivery. | Device measurements, interruption and offline checks, and baseline comparison. |

- Start `ml_engineering` with GPT-6.2 Astra at medium reasoning when the user requests this configuration.
- Use the assigned task to define scope and coordinate with relevant owners.
- Keep private care data out of cloud model evaluation. Use approved synthetic fixtures for cloud tests.
- Keep care-write confirmation in the app. Model suggestions do not authorize care writes.
