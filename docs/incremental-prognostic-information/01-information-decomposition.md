# Ticket 01 — Decompose prognostic information from routine data, blood gas testing and pCO2 results

Status: proposed; for Codex Plan Mode. Read [shared plan](README.md) first. This ticket creates the independent Quarto workbook and shared analytical infrastructure. Tickets 02 and 03 extend that workbook, not the submitted analysis.

## Question

Among eligible ED/inpatient encounters, how much information about each recorded clinical event is contributed by (i) routinely available clinical information, (ii) whether and which blood gas was obtained, and (iii) the numerical pCO2 result, conditional on the information already available? Among patients with a particular measured gas, what incremental information does its result provide?

## Repository entry points

In the pinned canonical QMD:
- lines 1201–1296 and 17649–17695: cohort flow and overlapping testing strata.
- lines 5078–5140, 5175–5337: data import, eligibility, covars_ps/covars_gbm, adj_core and type normalization.
- lines 5686–5731: death_60d derivation; verify administrative follow-up and pre-index death handling rather than inheriting assumptions uncritically.
- lines 8700 onward: existing MICE excludes gas values from imputation. This is useful design precedent but not a valid ready-made prediction preprocessing object.
- lines 22160 onward and pregas/reverse-timing ticket snapshots: timing-field discovery and conservative covariate definitions.
- lines 14820 onward: patient and encounter identifier candidates and existing clustering diagnostics.
- lines 31865 onward: dual-tested sensitivity analysis; flags are not proof of contemporaneous results.

These are starting points, not verified data availability. Source: https://github.com/reblocke/abg-vbg-project/blob/6fd5e70eba0202f265813c084e05a2d9b8a88f96/Code%20Drafts/ABG-VBG-analysis.qmd

## A. Feasibility and cohort construction

1. Build the new self-contained QMD and separate renderer/output namespace specified in the shared plan. Run no canonical analysis chunks. Inventory the local schema, source extraction grain, unique encounter/patient keys, gas units, numeric plausibility, measurement selection rule (first, maximum, other), testing flags, date/time and order/result fields. Validate whether a single observation per patient exists or whether there are repeats. Document field semantics and temporal evidence; candidate column names are not evidence.
2. Reproduce canonical encounter eligibility, including ambulatory exclusion, and reconcile cohort flow without using existing results as new data. Show counts for testing flags, both flags, both actual observed values, gas-positive flag with missing numeric, numeric with negative flag, unknown flag, chemistry available and outcome known. Explicitly resolve contradictions or quarantine them. Retain missingness categories and reasons, never infer no test from missing numeric alone.
3. Build outcome-specific analytic sets with fixed denominators. Distinguish whole-encounter descriptive outcomes from post-landmark incident outcomes. Verify time ordering for ventilation, censoring/death capture, and the provenance of hypercap_resp_failure; if gas-derived, label the circularity and do not use it as independent validation. If 60-day mortality is encounter-anchored and only recorded death is available, label recorded mortality and audit opportunity for 60 days of ascertainment.
4. Create a feature manifest. Start from demographics, chronic comorbidities and routine vitals/labs in covars_ps, but exclude blood gas-derived variables, future/outcome-linked features, and unverified pre-landmark measurements for the temporal track. Include independent serum_hco3 in the routine-information definition when its source and availability are defensible (Ticket 03 uses a separate baseline excluding it). Lactate and other workflow-sensitive variables need timing/source review; consider conservative core vs expanded routine covariate sensitivity. Treat routine lab missingness indicators as part of routinely available information, not reconstructed physiology.

## B. Define nested estimands before fitting

For a specified endpoint and analysis population, let p0=E[Y|C], pT=E[Y|C,T], p1=E[Y|C,T,R], and p2=E[Y|C,T,R,X_obs]. Here T describes recorded testing and R describes which numeric values are actually available. When availability is deterministic given T, pT=p1. In the main table report the test-status gain, availability gain (if distinct), and numerical-result gain separately; optionally combine first two as the observation-process contribution. Do not attribute the availability component to physiology.

Population oracle definitions with binary Y and squared loss:
- B_j = E[(Y-p_j)^2], B_null=Var(Y).
- G_T=B_0-B_T; G_R=B_T-B_1; G_X=B_1-B_2.
- Total explained variation from C is B_null-B_0, followed by G_T, G_R and G_X. These sum to B_null-B_2 on one population.
- For genuinely nested true conditional means G_X=E[(p2-p1)^2]; analogous identities hold for other stages. E[p2-p1]=0 on the common target (and conditional on prior information). The signed mean update is not a useful overall magnitude.
- Conditional fraction of residual Brier uncertainty removed: G_X/B_1; contribution on the common total-variance scale: G_X/Var(Y). Report raw Brier points as well. Undefined for zero denominators, not zero by convention.
- Expected log-loss reduction equals conditional mutual information in nats at oracle conditional probabilities. Empirical out-of-sample improvement is a predictive-performance estimate, not automatically exact mutual information.
- Report root mean squared probability update, mean absolute update, signed and absolute quantiles in percentage points as complementary summaries. The empirical squared-update statistic and empirical Brier difference are distinct when fitted probabilities are imperfect; never substitute one for the other.

