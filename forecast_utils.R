# Operational pipeline repair. Preserve the configured cohort, native models,
# four-week smoothing and two-step forecast; no changes to package internals.
prepare_forecast_data <- function(data_long, roll_window, missing_threshold=0.1,
                                  model_jurisdictions=unique(data_long$Jurisdiction),
                                  as_of=Sys.Date(), min_weeks=1L) {
  stopifnot(length(model_jurisdictions)>0L,!anyDuplicated(model_jurisdictions),
    length(roll_window)==1L,is.finite(roll_window),roll_window>=1L,roll_window==as.integer(roll_window))
  d <- data_long[data_long$Jurisdiction %in% model_jurisdictions,]
  d$date_week_start <- as.Date(d$date_week_start)
  stopifnot(!anyNA(d$date_week_start),all(as.POSIXlt(d$date_week_start)$wday==0L),
    !anyDuplicated(d[c("Jurisdiction","date_week_start")]),is.numeric(d$Cases),
    all(is.na(d$Cases)|(is.finite(d$Cases)&d$Cases>=0&d$Cases==floor(d$Cases))))
  issue <- as.Date(as_of)-as.POSIXlt(as.Date(as_of))$wday
  d <- d[d$date_week_start<issue & !is.na(d$Cases),]
  latest <- vapply(model_jurisdictions,function(j){
    x <- d$date_week_start[d$Jurisdiction==j]
    if(!length(x))stop("No completed observations for configured jurisdiction ",j)
    as.numeric(max(x))
  },numeric(1))
  origin <- as.Date(min(latest),origin="1970-01-01")
  dates <- seq(min(d$date_week_start),origin,by="7 days")
  panel <- data.frame(date_week_start=dates)
  for(j in model_jurisdictions){
    z <- d[d$Jurisdiction==j,]
    panel[[j]] <- z$Cases[match(dates,z$date_week_start)]
  }
  # Use the latest contiguous complete intersection, not fabricated zeros.
  bad <- which(!complete.cases(panel))
  if(length(bad)){
    if(max(bad)>=nrow(panel))stop("No complete terminal panel for configured cohort")
    panel <- panel[seq.int(max(bad)+1L,nrow(panel)),,drop=FALSE]
  }
  if(nrow(panel)<min_weeks+roll_window-1L)stop("Insufficient complete history for configured cohort")
  # Same rolling mean values as the original, dated at the last contributing
  # observation rather than at the center. The old NAIVE uses the last mean.
  idx <- seq.int(roll_window,nrow(panel))
  train <- data.frame(Week_Number=seq_along(idx),date_week_start=panel$date_week_start[idx])
  for(j in model_jurisdictions)
    train[[j]] <- as.numeric(stats::filter(panel[[j]],rep(1/roll_window,roll_window),sides=1))[idx]
  stopifnot(!anyNA(train),tail(train$date_week_start,1)==origin)
  future <- data.frame(Week_Number=nrow(train)+1:2,date_week_start=origin+c(7L,14L))
  for(j in model_jurisdictions)future[[j]] <- NA_real_
  list(train_data_ts=train,future_data_ts=future,future_real_ts=future,
       last_data_date=origin,forecast_date=origin+14L,jurisdictions=model_jurisdictions,
       issue=issue,latest=setNames(as.list(format(as.Date(latest,origin="1970-01-01"))),model_jurisdictions),
       training_start=min(train$date_week_start),training_weeks=nrow(train))
}

# Native point calculations unchanged. Legacy interval assumptions have not been
# calibrated; no intervals are published by this engineering repair.
run_all_forecasts <- function(forecast_data,roll_window,n_lags,methods=c("VAR_LASSO","AR1_DIFF","NAIVE")){
  p <- forecast_data
  tr <- p$train_data_ts; f <- p$future_data_ts
  stopifnot(nrow(f)==2L,all(is.na(f[,p$jurisdictions,drop=FALSE])))
  out <- list(); errors <- list()
  for(m in methods){
    tryCatch({
      x <- switch(m,
        VAR_LASSO=VARLASSOMpox::VAR_LASSO_FORECAST_TWO_STEP_CI(tr,f,f,ROLL_WINDOW=roll_window,n_lags=n_lags,alpha=.05)$df_pred_results,
        AR1_DIFF=VARLASSOMpox::AR_model_CI(tr,f,f,list_jur=p$jurisdictions,n_step_ahead=2,alpha=.05),
        NAIVE=VARLASSOMpox::SIMPLE_NAIVE_FORECAST(tr,f,f,n_step_ahead=2)$df_pred_results,
        stop("Unknown operational method"))
      stopifnot(nrow(x)>0L,!anyDuplicated(x$Jurisdiction),
        all(x$Jurisdiction %in% p$jurisdictions),all(as.Date(x$date_week_start)==p$forecast_date),
        all(is.na(x$Actual)),all(is.finite(x$Predicted)),all(x$Predicted>=0))
      if(m=="VAR_LASSO")stopifnot(setequal(x$Jurisdiction,p$jurisdictions))
      if(m=="NAIVE")stopifnot(all(x$Predicted==as.numeric(tr[nrow(tr),x$Jurisdiction,drop=TRUE])))
      out[[m]] <- data.frame(date_week_start=as.Date(x$date_week_start),jurisdiction=x$Jurisdiction,
        method=m,predicted=x$Predicted,lower_ci=NA_real_,upper_ci=NA_real_,forecast_origin=as.character(p$last_data_date),
        horizon_weeks=2L,predictors=paste(p$jurisdictions,collapse=";"))
    },error=function(e)errors[[m]] <<- conditionMessage(e))
  }
  list(forecasts=out,errors=errors)
}
