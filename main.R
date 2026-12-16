# Existing ResilientSims entry point, revised native VAR-LASSO engine.
source("file_utils.R")
source("forecast_utils.R")
source("output_utils.R")

params <- load_runtime_params(input_dir=get_input_dir())
input_file <- file.path(get_input_dir(),"mpox_combined_weekly.csv")
input_sha <- digest::digest(file=input_file,algo="sha256")
if(!is.null(params$input_sha256) && !identical(tolower(params$input_sha256),input_sha))stop("Input fingerprint mismatch")
output_dir<-get_output_dir()
if(any(file.exists(file.path(output_dir,c("mpox_forecasts.csv","results.json")))))stop("Use a clean simulator output directory")
data <- load_mpox_data(params)
params <- apply_data_defaults(params,data)
data <- data[data$Jurisdiction %in% params$model_jurisdictions,]
forecast_data <- prepare_forecast_data(data,params$roll_window,params$as_of,
  params$model_jurisdictions,params$portal_jurisdictions,params$last_data_date)
if(nzchar(forecast_data$reason)||!length(forecast_data$eligible_jurisdictions)){
  forecasts<-data.frame(date_week_start=as.Date(character()),jurisdiction=character(),
    method=character(),predicted=numeric(),lower_ci=numeric(),upper_ci=numeric())
  message("Forecast withheld: ",forecast_data$reason)
} else forecasts<-run_all_forecasts(forecast_data,params$roll_window,params$n_lags)
if(!identical(input_sha,digest::digest(file=input_file,algo="sha256")))stop("Input changed during execution")
forecast_data$input_sha256<-input_sha
forecast_data$input_semantics<-params$input_semantics %||% "existing_operational_aggregate"
forecast_data$source_release_id<-params$source_release_id %||% input_sha
forecast_data$methods<-unique(forecasts$method)
write_outputs(data_long=forecast_data$data_long,forecasts=forecasts,forecast_data=forecast_data,
  portal_jurisdictions=params$portal_jurisdictions)
message("Candidate complete; not approved for publication.")
