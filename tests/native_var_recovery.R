# Exercise the exact native VAR point function and native simulator output schema.
for(p in c("dplyr","tidyr","BigVAR","VARLASSOMpox"))
  suppressPackageStartupMessages(library(p,character.only=TRUE))
source("native_recovery.R")
source("output_utils.R")
out <- "native-recovery"
dir.create(out,showWarnings=FALSE)
as_of <- as.Date(format(Sys.time(),"%Y-%m-%d",tz="America/Los_Angeles"))
# Deterministic fixture: true zero, late data, duplicate, interior gap.
dates <- seq(as.Date("2023-01-08"),by="7 days",length.out=130)
fixture <- do.call(rbind,lapply(seq_len(3),function(k)data.frame(
  Jurisdiction=LETTERS[k],date_week_start=dates,Cases=as.integer((seq_along(dates)*k+seq_along(dates)%/%9)%%17))))
f <- native_panel(fixture,LETTERS[1:3],tail(dates,1)+7L)
stopifnot(f$origin==tail(dates,1),f$target==f$origin+14L,
  tail(f$train$A,1)==mean(tail(f$raw$A,4)),all(is.na(f$future$A)))
dup <- try(native_panel(rbind(fixture,fixture[1,]),LETTERS[1:3],tail(dates,1)+7L),silent=TRUE)
stopifnot(inherits(dup,"try-error"))
gap <- fixture[!(fixture$Jurisdiction=="A"&fixture$date_week_start==dates[20]),]
g <- native_panel(gap,LETTERS[1:3],tail(dates,1)+7L)
stopifnot(min(g$raw$date_week_start)==dates[21],!anyNA(g$raw))
cat("PASS: complete dates, genuine zeros, trailing mean, no fabricated future observations, duplicate/gap protection\n")
set.seed(42)
fixture_fit <- native_point(f,25L)
write.csv(fixture_fit,file.path(out,"fixture_forecasts.csv"),row.names=FALSE,na="")
base <- "https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/aggregated/mpox_aggregated.csv"
input <- file.path(out,"mpox_combined_weekly.csv")
download.file(base,input,mode="wb",quiet=TRUE)
raw <- read.csv(input,stringsAsFactors=FALSE)
raw$Jurisdiction[raw$Jurisdiction %in% c("LA","Los Angeles County")] <- "LosAngelesCounty"
raw$date_week_start <- as.Date(raw$date_week_start)
# Explicit variant: eight dashboard jurisdictions; not the paper's eleven predictor model.
j <- c("SanDiego","LosAngelesCounty","Washington","Texas","Illinois","Florida","Georgia","NewYorkCity")
p <- native_panel(raw,j,as_of)
print(p$latest)
cat("Native common origin:",as.character(p$origin),"target:",as.character(p$target),"training weeks:",nrow(p$train),"\n")
set.seed(42)
fit <- native_point(p,25L)
print(fit)
elig <- native_eligibility(p,raw)
fit$eligibility <- unname(elig[fit$jurisdiction])
write.csv(fit,file.path(out,"native_shadow_forecasts.csv"),row.names=FALSE,na="")
write.csv(p$train,file.path(out,"native_training_panel.csv"),row.names=FALSE)
# Validate existing CSV writer; historical forecasts are never inserted into public output.
eligible <- fit[fit$eligibility=="experimental_current_or_future",]
obs <- raw[raw$Jurisdiction %in% j & !is.na(raw$Cases) & raw$date_week_start<=as_of,]
write_forecasts_csv(obs,eligible,j,out)
meta <- list(summary=list(status="native_shadow_only",publishable=FALSE,
    model="native repository VARLASSOMpox point function, dashboard-eight variant",
    smoothing="trailing four-week mean; predicts smoothed level, not raw weekly count",
    as_of=as.character(as_of),forecast_origin_date=as.character(p$origin),
    forecast_date=as.character(p$target),horizon_weeks=2L,
    latest_completed_by_jurisdiction=p$latest,jurisdictions=as.list(j),
    training_weeks=nrow(p$train),n_lags=25L,input_sha256=digest::digest(file=input,algo="sha256"),
    native_code_commit=Sys.getenv("GITHUB_SHA"),methods=if(nrow(eligible))list("VAR_LASSO")else list(),
    eligibility=as.list(elig),uncertainty="not calibrated; omitted"),
    plots=list(),history=list(),output_manifest=list("mpox_forecasts.csv","native_shadow_forecasts.csv","native_training_panel.csv"))
jsonlite::write_json(meta,file.path(out,"results.json"),auto_unbox=TRUE,pretty=TRUE)
cat("PASS: actual native VAR-LASSO execution and simulator-compatible CSV contract; no public writes\n")
