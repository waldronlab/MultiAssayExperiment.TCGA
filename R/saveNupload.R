.saveMethylHDF5 <- function(objName, foldername) {
    stopifnot(length(foldername) == 1L)
    methylexts <- c("_assays.h5", "_se.rds")
    HDF5Array::saveHDF5SummarizedExperiment(
        x = get(objName, parent.frame()),
        dir = foldername,
        prefix = paste0(objName, "_"), replace = TRUE
    )
    file.path(foldername, paste0(objName, methylexts))
}


#' A function to save serialized objects and upload them to Zenodo
#'
#' Data are saved in the version and cancer folders within `directory`. With
#' `upload = TRUE`, the files in the cancer folder that differ from the published
#' version are then uploaded to a draft Zenodo record; see `comparePublished` and
#' `uploadZenodo`.
#'
#' @inheritParams updateInfo
#' @inheritParams uploadZenodo
#'
#' @param directory The file location for saving serialized data pieces
#'
#' @param upload `logical(1)` Whether to upload the data to a draft Zenodo record
#'   (default FALSE)
#'
#' @param fileExt `character(1)` The file extension for saved data (excludes
#'   'Methylation' datasets which are handled separately)
#'
#' @return Called for its side effects: saving and optionally uploading data
#'
#' @export
saveNupload <-
    function(
        dataList, cancer, directory, version, upload = FALSE,
        fileExt = ".rda", sandbox = FALSE
    )
{
    if (missing(version))
        stop("Provide a valid version folder for current run")

    if (upload)
        .getZenodoToken(sandbox)

    cancerSubdir <- file.path(directory, paste0("v", version), cancer)

    if (!dir.exists(cancerSubdir))
        dir.create(cancerSubdir, recursive = TRUE)

    dataNames <- names(dataList)
    stopifnot(!is.null(dataNames))

    for (objname in dataNames) {
        assign(x = objname, value = dataList[[objname]])
        if (grepl("Methyl", objname, ignore.case = TRUE)) {
            mfolder <- file.path(cancerSubdir, objname)
            .saveMethylHDF5(objname, mfolder)
        } else {
            fnames <- file.path(cancerSubdir, paste0(objname, fileExt))
            save(list = objname, file = fnames, compress = "bzip2")
        }
    }

    if (upload) {
        comparePublished(
            cancer = cancer, directory = directory, version = version
        )
        uploadZenodo(
            cancer = cancer, directory = directory, version = version,
            sandbox = sandbox
        )
    }
    invisible(NULL)
}