## C. Model registry and validation

Use shared held-out folds for all models/contrasts. Starting proposal: five patient-grouped outer folds, with event/test-stratum feasibility and deterministic seed; adjudicate fold count given event counts and grouping. One common patient grouping across tickets. Fit feature preprocessing and any tuning exclusively within outer training sets (nested grouped CV for tuning). Default a flexible but interpretable logistic model with natural splines for continuous predictors (canonical gas spline df=4 is a reasonable starting proposal); consider penalized models or GAM sensitivity for nonlinearities and sparse strata if supported. Maintain comparable learner families and tuning budgets across nested models. Do not force better performance for richer models. A separate more flexible learner can test whether model misspecification drives apparent gain.

Whole population: fit p0,pT,p1,p2 on identical eligible rows. Represent T as four mutually exclusive categories plus explicitly handled unknown, not overlapping exposure groups. Represent measured gas values with modality-specific basis columns gated by observed availability, using fold-training-derived bases and structural zero contribution for absent results. Do not feed placeholder CO2 into a spline as an actual measurement. p2 includes all observed gases at the defined stage, with justified interactions; where neither result exists there is no newly acquired numeric information (oracle p2=p1; constrain or explain any fitted-model discrepancy). Keep the global risk target consistent. Include no future second modality in a sequential analysis.

Within modality: separately fit reduced and result-aware models to encounters with observed PaCO2 or observed PvCO2, with the other gas status included only when permitted by the temporal/descriptive definition. Use identical evaluation rows for each pair. If both values are present, clarify whether the other result is deliberately withheld or already known. Produce ABG and VBG incremental gains with their own denominators, not a direct ranking across dissimilar populations. A matched dual-observed comparison on the same cohort is optional if viable (prefer verified timing); do not require pairing for the main within-modality analyses. No separate canonical IPSW weights by default: they do not identify value among untested patients or a common joint gas distribution. Any standardized/weighted analysis requires a new target, justification, positivity and effective sample size.

Evaluate prevalence-only prediction using training-fold prevalence on held-out observations; report its Brier score, empirical outcome variance for scale, and raw stage Brier values. For empirical skill scores use the same held-out null loss denominator for all stages, label it as such (not exactly Var(Y)). Report paired Brier differences and relative gains with intervals and denominators; calibration-in-the-large, calibration slope, smoothed/binned calibration with counts, AUROC, AUPRC, and log loss with an explicit prespecified clipping rule. Preserve negative gains. Record prediction coverage, warnings, convergence, support and sparse events. Compute metrics per outcome/track/test stratum; for subgroup contributions use common target/weights or clearly label subgroup-specific refits. Do not derive SEs from fold-to-fold variability.

## D. Outputs (under isolated run directory)

- cohort_flow.csv; measurement_and_timing_inventory.csv; outcome_risk_sets.csv; feature_manifest.csv; model_registry.csv; fold_summary.csv (aggregate only).
- model_performance.csv: endpoint, track, target, stage, n, events, prevalence, Brier, log loss, calibration, AUROC/AUPRC and uncertainty/status.
- information_decomposition.csv: paired stage contrast, n/events, Brier gain, residual fraction, common-null normalized contribution, update magnitudes, CI method and bounds.
- modality_incremental_information.csv; calibration plots; stacked or signed waterfall information figure (show negative gains below zero; no misleading nonnegative stacking).
- validation_status.csv; run_manifest.json (seeds, versions, source hash, data fingerprint private, run parameters, target definitions, exclusions); interpretation_summary.md.

All outputs generated by the new workbook. Per-row predictions and IDs, if retained, stay in governed ignored scratch only. Do not create or alter canonical Results/ assets.

## E. Acceptance criteria

- Synthetic fixtures: (i) T informative, CO2 conditionally null; (ii) CO2 informative beyond C/T, T itself weak; (iii) nonlinear U-shaped arterial association and distinct modality slopes; (iv) missing results informative independent of numeric value; (v) identical nested information, zero oracle gain; (vi) patient-repeat leakage trap; (vii) rare/zero-event stratum, invalid or ambiguous timing, discordant flags and values. Demonstrate known oracle Brier decomposition with exact or Monte Carlo tolerance, not a requirement that every fitted gain be positive.
- Nested comparisons have identical keys/folds/weights, no train/test patient overlap, no future feature use, no numeric gas imputation, no silently dropped paired predictions. Assert telescope identity of empirical score differences to numerical tolerance. Oracle projection identity tested only with known truth; calibration gaps reported in real data.
- Pilot: complete all feasible endpoint/model contrasts or mark each blocked with evidence, report runtime/memory and fold sizes, ensure canonical QMD and Results untouched, validate manifests and output isolation.
- Full run is not part of ticket creation; Codex proposes a gated execution plan.

## Decisions to adjudicate

Are patient IDs, order/result times, true pre-gas lab timing, post-gas ventilation time and mortality follow-up available? Which routine features are supportable, which outcome definitions should be descriptive only, how should missing flags and outcome missingness be handled, and what uncertainty scheme is computationally credible? Present recommendation and alternatives before implementation. If no temporal cohort can be justified, prioritize the descriptive information decomposition and label the limitation rather than inventing timing.
