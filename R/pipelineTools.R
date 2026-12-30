processClinicalFirehose <-
    function(diseaseCode, runDate = "20160128", force = FALSE)
{
    dirList <- dataDirectories()
    rawClinical <- dirList[["rawClinical"]]
    file.path(rawClinical,
        paste(runDate, diseaseCode, "Clinical.txt", sep = "-"))
    fileName <- file.path(rawClinical, paste0(diseaseCode, ".csv"))
    if (!file.exists(fileName) || force) {
        TCGAclin <- RTCGAToolbox::getFirehoseData(
            diseaseCode, runDate = runDate, clinical = TRUE,
            destdir = dirList[["rawClinical"]]
        )
        TCGAclin <- selectType(TCGAclin, "clinical")
        stdBarcodes <- .stdIDs(rownames(TCGAclin))
        TCGAclin <- cbind(patientID = stdBarcodes, TCGAclin)
        newFile <- file.path(dirList[["basicClinical"]],
            paste(runDate, paste0(diseaseCode, ".csv"), sep = "-"))
        readr::write_csv(TCGAclin, file = newFile)
    } else {
        message(fileName, " already downloaded and processed")
    }
}

## Write enhancedData to enhanced folder
writeClinicalData <-
    function(diseaseCode, runDate = "20160128", force=FALSE, path)
{
    fileName <-
        file.path(path, paste(runDate, paste0(diseaseCode, ".csv"), sep = "-"))
    if (!file.exists(fileName) || force) {
        dataset <- .mergeClinicalData(diseaseCode, runDate = runDate)
        readr::write_csv(dataset, file = fileName)
        message(diseaseCode, " with extra columns created")
    }
    message("\n", fileName, " available")
}

getClinicalData <- function(TCGAcodes, nworkers = multicoreWorkers()) {
    BiocParallel::bplapply(
        TCGAcodes,
        processClinicalFirehose,
        force = TRUE,
        BPPARAM = MulticoreParam(
            workers = nworkers,
            jobname = "getClinicalData"
        )
    )
}

downloadExtraClinical <- function(TCGAcodes) {
    enhancedPath <- dataDirectories()[["enhancedClinical"]]
    for (i in TCGAcodes) {
        writeClinicalData(i, force = TRUE, path = enhancedPath)
    }
}

downloadClinicalDrop <- function(TCGAcodes) {
    BoxClinicalData <-
        .listDropbox("The Cancer Genome Atlas/Clinical/data")
    downloadDropbox(
        BoxClinicalData, TCGAcodes = TCGAcodes, dirList = dataDirectories()
    )
}

downloadSubtypeDrop <- function(TCGAcodes) {
    BoxSubTypes <-
        .listDropbox("The Cancer Genome Atlas/Script/allsubtypes")
    downloadDropbox(
        BoxSubTypes, TCGAcodes = TCGAcodes, dirList = dataDirectories()
    )
}

downloadDropbox <- function(dropBoxPaths, TCGAcodes, dirList) {
    dataType <- deparse(substitute(dropBoxPaths))
    thePath <- switch(dataType,
                    BoxSubTypes = "subtypePath",
                    BoxClinicalData = "basicClinical",
                    BoxClinicalCuration = "clinicalCurationPath")
    fileNames <- gsub("TCGA_Variable_Curation_", "", basename(dropBoxPaths),
                      fixed = TRUE)
    dxCodes <- gsub(".csv|.xlsx", "", fileNames)
    files <- dropBoxPaths[dxCodes %in% TCGAcodes]
    if (!dir.exists(dirList[[thePath]]))
        dir.create(dirList[[thePath]], recursive = TRUE)
    invisible(lapply(files, function(archive) {
        rdrop2::drop_download(
            archive,
            local_path = file.path(dirList[[thePath]], basename(archive)),
            overwrite = TRUE
        )
    }))
}

## Merged clinical files depend on the subtype curation and the code, so each
## version of the data has its own folder
.mergedFile <- function(cancer, version, runDate, suffix) {
    if (missing(version) || !S4Vectors::isSingleString(version))
        stop("Provide the 'version' of the data, e.g., \"2.2.0\"")
    file.path(
        dataDirectories()[["mergedClinical"]], paste0("v", version),
        paste0(runDate, "-", cancer, suffix)
    )
}

## Checksums of the files used to create the merged clinical data
.mergeSources <- function(cancer, runDate) {
    dirList <- dataDirectories()
    files <- c(
        file.path(
            dirList[["enhancedClinical"]], paste0(runDate, "-", cancer, ".csv")
        ),
        file.path(dirList[["subtypePath"]], paste0(cancer, ".csv")),
        file.path(dirList[["curatedMaps"]], paste0(cancer, "_subtypeMap.csv"))
    )
    files <- files[file.exists(files)]
    data.frame(file = basename(files), md5 = unname(tools::md5sum(files)))
}

## Status of the merged clinical data: "current", "missing", or "outdated" when
## the source files have changed since the merge
.mergedStatus <- function(cancer, version, runDate = "20160128") {
    files <- .mergedFile(
        cancer, version, runDate,
        c("_reduced.csv", "_dropped.rds", "_merged.csv", "_sources.csv")
    )
    if (!all(file.exists(files)))
        return("missing")
    sources <- utils::read.csv(files[4L], colClasses = "character")
    same <- identical(sources, .mergeSources(cancer, runDate))
    if (same && file.mtime(files[1L]) >= file.mtime(files[3L]))
        "current"
    else
        "outdated"
}

writeMergedClinical <-
    function(diseaseCode, version, runDate = "20160128", force = FALSE)
{
    fileName <- .mergedFile(diseaseCode, version, runDate, "_merged.csv")
    if (!file.exists(fileName) || force) {
        dir.create(dirname(fileName), recursive = TRUE, showWarnings = FALSE)
        sources <- .mergeSources(diseaseCode, runDate)
        mergedData <- .mergeSubtypeClinical(diseaseCode, runDate = runDate)
        readr::write_csv(x = mergedData, file = fileName)
        utils::write.csv(
            sources,
            .mergedFile(diseaseCode, version, runDate, "_sources.csv"),
            row.names = FALSE
        )
        message(diseaseCode, " curation merged to clinical data!\n",
        "See: ", fileName)
    }
}

cleanMerged <-
    function(
        TCGAcodes, version, runDate = "20160128", force = FALSE,
        nworkers = multicoreWorkers()
    )
{
    BiocParallel::bplapply(TCGAcodes, FUN = function(diseaseCode) {
        fileName <- .mergedFile(diseaseCode, version, runDate, "_reduced.csv")
        if (!file.exists(fileName) || force) {
            fullClinical <- readr::read_csv(
                .mergedFile(diseaseCode, version, runDate, "_merged.csv")
            )
            NACols <- .findNAColumns(fullClinical)
            saveRDS(
                names(fullClinical)[NACols],
                file = .mergedFile(
                    diseaseCode, version, runDate, "_dropped.rds"
                )
            )
            readr::write_csv(fullClinical[, !NACols], file = fileName)
            message(diseaseCode, " saved at ", fileName)
        } else {
            message(diseaseCode, "_reduced.csv already available!")
        }
    },
    BPPARAM = MulticoreParam(workers = nworkers, jobname = "cleanMerged"))
}

### Merging subtype files with clinical data
mergeSubtypeCuration <- function(TCGAcodes, version, ...) {
    BiocParallel::bplapply(
        TCGAcodes, writeMergedClinical, version = version, ...
    )
}
