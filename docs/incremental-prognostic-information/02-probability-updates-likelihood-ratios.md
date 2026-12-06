# Ticket 02 — Result-dependent probability updates and conditional likelihood ratios

Status: proposed; for Codex Plan Mode. Depends on [Ticket 01](01-information-decomposition.md) and [shared plan](README.md). Add a section to the same independent QMD. Do not create another manuscript notebook or modify the old likelihood-ratio code.

## Question

Once routine clinical information and the fact/type of blood gas testing are known, how does knowing the numerical PaCO2 or PvCO2 result change the estimated probability of IMV, NIV, coded hypercapnic respiratory failure or 60-day mortality?

This is a conditional prognostic update, not a causal effect of pCO2 and not the change in clinical outcomes caused by performing a test.

## A. Define the pre-result and post-result models

For modality j and a fixed outcome/track/target, let W contain the agreed baseline information, relevant known testing status and result availability. Define p_pre(W)=P(Y=1|W), p_post(x,W)=P(Y=1|X_j=x,W), with both probabilities conditional on the same population/risk set. Restrict to encounters with actual observed modality j for the main within-modality result comparison; define whether the other gas value is withheld or in W. A second-stage ABG-after-VBG update would require a distinct W including the already available VBG and verified sequence. Do not mix it into this ticket's main analysis.

Use Ticket 01 reduced/full models, identical training/evaluation folds, fixed outcome windows and preprocessing. The pre-result model is a before-value information model conditional on the evaluation risk set, not necessarily a forecast made at the real order time. In an encounter-level analysis it is an information-set contrast only. Do not include a later test flag or its result in W in the temporal analysis.

For each held-out encounter compute:
- absolute update d=p_post-p_pre in probability units (report percentage points);
- post/pre odds ratio U=[p_post/(1-p_post)]/[p_pre/(1-p_pre)];
- log U=logit(p_post)-logit(p_pre).

At true conditional probabilities and within the same conditioning/risk set, Bayes' rule gives U=f(X_j=x|Y=1,W)/f(X_j=x|Y=0,W) for continuous results (conditional densities; probabilities for categories). Thus U is a result-specific conditional prognostic likelihood ratio. For fitted models call it a model-implied conditional LR/odds update. Not the odds ratio for x versus an arbitrarily chosen pCO2 reference (as in many association curves). No density-estimation step is required if valid probability models are used. No claim of independent diagnostic accuracy, causal risk difference or effect of changing the result.

## B. Report observed updates and continuous curves

1. On held-out observed values, summarize pre/post predicted risks, signed change, mean absolute change, RMS change, quantiles and proportion of large absolute updates using clinically interpretable provisional thresholds (e.g. 5 and 10 percentage points; adjudicate before full run). Stratify by outcome, modality, ED/inpatient setting and baseline risk strata as sample size allows. Report counts, event rates, calibration and uncertainty. A positive or negative average observed update in a subgroup need not indicate information gained or lost; focus on magnitude and model calibration. Report natural versus selected risk-set differences.
2. Fit nonlinear response functions on training folds and evaluate standardized curves on held-out covariate rows. Define the distribution of W used to average (primary within-modality observed population); for each x in supported range calculate mean p_post(x,W), mean p_pre(W), and mean difference. The latter is a standardized model-based contrast at a hypothetical *observed result value*, not an intervention setting arterial physiology. Evaluate paired pre/post predictions in each held-out row. When support varies by x, either use a fixed common-support target over the declared grid or label x-specific targets and changing denominators; do not imply a single baseline horizontal line if the standardization population changes. Never extrapolate into empty covariate-by-gas ranges.
3. Present conditional LR curves for prespecified representative W profiles drawn from feasible observed profiles, with pre-result risk displayed, plus a distribution of individual log-LRs by observed gas range. Optionally report a standardized marginal odds update using the odds of averaged probabilities, labeled separately from the conditional LR. The odds ratio of average risks, the average individual LR, and the exponential of mean log LR are not interchangeable. If a summary conditional LR is chosen, specify its averaging scale and estimand. Include a horizontal reference at LR=1 and update=0.
4. Use mmHg and nonlinear continuous curves as primary; reuse existing gas category thresholds (verify canonical constants near line 6187) and clinically meaningful readouts for secondary summaries only. No automatic arterial/venous +5 mmHg mapping for a head-to-head claim; if aligned axes/readouts are shown, explicitly state mapping and rationale. Report actual value distributions/rugs/counts and trim to declared support (e.g. empirical 2nd–98th percentile plus minimum counts, finalized in plan). Flag any supported but unstable tail estimates.
5. Quantify variation in update by baseline risk, not just average curves; select representative profiles without cherry-picking results. Model pretest risk must refer to the same endpoint and horizon. If demonstrating threshold crossing, label it descriptive; no action threshold recommendations, net benefit or optimized policy here.
6. Ensure coherence: true p_pre(W)=E[p_post(X_j,W)|W]. Independent fitted reduced/full models may violate this relation. Assess empirical calibration, residual update conditional on pre-result risk/test strata, and compare with a coherent alternative obtained by integrating post-result risk over an estimated conditional X distribution only if necessary and feasible. Never silently force consistency by centering curves or replace the baseline with a prediction at a reference CO2 value.

## C. Inference and robustness

Reuse Ticket 01 patient splits and approved paired uncertainty method. Account for both pre and post model uncertainty and dependence in differences/log-LRs. Pointwise intervals by default; label them pointwise, not simultaneous. Where clusters are repeated, respect clustering in fitting/validation resampling. Guard against boundary probabilities, separation and rare outcomes; predeclare numeric handling. Calculate stable log-odds directly for models that permit it; do not claim exact infinite likelihood ratios from fitted probabilities 0/1 or display unsupported clipped estimates as evidence. Use the same calibration policy for reduced and full models. Sensitivity: core vs expanded routine features and temporal vs descriptive track if feasible; dual-observed common-support comparison only with its own target labels. Do not interpret overlapping/nonoverlapping intervals as a formal between-modality contrast.

## D. Outputs

- probability_update_summary.csv, probability_update_by_risk_stratum.csv, observed_update_by_co2_bin.csv.
- standardized_probability_curves.csv: endpoint, track, modality, target, CO2, n/support, pre risk, post risk, difference, CI/status.
- conditional_lr_profiles.csv and, if produced, standardized_marginal_odds_updates.csv with explicit estimand/scale labels.
- publication-ready multi-panel plots: pre and post risk; absolute update; conditional LR with null reference; CO2 support.
- coherence_diagnostics.csv, curve_support_audit.csv, validation_status_ticket02.csv, interpretation_ticket02.md.

Use shared output helpers and preserve canonical manuscript figure numbering by assigning independent identifiers to all new figures.

## E. Validation and decisions

Synthetic checks: null X given W implies d=0 and LR=1 at oracle; known binary or continuous likelihood ratios recover via Bayes' rule; constant offset between gases does not change numerical-information estimand under an invertible transformation (with adequate models); nonlinear and risk-dependent updates; rare event and extreme probabilities; explicitly confirm odds of averaged risks differ from average individual odds updates. Verify identical pre/post rows and targets; correct risk-set restriction; expected signs and scale in analytic examples; no support-free curve points. Show uncertainty method and support decisions.

Codex should adjudicate: how much flexibility to allow in interactions, which standardized target and grid have adequate common support, how profiles are selected, whether calibrated learner outputs permit stable LR estimation, and whether date resolution supports a genuinely sequential second-gas analysis. If uncertain, prioritize empirical held-out observed updates and probability-scale curves over elaborate unstable LR displays.
