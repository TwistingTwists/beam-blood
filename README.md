# beam-blood

An experimental BEAM virtual machine and developer tool written in Blood. Run the same compiled Erlang module on Erlang/OTP, the Blood interpreter, and the native JIT compiler, then compare their answers.

**0.3.0 · Experimental** · Blood 0.0.27 · OTP 29 reference · Apache-2.0

## Who is it for?

Erlang and Elixir developers can check whether existing `.beam` files behave the same way on both runtimes. Runtime and compiler developers can inspect instruction execution, test JIT changes, and benchmark workloads against OTP 29.

## Requirements

- A Linux x86-64 machine with glibc or an Apple silicon Mac. See the macOS limitations below.
- Git, curl, tar, Clang, OpenSSL 3 development files, zlib development files, and Python 3.
- Erlang/OTP 29 with `erl` and `erlc` on your path. Keep it installed for the OTP libraries and reference implementation.

## Installation

Clone the repository and install the pinned Blood compiler. The installer verifies the archive checksum and fetches the packages listed in `package.lock`.

```sh
git clone https://github.com/TwistingTwists/beam-blood.git
cd beam-blood
scripts/install-blood.sh
```

## Build instructions

Run these commands from the repository root. Keep the same shell for the remaining steps.

```sh
# macOS with Homebrew OpenSSL 3 only
if [ "$(uname -s)" = Darwin ]; then
  export LIBRARY_PATH="$(brew --prefix openssl@3)/lib:${LIBRARY_PATH:-/usr/lib}"
fi
scripts/blood check
scripts/blood build vm.cli.main -o vm-cli
```

## Run your first module

This quickstart compiles an Erlang function that adds the integers from 1 through 100. Each runtime reads the same `triangular.beam` file.

```sh
work=$(mktemp -d)
cat > "$work/triangular.erl" <<'ERL'
-module(triangular).
-export([start/0]).
start() -> sum(100, 0).
sum(0, Acc) -> Acc;
sum(N, Acc) -> sum(N - 1, Acc + N).
ERL
erlc -o "$work" "$work/triangular.erl"
erl -noshell -pa "$work" -eval 'io:format("~p~n", [triangular:start()]), halt().'
BLOOM_JIT=off ./vm-cli -pa "$work" triangular
BLOOM_JIT=on ./vm-cli -pa "$work" triangular
```

All three runs should return **5050**. The VM prefixes its answer with `result`. A matching answer checks the program. Use the [JIT tests](TESTING.md) to verify that generated machine code actually ran.

## Running tests

```sh
scripts/blood test --timeout=180
VM=./vm-cli python3 compat/jit/hot_paths.py
```

See [Testing and release checks](TESTING.md) for prerequisites, expected output, OTP comparisons and benchmarks.

## Compatibility

The goal is to run existing Erlang and Elixir applications without source changes. Full BEAM and ERTS compatibility is still in progress. To compare behavior with stock OTP 29, run the regression suite against the executable you just built.

```sh
VM="$PWD/vm-cli" BLOOM_JIT=on python3 compat/regressions/run.py
```

## Virtual time and deterministic simulation

Test timeouts without sleeping, explore legal sender orders and replay a
failed run with the same BEAM modules. Start with the [simulation guide](TESTING.md#virtual-time-and-schedule-replay).
This experimental mode supports one scheduler and pure guest code.
See the [milestone tracker](docs/experiments/001-virtual-time-and-deterministic-simulation/tasks/01-2026-12-30-16-13-50-tasks-simulation-roadmap.md) for tested capabilities and remaining work.

## Performance benchmarks

For a first timing comparison, build an optimized executable and run the sequential workloads. Compare the answers before comparing execution times. Use the stock OTP JIT column as the baseline.

```sh
scripts/blood build vm.cli.main --opt 3 --lto full -o vm-cli
BLOOM_EXPERIMENT=native BLOOM_JIT=on VM="$PWD/vm-cli" python3 bench/vm/run.py sequential
```

See all [32 release benchmarks](changelog/0.3.0.md#performance), the [earlier runtime baseline](docs/benchmarks/ba554b1.md) and the [separate AOT experiments](performance%20numbers.md). To reproduce the release comparison with four schedulers, use the [benchmark runner](docs/releases.md#collect-the-release-benchmarks).

## Inside the runtime

| Component | Where to start |
| --- | --- |
| Decode BEAM modules | [Loader](beam/) |
| Execute instructions and manage process state | [VM guide](vm/README.md) |
| Generate machine code | [JIT](vm/jit.blood), [x86-64](vm/x86_64.blood), [ARM64](vm/arm64.blood) |
| Schedule processes across cores | [Scheduler design](docs/scheduler.md) |
| Compare behavior with OTP | [Compatibility fixtures](compat/), [regressions](compat/regressions/) |

The interpreter is the default. The JIT compiles eligible code and hands control back at an unexecuted instruction when it needs the interpreter. Both use the same process state. Set `BLOOM_JIT=check` to check invariants at turn boundaries.

## Known limitations

Some macOS CLI tests crashed and two native tests failed to link during earlier checks. The full Elixir, Phoenix LiveView, and Ash suites remain unverified on this branch. See [known release blockers](TESTING.md#known-release-blockers) before evaluating this preview.

**Distribution is experimental.** Use isolated, trusted test networks. TCP can listen on all interfaces. Read the [distribution limits](BLOOM.md#bloom) before starting a node.

## Changelog

[Release history](CHANGELOG.md) · [0.3.0 changes and benchmarks](changelog/0.3.0.md) · [Work in progress](changelog/unreleased.md)

## Lineage

This project builds on [dl-alexandre/bloom](https://github.com/dl-alexandre/bloom) at `caf1175`. The [original overview](BLOOM.md) and [upstream measurements](PROJECT-GOALS.md) describe Bloom at the revisions cited there. The separate `experiments/aot` branch preserves earlier ahead-of-time compilation and compatibility work based on `1af7d31`. Its results do not establish performance or compatibility on `main`.

Distributed under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for attribution.
