# 13. OTP boots unchanged, and the host answers for the operating system

Accepted, December 2026. Follows from ADR [11](0011-replace-the-runtime-of-erlang.md) and ADR [4](0004-pure-runtime.md).

**Context.** Stage 0.2 ran single modules: one function was called, and what it needed was loaded. A real Erlang system starts
differently. `erl` is a small C program, `erlexec`, that sorts the command line and starts the emulator. The emulator holds about twenty
modules of its own, starts a few processes with them, and the first of these, `init`, reads a boot script and starts everything else.
Between those modules and the operating system lie about 900 functions in C. Some belong to the language, such as `ets:insert/2`.
Others are libraries that happen to be linked into the emulator: `prim_file`, `prim_tty`, `zlib`, `re`, `prim_socket`.

**Decision.** This VM takes the place of the emulator, `beam.smp`, and of nothing else.

1. **Everything that is Erlang code in OTP stays OTP's**, down to `init`, `erl_prim_loader` and the code purger. They are read from
   the installation. No module is replaced, patched or left out, and the boot script is OTP's own.
2. **The command line is the emulator's.** `erlexec` can start this VM with the same arguments and environment.
3. **The engine has the C functions, the host has the system.** A function such as `prim_file:read_nif/2` checks its arguments and what
   the caller may do inside the engine, then asks the host in plain data: read so many bytes of this file. The host makes one system call
   and answers with bytes or with the name of an error. The engine makes the term. So `vm` keeps `caps: []` and has no `Unsafe`,
   and `vm/cli` knows no terms.
4. **A library that has a standard of its own is used, not rewritten**, if programs can see its exact output. Compressed data comes from
   the system's `zlib`, which OTP links on this system, too. `zstd`, new in OTP 28, is the same with one difference: OTP carries a copy of
   that library inside the emulator, and macOS has none. So this VM opens an installed `libzstd` when the module `zstd` is loaded
   (stage 3 of 0.4: `vm/nif/zstd.c`). Without one, loading the module fails and says why. Two versions of the library may compress the same data to
   different bytes, and each can read what the other wrote.
5. **What nothing refers to any more is ended by its owner.** Open files, compressed streams, compiled patterns and counters are
   *resources*: entries in the table of long binaries, with the same count. When the last reference goes, in a heap, a message or a table,
   the engine tells the host to close what is behind it. Native libraries will get their resources from the same table.

## What it amounts to

A process waits while the host works, like one that waits for a message. Other processes go on. A question to the host costs a turn of the
scheduler, a few microseconds. That is why reading a file goes through it and looking into a table does not.

The host makes system calls one at a time, on the same thread. A slow disk therefore still stops everybody, where the BEAM has threads for
it. Stage 0.5 brings threads.

## How it was checked

- [`compat/otp/boot.py`](../../compat/otp/boot.py) has OTP's `erlexec` start 50 small programs twice, once with OTP's `beam.smp` and once with
  this VM in its place, and compares output, error output and exit status. They ask which processes, applications and tables there are,
  use files, `logger`, `gen_server`, code loading and the standard input, crash in several ways, and stop.
- AtomVM's 27 library tests run on OTP's own libraries in the system that has booted.
- Both with OTP 28 and OTP 29, with garbage collected at every chance, and with turns of 7 reductions.

## Alternatives considered

- *A small `kernel` of our own*, as AtomVM has. It starts faster and needs fewer functions. But then a program does not run on OTP, it runs on
  something that looks like it, and each difference is ours to find.
- *Files and terminals inside the engine.* One step less per call. It would give up the property that the engine can be tested, and run
  again step by step, without a system around it.
- *Compression written in Blood.* The same data can be compressed in many ways. Programs compare the bytes, and OTP's come from this library.

**Consequences.** The list of functions is OTP's and changes with each release. `compat/otp/functions.py` counts what is missing. And the
system-dependent half, `vm/cli/files.blood`, is written for macOS on arm64 so far. Another system needs its own.
