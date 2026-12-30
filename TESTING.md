# Testing beam-blood

Start with the [quick start](README.md#run-your-first-module) in the repository root. Keep the OpenSSL library path in the current shell. Use stock OTP 29 on PATH for the reference run. To check which runtime you are measuring, run

```sh
git rev-parse HEAD
scripts/blood --version
erl -noshell -eval 'io:format("~s ~p~n", [erlang:system_info(system_version), erlang:system_info(emu_flavor)]), halt().'
```

## Local checks

```sh
scripts/blood check
scripts/blood test --timeout=180
scripts/blood test --engine native --release --timeout=180
```

Check the summary for failures, skips and refused tests. A refused test did not execute. A successful build alone does not exercise the VM.

## Compare the interpreter and JIT with OTP

Rebuild after source changes. Run Python with assertions enabled. This suite needs Python 3, erl and erlc. It does not require Elixir or AtomVM.

```sh
scripts/blood build vm.cli.main -o vm-cli
VM=./vm-cli python3 compat/jit/hot_paths.py
```

The default fixture compares 518 answers in each configuration. It runs with the JIT off, on and in check mode under normal settings, forced collection and short scheduler turns. Look for positive entry counts in compiled modes and a final `differences 0`.

Run all seven fixtures and retain a failing exit status if any one fails.

```sh
(
  status=0
  for fixture in hot_paths exits query_paths imported_patterns amounts edge byte_fold; do
    echo "Testing $fixture"
    VM=./vm-cli python3 compat/jit/hot_paths.py "$fixture" || status=1
  done
  exit "$status"
)
```

An OTP answer mismatch means the returned values differ. A non-collection reduction mismatch means the VM charged different amounts of scheduler work across execution modes. Investigate either before release.

## Broader compatibility

Install Elixir built for OTP 29, Git, curl, CMake, Ninja, gperf, rebar3 and a C compiler. The setup downloads and builds a pinned AtomVM under `.cache/`. Run network tests only in an isolated environment.

```sh
compat/atomvm/setup.sh
vm/check.sh
```

For a second OTP installation, run `OTHER_OTP=/path/to/otp28/bin vm/check.sh`. For the full upstream verification suite including models and experiments, run `scripts/verify.sh`.

## Before tagging a release

- Repeat the checks from a clean clone on Linux x86-64 and macOS ARM64. Save revision, toolchain versions, host, scheduler count and full output.
- Run unchanged Elixir, Phoenix LiveView and Ash applications against the exact candidate. Keep their results separate from upstream and experimental branch results.
- Compare identical bytecode against OTP 29 JIT on the same idle machine. Record answers, elapsed time, memory and scheduler settings. For a first sequential experiment run the following commands.

```sh
scripts/blood build vm.cli.main --opt 3 --lto full -o vm-cli
BLOOM_EXPERIMENT=native BLOOM_JIT=on VM="$PWD/vm-cli" python3 bench/vm/run.py sequential
```

Use the stock JIT column. Report the experiment separately from the interpreter gate in [PROJECT-GOALS.md](PROJECT-GOALS.md). Record unresolved differences and exclusions in release notes.

## Known release blockers

Observed on Apple silicon with Blood 0.0.26 and OTP 29.1.1 against the runtime at `caf1175`.

- The development unit run passed 367 of 373 tests. Four VM CLI tests crashed and two tests could not link the `vm_scheduler` symbol.
- Five JIT fixtures reported zero differences. The `edge` fixture matched OTP answers but reported three non-collection reduction mismatches in one run.
- The Homebrew OpenSSL libraries linked with a newer macOS deployment target warning. Test on the oldest supported macOS version before shipping binaries.

The full upstream verification and application suites have not been validated on this branch.

## Virtual time and schedule replay

Use Linux, the pinned Blood compiler, OTP 29, Bun and GNU timeout. These
commands exercise a single scheduler running ordinary Erlang modules.
The [roadmap](docs/experiments/001-virtual-time-and-deterministic-simulation/plans/01-2026-12-30-13-43-03-simulation-roadmap.md)
credits Midgard and separates implemented features from proposed work.

```sh
scripts/blood check
scripts/blood test runtime vm/virtual_time_tests.blood
scripts/blood build vm.cli.main --opt 3 --lto full -o vm-cli
export VM="$PWD/vm-cli"
bun compat/virtual_time/run.ts
bun compat/virtual_time/network/run.ts
bun compat/virtual_time/replay.ts
bun compat/virtual_time/controller.ts
bun compat/virtual_time/oracle.ts
bun compat/virtual_time/apps/run.ts  # requires elixirc, or pass --erlang-only
bun compat/virtual_time/cluster/run.ts
```

### Reproduce a race

Run from the checkout. Keep the same executable, compiled modules,
working directory, flags and JIT mode between recording and replay.
The Bun driver supplies OTP 29 library paths unless you pass --otp.

```sh
work=$(mktemp -d)
erlc +deterministic -o "$work" compat/virtual_time/virtual_time.erl
bun tools/simulate.ts record "$work/race.json" -- \
  --virtual-time 0 --seed 42 -pa "$work" virtual_time race
bun tools/simulate.ts replay "$work/race.json" -- \
  --virtual-time 0 --seed 42 -pa "$work" virtual_time race
```

The trace records ordered PID choices, a rolling digest of candidates and
budgets, clock jumps, VM and module hashes, output and exit status. Replay
supplies the PIDs to the scheduler and compares the events and result.
The wrapper reports the earliest differing event after the VM exits.
It records guest failures as well as successes. Inspect the guest status
in the output. Use fresh filenames and treat traces as sensitive.

### Clock and scheduler controls

| Option | Behavior |
| --- | --- |
| `--virtual-time EPOCH_MS` | Opt in for a module invocation. Monotonic time starts at zero. The system clock starts at the given Unix epoch. The next live deadline advances the clock only when the VM is idle. |
| `--advance MS` | Repeat to provide manual deltas at successive idle points. The guest observes the end of each jump. An exhausted script fails if the VM still needs an advance. |
| `--seed N` | Break ties among eligible peers. The ordinary queue order applies when omitted. Guest randomness is independent. |
| `--sim-trace` | Print turn number, selected PID, digest and elapsed nanoseconds for each turn, and the absolute time of jumps. The Bun runner sets this flag. |
| `--schedule FILE` | Replay a decimal PID per turn, one per line. Prefer the Bun runner for full result checks. |
| `--max-turns N` | Bound guest turns. Default 1,000,000. |
| `--max-events N` | Bound host loop iterations, including idle iterations. Default 4,000,000. |
| `--max-ms MS` | Limit virtual elapsed time. The runner independently limits each process to 30 real seconds. |

Use the manual fixture with deltas 0, 24, 1 and 75. It checks the remaining
time before expiry and a final jump over a deadline. To reduce a failing
manual script, repeat the record command with `shrink` in place of `record`.
The runner tries up to 128 deletions, retains the same guest error line
and verifies the resulting trace before writing FILE.reduced. The
[network fixture](compat/virtual_time/network/README.md) demonstrates a
lost acknowledgement and an idempotent retry.

### Move a recording

Use the compiled race module from above. Each explicit guest directory
becomes a numbered folder inside a fresh bundle. Keep the VM, OTP modules,
JIT settings and argument order identical. The driver checks hashes.

```sh
bun tools/simulate.ts bundle "$work/archive" -- \
  --virtual-time 0 --seed 42 -pa "$work" virtual_time race
mv "$work/archive" "$work/moved"
bun tools/simulate.ts replay "$work/moved/trace.json" -- \
  --virtual-time 0 --seed 42 -pa "$work/moved/modules-0" virtual_time race
```

### Control a running module

Follow [controller.ts](compat/virtual_time/controller.ts) for a complete
Bun example. The session starts paused. Await each command before sending
the next and close the session in a finally block.

- `step()` runs one turn. `runUntilIdle()` drains runnable work.
- `advance(24)` moves the clock by 24 ms. Call `runUntilIdle()` to deliver
  expired timers and execute the resulting work.
- `pendingTimers()` reports queue counts and the next deadline in ns.
  Queue entries may include stale timers. `mailboxes()` reports depths for
  up to 128 processes. `kill(pid)` terminates a selected guest process.

The interactive CLI reads commands on stdin. Keep it separate from the
recording driver. The oracle compares generated timer batches to a sorted
model. The application tests check exact clock jumps in interpreter, JIT
and check modes. The cluster test reduces a missing write to a single
delayed packet that reaches a partition.

### Limits

Use trusted guest code. The simulator starts with an empty environment,
uses UTC, refuses guest native library loads and reports low entropy for
strong random bytes. Read the [host input audit](docs/simulation-effects.md)
before relying on deterministic results. This driver provides no sandbox.

Schedule choices stay within eligible peers in the oldest arrival batch,
subject to priority and handoff constraints. The cluster harness runs a
fresh VM per incarnation and routes scripted writes. Live distributed
Erlang and real storage services remain outside these tests.
