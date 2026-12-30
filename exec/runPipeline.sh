#!/bin/bash
# Usage: ./runPipeline.sh <version> [cancerCode | --only=A,B] [--workers=N]

ulimit -s unlimited

cd "$(dirname "$0")" || exit 1

export R_BIOC_LIB=$HOME/R/bioc-devel R_LIBS_USER=$HOME/R/bioc-devel

time $HOME/src/svn/r-devel/inst/bin/Rscript --no-environ runPipeline.R "$@"
