# Data preparation and updated native model execution for the existing portal.
REFERENCE_SHA <- "251f78c8a82d52cf5095e8f3c36e9bdf5a1c0cd3"
load_reference <- function() {
  for(p in c("dplyr","tidyr","tibble","forecast","BigVAR","mpath","reshape2"))
    suppressPackageStartupMessages(library(p,character.only=TRUE))
  marker <- system.file("reference-commit.txt",package="MpoxTimeSeriesForecastingSD")
  if(!nzchar(marker) || !identical(readLines(marker,warn=FALSE),REFERENCE_SHA))
    stop("Install the pinned revised model with install_reference.R")
}
prepare_forecast_data <- function(data_long, roll_window=1L, as_of, model_jurisdictions, portal_jurisdictions, last_data_date=NULL) {
  if(!identical(as.integer(roll_window),1L))stop("No additional smoothing in revised model")
  issue_date <- as.Date(as_of,format="%Y-%m-%d")
  if(length(issue_date)!=1L || is.na(issue_date) || format(issue_date)!=as_of)stop("Invalid as_of")
  week <- issue_date-as.POSIXlt(issue_date)$wday
  d <- data_long
  if(anyNA(d$date_week_start)||any(as.POSIXlt(d$date_week_start)$wday!=0L))stop("Non-Sunday input")
  if(any(d$date_week_start>week))stop("Future input date")
  if(anyDuplicated(d[c("Jurisdiction","date_week_start")]))stop("Duplicate jurisdiction-week")
  raw<-as.character(d$Cases)
  d$Cases<-suppressWarnings(as.numeric(raw))
  if(any(!is.na(raw)&nzchar(trimws(raw))&is.na(d$Cases)))stop("Invalid case count")
  if(any(!is.na(d$Cases)&(!is.finite(d$Cases)|d$Cases<0|d$Cases!=floor(d$Cases))))stop("Invalid case count")
  # A certified input producer can preserve uncertain counts explicitly.
  if("source_status"%in%names(d))
    d$Cases[which(d$source_status=="unconfirmed_source_blank")]<-NA_real_
  d<-d[d$date_week_start<week,]
  latest<-vapply(model_jurisdictions,function(j){
    dates<-d$date_week_start[d$Jurisdiction==j&!is.na(d$Cases)]
    if(!length(dates))return(NA_real_)
    as.numeric(max(dates))
  },numeric(1))
  if(anyNA(latest))stop("No completed observations for: ",paste(names(latest)[is.na(latest)],collapse=", "))
  origin<-as.Date(min(latest),origin="1970-01-01")
  if(!is.null(last_data_date)){
    cutoff<-as.Date(last_data_date,format="%Y-%m-%d")
    if(length(cutoff)!=1L||is.na(cutoff)||format(cutoff)!=last_data_date||as.POSIXlt(cutoff)$wday!=0L)
      stop("Invalid requested training cutoff")
    origin<-min(origin,cutoff)
  }
  target<-origin+14L
  # Only the shared contiguous history, never zero-fill unknown counts.
  first<-max(vapply(model_jurisdictions,function(j)as.numeric(min(d$date_week_start[d$Jurisdiction==j])),numeric(1)))
  no_overlap<-first>as.numeric(origin)
  dates<-if(no_overlap)as.Date(character()) else seq(as.Date(first,origin="1970-01-01"),origin,by="week")
  train<-data.frame(Week_Number=seq_along(dates),date_week_start=dates)
  for(j in model_jurisdictions) {
    x<-d[d$Jurisdiction==j,]
    train[[j]]<-x$Cases[match(dates,x$date_week_start)]
  }
  # Retain full shared history: do not silently discard inconvenient gaps.
  missing<-sum(is.na(train))
  reason<-if(no_overlap)"No overlapping training history" else if(missing)paste(missing,"unknown counts in shared training history") else
    if(nrow(train)<52L)"Insufficient common training history" else
    if(target<week)"Two-week target is already past" else ""
  eligible<-portal_jurisdictions[as.numeric(target)>latest[portal_jurisdictions]]
  list(train_data_ts=train,last_data_date=origin,forecast_date=target,
       jurisdictions=model_jurisdictions,portal_jurisdictions=portal_jurisdictions,
       eligible_jurisdictions=eligible,latest=latest,as_of=issue_date,issue_week=week,
       target_relation=if(target>week)"future_week" else if(target==week)"current_week" else "past",
       data_long=d,missing_count=missing,reason=reason)
}

