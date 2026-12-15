# Isolated ResilientSims-compatible entry point, NOT the production main.R.
# Run only in a dedicated staging simulator/configuration.
for(p in c("dplyr","tidyr","BigVAR","VARLASSOMpox"))
  suppressPackageStartupMessages(library(p,character.only=TRUE))
source("file_utils.R")
source("output_utils.R")
source("native_recovery.R")
input_dir <- get_input_dir()
output_dir <- get_output_dir()
params_file <- get_runtime_params_file(file.path(input_dir,"runtime_params.json"))
stopifnot(file.exists(params_file))
params <- jsonlite::fromJSON(params_file)
# Require explicit model identity and as-of rather than silently using all 61.
stopifnot(identical(params$mode,"native_shadow"),length(params$model_jurisdictions)>=2L,
  length(params$as_of)==1L,!is.na(as.Date(params$as_of)))
as_of <- as.Date(params$as_of)
j <- as.character(params$model_jurisdictions)
portal <- if(is.null(params$portal_jurisdictions))j else as.character(params$portal_jurisdictions)
stopifnot(length(portal)>0L,all(portal %in% j))
roll <- if(is.null(params$roll_window))4L else as.integer(params$roll_window)
lags <- if(is.null(params$n_lags))25L else as.integer(params$n_lags)
stopifnot(roll==4L,lags==25L)
input <- file.path(input_dir,"mpox_combined_weekly.csv")
stopifnot(file.exists(input))
raw <- read.csv(input,stringsAsFactors=FALSE)
raw$date_week_start <- as.Date(raw$date_week_start)
raw$Jurisdiction[raw$Jurisdiction %in% c("LA","Los Angeles County")] <- "LosAngelesCounty"
if(!is.null(params$last_data_date)) {
  cutoff <- as.Date(params$last_data_date)
  stopifnot(length(cutoff)==1L,!is.na(cutoff),cutoff<=as_of)
  raw <- raw[raw$date_week_start<=cutoff,]
}
p <- native_panel(raw,j,as_of,roll)
set.seed(42)
fit <- native_point(p,lags)
elig <- native_eligibility(p,raw)
fit$eligibility <- unname(elig[fit$jurisdiction])
dir.create(output_dir,recursive=TRUE,showWarnings=FALSE)
write.csv(fit,file.path(output_dir,"native_shadow_forecasts.csv"),row.names=FALSE,na="")
write.csv(p$train,file.path(output_dir,"native_training_panel.csv"),row.names=FALSE)
# Native shadow estimates are explicitly separated from portal forecasts.
# Do not publish a smoothed forecast as a raw count, even if the date is eligible.
obs <- raw[raw$Jurisdiction %in% portal & !is.na(raw$Cases)&raw$date_week_start<=as_of,]
write_forecasts_csv(obs,fit[FALSE,],portal,output_dir)
summary <- list(status="native_shadow_only",publishable=FALSE,model="native VARLASSOMpox point",
  forecast_origin_date=as.character(p$origin),forecast_date=as.character(p$target),
  as_of=as.character(as_of),horizon_weeks=2L,training_weeks=nrow(p$train),
  model_jurisdictions=as.list(j),jurisdictions=as.list(portal),latest_completed_by_jurisdiction=p$latest,
  smoothing="trailing four-week mean, forecasts smoothed level",methods=list(),
  shadow_methods=list("VAR_LASSO"),eligibility=as.list(elig),uncertainty="not calibrated",
  input_sha256=digest::digest(file=input,algo="sha256"),native_code_commit=Sys.getenv("GITHUB_SHA"))
jsonlite::write_json(list(summary=summary,plots=list(),history=list(),
  output_manifest=list("mpox_forecasts.csv","native_shadow_forecasts.csv","native_training_panel.csv")),
  file.path(output_dir,"results.json"),auto_unbox=TRUE,pretty=TRUE)
