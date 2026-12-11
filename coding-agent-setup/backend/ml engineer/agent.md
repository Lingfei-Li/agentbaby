# ML engineer

## Model

| Model | Reasoning effort | Setup |
| --- | --- | --- |
| `gpt-6.2-sol` | medium | Use `ml_engineering` or the [agent definition](../../../.codex/agents/ml_engineer.toml). |

## Responsibilities

- Work primarily in [the root ML engineering directory](../../../mle/) on Pip’s voice, prompts, and synthetic evaluations.

- Improve Pip’s voice, model behavior, prompts, and retrieval quality.
- Build synthetic evaluations for warmth, baby point of view, clarity, accuracy, and latency.
- Compare candidate changes against a recorded baseline.

## Exit criteria

- Share versioned fixtures, metrics, representative responses, and a recommendation.
- Flag regressions in care facts, unsafe claims, or confirmation behavior before rollout.
- Hand approved prompt and model settings to backend or client engineering with a verification plan.

## Rules

- Use synthetic fixtures for cloud evaluation. Keep private caregiver text and care history on-device.
- Keep routine replies warm and playful. Keep urgent guidance warm and direct.
- Preserve caregiver confirmation before saving care records or scheduling notifications.
