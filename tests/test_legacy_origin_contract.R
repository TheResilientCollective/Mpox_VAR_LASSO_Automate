# Exercise the real alignment and output boundary without installing legacy model dependencies.
source("forecast_utils.R")
source("output_utils.R")
fail <- function(expr,pattern) {
  e <- tryCatch({force(expr);NULL},error=function(e)e)
  stopifnot(inherits(e,"error"),grepl(pattern,conditionMessage(e),fixed=TRUE))
}
dates <- seq(as.Date("2025-01-05"),by="7 days",length.out=100)
a <- data.frame(Jurisdiction="SD",date_week_start=dates,Cases=rep(4,100))
b <- data.frame(Jurisdiction="LA",date_week_start=dates[1:98],Cases=rep(2,98))
a$Cases[2] <- 0
d <- rbind(a,b)
asof <- max(dates)+7L
p <- align_legacy_panel(d,asof)
stopifnot(p$origin==dates[98],nrow(p$data)==196,any(p$data$Cases==0),max(p$data$date_week_start)==dates[98])
fail(align_legacy_panel(rbind(d,d[1,]),asof),"Duplicate")
gap <- d;gap$Cases[10] <- NA_real_
fail(align_legacy_panel(gap,asof),"Missing training week")
fail(align_legacy_panel(transform(d,Cases=-1),asof),"Invalid counts")
GET_SMOOTH_DATA <- function(data,window) {stopifnot(max(data$date_week_start)==dates[98]);data}
GET_TS_DATA <- function(data) {
  w <- reshape(data[,c("Week_Number","date_week_start","Jurisdiction","Cases")],idvar=c("Week_Number","date_week_start"),timevar="Jurisdiction",direction="wide")
  names(w) <- sub("^Cases\\.","",names(w));w[order(w$Week_Number),]
}
f <- prepare_forecast_data(d,4,as_of=asof)
stopifnot(f$forecast_date==dates[100],all(is.na(f$future_data_ts[,f$jurisdictions])),
          all(is.na(f$future_real_ts[,f$jurisdictions])))
# Wrong target is rejected instead of merely relabeling it.
VAR_LASSO_FORECAST_TWO_STEP_CI <- function(...) list(df_pred_results=data.frame(date_week_start=dates[98],Jurisdiction="SD",Predicted=4,Lower_CI=3,Upper_CI=5))
AR_model_CI <- function(...) stop("mock unavailable")
SIMPLE_NAIVE_FORECAST <- function(...) stop("mock unavailable")
fail(suppressWarnings(run_all_forecasts(f,4,25)),"origin/target contract")
fc <- data.frame(jurisdiction="SD",date_week_start=dates[100],method="VAR_LASSO",predicted=4,lower_ci=NA_real_,upper_ci=NA_real_)
fail(write_forecasts_csv(d,fc,"SD",tempdir()),"overlaps observations")
cat("PASS: actual alignment, explicit zero, missing count, duplicate, placeholder, wrong target, observed target guards. Model numerical validation is separate.\n")
