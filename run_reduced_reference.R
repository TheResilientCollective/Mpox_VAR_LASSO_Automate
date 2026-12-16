# Operational entry point for the approved ten-series reference model.
# Input is a reconciled panel; never silently select a different model or impute.
source("reference_pipeline.R")
args<-commandArgs(trailingOnly=TRUE)
if(length(args)!=3L)stop("Usage: Rscript run_reduced_reference.R candidate.csv as_of output_dir")
input<-args[1];asof<-args[2];out<-args[3]
if(dir.exists(out) && length(list.files(out,all.files=TRUE,no..=TRUE))) stop("Output directory must be empty; never reuse previous forecast artifacts")
dir.create(out,recursive=TRUE,showWarnings=FALSE)
input_hash<-digest::digest(file=input,algo="sha256")
d<-read.csv(input,stringsAsFactors=FALSE)
stopifnot(setequal(unique(d$Jurisdiction),REDUCED_PREDICTORS))
if(!"source_status" %in% names(d))stop("Source reconciliation status required")
bad<-d[d$source_status=="unconfirmed_source_blank" | is.na(d$Cases),,drop=FALSE]
if(nrow(bad)){
  jsonlite::write_json(list(summary=list(status="withheld",publishable=FALSE,
    model_revision=REFERENCE_SHA,predictors=as.list(REDUCED_PREDICTORS),
    input_sha256=digest::digest(file=input,algo="sha256"),as_of=asof,
    reason="Unconfirmed source counts",missing_weeks=nrow(bad))),
    file.path(out,"results.json"),auto_unbox=TRUE,pretty=TRUE)
  cat("WITHHELD: ",nrow(bad)," unconfirmed counts; no fit or prediction emitted.\n",sep="")
} else {
  prepared<-tryCatch(prepare_reference(d,asof,start_date="2024-12-29",cohort=REDUCED_PREDICTORS),error=function(e)e)
  if(inherits(prepared,"error")){
    jsonlite::write_json(list(summary=list(status="withheld",publishable=FALSE,
      model_revision=REFERENCE_SHA,predictors=as.list(REDUCED_PREDICTORS),
      input_sha256=digest::digest(file=input,algo="sha256"),as_of=asof,
      reason=conditionMessage(prepared))),file.path(out,"results.json"),auto_unbox=TRUE,pretty=TRUE)
    cat("WITHHELD: ",conditionMessage(prepared),"\n",sep="")
  }else{
    result<-run_reference(prepared)
    if(!identical(input_hash,digest::digest(file=input,algo="sha256")))stop("Input changed during simulation")
    write_reference(prepared,result,input,out,source_release_id=input_hash)
    cat("Reduced native reference executed; output remains staging_unvalidated.\n")
  }
}
