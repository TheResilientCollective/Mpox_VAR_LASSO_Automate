# Existing ResilientSims entry point: native methods, explicit per-origin cohorts.
# Keep experimental until this exact implementation passes release gates.
for(p in c("dplyr","tidyr","BigVAR","bigtime","VARLASSOMpox"))
  suppressPackageStartupMessages(library(p,character.only=TRUE))
source("file_utils.R")
source("output_utils.R")
source("native_recovery.R")
params <- load_runtime_params(get_input_dir())
input <- file.path(get_input_dir(),"mpox_combined_weekly.csv")
stopifnot(file.exists(input))
raw <- read.csv(input,stringsAsFactors=FALSE)
stopifnot(all(c("Jurisdiction","date_week_start","Cases") %in% names(raw)))
raw$Jurisdiction[raw$Jurisdiction %in% c("LA","Los Angeles County")] <- "LosAngelesCounty"
raw$date_week_start <- as.Date(raw$date_week_start)
stopifnot(!anyNA(raw$date_week_start),!anyNA(raw$Jurisdiction),
  !anyDuplicated(raw[c("Jurisdiction","date_week_start")]),is.numeric(raw$Cases),
  all(as.POSIXlt(raw$date_week_start)$wday==0L),
  all(is.na(raw$Cases)|(is.finite(raw$Cases)&raw$Cases>=0&raw$Cases==floor(raw$Cases))))
