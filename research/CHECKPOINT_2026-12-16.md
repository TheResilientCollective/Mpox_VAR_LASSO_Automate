# Mpox research checkpoint — 2026-12-16

## Scope and release boundary
Research branch only. Production simulator 8, configuration 49, storage, schedules, public forecast and UI are unchanged. Deployment repair lives in PR4 and workflow issue #83; research in workflow issue #86. Do not merge this research branch into a production release.

## Verified source audit
- Corrected aggregate SHA-256 ae35f89a5ae2eec74fb1da489f150df4e2d09bc428d3b55c815127d1c80cfe88; 9,518 rows, 61 original labels.
- CDC retrieval run 49897650013, 10,710 source records SHA-256 f82ccadf04bbc6a3ad1a84f0d320d0efd38cda4a81fc09b95e9eb99e0b16ddb6. Reporting area and summary rows keyed separately, no duplicate keys. Original fields and missing values retained.
- CNMI naming crosswalk verified against source week identities; 61 raw labels -> 60 canonical labels, all 9,518 input counts/dates unchanged. Common date span 2023-12-31 to 2026-11-22. This does not make a two-week-from-observation forecast prospective on December 16. Crosswalk candidate only, not applied to production.
- CDC m1: 614 numeric with '-' flag, 9,107 missing with '-', 989 numeric without flag. m3: 2,650 numeric with '-', 3,782 missing with '-', 4,278 numeric without flag. Flags alone cannot adjudicate observation validity; a blank notification count is not necessarily zero incident cases. Need source-year-specific semantics, not blanket substitution.

## First comparative experiment (completed)
Run https://github.com/TheResilientCollective/Mpox_VAR_LASSO_Automate/actions/runs/49897382834
San Diego target; fixed revised 10-region cohort (Philadelphia excluded, LA mapped to LosAngelesCounty), common corrected operational aggregate; expanding origin, identical 86 targets Jan 12 2025–Aug 30 2026; two weeks after observation origin, not two weeks after issuance. All six methods produced 86/86 forecasts. Native revision 251f78c8a82d52cf5095e8f3c36e9bdf5a1c0cd3; native AR 8 lags, native VAR 25 lags, lambda .1. No parameter tuning.

| Method | MAE | RMSE |
|---|---:|---:|
| Persistence | .767442 | 1.200775 |
| Trailing four-week mean | .726744 | .997089 |
| Native AR, rolling 52 weeks | .857863 | 1.271193 |
| Native VAR, rolling 52 weeks | .803287 | 1.133656 |
| Native AR, expanding common history | .780080 | 1.063934 |
| Native VAR, expanding common history | 1.131934 | 1.628699 |

Longer common history helps AR but hurts VAR in this retrospective development window. The simple mean leads on MAE and RMSE; this is not proof of superiority on surge detection or prospective performance. No uncertainty comparison or hypothesis test performed. A single later snapshot may embed subsequent revisions and noncausal preprocessing; not a vintage-aware validation. September 6 onward is not scored in this experiment, but later dates have been inspected in earlier repair diagnostics, so do not call that period a pristine holdout. A genuinely untouched prospective evaluation is required. No selection/promotion to production on this evidence.

## Next experiment (implemented)
Synthetic delay stress test, fixed one-week-from-issuance targets, same 86 targets. Compare uniform 1/2/3-week lags and mixed SD1/LA3/others2; persistence, trailing mean, regularized Poisson local/common history, local/long history, cross-region/common history. Predetermined alpha 1, lag offsets 0/1/3/7, scaling fit only on training data. Fit only labels available under stipulated local reporting lag. No extrapolated onset, no fitted actual reporting delay, no probabilities or intervals claimed. Run https://github.com/TheResilientCollective/Mpox_VAR_LASSO_Automate/actions/runs/49913050037 ; execution unverified at checkpoint.

## Next decision gates
1. Obtain read-only existing object history/version listing and original source release timestamps from David. Timestamped SD Tableau archives are a promising source. Fixed-key CDC/LA/SF paths are not themselves historical vintages. Avoid new infrastructure until inventory complete.
2. Confirm actual event-week definition and matured target with SD public health team; seek aggregate event-week-by-report-week counts including revisions. No patient-level records required.
3. Quantify performance on increasing-incidence windows with predeclared threshold and matched targets; assess paired uncertainty with time-block resampling. Compare delay-aware candidates only after vintage certification.
4. Only then run true as-issued nowcasting and probabilistic forecasting benchmarks. Keep legacy production repair independent.
