# Native reference staging wrapper

Registration payload `payloads/deployed/reference-simulator.json` embeds exact reference wrapper sources as text, so the RS builder cannot accidentally resolve a moving branch or require private Git credentials for wrapper code. The research package itself is fetched from the immutable public upstream commit, with its revision verified before installation. R 4.5.2 selected; dependencies are not yet locked to the author's original environment. Resource limits are initial estimates, not container measurements.

Entry point: `cd $SIMULATOR_CODE_DIR && Rscript --vanilla main.R`. Input configuration must provide a file named `mpox_combined_weekly.csv` with raw weekly count columns Jurisdiction,date_week_start,Cases for the exact eleven-series cohort. Explicit runtime parameters: input_semantics, as_of, input_sha256, source_release_id. No default legacy configuration, no missing-to-zero. The source must be a frozen snapshot with the exact SHA; a mutable latest URL is not acceptable.

Outputs: mpox_forecasts.csv (SD only), var_coefficients.csv, reference-receipt.json (downloadable provenance), results.json (consumed by RS). The first three are listed in the output manifest. All are staging-unvalidated and not approved for public publication.

The native contract is tested with the original historical workbook through Nov 3 2024 and a two-week target Nov 17. The paper reproduction and this test must pass before staging shadow publication. Historical replay is not an as-issued forecast.

Read-only native API audit from a temporary private Railway dev worker reached the institutional endpoint, but the available Hub credential was not paired with that endpoint, so it was not transmitted. Unauthenticated discovery received HTTP 401. No simulator or configuration was created, no access restriction bypassed, and the temporary worker was removed. Native registration payload is ready for execution once an authorized institutional route is available. No data gaps have been silently filled.
