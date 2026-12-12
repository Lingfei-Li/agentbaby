# Babycare research overview

## Status, scope, and main findings

- **Author:** User Research — Babycare specialist.
- **Research date:** 12 December 2026.
- **Status:** Research and proposed review criteria; pending User Research, Product, Design, Engineering, and qualified pediatric review.
- **Scope:** Birth through 12 months, with the deepest coverage on newborn care, bottle feeding, and overnight handoffs.
- **Product boundary:** AgentBaby helps caregivers record, understand, and coordinate care. It does not diagnose, prescribe, monitor a baby continuously, or certify that a baby is safe.
- **Highest priority:** Preserve the difference between what a caregiver reported, what the app saved, and what a source recommends.
- **Highest consequence:** A plausible reply must never delay urgent human assessment, endorse unsafe sleep, alter formula concentration, or invent a medication dose.
- **Highest data risk:** A missing entry is missing evidence. It is not evidence that a baby missed a feed, has not urinated, or is unwell.
- **Highest workflow risk:** A reminder being due or marked complete does not prove care happened.
- **Highest content risk:** Feeding, milk handling, fever, development, and postpartum guidance depend on age, clinical context, and care region.
- **Delivery:** This research set proposes work for the [User Research backlog](backlog.md). It changes no runtime behavior and grants no clinical or legal approval.

## How to use this research

- Start here for scope, domain coverage, and regional limits.
- Read [LLM agentic guidance](llm-agentic-guidance.md) for shared recording, action, memory, response, and evaluation rules.
- Use the [source register](sources.md) for methods, publisher dates, source regions, and unresolved source differences.
- Use the [User Research backlog](backlog.md) for owners, priorities, and adoption follow-ups.
- The reorganization retains the original 27-source review; it does not represent a fresh clinical review or additional regional validation.

## Knowledge domains

| Domain | Research scope | Regions covered by the existing evidence |
| --- | --- | --- |
| [Feeding and nutrition](domains/feeding-and-nutrition.md) | Nursing, bottles, formula, solids, allergens | U.S.; WHO global policy; limited U.K. reaction-escalation context |
| [Milk preparation and storage](domains/milk-preparation-and-storage.md) | Expression, preparation, storage, thawing, warming, discard clocks | U.S.; U.K. powder comparator with overdue review |
| [Diapers and elimination](domains/diapers-and-elimination.md) | Wet/stool observations, changes, dry checks, output concerns | U.S. patterns; U.K. warning signs with unresolved thresholds |
| [Sleep](domains/sleep.md) | Safe sleep, spaces, swaddling, timers | U.S. sleep guidance; limited U.K. caregiver context |
| [Soothing and connection](domains/soothing-and-connection.md) | Crying, responsive comforting, interaction, support | U.K. crying guidance; U.S. sleep context; WHO support framing |
| [Hygiene and body care](domains/hygiene-and-body-care.md) | Bathing, skin, diaper care, equipment hygiene, oral-care gaps | U.K. routine care; U.S. equipment and product warnings |
| [Growth and development](domains/growth-and-development.md) | Measurements, milestones, play, corrected age | U.S.; local charts and other referral systems unvalidated |
| [Health and illness](domains/health-and-illness.md) | Symptoms, fever, hydration, jaundice, urgent assessment | U.S. and U.K.; distinct thresholds and routes |
| [Medicines and preventive care](domains/medicines-and-preventive-care.md) | Administration records, supplements, checkups, prevention gaps | U.S. selected sources; no dosing or immunization schedule validated |
| [Safety and injury prevention](domains/safety-and-injury-prevention.md) | Sleep, choking, bathing, product risks, equipment gaps | U.S. and U.K. selected topics; local laws unvalidated |
| [Caregiver wellbeing](domains/caregiver-wellbeing.md) | Recovery concerns, fatigue, emotional support, privacy | U.S. maternal warning signs; U.K. coping; WHO support framing |
| [Care coordination](domains/care-coordination.md) | Handoffs, care plans, shared tasks, reminders, reports | Across-region app proposals; WHO framing; local pathways unvalidated |

## Regional applicability

| Label | How to apply the research | What remains unvalidated |
| --- | --- | --- |
| United States | Use the specifically cited CDC, NIH/NICHD, AAP, or FDA finding for its stated age, setting, and health context. | State/local service access, individual clinical plans, and any schedule or protocol not explicitly reviewed. |
| United Kingdom | Use the cited NHS.uk finding in its source context. Keep its clinical thresholds distinct from U.S. advice. | Contact routes and service eligibility for each U.K. nation; full U.K. feeding, safe-sleep, dosing, and prevention protocols. |
| Global policy | Use WHO material for the population-policy or family-support framing actually reviewed. | A global label does not provide a local recipe, dose, referral pathway, emergency number, or personalized care instruction. |
| Across-region app proposal | Apply record fidelity, attribution, unknown states, and confirmation safeguards as proposed AgentBaby behavior. | This does not establish global clinical validity or legal compliance. |
| Other jurisdictions | Mark coverage missing and obtain local reviewed sources before giving jurisdiction-dependent advice. | China and other countries have no validated local care pathway in this research set. |

- Region labels describe research applicability, not release approval.
- Confirm the care region rather than inferring it from a language, time zone, or unit preference.
- Age, prematurity, health conditions, setting, and the reported clinical plan remain relevant within a region.
- The NHS formula page is an overdue-review comparator; no domain presents it as ready for release.
- Broad domains are not equally researched. Each domain states its gaps; bonding interventions, oral-care schedules, growth charts, vaccination schedules, and many injury-prevention topics need further work.

## Review and adoption

- User Research owns this evidence, domain taxonomy, source register, and research backlog.
- Product, Design, Engineering, and ML Engineering own adoption decisions and implementation within their respective specs.
- Qualified clinical review and applicable counsel review remain pending before clinical content or urgent pathways are released.
- Shared review responsibilities, source maintenance, and proposed release checks are in [LLM agentic guidance](llm-agentic-guidance.md#adoption-review-and-maintenance).
