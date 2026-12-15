# Existing operational simulator; no research-model or cohort substitution.
library(VARLASSOMpox)
library(dplyr); library(tidyr); library(BigVAR)
source("file_utils.R"); source("forecast_utils.R"); source("output_utils.R")
params <- load_runtime_params(get_input_dir())
raw <- load_mpox_data(params)
params <- apply_data_defaults(params,raw)
cohort <- as.character(params$model_jurisdictions)
portal <- as.character(params$portal_jurisdictions)
stopifnot(length(cohort)>1L,!anyDuplicated(cohort),all(portal %in% cohort),
          params$n_lags>=1L,params$n_lags==as.integer(params$n_lags))
as_of <- if(is.null(params$as_of))as.Date(format(Sys.time(),"%Y-%m-%d",tz="America/Los_Angeles"))else as.Date(params$as_of)
stopifnot(length(as_of)==1L,!is.na(as_of))
issue <- as_of-as.POSIXlt(as_of)$wday
# For local methods, use each jurisdiction's own completed origin. VAR
# requires one synchronized panel containing ALL configured predictors.
results <- list(); status <- list()
record <- function(method,j,state,reason=NULL,p=NULL){
  status[[length(status)+1L]] <<- list(method=method,jurisdiction=j,status=state,reason=reason,
    origin=if(is.null(p))NULL else as.character(p$last_data_date),
    target=if(is.null(p))NULL else as.character(p$forecast_date))
}
eligible <- function(p,j) {
  if(p$forecast_date<issue)return("Historical target")
  if(any(raw$date_week_start[raw$Jurisdiction==j & !is.na(raw$Cases)]>=p$forecast_date))return("Target already observed")
  NULL
}
run_group <- function(js,methods,min_weeks) {
  p <- tryCatch(prepare_forecast_data(raw,params$roll_window,model_jurisdictions=js,as_of=as_of,min_weeks=min_weeks),error=function(e)e)
  targets <- intersect(js,portal)
  if(inherits(p,"error")){
    for(m in methods)for(j in targets)record(m,j,"withheld",conditionMessage(p))
    return(invisible(NULL))
  }
  usable <- targets[vapply(targets,function(j)is.null(eligible(p,j)),logical(1))]
  for(m in methods)for(j in setdiff(targets,usable))record(m,j,"withheld",eligible(p,j),p)
  if(!length(usable))return(invisible(NULL))
  set.seed(42)
  fit <- run_all_forecasts(p,params$roll_window,params$n_lags,methods)
  for(m in methods){
    x <- fit$forecasts[[m]]
    for(j in usable){
      if(is.null(x)||!j %in% x$jurisdiction){
        reason <- fit$errors[[m]]
        if(is.null(reason))reason <- "Native method returned no row"
        record(m,j,"withheld",reason,p)
      }else{
        results[[length(results)+1L]] <<- x[x$jurisdiction==j,,drop=FALSE]
        record(m,j,"candidate",p=p)
      }
    }
  }
}
run_group(cohort,"VAR_LASSO",max(80L,2L*params$n_lags+10L))
for(j in portal)run_group(j,c("AR1_DIFF","NAIVE"),8L)
f <- if(length(results))do.call(rbind,results)else data.frame(date_week_start=as.Date(character()),jurisdiction=character(),method=character(),predicted=numeric(),lower_ci=numeric(),upper_ci=numeric(),forecast_origin=character(),horizon_weeks=integer(),predictors=character())
stopifnot(!anyDuplicated(f[c("jurisdiction","method","date_week_start")]))
out <- get_output_dir()
dir.create(out,recursive=TRUE,showWarnings=FALSE)
obs <- raw[!is.na(raw$Cases)&raw$date_week_start<=as_of,]
write_forecasts_csv(obs,f,portal,out)
write.csv(f,file.path(out,"forecast_provenance.csv"),row.names=FALSE,na="")
summary <- list(status="operational_repair_candidate",publishable=FALSE,
  as_of=as.character(as_of),jurisdictions=as.list(portal),model_jurisdictions=as.list(cohort),
  methods=as.list(sort(unique(f$method))),roll_window=params$roll_window,n_lags=params$n_lags,
  lambda=.05,horizon_weeks=2L,estimand="trailing smoothed weekly counts",
  input_sha256=digest::digest(file=file.path(get_input_dir(),"mpox_combined_weekly.csv"),algo="sha256"),
  uncertainty="withheld pending calibration",method_status=status)
jsonlite::write_json(list(summary=summary,plots=list(),history=list(),output_manifest=list("mpox_forecasts.csv","forecast_provenance.csv")),file.path(out,"results.json"),auto_unbox=TRUE,pretty=TRUE,null="null")
cat("Operational candidate:",nrow(f),"forecast rows; original configured cohort:",length(cohort),"\n")
