# ABG–VBG: incremental prognostic information — implementation planning packet

This packet records the original exploratory proposal. The [implemented supplemental workbook](../../Code%20Drafts/ABG-VBG-incremental-prognostic-information.qmd) and its [execution instructions](../../README.md#incremental-prognostic-information-supplement) reflect the subsequent investigator decisions on the primary target, recorded mortality convention, and verified chemistry.

The [current execution plan](pre-run-analysis-plan.md) specifies 16 encounter-window primary comparisons, one fractional v3 mortality endpoint and eight IPW Value sensitivities. The bicarbonate task is an availability audit. The three ticket documents below preserve the exploratory designs.

## Scientific objective

Separate the information provided by routine clinical data, the observation process (whether and which blood gas was obtained), and the numerical pCO2 result. Quantify the update in predicted event probability and the contribution of independent serum bicarbonate. This is a predictive/descriptive question, not an effect of ordering a test, revealing a result, or changing pCO2.

Motivation: the selective diagnostic escalation framework in Vračar et al. (user-supplied reference: https://doi.org/10.1016/j.ijmedinf.2026.106831; abstract-level appraisal only) and the distinction between prediction and signal recovery in https://arxiv.org/abs/2612.00647. Neither paper is necessary to derive the nested conditional-probability and proper-score estimands below. Do not claim the proposed analyses reproduce either paper.

## Tickets (execute in order, after plan review)

| Ticket | Scope | Depends on |
| --- | --- | --- |
| [01 — Decompose prognostic information](01-information-decomposition.md) | Cohort/feature audit, new workbook, shared prediction infrastructure, proper-score decomposition | This plan |
| [02 — Probability updates and conditional likelihood ratios](02-probability-updates-likelihood-ratios.md) | Patient-level and standardized result-dependent probability/odds updates | 01 |
| [03 — Serum bicarbonate and gas information sequences](03-bicarbonate-information-sequences.md) | Incremental contribution and overlap of independent routine chemistry and gas measurements | 01, 02 for plotting conventions |

Do not implement a signal recovery coefficient, a diagnostic escalation algorithm, a capacity-constrained policy, or a treatment-effect analysis as part of these tickets. No full-data run is authorized by this planning packet.

## Repository boundaries (non-negotiable)

- Baseline reviewed: main commit 6fd5e70eba0202f265813c084e05a2d9b8a88f96; canonical notebook blob 81ae901fc7954a038ffe4b9ec1462470aca16e2c. Read [AGENTS.MD](../../AGENTS.MD), [DATA_ACCESS.md](../../DATA_ACCESS.md), [PROVENANCE.md](../../PROVENANCE.md), [README.md](../../README.md), and [WORKLOG.md](../../WORKLOG.md).
- Preserve `Code Drafts/ABG-VBG-analysis.qmd` byte-for-byte, its existing render wrapper, release/tag v0.1.0, existing tables/figures, and all contents of the existing `Results/` directory. Do not rerender or source/execute the canonical notebook. It is the manuscript-supporting version.
- Proposed new tracked workbook: `Code Drafts/ABG-VBG-incremental-prognostic-information.qmd` (Quarto Markdown, consistent with AGENTS.MD). Keep all essential analysis, figure and table code self-contained in this one new QMD. Reuse verified logic by adapting only the necessary data import, normalization, phenotype and timing helpers; cite source locations and document any deliberate departures. Do not copy the 34,000-line notebook wholesale.
- Proposed new isolated output root: `Results-incremental-prognostic-information/` (add an anchored Git ignore rule before generating anything). Use run-specific child directories, a private scratch/cache directory, separate PDF/TeX/Quarto intermediates, and an independent lock. Guard against path aliasing/symlinks and accidental writes to the canonical output tree. Existing scripts/render_pdf.sh hard-codes Results/ and archives prior artifacts; merely passing the new QMD is unsafe. Propose a dedicated minimal render wrapper (e.g., scripts/render_incremental_prognostic.sh) that never invokes canonical cleanup/postflight/export logic. Prefer one canonical render path for the new workbook. Confirm ignore rules cover all new generated files, including knit intermediates and any HTML companion assets.
- Follow R >=4.3, renv and project conventions; use $r-core and $r-ecosystem (and $r-extensions only when needed). Prefer already locked dependencies, base R logistic regression with natural splines, and ggplot2. No install.packages() in committed code; justify dependencies and show snapshot command for approval, do not snapshot automatically. Avoid changing DESCRIPTION/renv.lock unless a reviewed implementation genuinely requires it.
- Restricted input is local data/full_db.dta; local codebook is governed. Inspect only in an approved environment. Do not upload, commit, or expose source values/IDs, private codebooks, row-level predictions, patient fold assignments, logs, checkpoints, or unscreened aggregate outputs. Do not put real examples into fixtures. Apply existing disclosure/small-cell policy to any externally distributed aggregates and document suppression; do not suppress internally in a way that distorts computation.
- Append implementation history in an appropriately segregated worklog or subsection, clearly distinguished from the initial-submission provenance. No automatic release, no direct writes to main, no alteration of historical artifacts.

## Shared statistical contract

Unit: encounter, with patient-level resampling and splits when IDs exist. Define a target distribution and risk window separately for each analysis and endpoint. Primary descriptive target is the canonical eligible ED/inpatient encounters, not all US patients. Secondary within-modality target is encounters with an observed value for the specified gas. No requirement for both gases for within-modality analysis; common paired/overlap analysis is a different target.

Endpoints from the canonical source: imv_proc, niv_proc, hypercap_resp_failure, death_60d. Propose 60-day mortality as primary clinical endpoint; retain the others as secondary/descriptive. Verify source definition, follow-up capture, event coding and timing before use; unknown is not automatically no event. For diagnosis coding, assess whether the gas is incorporated in the outcome. Separate predictive validity from documentation and care-process associations.

Define two tracks, not interchangeable:
1. Encounter-level descriptive information decomposition: recorded test status and encounter-window measurements associated with recorded outcomes. Valid as descriptive even if exact order/result time is unavailable; no real-time prediction claims.
2. Temporally defensible landmark analysis if available: fix a clinical decision time, eligibility/risk set, follow-up horizon and information availability before examining effects. Compare all nested information sets on the same people and same outcome horizon. A result-time landmark can assess information update among patients still at risk at result time but is not the same target as a prediction at ordering. For a cohort-wide comparison use a common prespecified landmark including untested encounters, not individualized gas times for tested and admission for untested. Use strictly prior features for before-result models. Never include later gas ordering, lab results, ventilation or codes in earlier information sets. If timestamps only support date resolution, treat same-day ordering as unknown; use strictly ordered sensitivity analyses or label the comparison descriptive. Do not invent collection times or follow-up. If a new horizon cannot be validated, report the reason and keep the descriptive endpoint distinct.

T = testing status (neither, ABG only, VBG only, both; at the landmark if temporal). Verify whether has_abg/has_vbg represent orders, completed testing, or coded events. R = numerical result availability conditional on T; distinguish an ordered/completed test with missing numeric value from no test. C = routine data available at that stage, including explicit availability indicators for routine tests where relevant. X_obs = measured arterial/venous pCO2 only when actually observed. T and R are predictive information, not causal adjustment. Distinguish incremental value of observing that a result exists from value of its numerical content.

For all nested comparisons: use identical held-out rows, outcome definitions, split membership, and evaluation weights (default unweighted encounter-average). Fit fold-specific preprocessing, missing-data handling, splines/knots, feature selection, tuning and calibration on training data only. No canonical completed MICE datasets or outcome-informed imputation reused for prediction. No imputed gas in result-aware models. If the same patient appears multiple times, keep all encounters together. If a patient identifier is absent, verify whether the extract contains one encounter per patient; otherwise no claims of patient-independent validation, no silently substituting source row as patient ID. Document limits and propose an approved extract/holdout or strictly exploratory fallback. Record how site/region and calendar-time generalization can be assessed with available fields.

Evaluate paired out-of-sample predictions with Brier loss primary, log loss and calibration secondary, discrimination (AUROC/AUPRC) supportive. Distinguish performance of fitted learning procedures from oracle conditional-mean estimands; finite-model validation does not automatically deliver efficient inference for the latter. Never force positive gains or interpret nested-model gain as causal. Report uncertainty for paired contrasts, respecting clustering and fitting variability. Full patient bootstrap with model refitting is preferred if feasible; otherwise propose an independent held-out evaluation with conditional-on-trained-model uncertainty, or a justified cross-fit influence-function approach with explicit assumptions. Bootstrapping frozen out-of-fold predictions is not full pipeline uncertainty; no treating folds as independent replicates. Predeclare the validation/inference target and interval method before full run.

## Codex Plan Mode adjudication

Read all three tickets together before editing. Produce a unified proposed implementation plan with:
- precise source-to-feature mapping, timing and missingness evidence; a table of endpoints and risk sets;
- chosen primary target(s), weights and denominator, temporal fallback, split strategy, preprocessing, model family, calibration and inference approach;
- a model registry, comparison matrix, artifact names, isolated path/lock strategy and estimated runtime/memory strategy;
- explicit decisions categorized as (a) verified and implementable, (b) provisional default with rationale, (c) blocked pending local evidence, or (d) needs investigator approval;
- test plan, synthetic analytic truth checks, leakage checks, 1% pilot and a staged full-run proposal.

Resolve technical uncertainties by inspecting repository/local schema where authorized. Escalate substantive estimand changes, unavailable timing/identifiers, unverified outcome capture, or major runtime/dependency changes; do not silently redefine the scientific question. If governed data cannot be accessed, deliver a source-only plan and mark empirical feasibility unverified. Do not fabricate counts. In Plan Mode do not edit or execute analyses; wait for approval to implement.

## Common definition of done (after approval to implement)

New QMD renders top-to-bottom in a fresh session, with a synthetic fixture and then a patient-aware 1% governed pilot if authorized. All requested tables/figures have stable names, captions, target labels and aggregate QC. Test cases establish isolation of canonical source and outputs before/after render, fold leakage prevention, and numerical identities. Full run requires separate explicit approval after pilot; report PASS/WARN/BLOCKED/NOT_RUN by component, and list any scientific claim downgraded due to data limits. No automatic manuscript change.
