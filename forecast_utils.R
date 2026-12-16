#' Forecast Utilities for Mpox VAR-Lasso Pipeline
#'
#' Functions to prepare data and run forecast models.

#' Align legacy multivariate training to a complete common weekly panel.
#' A missing observation is never a zero. No smoothing or forecast is allowed
#' to see records beyond the common origin. Retain the legacy model settings.
align_legacy_panel <- function(data_long, as_of=Sys.Date()) {
  required <- c("Jurisdiction", "date_week_start", "Cases")
  if (!all(required %in% names(data_long))) stop("Missing input columns")
  d <- data_long
  d$date_week_start <- as.Date(d$date_week_start)
  if (anyNA(d$date_week_start) || any(as.POSIXlt(d$date_week_start)$wday != 0L))
    stop("Invalid epidemiological week")
  if (anyNA(d$Jurisdiction) || any(!nzchar(as.character(d$Jurisdiction))))
    stop("Missing jurisdiction")
  if (anyDuplicated(d[c("Jurisdiction","date_week_start")])) stop("Duplicate jurisdiction-week")
  if (!is.numeric(d$Cases) || any(!is.na(d$Cases) & (!is.finite(d$Cases) | d$Cases < 0 | d$Cases != floor(d$Cases))))
    stop("Invalid counts")
  issue_week <- as.Date(as_of) - as.POSIXlt(as.Date(as_of))$wday
  jurisdictions <- unique(as.character(d$Jurisdiction))
  eligible <- d[d$date_week_start < issue_week & !is.na(d$Cases),,drop=FALSE]
  by_j <- lapply(jurisdictions, function(j) eligible$date_week_start[eligible$Jurisdiction==j])
  if (any(lengths(by_j)==0L)) stop("Missing completed observations for required jurisdiction")
  origin <- as.Date(min(vapply(by_j,function(x) as.numeric(max(x)),numeric(1))),origin="1970-01-01")
  first <- as.Date(max(vapply(by_j,function(x) as.numeric(min(x)),numeric(1))),origin="1970-01-01")
  if (first > origin) stop("No shared training window")
  dates <- seq(first, origin, by="7 days")
  if (length(dates)<52L) stop("Insufficient complete shared training weeks")
  panel <- eligible[eligible$date_week_start %in% dates,,drop=FALSE]
  if (nrow(panel)!=length(dates)*length(jurisdictions)) stop("Missing training week; no zero imputation")
  panel$Week_Number <- match(panel$date_week_start,dates)
  panel <- panel[order(panel$Jurisdiction,panel$date_week_start),,drop=FALSE]
  list(data=panel, origin=origin, dates=dates, jurisdictions=jurisdictions)
}

#' Prepare aligned legacy forecast data without substituting missing inputs.
prepare_forecast_data <- function(data_long, roll_window, missing_threshold=0.1, as_of=Sys.Date()) {
  aligned <- align_legacy_panel(data_long, as_of)
  df_smooth <- GET_SMOOTH_DATA(aligned$data, roll_window)
  train <- GET_TS_DATA(df_smooth)
  jurisdiction_cols <- setdiff(names(train),c("Week_Number","date_week_start"))
  train$date_week_start <- as.Date(train$date_week_start)
  if (!setequal(jurisdiction_cols,aligned$jurisdictions) || anyNA(train[,jurisdiction_cols,drop=FALSE]) ||
      any(!is.finite(as.matrix(train[,jurisdiction_cols,drop=FALSE]))) ||
      any(diff(as.integer(train$date_week_start))!=7L) ||
      max(train$date_week_start)!=aligned$origin || nrow(train)<52L)
    stop("Incomplete or misaligned smoothed training data")
  last_date <- aligned$origin
  last_week <- max(train$Week_Number)
  future <- data.frame(Week_Number=last_week+1:2,date_week_start=last_date+c(7L,14L))
  for (jur in jurisdiction_cols) future[[jur]] <- NA_real_
  list(train_data_ts=train,future_data_ts=future,future_real_ts=future,
       last_data_date=last_date,forecast_date=last_date+14L,jurisdictions=jurisdiction_cols)
}

