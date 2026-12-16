# Prospective, San Diego-specific adapter for the November 2026 research model.
# Never source the legacy VARLASSOMpox package in this entry point.
REFERENCE_SHA <- "251f78c8a82d52cf5095e8f3c36e9bdf5a1c0cd3"
PREDICTORS <- c("NewYorkCity", "LA", "Georgia", "Illinois", "NewJersey",
                "SanDiego", "Philadelphia", "Colorado", "Massachusetts",
                "Ohio", "NewYork")
REDUCED_PREDICTORS <- setdiff(PREDICTORS, "Philadelphia")
METHODS <- c("VAR_LASSO", "AR_LASSO", "NB_AR_LASSO", "ARIMA", "NAIVE")

parse_date <- function(x, label) {
  y <- as.Date(as.character(x), format="%Y-%m-%d")
  if (length(y) == 0L || anyNA(y) || any(format(y, "%Y-%m-%d") != as.character(x)))
    stop("Invalid ", label, ": expected ISO date")
  y
}

prepare_reference <- function(data, as_of, start_date="2023-01-08",
                              min_weeks=52L, max_origin_age_days=20L, cohort=PREDICTORS) {
  if (!identical(cohort,PREDICTORS) && !identical(cohort,REDUCED_PREDICTORS)) stop("Unsupported predictor cohort")
  required <- c("Jurisdiction", "date_week_start", "Cases")
  if (!all(required %in% names(data))) stop("Missing required input columns")
  as_of <- parse_date(as_of, "as_of")
  start <- parse_date(start_date, "start_date")
  if (length(as_of)!=1L || length(start)!=1L || as.POSIXlt(start)$wday!=0L)
    stop("Expected one as_of and Sunday start_date")
  if (start > as_of) stop("Start is after as_of")
  data$Jurisdiction <- as.character(data$Jurisdiction)
  data$Jurisdiction[data$Jurisdiction %in% c("LosAngelesCounty","Los Angeles County")] <- "LA"
  data <- data[data$Jurisdiction %in% cohort, required, drop=FALSE]
  absent <- setdiff(cohort, unique(data$Jurisdiction))
  if (length(absent)) stop("Missing required predictor(s): ", paste(absent, collapse=", "))
  data$date_week_start <- parse_date(data$date_week_start, "date_week_start")
  if (any(as.POSIXlt(data$date_week_start)$wday != 0L)) stop("Input dates must be Sundays")
  raw_cases <- as.character(data$Cases)
  data$Cases <- suppressWarnings(as.numeric(raw_cases))
  if (any(!is.na(raw_cases) & nzchar(trimws(raw_cases)) & is.na(data$Cases)))
    stop("Unparseable case count")
  if (any(!is.na(data$Cases) & (!is.finite(data$Cases) | data$Cases < 0 |
                               data$Cases != floor(data$Cases))))
    stop("Cases must be nonnegative integer counts or NA")
  if (anyDuplicated(data[c("Jurisdiction","date_week_start")])) stop("Duplicate jurisdiction-week")
  if (any(data$date_week_start > as_of)) stop("Input contains observations after as_of")
  # Use the last *completed* epiweek; an in-progress week is not a completed count.
  issue_week <- as_of - as.POSIXlt(as_of)$wday
  eligible <- data[data$date_week_start < issue_week & !is.na(data$Cases), , drop=FALSE]
  last_by_jur <- vapply(cohort, function(j) {
    v <- eligible$date_week_start[eligible$Jurisdiction == j]
    if (!length(v)) stop("No completed observations for ", j)
    as.numeric(max(v))
  }, numeric(1))
  origin <- as.Date(min(last_by_jur), origin="1970-01-01")
  target <- origin + 14L
  sd_last <- max(data$date_week_start[data$Jurisdiction=="SanDiego" & !is.na(data$Cases)])
  if (origin < start || as.integer(as_of-origin) > max_origin_age_days)
    stop("Common origin stale or before training start: ", origin)
  # A target before issue week is a historical forecast; if already observed it is a nowcast.
  if (target <= issue_week || target <= sd_last)
    stop("No prospective two-week target: origin=", origin, "; target=", target,
         "; latest SD observation=", sd_last)
  dates <- seq(start, origin, by="7 days")
  if (length(dates) < min_weeks) stop("Insufficient training weeks")
  train <- data.frame(Week_Number=seq_along(dates), date_week_start=dates)
  for (j in cohort) {
    d <- data[data$Jurisdiction==j, , drop=FALSE]
    train[[j]] <- d$Cases[match(dates, d$date_week_start)]
    if (anyNA(train[[j]])) stop("Missing required training week(s) for ", j,
       ": ", paste(dates[is.na(train[[j]])], collapse=", "))
  }
  stopifnot(all(diff(as.integer(train$date_week_start))==7L),
            max(train$date_week_start)==origin)
  # Exactly one origin: the upstream rolling functions iterate nrow(future)-1.
  # Both future rows are NA; they are never used as training inputs for the single fit.
  future <- data.frame(Week_Number=nrow(train)+1:2,
                       date_week_start=origin+c(7L,14L))
  for (j in cohort) future[[j]] <- NA_real_
  list(train=train, future=future, origin=origin, target=target, as_of=as_of,
       last_by_jur=as.list(setNames(format(as.Date(last_by_jur, origin="1970-01-01")), cohort)),
       data=data, cohort=cohort)
}

