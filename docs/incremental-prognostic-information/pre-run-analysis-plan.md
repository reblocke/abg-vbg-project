# Execution plan for the four-outcome supplement

## Primary analyses

For each encounter-level outcome (60-day captured mortality, IMV, NIV and coded hypercapnic respiratory failure), compare ABG and VBG separately. **Checked** compares routine information with routine information plus the presence of a numerical result in the encounter. **PCO₂ Value** compares routine information with routine information plus pCO₂ in encounters with that gas. The 16 contrasts report relative and absolute Brier reduction and mean absolute risk change in percentage points. Negative gains remain visible.

The qualifying phenotype date anchors the mortality horizon. Routine evidence and gases use the encounter window for all four outcomes, including values with unknown dates. A result may postdate an intervention or the mortality horizon. These analyses quantify encounter-level information. Record the dates and legacy-flag discrepancies for interpretation. The measured pCO₂ field defines Checked, and a missing value naturally precludes a numerical update. Retain the arterial-labeled composite, which includes an unspecified specimen.

The 25 routine candidates are age, sex, race/ethnicity, patient region and ED/inpatient setting, seven coded conditions (COPD, asthma, obstructive sleep apnea, heart failure, pulmonary hypertension, chronic kidney disease and diabetes), BMI, temperature, both blood pressures, heart rate, sodium, creatinine, chloride, potassium, white blood cells, platelets, phosphate and total calcium. The other gas value, pooled bicarbonate, lactate, cohort-entry flags and outcome codes are withheld.

## Single fractional mortality endpoint

Join the authenticated v3 release to the complete accepted encounter parent before eligibility or sampling. Check the encounter identifiers, index dates and patient mapping. Assign definite death 1, outside-window and no-record states 0, and fully unresolved records 0.5. For possible cases, average the available convention-specific uniform-feasible-day fractions equally. Both the uniform-day model and the unresolved midpoint are assumptions. Report the five state counts, expected deaths and how classification varies by gas availability. Compare the last eligible day-60 horizon with the June 2023 and June 2024 preparation reference dates. Death reporting can be incomplete despite adequate calendar time. The v3 source uses qualifying gas dates as survival evidence.

Each encounter has unit mass. For mortality probability q, the binomial fit assigns event mass q and nonevent mass 1−q. Score predictions p with the conditional expected binary Brier loss q(1−p)² + (1−q)p². Use the corresponding expected log loss, fractional calibration and event-mass discrimination measures. Bootstrap uncertainty is conditional on the mortality rule.

## Derived results and the sole sensitivity

Derive the per-gas Brier partition from the primary pairs. At the checked stage use the measured-only routine prediction on measured encounters. Each unchecked encounter receives zero numerical update. Check that the numerical population gain equals the checked fraction times the primary conditional raw gain. Derive the mortality risk, risk-change and conditional odds-update curves from the same fits over a fixed supported population. Report the cohort flow, feature timing and bicarbonate availability, including unverified records.

The eight IPW Value comparisons use demographics, setting and diagnoses recorded at least 365 days before qualification. Fit each recording model on its own known training labels, predict both propensities across the outcome-eligible assessment population and apply 5% common support. Show the unweighted supported pair, normalized inverse-probability estimate and training-fold 99th-percentile truncation as diagnostics of the same sensitivity. Report coverage, effective sample size and covariate balance.

## Validation and execution

Use five common outer patient folds and five inner patient folds with seed 1234. Learn preprocessing, spline knots and penalties in training patients. Keep repeat encounters together. Run a fresh synthetic render and then a 1% patient pilot with 20 refits on RESEARCH FAST. Review the corrected full-cohort point estimates before starting 499 patient bootstrap refits. Use the first 199 draws for pointwise mortality curves. Record valid draws per interval and keep the supplement’s scratch, checkpoints and published outputs separate from manuscript results.
