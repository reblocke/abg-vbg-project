# Scientific decision record

Both predecessor notebooks are available at `ad629c42e1c427b60040767037a4924c687e3d4e`. The public `v0.1.0` release preserves the initial submission. Detailed execution records and retained checkpoints stay in private storage.

| Component and associated exhibits | Successor |
|---|---|
| Cohort, endpoint linkage and availability | Preserve complete-parent v3 authentication, analyze a patient sample, audit repeated encounters, five states and flags. |
| MICE, logistic sampling models, balance, empirical risks | Retain and report compactly. Describe the residual difference between each winsorized population and the eligible cohort. |
| Standardized spline risks, patient-paired inference and supplemental Brier scoring | Consolidate into full-cohort standardized probabilities and apparent weighted core-versus-core-plus-gas Brier comparisons. |
| Boosted propensity, reverse timing and death definitions | Consolidate into the three sensitivity questions. |
| Categorical OR, ratio of ORs, standalone risk differences, LR and optimal offsets | Archive. Historical gas comparisons depended on the baseline, scale and supported range. |
| Crude, MI-only, adjusted-only, workflow/no-lactate and pre-gas model grids, SHAP and ventilation discordance | Archive. Historical balance and tail-prediction concerns remain reasons to inspect diagnostics. |
| Checked/Value partition, risk profiles, held-out forecasting, bicarbonate sequences and other supplemental metrics | Archive. The pooled-to-measured model transition can credit refitting to the gas value. The two predecessor mortality conventions and the new apparent scores answer different questions. |

The active target is the complete eligible case mix. The historical first percentile in each measured population limits influence. Classification and clinical decisions can depend on testing or treatment. Estimates describe recorded associations; individual substitution of ABG and VBG has a separate scientific objective.

## Source lineage

| Historical computation | Dependency carried into the successor | Implementation |
|---|---|---|
| Accepted-parent mortality join, primary workbook around line 1200, supplemental setup from line 18 | Complete encounter hash, encounter ID, validated one-to-one patient map, identical qualifying date, five mortality states | `accepted-source` adds feasible-convention event mass and preserves both 60- and 90-day bounds. |
| Measurement cohort and imputation, primary `mi-single-pass` | Sampled patients, all their eligible encounters, 28 sampling covariates, two numeric-availability indicators, outcome auxiliaries | `imputation` restores only missing covariate values. The fixed gas and outcome fields feed the outcome models separately. |
| Propensity model and first-percentile winsorization, primary weighted models | Measured encounter membership, RCS logistic recording probability and empirical floor per modality | `weighted-models` produces observation weights, residual balance, ESS and floor diagnostics for the fits and scores. |
| Standardization from the primary common-standardization models near line 12141 | Weighted five-core outcome regressions, eligible covariate profiles and their empirical frequencies | `weighted_pair` averages probabilities exactly. Each fit directly cross-checks the central coordinate against encounter-level evaluation. Unsupported profiles enter full-target identification bounds. |
| Supplemental registry near line 456, paired scoring near line 510 and resampling from line 614 | Pair the same weighted reduced and full predictions within a modality. Keep both measured modalities and every encounter of a patient together. | `weighted_pair` integrates the Bernoulli Brier loss; `joint_inference` recomputes both propensity and outcome fits; `pool_results` pools the within-imputation differences. Held-out forecasts and Checked/Value decompositions are archived. |
| Primary reverse-timing and sensitivity grids, supplemental measurement-timing and review artifacts | Retained source procedure dates can prioritize nonnegative offsets. Gas dates can straddle a procedure. | `timing_audit` reports retained chronology and acute predictor timing. Earliest-ever and incident-ventilation estimates would require additional upstream fields. |
| Historical figures, ZIP postflight and supplemental PDF | A recognizable report and inspectable numerical evidence | The successor renderer saves a source snapshot, PDF, figure and table inputs, checksum manifest, patient-sample identity, telemetry and an independent postflight in its own run directory. |
