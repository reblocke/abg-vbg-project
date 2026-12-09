# Data access and provenance

This project analyzes restricted TriNetX-derived patient-level data under applicable data-use and institutional controls. Patient-level inputs and the local codebook are not public repository artifacts.

## Local inputs

The canonical notebook reads the complete accepted Stata extract `full_db.dta` from `ABG_DATA_DIR` and authenticates the approved mortality v3 release at `ABGVBG_MORTALITY_V3_RELEASE_DIR`. The join runs on the complete accepted encounter extract before the workbook applies study exclusions or samples patients. Keep the local codebook and any legacy comparison snapshots in approved storage.

The entire `data/` directory is ignored by Git. Do not commit raw extracts, row-level derivatives, codebooks, credentials, or PHI/PII.

## Required private provenance

The data custodian or analyst should retain, in approved private storage:

- extract or refresh date;
- TriNetX query/cohort-definition source;
- inclusion and exclusion criteria;
- any preprocessing performed before the canonical notebook begins; and
- the applicable data-use, disclosure, and small-cell rules.

## Public reproducibility boundary

The public repository provides the statistical implementation, locked R environment, synthetic test fixture generator and a summary of validation. Store the successor's study outputs, detailed run logs, checkpoints and private worklog in approved private storage. Reproducing the study estimates requires authorized access to the encounter extract and the mortality v3 release. [Setup and rendering instructions](README.md)

Release artifacts must pass direct-identifier, row-level-data, absolute-path, and disclosure review before publication. Screening flags are review prompts and do not replace institutional or data-use requirements.
