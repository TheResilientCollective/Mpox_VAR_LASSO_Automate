# Mpox reference v2 — isolated staging

**Not approved for production.** This branch retains the legacy main.R and package
for forensic comparison. The new entry point is main_reference.R. Do not repoint
configuration 49, the production Dagster sensor, or the public dashboard at it.

## Scientific reference

Hannah Craddock's November 13, 2026 revision, *Early warning of Mpox outbreaks in
San Diego County using Lasso Vector Autoregression models with cross-jurisdictional
lags*. Upstream: https://github.com/hanmacrad2/MpoxTimeSeriesForecastingSD
at 251f78c8a82d52cf5095e8f3c36e9bdf5a1c0cd3 (installed by immutable Git SHA).
The adapter invokes the five low-level upstream forecasters without substituting
a different model. Confirm license/operational-use approval with the authors
before promotion; upstream DESCRIPTION currently says license to be determined.

- Raw weekly case counts; no centered smoothing.
- San Diego only. Ten required predictors: NYC, LA County, Georgia, Illinois,
  New Jersey, Philadelphia, Colorado, Massachusetts, Ohio, NY State excluding NYC.
- 25-week maximum VAR lag; eight univariate lags; fixed lambda=0.1.
- Two-week target from a single explicit common origin; no unobserved future
  values enter the initial fit. Research uses expanding-window refits.
- No prediction intervals: the revised package provides point forecasts. A
  calibrated probabilistic method is separate research, not copied legacy bounds.

## Reproduce on a clean staging host

At image build: Rscript --vanilla install_reference.R
At runtime: Rscript --vanilla main_reference.R

Use a separate simulator registration with a distinct version and staging-only
output prefix. Set SIMULATOR_CODE_DIR, SIMULATOR_INPUT_DIR,
SIMULATOR_OUTPUT_DIR, and SIMULATOR_RUNTIME_PARAMS_FILE as appropriate; execute
from the repository root. Do not use the legacy renv lock or stale package tarball.

Input file: mpox_combined_weekly.csv, one row per jurisdiction per Sunday.
Columns Jurisdiction, date_week_start, Cases (nonnegative integer or NA).
The required training period starts 2023-01-08. LA and LosAngelesCounty are
normalized to LA; ambiguous duplicates fail. NY State must exclude NYC.
Counts must be raw harmonized counts with definitions comparable to the study;
the adjusted cumulative-difference public CDC product is not automatically
acceptable. Source vintages and raw flags must be retained upstream, and the
input must be frozen as of the run date. A declaration is not proof of provenance.

Runtime parameters (example only; not a claim about data availability). The entry
point verifies the declared SHA256 before and after execution:
```json
{"as_of":"2026-12-14","input_semantics":"raw_weekly_counts","source_release_id":"example-snapshot","input_sha256":"<actual SHA256 of CSV>"}
```

Common origin is the oldest latest completed week among all 11 series.
Strictly complete weekly calendar from training start through origin, minimum
52 weeks; reject stale origins (>20 days), targets before the issue week,
targets already observed for San Diego, duplicates, missing predictors,
invalid dates, missing values in training, and negative/fractional counts.
No zero-filling. True reported zeros are permitted. This is a conservative
reference mode; if delayed inputs prevent a usable forecast, fail closed.
A delay-aware model and local fallback require separate validation.

Output retains the dashboard CSV columns and adds origin, horizon and research
version. results.json has input SHA256, model revision, as-of date, origin,
predictor freshness, methods and publishable=false. var_coefficients.csv
provides first-fit model diagnostics. Keep output storage isolated from latest.

## Tests

Rscript --vanilla tests/reference_regression.R
Rscript --vanilla tests/reference_regression.R --full

The first validates the calendar and data contract; the second calls all five
pinned upstream models with synthetic data, checks persistence, target alignment,
order invariance, and output manifest. Synthetic results are not epidemiological
forecasts or a reproduction of the paper.

## Before any promotion

1. Recover original run 205/305 and all 22 historical vintages from David:
   actual input bytes, output CSV, simulator ID, image digest, configuration 49,
   runtime parameters and source fetch timestamps.
2. Restore 2023 data and Philadelphia; investigate stale LA and the SD feed gap.
   Validate CDC flags, source-specific dates and NY State/NYC geography.
3. Reproduce Table 2 on the original 2023/2024 research dataset and compare
   exact forecasts/coefficients with Hannah; obtain scientific signoff.
4. Replay 2025/2026 as-issued data vintages without future revisions entering
   training. Score both models on identical origins, actuals and horizons.
   Compare MAE, RMSE, slope-weighted errors, bias, alert sensitivity and false alerts.
5. Explain December 9's reported 22, 10.25 and dashboard zero; no arbitrary
   calibration to reproduce 22.
6. Pin full R/dependency lock and image digest, add data provenance and
   publication validation in Dagster; stage dashboard from a separate URL.
7. Require operational and scientific signoff; do not merge or publish on the
   basis of a synthetic smoke test.

## Historical incident evidence

Archived November 8 target output from the tabular_forecasting repository:
59/61 naive predictions were zero; 27 jurisdictions had positive counts in
their last four weeks but received zero. San Diego raw counts 4,4,11,5;
legacy naive 6.0, overlapping target; raw persistence at that origin is 5.
Philadelphia absent; LA stopped August 16; most states begin December 31 2023.
This snapshot is expected to fail the strict reference data contract, not
produce a fabricated forecast. The December 9 run has not been recovered.
