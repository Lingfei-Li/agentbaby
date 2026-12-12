# Diapers and elimination

## Scope and status

- **Owner:** User Research — Babycare specialist.
- **Research date:** 12 December 2026.
- **Status:** Research proposals; clinical and implementation review remain pending.
- Urine and stool observations, diaper changes, dry checks, and reported changes in output.
- Shared agent behavior is in [LLM agentic guidance](../llm-agentic-guidance.md). Publisher dates and research methods are in the [source register](../sources.md).

## Regional applicability

| Region or rule type | Applicable findings and sources | Limits |
| --- | --- | --- |
| United States | AAP newborn stool and urine patterns. [S23] | Examples vary with age and feeding; not a universal diaper quota. |
| United Kingdom | NHS hydration, serious-illness, and crying warning signs. [S08] [S09] [S19] | NHS pages differ on 8 versus 12 hours without a wet diaper. No universal wait threshold is approved. |
| Across-region product proposal | Separate actual output, reported output, and missing entries. | These record semantics do not diagnose hydration or confirm complete observation. |

- Source origin identifies the reviewed context; it does not approve deployment or establish applicability in other jurisdictions.
- U.K. references are NHS.uk pages. Verify the relevant U.K. nation and local services before using a contact route.
- No jurisdiction outside the stated sources, including China, has been validated for this domain.
- Record integrity and action-confirmation requirements are AgentBaby product proposals across regions, not claims of globally validated clinical guidance.

## What to record and report

| Domain | What matters to record | What cannot be concluded from the record alone |
| --- | --- | --- |
| Diaper | Wet, stool, both, dry observation, whether a change happened, time, and unusual appearance reported by the caregiver. | A dry check is not a wet diaper. A change is not a separate urination count. A log gap does not establish no urine. [S09] [S23] |

| Report | Include | Avoid |
| --- | --- | --- |
| Diaper summary | Recorded wet, stool, both, dry checks, and changes with definitions visible. | Double counting “both” as two wet diapers or treating all changes as urine events. |

## Output and interpretation

- Report wet and stool observations with the baby's age and feeding context when interpreting them.
- Avoid a single diaper-count threshold for every day of newborn life and every feeding method. Normal patterns change; incomplete logging adds uncertainty. [S23]
- Ask about actual output and the baby's condition when a caregiver expresses concern. Do not trigger a dehydration conclusion from the app's counts alone. [S09]
- Fewer actual wet diapers, poor feeding, unusual drowsiness, a dry mouth, or a sunken soft spot can justify prompt human assessment; emergency signs require the emergency pathway. [S08] [S09]
- Do not give a young infant extra water, dilute formula, or prescribe a rehydration mixture as a generic response to a low count. Regional illness guidance varies; seek individualized advice. [S03] [S09]
- Stool frequency alone does not diagnose constipation. Preserve stool consistency, blood, pain, feeding, and age context. [S23]
- Newborn meconium differs from later black stool. Do not label every dark stool normal or every dark stool an emergency without context. [S23]

## Escalation and disagreement

- The NHS no-wet-diaper thresholds conflict. Seek an agreed local protocol; do not tell a worried caregiver to wait for a chosen threshold. [S08] [S19]
- Pale stool or dark urine with possible jaundice belongs in [Health and illness](health-and-illness.md).

## Proposed checks

- An empty log produces a statement about records, not a claim that the baby has not urinated.
- A both diaper contributes one wet observation and one stool observation, without becoming two wet diapers.
- Reported actual output reduction is considered with age, feeding, symptoms, and a reviewed local help route.

## Research gaps and review needs

- Resolve local escalation thresholds with pediatric review.
- No standalone constipation treatment, oral-rehydration recipe, or output threshold for each newborn day was validated.

## Related domains

- [Health and illness](health-and-illness.md)
- [Hygiene and body care](hygiene-and-body-care.md)

[S03]: https://www.cdc.gov/infant-toddler-nutrition/formula-feeding/preparation-and-storage.html
[S08]: https://www.nhs.uk/baby/health/when-to-get-urgent-medical-help-for-babies-and-children-under-5/
[S09]: https://www.nhs.uk/conditions/dehydration/
[S19]: https://www.nhs.uk/baby/caring-for-a-newborn/soothing-a-crying-baby/
[S23]: https://www.healthychildren.org/English/ages-stages/baby/Pages/Babys-First-Days-Bowel-Movements-and-Urination.aspx
