# Native VARLASSOMpox recovery adapter. No S3 writes; no alternative model.
# The repository's native point forecaster is invoked unchanged. Smoothing uses
# the original rolling mean values, but dates are assigned to the right edge
# (last observed week), not the middle of the window.
native_panel <- function(data, jurisdictions, as_of, roll_window=4L, min_weeks=80L) {
  stopifnot(length(jurisdictions)>=1L,!anyDuplicated(jurisdictions),
            length(as_of)==1L,!is.na(as_of),roll_window>=1L)
  data <- data[data$Jurisdiction %in% jurisdictions,c("Jurisdiction","date_week_start","Cases")]
  data$date_week_start <- as.Date(data$date_week_start)
  stopifnot(!anyNA(data$date_week_start),all(as.POSIXlt(data$date_week_start)$wday==0L),
    is.numeric(data$Cases),!anyDuplicated(data[c("Jurisdiction","date_week_start")]),
    all(is.na(data$Cases)|(is.finite(data$Cases)&data$Cases>=0&data$Cases==floor(data$Cases))))
  missing <- setdiff(jurisdictions,unique(data$Jurisdiction))
  if(length(missing))stop("Missing configured jurisdiction: ",paste(missing,collapse=", "))
  issue <- as_of-as.POSIXlt(as_of)$wday
  eligible <- data[data$date_week_start<issue & !is.na(data$Cases),]
  latest <- vapply(jurisdictions,function(j){
    v <- eligible$date_week_start[eligible$Jurisdiction==j]
    if(!length(v))stop("No completed observations for ",j)
    as.numeric(max(v))
  },numeric(1))
  origin <- as.Date(min(latest),origin="1970-01-01")
  dates <- seq(min(eligible$date_week_start),origin,by="7 days")
  panel <- data.frame(date_week_start=dates)
  for(j in jurisdictions){
    d <- eligible[eligible$Jurisdiction==j,]
    panel[[j]] <- d$Cases[match(dates,d$date_week_start)]
  }
  bad <- which(!complete.cases(panel))
  if(length(bad)) {
    if(max(bad)>=nrow(panel))stop("No complete terminal panel")
    panel <- panel[seq.int(max(bad)+1L,nrow(panel)),,drop=FALSE]
  }
  stopifnot(nrow(panel)>=min_weeks+roll_window-1L,
            !anyNA(panel),all(diff(as.integer(panel$date_week_start))==7L),
            tail(panel$date_week_start,1)==origin)
  train <- data.frame(Week_Number=seq_len(nrow(panel)-roll_window+1L),
                      date_week_start=panel$date_week_start[seq.int(roll_window,nrow(panel))])
  for(j in jurisdictions)train[[j]] <- as.numeric(stats::filter(panel[[j]],rep(1/roll_window,roll_window),sides=1))[seq.int(roll_window,nrow(panel))]
  stopifnot(!anyNA(train),tail(train$date_week_start,1)==origin)
  future <- data.frame(Week_Number=nrow(train)+1:2,date_week_start=origin+c(7L,14L))
  for(j in jurisdictions)future[[j]] <- NA_real_
  list(train=train,future=future,raw=panel,origin=origin,target=origin+14L,issue=issue,
    latest=setNames(as.list(format(as.Date(latest,origin="1970-01-01"))),jurisdictions),
    jurisdictions=jurisdictions,roll_window=roll_window,as_of=as_of)
}
native_point <- function(p,n_lags=25L) {
  stopifnot(nrow(p$train)>=max(80L,2L*n_lags+10L),nrow(p$future)==2L)
  fit <- VARLASSOMpox::VAR_LASSO_FORECAST_TWO_STEP(p$train,p$future,p$future,
    ROLL_WINDOW=p$roll_window,n_lags=n_lags)
  x <- fit$df_pred_results
  stopifnot(nrow(x)==length(p$jurisdictions),setequal(x$Jurisdiction,p$jurisdictions),
    !anyDuplicated(x$Jurisdiction),all(as.Date(x$date_week_start)==p$target),
    all(is.na(x$Actual)),all(is.finite(x$Predicted)),all(x$Predicted>=0))
  data.frame(date_week_start=as.Date(x$date_week_start),jurisdiction=x$Jurisdiction,
    method="VAR_LASSO",predicted=x$Predicted,lower_ci=NA_real_,upper_ci=NA_real_)
}
native_eligibility <- function(p,data) {
  vapply(p$jurisdictions,function(j){
    if(p$target<p$issue)return("historical_target")
    observed <- data$date_week_start[data$Jurisdiction==j & !is.na(data$Cases)]
    if(any(as.Date(observed)>=p$target))return("target_already_observed")
    "experimental_current_or_future"
  },character(1))
}
