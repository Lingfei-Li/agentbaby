# Pip tool agent plan

- Resolve caregiver intent and choose the right tool in Track. Land this before expanding caregiving guidance or adding proactive execution.
- Use the specialist's distinctions between reported, offered, consumed, planned, scheduled, and unknown care. [Research PR](https://github.com/Lingfei-Li/agentbaby/pull/59) · [Agentic handoff](https://github.com/Lingfei-Li/agentbaby/issues/63)

## First implementation

| Work | Change | Acceptance |
| --- | --- | --- |
| Agent loop | Use a bounded, model-driven loop with a generic inference interface. The model can call a typed tool, ask one focused question, or reply. Return tool results when another decision is needed. | Unfamiliar phrasing works through the same path as known examples. Interruptions stop pending work. |
| Care tools | Offer confirmed feed lookup, logging, correction, and caregiver-set reminders. Keep existing care actions available. Swift validates the fields and target before committing to the local store. | Correct event, amounts, units, time, and reminder state after relaunch. A repeated operation creates one record. An unsupported or failed action produces no success receipt. |
| Caregiving skills | Use paired examples grounded in the specialist's record meanings. Keep approved lookup data and instructions distinct from chat text. | Held-out cases distinguish bottle from direct nursing, a corrected entry from a new one, and upcoming care from completed care. |
| API and document tools | Constrain API tools to a named app capability. Look up bundled app help locally. Add reviewed care sources through the existing content and waiver policy. | A blocked source or unavailable service leaves records unchanged. Only approved sources can support a care recommendation. |
| Verification | Compare the existing Track path and candidate on the same synthetic fixtures. Exercise full Track, the durable store, and offline use. | Report intent, tool and argument accuracy, appropriate clarifications, record effects, and response timing. Count retries and interruptions in the score. |

## Release boundaries

- Keep private caregiver turns, tools, and readable records on-device. Use synthetic data for gateway evaluation. [Privacy contract](specs-overview.md#client-privacy-boundary)
- Keep professional advice behind the applicable approved waiver and reviewed sources. Research documents supply record semantics and test cases. Verify urgent human-help access separately with the owners named in the handoff. [Native guidance availability](../design/specs.md#native-guidance-availability)
- Keep caregivers in control of notification delivery. Confirm a completed save from its actual app result.
- Stage persistent personalization and proactive background work after first-slice evaluation. [Memory plan](specs-memory.md)

## Test cases

- Keep offered 90 mL separate from consumed 60 mL.
- Ask which event the caregiver meant when the phrase could describe nursing, a bottle, or both.
- Resolve “actually, make that 70” against the current editable record. Preserve its identity and unrelated fields.
- Schedule a stated reminder and verify its due time and ID in Timeline after relaunch.
- Check empty history, negation, planned care, unclear timing, unavailable tools, unsupported advice, cancellation, exact retry, and Undo.
- Keep incident variants out of prompt examples when they belong to the held-out cohort. [Regression framework](../../mle/evals/pip-regression-framework.md)
