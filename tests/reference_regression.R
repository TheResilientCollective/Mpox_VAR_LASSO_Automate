source("reference_pipeline.R")
expect_error <- function(expr, pattern) {
  err <- tryCatch({force(expr); NULL}, error=function(e)e)
  if (is.null(err) || !grepl(pattern, conditionMessage(err), fixed=TRUE))
    stop("Expected error: ",pattern,"; got ", if(is.null(err)) "none" else conditionMessage(err))
}
# Synthetic data only, deliberately unequal ends and shuffled row order.
set.seed(2026)
dates <- seq(as.Date("2023-01-08"),as.Date("2026-12-06"),by="7 days")
d <- do.call(rbind,lapply(seq_along(PREDICTORS), function(j) {
  data.frame(Jurisdiction=PREDICTORS[j],date_week_start=format(dates),
    Cases=rpois(length(dates),lambda=3+j/3+2*(sin(seq_along(dates)/7)+1)))
}))
d$Jurisdiction[d$Jurisdiction=="LA"] <- "LosAngelesCounty"
last <- d$Jurisdiction=="SanDiego" & d$date_week_start=="2026-12-06"
d$Cases[last] <- 7L
d <- d[sample(nrow(d)),]
p <- prepare_reference(d,"2026-12-14")
stopifnot(p$origin==as.Date("2026-12-06"),p$target==as.Date("2026-12-20"),
    tail(p$train$SanDiego,1)==7, all(diff(as.integer(p$train$date_week_start))==7L),
    all(is.na(p$future[,PREDICTORS])), identical(names(p$train)[-(1:2)],PREDICTORS))
extra <- d[d$Jurisdiction=="SanDiego",]; extra$Jurisdiction <- "Texas"
stopifnot(identical(p$train,prepare_reference(rbind(d,extra),"2026-12-14")$train))
expect_error(prepare_reference(rbind(d[d$Jurisdiction!="Philadelphia",],extra),"2026-12-14"),"Missing required predictor")
p_sorted <- prepare_reference(d[order(d$date_week_start),],"2026-12-14")
stopifnot(identical(p$train,p_sorted$train))
# A reported zero is valid, unlike an absent value.
z <- d
z$Cases[z$Jurisdiction=="SanDiego" & z$date_week_start=="2026-12-06"] <- 0
stopifnot(tail(prepare_reference(z,"2026-12-14")$train$SanDiego,1)==0)
expect_error(prepare_reference(d[d$Jurisdiction!="Philadelphia",],"2026-12-14"),"Missing required predictor")
expect_error(prepare_reference(rbind(d,d[1,]),"2026-12-14"),"Duplicate jurisdiction-week")
g <- d; g$Cases[g$Jurisdiction=="Illinois" & g$date_week_start=="2025-01-05"] <- NA
expect_error(prepare_reference(g,"2026-12-14"),"Missing required training week")
g <- d[!(d$Jurisdiction=="LosAngelesCounty" & d$date_week_start>"2026-08-16"),]
expect_error(prepare_reference(g,"2026-12-14"),"Common origin stale")
g <- d; g$date_week_start[1] <- "2025-01-06"
expect_error(prepare_reference(g,"2026-12-14"),"Input dates must be Sundays")
g <- d; g$Cases <- as.character(g$Cases); g$Cases[1] <- "withheld"
expect_error(prepare_reference(g,"2026-12-14"),"Unparseable case count")
g <- d; g$Cases[1] <- -1
expect_error(prepare_reference(g,"2026-12-14"),"Cases must be nonnegative")
g <- d[d$date_week_start<="2026-11-29" | d$Jurisdiction=="SanDiego",]
g <- rbind(g,data.frame(Jurisdiction="SanDiego",date_week_start="2026-12-13",Cases=5))
expect_error(prepare_reference(g,"2026-12-14"),"No prospective two-week target")
# Asynchronous reports: a one-week lag does not create an artificial zero.
g <- d[!(d$Jurisdiction=="Illinois" & d$date_week_start=="2026-12-06"),]
q <- prepare_reference(g,"2026-12-14")
stopifnot(q$origin==as.Date("2026-11-29"),q$target==as.Date("2026-12-13"),
          all(is.finite(q$train$Illinois)))
tampered <- p; names(tampered$train)[names(tampered$train)=="Philadelphia"] <- "Texas"
expect_error(run_reference(tampered),"Scientific predictor contract mismatch")
tampered <- p; tampered$future$SanDiego[1] <- 0
expect_error(run_reference(tampered),"Invalid prospective training/future contract")
cat("Calendar, missingness and fixed predictor regression checks passed\n")
if ("--full" %in% commandArgs(trailingOnly=TRUE)) {
  res <- run_reference(p)
  stopifnot(nrow(res$forecasts)==5L, all(res$forecasts$method==METHODS),
     all(is.finite(res$forecasts$predicted)), res$forecasts$predicted[5]==7,
     all(is.na(res$forecasts$lower_ci)), all(is.na(res$forecasts$upper_ci)))
  # Repeat after shuffling the input: same model, same data, same forecast.
  res2 <- run_reference(p_sorted)
  stopifnot(isTRUE(all.equal(res$forecasts,res2$forecasts,tolerance=1e-8)))
  tmp <- tempfile(); dir.create(tmp); f <- file.path(tmp,"input.csv")
  write.csv(d,f,row.names=FALSE)
  write_reference(p,res,f,tmp)
  csv <- read.csv(file.path(tmp,"mpox_forecasts.csv"))
  meta <- jsonlite::read_json(file.path(tmp,"results.json"))
  stopifnot(sum(csv$type=="forecast")==5L, !meta$summary$publishable,
    meta$summary$model_revision==REFERENCE_SHA,
    all(csv$epiweek_start[csv$type=="forecast"]=="2026-12-20"))
  stopifnot(meta$summary$source_release_id=="synthetic_test")
  # Fail closed before any model execution if an input checksum is wrong.
  file.copy(f,file.path(tmp,"mpox_combined_weekly.csv"))
  params <- file.path(tmp,"runtime_params.json")
  jsonlite::write_json(list(as_of="2026-12-14",input_semantics="raw_weekly_counts",
    source_release_id="synthetic_test",input_sha256=paste(rep("0",64),collapse="")),
    params,auto_unbox=TRUE)
  Sys.setenv(SIMULATOR_INPUT_DIR=tmp,SIMULATOR_OUTPUT_DIR=tmp,
             SIMULATOR_RUNTIME_PARAMS_FILE=params)
  failed <- suppressWarnings(system2(file.path(R.home("bin"),"Rscript"),
    c("--vanilla","main_reference.R"),stdout=TRUE,stderr=TRUE))
  stopifnot(!is.null(attr(failed,"status")),any(grepl("Snapshot checksum mismatch",failed)))
  Sys.unsetenv(c("SIMULATOR_INPUT_DIR","SIMULATOR_OUTPUT_DIR","SIMULATOR_RUNTIME_PARAMS_FILE"))
  print(res$forecasts)
  cat("Pinned research model and output contract smoke passed\n")
}
