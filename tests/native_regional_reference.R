# Inspect the native VAR output for every jurisdiction in the fixed reduced cohort.
# This is a diagnostic on the already-frozen panel, not a new model or release.
source("reference_pipeline.R")
load_reference()
dir.create("regional-reference-evidence",showWarnings=FALSE)
m<-jsonlite::read_json("locked-operational-data/manifest.json",simplifyVector=TRUE)
path<-"locked-operational-data/panel.csv"
stopifnot(identical(digest::digest(file=path,algo="sha256"),m$panel_sha256),identical(m$cohort,REDUCED_PREDICTORS))
d<-read.csv(path,stringsAsFactors=FALSE)
d$date_week_start<-as.Date(d$date_week_start)
dates<-seq(as.Date(m$start),as.Date(m$origin),by="7 days")
p<-data.frame(Week_Number=seq_along(dates),date_week_start=dates)
stopifnot(nrow(d)==length(dates)*length(REDUCED_PREDICTORS),!anyDuplicated(d[c("Jurisdiction","date_week_start")]))
for(j in REDUCED_PREDICTORS){x<-d[d$Jurisdiction==j,];p[[j]]<-x$Cases[match(dates,x$date_week_start)]}
stopifnot(!anyNA(p))
quiet<-function(expr){invisible(capture.output(value<-force(expr)));value}
fit<-function(tr){
  o<-max(tr$date_week_start)
  f<-data.frame(Week_Number=nrow(tr)+1:2,date_week_start=o+c(7L,14L))
  for(j in REDUCED_PREDICTORS)f[[j]]<-NA_real_
  v<-quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(tr,f,f,.1,25))$df_pred_results
  stopifnot(nrow(v)>0L,all(v$Jurisdiction %in% REDUCED_PREDICTORS),!anyDuplicated(v$Jurisdiction),
            all(as.Date(v$date_week_start)==o+14L),all(is.na(v$Actual)),all(is.finite(v$Predicted)),all(v$Predicted>=0))
  data.frame(jurisdiction=as.character(v$Jurisdiction),origin=o,target=o+14L,predicted=v$Predicted)
}
latest<-fit(p)
stopifnot(abs(latest$predicted[latest$jurisdiction=="SanDiego"]-12.71640)<.0001)
latest$publishable<-FALSE
latest$status<-"past_target_uncertified_inputs"
print(latest)
write.csv(latest,"regional-reference-evidence/native_output.csv",row.names=FALSE)
# Compare on exactly the previously used 26 historical targets. No selection/tuning.
all<-lapply(seq.int(nrow(p)-27L,nrow(p)-2L),function(k){
  r<-fit(p[seq_len(k),,drop=FALSE])
  r$actual<-vapply(r$jurisdiction,function(j)p[[j]][k+2L],numeric(1))
  r$persistence<-vapply(r$jurisdiction,function(j)p[[j]][k],numeric(1))
  r
})
rows<-do.call(rbind,all)
scores<-do.call(rbind,lapply(split(rows,rows$jurisdiction),function(x){
  data.frame(jurisdiction=x$jurisdiction[1],n=nrow(x),var_mae=mean(abs(x$predicted-x$actual)),
    var_rmse=sqrt(mean((x$predicted-x$actual)^2)),persistence_mae=mean(abs(x$persistence-x$actual)),
    persistence_rmse=sqrt(mean((x$persistence-x$actual)^2)))
}))
print(scores);write.csv(rows,"regional-reference-evidence/replay.csv",row.names=FALSE)
write.csv(scores,"regional-reference-evidence/scores.csv",row.names=FALSE)
dashboard<-c("SanDiego","LA","Washington","Texas","Illinois","Florida","Georgia","NewYorkCity")
coverage<-data.frame(jurisdiction=dashboard,inside_cohort=dashboard %in% REDUCED_PREDICTORS,native_output=dashboard %in% latest$jurisdiction)
print(coverage);write.csv(coverage,"regional-reference-evidence/coverage.csv",row.names=FALSE)
cat("No prospective forecasts or expanded cohort. Source uncertainty remains.\n")
