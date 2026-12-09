# Execution and restart

The successor runs one R worker with single-threaded BLAS. The primary analysis uses 40 independent MICE draws, five iterations, the 28-variable logistic recording models and modality-specific first-percentile propensity floors. Both outcome regressions and both Brier scores use the identical measured rows and their mean-one weights. Twenty-four patient groups supply joint variance estimates. The primary partitions vary across imputations with reproducible seeds, and both modalities share a partition within each imputation. Each deletion repeats both recording models, floors, outcome fits, spline basis construction, scoring and target standardization. The observed-data boosted sensitivity uses the measured-versus-eligible missing-indicator weighting procedure. When all five core outcome covariates are complete, one set of boosted refits is sufficient.

## Governed 1% command

From the successor checkout in the pinned R/Quarto environment, point the variables below to authorized local directories. Use a separate private output root for synthetic runs. The normalizer authenticates and joins the complete accepted parent before selecting any eligible patients.

```sh
export ABG_DATA_DIR="<private encounter directory>"
export ABGVBG_MORTALITY_V3_RELEASE_DIR="<pinned mortality-v3 release>"
export ABG_OUTPUT_ROOT="<private successor output directory>"
export ABG_CHECKPOINT_ROOT="$ABG_OUTPUT_ROOT/.checkpoints"
./scripts/render_pdf.sh -P run_mode:pilot -P pilot_frac:0.01
```

Every invocation creates a new run directory. The wrapper resolves paths relative to the invocation directory before Quarto starts. Repeating the command with the same inputs, computational source, settings, dependencies and checkpoint root resumes previously completed components. Each checkpoint is written by atomic rename and its contents are verified on read. Unreadable or invalid entries are preserved separately before recalculation. A changed computation or input gets a new identity. Keep the input extracts, mortality release, checkpoints and per-patient bootstrap intermediates in approved private storage.

The primary `risk_differences.csv` pairs each supported arterial reading with a venous reading 5 mmHg higher. The center and its interval use the jointly supported case mix. The full-target columns contain the lower and upper identification bounds, their standard errors and outer pointwise 95% confidence limits. All risk differences are in percentage points. The Brier score difference in `contrasts.csv` uses each gas's actual recorded values.

For invasive and noninvasive ventilation, `ventilation_deletions.csv` saves all 24 deletion estimates and their shares of within-imputation variance for each primary Brier gain, the ABG minus VBG gain, and the shared-support risk difference at 50/55 mmHg. `ventilation_influence.csv` gives the number of imputations in which one group accounts for more than half. Four or more of the 40 triggers review. Zero variance contributes zero shares. A missing coordinate or incomplete partition is recorded explicitly. The postflight reconstructs the decisions from the deletion estimates.

Only a flagged result needs patient follow-up. Within a flagged result the workbook looks for patients who appear in the unique largest-contributing group in more than 20 of the 40 partitions. For each recurring patient it omits all their visits and refits the affected primary outcome on the same 40 completed datasets, including the recording models and weights. `ventilation_patient_check.csv` records the original and omission estimates and their difference in percentage points under a run-local candidate number. A header-only file means there was no patient to refit. The screen requires no new model fits. The routine full-run forecast covers the prespecified jackknife. Any recurring patient adds one targeted refit per imputation, shared across that patient's flagged results. The pilot benchmark counts these extra fits separately. Use the shift when interpreting precision. All manuscript estimates retain the complete eligible sample.

Use `Rscript --vanilla tests/e2e/verify_restart.R <cold-run> <resumed-run>` to compare the scientific CSVs and input/configuration identity across renders. In each run, `shasum -a 256 -c artifacts.sha256` verifies the snapshot, PDF, tables and postflight. Resource samples include the renderer's descendant processes; their summed RSS can double-count shared pages. The PDF and numerical results belong to the scope recorded in `run.json`.

## Development qualification

Use the same pinned R library for all commands. The supplied shell renderer is the canonical PDF entry point. These development drivers execute its model functions directly for numerical experiments. They do not add manuscript analysis settings.

