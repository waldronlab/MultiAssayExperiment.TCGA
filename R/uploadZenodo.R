.zenodoURL <- function(sandbox) {
    if (sandbox) "https://sandbox.zenodo.org" else "https://zenodo.org"
}

.getZenodoToken <- function(sandbox) {
    name <- if (sandbox) "ZENODO_SANDBOX_TOKEN" else "ZENODO_TOKEN"
    token <- Sys.getenv(name)
    if (!nzchar(token))
        stop("Set the '", name, "' environment variable")
    token
}

.zenodoRequest <- function(url, token) {
    req <- httr2::request(url)
    req <- httr2::req_auth_bearer_token(req, token)
    req <- httr2::req_user_agent(req, "R-httr2-zenodo-upload")
    req <- httr2::req_error(req, body = function(resp) {
        if (httr2::resp_has_body(resp)) httr2::resp_body_string(resp)
    })
    ## retries only when rate limited or unavailable (429 and 503)
    httr2::req_retry(req, max_tries = 5L)
}

.zenodoJSON <- function(req) {
    httr2::resp_body_json(httr2::req_perform(req))
}

.zenodoMetadata <- function(cancer, version, license) {
    authors <- eval(parse(
        text = utils::packageDescription(
            "MultiAssayExperiment.TCGA", fields = "Authors@R"
        )
    ))
    ## elements of 'person' objects are only available with '$'
    isAuthor <- vapply(
        seq_along(authors), function(i) "aut" %in% authors[i]$role, logical(1L)
    )
    creators <- lapply(which(isAuthor), function(i) {
        author <- authors[i]
        list(name = paste0(
            author$family, ", ", paste(author$given, collapse = " ")
        ))
    })
    list(
        title = paste0("curatedTCGAData: ", cancer, " version ", version),
        upload_type = "dataset",
        description = paste0(
            "<p>Multi-omics data for the TCGA ", cancer, " cohort from the ",
            "GDAC Firehose (run date 2016-01-28), as Bioconductor objects. ",
            "Use the curatedTCGAData Bioconductor package to obtain them as ",
            "a MultiAssayExperiment.</p>"
        ),
        creators = creators,
        version = version,
        license = license,
        access_right = "open",
        keywords = list("TCGA", cancer, "Bioconductor", "multi-omics")
    )
}

