# AtomVM as a yardstick

Milestone 0.2 is to run what AtomVM runs (ADR [10](../../docs/decisions/0010-atomvm-parity.md)). These scripts count what that
is, and how much of it [`vm/`](../../vm) does.

```sh
compat/atomvm/setup.sh       # fetches AtomVM at the pinned commit and builds it in .cache/, a minute or two
compat/atomvm/measure.py     # its tests on AtomVM and on the OTP on PATH, about 70 s
compat/atomvm/coverage.py    # its opcodes and built-in functions against OTP's and Elixir's, 5 s; needs OTP 29
compat/atomvm/run.py         # its tests on this project's VM, ten seconds
```

The two in the middle compare with the files beside them and fail on a difference. `--update` writes the files instead. The last
one compares with what the tests answered on OTP.

## How far this project is

| Stage | Tests | Answer as on OTP |
| --- | ---: | ---: |
| 1. Sequential | 377 | **377**, compiled by OTP 28.5 and by OTP 29.1.2 |
| 2. Processes, code loading, a port | 81 | **81**, compiled by OTP 28.5 and by OTP 29.1.2 |
| 3. Its libraries | 27 | **27**, with the `erlang` module of OTP 28.5 and of OTP 29.1.2 |
| **All of 0.2** | **485** | **485** |

### How the library tests run

They run on AtomVM's own libraries, as AtomVM's build makes them. OTP supplies two modules, `erlang` and `erts_internal`, which belong
to the VM.

- **Many of these tests ask which machine they are on** and then expect what that one does. So each runs twice: once told `"BEAM"`,
  once told `"ATOM"`, as AtomVM calls itself. Both have to pass.
- **Three have only one side that fits.** As AtomVM, `test_string` wants an integer of 80 digits to be refused, because AtomVM has none
  above 256 bits. This VM has them, so it runs as a BEAM. As a BEAM, `test_os` and `test_maps` want what OTP's libraries do and
  AtomVM's do not: `os:type/0`, and an error for a map that is none. They run as AtomVM.
- **17 functions exist only for these libraries**, such as `lists:flatten/1` and `base64:encode/1`. AtomVM has them in C, and its
  libraries call them. OTP has them in Erlang, so with OTP's libraries this VM does not offer them. They are in
  [`vm/atomvm.blood`](../../vm/atomvm.blood), and the option `--atomvm` turns them on.

### On OTP's own libraries

`LIBRARIES=otp compat/atomvm/run.py` runs the same tests on the libraries of the installation, in a system that has booted as `erl` boots
it. That is more than 0.2 asked for and is the bar for the first stage of 0.3. **27 of 27 pass**, with OTP 28 and OTP 29, also with
turns of 7 reductions, and 26 of 26 with garbage collected at every chance: `test_process_info` compares sizes of heaps, which are always
the smallest then. `ERL=erl` runs them on the BEAM in the same way, for control: 27 of 27.

## What the yardstick is

AtomVM `3a9ea46b8c`, interpreter only, with MbedTLS 3.6.5. macOS 27.2.1 on arm64. December 2026.

**Tests.** Every entry ran on AtomVM and on OTP. The results with OTP 28.5 and with OTP 29.1.2 are the same, line for line.

| | Entries | In 0.2 | Outside |
| --- | ---: | ---: | --- |
| `vm`: the table in AtomVM's `tests/test.c` | 479 | **458** | 13 marked as not for OTP, 8 cryptography |
| `library`: its tests of `estdlib`, `etest`, `alisp` and Elixir | 41 | **27** | 9 network, 4 hardware, 1 fails with official Elixir |

On all 458 and 27, AtomVM and OTP agree with each other and with the value the test expects. Of the 458, 377 are sequential;
the others start processes, load code or open a port, which is only ever an `echo`.

**Opcodes.** AtomVM implements 142. Of the 123 found in the 1768 modules of OTP 29.1.2 and Elixir 1.20.5 it has **121**. The
missing ones are `on_load` and the test for the native records of OTP 29. The 458 tests use 124, five of them in no file of
OTP and Elixir.

**Built-in functions.** Those 1768 modules import 469 functions that the emulator itself provides:

| In AtomVM | Functions | |
| --- | ---: | --- |
| Native | 210 | |
| In its Erlang libraries | 20 | |
| Absent | **239** | 71 of `erlang`, 66 of `erts_internal`, 32 of `ets`, 10 of `erts_debug`, 8 of `re`, 8 of `records`, 44 others |

The 458 tests import 257 functions from outside themselves. That was the list to implement: `builtins.tsv`, last column.

So AtomVM shows that nearly all *instructions* are needed to run anything, and only half of the *functions*.

## Files

| File | What |
| --- | --- |
| `results-otp28.tsv`, `results-otp29.tsv` | Each test: expected value, result on AtomVM and on OTP, what it needs, whether it is in 0.2 |
| `builtins.tsv` | Each function: where AtomVM has it, how many modules of OTP and Elixir import it, how many tests of 0.2 |

## What this does not show

- A test's verdict is one integer or `ok`. Two machines can agree on it and differ elsewhere.
- "Imports" is not "calls". A function reached through `apply` is not counted, and one that is imported may never run.
- `erlang:is_builtin/3` decides what a built-in function is. NIF libraries such as `crypto` and `zlib` do not count as such.
- The library tests run on AtomVM and here with AtomVM's libraries, and on OTP with OTP's.
- Entries outside of 0.2 are listed with the reason. The network and hardware ones are not run.
