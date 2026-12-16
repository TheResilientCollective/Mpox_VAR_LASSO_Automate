# Contract and numerical regression for the clean main upgrade.
source("file_utils.R")
source("forecast_utils.R")
source("output_utils.R")
load_reference()
m<-jsonlite::read_json("locked-operational-data/manifest.json",simplifyVector=TRUE)
input<-"locked-operational-data/panel.csv"
stopifnot(identical(digest::digest(file=input,algo="sha256"),m$panel_sha256))
d<-read.csv(input,stringsAsFactors=FALSE)
d$date_week_start<-as.Date(d$date_week_start)
# Archived same-vintage diagnostic, not an as-issued forecast.
p<-apply_data_defaults(list(model_jurisdictions=c(m$cohort,"Philadelphia"),
  portal_jurisdictions=c(m$cohort,"Philadelphia")),d)
stopifnot(identical(p$model_jurisdictions,m$cohort),identical(p$portal_jurisdictions,m$cohort))
f<-prepare_forecast_data(d,1L,"2026-11-30",p$model_jurisdictions,p$portal_jurisdictions)
stopifnot(f$last_data_date==as.Date("2026-11-22"),f$forecast_date==as.Date("2026-12-06"),f$target_relation=="future_week",!nzchar(f$reason))
v<-run_all_forecasts(f,1L,25L)
var<-v[v$method=="VAR_LASSO",]
stopifnot(nrow(var)==10L,abs(var$predicted[var$jurisdiction=="SanDiego"]-12.7163981)<1e-6,
  abs(var$predicted[var$jurisdiction=="LA"]-12.4924732)<1e-6,
  abs(var$predicted[var$jurisdiction=="NewYorkCity"]-1.2993752)<1e-6)
print(var)
# All existing portal locations are accepted by configuration, including three not in research cohort.
areas<-c("SanDiego","LosAngelesCounty","Washington","Texas","Illinois","Florida","Georgia","NewYorkCity")
dates<-seq(as.Date("2025-01-05"),by="week",length.out=101L)
fixture<-do.call(rbind,lapply(seq_along(areas),function(j)data.frame(Jurisdiction=areas[j],
  date_week_start=dates,Cases=as.integer((seq_along(dates)*j+seq_along(dates)^2)%%(9+j)))))
p<-apply_data_defaults(list(model_jurisdictions=c(areas,"Philadelphia"),portal_jurisdictions=c(areas,"Philadelphia")),fixture)
f<-prepare_forecast_data(fixture,1L,"2026-12-15",p$model_jurisdictions,p$portal_jurisdictions)
# Last fixture week is Dec 6; target Dec 20.
stopifnot(f$last_data_date==as.Date("2026-12-06"),f$forecast_date==as.Date("2026-12-20"),!nzchar(f$reason))
v<-run_all_forecasts(f,1L,25L)
stopifnot(setequal(v$jurisdiction[v$method=="VAR_LASSO"],areas))
print(v[v$method=="VAR_LASSO",])
dir.create("clean-main-evidence",showWarnings=FALSE)
f$input_sha256<-digest::digest(fixture,algo="sha256")
f$input_semantics<-"synthetic_fixture"
f$source_release_id<-"fixture"
write_outputs(f$data_long,v,f,areas,"clean-main-evidence")
s<-jsonlite::read_json("clean-main-evidence/results.json",simplifyVector=TRUE)$summary
stopifnot(identical(s$publishable,FALSE),identical(s$predictors,areas),
  identical(s$forecast_csv_sha256,digest::digest(file="clean-main-evidence/mpox_forecasts.csv",algo="sha256")))
