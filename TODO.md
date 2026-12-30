# TODO: data version 2.2.0

## Build

- [x] Test the build, comparison, and Zenodo sandbox upload with ACC
- [ ] Finish the full build (logs in `data/logs/v2.2.0`); rerun any cancers that
      fail with `exec/runPipeline.sh 2.2.0 --only=<codes>`
- [ ] Review the changes in `data/logs/v2.2.0/compare-all.csv`, e.g., samples
      without clinical data in GBM

## Upload

- [ ] Create a Zenodo token with only the `deposit:write` scope
- [ ] Run `uploadZenodo()` for each cancer and review the drafts
- [ ] Publish the drafts on the Zenodo website

## curatedTCGAData (branch `version-2.2.0`)

- [ ] Run `inst/scripts/docsMeta.R` to add the 2.2.0 metadata and documentation
- [ ] List the changes in the clinical data columns in NEWS
- [ ] Ask the Bioconductor team to add the new records to ExperimentHub
- [ ] Test `curatedTCGAData(version = "2.2.0")`, then merge the branch

## Later

- [ ] Version `2.1.0` of `RNASeq2GeneNorm` loses all samples for ACC when
      assembled; confirm with `curatedTCGAData()` and check other cancers
