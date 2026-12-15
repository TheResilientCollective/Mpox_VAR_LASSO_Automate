# Operational data candidate C/D: use one consistent existing feed per series.
# No splicing the paper's discrepant state history, no Philadelphia substitute.
# Revised-data replay is NOT an as-issued backtest. Fixed delay scenarios are
# stress tests, not evidence of actual historical release delays.
source("reference_pipeline.R")
load_reference()
dir.create("operational-validation",showWarnings=FALSE)
cohort <- setdiff(PREDICTORS,"Philadelphia")
url <- "https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/aggregated/mpox_aggregated.csv"
path <- "operational-validation/aggregate_snapshot.csv"
download.file(url,path,mode="wb",quiet=TRUE)
d <- read.csv(path,stringsAsFactors=FALSE)
d$Jurisdiction[d$Jurisdiction %in% c("LosAngelesCounty","Los Angeles County")] <- "LA"
d <- d[d$Jurisdiction %in% cohort,]
d$date_week_start <- as.Date(d$date_week_start)
stopifnot(!anyNA(d$date_week_start),!anyDuplicated(d[c("Jurisdiction","date_week_start")]),all(as.POSIXlt(d$date_week_start)$wday==0),all(is.na(d$Cases)|(is.finite(d$Cases)&d$Cases>=0&d$Cases==floor(d$Cases))))
as_of <- as.Date(format(Sys.time(),"%Y-%m-%d",tz="America/Los_Angeles"))
issue <- as_of-as.POSIXlt(as_of)$wday
d <- d[d$date_week_start<issue,]
last <- sapply(cohort,function(j){x<-d$date_week_start[d$Jurisdiction==j & !is.na(d$Cases)];if(!length(x))stop("Missing ",j);max(as.numeric(x))})
first <- sapply(cohort,function(j)min(as.numeric(d$date_week_start[d$Jurisdiction==j & !is.na(d$Cases)])))
start <- as.Date(max(first),origin="1970-01-01")
end <- as.Date(min(last),origin="1970-01-01")
dates <- seq(start,end,by="7 days")
panel <- data.frame(Week_Number=seq_along(dates),date_week_start=dates)
for(j in cohort){x<-d[d$Jurisdiction==j,];panel[[j]]<-x$Cases[match(dates,x$date_week_start)]}
stopifnot(!anyNA(panel),nrow(panel)>=54)
cat("Operational cohort:",paste(cohort,collapse=", "),"\n")
cat("Consistent feed panel:",as.character(start),as.character(end),nrow(panel),"weeks\n")
# Use fixed initial 52 weeks; no optimization on 2025/26. For runtime control,
# report latest 26 retrospective paired forecasts, keeping all preceding history.
# Fixed lag stress test computes availability, NOT a new missing-data model.
quiet <- function(expr){invisible(capture.output(value <- force(expr)));value}
rows <- list()
origins <- seq.int(max(52L,nrow(panel)-27L),nrow(panel)-2L)
for(k in origins){
  tr <- panel[seq_len(k),];fu <- panel[k+1:2,]
  actual <- fu$SanDiego[2]
  for(j in cohort)fu[[j]]<-NA_real_
  var <- quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(tr,fu,fu,.1,25))$df_pred_results
  v <- var$Predicted[var$Jurisdiction=="SanDiego"]
  t <- tr[,c("Week_Number","date_week_start","SanDiego")];f<-fu[,names(t)]
  ar <- quiet(MpoxTimeSeriesForecastingSD::AR_model(t,f,f,"SanDiego",8,.1))$forecasts_ar_model$Predicted
  nb <- quiet(MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(t,f,n_lags=8,lambda=.1))$results_df$Predicted
  ai <- quiet(MpoxTimeSeriesForecastingSD::ARIMA_model(t,f,f,"SanDiego",max_p=8))$Predicted
  vals <- c(VAR_10=v,AR_LASSO=ar,NB_AR_LASSO=nb,ARIMA=ai,NAIVE=tail(t$SanDiego,1))
  stopifnot(length(vals)==5L,all(is.finite(vals)))
  rows[[length(rows)+1L]] <- data.frame(origin=tr$date_week_start[k],target=panel$date_week_start[k+2],actual=actual,weight=max(actual-panel$SanDiego[k+1],0),method=names(vals),predicted=as.numeric(vals))
}
p <- do.call(rbind,rows)
score <- function(x){e<-x$predicted-x$actual;c(n=nrow(x),mae=mean(abs(e)),rmse=sqrt(mean(e^2)),bias=mean(e),weighted_mae=weighted.mean(abs(e),x$weight),weighted_rmse=sqrt(weighted.mean(e^2,x$weight)),weighted_bias=weighted.mean(e,x$weight))}
s <- do.call(rbind,lapply(split(p,p$method),score))
print(round(s,4));write.csv(p,"operational-validation/operational_replay_predictions.csv",row.names=FALSE);write.csv(s,"operational-validation/operational_replay_scores.csv")
# For a strict common-origin two-week model issued at start of week, a
# one-extra-week source delay shifts the target to current week; two to past.
delay <- data.frame(extra_delay_weeks=0:4,target_weeks_relative_to_issue=1-(0:4))
delay$classification <- ifelse(delay$target_weeks_relative_to_issue>0,"future",ifelse(delay$target_weeks_relative_to_issue==0,"current","past"))
print(delay);write.csv(delay,"operational-validation/delay_scenarios.csv",row.names=FALSE)
target <- end+14L
cat("Latest common origin:",as.character(end),"target:",as.character(target),"issue week:",as.character(issue),"\n")
# Candidate only; allow historical target diagnosis, not misleading current publication.
if(target>=issue && !any(d$Jurisdiction=="SanDiego"&d$date_week_start>=target&!is.na(d$Cases))){
  fu <- data.frame(Week_Number=nrow(panel)+1:2,date_week_start=end+c(7L,14L))
  for(j in cohort)fu[[j]]<-NA_real_
  v <- quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(panel,fu,fu,.1,25))$df_pred_results
  print(v[v$Jurisdiction=="SanDiego",])
  write.csv(v[v$Jurisdiction=="SanDiego",],"operational-validation/current_candidate.csv",row.names=FALSE)
}else cat("WITHHELD: no usable contemporary two-week target from common origin\n")
jsonlite::write_json(list(publishable=FALSE,model_revision=REFERENCE_SHA,cohort=as.list(cohort),source=url,input_sha256=digest::digest(file=path,algo="sha256"),start=as.character(start),end=as.character(end),issue=as.character(issue),target=as.character(target),latest=as.list(setNames(format(as.Date(last,origin="1970-01-01")),cohort)),evaluation="revised-data retrospective; no as-issued vintages; source equivalence not established",delay_test="scenario only"),"operational-validation/operational_metadata.json",auto_unbox=TRUE,pretty=TRUE)
