# Shadow-only regional forecasts. Never writes operational output.
source("reference_pipeline.R")
load_reference()
base <- "https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/"
as_of <- as.Date(format(Sys.time(), "%Y-%m-%d", tz="America/Los_Angeles"))
issue <- as_of - as.POSIXlt(as_of)$wday
regions <- c("SanDiego","LA","Washington","Texas","Illinois","Florida","Georgia","NewYorkCity")
outdir <- "regional-shadow"
dir.create(outdir,showWarnings=FALSE)
snapshot <- function(key,path) {
  file <- file.path(outdir,paste0(key,".csv"))
  download.file(paste0(base,path),file,mode="wb",quiet=TRUE)
  list(data=read.csv(file,stringsAsFactors=FALSE),sha=digest::digest(file=file,algo="sha256"))
}
normalize <- function(x) {
  stopifnot(all(c("Jurisdiction","date_week_start","Cases") %in% names(x)))
  x <- x[,c("Jurisdiction","date_week_start","Cases")]
  aliases <- c("LosAngelesCounty"="LA","Los Angeles County"="LA",
               "San Diego"="SanDiego","San Diego County"="SanDiego",
               "New York City"="NewYorkCity","Washington State"="Washington")
  hit <- x$Jurisdiction %in% names(aliases)
  x$Jurisdiction[hit] <- unname(aliases[x$Jurisdiction[hit]])
  x$date_week_start <- parse_date(x$date_week_start,"source date")
  x
}
# No padded weeks, no future actuals, no centered smoothing or mixed-source history.
prepare <- function(data,j,cutoff) {
  z <- data[data$Jurisdiction==j & data$date_week_start<cutoff,]
  z <- z[order(z$date_week_start),]
  if(!nrow(z)) stop("No reported weeks")
  if(anyDuplicated(z$date_week_start)) stop("Duplicate weeks")
  if(any(as.POSIXlt(z$date_week_start)$wday!=0L)) stop("Non-Sunday epiweek")
  if(!is.numeric(z$Cases) || any(!is.na(z$Cases)&(!is.finite(z$Cases)|z$Cases<0|z$Cases!=floor(z$Cases)))) stop("Invalid integer counts")
  valid <- z[!is.na(z$Cases),]
  if(!nrow(valid)) stop("No valid observed counts")
  z <- valid[valid$date_week_start>=as.Date("2023-01-08"),]
  if(!nrow(z)) stop("No observations in training era")
  gaps <- which(diff(as.integer(z$date_week_start))!=7L)
  n_before <- nrow(z)
  if(length(gaps)) z <- z[seq.int(tail(gaps,1)+1L,nrow(z)),]
  list(rows=z, reported=nrow(valid), omitted_before_contiguous_tail=n_before-nrow(z))
}
methods <- c("PERSISTENCE","MEAN4","AR_LASSO","ARIMA")
predict_one <- function(z,j,method,horizon=2L) {
  n <- nrow(z)
  stopifnot(n>=52L,all(diff(as.integer(z$date_week_start))==7L),!anyNA(z$Cases))
  origin <- tail(z$date_week_start,1)
  stopifnot(horizon %in% 2:4)
  target <- origin+7L*horizon
  train <- data.frame(Week_Number=seq_len(n),date_week_start=z$date_week_start)
  train[[j]] <- z$Cases
  future <- data.frame(Week_Number=n+1:2,date_week_start=origin+c(7L,14L))
  future[[j]] <- NA_real_
  result <- tryCatch({
    if(method=="PERSISTENCE") v <- tail(z$Cases,1)
    else if(method=="MEAN4") v <- mean(tail(z$Cases,4))
    else if(horizon>2L && method=="ARIMA") {
      # Native multi-step ARIMA forecast; retain upstream t+2 implementation unchanged.
      fit <- forecast::auto.arima(z$Cases,max.p=8,seasonal=FALSE)
      v <- max(0,as.numeric(forecast::forecast(fit,h=horizon)$mean[horizon]))
    } else {
      stopifnot(horizon==2L)
      x <- switch(method,
        AR_LASSO=MpoxTimeSeriesForecastingSD::AR_model(train,future,future,j,8,.1)$forecasts_ar_model,
        ARIMA=MpoxTimeSeriesForecastingSD::ARIMA_model(train,future,future,j,max_p=8))
      x <- x[x$Jurisdiction==j,]
      stopifnot(nrow(x)==1L,as.Date(x$date_week_start)==target,is.na(x$Actual))
      v <- x$Predicted
    }
    stopifnot(length(v)==1L,is.finite(v),v>=0)
    list(value=unname(v),reason=NA_character_)
  },error=function(e)list(value=NA_real_,reason=conditionMessage(e)))
  result
}
score <- function(x) {
  v <- x[is.finite(x$predicted),]
  if(!nrow(v)) return(list(n=0L,mae=NULL,rmse=NULL,bias=NULL,upward_mae=NULL))
  e <- v$predicted-v$actual
  up <- v$actual>v$last_observed
  list(n=nrow(v),mae=mean(abs(e)),rmse=sqrt(mean(e^2)),bias=mean(e),
       upward_mae=if(any(up))mean(abs(e[up]))else NULL)
}
run_region <- function(data,j) {
  p <- prepare(data,j,issue)
  z <- p$rows
  n <- nrow(z)
  origin <- tail(z$date_week_start,1)
  horizon <- max(2L,as.integer(issue-origin)/7L)
  target <- origin+7L*horizon
  candidates <- if(horizon==2L) methods else c("PERSISTENCE","MEAN4","ARIMA")
  info <- list(jurisdiction=j,source=if(j=="SanDiego")"local_verified_against_aggregate"else"aggregate_public_series_unreconciled",
    reported_rows=p$reported,training_rows=n,omitted_before_contiguous_tail=p$omitted_before_contiguous_tail,
    training_start=as.character(z$date_week_start[1]),origin=as.character(origin),target=as.character(target),horizon_weeks=horizon,
    observations=lapply(seq.int(max(1L,n-15L),n),function(i)list(date=as.character(z$date_week_start[i]),cases=z$Cases[i])),
    last_observed=tail(z$Cases,1),age_days=as.integer(as_of-origin),
    target_relation=if(target>as_of)"future_week"else if(target>=issue)"current_week"else"past_week",
    status="withheld",reason=NULL,models=list(),validation=NULL)
  if(!horizon %in% 2:4 || as.integer(as_of-origin)>34L) {info$reason <- "Reporting lag exceeds supported horizon"; return(info)}
  if(n<52L) {info$reason <- "Insufficient contiguous training history"; return(info)}
  # Evaluate up to 52 latest historical origins; select on the earlier half only.
  # Latest revised data, not historical as-of vintages: no operational performance claim.
  if(n>=52L+horizon) {
    ends <- seq.int(max(52L,n-horizon-51L),n-horizon)
    back <- do.call(rbind,lapply(ends,function(i)do.call(rbind,lapply(candidates,function(m){
      pred <- predict_one(z[seq_len(i),],j,m,horizon)
      data.frame(jurisdiction=j,origin=as.character(z$date_week_start[i]),
        target=as.character(z$date_week_start[i+horizon]),method=m,predicted=pred$value,
        actual=z$Cases[i+horizon],last_observed=z$Cases[i],reason=pred$reason)
    }))))
    split <- floor(length(ends)/2)
    # Purge horizon origins between selection and holdout: the target label for the
    # last selection origin must precede the first holdout origin.
    selection_dates <- if(split) as.character(z$date_week_start[ends[seq_len(split)]]) else character()
    holdout_dates <- if(split+horizon+1L<=length(ends)) as.character(z$date_week_start[ends[seq.int(split+horizon+1L,length(ends))]]) else character()
    back$partition <- ifelse(back$origin %in% selection_dates,"selection",ifelse(back$origin %in% holdout_dates,"holdout","purged"))
    write.csv(back,file.path(outdir,paste0(j,"-backtest.csv")),row.names=FALSE,na="")
    selection <- setNames(lapply(candidates,function(m)score(back[back$partition=="selection"&back$method==m,])),candidates)
    holdout <- setNames(lapply(candidates,function(m)score(back[back$partition=="holdout"&back$method==m,])),candidates)
    candidate <- NULL
    if(length(selection_dates)>=12L && length(holdout_dates)>=12L) {
      eligible <- candidates[vapply(selection,function(s)s$n==length(selection_dates),logical(1))]
      if(length(eligible)) candidate <- eligible[which.min(vapply(selection[eligible],function(s)s$mae,numeric(1)))]
    }
    gate <- !is.null(candidate) && holdout[[candidate]]$n==length(holdout_dates) &&
      holdout[["PERSISTENCE"]]$n==length(holdout_dates) &&
      holdout[[candidate]]$mae<=holdout[["PERSISTENCE"]]$mae
    info$validation <- list(vintage="latest_revised_snapshot_not_as_issued",selection=selection,holdout=holdout,
      horizon_weeks=horizon,selection_origins=length(selection_dates),holdout_origins=length(holdout_dates),
      selected_candidate=candidate,holdout_baseline_gate=gate)
  }
  if(any(data$Jurisdiction==j & data$date_week_start>=target & !is.na(data$Cases))) {info$reason <- "Target or later observation already present"; return(info)}
  if(target<issue) {info$reason <- "Stale target or source"; return(info)}
  info$models <- setNames(lapply(candidates,function(m)predict_one(z,j,m,horizon)),candidates)
  candidate <- info$validation$selected_candidate
  passed <- isTRUE(info$validation$holdout_baseline_gate) &&
    !is.null(candidate) && isTRUE(is.finite(info$models[[candidate]]$value))
  # Predeclared operational fallback, not a second model-selection attempt on holdout.
  # Only extended horizons; never call a fallback a holdout-winning model.
  if(!passed && horizon>2L &&
     isTRUE(info$validation$holdout[["PERSISTENCE"]]$n>=12L) &&
     isTRUE(is.finite(info$models[["PERSISTENCE"]]$value))) {
    info$validation$display_method <- "PERSISTENCE"
    info$validation$display_policy <- "extended_horizon_persistence_fallback"
  } else if(!passed) {
    info$reason <- "Horizon-specific validation or selected model failed"; return(info)
  } else {
    info$validation$display_method <- candidate
    info$validation$display_policy <- "validated_selection"
  }
  info$status <- "experimental"
  info$reason <- if(info$validation$display_policy=="extended_horizon_persistence_fallback") "Experimental persistence fallback for reporting delay; selected model did not pass validation" else "Shadow only; source semantics, as-issued performance and public promotion not certified"
  info
}
sd <- snapshot("sd","california/mpox_sd_weekly_basic.csv")
ag <- snapshot("aggregate","aggregated/mpox_aggregated.csv")
local <- normalize(sd$data)
live <- normalize(ag$data)
# The San Diego comparator is a hard gate for that region, not other regions.
result <- lapply(regions,function(j)tryCatch({
  if(j=="SanDiego"){
    a <- prepare(local,j,issue)$rows
    b <- prepare(live,j,issue)$rows
    stopifnot(identical(as.character(a$date_week_start),as.character(b$date_week_start)),all(a$Cases==b$Cases))
    run_region(local,j)
  }else run_region(live,j)
},error=function(e)list(jurisdiction=j,status="withheld",reason=conditionMessage(e))))
# Small deterministic checks against the original failure class.
fixture <- data.frame(Jurisdiction=c("A","A","A","A","B"),date_week_start=as.Date(c("2026-10-04","2026-10-11","2026-10-25","2026-11-01","2026-11-08")),Cases=c(4,0,7,NA,9))
f <- prepare(fixture,"A",as.Date("2026-11-15"))
stopifnot(nrow(f$rows)==1L,f$rows$Cases==7,f$rows$date_week_start==as.Date("2026-10-25"))
stopifnot(prepare(fixture,"B",as.Date("2026-11-15"))$rows$Cases==9)
zero <- prepare(fixture,"A",as.Date("2026-10-25"))
stopifnot(tail(zero$rows$Cases,1)==0)
manifest <- list(schema_version=1L,stage="regional_shadow",publishable=FALSE,as_of=as.character(as_of),
  model_revision=REFERENCE_SHA,commit=Sys.getenv("GITHUB_SHA"),source_sha256=list(sd=sd$sha,aggregate=ag$sha),
  available_source_jurisdictions=sort(unique(live$Jurisdiction)),regions=result,
  limitations=c("No historical data vintages: retrospective results may be optimistic.",
    "Aggregate series may differ from research raw counts; no mixed historical sources.",
    "No calibrated intervals or public publication; native VAR-LASSO unchanged."))
jsonlite::write_json(manifest,file.path(outdir,"regional-status.json"),auto_unbox=TRUE,pretty=TRUE,null="null",na="null",digits=8)
for(r in result) cat(r$jurisdiction,r$status,if(!is.null(r$origin))r$origin else "-",if(!is.null(r$target))r$target else "-",r$reason,"\n")
stopifnot(length(result)==length(regions),identical(vapply(result,function(x)x$jurisdiction,character(1)),regions))
