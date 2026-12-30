## Digests of the contents of an object, by component. File checksums and
## digests of whole objects also change with the time saved and with the class
## definitions, even when the data are the same.
.contentDigests <- function(object) {
    hash <- function(x) digest::digest(x, algo = "xxhash64")
    hashDF <- function(x) hash(as.list(as.data.frame(x, optional = TRUE)))
    isRagged <- is(object, "RaggedExperiment")
    isSE <- is(object, "SummarizedExperiment")
    res <- c(class = hash(as.character(class(object))))
    if (is(object, "Annotated"))
        res[["metadata"]] <- hash(S4Vectors::metadata(object))
    if (isRagged || isSE) {
        res[["rownames"]] <- hash(rownames(object))
        res[["colnames"]] <- hash(colnames(object))
        res[["colData"]] <- hashDF(SummarizedExperiment::colData(object))
    }
    if (isRagged) {
        grl <- as(object, "GRangesList")
        ranges <- unlist(grl, use.names = FALSE)
        res[["ranges"]] <- hash(c(
            unname(lengths(grl)), hashDF(GenomicRanges::granges(ranges))
        ))
        res[["seqinfo"]] <- hashDF(GenomeInfoDb::seqinfo(ranges))
        res[["assays"]] <- hashDF(S4Vectors::mcols(ranges))
    } else if (isSE) {
        if (is(object, "RangedSummarizedExperiment")) {
            ranges <- SummarizedExperiment::rowRanges(object)
            res[["ranges"]] <- hashDF(
                GenomicRanges::granges(ranges, use.names = FALSE)
            )
            res[["seqinfo"]] <- hashDF(GenomeInfoDb::seqinfo(ranges))
        }
        res[["rowData"]] <- hashDF(SummarizedExperiment::rowData(object))
        assays <- SummarizedExperiment::assays(object, withDimnames = FALSE)
        ## in blocks of columns, as methylation data are large
        cols <- seq_len(ncol(object))
        blocks <- split(cols, ceiling(cols / 50))
        res[["assays"]] <- hash(c(names(assays), unlist(lapply(
            seq_along(assays), function(i) vapply(blocks, function(j) {
                hash(c(as.matrix(assays[[i]][, j, drop = FALSE])))
            }, character(1L), USE.NAMES = FALSE)
        ))))
    } else if (is(object, "DataFrame")) {
        res[["rownames"]] <- hash(rownames(object))
        res[["colnames"]] <- hash(colnames(object))
        res[["values"]] <- hashDF(object)
    } else {
        res[["values"]] <- hash(object)
    }
    res
}

.dataFiles <- function(folder) {
    list.files(
        folder, pattern = "\\.(rda|rds|h5)$", full.names = TRUE,
        recursive = TRUE, ignore.case = TRUE
    )
}

## Methylation objects have two files, '<object>_assays.h5' and '<object>_se.rds'
.objectNames <- function(files) {
    sub("(_assays\\.h5|_se\\.rds|\\.rda)$", "", basename(files))
}

.loadObject <- function(folder, name) {
    if (dir.exists(file.path(folder, name)))
        return(HDF5Array::loadHDF5SummarizedExperiment(
            file.path(folder, name), prefix = paste0(name, "_")
        ))
    env <- new.env(parent = emptyenv())
    load(file.path(folder, paste0(name, ".rda")), envir = env)
    env[[name]]
}

.digestTable <- function(folder, name) {
    digests <- .contentDigests(.loadObject(folder, name))
    data.frame(
        object = name, component = names(digests), digest = unname(digests)
    )
}

## The latest version in 'metadata.csv' lists all published files. A file was
## built in the first version that has the same path.
.publishedFiles <- function(cancer, published) {
    if (!file.exists(published))
        stop("Provide the path to the 'metadata.csv' of curatedTCGAData")
    meta <- utils::read.csv(published, colClasses = "character")
    meta <- meta[startsWith(meta[["ResourceName"]], paste0(cancer, "_")), ]
    versions <- package_version(meta[["SourceVersion"]])
    meta <- meta[order(versions), ]
    first <- meta[["SourceVersion"]][
        match(meta[["RDataPath"]], meta[["RDataPath"]])
    ]
    if (is.null(meta[["Location_Prefix"]]))
        meta[["Location_Prefix"]] <- ""
    prefix <- meta[["Location_Prefix"]]
    ## the default location of ExperimentHub data
    prefix[is.na(prefix) | !nzchar(prefix)] <-
        "https://mghp.osn.xsede.org/bir190004-bucket01/ExperimentHub/"
    meta[["Location_Prefix"]] <- prefix
    meta[["builtVersion"]] <- first
    latest <- package_version(meta[["SourceVersion"]]) == max(versions)
    meta[latest, c(
        "ResourceName", "builtVersion", "Location_Prefix", "RDataPath"
    )]
}

## Same values, allowing for rounding differences in numbers with decimals. The
## last digits can differ between R versions and computers.
.sameValues <- function(x, y, tolerance = 1e-10) {
    if (!identical(dim(x), dim(y)) || !identical(length(x), length(y)))
        return(FALSE)
    if (is(x, "DelayedArray") && is(y, "DelayedArray")) {
        ## in blocks of columns, as methylation data are large
        cols <- seq_len(ncol(x))
        for (j in split(cols, ceiling(cols / 50))) {
            if (!.sameValues(
                as.matrix(x[, j, drop = FALSE]),
                as.matrix(y[, j, drop = FALSE]), tolerance
            ))
                return(FALSE)
        }
        return(TRUE)
    }
    if (is.object(x) || is.object(y))
        return(identical(x, y))
    if (is.list(x) && is.list(y))
        return(identical(names(x), names(y)) &&
            all(mapply(.sameValues, x, y, tolerance = tolerance)))
    if (!is.double(x) || !is.double(y))
        return(identical(c(x), c(y)))
    finite <- is.finite(x)
    identical(c(finite), c(is.finite(y))) &&
        identical(x[!finite], y[!finite]) &&
        all(abs(x[finite] - y[finite]) <= tolerance * abs(y[finite]))
}

