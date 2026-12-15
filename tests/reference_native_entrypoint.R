source("reference_pipeline.R")
tmp <- tempfile("native-reference-"); dir.create(tmp)
inp <- file.path(tmp,"input"); out <- file.path(tmp,"output")
dir.create(inp); dir.create(out)
d <- as.data.frame(readxl::read_excel("Paper/data_mpox.xlsx"))
d$date_week_start <- as.Date(d$date_week_start)
# Use the original eleven-series workbook and withhold the last two weeks.
# This is a historical replay, not a live forecast or a historical issued forecast.
d <- d[d$Jurisdiction %in% PREDICTORS & d$date_week_start<=as.Date("2024-11-03") & d$Year>=2023,c("Jurisdiction","date_week_start","Cases")]
snapshot <- file.path(inp,"mpox_combined_weekly.csv")
write.csv(d,snapshot,row.names=FALSE,na="")
sha <- digest::digest(file=snapshot,algo="sha256")
param <- file.path(inp,"runtime_parameters.json")
jsonlite::write_json(list(as_of="2024-11-04",input_semantics="raw_weekly_counts",source_release_id="research-workbook-historical-replay",input_sha256=sha),param,auto_unbox=TRUE)
Sys.setenv(SIMULATOR_CODE_DIR=getwd(),SIMULATOR_INPUT_DIR=inp,SIMULATOR_OUTPUT_DIR=out,SIMULATOR_RUNTIME_PARAMS_FILE=param)
result <- system2(file.path(R.home("bin"),"Rscript"),c("--vanilla","main.R"),stdout=TRUE,stderr=TRUE)
if(!is.null(attr(result,"status"))) stop(paste(result,collapse="\n"))
meta <- jsonlite::read_json(file.path(out,"results.json"))
receipt <- jsonlite::read_json(file.path(out,"reference-receipt.json"))
stopifnot(identical(meta,receipt),all(file.exists(file.path(out,unlist(meta$output_manifest)))),
 "reference-receipt.json" %in% unlist(meta$output_manifest),
 meta$summary$input_sha256==sha,meta$summary$model_revision==REFERENCE_SHA,
 meta$summary$forecast_origin_date=="2024-11-03",meta$summary$forecast_date=="2024-11-17",
 meta$summary$publishable==FALSE)
csv <- read.csv(file.path(out,"mpox_forecasts.csv"))
fc <- csv[csv$type=="forecast",]
stopifnot(nrow(fc)==5L,setequal(fc$method,METHODS),all(fc$epiweek_start=="2024-11-17"),
 all(is.finite(fc$predicted)),fc$predicted[fc$method=="NAIVE"]==d$Cases[d$Jurisdiction=="SanDiego" & d$date_week_start==as.Date("2024-11-03")])
print(fc)
cat("PASS_NATIVE_HISTORICAL_REFERENCE_ENTRYPOINT\n")
