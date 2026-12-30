## Build MultiAssayExperiment data for all cancers, in order
##
## Usage: Rscript runPipeline.R <version> [cancerCode]
##   version     version folder for the data products, e.g., "2.1.1"
##   cancerCode  optional; start from this cancer code, e.g., after a failure
##
## The merged clinical data must already exist, see
## vignettes/MultiAssayPipeline.Rmd. Data are saved but not uploaded.

args <- commandArgs(trailingOnly = TRUE)
if (!length(args) || length(args) > 2L)
    stop("Usage: Rscript runPipeline.R <version> [cancerCode]")
version <- args[[1L]]

## Data paths are relative to the repository folder
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
setwd(file.path(dirname(normalizePath(script)), ".."))
message("Using: ", getwd())

library(BiocParallel)
devtools::load_all(".")

cancerCodes <- getDiseaseCodes()

if (length(args) == 2L) {
    start <- match(args[[2L]], cancerCodes)
    if (is.na(start))
        stop("Unknown cancer code: ", args[[2L]])
    cancerCodes <- cancerCodes[start:length(cancerCodes)]
}

## Check before downloading any assay data
dirs <- dataDirectories()
clinical <- file.path(
    dirs[["mergedClinical"]], paste0("20160128-", cancerCodes, "_reduced.csv")
)
if (!all(file.exists(clinical)))
    stop(
        "Missing merged clinical data for: ",
        paste(cancerCodes[!file.exists(clinical)], collapse = ", "),
        "\nRun the clinical steps in vignettes/MultiAssayPipeline.Rmd first"
    )

## The merge steps keep existing files unless 'force = TRUE'
enhanced <- file.path(
    dirs[["enhancedClinical"]], paste0("20160128-", cancerCodes, ".csv")
)
current <- file.exists(enhanced) & file.mtime(clinical) >= file.mtime(enhanced)
if (!all(current))
    stop(
        "Merged clinical data are older than the downloaded data for: ",
        paste(cancerCodes[!current], collapse = ", "),
        "\nRun mergeSubtypeCuration() and cleanMerged() with 'force = TRUE'"
    )

invisible(bplapply(cancerCodes, function(cancer) {
    buildMultiAssayExperiment(TCGAcode = cancer, version = version)
    ## the data are saved to disk; avoid returning them from the workers
    NULL
}))
