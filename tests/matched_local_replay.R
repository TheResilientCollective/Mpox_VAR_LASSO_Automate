# Same vintage, same dates, same local training history as the latest local forecast.
# No tuning or model replacement; report all methods, not a chosen winner.
source("reference_pipeline.R")
load_reference()
dir.create("local-matched-evidence",showWarnings=FALSE)
m<-jsonlite::read_json("locked-operational-data/manifest.json",simplifyVector=TRUE)
path<-"locked-operational-data/sd.csv"
stopifnot(identical(digest::digest(file=path,algo="sha256"),m$sd_sha256))
sd<-read.csv(path);sd$date_week_start<-as.Date(sd$date_week_start)
sd<-sd[sd$date_week_start>=as.Date("2023-01-08"),];sd<-sd[order(sd$date_week_start),]
stopifnot(!anyNA(sd$Cases),all(diff(as.integer(sd$date_week_start))==7),!anyDuplicated(sd$date_week_start))
p<-data.frame(Week_Number=seq_len(nrow(sd)),date_week_start=sd$date_week_start,SanDiego=sd$Cases)
quiet<-function(expr){invisible(capture.output(value<-force(expr)));value}
fit<-function(tr){
 o<-max(tr$date_week_start)
 f<-data.frame(Week_Number=nrow(tr)+1:2,date_week_start=o+c(7L,14L),SanDiego=NA_real_)
 a<-quiet(MpoxTimeSeriesForecastingSD::AR_model(tr,f,f,"SanDiego",8,.1))$forecasts_ar_model
 n<-quiet(MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(tr,f,n_lags=8,lambda=.1))$results_df
 i<-quiet(MpoxTimeSeriesForecastingSD::ARIMA_model(tr,f,f,"SanDiego",max_p=8))
 for(x in list(a,n,i))stopifnot(nrow(x)==1L,as.Date(x$date_week_start)==o+14L,is.na(x$Actual))
 v<-c(AR_LASSO=a$Predicted,NB_AR_LASSO=n$Predicted,ARIMA=i$Predicted,NAIVE=tail(tr$SanDiego,1))
 stopifnot(length(v)==4L,all(is.finite(v)),all(v>=0));v
}
# Match the 26 reference replay targets exactly, using the full local history.
target_dates<-seq(as.Date(m$origin)-25L*7L,as.Date(m$origin),by="7 days")
rows<-lapply(seq_along(target_dates),function(j){
 t<-target_dates[j];k<-match(t,p$date_week_start);stopifnot(!is.na(k),k>54)
 tr<-p[seq_len(k-2L),];v<-fit(tr)
 data.frame(origin=max(tr$date_week_start),target=t,actual=p$SanDiego[k],weight=max(p$SanDiego[k]-p$SanDiego[k-1L],0),method=names(v),prediction=as.numeric(v))
})
x<-do.call(rbind,rows)
score<-function(y){e<-y$prediction-y$actual;c(n=nrow(y),mae=mean(abs(e)),rmse=sqrt(mean(e^2)),bias=mean(e),weighted_rmse=sqrt(weighted.mean(e^2,y$weight)))}
s<-do.call(rbind,lapply(split(x,x$method),score));print(round(s,4))
v<-fit(p)
future<-data.frame(method=names(v),prediction=as.numeric(v),origin=max(p$date_week_start),target=max(p$date_week_start)+14L,publishable=FALSE)
print(future);write.csv(x,"local-matched-evidence/replay.csv",row.names=FALSE);write.csv(s,"local-matched-evidence/scores.csv");write.csv(future,"local-matched-evidence/future.csv",row.names=FALSE)
# Reconcile against previously archived future predictions; fail on drift.
prior<-read.csv("prior-results/latest_local.csv")
stopifnot(identical(as.character(prior$method),as.character(future$method)),all(abs(prior$prediction-future$prediction)<1e-8))
cat("PASS: same frozen data and local model results; no prospective validation or publication.\n")
