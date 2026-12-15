# Staging only; never publishes to the operational object-storage path.
source("reference_pipeline.R")
load_reference()
base <- "https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
as_of <- as.Date(format(Sys.time(), "%Y-%m-%d",tz="America/Los_Angeles"))
issue <- as_of-as.POSIXlt(as_of)$wday
outdir <- "staging-output"
dir.create(outdir,showWarnings=FALSE)
snapshot <- function(path) {
  file <- tempfile(fileext=".csv")
  download.file(paste0(base,path),file,mode="wb",quiet=TRUE)
  list(data=read.csv(file,stringsAsFactors=FALSE),sha=digest::digest(file=file,algo="sha256"))
}
normalize <- function(x) {
  x <- x[,c("Jurisdiction","date_week_start","Cases")]
  x$Jurisdiction[x$Jurisdiction %in% c("LosAngelesCounty","Los Angeles County")] <- "LA"
  x$date_week_start <- parse_date(x$date_week_start,"source date")
  if (anyDuplicated(x[c("Jurisdiction","date_week_start")])) stop("Duplicate source keys")
  if (!is.numeric(x$Cases) || any(!is.na(x$Cases)&(!is.finite(x$Cases)|x$Cases<0|x$Cases!=floor(x$Cases))))
    stop("Invalid source counts")
  x
}
sd <- snapshot("california/mpox_sd_weekly_basic.csv")
ag <- snapshot("aggregated/mpox_aggregated.csv")
local <- normalize(sd$data)
live <- normalize(ag$data)
local <- local[local$Jurisdiction=="SanDiego" & local$date_week_start<issue,]
local <- local[order(local$date_week_start),]
stopifnot(nrow(local)>52, !anyNA(local$Cases), all(diff(as.integer(local$date_week_start))==7))
hist <- as.data.frame(readxl::read_excel("Paper/data_mpox.xlsx"))
hist <- hist[hist$Year>=2023,]
hist <- normalize(hist)
hist <- hist[hist$Jurisdiction %in% PREDICTORS,]
coverage <- lapply(PREDICTORS,function(j) {
  z <- live[live$Jurisdiction==j & !is.na(live$Cases),]
  list(jurisdiction=j,first=if(nrow(z))as.character(min(z$date_week_start))else NULL,
       latest=if(nrow(z))as.character(max(z$date_week_start))else NULL,
       rows=nrow(z))
})
# Compare like calendar weeks. Report only aggregate discrepancies, not restricted rows.
overlap <- merge(hist,live,by=c("Jurisdiction","date_week_start"),suffixes=c("_paper","_live"))
reconcile <- lapply(PREDICTORS,function(j){
  z <- overlap[overlap$Jurisdiction==j & complete.cases(overlap),]
  list(jurisdiction=j,weeks=nrow(z),equal_weeks=sum(z$Cases_paper==z$Cases_live),
       mae=if(nrow(z))mean(abs(z$Cases_paper-z$Cases_live))else NULL)
})
origin <- max(local$date_week_start)
target <- origin+14L
train <- data.frame(Week_Number=seq_len(nrow(local)),date_week_start=local$date_week_start,
                    SanDiego=local$Cases)
train <- train[train$date_week_start>=as.Date("2023-01-08"),]
train$Week_Number <- seq_len(nrow(train))
future <- data.frame(Week_Number=nrow(train)+1:2,date_week_start=origin+c(7L,14L),SanDiego=NA_real_)
# Each model is isolated: missing or failed models are not zeros.
record <- function(method,expr,variant="local_only") {
  tryCatch({
    x <- force(expr)
    x <- x[x$Jurisdiction=="SanDiego",]
    if(nrow(x)!=1L||as.Date(x$date_week_start)!=target||!is.finite(x$Predicted)||x$Predicted<0||!is.na(x$Actual))stop("Invalid model output")
    list(method=method,variant=variant,status="experimental",predicted=unname(x$Predicted),origin=as.character(origin),target=as.character(target))
  },error=function(e)list(method=method,variant=variant,status="failed",reason=conditionMessage(e)))
}
models <- list()
if(target>=issue && target>origin && as.integer(as_of-origin)<=20L) {
  models <- list(
    record("AR_LASSO",MpoxTimeSeriesForecastingSD::AR_model(train,future,future,"SanDiego",8,.1)$forecasts_ar_model),
    record("NB_AR_LASSO",MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(train,future,n_lags=8,lambda=.1)$results_df),
    record("ARIMA",MpoxTimeSeriesForecastingSD::ARIMA_model(train,future,future,"SanDiego",max_p=8)),
    record("NAIVE",MpoxTimeSeriesForecastingSD::NAIVE_PERSISTANCE_MODEL(train,future,future)$df_pred_results))
  # Deliberately NOT the paper's VAR: use only the nine currently complete series,
  # no imputation or silent geographic substitution. This is a shadow experiment.
  models[[5]] <- record("VAR_LASSO",{
    cohort <- setdiff(PREDICTORS,c("LA","Philadelphia"))
    grid <- train[,c("Week_Number","date_week_start")]
    for(j in cohort){
      h <- hist[hist$Jurisdiction==j,]
      l <- live[live$Jurisdiction==j,]
      if(j=="SanDiego") l <- local
      # Keep the paper vintage through its last week. Later counts come from
      # different surveillance products; explicitly unvalidated continuity.
      merged <- rbind(h,l[l$date_week_start>max(h$date_week_start),])
      grid[[j]] <- merged$Cases[match(grid$date_week_start,merged$date_week_start)]
      if(anyNA(grid[[j]])) stop("Incomplete shadow history for ",j)
    }
    f <- future[,c("Week_Number","date_week_start")]
    for(j in cohort) f[[j]] <- NA_real_
    MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(grid,f,f,.1,25)$df_pred_results
  },"reduced_9_series_mixed_source")
}
reference_reason <- tryCatch({
  # Test coverage; do not call this equivalent to the paper even if all series present.
  prepare_reference(live,as.character(as_of))
  "Raw-count equivalence and historical continuity not yet certified."
},error=function(e)conditionMessage(e))
obs <- tail(local,16)
data <- list(schema_version=1L,stage="staging",publishable=FALSE,
  status="experimental",reference_status="withheld",reason=reference_reason,
  as_of=as.character(as_of),model_revision=REFERENCE_SHA,
  run_id=Sys.getenv("GITHUB_RUN_ID"),commit=Sys.getenv("GITHUB_SHA"),
  source_sha256=list(sd=sd$sha,aggregate=ag$sha),
  origin=as.character(origin),target=as.character(target),
  target_relation=if(target>as_of)"future_week"else if(target>=issue)"current_week"else"past_week",
  observations=lapply(seq_len(nrow(obs)),function(i)list(date=as.character(obs$date_week_start[i]),cases=obs$Cases[i])),
  coverage=coverage,overlap=reconcile,models=models,
  limitations=c("Research reference withheld pending all required predictors and source reconciliation.",
    "Local models and reduced VAR are unvalidated shadow runs, not operational predictions.",
    "Reduced VAR excludes LA and Philadelphia and mixes original research and adjusted public counts.",
    "No calibrated prediction intervals. No production publication."))
jsonlite::write_json(data,file.path(outdir,"status.json"),auto_unbox=TRUE,pretty=TRUE,null="null",digits=8)
print(data$models)
cat("Staging status manifest generated; reference withheld:",reference_reason,"\n")
