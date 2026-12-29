# beam-blood

An experimental BEAM runtime written in Blood. Compile an Erlang module once, then run the same bytecode on Erlang/OTP, the Blood interpreter and the native JIT.

**Development preview** · Blood 0.0.26 · OTP 29 reference · Apache-2.0

The goal is to run existing Erlang and Elixir applications unchanged and beat OTP 29 JIT on representative workloads. See the [known release blockers](TESTING.md#known-release-blockers). Keep stock OTP installed for its libraries and as the reference implementation.

See [performance numbers](performance%20numbers.md) for the experimental AOT branch’s 17 workloads against OTP 29 JIT, Phoenix throughput and compatibility results. The current `main` branch uses a different compiler.

## Run your first module

Start in the repository root on Apple silicon macOS or x86-64 Linux with glibc. Install Git, curl, tar, Clang, OpenSSL 3 and zlib development libraries, Python 3 and Erlang/OTP 29 with `erlc`. The installer verifies the pinned Blood toolchain and fetches its dependencies.

```sh
# macOS with Homebrew OpenSSL 3 only
if [ "$(uname -s)" = Darwin ]; then
  export LIBRARY_PATH="$(brew --prefix openssl@3)/lib:${LIBRARY_PATH:-/usr/lib}"
fi
scripts/install-blood.sh
scripts/blood check
scripts/blood build vm.cli.main -o vm-cli
```

Compile a small recursive function in a temporary directory.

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

## Test a change

```sh
scripts/blood test
VM=./vm-cli python3 compat/jit/hot_paths.py
```

See [Testing and release checks](TESTING.md) for prerequisites, expected output, OTP comparisons and benchmarks.

## Inside the runtime

| Component | Where to start |
| --- | --- |
| Decode BEAM modules | [Loader](beam/) |
| Execute instructions and manage process state | [VM guide](vm/README.md) |
| Generate machine code | [JIT](vm/jit.blood), [x86-64](vm/x86_64.blood), [ARM64](vm/arm64.blood) |
| Schedule processes across cores | [Scheduler design](docs/scheduler.md) |
| Compare behavior with OTP | [Compatibility fixtures](compat/), [regressions](compat/regressions/) |

The interpreter is the default. The JIT compiles eligible code and hands control back at an unexecuted instruction when it needs the interpreter. Both use the same process state. Set `BLOOM_JIT=check` to check invariants at turn boundaries.

**Distribution is experimental.** Use isolated, trusted test networks. TCP can listen on all interfaces. Read the [distribution limits](BLOOM.md#bloom) before starting a node.

## Lineage

This project builds on [dl-alexandre/bloom](https://github.com/dl-alexandre/bloom) at `caf1175`. The [original overview](BLOOM.md) and [upstream measurements](PROJECT-GOALS.md) describe Bloom at the revisions cited there. The separate `experiments/aot` branch preserves earlier ahead-of-time compilation and compatibility work based on `1af7d31`. Its results do not establish performance or compatibility on `main`.

Distributed under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE) for attribution.
