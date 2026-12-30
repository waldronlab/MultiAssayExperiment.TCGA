## Check how assays with more than one platform file are combined
##
## Usage: Rscript checkMultipleMerges.R <cancerCode> [cancerCode ...]
##
## Reads the serialized data in 'data/raw/<cancerCode>' (see saveRTCGAdata) and
## prints, for each data type with multiple files, the input files and the
## elements obtained from RTCGAToolbox::biocExtract. Files from the same
## platform are merged when their rows match and their samples do not overlap;
## otherwise, they are returned separately. Methylation is skipped due to size.

codes <- commandArgs(trailingOnly = TRUE)
if (!length(codes))
    stop("Usage: Rscript checkMultipleMerges.R <cancerCode> [cancerCode ...]")

## Data paths are relative to the repository folder
script <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
setwd(file.path(dirname(normalizePath(script)), "..", ".."))

suppressPackageStartupMessages(library(RTCGAToolbox))

checkMerges <- function(rdsFile) {
    ## e.g., GBM_mRNAArray-20160128.rds
    dataType <- sub("^[^_]+_([^-]+)-.*$", "\\1", basename(rdsFile))
    object <- readRDS(rdsFile)
    pieces <- RTCGAToolbox:::.removeShell(object, dataType)
    if (!is.list(pieces) || is.data.frame(pieces) || length(pieces) < 2L)
        return(FALSE)

    files <- vapply(pieces, function(x) {
        paste(RTCGAToolbox:::.getFilenames(x), collapse = ", ")
    }, character(1L))
    result <- biocExtract(object, dataType)
    if (!is.list(result))
        result <- list(result)

    cat("\n##", basename(rdsFile), "\n")
    cat(length(files), " input files:\n", paste0("  ", files, "\n"), sep = "")
    cat(length(result), "output elements:\n")
    print(data.frame(
        element = if (is.null(names(result))) "" else names(result),
        class = vapply(result, function(x) class(x)[[1L]], character(1L)),
        nrow = vapply(result, nrow, integer(1L)),
        ncol = vapply(result, ncol, integer(1L)),
        row.names = NULL
    ))
    TRUE
}

for (code in codes) {
    rdsFiles <- list.files(
        file.path("data", "raw", code), pattern = "\\.rds$", full.names = TRUE
    )
    if (!length(rdsFiles))
        stop("No serialized data in ", file.path("data", "raw", code))
    rdsFiles <- rdsFiles[!grepl("_Methylation-", rdsFiles, fixed = TRUE)]
    multiple <- vapply(rdsFiles, checkMerges, logical(1L))
    cat(
        "\n", code, ": ", sum(multiple), " of ", length(multiple),
        " data types have multiple files\n", sep = ""
    )
}
