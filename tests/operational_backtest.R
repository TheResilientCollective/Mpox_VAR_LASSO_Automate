# Same research algorithms, retrospective current-vintage data, not an as-issued replay.
source("reference_pipeline.R")
load_reference()
base <- "https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
fetch <- function(path) {
  f <- tempfile(fileext=".csv"); download.file(paste0(base,path),f,mode="wb",quiet=TRUE)
  list(data=read.csv(f,stringsAsFactors=FALSE),sha=digest::digest(file=f,algo="sha256"))
}
norm <- function(x) {
  x <- x[,c("Jurisdiction","date_week_start","Cases")]
  x$Jurisdiction[x$Jurisdiction %in% c("LosAngelesCounty","Los Angeles County")] <- "LA"
  x <- x[x$Jurisdiction %in% PREDICTORS,]
  x$date_week_start <- as.Date(x$date_week_start)
  stopifnot(!anyNA(x$date_week_start), all(as.POSIXlt(x$date_week_start)$wday==0),
            !anyDuplicated(x[c("Jurisdiction","date_week_start")]),
            all(is.na(x$Cases)|(is.finite(x$Cases)&x$Cases>=0&x$Cases==floor(x$Cases))))
  x
}
sd <- fetch("california/mpox_sd_weekly_basic.csv")
agg <- fetch("aggregated/mpox_aggregated.csv")
local <- norm(sd$data)
hist0 <- as.data.frame(readxl::read_excel("Paper/data_mpox.xlsx"))
hist <- norm(hist0[hist0$Year>=2023,])
live <- norm(agg$data)
asof <- as.Date(format(Sys.time(),"%Y-%m-%d",tz="America/Los_Angeles"))
issue <- asof-as.POSIXlt(asof)$wday
local <- local[local$date_week_start>=as.Date("2023-01-08") & local$date_week_start<issue,]
local <- local[order(local$date_week_start),]
stopifnot(all(local$Jurisdiction=="SanDiego"),!anyNA(local$Cases),
          all(diff(as.integer(local$date_week_start))==7))
