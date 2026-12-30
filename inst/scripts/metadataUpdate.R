## Combine and check the metadata.csv files from a pipeline run
##
## Usage: Rscript metadataUpdate.R <version>
##   version  version folder of the data products, e.g., "2.1.0"

args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 1L)
    stop("Usage: Rscript metadataUpdate.R <version>")

## Data paths are relative to the repository folder
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
setwd(file.path(dirname(normalizePath(script)), "..", ".."))

folder <- file.path("data", "bits", paste0("v", args[[1L]]))
if (!dir.exists(folder))
    stop("No data products in ", folder)

cancers <- list.dirs(folder, full.names = FALSE, recursive = FALSE)
metas <- file.path(folder, cancers, "metadata.csv")
hasMeta <- file.exists(metas)

## Expected for builds without experiments, e.g., only 'colData'
if (!all(hasMeta))
    message("No metadata.csv for: ", paste(cancers[!hasMeta], collapse = ", "))

info <- do.call(rbind, lapply(metas[hasMeta], read.csv))
print(info)

empty <- info[["nrow"]] == 0L | info[["ncol"]] == 0L
if (any(empty))
    stop("Assays without data: ", paste(info[["assay"]][empty], collapse = ", "))
