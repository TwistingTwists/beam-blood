# Invariants

Thirteen properties that hold after every transition. Code, tests and models refer to them by number. They
are never weakened to make something pass.

## How sure we are

- **Refused**: the compiler does not accept a program that breaks it, within the limits of its checker.
- **Proven in a model**: every reachable state of a finite model was visited. A statement about the design at
  that size, not about the code.
- **Compared**: every step of the model was also made by the real runtime, with the same result.
- **Tested**: written tests and random runs. No difference was found, which is all that says.

[models/](../models/README.md) has sizes, state counts and seeds.

| | Invariant | Refused | Proven in a model | Compared | Tested |
| --- | --- | --- | --- | --- | --- |
| I1 | No actor executes concurrently with itself, or is in the run queue twice | | `sched` | yes | yes |
| I2 | An actor that ended is never runnable | | `sched`, `edges` | yes | yes |
| I3 | A stale address never reaches the slot's next occupant | | `sched` | yes | yes |
| I4 | A payload has exactly one owner | Losing or doubling a `linear` one | `mailbox` | yes | yes |
| I5 | A failed delivery gives the payload back | Ignoring the refusal | `mailbox` | yes | yes |
| I6 | No message is duplicated | Doubling a `linear` one | `mailbox` | yes | yes |
| I7 | Messages from one sender to one receiver keep their order | | `mailbox` | yes | yes |
| I8 | A suspended actor uses no budget | | `sched` | yes | yes |
| I9 | Every runnable actor gets its turn: after at most the turns ahead of it when it joined and one of a preferred actor before each, none longer than the budget | | `sched`, and by liveness checking | yes | yes |
| I10 | Ending an actor reclaims its state, mailbox, edges and slot | Dropping `linear` state or messages | `mailbox`, `sched`, `edges`, and by liveness checking | yes | yes |
| I11 | A monitor fires exactly once, unless cancelled first | | `edges` | yes | yes |
| I12 | A supervisor never restarts beyond its intensity | | `intensity` | yes, and with OTP's own code | yes |
| I13 | Identical inputs give identical traces | Most host access, see ADR [4](decisions/0004-pure-runtime.md) | | | yes |

## Notes

**I3** holds for ever, not until a counter wraps: a slot is retired after its last generation. An address
invented by a guest can name a live actor. That is not a stale address, see ADR
[6](decisions/0006-identity.md).

**I4 to I6** for messages that are not `linear` rest on the runtime being generic: it was checked for a type it
may not drop, and the same code runs for all. A message type that is `Copy` can be duplicated by the
sender, not by the runtime.

**I9** speaks of turns. How long a turn takes is the engine's affair: bounded for guests, up to the author for
native steps. `Context.charge` may exceed a budget for one piece of work that cannot be split, and
`Counters.reductions` shows it.

The models have neither preferred actors nor turns that are passed on. The random runs have both, and so do the written tests. A turn that is
passed on counts as one with that of the actor it came from, and both together keep to one budget.

**I10** is about what the runtime owns. A `Shared` value lives until its last owner lets go. A trap is outside
all of this ([failure model](failure_model.md)).

**I11** with an actor that ends in the same turn as its watcher: the watcher is ending too and is told
nothing.

## What checks them

- `Runtime.audit()` walks every table and compares it with every other. It shares no code with the
  transitions. Tests call it after each step.
- `runtime/*_tests.blood`: one test for each situation, named after its invariant.
- `models/`: four models, conformance, and random runs against an oracle.
- `scripts/mutate.py`: 42 deliberate mistakes in the runtime and the guest engine, one at a time. All are
  noticed: 4 by the compiler, 38 by the tests of the package they are in. It first found gaps in the tests,
  which were filled.
- `models/` has its own: broken designs, wrong models and wrong oracles that must be caught.

## Assumed

1. The Blood compiler, its standard library and `verify` are correct. The compiler is pre-alpha and says that
   its ownership checker has gaps.
2. No native trap happens inside the runtime. The tests met none.
3. One thread.
4. Memory does not run out. Every table is bounded by configuration, but the bound is the user's to choose.
5. What holds in the small holds in the large. The models have three to five actors.
