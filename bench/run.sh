#!/bin/sh
# Builds and runs the benchmarks. All options are run.py's: see `bench/run.sh --help`.
exec python3 -I "$(cd "$(dirname "$0")" && pwd)/run.py" "$@"
