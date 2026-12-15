# Pre-specified sensitivity analysis, not independent prospective validation.
# The only changed scientific variable is exclusion of Philadelphia.
source("reference_pipeline.R")
load_reference()
dir.create("operational-validation",showWarnings=FALSE)
d <- as.data.frame(readxl::read_excel("Paper/data_mpox.xlsx"))
d$date_week_start <- as.Date(d$date_week_start)
d <- d[d$Jurisdiction %in% PREDICTORS & d$Year>=2023,]
stopifnot(nrow(d)==1078L,!anyNA(d$Cases))
tr <- as.data.frame(MpoxTimeSeriesForecastingSD::GET_TS_DATA(d[d$Week_Number<=84,]))
fu <- as.data.frame(MpoxTimeSeriesForecastingSD::GET_TS_DATA(d[d$Week_Number>84,]))
tr <- tr[order(tr$Week_Number),c("Week_Number","date_week_start",PREDICTORS)]
fu <- fu[order(fu$Week_Number),names(tr)]
stopifnot(nrow(tr)==52L,nrow(fu)==46L)
quiet <- function(expr){invisible(capture.output(value <- force(expr)));value}
var <- function(tr,fu) quiet(MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP(tr,fu,fu,lambda=.1,n_lags=25))$df_pred_results
a <- var(tr,fu)
cols <- setdiff(names(tr),"Philadelphia")
b <- var(tr[,cols],fu[,cols])
local <- c("Week_Number","date_week_start","SanDiego")
t <- tr[,local];f <- fu[,local]
ar <- quiet(MpoxTimeSeriesForecastingSD::AR_model(t,f,f,"SanDiego",8,.1))$forecasts_ar_model
nb <- quiet(MpoxTimeSeriesForecastingSD::NB_FORECAST_TWO_STEP_SD(t,f,n_lags=8,lambda=.1))$results_df
arima <- quiet(MpoxTimeSeriesForecastingSD::ARIMA_model(t,f,f,"SanDiego",max_p=8))
naive <- quiet(MpoxTimeSeriesForecastingSD::NAIVE_PERSISTANCE_MODEL(t,f,f))$df_pred_results
w <- pmax(diff(c(tail(t$SanDiego,1),f$SanDiego)),0)[-1]
models <- list(REFERENCE_11=a,NO_PHILADELPHIA_10=b,AR_LASSO=ar,NB_AR_LASSO=nb,ARIMA=arima,NAIVE=naive)
pred <- do.call(rbind,lapply(names(models),function(m){
  x <- models[[m]];x <- x[x$Jurisdiction=="SanDiego",];x <- x[order(x$Week_Number),]
  stopifnot(nrow(x)==45L,all(x$Week_Number==f$Week_Number[-1]),all(x$Actual==f$SanDiego[-1]),all(is.finite(x$Predicted)))
  data.frame(model=m,target=as.Date(x$date_week_start),origin=as.Date(x$date_week_start)-14L,actual=x$Actual,predicted=x$Predicted,weight=w)
}))
score <- function(x){
  e <- x$predicted-x$actual
  c(n=nrow(x),weighted_rmse=sqrt(weighted.mean(e^2,x$weight)),weighted_mae=weighted.mean(abs(e),x$weight),weighted_bias=weighted.mean(e,x$weight),rmse=sqrt(mean(e^2)),mae=mean(abs(e)),bias=mean(e),rise_mae=mean(abs(e[x$weight>0])))
}
scores <- do.call(rbind,lapply(split(pred,pred$model),score))
stopifnot(max(abs(scores["REFERENCE_11",c("weighted_rmse","weighted_mae","weighted_bias")]-c(1.80,1.51,-1.09)))<.03)
print(round(scores,4))
cat("NO_PHILADELPHIA minus REFERENCE:\n");print(round(scores["NO_PHILADELPHIA_10",]-scores["REFERENCE_11",],4))
write.csv(pred,"operational-validation/historical_predictions.csv",row.names=FALSE)
write.csv(scores,"operational-validation/historical_scores.csv")
cat("Historical sensitivity only: 2024 previously used in manuscript; no new independent performance claim; no deployment.\n")
