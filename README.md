# Arterial and venous PCO₂ and clinical outcomes

This research workbook describes 60-day captured mortality, invasive ventilation, noninvasive ventilation and coded hypercapnic respiratory failure in eligible adult emergency and inpatient encounters. Each gas has a sampling-adjusted probability curve and a weighted, apparent partial Brier R² for the addition of its measured PCO₂ to age, sex, race/ethnicity, region and encounter type. The absolute-risk comparison subtracts venous risk at a reading 5 mmHg higher from arterial risk on their shared supported case mix. A separate comparison subtracts the two Brier gains evaluated over the recorded measurements.

## Running the workbook

Use the locked R environment, Quarto PDF with LuaLaTeX, Poppler, SHA-256 tools and the private authenticated mortality v3 release. The complete accepted Stata extract is `full_db.dta`. Set `ABG_DATA_DIR`, `ABGVBG_MORTALITY_V3_RELEASE_DIR` and `ABG_OUTPUT_ROOT` to the authorized local input, release and private output directories. A new private run directory contains the executed source, PDF, numerical exhibits, timing, independent postflight and checksums. `ABG_CHECKPOINT_ROOT` optionally sets a persistent private directory for restart. The wrapper uses the same scientific settings for each dataset size.

```sh
Rscript -e 'renv::restore()'
Rscript --vanilla scripts/check_dependencies.R
./scripts/render_pdf.sh -P run_mode:pilot -P pilot_frac:0.01
```

The fixed pilot uses all eligible encounters of a reproducible 1% sample of patients. The PDF and its aggregate tables are reviewed in private storage. Scientific execution lives in [the canonical workbook](<Code Drafts/ABG-VBG-analysis.qmd>). The [qualification report](docs/streamlined/qualification-results.md) summarizes the completed full-cohort verification, pilot and simulation results, and runtime benchmarks. The [qualification specification](docs/streamlined/qualification.md) records the numerical checks and acceptance thresholds. [Data access](DATA_ACCESS.md) describes the governance conditions.

## Historical analyses

The previous main manuscript and separate incremental-information supplement are available at `ad629c42e1c427b60040767037a4924c687e3d4e`. The initial public submission remains at `v0.1.0`. The [scientific decision record](docs/streamlined/disposition.md) maps retained, consolidated and retired analyses. [Historical full-run provenance](PROVENANCE.md) records the original executed source and PDF checksums.

## Citation and licensing

See the [software citation](CITATION.cff), [MIT source license](LICENSE) and [data and output licensing terms](OUTPUT_LICENSE.md).
