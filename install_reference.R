# Run at image-build time. Fetch the immutable public commit using git, not the
# GitHub contents API (which failed in CI with the bundled remotes PAT).
options(repos=c(CRAN="https://cloud.r-project.org"))
pkgs <- c("remotes","jsonlite","digest","dplyr","tidyr","tibble","forecast",
          "BigVAR","mpath","reshape2","patchwork","ggplot2","readxl")
missing <- setdiff(pkgs, rownames(installed.packages()))
if (length(missing)) install.packages(missing)
stopifnot(all(pkgs %in% rownames(installed.packages())))
args <- commandArgs(trailingOnly=FALSE)
script <- sub("^--file=","",grep("^--file=",args,value=TRUE))
code_dir <- if(length(script)==1L) dirname(normalizePath(script)) else getwd()
source(file.path(code_dir,"forecast_utils.R"))
dest <- tempfile("mpox-reference-")
dir.create(dest)
run_git <- function(args) {
  out <- suppressWarnings(system2("git", c("-C",shQuote(dest),args),stdout=TRUE,stderr=TRUE))
  if (!is.null(attr(out,"status"))) stop("Pinned git checkout failed: ",paste(out,collapse="\n"))
  out
}
run_git("init")
run_git(c("fetch","--depth=1","https://github.com/hanmacrad2/MpoxTimeSeriesForecastingSD.git",REFERENCE_SHA))
sha <- tail(run_git(c("rev-parse","FETCH_HEAD")),1)
stopifnot(identical(sha,REFERENCE_SHA))
run_git(c("checkout","--detach","FETCH_HEAD"))
pkg <- file.path(dest,"MpoxTimeSeriesForecastingSD")
# Metadata only; never change the research model functions.
dir.create(file.path(pkg,"inst"),showWarnings=FALSE)
writeLines(sha,file.path(pkg,"inst","reference-commit.txt"))
remotes::install_local(pkg,upgrade="never",dependencies=FALSE,force=TRUE)
load_reference()
unlink(dest,recursive=TRUE)
