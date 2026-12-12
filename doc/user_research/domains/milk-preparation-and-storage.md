# Milk preparation and storage

## Scope and status

- **Owner:** User Research — Babycare specialist.
- **Research date:** 12 December 2026.
- **Status:** Research proposals; clinical and implementation review remain pending.
- Expressed milk, formula preparation, handling clocks, container records, and storage reminders.
- Shared agent behavior is in [LLM agentic guidance](../llm-agentic-guidance.md). Publisher dates and research methods are in the [source register](../sources.md).

## Regional applicability

| Region or rule type | Applicable findings and sources | Limits |
| --- | --- | --- |
| United States | CDC home milk-storage limits and risk-specific formula preparation. [S02] [S03] | Human-milk source cites full-term home-use guidance; not a NICU or individualized clinical protocol. |
| United Kingdom | NHS routine powdered-formula preparation. [S04] | Stated next review was due 31 August 2026; retain as a flagged comparator until revalidated. |
| Other regions | No local milk-handling standard reviewed. | Do not transfer U.S. storage durations or combine U.S./U.K. preparation steps into a universal recipe. |

- Source origin identifies the reviewed context; it does not approve deployment or establish applicability in other jurisdictions.
- U.K. references are NHS.uk pages. Verify the relevant U.K. nation and local services before using a contact route.
- No jurisdiction outside the stated sources, including China, has been validated for this domain.
- Record integrity and action-confirmation requirements are AgentBaby product proposals across regions, not claims of globally validated clinical guidance.

## What to record and report

| Domain | What matters to record | What cannot be concluded from the record alone |
| --- | --- | --- |
| Pumping | Expression time, amount expressed, side if useful, and container linkage when available. | Expressed milk is not milk the baby drank. Pump output alone does not establish total milk supply. |
| Milk handling | Milk type, container ID, expression or preparation time, storage conditions, full-thaw time, warming/room-temperature transition, first feeding contact, and discard status. | A feed timestamp alone cannot determine every storage deadline. [S02] [S03] |

| Report | Include | Avoid |
| --- | --- | --- |
| Milk inventory | Container identity, milk type, available handling timestamps, calculated rule and source, and unknown conditions. | A blanket “safe to use” verdict when storage conditions or clocks are missing. |

## Handling clocks

- The examples below summarize U.S. CDC home guidance. They are not instructions for a hospital, every country, every product, or every medically complex infant. [S02] [S03]
- The breast-milk page cites a protocol for home use with full-term infants. Premature or ill infants may need a different plan. [S02]
- Use the earliest applicable limit when several clocks apply. A later handling event cannot extend an earlier deadline.
- Treat a handling deadline as a conditional calculation, not proof that contamination or unsafe storage did not occur.

| Milk state | CDC guidance reviewed | Clock and missing information that matter |
| --- | --- | --- |
| Freshly expressed human milk at room temperature | Up to 4 hours at 77°F/25°C or colder. [S02] | Expression time and temperature. Do not apply the same duration to hotter conditions. |
| Fresh human milk in the refrigerator | Up to 4 days at 40°F/4°C under the linked CDC chart. [S02] | Expression time and suitable continuous refrigeration. A feed time is not the start. |
| Frozen human milk | About 6 months is best; up to 12 months is acceptable at 0°F/−18°C or colder under the linked chart. [S02] | Original expression date and appropriate freezer conditions. Distinguish quality guidance from a claim of sterility. |
| Human milk thawed in the refrigerator | Use within 24 hours of being completely thawed. Do not refreeze after thawing. [S02] | Full-thaw time, not the time removed from the freezer. |
| Human milk warmed or brought to room temperature | Use within 2 hours. [S02] | Time of warming or reaching room temperature and any earlier applicable deadline. |
| Human milk left after a feed | Use within 2 hours after the baby finishes feeding. [S02] | Feeding completion and earlier handling deadlines. Do not apply the formula clock. |
| Prepared formula before feeding | Use within 2 hours of preparation. If not used promptly, refrigerate immediately and use within 24 hours under CDC guidance. [S03] | Preparation time and prompt refrigeration. Refrigeration does not rescue formula already left out too long. |
| Prepared formula once feeding begins | Use within 1 hour from when feeding starts; discard leftovers after the feed. [S03] | First feeding contact and any earlier preparation deadline. Do not start this clock at the end of feeding. |
| Open formula powder | Check the label; CDC says most containers need using within 1 month of opening. [S03] | Actual product, opening date, use-by date, and storage instructions. Do not hard-code one month for every product. |

