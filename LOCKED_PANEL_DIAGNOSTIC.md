# Locked-panel diagnostic, 2026-12-15

Sources: successful run 49593779451, exact archived panel artifact 16905672603
(panel SHA256 e177eff0b8eeeb1a86ea09220af2e83b7a7f753814f4600bd6d7138392c0c960);
replay artifact 16908005357. Original research counts from reconciliation
run 49487553012 artifact 16853758066. No refit or change of production.

## Error concentration

26 targets May 31–November 22. On November 1 SD observed 20 after 6 the
previous week; VAR 2.598, AR-LASSO 3.988, persistence 3, ARIMA 2.827,
NB-AR-LASSO 2.044. Weight 14 of total 30. This target alone accounts for
95.24% of VAR weighted squared error, 92.94% of AR-LASSO, 93.85% of
persistence, 93.46% of ARIMA, 93.52% of NB. Together with October 11
(7 observed), these targets explain 98.94% of VAR weighted squared error.

Removing November 1 as a *diagnostic only*, not a replacement performance
claim, weighted RMSE is VAR 3.639, AR-LASSO 4.128, persistence 4.070,
ARIMA 4.248, NB 4.421. Keep all targets in headline scores.
VAR predicted 2.66 and 2.43 for September 27 and October 4 (both observed 1),
then 1.76 for October 11 (observed 7). Weak early signal, no reliable warning.
November 22: observed 6, VAR 16.22, AR-LASSO 28.01, persistence 13.
All lag the large rise; VAR is less overshooting than AR-LASSO on decline.

## Surveillance integrity: urgent

The complete m1 panel is not necessarily epidemiologically informative.
From archived raw NNDSS, by MMWR year, through most recent available week:
| Jurisdiction | 2025 sum m1 | 2025 max m3 | 2026 sum m1 | 2026 max m3 |
|---|---:|---:|---:|---:|
| Georgia | 1 | 80 | 0 | 27 |
| Illinois | 2 | 213 | 0 | 50 |
| Massachusetts | 4 | 57 | 2 | 54 |
| New Jersey | 2 | 32 | 3 | 23 |
| Colorado | 9 | 24 | 21 | 49 |
| Ohio | 0 | 33 | 31 | 36 |
| NYC | 237 | 399 | 129 | 212 |
| NY | 52 | 52 | 35 | 36 |

m3 maximum is not necessarily final YTD or incidence. Nonetheless Georgia
2026 week 42 m3 rises 18 to 27 while m1 is '-' (no cases reported).
A valid zero in the m1 product cannot be treated as zero underlying incidence.
A valid complete panel can contain practically constant predictor series.
This likely contributes to changes in lag relationships; cannot attribute them
to epidemiological change alone.

Exploratory raw-level maximum positive Pearson correlation at leads 1–25:
LA original 0.27 at lag12, 2025 panel 0.28 at lag1, 2026 panel 0.53 at lag4;
NYC original 0.29 lag13, 2025 0.61 lag5, 2026 0.69 lag7.
Georgia/Illinois constant in 2026 and undefined correlations. These maxima
are descriptive, selected over lags, not inferential, use unequal periods,
and confound source and epidemic changes. Do not retune from them.

## Decision
Do not discard the outbreak or promote a new model on this retrospective
sample. Preserve frozen reference and m1 results. Test current-year YTD net
increments using correct reference year, explicitly signed revisions,
gap flags, and a pre-specified revision-aware count reconstruction if needed.
Compare on identical origins/training spans wherever feasible, do not treat
net increments as raw incidence or leak later revisions into an as-issued
test. Consider a separate early-warning endpoint, e.g. detecting incidence
rise, only after the input semantics are settled. Current forecast target
still stale because LA ends Nov 22; no publication.
