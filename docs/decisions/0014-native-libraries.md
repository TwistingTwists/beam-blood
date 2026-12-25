# 14. Native libraries run unmodified, on a stack of their own

Accepted, December 2026. Follows from ADR [13](0013-otp-boots-unchanged.md), ADR [9](0009-offsets.md) and ADR [4](0004-pure-runtime.md).

**Context.** Erlang programs load machine code. `crypto`, `asn1`, database drivers and many packages come with libraries that were made for
the BEAM and its header `erl_nif.h`. "Unmodified" has to hold for them as well: the same file, not one compiled again for this VM. Such a library
expects four things that this VM did not have:

- 180 C functions with fixed names, found in the program that loads it.
- Terms that are one word each, and that it can keep in variables that nobody else knows of.
- Addresses of binaries and of its own objects that stay the same while it uses them, and some for as long as it lives.
- To be called like any function, and to call back whenever it likes, also from threads that it started itself.

Terms here are offsets into heaps that grow and move (ADR 9). And the engine is safe code without host access, which nothing in C should be able
to enter in the middle of something.

**Decision.**

1. **The interface has a half in C, `vm/nif`, and the engine keeps `caps: []`.** The engine names what it needs as a service, `Gate`, and
   the host gives it one for the length of a turn. A host without a gate cannot load libraries, and nothing else changes for it. The
   tests of the engine have none.
2. **A native function runs on a second stack.** Calling it is an ordinary call into that stack. When the function needs the engine, for example
   to compare two terms or to look into a map, it writes down a question and switches back. The engine answers with ordinary Blood code and
   switches forth again. So nothing in C ever calls Blood. A library that leaves by a jump, or that uses more stack than there is, harms its
   own stack.
3. **A library reads terms itself and never writes to a heap.** While it runs, the heap it was called with stands still, and the C half may
   read it. What the library makes is collected on the side, with the offsets that it will have, and appended once it returns or asks.
   110 of the 180 functions never ask anything, and others do so only now and then.
4. **A term as a library sees it says where it lives.** The word holds the number of its environment beside the offset, because some
   functions, such as `enif_is_identical` and `enif_compare`, get no environment. Its lowest bits are changed so that no term is 0 and
   that atoms are odd: OTP's `crypto` relies on the second without saying so.
5. **What has to stay in place lies outside of the heaps.** Binaries of 256 bytes and more are entries in a table of their own and do
   not move. The objects of `enif_alloc_resource` are memory of the C half, and the same table counts who still refers to them, as it does for
   open files. A library that asks for the address of a short binary gets that of a copy, which lasts as long as the interface promises:
   until the call returns. A short binary that it makes is written there, too, and copied into the heap afterwards.
6. **Other threads wait their turn.** A thread of a library that sends a message or needs the engine for something else puts its question
   into a queue. The engine looks there between two turns, or while a library waits for something. No lock protects the engine, since nobody else gets in.

## What was found on the way

- **The first version of a call took 8.7 times as long as on the BEAM without JIT.** It switched stacks like two coroutines do, with a jump.
  A processor foresees where functions return to by the calls it has seen, and after such a jump it is wrong each time. As a nested call it is
  right again.
- **Clocks stood still during a turn.** A program that measured something short got 0. Now a function that wants the time makes the turn step
  out for a moment, the host looks, and the call starts over. For eight functions that was written down and had no effect, because they were not
  there yet when it was: `send_after` after a long call went off up to 40 milliseconds too early. It was found at the end of stage 4, by a
  question that a benchmark had raised. A name that does not exist now stops the program.
- **Waiting was too coarse.** `poll` counts milliseconds, and the system may add some of its own. The host now waits with a timer that asks for
  precision: `receive after 10` took 10.05 milliseconds here, and 11.01 on the BEAM. That was too precise. A time on the BEAM begins with the next
  millisecond of its clock, and programs that wait for one millisecond a few times rely on what that adds. Since 0.4 it is 11.00 here, too.

## How it was checked

- [`native.c`](../../compat/otp/native.c) and [`renewed.c`](../../compat/otp/renewed.c) call every function of the interface.
  [`native.erl`](../../compat/otp/native.erl) gives them random terms, also wrong ones, on OTP and
  here, and the same library file is loaded on both sides. 61,026 lines of answers for each release, and none is different, also with a
  collection at every chance and with turns of 7 reductions.
- [`layout.c`](../../compat/otp/layout.c) prints sizes and offsets of all structures, once with OTP's header and once with the one here.
- OTP's own `crypto` and `asn1` load as they are installed and give OTP's answers: 120,000 generated calls for each release, none different.

## Alternatives considered

- *Real pointers for terms*, as the BEAM has. A library would be simple to serve. But then every heap would need fixed addresses and a
  collector that knows of pointers in C, and the engine would be `Unsafe` throughout (ADR 9).
- *Calling back into the engine from C.* Fewer steps for each question. A function of the library could then find the engine in the middle of
  something, with its state borrowed. Blood cannot check that, and a trap in there would have to pass through frames of C.
- *A process of its own for each library.* A crash there would harm nobody. But libraries share memory with their caller by design: large
  binaries would have to be copied, and each call would take microseconds.
- *A header of our own and compiling again.* Most packages could follow. Those that come as finished files could not, and "unmodified" would
  no longer be true.

**Consequences.**

- **A library can still bring everything down**, as on the BEAM. It is machine code in the same address space.
- **The program has to show 180 names** to what it loads. On macOS that happens by itself. On Linux the program has to be linked with
  `-export_dynamic`, which Blood's package file does not accept yet. The code for x86-64 and for Linux exists and has not been run.
- **Known differences.** `enif_make_resource_binary` copies the bytes instead of referring to them. `enif_term_size` counts less than OTP 29
  for terms with binaries that a library made. Functions marked as *dirty* run on the only thread there is, and everybody waits. That
  changes with stage 0.5.
- **A call with one integer costs 3.5 times** what it costs on the BEAM without JIT, and 2 was the limit. The call itself is not the
  reason: the loop around it costs more here than the limit leaves for both ([numbers](../../vm/README.md#built-in-libraries)).