# Real reconciled LA missing counts must withhold, not become zeros.
cpath<-list.files("certified",pattern="source_reconciled_candidate.csv",recursive=TRUE,full.names=TRUE)
stopifnot(length(cpath)==1L)
c<-read.csv(cpath,stringsAsFactors=FALSE);c$date_week_start<-as.Date(c$date_week_start)
f<-prepare_forecast_data(c,1L,"2026-12-15",m$cohort,m$cohort)
stopifnot(f$missing_count==12L,nzchar(f$reason),f$target_relation=="past")
# Exercise the actual main entry point on the reconciled data, not just helpers.
indir<-tempfile("main-input-");outdir<-tempfile("main-output-")
dir.create(indir);dir.create(outdir)
file.copy(cpath,file.path(indir,"mpox_combined_weekly.csv"))
jsonlite::write_json(list(as_of="2026-12-15",model_jurisdictions=c(m$cohort,"Philadelphia"),
  portal_jurisdictions=m$cohort,allow_ar_fallback=FALSE),file.path(indir,"runtime_params.json"),auto_unbox=TRUE)
rc<-system2("Rscript",c("--vanilla","main.R"),env=c(
  paste0("SIMULATOR_INPUT_DIR=",indir),paste0("SIMULATOR_OUTPUT_DIR=",outdir),
  paste0("SIMULATOR_RUNTIME_PARAMS_FILE=",file.path(indir,"runtime_params.json"))))
stopifnot(rc==0L)
s<-jsonlite::read_json(file.path(outdir,"results.json"),simplifyVector=TRUE)$summary
stopifnot(s$status=="withheld",!s$publishable,s$target_relation_to_issue=="past")
csv<-read.csv(file.path(outdir,"mpox_forecasts.csv"))
stopifnot(all(csv$type=="observation"),!any(csv$jurisdiction=="Philadelphia"))
cat("PASS: native numeric parity, eight-region configured execution, output compatibility and real missing-data withholding through main.R.\n")

# Exercise the operational source product (not raw CDC reporting counts) using
# the existing eight visible portal jurisdictions. This is a compatibility
# run, not an assertion that deployed ResilientSims configuration 49 is identical.
source_path<-"corrected-la-evidence/corrected_aggregate.csv"
evidence<-jsonlite::read_json("corrected-la-evidence/evidence.json",simplifyVector=TRUE)
stopifnot(identical(digest::digest(file=source_path,algo="sha256"),evidence$corrected_aggregate_sha256))
actual<-read.csv(source_path,stringsAsFactors=FALSE)
actual$date_week_start<-as.Date(actual$date_week_start)
areas<-c("SanDiego","LosAngelesCounty","Washington","Texas","Illinois","Florida","Georgia","NewYorkCity")
stopifnot(all(areas%in%actual$Jurisdiction))
actual<-actual[actual$Jurisdiction%in%areas,]
f<-prepare_forecast_data(actual,1L,"2026-12-16",areas,areas)
print(list(as_of=as.character(f$as_of),origin=as.character(f$last_data_date),
  target=as.character(f$forecast_date),reason=f$reason,missing=f$missing_count,
  latest=as.list(setNames(format(as.Date(f$latest,origin="1970-01-01")),names(f$latest)))))
# Actual source was archived Dec 15; the output must not masquerade as a live forecast.
stopifnot(f$target_relation=="past",f$last_data_date==as.Date("2026-11-22"),
  f$forecast_date==as.Date("2026-12-06"))
# Numerical replay of the historical target with a truncated training input.
# Current-snapshot data, not vintage/as-issued validation.
past<-actual[actual$date_week_start<=f$last_data_date,]
f<-prepare_forecast_data(past,1L,"2026-11-30",areas,areas)
stopifnot(f$missing_count==0L,!nzchar(f$reason))
v<-run_all_forecasts(f,1L,25L)
stopifnot(setequal(v$jurisdiction[v$method=="VAR_LASSO"],areas))
print(v[v$method=="VAR_LASSO",])
v$classification<-"historical_replay_corrected_operational_aggregate"
v$publishable<-FALSE
write.csv(v,"clean-main-evidence/corrected_eight_region_diagnostic.csv",row.names=FALSE)
cat("PASS: actual eight-region corrected aggregate runs natively; latest common target remains past.\n")

