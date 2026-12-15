# Fixed, locked ten-series reported-count panel: retrospective and latest-origin
# diagnostic only. No changes to the scientific reference or production.
source("reference_pipeline.R")
load_reference()
dir.create("locked-operational-results",showWarnings=FALSE)
m <- jsonlite::read_json("locked-operational-data/manifest.json",simplifyVector=TRUE)
path <- "locked-operational-data/panel.csv"
stopifnot(identical(digest::digest(file=path,algo="sha256"),m$panel_sha256))
cohort <- setdiff(PREDICTORS,"Philadelphia")
stopifnot(identical(cohort,m$cohort))
d <- read.csv(path,stringsAsFactors=FALSE)
d$date_week_start <- as.Date(d$date_week_start)
dates <- seq(as.Date(m$start),as.Date(m$origin),by="7 days")
stopifnot(length(dates)>=78L,nrow(d)==length(dates)*length(cohort),
          !anyDuplicated(d[c("Jurisdiction","date_week_start")]),!anyNA(d$Cases))
p <- data.frame(Week_Number=seq_along(dates),date_week_start=dates)
for(j in cohort){x<-d[d$Jurisdiction==j,];p[[j]]<-x$Cases[match(dates,x$date_week_start)]}
stopifnot(!anyNA(p),all(as.matrix(p[,cohort])>=0),all(as.matrix(p[,cohort])==floor(as.matrix(p[,cohort]))))
quiet <- function(expr){invisible(capture.output(value<-force(expr)));value}
predict_all <- function(tr,fu){
  stopifnot(nrow(fu)==2L,all(is.na(fu[,cohort])))
  v<-quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(tr,fu,fu,.1,25))$df_pred_results
  cols<-c("Week_Number","date_week_start","SanDiego")
  t<-tr[,cols];f<-fu[,cols]
  a<-quiet(MpoxTimeSeriesForecastingSD::AR_model(t,f,f,"SanDiego",8,.1))$forecasts_ar_model
  n<-quiet(MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(t,f,n_lags=8,lambda=.1))$results_df
  i<-quiet(MpoxTimeSeriesForecastingSD::ARIMA_model(t,f,f,"SanDiego",max_p=8))
  out<-c(VAR_10=v$Predicted[v$Jurisdiction=="SanDiego"],AR_LASSO=a$Predicted,NB_AR_LASSO=n$Predicted,ARIMA=i$Predicted,NAIVE=tail(t$SanDiego,1))
  stopifnot(length(out)==5L,all(is.finite(out)),all(out>=0));out
}
rows<-list()
# Pre-specified most recent 26 targets, matched to previous operational replay.
for(k in seq.int(nrow(p)-27L,nrow(p)-2L)){
  tr<-p[seq_len(k),];fu<-p[k+1:2,]
  actual<-fu$SanDiego[2];w<-max(actual-fu$SanDiego[1],0)
  for(j in cohort)fu[[j]]<-NA_real_
  v<-predict_all(tr,fu)
  rows[[length(rows)+1L]]<-data.frame(origin=tr$date_week_start[k],target=fu$date_week_start[2],actual=actual,weight=w,method=names(v),predicted=as.numeric(v))
}
results<-do.call(rbind,rows)
score<-function(x){e<-x$predicted-x$actual;c(n=nrow(x),mae=mean(abs(e)),rmse=sqrt(mean(e^2)),bias=mean(e),weighted_mae=weighted.mean(abs(e),x$weight),weighted_rmse=sqrt(weighted.mean(e^2,x$weight)),weighted_bias=weighted.mean(e,x$weight))}
scores<-do.call(rbind,lapply(split(results,results$method),score))
print(round(scores,4))
write.csv(results,"locked-operational-results/replay.csv",row.names=FALSE)
write.csv(scores,"locked-operational-results/scores.csv")
fu<-data.frame(Week_Number=nrow(p)+1:2,date_week_start=as.Date(m$origin)+c(7L,14L))
for(j in cohort)fu[[j]]<-NA_real_
v<-predict_all(p,fu)
latest<-data.frame(method=names(v),prediction=as.numeric(v),origin=m$origin,target=m$target,classification=m$target_status,publishable=FALSE)
print(latest)
write.csv(latest,"locked-operational-results/latest_origin_diagnostic.csv",row.names=FALSE)
# Independently run the four exact local methods at the latest local origin,
# even when the multivariate origin is stale. Use the full contiguous SD history
# from the original training start, and report separately, never as VAR.
sdpath<-"locked-operational-data/sd.csv"
stopifnot(identical(digest::digest(file=sdpath,algo="sha256"),m$sd_sha256))
sd<-read.csv(sdpath);sd$date_week_start<-as.Date(sd$date_week_start)
sd<-sd[sd$date_week_start>=as.Date("2023-01-08"),];sd<-sd[order(sd$date_week_start),]
stopifnot(all(diff(as.integer(sd$date_week_start))==7),!anyNA(sd$Cases),nrow(sd)>=52)
tr<-data.frame(Week_Number=seq_len(nrow(sd)),date_week_start=sd$date_week_start,SanDiego=sd$Cases)
o<-max(tr$date_week_start);fu<-data.frame(Week_Number=nrow(tr)+1:2,date_week_start=o+c(7L,14L),SanDiego=NA_real_)
a<-quiet(MpoxTimeSeriesForecastingSD::AR_model(tr,fu,fu,"SanDiego",8,.1))$forecasts_ar_model
n<-quiet(MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(tr,fu,n_lags=8,lambda=.1))$results_df
i<-quiet(MpoxTimeSeriesForecastingSD::ARIMA_model(tr,fu,fu,"SanDiego",max_p=8))
v<-c(AR_LASSO=a$Predicted,NB_AR_LASSO=n$Predicted,ARIMA=i$Predicted,NAIVE=tail(tr$SanDiego,1))
stopifnot(length(v)==4L,all(is.finite(v)),all(v>=0))
target<-o+14L;issue<-as.Date(m$issue_week)
local<-data.frame(method=names(v),prediction=as.numeric(v),origin=as.character(o),target=as.character(target),classification=if(target>issue)"future_week" else if(target==issue)"current_week" else "past",publishable=FALSE)
print(local);write.csv(local,"locked-operational-results/latest_local.csv",row.names=FALSE)
stopifnot(identical(digest::digest(file=path,algo="sha256"),m$panel_sha256))
cat("Verified locked panel hash before and after fitting. No production publication.\n")
