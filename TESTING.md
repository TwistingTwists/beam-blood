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
