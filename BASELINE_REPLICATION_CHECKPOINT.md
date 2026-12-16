# Baseline replication checkpoint — frozen December 15, 2026

Scope: reproduce Hannah Craddock's November 13, 2026 revised manuscript using her original research code and workbook, then run the closest feasible adaptation using available contemporary data. This is a baseline, not a model improvement project. Stop here until the project owner authorizes a separate improvement experiment.

## Scientific reference
Pinned upstream revision: 251f78c8a82d52cf5095e8f3c36e9bdf5a1c0cd3 (hanmacrad2/MpoxTimeSeriesForecastingSD).
Research data: Paper/data_mpox.xlsx, 1,078 observations (11 series × 98 weeks in 2023–2024); SHA-256 b738d54094aee2a8d40934c14e5183991f09f5a76ba96858cce5190cc942e018.
Method: original VAR_LASSO_FORECAST_TWO_STEP, first differences, lambda 0.1, 25 lags, two-week recursive refit, no smoothing.
Research reference and workbook unchanged. Original historical model reproduced Table 2 weighted RMSE/MAE/bias within rounding tolerance.

## Isolated Philadelphia loss
Source: successful historical sensitivity job 152678921070, run 49582898568. Same workbook, same 52-week initial training period, same 45 evaluation targets, same algorithm and settings; refit after removing Philadelphia only.
|Metric (cases)|Full 11 series|Reduced 10 series|Absolute change|
|---|---:|---:|---:|
|Slope-weighted RMSE|1.7979|1.8248|+0.0269|
|Slope-weighted MAE|1.5076|1.5163|+0.0087|
|Ordinary RMSE|1.4821|1.4888|+0.0067|
|Ordinary MAE|1.1604|1.1631|+0.0027|

Historical estimated penalty: +1.50% weighted RMSE, +0.58% weighted MAE, +0.45% ordinary RMSE, +0.23% ordinary MAE (rounded). This is a paired historical sensitivity on the manuscript evaluation set, not a prospective expected-error guarantee, nor an estimate of the contemporary effect of removing Philadelphia.

## Available-data operational baseline
Source: successful locked replay 49593779451 job 152718072997; raw data artifact 16905672603, results artifact 16908005357.
Exact same upstream forecasting function/settings, nine external predictors plus San Diego, no Philadelphia. No cumulative proxies, tuning, smoothing, imputation, or substitution. Fixed panel SHA-256 e177eff0b8eeeb1a86ea09220af2e83b7a7f753814f4600bd6d7138392c0c960. 100 complete weeks December 29, 2024–November 22, 2026 (1,000 observations). Uses CDC m1 reported weekly counts and available county counts. Contemporary feeds differ from the research workbook in coverage, vintage and potentially reporting semantics; thus only the method is replicated, not identical data. No splicing across vintages.

26 matched retrospective targets: MAE 2.6023, RMSE 4.6125, slope-weighted MAE 9.8076, slope-weighted RMSE 12.1814, bias -0.7418. These errors reflect contemporary data and epidemic behavior as well as model specification; cannot attribute them to Philadelphia loss. No calibrated prediction interval or prospective error estimate.

Latest common origin Nov 22, 2026; forecast target Dec 6, 2026; point estimate 10.952822 cases. As of Dec 15 this target is past, so it is not a current forecast. No production publication.

## Stop point
Freeze these two runs as canonical baseline checkpoints. Preserve the original full reference, retain the reduced baseline and its provenance. Cumulative-count experiments remain isolated research artifacts and are excluded from baseline. No further model/data improvements, alternative models, or production changes under this assignment. Philadelphia remains required by the paper; acquiring current data can enable a future full-cohort test. No claim that Philadelphia is unavailable from every source.