## Components with values to compare; NULL for those that must be identical
.componentValues <- function(object, component) {
    columns <- function(x) as.list(as.data.frame(x, optional = TRUE))
    isRagged <- is(object, "RaggedExperiment")
    isSE <- is(object, "SummarizedExperiment")
    if (component == "assays" && isRagged)
        columns(S4Vectors::mcols(
            unlist(as(object, "GRangesList"), use.names = FALSE)
        ))
    else if (component == "assays" && isSE)
        as.list(SummarizedExperiment::assays(object, withDimnames = FALSE))
    else if (component == "colData" && (isRagged || isSE))
        columns(SummarizedExperiment::colData(object))
    else if (component == "rowData" && isSE)
        columns(SummarizedExperiment::rowData(object))
    else if (component == "values" && is(object, "DataFrame"))
        columns(object)
}

## Remove components from 'differs' when they differ only by rounding
.dropRounding <- function(differs, folder, oldFolder, object) {
    check <- intersect(differs, c("assays", "colData", "rowData", "values"))
    if (!length(check) || !object %in% .objectNames(.dataFiles(oldFolder)))
        return(differs)
    new <- .loadObject(folder, object)
    old <- .loadObject(oldFolder, object)
    rounding <- vapply(check, function(component) {
        x <- .componentValues(new, component)
        y <- .componentValues(old, component)
        !is.null(x) && !is.null(y) && .sameValues(x, y)
    }, logical(1L))
    setdiff(differs, check[rounding])
}

#' Compare new data with the published version
#'
#' Finds the data files of a cancer whose contents are the same as in the latest
#' published version, so that `uploadZenodo` uploads only those that changed.
#'
#' @details Contents are compared with digests of each component, e.g., the row
#'   names, ranges, and assays. When digests differ, the numbers in the assays
#'   and tables are compared directly, to ignore rounding differences (a
#'   relative difference up to 1e-10). The digests are saved to `digests.csv` in the
#'   data folder of the cancer. Published data are read from the folder of the
#'   version in which they were built. Only its `digests.csv` file is read when
#'   there is one and the digests are the same. Data that are not available there are treated as changed, with
#'   a warning.
#'
#' @inheritParams uploadZenodo
#'
#' @param published `character(1)` The path to the `metadata.csv` file with the
#'   published resources (default: from the installed `curatedTCGAData`)
#'
#' @return A `data.frame` with one row per file, also saved to `published.csv`
#'   in the data folder of the cancer. The `differs` column has the components
#'   that are not the same.
#'
#' @export
comparePublished <- function(
    cancer, directory = "data/bits", version,
    published = system.file(
        "extdata", "metadata.csv", package = "curatedTCGAData"
    )
) {
    if (missing(version))
        stop("Provide the 'version' of the data to compare")
    folder <- file.path(directory, paste0("v", version), cancer)
    files <- .dataFiles(folder)
    if (!length(files))
        stop("No data files in ", folder)
    pub <- .publishedFiles(cancer, published)
    objects <- unique(.objectNames(files))
    digests <- lapply(objects, .digestTable, folder = folder)
    names(digests) <- objects
    utils::write.csv(
        do.call(rbind, unname(digests)), file.path(folder, "digests.csv"),
        row.names = FALSE
    )

    differs <- vapply(objects, function(object) {
        built <- unique(
            pub[["builtVersion"]][.objectNames(pub[["ResourceName"]]) == object]
        )
        if (!length(built))
            return("not published")
        oldFolder <- file.path(directory, paste0("v", built[[1L]]), cancer)
        oldDigests <- file.path(oldFolder, "digests.csv")
        old <- if (file.exists(oldDigests)) {
            tab <- utils::read.csv(oldDigests, colClasses = "character")
            tab[tab[["object"]] == object, ]
        } else if (object %in% .objectNames(.dataFiles(oldFolder))) {
            .digestTable(oldFolder, object)
        }
        if (is.null(old) || !nrow(old)) {
            warning("Published data not found in ", oldFolder, ": ", object)
            return("published data not found")
        }
        new <- digests[[object]]
        both <- union(new[["component"]], old[["component"]])
        same <- new[["digest"]][match(both, new[["component"]])] ==
            old[["digest"]][match(both, old[["component"]])]
        changed <- .dropRounding(
            both[is.na(same) | !same], folder, oldFolder, object
        )
        paste(changed, collapse = ", ")
    }, character(1L))

    fnames <- basename(files)
    idx <- match(fnames, pub[["ResourceName"]])
    res <- data.frame(
        ResourceName = fnames,
        size = file.size(files),
        md5 = unname(tools::md5sum(files)),
        changed = unname(nzchar(differs[.objectNames(files)])) | is.na(idx),
        differs = unname(differs[.objectNames(files)]),
        Location_Prefix = pub[["Location_Prefix"]][idx],
        RDataPath = pub[["RDataPath"]][idx]
    )
    utils::write.csv(res, file.path(folder, "published.csv"), row.names = FALSE)
    message(
        cancer, ": ", sum(res[["changed"]]), " of ", nrow(res),
        " files changed, ", round(sum(res[["size"]][res[["changed"]]]) / 1e6, 1),
        " of ", round(sum(res[["size"]]) / 1e6, 1), " MB to upload"
    )
    res
}
