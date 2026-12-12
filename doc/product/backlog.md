# Product backlog

- **P1 · Babycare persona and research · Documentation complete; review pending.** Product — Babycare specialist owns the [role guide](<../../coding-agent-setup/product/babycare specialist/agent.md>) and [research report](../../user_research/babycare-research.md). Completion check: the PR includes a source register, record semantics, caregiving recommendations, repository findings, and proposed evaluations. Runtime and clinical validation remain unperformed.

- **P0 · Urgent human-help routing · Proposed.** Product, iOS/Engineering, Design, a qualified pediatric reviewer, and counsel own their respective decisions. Completion check: adopted specs define regional urgency and exact age boundaries; synthetic and device checks verify reviewed contact access with guidance off, offline, and during mixed requests. [Evidence and unresolved decisions](../../user_research/babycare-research.md#temperature-and-illness-urgency-must-be-explicit)

- **P0 · Milk handling and feeding context · Proposed.** Product and Engineering own scope and data meaning; the Babycare specialist and pediatric reviewer own content review. Completion check: before automatic expiry advice, approved specs distinguish preparation, feeding start, full thaw, warming, unknown conditions, regional powder rules, and higher-risk infants; fixed-clock cases pass. [Milk handling research](../../user_research/babycare-research.md#milk-handling-track-each-clock-explicitly)

- **P0 · Clinical source admission and offline content · Proposed.** Product owns source policy; pediatric reviewers own clinical applicability; Engineering owns packaging and withdrawal. Completion check: decide how public guidance fits the reviewed-book policy; approve content by region, age, and risk; verify source withdrawal and offline help without enabling unapproved guidance. [Source differences](../../user_research/babycare-research.md#source-differences-and-unresolved-clinical-decisions)

- **P0 · Caregiving response evaluations · Proposed.** ML Engineering, iOS/Engineering, and the Babycare specialist own the evaluation set and app assertions. Completion check: reviewed urgency, unsafe advice, invented dose, record meaning, guidance-off, and offline cases pass; injected unsafe actions fail safely; no severe failure is hidden by an average score. [Proposed verification](../../user_research/babycare-research.md#proposed-verification-before-enabling-guidance)

- **P1 · Attributed concerns and handoff limits · Proposed.** Product and Design own behavior; Engineering owns ledger and snapshot integrity. Completion check: approved specs and synthetic scenarios distinguish reported concerns, current clinical plans, missing amounts, stale sync, and historical snapshots from observed health or complete care. [Reporting research](../../user_research/babycare-research.md#useful-shift-and-daily-reports)

- **P0 · Caregiving guidance waiver · Spec complete.** Product owns acceptance criteria. Counsel owns waiver approval. Verify guest and offline acknowledgment, tracking after decline or skip, and guidance suppression across surfaces and version changes before release. [Story and acceptance checks](specs.md#p0--opt-in-to-caregiving-guidance)

- **P0 · Floating prompts while entering care · Spec complete.** Verify prompt updates during typing and dictation, explicit conflict resolution, and one confirmed write on retry. [Story and acceptance check](specs.md#floating-prompts-while-entering-care)

- **P1 · Newborn care tutorials · Spec complete.** Verify how-to intent, publisher attribution, and playback and written fallbacks. [Story and acceptance check](specs.md#p1--newborn-care-tutorials)

- **P1 · Implemented · Local sample care reset.** Simulator checks cover sample browsing, reset confirmation, and sending a shared composer draft across tabs. [Native timeline](../design/specs.md#timeline-and-handoffs)
