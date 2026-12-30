---
title: "Binary construction closures and monitored spawning"
type: plan
topic: "runtime-performance"
status: draft
created: "2026-12-30 18:13 UTC"
related: "experiments/002-runtime-performance"
---

# Binary construction, closures and monitored spawning

**Goal** — Reduce execution time for unchanged BEAM modules while preserving
OTP results, signal order and scheduler accounting. Start with binary
construction. It has the largest relative gap and a small input that can
distinguish copying from repeated segment handling.

## Baseline

The [v0.4.0 report](../../../../changelog/0.4.0.md#performance) compares
ordinary JIT execution with OTP 29.1.2 on Charlie. These are six-round
medians in milliseconds on a shared host. The last column is the reduction
in Blood time needed to tie OTP at these medians.

| Workload | OTP 29 | Blood | Blood excess vs OTP | Cut needed vs Blood |
| --- | ---: | ---: | ---: | ---: |
| build | 16.660 | 23.868 | 43.3% | 30.2% |
| closures | 32.341 | 43.387 | 34.2% | 25.5% |
| spawn_one | 331.550 | 431.443 | 30.1% | 23.2% |

The runs use different amounts of work. Compare engines within each row.
Reproduce the gaps on an idle host before changing code. The figures do
not identify the cause or predict application speedups.

## 1. Binary construction

In `bench/vm/sequential.erl`, each build appends seven bytes 300 times.
The fields are a 16-bit integer, two four-bit values and a little-endian
32-bit integer. The benchmark checks length, so a broken encoder could pass.

**First measurement.** Disassemble the compiled fixture to see which fields
OTP combined. In `vm/segments.blood`, `build_bits` tries `append_whole_bytes`
only for two or three segments including the append. Count attempts, hits,
fallbacks, heap extensions and bytes of existing payload copied. Repeat at
30, 300 and 3,000 appends with a byte-aligned control of equal output size.

- If each append copies the entire prefix, 300 appends copy 313,950 old
  bytes to produce 2,100 bytes. If observed copying grows quadratically,
  investigate buffer growth and reuse only when ownership permits it.
- If copying is small and the mixed fields miss the shortcut, test a
  precomputed layout for fixed widths. Validate inputs before writing,
  combine adjacent nibbles and keep the general path for dynamic sizes.
  Drop this idea if the existing shortcut already handles the hot case.

**Checks.** Compare every byte with OTP, including retained prefixes,
shared binaries, odd offsets, negative values and oversized integers.
Verify the first reported error when several segments are invalid.
Keep binary parsing as a regression control.

## 2. Closures

The same fixture maps a capturing function over 200 elements, then folds
with a noncapturing function. Each invocation repeats this 300 times.
That is 120,000 function applications plus 60,000 mapped list cells.
The measured time includes list construction and collection.

**First measurement.** Compare direct calls, one stable function, alternating
targets and a captured value that changes each iteration. Keep list length,
arithmetic and output equal. Inspect the emitted call instructions and
count direct calls, indirect calls, fallback exits, allocated words and
collections. Check the backend actually selected on Charlie.
`vm/jit_write.blood` already has a guarded local call in `write_fun_call`.

- If a stable indirect target dominates, try a guarded direct call. Check
  function identity, code version and arity. Read captures from the current
  closure each time. Fall back on a mismatch.
- If direct calls dominate or the gap follows allocated words, profile
  list construction and collection before changing dispatch.

**Checks.** Exercise alternating lambdas, different captures of the same
lambda, wrong arity, non-functions, module reload, tracing and short
scheduler turns. Compare exceptions, stack frames and reductions with the
existing execution paths.

## 3. Monitored process spawning

In `bench/vm/concurrent.erl`, `ends/2` starts an empty child with
`spawn_opt` and waits for its matching normal DOWN before continuing.
Each invocation serializes 50,000 complete lifetimes. The release results
show Blood ahead on `spawn_alive`, so a general process allocator change
needs independent evidence.

**First measurement.** Start at `act_spawn_opt` and `give_birth` in
`vm/natives_process.blood`. Measure allocation count and bytes per child,
monitor setup, runnable delay, exit cleanup and DOWN delivery. Repeat with
one and four schedulers. Compare the same monitored lifecycle with a batch
of outstanding children and a message acknowledgement control. Record the
different completion semantics of the control.

- If setup dominates, defer optional state until used. If costs rise only
  with more schedulers, measure handoffs and queue contention first.
- If exit or DOWN delivery dominates, trace monitor removal and signal
  delivery before touching allocation. Reject a change that improves the
  serial case by starving other runnable processes.

**Checks.** Cover immediate exit, abnormal exit, parent death, demonitor
with flush, message-before-DOWN order and PID reuse. Require exactly one
matching DOWN for each active monitor on termination. Recheck
`spawn_alive`, `spawn_linked`, ping-pong and synchronous calls.

## Run and decide

1. Use separate clean checkouts for v0.4.0 (`59a7775`) and each candidate.
   Follow [the release procedure](../../../releases.md#collect-the-release-benchmarks)
   on the same idle Linux host with Blood 0.0.27, OTP 29 JIT, four
   schedulers and virtual time disabled. Save build hashes and flags.
2. Compile the guest modules once for paired trials. Use a separate
   instrumented build for counters. Time uninstrumented builds, rotate
   all six orders of OTP, baseline and candidate twice, and record answers,
   elapsed times and median paired differences. Repeat baseline against
   itself to estimate run-to-run variation.
3. Stop a proposed change if its predicted counter does not move, any
   semantic check fails or the timing change is within baseline variation.
   Report the result as inconclusive if the original gap disappears.
4. Run `scripts/blood check`, relevant unit tests, OTP regressions and
   `compat/inside/run.py`. For changes to shared scheduler state run
   `compat/stress/run.py` on normal and thread-sanitized builds. Rerun all
   32 workloads with `VM="$PWD/vm-cli" bun tools/bench-release 6`.
   Investigate any control slowdown beyond repeatability before merging.
5. Save raw runs and a finding per experiment with the measured mechanism,
   baseline and candidate medians, OTP ratio, compatibility results and
   remaining gap. Claim parity only for workloads that actually reach it.

## Reading guide

In TwistingTwists/harness-overall, see `performance-engineering/bookly/chapters`.
Chapters 4–6 cover benchmark controls. Chapters 9 and 11 explain how to
count repeated work and copied bytes. Chapters 12 and 18 separate
allocation from sharing costs. Chapter 16 guides inspection of generated
code. Chapters 22–23 cover correctness and reasons to abandon a change.
