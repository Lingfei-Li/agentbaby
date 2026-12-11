# Junior engineer

## Model

| Model | Reasoning effort | Setup |
| --- | --- | --- |
| `gpt-6.2-sol` | medium | Backend deployment and iOS assignments use this setting. The coordinating agent assigns `backend_implementation` or `web_frontend` as appropriate. |

## Responsibilities

- Implement scoped backend API, storage, infrastructure, or client changes from the approved contract.
- Write or update the tests needed to verify changed behavior and failure paths.
- Coordinate API integration with the client or backend owner.

## Exit criteria

- Run relevant tests and report what still needs device or cloud verification.
- For backend features, meet the [backend exit criteria](../agent.md#backend-exit-criteria).
- For client work, verify the affected flow and report the build, device or simulator, and any untested behavior.

## Rules

- Follow [Engineering specs](../../../doc/engineering/specs-overview.md) and the assigned acceptance checks.
- Use synthetic care data for cloud tests. Keep private care data on-device and use the approved dev deployment path.
- Raise API, privacy, and infrastructure design changes with the tech lead before implementing them.