load_reference <- function() {
  for (p in c("tidyr","tibble","forecast","BigVAR","mpath","dplyr"))
    suppressPackageStartupMessages(library(p, character.only=TRUE))
  suppressPackageStartupMessages(library(MpoxTimeSeriesForecastingSD))
  pkg_path <- system.file(package="MpoxTimeSeriesForecastingSD")
  marker <- file.path(pkg_path,"reference-commit.txt")
  sha <- if (file.exists(marker)) readLines(marker,warn=FALSE) else NA_character_
  if (length(sha)!=1L || is.na(sha) || !identical(as.character(sha), REFERENCE_SHA))
    stop("Reference package not installed from pinned research SHA")
}

run_reference <- function(prepared) {
  train <- prepared$train
  future <- prepared$future
  cohort <- if (is.null(prepared$cohort)) PREDICTORS else prepared$cohort
  if (!identical(cohort,PREDICTORS) && !identical(cohort,REDUCED_PREDICTORS)) stop("Unsupported predictor cohort")
  expected <- c("Week_Number","date_week_start",cohort)
  if (!identical(names(train),expected) || !identical(names(future),expected))
    stop("Scientific predictor contract mismatch; no model executed")
  if (anyNA(train) || nrow(future)!=2L || any(!is.na(future[,cohort])) ||
      !identical(as.Date(future$date_week_start), prepared$origin+c(7L,14L)))
    stop("Invalid prospective training/future contract")
  load_reference()
  cols <- c("Week_Number","date_week_start","SanDiego")
  tr <- train[,cols,drop=FALSE]
  fu <- future[,cols,drop=FALSE]
  # Invoke Hannah's actual low-level forecasters, not the evaluation wrappers
  # (which need realized test observations to calculate metrics).
  var_fit <- MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(
       train, future, future, lambda=0.1, n_lags=25)
  v <- var_fit$df_pred_results
  a <- MpoxTimeSeriesForecastingSD::AR_model(tr, fu, fu, jur_name="SanDiego",
       n_lags=8, lambda=0.1)$forecasts_ar_model
  n <- MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(tr, fu,
       n_lags=8, lambda=0.1, alpha=1)$results_df
  i <- MpoxTimeSeriesForecastingSD::ARIMA_model(tr, fu, fu, jur_name="SanDiego",
       max_p=8)
  p <- MpoxTimeSeriesForecastingSD::NAIVE_PERSISTANCE_MODEL(tr, fu, fu)$df_pred_results
  items <- list(v,a,n,i,p)
  out <- do.call(rbind, lapply(seq_along(items), function(k) {
    x <- items[[k]]
    x <- x[x$Jurisdiction=="SanDiego",,drop=FALSE]
    if (nrow(x)!=1L || as.Date(x$date_week_start)!=prepared$target ||
        !is.finite(x$Predicted) || x$Predicted<0 || !is.na(x$Actual))
      stop("Invalid prospective output from ", METHODS[k])
    data.frame(date_week_start=as.Date(x$date_week_start), jurisdiction="SanDiego",
       method=METHODS[k], predicted=x$Predicted, lower_ci=NA_real_, upper_ci=NA_real_)
  }))
  if (out$predicted[out$method=="NAIVE"] != tail(tr$SanDiego,1))
    stop("Persistence invariant failed")
  # Preserve the native joint forecast rows. The research evaluation is SD-only,
  # but the same fit may emit other cohort members; do not fit new models.
  if (identical(cohort,REDUCED_PREDICTORS)) {
    if (anyNA(v$Jurisdiction) || anyDuplicated(v$Jurisdiction) ||
        !all(v$Jurisdiction %in% cohort) || anyNA(v$date_week_start) ||
        any(as.Date(v$date_week_start)!=prepared$target) ||
        any(!is.finite(v$Predicted) | v$Predicted<0) || any(!is.na(v$Actual)))
      stop("Invalid native regional VAR output")
    regional <- v[v$Jurisdiction!="SanDiego",,drop=FALSE]
    if(nrow(regional)) out <- rbind(out,data.frame(date_week_start=as.Date(regional$date_week_start),
      jurisdiction=as.character(regional$Jurisdiction), method="VAR_LASSO", predicted=regional$Predicted,
      lower_ci=NA_real_,upper_ci=NA_real_))
  }
  list(forecasts=out, var_coefficients=var_fit$df_coeffs)
}

