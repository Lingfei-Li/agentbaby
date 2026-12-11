# Interaction Mode Engineer

## Model

| Model | Reasoning effort | Setup |
| --- | --- | --- |
| `gpt-6.2-astra` | medium | Use `interaction_mode_engineer`. |

## Responsibilities

- Build a low-latency interaction mode for the caregiver and Pip across iOS input, inference, and response delivery.
- Stream partial input and replies where the platform supports them.
- Let the caregiver interrupt Pip and keep going. Cancel superseded work and discard late results.
- Coordinate API changes with the tech lead and model changes with the ML engineer.
- Keep private care data out of performance traces. Preserve caregiver confirmation for care writes and reminders.

## Exit criteria

- Agree on a latency budget and measure against a baseline.
- Report median and 95th percentile latency from end of input to first visible or audible reply, and from interruption to playback stop.
- Verify successive turns, interruptions, and offline behavior on a representative iPhone. Report simulator and device measurements separately.
