# Ticket 03 — Independent serum bicarbonate and blood gas information sequences

Status: proposed; for Codex Plan Mode. Depends on [Ticket 01](01-information-decomposition.md) and [Ticket 02](02-probability-updates-likelihood-ratios.md). Implement as a third section of the independent QMD using the same evaluation infrastructure.

## Question

How much prognostic information does independently measured routine serum bicarbonate provide, how much additional information is contributed by a numerical blood gas pCO2 result when bicarbonate is already known, and how do the two information contributions overlap? Compare arterial and venous pCO2 within their observed populations. This is not a diagnostic accuracy study of bicarbonate for arterial hypercapnia or an evaluation of bicarbonate-guided testing policy.

## A. Measurement and availability audit

The canonical covariate set contains serum_hco3 (line 5124). Confirm from governed codebook/source logic that it is independent chemistry total CO2/bicarbonate, its units, which result is selected, and its timing relative to the gas and outcome. Do not substitute ABG/VBG-calculated bicarbonate or an algebraic derivative of pCO2 and pH. A same-day chemistry measurement may not have been available before the gas; do not claim the order of information acquisition unless timestamps establish it. Separate measured-value information from the presence of a chemistry result. Identify gas-related co-measured lab leakage (e.g., lactate) and other derived variables. If source cannot distinguish independent chemistry from gas-derived bicarbonate, block the main bicarbonate analysis and state what extract is needed.

Report availability intersections by modality, testing pattern, encounter setting, timing and outcome. Confirm that the complete-observed intersection is large enough and not conflated with the overall tested population. Do not impute unmeasured pCO2 or bicarbonate for the purpose of evaluating the contribution of its measured value.

## B. Factorial information sets on one target

Primary proposal: for each modality and endpoint, use the same encounters with observed, valid independent bicarbonate H and actual gas X_j, with verified chronology for the temporal track. Let W=C_minus_H plus eligible testing/availability context, with bicarbonate excluded from all baseline representations (including derived variables and proxies that directly encode its numerical value). Keep known test-status/availability fixed across all four models; in this conditional-on-observation target, chemistry availability is known, not a value contribution. The other gas result is not automatically available; align with Tickets 01–02.

Fit four models on the same eligible population and folds:
- M00: W (neither numerical H nor X_j).
- M10: W + H.
- M01: W + X_j.
- M11: W + H + X_j (allow prespecified flexible functions and, if justified, interactions).
Use the identical M11 model and baseline M00 for both reveal sequences. Report all four losses and calibration metrics, not just the best sequence.

Let B_ab be the expected Brier loss for each stage. Estimate:
- H first: G_H=B00-B10.
- Gas first: G_X=B00-B01.
- Gas after H: G_X_given_H=B10-B11.
- H after gas: G_H_given_X=B01-B11.
- Joint numerical gain: G_joint=B00-B11.
- Order-dependent overlap contrast: O=G_H+G_X-G_joint = G_X-G_X_given_H = G_H-G_H_given_X.

Both reveal sequences telescope to G_joint. O may be positive (redundancy-like), zero, or negative (complementarity-like). It is not a formal partial-information decomposition, causal interaction, or unique shared biological signal. Do not force all components or overlap nonnegative. Optional descriptive order-averaged/Shapley attribution: H=(G_H+G_H_given_X)/2 and X=(G_X+G_X_given_H)/2; sums to joint gain. Report as secondary and clarify dependence on this baseline, target and loss.

Report raw paired Brier gains and relative residual uncertainty reductions with each stage's denominator, common-null-normalized gains for additive display, log-loss improvements, RMS/absolute probability updates, and uncertainty using the shared method. Use percent points carefully (Brier score units vs probability percentage points). Same analysis rows, same weights, same folds, same full model are mandatory for the identities and fair comparison. Do not compare the bicarbonate-only model in one cohort with a gas-plus-bicarbonate model in another.

## C. Natural availability analysis (secondary)

If feasible, add a broader tested-encounter analysis that does not require observed chemistry. Distinguish H availability R_H, known at the defined stage, from its value. Compare C_minus_H+T+R_X vs adding R_H, then observed H conditional on R_H and/or X_obs conditional on R_X. Use structural gating/missing indicators; no numerical signal from a missing result, and do not mistake the value of testing behavior for value of physiology. Retain actual unmeasured cases rather than imputing values to mimic additional tests. Define exact order of the availability and value stages. If availability is only known later, the natural-availability analysis is descriptive. Contrast target and prevalence with complete-observed analysis. Do not assume selection into co-testing is ignorable.

If both modalities can be evaluated in a common contemporaneous dual-tested and chemistry-observed population, an explicitly secondary comparison can fit H, PaCO2, PvCO2, and combinations using identical W and rows. Report pair feasibility and temporal separation; do not require these data to finish the within-modality analyses. No separate ABG/VBG propensity-weighted comparison as if joint gas values were observed.

## D. Interpretation and presentation

For each endpoint, show two paths from the same baseline to the same final model: H then gas, and gas then H. Prefer a paired plot/table showing G_X versus G_X_given_H and G_H versus G_H_given_X with confidence intervals. Include calibration and cohort selection summary. Use Ticket 02 plots to illustrate how observed gas probability updates change when measured bicarbonate is already known, if supported. If gas-after-H adds little, distinguish weak baseline signal, redundant predictive information, calibration/model underfit and selected case mix. High incremental value is not evidence that testing improves outcomes. Low gain does not prove that a gas is unnecessary for acid-base classification, oxygenation, acute treatment decisions or patient safety.

The computational reveal order is not a chronological workflow unless measurement availability is validated. No estimated number of ABGs avoided, no cost matrix, no testing budget optimization. A prospective escalation decision needs further assumptions about measurement distributions in untested people, decision consequences, and the impact of revealing a result. Leave that to a later ticket.

## E. Outputs

- bicarbonate_source_timing_inventory.csv, bicarbonate_availability_flow.csv, bicarbonate_analysis_targets.csv.
- bicarbonate_factorial_performance.csv: all four models with common denominator/folds, Brier/log loss, calibration/discrimination, n/events, uncertainty/status.
- bicarbonate_incremental_gains.csv: four conditional gains, joint gain, overlap, optional order-averaged allocation, normalized scales/denominators, interval estimates.
- bicarbonate_sequence_plot.pdf/png and bicarbonate_modality_comparison.pdf/png (only defensible targets). Additional gas-after-H update curves if feasible.
- validation_status_ticket03.csv, interpretation_ticket03.md, updated shared run manifest.

## F. Acceptance criteria and plan decisions

Synthetic cases: H independent of outcome conditional on W, X informative; H captures all of X's relevant signal (zero additional oracle gas gain); both complementary (including XOR-style interaction where neither alone is informative); redundant measurements; H missingness predictive but observed numerical H null; gas-calculated bicarbonate explicitly rejected; future H timing rejected from pregas track. Verify telescope and overlap algebra to numerical tolerance on identical rows (including negative fitted gains), and validate known oracle behavior separately. Confirm no bicarbonate leakage into M00/M01, no measured-value claim when H is absent, no changed populations across factorial models, no causal interpretation. Use patient-aware splits and paired intervals as in Ticket 01. Small or unsupported strata must be marked unavailable rather than extrapolated.

Codex adjudicates whether H source is independent, when it was actually available, which chemistry/derived features must be excluded, whether complete-observed and broader natural-availability tracks are feasible, how much interaction flexibility is warranted, and whether a common paired-modality analysis is possible. Provide recommendation and rationale before implementation. If timestamps are insufficient, report descriptive reveal sequences only; if independent H cannot be established, block the central bicarbonate value analysis.