run_all_forecasts <- function(forecast_data, roll_window=1L,n_lags=25L) {
  if(nzchar(forecast_data$reason)||!length(forecast_data$eligible_jurisdictions))
    stop("No admissible model target")
  if(n_lags!=25L||roll_window!=1L)stop("Reference parameter mismatch")
  load_reference()
  train<-forecast_data$train_data_ts
  jur<-forecast_data$jurisdictions
  future<-data.frame(Week_Number=nrow(train)+1:2,
    date_week_start=forecast_data$last_data_date+c(7L,14L))
  for(j in jur)future[[j]]<-NA_real_
  # One joint fit; the native model returns all predictor jurisdictions.
  v<-MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(train,future,future,lambda=.1,n_lags=25)$df_pred_results
  validate<-function(x,expected,method){
    if(!setequal(as.character(x$Jurisdiction),expected)||anyDuplicated(x$Jurisdiction)||
       anyNA(x$date_week_start)||any(as.Date(x$date_week_start)!=forecast_data$forecast_date)||
       any(!is.finite(x$Predicted)|x$Predicted<0)||any(!is.na(x$Actual)))
       stop("Invalid native output: ",method)
    data.frame(date_week_start=as.Date(x$date_week_start),jurisdiction=as.character(x$Jurisdiction),
      method=method,predicted=x$Predicted,lower_ci=NA_real_,upper_ci=NA_real_)
  }
  result<-validate(v,jur,"VAR_LASSO")
  for(j in forecast_data$eligible_jurisdictions) {
    cols<-c("Week_Number","date_week_start",j)
    tr<-train[,cols];fu<-future[,cols]
    # Original portal comparison methods, using revised native AR and persistence.
    a<-tryCatch(validate(MpoxTimeSeriesForecastingSD::AR_model(tr,fu,fu,jur_name=j,n_lags=8,lambda=.1)$forecasts_ar_model,j,"AR_LASSO"),
      error=function(e){warning("AR unavailable for ",j,": ",conditionMessage(e));NULL})
    if(!is.null(a))result<-rbind(result,a)
    result<-rbind(result,data.frame(date_week_start=forecast_data$forecast_date,jurisdiction=j,
      method="NAIVE",predicted=tail(tr[[j]],1),lower_ci=NA_real_,upper_ci=NA_real_))
  }
  result[result$jurisdiction%in%forecast_data$eligible_jurisdictions,]
}

# Existing independent native AR model, used only when no prospective joint VAR
# is available. Never advance the target or pad missing surveillance weeks.
run_operational_forecasts <- function(f, allow_ar_fallback=TRUE, last_data_date=NULL) {
  out<-data.frame(date_week_start=as.Date(character()),jurisdiction=character(),
    method=character(),predicted=numeric(),lower_ci=numeric(),upper_ci=numeric())
  if(!nzchar(f$reason)&&length(f$eligible_jurisdictions))out<-run_all_forecasts(f)
  if(!isTRUE(allow_ar_fallback))return(out)
  for(j in f$portal_jurisdictions){
    x<-f$data_long[f$data_long$Jurisdiction==j,]
    origin<-as.Date(f$latest[[j]],origin="1970-01-01")
    if(!is.null(last_data_date))origin<-min(origin,as.Date(last_data_date))
    target<-origin+14L
    # Prefer the joint model unless an independent estimate reaches a later
    # admissible week. An observed or past target is never served as a forecast.
    joint<-out[out$jurisdiction==j & out$method=="VAR_LASSO",]
    if(target<f$issue_week || as.numeric(target)<=f$latest[[j]] ||
       (nrow(joint)&& (joint$date_week_start>f$issue_week || joint$date_week_start>=target)))next
    if(origin<min(x$date_week_start))next
    dates<-seq(min(x$date_week_start),origin,by="week")
    tr<-data.frame(Week_Number=seq_along(dates),date_week_start=dates)
    tr[[j]]<-x$Cases[match(dates,x$date_week_start)]
    if(nrow(tr)<52L||anyNA(tr[[j]]))next
    load_reference()
    fu<-data.frame(Week_Number=nrow(tr)+1:2,date_week_start=origin+c(7L,14L))
    fu[[j]]<-NA_real_
    a<-tryCatch(MpoxTimeSeriesForecastingSD::AR_model(tr,fu,fu,jur_name=j,n_lags=8,lambda=.1)$forecasts_ar_model,
      error=function(e){warning("AR fallback unavailable for ",j,": ",conditionMessage(e));NULL})
    if(is.null(a)||nrow(a)!=1L||!identical(as.character(a$Jurisdiction),j)||
       is.na(a$date_week_start)||as.Date(a$date_week_start)!=target||
       !is.finite(a$Predicted)||a$Predicted<0||!is.na(a$Actual))next
    out<-rbind(out[out$jurisdiction!=j,],data.frame(date_week_start=target,jurisdiction=j,
      method="AR_LASSO",predicted=a$Predicted,lower_ci=NA_real_,upper_ci=NA_real_))
  }
  out
}