as_of <- if(is.null(params$as_of))as.Date(format(Sys.time(),"%Y-%m-%d",tz="America/Los_Angeles"))else as.Date(params$as_of)
stopifnot(length(as_of)==1L,!is.na(as_of))
issue <- as_of-as.POSIXlt(as_of)$wday
cutoff <- if(is.null(params$last_data_date))issue-1L else min(as.Date(params$last_data_date),issue-1L)
stopifnot(!is.na(cutoff))
normalize <- function(j){j[j %in% c("LA","Los Angeles County")] <- "LosAngelesCounty";unique(j)}
cohort <- if(is.null(params$model_jurisdictions))sort(unique(raw$Jurisdiction))else normalize(as.character(params$model_jurisdictions))
portal <- if(is.null(params$portal_jurisdictions))cohort else normalize(as.character(params$portal_jurisdictions))
stopifnot(length(cohort)>0L,length(portal)>0L,all(portal %in% cohort))
lags <- as.integer(params$n_lags); window <- as.integer(params$roll_window)
stopifnot(length(lags)==1L,lags>=1L,lags<=25L,length(window)==1L,window>=1L,window<=52L)
# Explicit raw case-count estimand, as in the research model. Rolling mean is
# the naive baseline only. No centered smoothing or imputed training counts.
data <- raw[raw$date_week_start<=cutoff,]
panels <- list(); records <- list(); forecasts <- list()
append_result <- function(x,p,method,cohort_used) {
  if(nrow(x)!=1L||!is.finite(x$predicted)||x$predicted<0||
     x$date_week_start!=p$target||!x$jurisdiction %in% portal)stop("Invalid method result")
  x$forecast_origin <- as.character(p$origin)
  x$horizon_weeks <- 2L
  x$predictors <- paste(cohort_used,collapse=";")
  forecasts[[length(forecasts)+1L]] <<- x
}
status <- function(j,method,state,reason=NULL,p=NULL,predictors=j) {
  records[[length(records)+1L]] <<- list(jurisdiction=j,method=method,status=state,reason=reason,
    origin=if(is.null(p))NULL else as.character(p$origin),target=if(is.null(p))NULL else as.character(p$target),
    predictors=as.list(predictors))
}
for(j in cohort){
  p <- tryCatch(native_panel(data,j,as_of,roll_window=1L,min_weeks=max(52L,2L*lags+10L)),error=function(e)e)
  if(inherits(p,"error")) {
    if(j %in% portal)for(m in c("VAR_LASSO","AR_LASSO","NAIVE"))status(j,m,"withheld",conditionMessage(p))
    next
  }
  # Exclude targets observed after the requested training cutoff, or stale targets.
  gate <- native_eligibility(p,raw)
  if(gate[[j]]!="experimental_current_or_future") {
    if(j %in% portal)for(m in c("VAR_LASSO","AR_LASSO","NAIVE"))status(j,m,"withheld",gate[[j]],p)
    next
  }
  panels[[j]] <- p
  if(!j %in% portal)next
  for(m in c("NAIVE","AR_LASSO")){
    tryCatch({
      value <- if(m=="NAIVE")mean(tail(p$train[[j]],window))else {
        a <- VARLASSOMpox::AR_model(p$train,p$future,p$future,j,n_lags=lags,n_step_ahead=2)
        stopifnot(nrow(a)==1L,as.Date(a$date_week_start)==p$target,is.na(a$Actual))
        a$Predicted
      }
      x <- data.frame(date_week_start=p$target,jurisdiction=j,method=m,predicted=value,lower_ci=NA_real_,upper_ci=NA_real_)
      append_result(x,p,m,j);status(j,m,"experimental",p=p)
    },error=function(e)status(j,m,"withheld",conditionMessage(e),p))
  }
}
# A multivariate fit uses only the explicitly configured series with the same
# completed origin. No zero-padding, no mixing reporting vintages, no stale
# cross-jurisdiction labels. Cohort is recorded for every result.
groups <- split(names(panels),vapply(panels,function(p)as.character(p$origin),character(1)))
for(g in groups){
  targets <- intersect(g,portal)
  if(!length(targets))next
  if(length(g)<2L){for(j in targets)status(j,"VAR_LASSO","withheld","No same-origin predictor cohort",panels[[j]],g);next}
  tryCatch({
    p <- native_panel(data,g,as_of,roll_window=1L,min_weeks=max(80L,2L*lags+10L))
    set.seed(42)
    x <- native_point(p,lags)
    for(j in targets){
      append_result(x[x$jurisdiction==j,,drop=FALSE],p,"VAR_LASSO",g)
      status(j,"VAR_LASSO","experimental",p=p,predictors=g)
    }
  },error=function(e)for(j in targets)status(j,"VAR_LASSO","withheld",conditionMessage(e),panels[[j]],g))
}
if(!length(forecasts))stop("No eligible native model forecasts; refuse publication")
f <- do.call(rbind,forecasts)
stopifnot(!anyDuplicated(f[c("jurisdiction","method","date_week_start")]))
out <- get_output_dir()
dir.create(out,recursive=TRUE,showWarnings=FALSE)
obs <- raw[raw$Jurisdiction %in% portal & !is.na(raw$Cases)&raw$date_week_start<=as_of,]
# Keep the standard output filename; experimental metadata prevents public promotion.
write_forecasts_csv(obs,f,portal,out)
write.csv(f,file.path(out,"forecast_provenance.csv"),row.names=FALSE,na="")
summary <- list(status="native_candidate",publishable=FALSE,as_of=as.character(as_of),
  forecast_origin_date=as.character(max(as.Date(f$forecast_origin))),forecast_date=as.character(max(f$date_week_start)),
  horizon_weeks=2L,jurisdictions=as.list(portal),model_jurisdictions=as.list(cohort),
  methods=as.list(sort(unique(f$method))),estimand="raw weekly reported cases",
  naive_window=window,n_lags=lags,uncertainty="not calibrated; omitted",
  input_sha256=digest::digest(file=input,algo="sha256"),model_code_commit=Sys.getenv("GITHUB_SHA"),
  package_version=as.character(packageVersion("VARLASSOMpox")),method_status=records)
jsonlite::write_json(list(summary=summary,plots=list(),history=list(),output_manifest=list("mpox_forecasts.csv","forecast_provenance.csv")),file.path(out,"results.json"),auto_unbox=TRUE,pretty=TRUE,null="null")
cat("Native candidate complete:",nrow(f),"forecast rows\n")