# Real current snapshot with explicit independent fallback. Do not change the
# jointly trained VAR, fill missing weeks or publish a retrospective estimate.
f<-prepare_forecast_data(actual,1L,"2026-12-16",areas,areas)
v<-run_operational_forecasts(f)
stopifnot(all(v$method=="AR_LASSO"),!"LosAngelesCounty"%in%v$jurisdiction,
  setequal(v$jurisdiction,setdiff(areas,"LosAngelesCounty")),
  v$date_week_start[v$jurisdiction=="SanDiego"]==as.Date("2026-12-20"),
  all(v$date_week_start[v$jurisdiction!="SanDiego"]==as.Date("2026-12-13")))
print(v)
write.csv(v,"clean-main-evidence/independent_current_candidate.csv",row.names=FALSE)
indir<-tempfile("current-input-");outdir<-file.path("clean-main-evidence","current-candidate")
dir.create(indir);dir.create(outdir)
write.csv(actual,file.path(indir,"mpox_combined_weekly.csv"),row.names=FALSE)
jsonlite::write_json(list(as_of="2026-12-16",model_jurisdictions=areas,portal_jurisdictions=areas,
  allow_ar_fallback=TRUE),file.path(indir,"runtime_params.json"),auto_unbox=TRUE)
rc<-system2("Rscript",c("--vanilla","main.R"),env=c(
  paste0("SIMULATOR_INPUT_DIR=",indir),paste0("SIMULATOR_OUTPUT_DIR=",outdir),
  paste0("SIMULATOR_RUNTIME_PARAMS_FILE=",file.path(indir,"runtime_params.json"))))
stopifnot(rc==0L)
s<-jsonlite::read_json(file.path(outdir,"results.json"),simplifyVector=TRUE)$summary
stopifnot(s$status=="staging_unvalidated",!s$publishable,
  setequal(s$forecast_jurisdictions,setdiff(areas,"LosAngelesCounty")),
  nrow(s$primary_forecasts)==7L,
  all(s$primary_forecasts$method=="AR_LASSO"),
  sum(s$primary_forecasts$classification=="future_week")==1L,
  sum(s$primary_forecasts$classification=="current_week")==6L)
cat("PASS: actual independent native AR forecasts, per-location dates, and explicit current-week classification through main.R.\n")

# Actual production configuration 49 contains only the aggregate CSV, and
# Dagster supplies no model/portal jurisdiction parameters. Preserve defaults
# on the whole archived operational aggregate, not just the eight visible cards.
full<-read.csv(source_path,stringsAsFactors=FALSE)
full$date_week_start<-as.Date(full$date_week_start)
p<-apply_data_defaults(list(),full)
stopifnot(setequal(p$model_jurisdictions,p$portal_jurisdictions),
  !any(grepl("^philadelphia",tolower(p$model_jurisdictions))))
cat("Registered default cohort:",length(p$model_jurisdictions),paste(p$model_jurisdictions,collapse=", "), "\n")
indir<-tempfile("registered-input-");outdir<-file.path("clean-main-evidence","registered-default-candidate")
dir.create(indir);dir.create(outdir)
file.copy(source_path,file.path(indir,"mpox_combined_weekly.csv"))
jsonlite::write_json(list(as_of="2026-12-16"),file.path(indir,"runtime_params.json"),auto_unbox=TRUE)
rc<-system2("Rscript",c("--vanilla","main.R"),env=c(
  paste0("SIMULATOR_INPUT_DIR=",indir),paste0("SIMULATOR_OUTPUT_DIR=",outdir),
  paste0("SIMULATOR_RUNTIME_PARAMS_FILE=",file.path(indir,"runtime_params.json"))))
stopifnot(rc==0L)
s<-jsonlite::read_json(file.path(outdir,"results.json"),simplifyVector=TRUE)$summary
stopifnot(!s$publishable,setequal(s$predictors,p$model_jurisdictions),setequal(s$jurisdictions,p$portal_jurisdictions))
csv<-read.csv(file.path(outdir,"mpox_forecasts.csv"))
stopifnot(setequal(unique(csv$jurisdiction),p$portal_jurisdictions))
print(s$primary_forecasts)
cat("PASS: actual registered-default configuration, all input jurisdictions except Philadelphia.\n")
