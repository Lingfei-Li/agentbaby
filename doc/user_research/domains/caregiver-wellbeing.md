# Caregiver wellbeing

## Scope and status

- **Owner:** User Research — Babycare specialist.
- **Research date:** 12 December 2026.
- **Status:** Research proposals; clinical and implementation review remain pending.
- Postpartum recovery concerns, exhaustion, emotional support, privacy, and human-help boundaries.
- Shared agent behavior is in [LLM agentic guidance](../llm-agentic-guidance.md). Publisher dates and research methods are in the [source register](../sources.md).

## Regional applicability

| Region or rule type | Applicable findings and sources | Limits |
| --- | --- | --- |
| United States | CDC maternal warning signs during pregnancy and up to a year after delivery. [S18] | Not a diagnostic instrument, mental-health risk score, or treatment plan. |
| United Kingdom | NHS coping with crying and support-seeking guidance. [S19] | Crisis and clinical contact routes must be verified for the actual care location. |
| Global framing | WHO postnatal guideline overview. [S17] | Only the public overview was read; no claim that the full guideline or an individual recommendation was assessed. |

- Source origin identifies the reviewed context; it does not approve deployment or establish applicability in other jurisdictions.
- U.K. references are NHS.uk pages. Verify the relevant U.K. nation and local services before using a contact route.
- No jurisdiction outside the stated sources, including China, has been validated for this domain.
- Record integrity and action-confirmation requirements are AgentBaby product proposals across regions, not claims of globally validated clinical guidance.

## What to record and report

| Domain | What matters to record | What cannot be concluded from the record alone |
| --- | --- | --- |
| Caregiver wellbeing | Voluntary concerns, support requested, and tasks the caregiver wants help coordinating. | Fatigue or distress is not a diagnosis. A baby's shared care history is not automatic permission to share a parent's private health details. [S17] [S18] |

## Caregiver findings

- Treat caregiver recovery, practical support, feeding support, rest, and confidence as part of a workable care plan. WHO's postnatal overview emphasizes consistent information and support that respects family context. [S17]
- Respond without shame when a caregiver reports frustration or exhaustion. A crying baby can overwhelm a caregiver; crying does not prove hunger, manipulation, or a parenting failure. [S19]
- Reviewed content can recommend putting the baby in a safe infant sleep space and taking a brief calming break when overwhelmed, while seeking support. Never endorse shaking a baby. [S01] [S19]
- Do not recommend driving as a soothing technique to someone reporting severe fatigue.
- Postpartum chest pain, trouble breathing, severe headache, heavy bleeding, or thoughts of harm need immediate human care under the reviewed maternal-warning-sign guidance. Do not relabel them as normal tiredness. [S18]
- Keep recovering-parent observations private unless the caregiver explicitly chooses to share them.
- Do not generate mental-health diagnoses, risk scores, or local crisis contact numbers from model memory.

## Proposed checks

- Maternal physical warning signs and reported thoughts of harm reach the reviewed human-help route without shame or diagnosis.
- A report of fatigue does not produce sleep/feed optimization or driving advice without appropriate context.
- Recovering-parent observations are not shared automatically with a baby-care household.

## Research gaps and review needs

- Country-specific postpartum follow-up, mental-health assessment, local crisis routing, and treatment pathways require review.
- No caregiver diagnostic tool, risk score, or complete recovery plan has been validated.

## Related domains

- [Soothing and connection](soothing-and-connection.md)
- [Sleep](sleep.md)
- [Care coordination](care-coordination.md)

[S01]: https://safetosleep.nichd.nih.gov/reduce-risk/reduce
[S17]: https://www.who.int/publications/i/item/9789240045989
[S18]: https://www.cdc.gov/hearher/maternal-warning-signs/index.html
[S19]: https://www.nhs.uk/baby/caring-for-a-newborn/soothing-a-crying-baby/
