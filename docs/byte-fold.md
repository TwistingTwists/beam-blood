# Parsing guarded byte ranges on x86-64

OTP 29.1.2 checks the number of remaining bits in `erts_bs_get_integer_2`
in `erts/emulator/beam/erl_bits.c`. Its x86 JIT in `jit/x86/instr_bs.cpp`
emits a byte load for the aligned case and handles partial bytes separately.
Blood already had an aligned unsigned byte load. The opportunity here was
the work around that load on each trip through a tail-recursive parser.

## What changed

Inspect the generated instructions with `erlc -S bench/vm/sequential.erl`
and find `numbers/3`. Each iteration starts a match, saves a position,
reads a byte, and either folds it into an accumulator or adds the
accumulator to a running sum and resets it. The function ends with a
tail call on both paths.

The x86-64 JIT recognizes the checked instruction sequence in
`vm/jit_byte_fold.blood`. It derives the range, multiplier and optional
separator from the module. It requires the same operand layout and
back edges. No module names or input data select this optimization.

The emitted loop keeps a byte index and exclusive end in registers.
It checks the scheduler and heap limits for each iteration and pays one
reduction per successful tail call. It checks the product and intermediate
sum separately. On an unsupported value, overflow, or failed guard, the
ordinary JIT sees the first unconsumed byte. Before leaving the loop, it
restores the match position and saved offset for that iteration. Unaligned
reads and other instruction shapes use the existing code.

## Measurements

Linux x86-64, Intel Core i5-4200U, four schedulers. Both Blood executables
used Blood 0.0.27, `--opt 3 --lto full` and `BLOOM_JIT=on`. One deterministic
compilation of sequential.erl ran in all six engine orders twice. All 13
answers matched in all 36 runs. The parser returned 223110000 every time.

| Engine | Median ms | Min ms | Max ms |
| --- | ---: | ---: | ---: |
| OTP 29.1.2 JIT | 18.622 | 18.455 | 38.214 |
| Blood v0.2.0 | 30.590 | 30.179 | 36.827 |
| Blood 013780f | 9.279 | 9.006 | 10.639 |

The new build won all 12 rounds. This measures a decimal parser with
comma separators. Binary construction still took 24.009 ms against
16.999 ms on OTP. Other parsers need separate measurements.

[Raw observations](../changelog/benchmarks/byte-fold.txt) give round,
engine and tuples of workload, microseconds and answer. The executable
SHA-256 values were `b953f25226d7cbcf6ed42555307d9661f3ec9b2dae30896117bbb778558865a4`
for the release and `5148de63ad4fdc1bf7764897d51f5a6fe5257ede5eac00132cf4a6259adf59ab`
for the candidate.

## Recheck

With OTP 29 JIT and the pinned Blood toolchain on Linux, run the following
in each checkout. The release runner includes the parser in the sequential
suite. Run the new fixture in the candidate checkout.

```sh
scripts/blood build vm.cli.main --opt 3 --lto full -o vm-cli
VM="$PWD/vm-cli" bun tools/bench-release 6 > results.txt
VM="$PWD/vm-cli" python3 compat/jit/hot_paths.py byte_fold
```

The 32 fixture outcomes cover decimal and base-four inputs, a loop without
a separator, a nonzero reset that must bypass fusion, malformed bytes,
an unaligned slice, overflow, non-integers and a long input. Compare
answers with OTP and non-collection reductions across interpreter, JIT
and JIT check mode, including short turns and forced collections.
