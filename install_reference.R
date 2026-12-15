# Run at image-build time, never fetch mutable code during a forecast.
options(repos=c(CRAN="https://cloud.r-project.org"))
pkgs <- c("remotes","jsonlite","digest","dplyr","tidyr","tibble","forecast",
          "BigVAR","mpath","reshape2","patchwork","ggplot2")
missing <- setdiff(pkgs, rownames(installed.packages()))
if (length(missing)) install.packages(missing)
remotes::install_github("hanmacrad2/MpoxTimeSeriesForecastingSD",
  ref="251f78c8a82d52cf5095e8f3c36e9bdf5a1c0cd3",
  subdir="MpoxTimeSeriesForecastingSD", upgrade="never", dependencies=FALSE)
source("reference_pipeline.R")
load_reference()
