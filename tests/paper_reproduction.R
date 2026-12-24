# Retrospective research reproduction, not a current forecast or an as-issued backtest.
source("reference_pipeline.R")
load_reference()
workbook <- "Paper/data_mpox.xlsx"
d <- as.data.frame(readxl::read_excel(workbook))
d$date_week_start <- as.Date(d$date_week_start)
d <- d[d$Jurisdiction %in% PREDICTORS & d$Year>=2023,]
stopifnot(nrow(d)==11L*98L, !anyNA(d$Cases),
          !anyDuplicated(d[c("Jurisdiction","Week_Number")]))
# Validate the recovered workbook against published table 1 (2023 and 2024).
expected <- rbind(
  NewYorkCity=c(198,392), LA=c(120,202), Georgia=c(90,70),
  Illinois=c(145,77), NewJersey=c(37,80), SanDiego=c(59,77),
  Philadelphia=c(9,46), Colorado=c(15,107), Massachusetts=c(24,46),
  Ohio=c(28,45), NewYork=c(43,46))
for (j in rownames(expected))
  stopifnot(sum(d$Cases[d$Jurisdiction==j & d$Year==2023])==expected[j,1],
            sum(d$Cases[d$Jurisdiction==j & d$Year==2024])==expected[j,2])
# Preserve the workbook's column order as in the paper; explicitly sort dates.
tr <- MpoxTimeSeriesForecastingSD::GET_TS_DATA(d[d$Week_Number<=84,])
fu <- MpoxTimeSeriesForecastingSD::GET_TS_DATA(d[d$Week_Number>84,])
tr <- as.data.frame(tr[order(tr$Week_Number),])
fu <- as.data.frame(fu[order(fu$Week_Number),names(tr)])
stopifnot(nrow(tr)==52L,nrow(fu)==46L,all(diff(c(tr$Week_Number,fu$Week_Number))==1),
          all(diff(as.integer(c(tr$date_week_start,fu$date_week_start)))==7))
cols <- c("Week_Number","date_week_start","SanDiego")
t <- tr[,cols]; f <- fu[,cols]
# Only aggregate metrics go to stdout. No new case-level data artifacts.
quiet <- function(expr) { invisible(capture.output(value <- force(expr))); value }
v <- quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(tr,fu,fu,lambda=.1,n_lags=25))$df_pred_results
a <- quiet(MpoxTimeSeriesForecastingSD::AR_model(t,f,f,"SanDiego",8,.1))$forecasts_ar_model
n <- quiet(MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(t,f,n_lags=8,lambda=.1))$results_df
i <- quiet(MpoxTimeSeriesForecastingSD::ARIMA_model(t,f,f,"SanDiego",max_p=8))
p <- quiet(MpoxTimeSeriesForecastingSD::NAIVE_PERSISTANCE_MODEL(t,f,f))$df_pred_results
weights <- pmax(diff(c(tail(t$SanDiego,1),f$SanDiego)),0)[-1]
score <- function(x) {
  x <- x[x$Jurisdiction=="SanDiego",]
  x <- x[order(x$Week_Number),]
  stopifnot(nrow(x)==45L, all(x$Week_Number==f$Week_Number[-1]),
            all(x$Actual==f$SanDiego[-1]), all(is.finite(x$Predicted)))
  e <- x$Predicted-x$Actual
  c(slope_weighted_rmse=sqrt(weighted.mean(e^2,weights)),
    slope_weighted_mae=weighted.mean(abs(e),weights),slope_weighted_bias=weighted.mean(e,weights))
}
scores <- do.call(rbind,lapply(list(v,a,n,i,p),score))
rownames(scores) <- METHODS
paper <- rbind(c(1.80,1.51,-1.09),c(2.53,2.07,-1.95),c(2.71,2.26,-2.22),
               c(2.71,2.30,-2.19),c(2.46,1.88,-1.81))
print(round(scores,4))
print(round(scores-paper,4))
cat("Workbook SHA256:",digest::digest(file=workbook,algo="sha256"),"\n")
cat("Exact Table 1 totals matched for all eleven jurisdictions; 45 target weeks per model.\n")
# Published values rounded to two decimals; allow small platform differences,
# but fail if reproduction materially differs.
if (any(abs(scores-paper)>.03)) stop("Table 2 reproduction outside tolerance; inspect model/dependency versions")
cat("Table 2 reproduction within 0.03 cases on all 15 metrics.\n")
