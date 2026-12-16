# Fixed retrospective development benchmark, NOT as-issued validation.
# No tuning or final-holdout scoring. All counts are from the same later snapshot.
source("reference-runtime/forecast_utils.R")
load_reference()
src<-"evidence/corrected_aggregate.csv"
m<-jsonlite::read_json("evidence/evidence.json")
stopifnot(identical(digest::digest(file=src,algo="sha256"),m$corrected_aggregate_sha256))
d<-read.csv(src,stringsAsFactors=FALSE)
d$date_week_start<-as.Date(d$date_week_start)
cohort<-c("NewYorkCity","LosAngelesCounty","Georgia","Illinois","NewJersey","SanDiego","Colorado","Massachusetts","Ohio","NewYork")
stopifnot(all(cohort%in%d$Jurisdiction))
# Frozen revised research cohort minus Philadelphia, LA label mapped explicitly.
# Same target and same two-week observation-origin horizon for all methods.
first<-max(sapply(cohort,function(j)as.numeric(min(d$date_week_start[d$Jurisdiction==j]))))
dates<-seq(as.Date(first,origin="1970-01-01"),as.Date("2026-08-30"),by="week")
panel<-data.frame(date_week_start=dates)
for(j in cohort){
  x<-d[d$Jurisdiction==j,];stopifnot(!anyDuplicated(x$date_week_start))
  panel[[j]]<-x$Cases[match(dates,x$date_week_start)]
}
stopifnot(!anyNA(panel),all(panel[cohort]>=0))
grid<-seq(53L,nrow(panel)-2L)
rows<-list()
add<-function(origin,target,window,method,pred,actual,status="ok"){
  rows[[length(rows)+1L]]<<-data.frame(origin=origin,target=target,window=window,method=method,predicted=pred,actual=actual,status=status)
}
valid<-function(x,expected){
  stopifnot(nrow(x)==1L,as.character(x$Jurisdiction)=="SanDiego",as.Date(x$date_week_start)==expected,
     is.na(x$Actual),is.finite(x$Predicted),x$Predicted>=0)
  x$Predicted
}
for(i in grid){
  origin<-dates[i];target<-dates[i+2L];actual<-panel$SanDiego[i+2L]
  add(origin,target,"common","persistence",panel$SanDiego[i],actual)
  add(origin,target,"common","mean4",mean(panel$SanDiego[(i-3L):i]),actual)
  for(window in c("52","expanding")){
    ix<-if(window=="52")(i-51L):i else seq_len(i)
    tr<-data.frame(Week_Number=seq_along(ix),panel[ix,])
    fu<-data.frame(Week_Number=nrow(tr)+1:2,date_week_start=origin+c(7L,14L))
    for(j in cohort)fu[[j]]<-NA_real_
    stopifnot(max(tr$date_week_start)==origin,all(is.na(fu[cohort])))
    for(method in c("AR_LASSO","VAR_LASSO")){
      v<-tryCatch({
        if(method=="AR_LASSO"){
          cols<-c("Week_Number","date_week_start","SanDiego")
          a<-MpoxTimeSeriesForecastingSD::AR_model(tr[,cols],fu[,cols],fu[,cols],jur_name="SanDiego",n_lags=8,lambda=.1)$forecasts_ar_model
        }else{
          a<-MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(tr,fu,fu,lambda=.1,n_lags=25)$df_pred_results
          a<-a[a$Jurisdiction=="SanDiego",]
        }
        valid(a,target)
      },error=function(e)e)
      add(origin,target,window,method,if(inherits(v,"error"))NA_real_ else v,actual,if(inherits(v,"error"))conditionMessage(v) else "ok")
    }
  }
}
out<-do.call(rbind,rows)
out$model<-paste(out$method,out$window,sep=":")
keys<-unique(out$model)
stopifnot(!anyDuplicated(out[c("target","model")]),all(table(out$model)==length(grid)))
ok<-out$status=="ok"&is.finite(out$predicted)
matched<-Reduce(intersect,lapply(keys,function(k)as.character(out$target[out$model==k&ok])))
metrics<-do.call(rbind,lapply(keys,function(k){
  x<-out[out$model==k&ok&as.character(out$target)%in%matched,]
  e<-x$predicted-x$actual
  data.frame(model=k,requested=length(grid),available=sum(ok&out$model==k),matched=nrow(x),
    MAE=if(length(e))mean(abs(e))else NA_real_,RMSE=if(length(e))sqrt(mean(e^2))else NA_real_,bias=if(length(e))mean(e)else NA_real_)
}))
dir.create("research-results/benchmark",recursive=TRUE,showWarnings=FALSE)
write.csv(out,"research-results/benchmark/predictions.csv",row.names=FALSE)
write.csv(metrics,"research-results/benchmark/metrics.csv",row.names=FALSE)
jsonlite::write_json(list(classification="retrospective same-snapshot development only",input_sha256=m$corrected_aggregate_sha256,
  model_revision=REFERENCE_SHA,cohort=cohort,first_target=as.character(min(out$target)),last_target=as.character(max(out$target)),
  holdout_excluded="2026-09-06 onward",requested=length(grid),matched=length(matched),horizon_from_observation_origin=2L,
  limitations="No historical release vintages; no reporting-delay simulation; not prospective performance"),"research-results/benchmark/protocol.json",auto_unbox=TRUE,pretty=TRUE)
print(metrics)
if(!length(matched))stop("No matched targets")
