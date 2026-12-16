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
forecasts<-run_operational_forecasts(forecast_data,params$allow_ar_fallback %||% TRUE,params$last_data_date)
if(!nrow(forecasts))message("Forecast withheld: ",forecast_data$reason)
if(!identical(input_sha,digest::digest(file=input_file,algo="sha256")))stop("Input changed during execution")
forecast_data$input_sha256<-input_sha
forecast_data$input_semantics<-params$input_semantics %||% "existing_operational_aggregate"
forecast_data$source_release_id<-params$source_release_id %||% input_sha
forecast_data$methods<-unique(forecasts$method)
forecast_data$forecast_jurisdictions<-unique(forecasts$jurisdiction)
# Deployment owner must explicitly enable release on the verified operational
# configuration. A stale run or empty forecast set is never publishable.
forecast_data$publishable<-isTRUE(params$enable_publication) && nrow(forecasts)>0L &&
  identical(as.character(forecast_data$as_of),format(Sys.time(),"%Y-%m-%d",tz="America/Los_Angeles"))
forecast_data$primary_forecasts<-lapply(forecast_data$forecast_jurisdictions,function(j){
  r<-forecasts[forecasts$jurisdiction==j,];r<-r[match(if(any(r$method=="VAR_LASSO"))"VAR_LASSO" else "AR_LASSO",r$method),]
  list(jurisdiction=j,method=r$method,origin=as.character(r$date_week_start-14L),target=as.character(r$date_week_start),classification=if(r$date_week_start>forecast_data$issue_week)"future_week" else "current_week")
})
write_outputs(data_long=forecast_data$data_long,forecasts=forecasts,forecast_data=forecast_data,
  portal_jurisdictions=params$portal_jurisdictions)
message(if(isTRUE(forecast_data$publishable)) "Release candidate complete; downstream publication checks still required." else "Candidate complete; not approved for publication.")
