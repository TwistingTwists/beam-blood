# A range index for selective receive

A process waiting for a reply can repeatedly encounter the same older messages. In
`bench/vm/mailbox_depth.erl` the sender asks for 2,000 replies from one peer.
Each reply follows a queue of unrelated `{litter, N}` tuples. The queue stays in
place until the probe checks that every skipped message is still in FIFO order.

## How the index works

OTP's interpreter advances a save pointer and spends a reduction on each missed
message in `erts/emulator/beam/emu/msg_instrs.tab` (`loop_rec_end`, OTP 28.5).
A receive marker can narrow a search for a fresh reference. This probe keeps
the same peer PID across receives.

Blood's existing `skip_tuples` recognizes a sequence of tuple, arity and exact
field tests whose failures all advance the cursor. For queues of at least
32 messages, `rejected_run` builds a one-entry zone map during that scan.

1. Verify that the oldest tuple has the expected arity and the tested field
   contains an immediate term. Extend the run while both remain identical,
   stopping at the first exception or the current reduction limit.
2. Remember the exclusive end, arity and field position in the process.
   These three integers take 16 bytes of field storage. The index holds no
   pointers into the heap and allocates nothing per message.
3. On reuse, read the current field and bound again. If they differ, skip
   only the verified portion within this turn. Recreate the last skipped
   register writes and charge exactly one reduction per rejected message.
4. Keep the prefix across ordinary appends and removals that leave the prefix
   in place. Invalidate it on priority insertion, removal within it, movement
   of the prefix, or compaction.

A changed binding equal to the prefix key takes the ordinary path. So do boxed
keys and unsupported predicates. A heterogeneous suffix still needs scanning.
No receive PC, heap address or result of an arbitrary guard is cached. The
index saves repeated tuple reads, while reduction-driven yields still occur.

## Measurements

Linux x86-64, Intel i5-4200U, OTP 29.1.2 JIT. Both Blood builds used 0.0.27
and `--opt 3 --lto full` with JIT enabled. The control used the source at
`63fdb22` with the same toolchain upgrade. The candidate changed only
`vm/exec.blood` and `vm/process.blood` in that runtime. The compiler upgrade
was supplied separately for this experiment.

Times in milliseconds for 2,000 replies, shown as median [lower quartile,
upper quartile]. Seven fresh processes per engine and scheduler setting,
two samples per depth in each process. All 42 invocations completed the
reply and ordering assertions. The clock excludes startup, warmup, filling
the queue and draining it. These are two communicating actors even with
four schedulers.

| Schedulers | Depth | OTP JIT | Blood control | Blood indexed |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 0 | 2.786 [2.474, 3.776] | 2.182 [2.123, 2.204] | 2.312 [2.172, 2.399] |
| 1 | 10 | 2.680 [2.584, 3.836] | 2.436 [2.390, 2.486] | 2.532 [2.462, 2.693] |
| 1 | 1,000 | 17.341 [16.611, 19.752] | 13.998 [13.904, 14.282] | 2.686 [2.622, 2.824] |
| 1 | 10,000 | 160.077 [152.936, 205.512] | 118.530 [117.754, 119.570] | 5.789 [5.566, 5.922] |
| 4 | 0 | 2.375 [2.317, 2.437] | 2.717 [2.605, 2.773] | 2.705 [2.660, 2.787] |
| 4 | 10 | 2.476 [2.450, 2.562] | 2.880 [2.848, 2.979] | 2.893 [2.868, 2.998] |
| 4 | 1,000 | 16.267 [16.159, 16.768] | 14.474 [14.272, 14.559] | 3.109 [2.975, 3.209] |
| 4 | 10,000 | 147.657 [145.428, 151.277] | 118.446 [117.723, 118.909] | 5.556 [5.415, 5.660] |

At depth 10,000 the gain over the Blood control was 20.48× on one scheduler
and 21.32× on four. On one scheduler, empty and ten-message queues took
5.9% and 4.0% longer than the control. On four schedulers OTP won both
shallow cases. These results apply to this specific repeated predicate and
uniform prefix.

## Reproduce

Build each revision with the same Blood toolchain and keep separate
executables. Set CONTROL and VM to their absolute paths. From the
repository root with OTP 29 on PATH, run in Bash.

```bash
set -eu
export BLOOM_EXPERIMENT=mailbox-index
python3 scripts/gate.py
work=$(mktemp -d)
erlc +deterministic -o "$work" bench/vm/mailbox_depth.erl
lib=$(erl -noshell -eval 'jit=erlang:system_info(emu_flavor),io:put_chars(code:lib_dir()),halt().')
paths=(-pa "$work")
for dir in "$lib"/{erts,stdlib,kernel}-*/ebin; do paths+=(-pa "$dir"); done
for sched in 1 4; do
  for round in {1..7}; do
    order=(otp control index)
    if ((round % 2 == 0)); then order=(index control otp); fi
    for mode in "${order[@]}"; do
      echo "trial $sched $round $mode"
      if [[ $mode == otp ]]; then
        timeout 90 erl +S "$sched" -noshell -pa "$work" -eval '0=mailbox_depth:start(),halt().'
      else
        exe=$VM
        if [[ $mode == control ]]; then exe=$CONTROL; fi
        BLOOM_SCHEDULERS="$sched" BLOOM_JIT=on timeout 90 "$exe" "${paths[@]}" mailbox_depth
      fi
    done
  done
done
```

Each `{depth,D,T}` reports microseconds. Pool the 14 readings for each
engine, scheduler count and depth. Sort them, average positions 7 and 8,
and use positions 4 and 11 for the quartiles. Divide by 1,000 to get ms.
Use `VM="$VM" python3 compat/inside/run.py` to compare ordinary and
`--plain` execution under varying heap sizes and reduction budgets.
