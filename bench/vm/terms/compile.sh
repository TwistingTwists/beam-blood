#!/bin/sh
# compile.sh 28|29 VM OUTDIR MODULE...   OTP's compiler, running on a VM of this project, compiles these modules of stdlib
. "$(dirname "$0")/env.sh"
otp $1; vm=$2; out=$3; shift 3
root=$(dirname $LIB); files=""
for m in "$@"; do files="$files $(echo $LIB/stdlib-*/src/$m.erl)"; done
mkdir -p $out; cd $out
ROOTDIR=$root BINDIR=$root/erts-$VSN/bin EMU=beam PROGNAME=erl ERL_CRASH_DUMP=/dev/null exec $vm -- -root $root -bindir $root/erts-$VSN/bin -progname erl -- -home $HOME -- -noshell -eval 'Of = fun(A) -> code:lib_dir(A) ++ "/include" end,
R = [catch compile:file(F, [{outdir, "."}, deterministic, debug_info, {i, Of(stdlib)}, {i, Of(kernel)}, {i, filename:dirname(F)}, report_errors]) || F <- init:get_plain_arguments()],
io:format("~w~n", [[X || X <- R, element(1, X) =/= ok]]), halt().' -extra $files