#' Upload changed data to a draft Zenodo record
#'
#' Creates one **draft** record for a cancer and uploads the data files that
#' differ from the published version, as found by `comparePublished`. The function
#' never publishes a record. Review the draft on the Zenodo website and publish it
#' there; files in a published record cannot be replaced.
#'
#' @details An access token is read from the `ZENODO_TOKEN` environment variable
#'   or, when `sandbox = TRUE`, from `ZENODO_SANDBOX_TOKEN`. Create the token
#'   with only the `deposit:write` scope, which does not allow publishing.
#'
#'   The locations of all files, including those that are already published, are
#'   saved to `zenodo.csv` (or `zenodo-sandbox.csv`) in the data folder of the
#'   cancer. When the file exists, the same draft is used again and only new or
#'   changed files are uploaded. The `Location_Prefix` and `RDataPath` columns are
#'   those needed in the `metadata.csv` file of `curatedTCGAData`; the paths of
#'   new files work only after the record is published.
#'
#' @param cancer `character(1)` The TCGA cancer code
#'
#' @param directory `character(1)` The folder where all data versions are held,
#'   e.g., "data/bits"
#'
#' @param version `character(1)` The version of the data, e.g., "2.1.0"
#'
#' @param sandbox `logical(1)` Whether to use the Zenodo sandbox, a separate
#'   site for testing (default FALSE)
#'
#' @param license `character(1)` The Zenodo identifier of the license for the
#'   data (default "cc-zero", as in Zenodo for datasets)
#'
#' @return A `data.frame` with the contents of `zenodo.csv`, invisibly
#'
#' @export
uploadZenodo <- function(
    cancer, directory = "data/bits", version, sandbox = FALSE,
    license = "cc-zero"
) {
    if (missing(version))
        stop("Provide the 'version' of the data to upload")
    token <- .getZenodoToken(sandbox)
    folder <- file.path(directory, paste0("v", version), cancer)
    files <- .dataFiles(folder)
    names(files) <- basename(files)
    compared <- file.path(folder, "published.csv")
    if (!file.exists(compared))
        stop("Run 'comparePublished' first: ", folder)
    info <- utils::read.csv(compared)
    md5 <- tools::md5sum(files)
    names(md5) <- names(files)
    if (
        !setequal(info[["ResourceName"]], names(files)) ||
        !identical(unname(md5[info[["ResourceName"]]]), info[["md5"]])
    )
        stop("Data changed; run 'comparePublished' again: ", folder)
    files <- files[info[["ResourceName"]][info[["changed"]]]]
    ## limits for a Zenodo record
    if (length(files) > 100L || sum(file.size(files)) > 50e9)
        stop("Zenodo records are limited to 100 files and 50 GB: ", folder)

    infoFile <- file.path(
        folder, if (sandbox) "zenodo-sandbox.csv" else "zenodo.csv"
    )
    info <- info[, c(
        "ResourceName", "changed", "Location_Prefix", "RDataPath"
    )]
    info[["draft"]] <- NA_character_
    if (!length(files)) {
        utils::write.csv(info, infoFile, row.names = FALSE)
        message(cancer, ": all data are already published")
        return(invisible(info))
    }

    api <- paste0(.zenodoURL(sandbox), "/api/deposit/depositions")
    draftURL <- if (file.exists(infoFile))
        stats::na.omit(unique(utils::read.csv(infoFile)[["draft"]]))
    if (length(draftURL)) {
        stopifnot(length(draftURL) == 1L)
        id <- basename(draftURL)
        draft <- .zenodoJSON(.zenodoRequest(paste0(api, "/", id), token))
        if (!identical(draft[["submitted"]], FALSE))
            stop("Record ", id, " is already published: ", infoFile)
    } else {
        req <- httr2::req_body_json(
            .zenodoRequest(api, token),
            list(metadata = .zenodoMetadata(cancer, version, license))
        )
        draft <- .zenodoJSON(req)
        id <- format(draft[["id"]], scientific = FALSE)
    }

    ## save before uploading so that an interrupted upload can be resumed
    changed <- info[["changed"]]
    review <- paste0(.zenodoURL(sandbox), "/uploads/", id)
    info[["Location_Prefix"]][changed] <- paste0(.zenodoURL(sandbox), "/")
    info[["RDataPath"]][changed] <-
        paste0("records/", id, "/files/", info[["ResourceName"]][changed])
    info[["draft"]][changed] <- review
    utils::write.csv(info, infoFile, row.names = FALSE)

    uploaded <- vapply(
        draft[["files"]], function(x) sub("^md5:", "", x[["checksum"]]),
        character(1L)
    )
    names(uploaded) <- vapply(
        draft[["files"]], `[[`, character(1L), "filename"
    )
    extra <- setdiff(names(uploaded), names(files))
    if (length(extra))
        warning(
            "Remove files from draft ", review, " that are not needed: ",
            paste(extra, collapse = ", ")
        )

    for (fname in names(files)) {
        if (identical(unname(uploaded[fname]), md5[[fname]]))
            next
        message("Uploading ", fname)
        req <- .zenodoRequest(draft[["links"]][["bucket"]], token)
        req <- httr2::req_url_path_append(req, fname)
        req <- httr2::req_method(req, "PUT")
        req <- httr2::req_body_file(
            req, files[[fname]], type = "application/octet-stream"
        )
        res <- .zenodoJSON(req)
        if (!identical(sub("^md5:", "", res[["checksum"]]), md5[[fname]]))
            stop("Checksum mismatch after uploading ", fname)
    }
    message(cancer, " draft ready for review: ", review)
    invisible(info)
}
