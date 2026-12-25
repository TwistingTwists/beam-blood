#!/bin/sh
# full.sh 28|29 SEED STEP PART VM   what erl and a VM answer at one step of compare or maps, around the first place where they differ
. "$(dirname "$0")/env.sh"
otp $1; work=$WORK/full-$REL-$2; mkdir -p $work
SEED=$2 STEPS=$3 FULL=$3 $OTPBIN/erl -noshell -pa $BEAMS -s tm_fuzz $4 -s init stop > $work/full.erl.all; grep -a '^{'  $work/full.erl.all | head -1 > $work/full.erl
SEED=$2 STEPS=$3 FULL=$3 $5 -pa $BEAMS $PA --otp $REL $VSN tm_fuzz $4 > $work/full.vm.all; grep -a '^{' $work/full.vm.all | head -1 > $work/full.vm
python3 - $work/full.erl $work/full.vm <<'P'
import sys
a, b = (open(f, encoding="utf8", errors="replace").read() for f in sys.argv[1:3])
i = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), None)
if i is None and len(a) == len(b): print("equal in full:", a[:200])
else:
    i = i if i is not None else min(len(a), len(b))
    print("erl:", a[max(0, i - 300):i + 200].replace("\n", " ")); print("vm: ", b[max(0, i - 300):i + 200].replace("\n", " "))
P
