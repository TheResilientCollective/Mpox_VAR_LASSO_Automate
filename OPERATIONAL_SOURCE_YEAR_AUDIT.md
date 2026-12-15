# Operational source audit: NNDSS reporting-year semantics
Date: 2026-12-15. Read-only review; no changes to Dagster production.

CDC official metadata https://data.cdc.gov/NNDSS/NNDSS-Weekly-Data/x9gk-5huc defines m1 as current-week counts, m3 as cumulative YTD CURRENT MMWR year and m4 as cumulative YTD PREVIOUS MMWR year. U/N/NN/NP/NC flags are not true zeros; "-" denotes no cases reported, not absence of infection.

In resilient_workflows_public master, workflows/pathogens/src/pathogens/assets/cdc_nnds.py, calculate_correct_count replaces historical rows' m3 with m4, but leaves year and epiweek unchanged. Thus the code assigns prior-year cumulative counts to current-row year before differencing. E.g., 2025 row m4 represents 2024, not corrected 2025. This is a confirmed semantic code defect; its exact effect on the current deployed aggregate has not yet been independently quantified. The same helper is shared by other diseases; do not apply an untested global change.

Additional defects: numeric conversion fills missing flags with zero; pagination has no explicit stable order and page errors are logged without aborting; centered redistribution of negative cumulative differences can use later weeks. These matter for historical vintage evaluation.

Required repair: maintain as-released m1 and flags as one explicit product; m3 current-year cumulative and m4 previous-year cumulative as separate fields with the correct reference year. If deriving a revised historical weekly series, join m4 by its true year and week, validate uniqueness and completeness, document its revision timing; never use m4 from a 2025 row as 2025 incidence. Do not conflate retrospective reconstruction with as-issued forecasting. Preserve the existing aggregate until a scoped mpox-only regression is validated.

Current 2026-12-15 preflight: LA last week Nov 22, SD and eight NNDSS series Nov 29; Philadelphia missing. Removing Philadelphia alone still leaves common origin Nov 22, target Dec 6, already observed/past at Dec 15 issue. Need fresh LA data or independent explicitly labeled local model; do not move target artificially.

Operational sensitivity workflow uses existing aggregate for revised-data diagnosis only, not promotion. Treat historical scores from this source as potentially affected by the year mapping defect.
