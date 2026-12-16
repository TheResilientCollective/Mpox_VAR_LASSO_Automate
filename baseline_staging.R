# Staging-only adapter for the frozen, available-data baseline.
# Reference main.R and full scientific model remain unchanged.
source("reference_pipeline.R")
input_dir <- Sys.getenv("SIMULATOR_INPUT_DIR", unset="locked-operational-data")
output_dir <- Sys.getenv("SIMULATOR_OUTPUT_DIR", unset="baseline-staging-output")
dir.create(output_dir,recursive=TRUE,showWarnings=FALSE)
m<-jsonlite::read_json(file.path(input_dir,"manifest.json"),simplifyVector=TRUE)
path<-file.path(input_dir,"panel.csv")
hash<-digest::digest(file=path,algo="sha256")
cohort<-setdiff(PREDICTORS,"Philadelphia")
stopifnot(identical(hash,m$panel_sha256),identical(cohort,m$cohort),
          identical(m$semantics,"CDC m1 reported weekly counts and existing county counts; distinct from revised cumulative product"))
d<-read.csv(path,stringsAsFactors=FALSE)
d$date_week_start<-parse_date(d$date_week_start,"date_week_start")
origin<-parse_date(m$origin,"origin")
target<-origin+14L
stopifnot(identical(as.character(target),m$target),all(d$Jurisdiction %in% cohort),
          !anyDuplicated(d[c("Jurisdiction","date_week_start")]),!anyNA(d$Cases),
          all(is.finite(d$Cases)),all(d$Cases>=0),all(d$Cases==floor(d$Cases)))
dates<-seq(parse_date(m$start,"start"),origin,by="7 days")
stopifnot(length(dates)>=52L,nrow(d)==length(dates)*length(cohort),all(d$date_week_start %in% dates))
p<-data.frame(Week_Number=seq_along(dates),date_week_start=dates)
for(j in cohort){x<-d[d$Jurisdiction==j,];p[[j]]<-x$Cases[match(dates,x$date_week_start)]}
stopifnot(!anyNA(p))
fu<-data.frame(Week_Number=nrow(p)+1:2,date_week_start=origin+c(7L,14L))
for(j in cohort)fu[[j]]<-NA_real_
load_reference()
v<-MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(p,fu,fu,.1,25)$df_pred_results
v<-v[v$Jurisdiction=="SanDiego",]
stopifnot(nrow(v)==1L,as.Date(v$date_week_start)==target,is.finite(v$Predicted),v$Predicted>=0,is.na(v$Actual))
stopifnot(identical(digest::digest(file=path,algo="sha256"),hash))
sdpath<-file.path(input_dir,"sd.csv")
stopifnot(identical(digest::digest(file=sdpath,algo="sha256"),m$sd_sha256))
sd<-read.csv(sdpath,stringsAsFactors=FALSE)
stopifnot(all(sd$Jurisdiction=="SanDiego"),!anyDuplicated(sd$date_week_start),!anyNA(sd$Cases),all(is.finite(sd$Cases)),all(sd$Cases>=0),all(sd$Cases==floor(sd$Cases)))
sd<-sd[order(sd$date_week_start),]
stopifnot(max(sd$date_week_start)==m$latest[["SanDiego"]])
observations<-data.frame(epiweek_start=sd$date_week_start,jurisdiction="SanDiego",cases=sd$Cases,type="observation",method=NA_character_,predicted=NA_real_,lower_ci=NA_real_,upper_ci=NA_real_)
# Never add a staging diagnostic to the public forecast CSV.
write.csv(observations,file.path(output_dir,"mpox_forecasts.csv"),row.names=FALSE,na="")
asof<-parse_date(substr(m$as_of,1,10),"as_of")
issue<-asof-as.POSIXlt(asof)$wday
status<-if(target<issue || target<=as.Date(max(sd$date_week_start)))"stale_or_observed" else "staging_only"
summary<-list(status=status,publishable=FALSE,model_revision=REFERENCE_SHA,model="VAR_LASSO",cohort=cohort,
  missing_predictor="Philadelphia",input_sha256=hash,source_release_id="locked-run-49593779451",
  as_of=as.character(asof),issue_week=as.character(issue),forecast_origin_date=as.character(origin),
  forecast_date=as.character(target),horizon_weeks=2L,training_start=as.character(min(dates)),training_weeks=length(dates),
  latest_completed_by_jurisdiction=m$latest,diagnostic_prediction=as.numeric(v$Predicted),
  historical_philadelphia_ablation=list(weighted_rmse_full=1.7979,weighted_rmse_reduced=1.8248,relative_increase_percent=1.50),
  uncertainty="not calibrated",note="Staging diagnostic only. Current data coverage and reporting differ from manuscript; no prospective error guarantee.")
jsonlite::write_json(list(summary=summary,plots=list(),history=list(),output_manifest=list("mpox_forecasts.csv","results.json")),
  file.path(output_dir,"results.json"),auto_unbox=TRUE,pretty=TRUE,digits=NA)
cat("Staging baseline: ",jsonlite::toJSON(summary,auto_unbox=TRUE,digits=NA),"\n")
