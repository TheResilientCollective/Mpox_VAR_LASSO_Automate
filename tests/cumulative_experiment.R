# Paired comparison against exact archived baseline; no retuning.
source("reference_pipeline.R")
load_reference()
dir.create("cumulative-results",showWarnings=FALSE)
m<-jsonlite::read_json("cumulative-experiment/manifest.json",simplifyVector=TRUE)
cohort<-setdiff(PREDICTORS,"Philadelphia")
stopifnot(identical(cohort,m$cohort))
base<-read.csv("locked-operational-results/replay.csv",stringsAsFactors=FALSE)
base$origin<-as.Date(base$origin);base$target<-as.Date(base$target)
stopifnot(nrow(base)==130L,length(unique(base$target))==26L,all(base$target-base$origin==14))
bv<-base[base$method=="VAR_10",]
bv<-bv[order(bv$target),]
baseline_panel<-read.csv("locked-operational-data/panel.csv")
stopifnot(identical(digest::digest(file="locked-operational-data/panel.csv",algo="sha256"),m$baseline_sha256))
quiet<-function(expr){invisible(capture.output(value<-force(expr)));value}
all<-base
latest<-list()
for(name in c("positive_increment","debt_adjusted")){
  path<-paste0("cumulative-experiment/",name,".csv")
  expected<-if(name=="positive_increment")m$positive_sha256 else m$debt_sha256
  stopifnot(identical(digest::digest(file=path,algo="sha256"),expected))
  d<-read.csv(path,stringsAsFactors=FALSE)
  stopifnot(identical(d[,1:2],baseline_panel[,1:2]),nrow(d)==1000L,
            !anyNA(d$Cases),all(d$Cases>=0),all(d$Cases==floor(d$Cases)),
            identical(d$Cases[d$Jurisdiction %in% c("SanDiego","LA")],baseline_panel$Cases[baseline_panel$Jurisdiction %in% c("SanDiego","LA")]))
  d$date_week_start<-as.Date(d$date_week_start)
  dates<-seq(as.Date(m$start),as.Date(m$origin),by="7 days")
  p<-data.frame(Week_Number=seq_along(dates),date_week_start=dates)
  for(j in cohort){x<-d[d$Jurisdiction==j,];p[[j]]<-x$Cases[match(dates,x$date_week_start)]}
  stopifnot(!anyNA(p),nrow(p)==100L)
  predict_var<-function(tr,fu){
    stopifnot(all(is.na(fu[,cohort])))
    v<-quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(tr,fu,fu,.1,25))$df_pred_results
    v<-v$Predicted[v$Jurisdiction=="SanDiego"]
    stopifnot(length(v)==1L,is.finite(v),v>=0);v
  }
  for(k in seq_len(nrow(bv))){
    origin<-bv$origin[k];target<-bv$target[k];ix<-match(origin,dates)
    stopifnot(!is.na(ix),ix>=52L,dates[ix+2L]==target,p$SanDiego[ix+2L]==bv$actual[k])
    tr<-p[seq_len(ix),];fu<-p[ix+1:2,]
    for(j in cohort)fu[[j]]<-NA_real_
    v<-predict_var(tr,fu)
    row<-bv[k,];row$method<-paste0("VAR_",name);row$predicted<-v
    all<-rbind(all,row)
  }
  fu<-data.frame(Week_Number=nrow(p)+1:2,date_week_start=as.Date(m$origin)+c(7L,14L))
  for(j in cohort)fu[[j]]<-NA_real_
  latest[[name]]<-data.frame(method=paste0("VAR_",name),prediction=predict_var(p,fu),origin=m$origin,target=m$target,publishable=FALSE)
}
stopifnot(nrow(all)==182L)
score<-function(x){
  e<-x$predicted-x$actual
  c(n=nrow(x),mae=mean(abs(e)),rmse=sqrt(mean(e^2)),bias=mean(e),weighted_mae=weighted.mean(abs(e),x$weight),weighted_rmse=sqrt(weighted.mean(e^2,x$weight)),weighted_bias=weighted.mean(e,x$weight))
}
scores<-do.call(rbind,lapply(split(all,all$method),score))
print(round(scores,4))
stopifnot(abs(scores["VAR_10","weighted_rmse"]-12.1814)<.001)
spike<-all[all$target==as.Date("2026-11-01"),c("method","actual","predicted")]
print(spike,row.names=FALSE)
print(do.call(rbind,latest),row.names=FALSE)
write.csv(all,"cumulative-results/replay.csv",row.names=FALSE)
write.csv(scores,"cumulative-results/scores.csv")
write.csv(spike,"cumulative-results/outbreak_week.csv",row.names=FALSE)
write.csv(do.call(rbind,latest),"cumulative-results/latest_origin_diagnostic.csv",row.names=FALSE)
png("cumulative-results/paired_predictions.png",width=1600,height=800,res=140)
plot(bv$target,bv$actual,type="o",lwd=3,ylim=c(0,max(all$predicted,all$actual)),xlab="Target week",ylab="Weekly San Diego cases",main="Matched two-week forecasts: cumulative surveillance proxies")
methods<-c("VAR_10","VAR_positive_increment","VAR_debt_adjusted","NAIVE")
colors<-c("darkorange","steelblue","purple","grey50")
for(i in seq_along(methods)){x<-all[all$method==methods[i],];x<-x[order(x$target),];lines(x$target,x$predicted,col=colors[i],lwd=2)}
legend("topleft",legend=c("Observed",methods),col=c("black",colors),lty=1,bty="n")
dev.off()
cat("Paired replay complete; revised snapshot, not prospective validation. No production changes.\n")