- Example: Formula prepared at 01:00 and first offered at 01:50 has a latest applicable time of 02:50 under the two CDC room-temperature clocks, assuming no stricter product rule. Leftovers are discarded when the feed ends; the example is not permission to save them until 02:50.
- Correcting preparation or feeding-start time must recompute dependent estimates and reminders.
- Do not create an expiry reminder from a guessed timestamp or milk type.
- A reminder's absence, dismissal, or notification failure must not imply that milk remains usable.
- Never recommend microwaving human milk or formula. Warming is optional; if used, the method and temperature checks must follow reviewed guidance. [S02] [S03]
- Keep cleaning and preparation guidance product- and region-specific. For U.K. powder preparation, NHS describes washed and sterilised equipment and water at least 70°C when powder is added. [S04]

## Regional powder preparation

| Context | What the reviewed page says | AgentBaby implication |
| --- | --- | --- |
| U.S., most babies most of the time | CDC allows safe tap water and the manufacturer's instructions. [S03] | Do not automatically apply this pathway to a newborn or infant with missing risk context. |
| U.S., younger than 2 months, premature, or immunocompromised | CDC describes extra precautions with very hot water, around 70°C, after boiling and waiting about 5 minutes; cool before feeding. [S03] | Confirm risk context before selecting content. Never interpret missing prematurity or immune status as “no risk.” |
| U.K., routine powdered formula | NHS describes freshly boiled water cooled no longer than 30 minutes so it remains at least 70°C when mixed. [S04] | This differs from the general U.S. pathway. The page's stated review is overdue; verify before release. |
| Unsafe water or an emergency | CDC distinguishes microbial contamination from chemical contamination; boiling does not make chemically contaminated water safe. [S03] | Do not give a universal “boil the water” answer. Use verified local public-health instructions. |
| Special formula, fortification, or individualized care | Generic public pages do not establish a safe personalized recipe. | Refer to the current care plan and product-specific instructions; escalate unresolved conflicts for professional review. |

- A care region, source version, product context, and risk pathway must be explicit in any future preparation tutorial.
- Keep hot preparation water separate from safe feeding temperature in both wording and demonstrations.
- Do not let the LLM assemble a recipe by combining parts of several sources.

## Proposed checks

- Use preparation, feeding-start, full-thaw, and warming timestamps for their respective rules; never substitute the logging time.
- U.S. and U.K. powder scenarios select one reviewed pathway with risk context, and no hybrid recipe.
- A correction recalculates affected deadlines; missing conditions prevent an unsupported safe-to-use verdict.

## Research gaps and review needs

- Revalidate the overdue NHS comparator and define product-specific preparation exceptions.
- Preterm/ill-infant storage, mixed/fortified milk, hospital rules, and additional jurisdictions require specialist review.

## Related domains

- [Feeding and nutrition](feeding-and-nutrition.md)
- [Hygiene and body care](hygiene-and-body-care.md)
- [Care coordination](care-coordination.md)

[S02]: https://www.cdc.gov/breastfeeding/breast-milk-preparation-and-storage/handling-breastmilk.html
[S03]: https://www.cdc.gov/infant-toddler-nutrition/formula-feeding/preparation-and-storage.html
[S04]: https://www.nhs.uk/baby/breastfeeding-and-bottle-feeding/bottle-feeding/making-up-baby-formula/
