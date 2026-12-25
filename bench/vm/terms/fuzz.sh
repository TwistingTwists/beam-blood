#!/bin/sh
# fuzz.sh 28|29 SEED STEPS VM...   compare and maps steps on erl and on each VM; prints how many lines differ.
# The first VM is also compared with every other one in what only builds of this VM share (RAW=1): the order in which maps
# list their keys, the reductions of every step and the size of the heap after it. Exit status 0 if nothing differs.
. "$(dirname "$0")/env.sh"
otp $1; seed=$2; steps=$3; shift 3
work=$WORK/fuzz-$REL-$seed; rm -rf $work; mkdir -p $work; cd $work
export ERL_CRASH_DUMP=/dev/null
status=0
for part in compare maps; do
  SEED=$seed STEPS=$steps $OTPBIN/erl -noshell -pa $BEAMS -s tm_fuzz $part -s init stop > erl.$part 2> erl.$part.err &
  i=0
  for vm in "$@"; do i=$((i+1)); SEED=$seed STEPS=$steps RAW=1 $vm -pa $BEAMS $PA --otp $REL $VSN tm_fuzz $part > vm$i.$part.raw 2> vm$i.$part.err & done
  wait
  i=0
  for vm in "$@"; do i=$((i+1))
    grep -v '^result ' vm$i.$part.raw | cut -d' ' -f1-3 > vm$i.$part
    n=$(wc -l < erl.$part | tr -d ' '); d=$(diff erl.$part vm$i.$part | grep -c '^[<>]'); tail -1 vm$i.$part.raw | grep -q '^result ok' || { d="$d (did not finish: $(tail -c 300 vm$i.$part.err))"; status=1; }
    [ "$d" = 0 ] || status=1
    echo "OTP $REL seed $seed $part: $n steps on erl, vm$i differs from erl in $d lines"
    if [ $i -gt 1 ]; then r=$(diff vm1.$part.raw vm$i.$part.raw | grep -c '^[<>]'); [ "$r" = 0 ] || status=1; echo "OTP $REL seed $seed $part: vm$i differs from vm1 in $r lines (key order, reductions, heap size)"; fi
  done
done
exit $status
