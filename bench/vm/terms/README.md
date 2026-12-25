# Term comparison and maps: speed and sameness

What `vm/compare.blood` and `vm/map.blood` are measured and checked with. Everything takes the VMs to use as
arguments, so two builds can be put side by side: `scripts/blood build vm.cli.main --opt 3 --lto full -o /tmp/vm-new`.

| | |
|---|---|
| `compare.py BASE NEW [RUNS] [ONLY]` | `tm_bench.erl`, 62 microbenchmarks, on two builds in turns. Medians and their ratio. |
| `compile_compare.py BASE NEW [RUNS] [MODULES]` | OTP's compiler compiling modules of stdlib on two builds in turns, and whether both wrote the same files. |
| `fuzz.sh 28\|29 SEED STEPS VM...` | `tm_fuzz.erl`: random steps of comparison, equality and sorting, and of map operations, on `erl` and on each VM. Counts the lines that differ. |
| `full.sh 28\|29 SEED STEP PART VM` | One step of that in full, around the first place where `erl` and the VM differ. |

`OTP=28|29` chooses the release for the two Python programs. `OTP28` and `OTP29` name the `bin` directories, and `WORK`
where files go (default `$TMPDIR/vm-terms`). Both Python programs note the load before every run and wait while it is
above `LOAD_MOST`.

## What the comparison with `erl` covers

Each step prints a hash of all it answered, errors included. Before hashing, maps become lists of pairs in the order
of terms, since Erlang leaves the order of a map's keys open. With several VMs the first one is also compared with
each other one in what only builds of this VM share: the order in which maps list their keys, the reductions of every
step and the size of the heap after it. A change that is meant to be invisible leaves all of that alone.

Three things are kept out of the comparison with `erl`, each found by a difference that was not this VM's:

- `trunc/1`, `round/1`, `floor/1` and `ceil/1` of `-576460752303423488.0` answer an integer on OTP 28.5 and 29.1.2 that
  prints as that number and is not equal to it. The step writes the integer out and reads it back.
- `erts_internal:cmp_term/2` orders two maps with few keys by where their atoms are in the table of atoms, which
  differs from run to run. Maps with two or more atoms as keys are compared with it only between builds of this VM.
- `maps:to_list/1` takes an iterator too: a list cell in front of a map, if its head is a path that the map has. Which paths a map with more
  than 32 keys has depends on the order in which it lists them. Such made-up iterators are compared only between builds of this VM.
