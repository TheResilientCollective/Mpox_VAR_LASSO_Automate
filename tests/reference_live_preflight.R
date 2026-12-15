# Read-only; current data are not assumed equivalent to the original research vintage.
source("reference_pipeline.R")
out <- file("reference-preflight.txt","wt")
sink(out,split=TRUE)
tryCatch({
  as_of <- format(Sys.time(),"%Y-%m-%d",tz="America/Los_Angeles")
  f <- tempfile(fileext=".csv")
  download.file("https://oss.resilientservice.mooo.com/resilentpublic/latest/pathogens/mpox/aggregated/mpox_aggregated.csv",f,mode="wb",quiet=TRUE)
  d <- read.csv(f,stringsAsFactors=FALSE)
  d$Jurisdiction[d$Jurisdiction %in% c("LosAngelesCounty","Los Angeles County")] <- "LA"
  d$date_week_start <- parse_date(d$date_week_start,"source date")
  issue <- as.Date(as_of)-as.POSIXlt(as.Date(as_of))$wday
  cat("As of:",as_of,"\nReference:",REFERENCE_SHA,"\n")
  cat("Fixed predictors:",paste(PREDICTORS,collapse=", "), "\n")
  for(j in PREDICTORS) {
    x <- d[d$Jurisdiction==j & !is.na(d$Cases) & d$date_week_start<issue,]
    if(!nrow(x)){cat(j,": MISSING\n",sep="");next}
    dates <- sort(unique(x$date_week_start))
    cat(j,": ",length(dates)," weeks; ",format(min(dates))," through ",format(max(dates)),
       "; internal gaps ",as.integer(max(dates)-min(dates))/7+1-length(dates),
       "; duplicates ",nrow(x)-length(dates),"\n",sep="")
  }
  gate <- tryCatch({prepare_reference(d,as_of);NULL},error=function(e)conditionMessage(e))
  if(is.null(gate))cat("Calendar contract passed; source definition still requires verification. No public output.\n")
  else cat("REFERENCE WITHHELD:",gate,"\n")
  cat("No substituted predictors; no changed lags; no public output.\n")
},finally={sink();close(out)})
