# Mpox zero and data audit — 2026-12-14 Pacific

## Reproduced failure, not just a hypothesis

Read-only job 152267119423 (run 49463794644) fetched the actual published CSV and current aggregate. Published SHA256 e45b493ce7fb5d3a3f834562d1868f7862113c43ed3e61276ede99eac5139a06, modified Dec 13 00:38:47 UTC. Aggregate SHA256 aff8d672c82d371bf6461fe8c229684273ded51ce5c6c5314e38b7059e1d169f, modified Dec 13 00:34:15 UTC.

Legacy main uses centered four-week smoothing, drops edge NAs, pivots without chronological sorting, then fills missing jurisdiction-week entries with zero and sets origin to maximum date across all series. Naive uses final training row. Independent replay of these steps on both the published observation rows and current aggregate reproduces origin Nov 22, target Dec 6, 60/61 missing jurisdictions at the origin (including SD), and SD naive zero. The raw SD series ends Nov 29 with eight cases; last four mean 10.25. Sorting alone does not fix the missing latest cell. The model target was already in the past at publication. This is a causal reproduction of the naive failure, not an exact replay of all historical simulator runtime settings or of the VAR coefficients.

## Corrected reference

Pinned research package 251f78c8a82d52cf5095e8f3c36e9bdf5a1c0cd3 and historical workbook SHA256 b738d54094aee2a8d40934c14e5183991f09f5a76ba96858cce5190cc942e018 reproduce all 15 manuscript metrics within 0.03 cases. Historical numerical reproduction is not proof of bit-identical author environment. Corrected adapter requires explicit complete weekly grid, fixed cohort, no missing-to-zero, raw counts, correct two-week horizon, and prospective target. Production simulator still points at legacy config 49; exact deployed runtime package/parameters and archived run 305 must be recovered. Existing dashboard staging default intentionally reads legacy feed for visual parity; its zero is not validated.

## Live data blockers

San Diego 236 weekly observations to Nov 29; historical overlap 98/98 exact. LA to Nov 22, overlap 88/98. Philadelphia 0 current aggregate rows. Eight other required predictors begin Dec 31 2023, end Nov 29 2026. Overlap agreement with research data varies from NYC 1/47 and Illinois 2/47 to Ohio 23/47. The public CDC transformed counts use adjusted report-week data, not necessarily the original event-week research counts. Do not fill Philadelphia with PA, or fill unavailable weeks with zero. Need source owner certification and dated data vintages.

## Current results

Verified R shadow run 49455560276, origin Nov 29, target Dec 13, AR 8.11838414, NB 6.94573692, ARIMA 5.55558405, persistence 8, reduced nine-series VAR 6.78042092. Current-week estimate, not an as-issued future forecast. Full eleven-series VAR withheld. Recent retrospective run 49462561866 scores 3 of 4 completed target weeks (Dec 6 observation unavailable): MAE AR 6.5147, NB 6.7824, ARIMA 3.4953, persistence 6.3333, reduced VAR 4.6068. These are revised-data retrospective metrics, not prospective accuracy.

## Release gates

1. Recover immutable original simulator input, configuration, model image/code hash and actual forecast artifact for Dec 9 run 305 / reconcile run 205 naming; preserve issue date, horizon, origin and target.
2. Recover and certify all eleven raw predictor series and reporting vintage; do not use a reduced cohort in the reference slot.
3. Use corrected reference in isolated runtime; verify direct input content hashes and exact run binding, no latest-run fallback, no duplicate release by input hash. Archive output and validation metadata before promotion.
4. Preserve the original React chart and deployment flags; swap only validated data connection, with explicit unavailable state for models with no valid forecast. A zero can be valid, but must be computed from validated inputs and a valid target, not imputed.
5. Score immutable as-issued forecasts against exact weekly observations, matched horizon and release; do not substitute retrospective values. Do not publish an uncalibrated interval.
6. No production change until full release validation. Current reference branch and frontend visual parity branch are separate from operational production.
