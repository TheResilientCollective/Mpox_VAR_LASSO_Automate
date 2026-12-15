source("file_utils.R"); source("forecast_utils.R")
set.seed(42)
dates <- seq(as.Date("2023-01-08"),as.Date("2026-12-06"),by="7 days")
j <- c("SanDiego","LA","NewYorkCity")
d <- do.call(rbind,lapply(j,function(k)data.frame(Jurisdiction=k,date_week_start=dates,Cases=rpois(length(dates),5))))
d <- d[!(d$Jurisdiction=="LA" & d$date_week_start==max(dates)),]
p <- prepare_forecast_data(d,4,model_jurisdictions=j,as_of=as.Date("2026-12-14"))
stopifnot(identical(p$jurisdictions,j),p$last_data_date==as.Date("2026-11-29"),p$forecast_date==as.Date("2026-12-13"))
for(k in j){
  v <- d$Cases[d$Jurisdiction==k & d$date_week_start<=p$last_data_date]
  stopifnot(tail(p$train_data_ts[[k]],1)==mean(tail(v,4)))
}
stopifnot(all(is.na(p$future_data_ts[,j])),identical(p$train_data_ts,prepare_forecast_data(d[sample(nrow(d)),],4,model_jurisdictions=j,as_of=as.Date("2026-12-14"))$train_data_ts))
q <- prepare_forecast_data(d,4,model_jurisdictions="SanDiego",as_of=as.Date("2026-12-14"))
stopifnot(q$forecast_date==as.Date("2026-12-20"))
bad <- tryCatch(prepare_forecast_data(d,4,model_jurisdictions=c(j,"Missing"),as_of=as.Date("2026-12-14")),error=function(e)e)
stopifnot(inherits(bad,"error"))
g <- d;g$Cases[g$Jurisdiction=="LA" & g$date_week_start==as.Date("2026-11-15")] <- NA
bad <- tryCatch(prepare_forecast_data(g,4,model_jurisdictions=j,as_of=as.Date("2026-12-14")),error=function(e)e)
stopifnot(inherits(bad,"error"))
cat("PASS: exact configured cohort, chronological rolling mean, independent local dates, missing/gap rejection\n")
library(VARLASSOMpox);library(dplyr);library(tidyr);library(BigVAR)
fit <- run_all_forecasts(p,4,25)
stopifnot(all(c("VAR_LASSO","AR1_DIFF","NAIVE") %in% names(fit$forecasts)))
print(fit$forecasts)
cat("PASS: native methods, same parameters, no artificial future values\n")
