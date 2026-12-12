# Caregiving sources and regional applicability

## How the research was done

- Read 27 public guidance pages from CDC, NIH/NICHD, the American Academy of Pediatrics through HealthyChildren.org, NHS, WHO, and FDA.
- Read the CDC storage chart linked from the human-milk page to verify temperature conditions and the leftover-milk clock. [S02]
- Followed redirected pages and replaced failed URLs with working publisher URLs before citing them.
- Compared recommendations with the [Product specs](../product/specs.md), [Design specs](../design/specs.md), [Engineering specs](../engineering/specs-overview.md), [memory plan](../engineering/specs-memory.md), and the [app and ML findings](llm-agentic-guidance.md#repository-findings-and-recommended-work).
- Preferred guidelines and public-health recommendations over commercial articles, influencer advice, product marketing, and unsupported model knowledge.
- Used the WHO postnatal guideline's public overview for its family-support framing. The full guideline and its evidence tables were not reviewed. [S17]
- Used a targeted guidance review. This is not a systematic literature review, a formal evidence-certainty assessment, or a clinical validation study.
- Used U.S. and U.K. guidance as explicit regional examples. WHO adds a global policy perspective. No Chinese or other jurisdiction's care pathway was validated.
- Did not infer the family's care region from language, time zone, device location, or repository ownership.
- Recorded publisher dates separately from the retrieval date in the source register. A recent retrieval does not mean a recommendation was recently reviewed.
- Treated source disagreement as a review task. Did not average thresholds or combine incompatible instructions.
- Kept every example synthetic. No family records or private health information were used.

## How to interpret regions

- **United States:** CDC, NIH/NICHD, AAP/HealthyChildren, and FDA findings are recorded in their U.S. source context.
- **United Kingdom:** NHS.uk pages supply the U.K. references in this review. Do not assume a contact route or service is the same across England, Scotland, Wales, and Northern Ireland; nation-specific service routing was not validated here.
- **Global policy:** WHO population guidance and its postnatal overview provide policy or support framing. They are not a fallback for a missing national clinical protocol, emergency contact, dose, or formula recipe.
- **Other jurisdictions:** China and other countries were not locally validated. Absence of local research is a gap, not permission to use a U.S. default.
- **AgentBaby proposals:** Record semantics, attribution, consent, and action-state checks are product safeguards across regions. They are not evidence that clinical guidance or legal requirements were validated globally.
- Confirm care region separately from language, display units, device location, and time zone. Travel can change the relevant current help route without changing historical records.
- Research coverage does not mean an item is approved for release. Publisher date, clinical applicability, review status, and current local services remain separate checks.

## Source differences and unresolved clinical decisions

| Issue | Difference or limitation found | Required resolution before product use |
| --- | --- | --- |
| Powder preparation | CDC distinguishes routine and higher-risk pathways. NHS uses hot-water preparation for routine powder feeds. [S03] [S04] | Separate reviewed regional instructions. Revalidate the NHS page, whose next-review date has passed. |
| Fever age and destination | AAP says 3 months or younger and immediate pediatrician contact. NHS uses under 3 months and an emergency pathway. [S07] [S08] | A reviewer-approved jurisdiction, exact age boundary, method, and destination. Never average them. |
| Actual absence of urine | NHS crying guidance lists no wet diaper in 8 hours among emergency signs; its general under-5 page says 12 hours. [S08] [S19] | Do not implement a universal count-down or tell a worried caregiver to wait. Obtain an agreed regional protocol. |
| Breastfeeding and pacifiers | WHO's population recommendation discourages bottles/teats/pacifiers; NIH's AAP-based safe-sleep page discusses pacifier use after breastfeeding is established. [S01] [S24] | Avoid combining policy statements into an individual instruction. Review feeding method, purpose, and chosen regional source. |
| Teething and temperature | FDA's page mentions “low-grade fever”; AAP explicitly says teething does not cause a true fever. [S07] [S25] | Use precise measured-fever language. Do not let teething explanations suppress fever escalation. |
| Hydration advice | NHS illness guidance includes context-specific extra-water advice; formula guidance warns against dilution. [S03] [S09] | Do not generalize illness advice to routine infant feeding. Use age- and region-reviewed clinical advice. |
| Prematurity | Public home-storage and developmental guidance do not establish a complete preterm clinical pathway. [S02] [S27] | Keep current clinician plans distinct and seek specialist review. |
| Guidance waiver and urgent care | The Product spec permits reviewed human-help contacts with guidance off, while ordinary instructions remain gated. | Verify the exact urgent interaction across Chat, Guide, voice, and offline states with Product, Design, counsel, and pediatric review. |
| Approved source format | Product currently calls for reviewed caregiving books with title, edition, and section. This report uses public guidelines and pages. | Treat these as research references. Product must decide whether to admit reviewed public guidance into the content policy; this report does not silently change it. |

## Source register

- All linked pages below were retrieved and read on **12 December 2026**.
- Dates below are the publisher's displayed date or review/update metadata, not independent verification of guideline currency.
- Summaries are paraphrased. The linked publisher remains the source of record.
- The NHS formula page's next-review date has passed. It is retained as a flagged regional comparator, not represented as ready for release.

| ID | Publisher and source | Date shown | Region | Scope and limit |
| --- | --- | --- | --- | --- |
| S01 | [NIH/NICHD — Ways to Reduce Baby's Risk][S01] | No explicit content-review date found. | United States | U.S., infant sleep through 1 year; AAP-based public guidance, not individualized care. |
| S02 | [CDC — Breast Milk Storage and Preparation][S02] and its [storage chart](https://www.cdc.gov/breastfeeding/pdf/preparation-of-breast-milk_H.pdf). | Page updated 14 Aug 2026; chart has no explicit review date. | United States | U.S. home handling; cites ABM's 2017 full-term-infant protocol. |
| S03 | [CDC — Infant Formula Preparation and Storage][S03] | 14 May 2026. | United States | U.S.; distinguishes routine, higher-risk, and emergency contexts. |
| S04 | [NHS — How to make up baby formula][S04] | Reviewed 31 Aug 2023; next review due 31 Aug 2026. | United Kingdom (NHS.uk) | U.K. powder preparation; stated review overdue at retrieval. |
| S05 | [CDC — How Much and How Often to Breastfeed][S05] | 16 Apr 2026. | United States | U.S., infancy through 24 months; population patterns, not individual targets. |
| S06 | [CDC — How Much and How Often to Feed Infant Formula][S06] | 21 Apr 2026. | United States | U.S., infancy through 24 months; age-dependent examples. |
| S07 | [AAP/HealthyChildren — Fever and Your Baby][S07] | Updated 23 Sep 2025; adapted from 2024 book, 8th edition. | United States | U.S. public fever guidance; not a complete triage protocol. |
| S08 | [NHS — When to get urgent medical help for babies and children under 5][S08] | Reviewed 6 Aug 2026. | United Kingdom (NHS.uk) | U.K., under 5; local services and thresholds do not transfer automatically. |
| S09 | [NHS — Dehydration][S09] | Reviewed 1 May 2026. | United Kingdom (NHS.uk) | U.K., all ages with infant sections; illness-specific hydration advice. |
| S10 | [NHS — Jaundice in babies][S10] | Reviewed 24 Mar 2026. | United Kingdom (NHS.uk) | U.K., newborn jaundice and local escalation. |
| S11 | [CDC — Vitamin D][S11] | 14 Apr 2026. | United States | U.S., infants and young children; no app-generated dosing authorized. |
| S12 | [CDC — When, What, and How to Introduce Solid Foods][S12] | 14 Apr 2026. | United States | U.S.; readiness, complementary feeding, allergy context. |
| S13 | [CDC — Foods and Drinks to Avoid or Limit][S13] | 14 Apr 2026. | United States | U.S., infants and young children; age-specific food/drink cautions. |
| S14 | [CDC — Choking Hazards][S14] | 11 Mar 2026. | United States | U.S.; prevention, not a first-aid protocol. |
| S15 | [CDC — Milestones by 2 Months][S15] | Page date 15 May 2026; metadata updated/reviewed 16 May 2026. | United States | U.S.; observation checklist, not diagnostic screening. |
| S16 | [CDC — Developmental Monitoring and Screening][S16] | 25 Nov 2026. | United States | U.S.; distinguishes monitoring, screening, and referral. |
| S17 | [WHO — Maternal and newborn care for a positive postnatal experience][S17] | Published 30 Mar 2022; corrigendum linked 26 May 2022. | Global policy | Global postnatal guideline; public overview only reviewed here. |
| S18 | [CDC — Urgent Maternal Warning Signs and Symptoms][S18] | 15 May 2024. | United States | Pregnancy and up to a year postpartum; emergency recognition. |
| S19 | [NHS — Soothing a crying baby][S19] | Reviewed 22 Apr 2026. | United Kingdom (NHS.uk) | U.K.; caregiver support and warning signs, with threshold conflict in the conflict register. |
| S20 | [NHS — Washing and bathing your baby][S20] | Reviewed 23 Jul 2024. | United Kingdom (NHS.uk) | U.K.; routine hygiene and bathing supervision. |
| S21 | [NHS — Nappy rash][S21] | Reviewed 28 Aug 2026. | United Kingdom (NHS.uk) | U.K.; basic skin care and when to seek assessment. |
| S22 | [CDC — Choosing an Infant Formula][S22] | 16 Apr 2026. | United States | U.S.; regulated infant formula, not brand selection or individualized treatment. |
| S23 | [AAP/HealthyChildren — Baby's First Days: Bowel Movements & Urination][S23] | Updated 14 Nov 2024; adapted from 2024 book, 8th edition. | United States | Newborn and early infant patterns; do not turn examples into a universal output threshold. |
| S24 | [WHO — Breastfeeding][S24] | No explicit core-text review date found. | Global policy | Global policy overview; not an individualized bottle-feeding plan. |
| S25 | [FDA — Safely Soothing Teething Pain in Infants and Children][S25] | Content current as of 26 Jun 2024. | United States | U.S.; drug/device warnings, not an illness-triage source. |
| S26 | [CDC — About Feeding From a Bottle][S26] | 11 Mar 2026. | United States | U.S.; responsive feeding and equipment safety. |
| S27 | [AAP/HealthyChildren — Your Preemie's Growth & Developmental Milestones][S27] | Updated 24 Sep 2024. | United States | Preterm developmental age; not a general rule for fever or other clinical age thresholds. |

[S01]: https://safetosleep.nichd.nih.gov/reduce-risk/reduce
[S02]: https://www.cdc.gov/breastfeeding/breast-milk-preparation-and-storage/handling-breastmilk.html
[S03]: https://www.cdc.gov/infant-toddler-nutrition/formula-feeding/preparation-and-storage.html
[S04]: https://www.nhs.uk/baby/breastfeeding-and-bottle-feeding/bottle-feeding/making-up-baby-formula/
[S05]: https://www.cdc.gov/infant-toddler-nutrition/breastfeeding/how-much-and-how-often.html
[S06]: https://www.cdc.gov/infant-toddler-nutrition/formula-feeding/how-much-and-how-often.html
[S07]: https://www.healthychildren.org/English/health-issues/conditions/fever/Pages/Fever-and-Your-Baby.aspx
[S08]: https://www.nhs.uk/baby/health/when-to-get-urgent-medical-help-for-babies-and-children-under-5/
[S09]: https://www.nhs.uk/conditions/dehydration/
[S10]: https://www.nhs.uk/conditions/jaundice-in-babies/
[S11]: https://www.cdc.gov/infant-toddler-nutrition/vitamins-minerals/vitamin-d.html
[S12]: https://www.cdc.gov/infant-toddler-nutrition/foods-and-drinks/when-what-and-how-to-introduce-solid-foods.html
[S13]: https://www.cdc.gov/infant-toddler-nutrition/foods-and-drinks/foods-and-drinks-to-avoid-or-limit.html
[S14]: https://www.cdc.gov/infant-toddler-nutrition/foods-and-drinks/choking-hazards.html
[S15]: https://www.cdc.gov/act-early/milestones/2-months.html
[S16]: https://www.cdc.gov/act-early/about/developmental-monitoring-and-screening.html
[S17]: https://www.who.int/publications/i/item/9789240045989
[S18]: https://www.cdc.gov/hearher/maternal-warning-signs/index.html
[S19]: https://www.nhs.uk/baby/caring-for-a-newborn/soothing-a-crying-baby/
[S20]: https://www.nhs.uk/baby/caring-for-a-newborn/washing-and-bathing-your-baby/
[S21]: https://www.nhs.uk/baby/caring-for-a-newborn/nappy-rash/
[S22]: https://www.cdc.gov/infant-toddler-nutrition/formula-feeding/choosing-a-formula.html
[S23]: https://www.healthychildren.org/English/ages-stages/baby/Pages/Babys-First-Days-Bowel-Movements-and-Urination.aspx
[S24]: https://www.who.int/health-topics/breastfeeding
[S25]: https://www.fda.gov/consumers/consumer-updates/safely-soothing-teething-pain-infants-and-children
[S26]: https://www.cdc.gov/infant-toddler-nutrition/bottle-feeding/index.html
[S27]: https://www.healthychildren.org/English/ages-stages/baby/preemie/Pages/Preemie-Milestones.aspx
