# Canonical recovery entrypoint: exact pinned research model, fixed cohort. Staging only.
source("reference_pipeline.R")
input_dir <- Sys.getenv("SIMULATOR_INPUT_DIR", unset=".")
output_dir <- Sys.getenv("SIMULATOR_OUTPUT_DIR", unset="./reference-output")
params_file <- Sys.getenv("SIMULATOR_RUNTIME_PARAMS_FILE",
                          unset=file.path(input_dir,"runtime_params.json"))
if (!file.exists(params_file)) stop("Explicit staging run parameters required")
params <- jsonlite::fromJSON(params_file)
if (!identical(params$input_semantics, "raw_weekly_counts") ||
    is.null(params$as_of) || is.null(params$input_sha256) ||
    is.null(params$source_release_id) || !nzchar(params$source_release_id))
  stop("Require raw_weekly_counts, as_of, source_release_id and input_sha256")
# Do not let legacy settings silently change the validated scientific specification.
if (any(c("roll_window","model_jurisdictions","portal_jurisdictions","n_lags","lambda",
          "last_data_date","start_date") %in% names(params)))
  stop("Legacy model settings are not supported by this reference entry point")
input_file <- file.path(input_dir,"mpox_combined_weekly.csv")
if (!file.exists(input_file)) stop("Missing mpox_combined_weekly.csv")
# A separate snapshot is required. The adjusted public feed is NOT equivalent to this.
input_sha <- digest::digest(file=input_file, algo="sha256")
if (!identical(tolower(params$input_sha256), input_sha)) stop("Snapshot checksum mismatch")
d <- read.csv(input_file, stringsAsFactors=FALSE, na.strings=c("","NA"))
prepared <- prepare_reference(d, params$as_of)
result <- run_reference(prepared)
if (!identical(digest::digest(file=input_file, algo="sha256"), input_sha))
  stop("Snapshot changed during simulation")
write_reference(prepared, result, input_file, output_dir, source_release_id=params$source_release_id)
message("Reference staging run complete; not approved for publication.")
