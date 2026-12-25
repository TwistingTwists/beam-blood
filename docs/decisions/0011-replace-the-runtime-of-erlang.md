# 11. The goal is a full replacement for the BEAM and ERTS

Accepted, December 2026. Extends ADR [1](0001-beam-compatible-vm.md) and sets the order of work after milestone 0.2. ADR
[2](0002-final-acceptance-test.md) and [10](0010-atomvm-parity.md) stay as they are.

**Context.** ADR 1 asked for a VM that runs unmodified Erlang, Elixir and Phoenix, and ADR 2 for one application as its
proof. Read together they allow a shortcut: make that one application run, or run faster, and call it done. The project's
owner has ruled that out. This is a wholesale replacement of what Erlang runs on.

**Decision.** The project replaces the BEAM and ERTS, the runtime system under Erlang, as a whole: everything of an Erlang/OTP
installation that is written in C, C++ or assembler, for everyone who has `.beam` files.

| Part of the project | Not part of it |
| --- | --- |
| Loading and running `.beam` files, garbage collection, processes, signals, timers | The Erlang and Elixir compilers, `kernel`, `stdlib` and all other applications. They are `.beam` files and run unmodified |
| Every built-in function that OTP's own modules import | |
| The C interfaces for native code, `erl_nif` and the older `erl_driver`, so that libraries compiled for the BEAM load unmodified. OTP's `crypto` is one | Rewriting those libraries |
| Ports, files, sockets, ETS, distribution | |
| Several cores, and a compiler for code that runs often | |
| Tracing, introspection, and what `erl` accepts on its command line | |

**Out of scope: anything that helps one application only.** Replacing parts of an application by native functions written in Blood is
the example that led to this record. It may be worth doing. It does not belong in this repository, and a result from it is
not progress here.

**The final test stays**: the unmodified application of ADR 2 boots and passes its own suite. It is a test and not the specification.
Before it come the suites that others wrote for Erlang: AtomVM's, then the emulator's own in OTP, then Elixir's. If one of those
finds a difference that the application would never notice, it still counts.

**Working rule: effort is not difficulty.** That something is a lot of work is no reason to cut its scope, to call it infeasible or
to settle for a part of it. Only a measured blocker is: a gate that fails, a benchmark that misses its mark, or something that
cannot be done in Blood, with the evidence for it in [`experiments/`](../../experiments). Whoever leaves something out writes
down which of the three it was. "Not yet" is an answer only together with the stage that will do it. And every stage is a step
to the full replacement: what does not lead there is a side project, however good.

**Every stage ends at a gate.** The same programs run here, on the BEAM with its JIT and on the BEAM without it. They measure

- processes: starting and ending one, in a row and by the hundred thousand, and the memory one takes,
- messages: between two processes, around a ring, many senders to one receiver, small and large,
- and sequential code, as [stage 1](../../vm/README.md#speed) did.

A gate is passed when all of this is measured and published, the slow results included, and when nothing became more than 10%
slower than at the gate before without a written reason. What the ratios have to be is a decision for each gate. It is made before
the measurement, not after. For 0.2 the project's owner has set at most 2 times the BEAM without JIT for processes and messages, and at
most 4 times for sequential code. **These two limits are for 0.2 only. The full replacement has to beat the BEAM with its JIT.**

**Alternatives considered.**

- *A faster engine for one application, on top of the BEAM.* Useful sooner. It leaves the BEAM where it is.
- *Compatibility with a subset, as AtomVM has it.* Milestone 0.2 is that. As a goal it would mean that a program has to be
  checked before it can be moved.
- *A fork of the BEAM with parts replaced.* Every step would run all of Erlang from the first day. But terms, heaps and
  schedulers are one design in C, and the question of this project is what ownership does for exactly that part.

**Consequences.**

- Several cores are a stage of their own and no longer "kept possible". From now on no structure may be added that only one
  thread could use, see ADR [12](0012-one-scheduler-per-core.md).
- The interface for native functions comes early, before ports and sockets. Much of OTP is behind it, and it decides what a term
  has to look like from the outside.
- Ahead-of-time compilation enters the plan as a second tier, beside the interpreter and never instead of it. ADR 1's reason
  stands: code that did not exist when the VM was built has to run.
- Differences from the BEAM that a program can see are bugs, unless Erlang's documentation leaves them open. Some of those in
  [`vm/README.md`](../../vm/README.md#what-is-different-from-the-beam) are not left open. `erlang:phash2/1,2` was one, until 0.2 ended.
