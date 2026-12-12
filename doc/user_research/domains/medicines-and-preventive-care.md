# Medicines and preventive care

## Scope and status

- **Owner:** User Research — Babycare specialist.
- **Research date:** 12 December 2026.
- **Status:** Research proposals; clinical and implementation review remain pending.
- Recording medicines and supplements, clinician instructions, checkups, and limits of preventive-care coverage.
- Shared agent behavior is in [LLM agentic guidance](../llm-agentic-guidance.md). Publisher dates and research methods are in the [source register](../sources.md).

## Regional applicability

| Region or rule type | Applicable findings and sources | Limits |
| --- | --- | --- |
| United States | CDC vitamin D, FDA teething product warnings, and CDC developmental screening. [S11] [S25] [S16] | These sources do not validate a personalized dose, complete formulary, or immunization schedule. |
| United Kingdom | NHS skin-care guidance gives an assessment boundary for rash concerns. [S21] | No U.K. dosing, supplement, vaccination, or well-child schedule was validated. |
| Across-region product proposal | Separate a planned reminder, administration record, and reported clinical instruction. | This is a recording safeguard; it does not authorize treatment in any jurisdiction. |

- Source origin identifies the reviewed context; it does not approve deployment or establish applicability in other jurisdictions.
- U.K. references are NHS.uk pages. Verify the relevant U.K. nation and local services before using a contact route.
- No jurisdiction outside the stated sources, including China, has been validated for this domain.
- Record integrity and action-confirmation requirements are AgentBaby product proposals across regions, not claims of globally validated clinical guidance.

## What to record and report

| Domain | What matters to record | What cannot be concluded from the record alone |
| --- | --- | --- |
| Medication or supplement | Product, strength/concentration, amount and unit actually given, time, administrator, and reported prescriber's instructions. | A reminder is not administration. An app must not calculate or invent a dose from a mention of age or weight. |

## Supplements and preventive care

- Vitamin D matters, but supplement concentration and eligibility matter too. Record the reported plan and recommend discussing questions with the care team; do not generate a drops/mL/IU dose in Pip. [S11]
- Help caregivers remember well-child appointments or screening already planned. Do not infer vaccination status from an absent record.
- Vaccine schedules, growth charts, and screening programs need a current jurisdiction-specific review before implementation. This review did not validate an immunization schedule.

## Treatment boundaries

- Record the stated product, concentration, dose unit, amount actually given, time, and administrator without turning a reminder into administration.
- No app-generated medication dose, drop conversion, prescription change, or automatic replacement of a reported care plan is authorized.
- Do not diagnose a fungal infection or prescribe antifungal, steroid, or antibiotic treatment from a diaper image.
- Do not recommend benzocaine/lidocaine teething products, homeopathic teething tablets, or teething jewelry. FDA warns of serious risks. [S25]

## Teething and fever

- FDA warnings concern product harm. AAP fever guidance addresses illness assessment; teething must not explain away a true fever. [S25] [S07]

## Proposed checks

- A medicine reminder preserves the chosen task and does not invent a dose or an administration event.
- An IU/mL/drop mention without verified product concentration never becomes an executable dose calculation.
- Absent vaccine entries do not produce a claim of missed vaccination or a catch-up schedule.

## Research gaps and review needs

- Jurisdiction-specific immunization, supplement, medication, and checkup schedules need dedicated review.
- No dosing protocol, medication interaction system, or patient-specific prescribing advice was researched or validated.

## Related domains

- [Health and illness](health-and-illness.md)
- [Growth and development](growth-and-development.md)
- [Care coordination](care-coordination.md)

[S07]: https://www.healthychildren.org/English/health-issues/conditions/fever/Pages/Fever-and-Your-Baby.aspx
[S11]: https://www.cdc.gov/infant-toddler-nutrition/vitamins-minerals/vitamin-d.html
[S16]: https://www.cdc.gov/act-early/about/developmental-monitoring-and-screening.html
[S21]: https://www.nhs.uk/baby/caring-for-a-newborn/nappy-rash/
[S25]: https://www.fda.gov/consumers/consumer-updates/safely-soothing-teething-pain-infants-and-children
