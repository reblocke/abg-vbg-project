# ABG versus VBG analysis

R and Quarto code for the retrospective multicenter study, “Propensity-weighted prognostic associations of hypercapnia by arterial and venous blood gas.” The analysis compares associations between arterial or venous pCO2 and hypercapnic respiratory failure, ventilatory support, and 60-day mortality while accounting for differential test ordering.

Repository: <https://github.com/reblocke/abg-vbg-project>

## Current source

- Canonical self-contained notebook: `Code Drafts/ABG-VBG-analysis.qmd`
- Canonical render wrapper: `scripts/render_pdf.sh`
- Dependency declaration: `DESCRIPTION`
- Reproducible environment: `renv.lock`
- Data-governance statement: `DATA_ACCESS.md`
- Full-run and release lineage: `PROVENANCE.md`

The repository does not track patient-level data, the local codebook, manuscript drafts, generated `Results/`, rendered PDFs/TEX, or exploratory notebook history. The tagged release contains the compact review artifacts associated with the initial-submission snapshot.

## Quick start

Run all commands from the repository root with R 4.3 or newer. The manuscript reads `full_db.dta` and the authorized private mortality v3 release. Place the release at `data/mortality-v3` or point `ABGVBG_MORTALITY_V3_RELEASE_DIR` to its directory. The notebook uses its `runtime-merged` Python environment and official reader to join every accepted `AFTER_EXCLUSION` encounter before study exclusions.

1. Restore the locked environment:

```r
renv::restore()
```

2. Validate the environment and declared dependencies:

```bash
Rscript --vanilla -e "source('scripts/check_env.R')"
Rscript --vanilla scripts/check_dependencies.R
```

3. Run the canonical 1% pilot:

```bash
./scripts/render_pdf.sh -P run_mode:pilot -P pilot_frac:0.01
```

4. Run the full analysis only when a new full-data result is required:

```bash
./scripts/render_pdf.sh -P run_mode:full -P pilot_frac:1
```

The wrapper writes generated artifacts under ignored `Results/` and performs environment, output, PDF, and publication-quality postflight checks. Dataset scope (`run_mode` and `pilot_frac`) and machine-local resource controls are the only supported execution variations.

## Incremental prognostic information supplement

The [supplemental workbook](Code%20Drafts/ABG-VBG-incremental-prognostic-information.qmd) estimates the added predictive information in recorded arterial-labeled and venous pCO2 within their measured populations. Its dedicated renderer writes a PDF, aggregate tables, curves, and validation receipt to a new private run directory. The default output root is `Results-incremental-prognostic-information/`. To publish on a secure volume, set `ABG_OUTPUT_ROOT` to a dedicated results directory beneath an existing parent. Set `ABG_SCRATCH_DIR` to a separate, existing private directory for the staged workbook and intermediates.

```sh
ABG_SCRATCH_DIR="/path/to/verified/private/scratch" scripts/render_incremental_prognostic.sh pilot 0.01
```

Set `ABGVBG_MORTALITY_V3_RELEASE_DIR` to the private manuscript v3 handoff containing `release.json` and its authenticated reader environment. The workbook joins the complete encounter parent and applies the prespecified fractional day-60 rule. Four outcomes share the encounter window for predictors. The workbook retains numerical results with uncertain dates. The optional `verified_serum_chemistry.csv` contributes to the bicarbonate availability audit. Unverified source records are counted, and encounters remain eligible for the primary comparisons. [Analysis plan](docs/incremental-prognostic-information/pre-run-analysis-plan.md)

Use the locked R packages, Quarto PDF toolchain, Poppler, Perl and either `shasum` or `sha256sum`. The default data directory is `data/`. For a synthetic render, run `Rscript tests/fixtures/make_incremental_fixture.R <new-fixture-directory>`, set `ABG_DATA_DIR` to it, and use `pilot 1`. For the development tests, restore the project, install `testthat` and its dependencies with `Rscript -e 'renv::install("testthat@3.2.3")'`, then run `Rscript -e 'testthat::test_dir("tests/testthat")'`. The renderer tests use `processx`, which this installation supplies. Both test packages are declared in `Suggests`. A future intentional lockfile update can be reviewed with `renv::snapshot()`.

The pilot exercises 20 complete patient-bootstrap refits for feasibility. Use `scripts/render_incremental_prognostic.sh full 1` for the full PDF with 499 scalar refits and 199 pointwise mortality-curve refits. The renderer keeps atomic checkpoints in private scratch. Repeating the same invocation with the same scratch root can resume complete replicates after interruption. The cache identity includes the workbook, data, chemistry provenance, patient folds and runtime. Set `ABG_REFIT_WORKERS` to the measured number of concurrent replicates the machine can support. Its default is one.

For a checkpointed restart across checkout updates, set `ABG_RESUME_QMD` to the absolute path of the original run's staged supplemental workbook. The renderer records and checks the source hash in the run manifest.

## Data access

The notebook expects restricted TriNetX-derived inputs under local `data/`. These inputs cannot be distributed with the repository. External users can inspect the complete analysis implementation and the aggregate release artifacts but cannot rerun the full pipeline without separately authorized data access. See `DATA_ACCESS.md`.

## Public artifact policy

The Git repository contains durable source, environment, documentation, and provenance only. Generated outputs are distributed, when appropriate, as curated release assets rather than ordinary Git blobs.

Public release assets are limited to:

- the final analysis PDF;
- manuscript-facing figures and tables selected from the artifact manifest;
- compact validation and provenance summaries;
- sanitized run metadata, file manifests, and SHA-256 checksums; and
- the exact QMD snapshot used for the successful full render.

Private material includes raw data, the codebook, manuscript and cover-letter drafts, full `Results/`, per-imputation grids, model state, render logs, checkpoints, TEX, and broad reviewer packages.

## Repository map

- `Code Drafts/ABG-VBG-analysis.qmd`: canonical top-to-bottom analysis
- `Code Drafts/ticket_snapshots/`: post-hoc implementation and traceability records, not preregistration
- `scripts/`: render, dependency, environment, and postflight checks
- `docs/`: publication-quality review guidance
- `PROVENANCE.md`: executed-source, output, and release hash crosswalk
- `WORKLOG.md`: persistent implementation and validation handoff log

## Reproducibility contract

- The canonical QMD contains all essential analysis and manuscript-facing artifact logic.
- `DESCRIPTION` lists direct R dependencies; `renv.lock` resolves their versions.
- Do not add `install.packages()` to committed code.
- After an intentional dependency change, validate the pilot and then run `renv::snapshot()`; do not snapshot merely to silence unreviewed drift.
- Generated outputs must be recreated through `scripts/render_pdf.sh`, not by editing result files directly.
- Random operations use explicit seeds recorded in the notebook and release provenance.

## Citation and licensing

- Software citation metadata: `CITATION.cff`
- Code license: MIT (`LICENSE`)
- Data and generated-output boundaries: `OUTPUT_LICENSE.md`
- Contribution guidance: `CONTRIBUTING.md`
- Contact and support: `SUPPORT.md`
