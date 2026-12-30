## Build MultiAssayExperiment data for all cancers, in order
##
## Usage: Rscript runPipeline.R <version> [cancerCode] [options]
##   version        version folder for the data products, e.g., "2.1.1"
##   cancerCode     optional; start from this cancer code
##   --only=A,B     build only these cancer codes, e.g., those that failed
##   --workers=N    number of cancers to build at the same time (default 10);
##                  methylation data need a lot of memory
##
## Cancers that fail do not stop the others. Messages for each cancer are saved
## to data/logs/v<version>/<cancerCode>.log
##
## The merged clinical data must already exist, see
## vignettes/MultiAssayPipeline.Rmd. Data are saved but not uploaded.

args <- commandArgs(trailingOnly = TRUE)
isOption <- startsWith(args, "--")
opts <- args[isOption]
args <- args[!isOption]
isOnly <- startsWith(opts, "--only=")
isWorkers <- startsWith(opts, "--workers=")
if (
    !length(args) || length(args) > 2L || !all(isOnly | isWorkers) ||
    sum(isOnly) > 1L || sum(isWorkers) > 1L ||
    (length(args) == 2L && any(isOnly))
)
    stop(
        "Usage: Rscript runPipeline.R <version> [cancerCode | --only=A,B] ",
        "[--workers=N]"
    )
version <- args[[1L]]
workers <- 10L
if (any(isWorkers)) {
    value <- sub("^--workers=", "", opts[isWorkers])
    if (!grepl("^[1-9][0-9]*$", value))
        stop("'--workers' must be a positive number")
    workers <- as.integer(value)
}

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

if (any(isOnly)) {
    only <- strsplit(sub("^--only=", "", opts[isOnly]), ",")[[1L]]
    unknown <- setdiff(only, cancerCodes)
    if (!length(only) || length(unknown))
        stop("Unknown cancer codes: ", paste(unknown, collapse = ", "))
    cancerCodes <- cancerCodes[cancerCodes %in% only]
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

logDir <- file.path("data", "logs", paste0("v", version))
dir.create(logDir, recursive = TRUE, showWarnings = FALSE)
logs <- file.path(logDir, paste0(cancerCodes, ".log"))
unlink(logs)

## large files can take longer to download than the default of one minute
options(timeout = max(3600, getOption("timeout")))

buildCancer <- function(cancer, version, logDir) {
    con <- file(file.path(logDir, paste0(cancer, ".log")), open = "wt")
    sink(con)
    sink(con, type = "message")
    op <- options(warn = 1)
    on.exit({
        options(op)
        sink(type = "message")
        sink()
        close(con)
    })
    tryCatch({
        buildMultiAssayExperiment(TCGAcode = cancer, version = version)
        message("Finished ", cancer)
    }, error = function(e) {
        message("Error: ", conditionMessage(e))
    })
    ## the data are saved to disk; avoid returning them from the workers
    NULL
}

workers <- min(workers, length(cancerCodes))
message(
    "Building ", length(cancerCodes), " cancers with ", workers,
    " workers; logs in ", logDir
)

## one task per cancer, so that a worker takes the next one when it is done
tryCatch(
    invisible(bplapply(
        cancerCodes, buildCancer, version = version, logDir = logDir,
        BPPARAM = MulticoreParam(
            workers = workers, tasks = length(cancerCodes),
            stop.on.error = FALSE
        )
    )),
    ## BiocParallel stops when a worker is killed, e.g., when out of memory
    error = function(e) {
        message(
            "The run stopped early; a worker may have run out of memory. ",
            "Try fewer --workers.\n", conditionMessage(e)
        )
    }
)

## the last line of the log shows whether a cancer was completed
done <- vapply(seq_along(logs), function(i) {
    file.exists(logs[i]) && identical(
        utils::tail(readLines(logs[i], warn = FALSE), 1L),
        paste("Finished", cancerCodes[[i]])
    )
}, logical(1L))
message("Built ", sum(done), " of ", length(done), " cancers")
if (!all(done))
    stop(
        "Not completed: ", paste(cancerCodes[!done], collapse = ", "),
        "\nSee the logs in ", logDir, " and run again with --only=",
        paste(cancerCodes[!done], collapse = ",")
    )