h <- hist[hist$Jurisdiction=="SanDiego",]
stopifnot(all(h$Cases==local$Cases[match(h$date_week_start,local$date_week_start)]))
wide <- data.frame(Week_Number=seq_len(nrow(local)),date_week_start=local$date_week_start,SanDiego=local$Cases)
split <- function(x,start) {
  first <- match(as.Date(start),x$date_week_start)
  stopifnot(!is.na(first),first>53L)
  list(tr=x[seq_len(first-2L),,drop=FALSE],fu=x[(first-1L):nrow(x),,drop=FALSE])
}
quiet <- function(expr) {invisible(capture.output(value<-force(expr)));value}
local_models <- function(tr,fu) {
  list(
    AR_LASSO=quiet(MpoxTimeSeriesForecastingSD::AR_model(tr,fu,fu,"SanDiego",8,.1))$forecasts_ar_model,
    NB_AR_LASSO=quiet(MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(tr,fu,n_lags=8,lambda=.1))$results_df,
    ARIMA=quiet(MpoxTimeSeriesForecastingSD::ARIMA_model(tr,fu,fu,"SanDiego",max_p=8)),
    NAIVE=quiet(MpoxTimeSeriesForecastingSD::NAIVE_PERSISTANCE_MODEL(tr,fu,fu))$df_pred_results)
}
score <- function(items,truth,label) {
  scores <- lapply(names(items),function(k){
    x <- items[[k]];x<-x[x$Jurisdiction=="SanDiego",];x<-x[order(x$date_week_start),]
    stopifnot(!anyDuplicated(x$date_week_start),all(is.finite(x$Predicted)),all(x$Predicted>=0))
    ii <- match(x$date_week_start,truth$date_week_start)
    stopifnot(!anyNA(ii),all(ii>2),all(x$Actual==truth$SanDiego[ii]))
    out <- lapply(c("2025-01-01","2026-01-01"),function(start){
      keep <- x$date_week_start>=as.Date(start)
      e <- (x$Predicted-x$Actual)[keep]
      w <- pmax(0,truth$SanDiego[ii]-truth$SanDiego[ii-1])[keep]
      data.frame(experiment=label,model=k,start=start,n=length(e),mae=mean(abs(e)),rmse=sqrt(mean(e^2)),bias=mean(e),
         slope_mae=weighted.mean(abs(e),w),slope_rmse=sqrt(weighted.mean(e^2,w)),slope_bias=weighted.mean(e,w))
    })
    do.call(rbind,out)
  })
  do.call(rbind,scores)
}
recent_mode <- "--recent-only" %in% commandArgs(trailingOnly=TRUE)
window <- issue - 7L*(4:1)
first_target <- if(recent_mode) as.character(min(window)) else "2025-01-05"
s <- split(wide,first_target)
models <- local_models(s$tr,s$fu)
if(!recent_mode) scores <- score(models,wide,"local_revised_data")
# Construct fixed cohort, with original data through 2024-11-17 and explicit
# transition to adjusted surveillance data. This is not the eleven-series reference.
cohort <- setdiff(PREDICTORS,c("LA","Philadelphia"))
mix <- wide[,c("Week_Number","date_week_start")]
for (j in cohort) {
  old <- hist[hist$Jurisdiction==j,]; recent <- live[live$Jurisdiction==j,]
  if(j=="SanDiego") recent <- local
  combined <- rbind(old,recent[recent$date_week_start>max(old$date_week_start),])
  mix[[j]] <- combined$Cases[match(mix$date_week_start,combined$date_week_start)]
}
if (!anyNA(mix)) {
  sm <- split(mix,first_target)
  vv <- quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(sm$tr,sm$fu,sm$fu,.1,25))$df_pred_results
  if(recent_mode) models$VAR_LASSO_9_MIXED <- vv else scores <- rbind(scores,score(list(VAR_LASSO_9_MIXED=vv),wide,"mixed_source_revised_data"))
} else {
  message("Reduced cohort withheld: missing historical/calendar data")
}
if(recent_mode) {
  results <- lapply(names(models),function(method) {
    x<-models[[method]]
    x<-x[x$Jurisdiction=="SanDiego" & x$date_week_start %in% window,]
    x<-x[order(x$date_week_start),]
    ii<-match(x$date_week_start,wide$date_week_start)
    stopifnot(!anyNA(ii),all(x$Actual==wide$SanDiego[ii]),all(is.finite(x$Predicted)),all(x$Predicted>=0),!anyDuplicated(x$date_week_start))
    e<-x$Predicted-x$Actual
    list(method=method,n=nrow(x),mae=mean(abs(e)),bias=mean(e),rmse=sqrt(mean(e^2)),
      paired=lapply(seq_len(nrow(x)),function(i)list(target=as.character(x$date_week_start[i]),origin=as.character(x$date_week_start[i]-14L),observed=x$Actual[i],predicted=x$Predicted[i])))
  })
  report<-list(schema_version=1,stage="staging",publishable=FALSE,status="retrospective_revised_data",
    model_revision=REFERENCE_SHA,as_of=as.character(asof),run_id=Sys.getenv("GITHUB_RUN_ID"),
    window=as.character(window),observed_weeks=sum(window %in% wide$date_week_start),
    source_sha256=list(sd=sd$sha,aggregate=agg$sha),metrics=results,
    limitations=c("Not actually issued; current-vintage retrospective with revised observations.",
      "Full 11-series VAR withheld; reduced VAR mixes surveillance sources.","No ranking with this small sample."))
  jsonlite::write_json(report,"recent-lookback.json",pretty=TRUE,auto_unbox=TRUE,digits=8)
  cat("RECENT_LOOKBACK ",jsonlite::toJSON(report,auto_unbox=TRUE,digits=8),"\n",sep="")
  quit(status=0)
}
# Fixed cohort ablations on identical manuscript dates, actual R algorithms.
hw <- data.frame(Week_Number=seq_len(98),date_week_start=sort(unique(hist$date_week_start)))
for(j in PREDICTORS) {
  hh <- hist[hist$Jurisdiction==j,]
  hw[[j]]<-hh$Cases[match(hw$date_week_start,hh$date_week_start)]
}
stopifnot(!anyNA(hw))
cohorts <- list(full_11=PREDICTORS,no_philadelphia=setdiff(PREDICTORS,"Philadelphia"),
                no_philadelphia_la=cohort,no_illinois=setdiff(PREDICTORS,"Illinois"))
ablation <- lapply(names(cohorts),function(name){
  x <- hw[,c("Week_Number","date_week_start",cohorts[[name]])]
  t <- x[1:52,];f<-x[53:98,]
  res<-quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(t,f,f,.1,25))$df_pred_results
  res<-res[res$Jurisdiction=="SanDiego",];res<-res[order(res$date_week_start),]
  stopifnot(nrow(res)==45L,all(res$Actual==f$SanDiego[-1]))
  e<-res$Predicted-res$Actual; w<-pmax(diff(c(tail(t$SanDiego,1),f$SanDiego)),0)[-1]
  data.frame(cohort=name,n=length(e),mae=mean(abs(e)),rmse=sqrt(mean(e^2)),
    bias=mean(e),slope_mae=weighted.mean(abs(e),w),slope_rmse=sqrt(weighted.mean(e^2,w)),slope_bias=weighted.mean(e,w))
})
ablation<-do.call(rbind,ablation)
print(scores);print(ablation)
jsonlite::write_json(list(status="experimental_not_publishable",model_revision=REFERENCE_SHA,
  source_sha256=list(sd=sd$sha,aggregate=agg$sha),as_of=as.character(asof),
  metrics=scores,ablations=ablation,limitations=c("Revised-data retrospective, not an as-issued backtest.",
    "Mixed-source nine-series model not equivalent to original paper.","No calibrated intervals.")),
  "r-backtest-results.json",pretty=TRUE,auto_unbox=TRUE)
cat("Exact research algorithm retrospective experiments completed.\n")
