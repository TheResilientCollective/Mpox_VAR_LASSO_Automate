# Extended reporting-lag red-team review (2026-12-14)

Release decision: HOLD extended-horizon promotion until real model run and browser checks pass.

## Findings
- Existing scheduled workflow on main is pinned to the old two-week adapter and
  updates only staging/mpox-regional-output. The extended branch is not yet
  automatically refreshed. After validation, prefer one pinned scheduled run
  and a single coherent manifest, not independent stale feeds.
- The original two-week browser test cannot certify the extended adapter. The
  revised preview test requires explicit horizon metadata and tests each feed's
  failure behavior independently.
- LA source, stored county series and aggregate agree through Nov 22 (237
  observations). Three weeks are required to reach Dec 13; no fresh source
  observations may be invented. Four-week cap is an operational policy, not a
  scientific finding.
- Independent calculation from archived aggregate SHA256
  aff8d672c82d371bf6461fe8c229684273ded51ce5c6c5314e38b7059e1d169f:
  at h=3, persistence=2 and mean4=7. Same selection/holdout partitions as R
  yield selection MAE 2.8462 vs 2.7692 and holdout MAE 2.3913 vs 2.6087.
  Mean4 fails the holdout baseline gate if selected. Do not promote it based
  on its two-week performance. Await ARIMA and full model gate.
- Longer ARIMA is a separate native multi-step implementation; it must not be
  presented as the original research AR-LASSO or VAR-LASSO. No calibrated
  intervals; experimental current-week estimate only.
- LA scraper has a separate missing-to-zero fix pending deployment. CDC
  regional zeros may reflect reporting semantics; matching source counts does
  not establish epidemiological completeness.
- Historical vintage replay and the original VAR-LASSO run 305 remain
  unresolved. Do not claim they are repaired by this change.
- If no longer-horizon candidate clears the gate, keep an explicit unavailable
  state. Any persistence-only operational fallback should be a predeclared,
  visibly labeled policy, not post-hoc selection on the holdout.