write_reference <- function(prepared, result, input_file, output_dir, source_release_id="synthetic_test") {
  dir.create(output_dir, recursive=TRUE, showWarnings=FALSE)
  d <- prepared$data
  f <- result$forecasts
  d <- d[d$Jurisdiction %in% unique(f$jurisdiction) & !is.na(d$Cases),]
  d <- d[order(d$Jurisdiction,d$date_week_start),]
  obs <- data.frame(epiweek_start=d$date_week_start, jurisdiction=as.character(d$Jurisdiction),
    cases=d$Cases, type="observation", method=NA_character_, predicted=NA_real_,
    lower_ci=NA_real_, upper_ci=NA_real_, forecast_origin=NA_character_,
    horizon_weeks=NA_integer_, model_version=NA_character_)
  fc <- data.frame(epiweek_start=f$date_week_start, jurisdiction=f$jurisdiction,
    cases=NA_real_, type="forecast", method=f$method, predicted=f$predicted,
    lower_ci=f$lower_ci, upper_ci=f$upper_ci,
    forecast_origin=as.character(prepared$origin), horizon_weeks=2L,
    model_version=REFERENCE_SHA)
  for(j in unique(fc$jurisdiction)) {
    dates <- obs$epiweek_start[obs$jurisdiction==j]
    if(!length(dates) || any(fc$epiweek_start[fc$jurisdiction==j] <= max(dates)))
      stop("Forecast overlaps observation for ",j)
  }
  write.csv(rbind(obs,fc), file.path(output_dir,"mpox_forecasts.csv"), row.names=FALSE, na="")
  # Upstream labels coefficients with the first future week; correct the metadata,
  # not the forecast, for this single prospective origin.
  coeff <- result$var_coefficients
  coeff$forecast_origin <- rep(as.character(prepared$origin),nrow(coeff))
  write.csv(coeff,file.path(output_dir,"var_coefficients.csv"),row.names=FALSE,na="")
  summary <- list(status="staging_unvalidated", publishable=FALSE,
    model_revision=REFERENCE_SHA, input_sha256=digest::digest(file=input_file, algo="sha256"),
    source_release_id=source_release_id,
    as_of=as.character(prepared$as_of), forecast_origin_date=as.character(prepared$origin),
    target_relation_to_issue=if (prepared$target > prepared$as_of) "future_week" else "current_week",
    forecast_date=as.character(prepared$target), horizon_weeks=2L,
    training_start=as.character(min(prepared$train$date_week_start)),
    training_weeks=nrow(prepared$train), jurisdictions=as.list(unique(f$jurisdiction)),
    predictors=as.list(if(is.null(prepared$cohort)) PREDICTORS else prepared$cohort), latest_completed_by_jurisdiction=prepared$last_by_jur,
    forecast_csv_sha256=digest::digest(file=file.path(output_dir,"mpox_forecasts.csv"),algo="sha256"),
    methods=as.list(METHODS), lambda=0.1, var_lags=25L, ar_lags=8L,
    uncertainty="not calibrated; intentionally absent",
    r_version=R.version.string,
    dependency_versions=as.list(setNames(vapply(c("MpoxTimeSeriesForecastingSD","BigVAR","mpath","forecast","dplyr","tidyr"),
      function(p) as.character(utils::packageVersion(p)), character(1)),
      c("MpoxTimeSeriesForecastingSD","BigVAR","mpath","forecast","dplyr","tidyr"))))
  jsonlite::write_json(list(summary=summary, plots=list(), history=list(),
    output_manifest=list("mpox_forecasts.csv","var_coefficients.csv")), file.path(output_dir,"results.json"),
    auto_unbox=TRUE, pretty=TRUE)
}