```sh
Rscript --vanilla tests/fixtures/make_streamlined_fixture.R "$PRIVATE/synthetic-input"
ABG_DATA_DIR="$PRIVATE/synthetic-input" ABG_OUTPUT_ROOT="$PRIVATE/synthetic-final" ./scripts/render_pdf.sh -P run_mode:pilot -P pilot_frac:1
Rscript --vanilla tests/e2e/check_fixture_reference.R "$SYNTHETIC_RUN" "$PRIVATE/synthetic-input" "$PRIVATE/synthetic-final/.checkpoints"
Rscript --vanilla tests/e2e/benchmark.R prepare "$PRIVATE"
Rscript --vanilla tests/e2e/benchmark.R profile "$PRIVATE"
Rscript --vanilla tests/e2e/mi_reference.R "$PRIVATE" 2
Rscript --vanilla tests/e2e/averaged_weights.R "$PRIVATE"
Rscript --vanilla tests/e2e/qualify_inference.R "$PRIVATE" 2 regular 200
Rscript --vanilla tests/e2e/qualify_inference.R "$PRIVATE" 2 mar 200
Rscript --vanilla tests/e2e/qualify_inference.R "$PRIVATE" 2 stress 40
Rscript --vanilla tests/e2e/qualify_inference.R "$PRIVATE" 2 regular 200 selected
Rscript --vanilla tests/e2e/qualify_inference.R "$PRIVATE" 2 mar 200 selected
Rscript --vanilla tests/e2e/qualify_inference.R "$PRIVATE" 2 regular 200 precision
Rscript --vanilla tests/e2e/qualify_inference.R "$PRIVATE" 2 mar 200 precision
ABG_FIXTURE_DIR="$PRIVATE/synthetic-input" Rscript --vanilla tests/e2e/refit_bootstrap.R "$PRIVATE" fixture 80 2 5 5
Rscript --vanilla tests/e2e/refit_bootstrap.R "$PRIVATE" pilot 80 2 5 5
Rscript --vanilla tests/e2e/group_precision.R "$PRIVATE" "$PRIVATE/synthetic-input"
Rscript --vanilla tests/e2e/scaling.R "$PRIVATE" "$PRIVATE/synthetic-input" 16000 64000 128000 515286
Rscript --vanilla tests/e2e/benchmark_summary.R "$PRIVATE" "$COLD_RUN" "$HISTORICAL_FULL_MICE_LOG"
Rscript --vanilla tests/e2e/qualification_summary.R "$PRIVATE" "$COLD_RUN"
```

For the offset comparison, use `Rscript --vanilla tests/e2e/check_shifted_bootstrap.R "$COLD_RUN" "$BOOTSTRAP_DRAWS" "$PRIVATE/shifted-bootstrap.csv"`, with `BOOTSTRAP_DRAWS` pointing to the saved 80 five-imputation pilot resamples. The diagnostic compares standard errors for the same full-target bound endpoints.

### Reproduce the 24-group variance audit

Use the executed offset pilot, its sibling `.checkpoints` directory, and the earlier qualification root containing the 1% sample, the 80 independent MICE chains and all 80 complete patient-bootstrap refits. Supply a fresh private audit directory. The first command verifies the published arithmetic before the simulation starts. The influence diagnostic follows the ventilation scores across all 40 saved imputations. The two simulation commands share the same numbered cohorts and checksummed cache. Each synthetic cohort contains a separate evaluation sample for estimating apparent-score optimism. Failed cohorts prevent a coverage verdict.

```sh
Rscript --vanilla tests/e2e/audit_patient_variance.R "$COLD_RUN" "$REFERENCE_ROOT" "$AUDIT"
Rscript --vanilla tests/e2e/check_deletion_influence.R "$COLD_RUN" "$REFERENCE_ROOT" "$AUDIT"
Rscript --vanilla tests/e2e/calibrate_equal_gains.R "$AUDIT" 5 5
Rscript --vanilla tests/e2e/calibrate_equal_gains.R "$AUDIT" 200 5
```

Set `SYNTHETIC_RUN` to the verified synthetic output, `PRIVATE` to a new private qualification directory, `COLD_RUN` to the verified 1% output and `HISTORICAL_FULL_MICE_LOG` to the archived full-data MICE stage CSV. The fixed nested samples, cache records and simulations can be large. The evidence report gives measured storage and memory. Row-level development files must stay under the private root.

## Full-cohort execution

The governed full-cohort run passed postflight and checksum verification. For authorized reproductions, use a fresh private output root and the same pinned environment and configuration. [Full-cohort verification](qualification-results.md#full-cohort-verification)

```sh
./scripts/render_pdf.sh -P run_mode:full -P pilot_frac:1
```

Check the normal PDF postflight, all four paired intervals, support ranges, ESS, balance and missingness, the same-row endpoints at both horizons, imputation traces and actual-versus-forecast timing before circulating a full-cohort result.

The same postflight reports the maximum imputation Monte Carlo SE relative to the inferential SE across the eight primary Brier gains and four paired differences. A value above 10% flags the named interval for additional draws before acceptance. Review full-cohort chain trends at the precision of the full estimates. If systematic drift suggests five cycles were insufficient, replay the same seeds to 10 and, if necessary, 20 cycles before increasing the number of draws. The compact production checkpoints store completed cells, while the separate chain-length audit can reproduce the five-cycle state and continue it.
