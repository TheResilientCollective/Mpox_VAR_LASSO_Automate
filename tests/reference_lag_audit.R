# Determine whether reporting delays are compatible with the exact research model.
# Historical fitted coefficients are diagnostic only; they cannot authorize
# missing inputs in a new expanding-window multivariate fit.
source("reference_pipeline.R")
load_reference()
dir.create("lag-audit",showWarnings=FALSE)
fn <- MpoxTimeSeriesForecastingSD::VAR_LASSO_FORECAST_TWO_STEP
writeLines(deparse(fn), "lag-audit/pinned_var_function.R")
cat("PINNED FUNCTION BODY\n");cat(paste(deparse(fn),collapse="\n"),"\n")
d <- as.data.frame(readxl::read_excel("Paper/data_mpox.xlsx"))
d$date_week_start <- as.Date(d$date_week_start)
d <- d[d$Jurisdiction %in% PREDICTORS & d$Year>=2023,]
# Last original data vintage: a single fully observed expanding-window fit.
origin <- max(d$date_week_start)
p <- prepare_reference(d,as.character(origin+7L))
fit <- run_reference(p)
coeff <- fit$var_coefficients
write.csv(coeff,"lag-audit/last_original_fit_coefficients.csv",row.names=FALSE)
cat("Coefficient fields:",paste(names(coeff),collapse=", "),"\n")
print(utils::head(coeff,20))
if(all(c("Response","Predictor","Coefficient") %in% names(coeff))){
  sd <- coeff[coeff$Response=="SanDiego" & coeff$Coefficient!=0,,drop=FALSE]
  cat("Nonzero coefficients for San Diego at last original origin:\n")
  print(sd)
  write.csv(sd,"lag-audit/sd_active_coefficients.csv",row.names=FALSE)
}
cat("DECISION: exact upstream expanding-window fit requires complete multivariate training and recursive t+1; stale coefficients or forecast-only missing-lag handling constitute a different operational method. Do not relax current complete input gate.\n")
