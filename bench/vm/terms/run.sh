#!/bin/sh
# run.sh 28|29 VM MODULE [FUNCTION]   runs tm_bench or tm_fuzz on a VM of this project with the libraries of that release
. "$(dirname "$0")/env.sh"
otp $1; vm=$2; shift 2
exec $vm -pa $BEAMS $PA --otp $REL $VSN "$@"
