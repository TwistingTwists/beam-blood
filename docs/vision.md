# Vision

## The question

Erlang's actor model has kept telephone switches, messaging systems and web applications running for
decades. Its guarantees come from the BEAM, a virtual machine: isolated heaps, preemption by counting
reductions, links and supervisors, code replacement. It pays for them with copying, a runtime type
check on nearly everything, and a large trusted core in C.

> Can compile-time ownership, typed effects, native execution and explicit resource management improve
> the actor model while preserving its strongest operational guarantees?

Blood is a systems language with ownership without a garbage collector, `linear` values, typed effects
(`needs`) and typed failures (`fails`). It is before its first stable release. This project uses it to
find out, by building and measuring, not by arguing.

## The goal

**A full replacement for the BEAM and ERTS, the runtime system under Erlang, written in Blood.** Everything of Erlang/OTP that is C
today, for every program that exists as `.beam` files. ADR [11](decisions/0011-replace-the-runtime-of-erlang.md) says what
belongs to it and what does not.

The final test is one specific thing: an unmodified checkout of a large production
Phoenix application boots on it and passes its own test suite. No source change, no recompilation by a
special compiler, no list of exceptions. ADR [2](decisions/0002-final-acceptance-test.md) defines the test.

Before that come the test suites that others wrote for Erlang, in the [roadmap](roadmap.md). Unmodified modules compiled by `erlc`
run here today, as far as [`vm/README.md`](../vm/README.md) shows. The word "compatible" is not used for more than that.

## What should come out better, and how we would know

These are hypotheses. Each has a way to be proven wrong.

| Hypothesis | Tested by | Status |
| --- | --- | --- |
| Losing a message can be made a compile error, inside the runtime too | `linear` messages, `scripts/mutate.py` | Holds for what ownership can express, see [memory model](memory_model.md) |
| Moving a large message costs the same as moving a small one | `bench/`, large messages | Holds: 23.5 ns for 24 KB and for 240 KB. The BEAM has it too, for binaries and literals ([results](benchmark_methodology.md)) |
| Actors without a stack or a private heap are smaller | `bench/`, memory per idle actor | Holds: 88 B against 2,618 B at 100k. With a heap, as guests have, 254 B |
| Native execution keeps the BEAM's guarantees | `bench/`, fairness | **Fails for one of them**: a native step cannot be interrupted, and delays all others for as long as it runs. Guests can be |
| A runtime without host access is deterministic by construction | `caps: []`, trace comparison | Mostly: Blood lets any code time itself, so a script checks for that, see ADR [4](decisions/0004-pure-runtime.md) |
| Typed failures replace crashes as the way an actor ends | Tests, `experiments/` | Holds for detected errors, not for traps ([failure model](failure_model.md)) |
| A small core can be checked exhaustively in the small | `models/` | See [invariants](invariants.md) |

## What must not be lost

From the BEAM, in this order:

1. One actor's failure never damages another.
2. No actor can keep the others from running.
3. Whoever needs to know that an actor ended is told, exactly once.
4. Ending an actor frees everything it had.
5. Code can be replaced while the system runs.

Speed comes after these. A faster runtime that gives one up is a different project.

## How we work

Small milestones, each of which leaves something that runs. A claim needs a test, a model or a
measurement that someone else can repeat. A limitation of Blood is a result and is written down in
[feasibility](blood_feasibility.md), next to the smallest program that shows it. [AGENTS.md](../AGENTS.md)
has the rules.
