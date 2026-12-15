# Regional mpox acceptance contract (shadow only)

## Forecast target

Do not confuse the research reference's t+2 target with a t+1 operational
request. Both horizons must be explicitly identified, fitted and scored.
Never relabel a t+2 output as t+1.

- Origin = last eligible, valid observation for a local model.
- Target = origin + 7*horizon_weeks days.
- Issue timestamp and data release timestamp are distinct from origin.
- A week already in progress is a current-week estimate, not a future-week forecast.
- A target with an observation in the input snapshot is ineligible for a prospective forecast.
- Missing observations are not zero. Retain genuine zeros and diagnose gaps.
- For multivariate reference models, require all specified predictor series and a common complete cutoff; distinguish that cutoff from the local origin.

## Promotion gate

1. Confirm actual jurisdiction IDs and full source coverage, including dashboard
   regions and the wider operational cohort. Record gaps, release lag, case
   definitions, raw vs adjusted semantics and revisions.
2. Compare same-source contiguous rolling histories; use disjoint model-selection
   and holdout origins with purged overlapping labels. Compare horizons separately.
3. Preserve baseline persistence and trailing-four-week mean as distinct methods.
   A model must not beat a baseline by dropping difficult evaluation origins.
4. Verify upstream model target, input window and units. Separate one-week
   operational methods from the pinned two-week research reference.
5. Recover original historical releases, forecasts, code and parameters for
   legacy replay. Do not treat a revised-data backtest as as-issued performance.
6. Preserve explicit withholding states, calibrated uncertainty or its absence,
   exact source checksums, model revision and issuance metadata.
7. Before public promotion, verify native ResilientSims contract, operational
   refresh and browser parity with existing observations and UI.

## Staging evidence

- regional_shadow.R: pinned two-week reference local methods, rolling backtests.
- tests/regional_horizon_audit.py: independent one-/two-week baseline and coverage audit.
- Both workflows write isolated artifacts only. No production publishing.
- Historical archive access and source equivalence remain unresolved.