#' Run all forecast methods
#'
#' Runs VAR-Lasso, AR-Lasso, and Naive forecast methods, each producing
#' 2-week-ahead predictions.
#'
#' @param forecast_data List from prepare_forecast_data()
#' @param roll_window Rolling window used for smoothing
#' @param n_lags Maximum lag order for models
#'
#' @return Data frame with columns: date_week_start, Jurisdiction, method,
#'   predicted, lower_ci, upper_ci
run_all_forecasts <- function(forecast_data, roll_window, n_lags) {
  train <- forecast_data$train_data_ts
  future <- forecast_data$future_data_ts
  future_real <- forecast_data$future_real_ts
  jurisdictions <- forecast_data$jurisdictions

  results <- data.frame()

  # VAR-Lasso with CI
  message("Running VAR-Lasso forecast...")
  var_result <- tryCatch({
    VAR_LASSO_FORECAST_TWO_STEP_CI(
      train_data_ts = train,
      future_data_ts = future,
      future_real_ts = future_real,
      ROLL_WINDOW = roll_window,
      n_lags = n_lags,
      alpha = 0.05
    )
  }, error = function(e) {
    warning(sprintf("VAR-Lasso failed: %s", e$message))
    NULL
  })

  if (!is.null(var_result)) {
    var_df <- var_result$df_pred_results
    var_df <- var_df[, c("date_week_start", "Jurisdiction", "Predicted", "Lower_CI", "Upper_CI")]
    var_df$method <- "VAR_LASSO"
    names(var_df) <- c("date_week_start", "jurisdiction", "predicted", "lower_ci", "upper_ci", "method")
    results <- rbind(results, var_df)
  }

  # AR-Lasso with CI
  message("Running AR-Lasso forecast...")
  ar_result <- tryCatch({
    AR_model_CI(
      train_data_ts = train,
      future_data_ts = future,
      future_real_ts = future_real,
      list_jur = jurisdictions,
      n_step_ahead = 2,
      alpha = 0.05
    )
  }, error = function(e) {
    warning(sprintf("AR-Lasso failed: %s", e$message))
    NULL
  })

  if (!is.null(ar_result)) {
    ar_df <- ar_result[, c("date_week_start", "Jurisdiction", "Predicted", "Lower_CI", "Upper_CI")]
    ar_df$method <- "AR_LASSO"
    names(ar_df) <- c("date_week_start", "jurisdiction", "predicted", "lower_ci", "upper_ci", "method")
    results <- rbind(results, ar_df)
  }

  # Naive forecast (no CI)
  message("Running Naive forecast...")
  naive_result <- tryCatch({
    SIMPLE_NAIVE_FORECAST(
      train_data_ts = train,
      future_data_ts = future,
      future_real_ts = future_real,
      n_step_ahead = 2
    )
  }, error = function(e) {
    warning(sprintf("Naive forecast failed: %s", e$message))
    NULL
  })

  if (!is.null(naive_result)) {
    naive_df <- naive_result$df_pred_results
    naive_df <- naive_df[, c("date_week_start", "Jurisdiction", "Predicted")]
    naive_df$lower_ci <- NA_real_
    naive_df$upper_ci <- NA_real_
    naive_df$method <- "NAIVE"
    names(naive_df) <- c("date_week_start", "jurisdiction", "predicted", "lower_ci", "upper_ci", "method")
    results <- rbind(results, naive_df)
  }

  if (nrow(results) == 0) {
    stop("All forecast methods failed")
  }

  results$date_week_start <- as.Date(results$date_week_start)
  if (anyNA(results$date_week_start) || any(results$date_week_start != forecast_data$forecast_date) ||
      any(!is.finite(results$predicted) | results$predicted < 0) ||
      anyDuplicated(results[c("jurisdiction","method","date_week_start")]))
    stop("Legacy output violates origin/target contract; do not relabel predictions")
  results
}
