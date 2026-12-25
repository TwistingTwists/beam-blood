# 4. The runtime has no access to the host

Accepted.

**Decision.** `runtime/` and `guest/` declare `caps: []`. The compiler then refuses to provide a clock,
randomness, files, threads or sockets in them. Time enters through `Runtime.advance_clock`, and
everything else as messages.

**Why.** Determinism (I13) becomes something the compiler mostly checks. A failure can be replayed from its
inputs. The benchmark and the tests drive the very same code.

**Two things `caps: []` allows**, seen in `experiments/caps_miss_perf_clock` and `experiments/caps_allow_needs`.
`std.perf.now_ns()` reads a monotonic clock with no `needs` and no capability. That is Blood's design and not a
mistake: `std/perf.blood` says its functions "observe the run rather than external world state, so they are
plain functions". For replay the difference does not matter, since the answer changes from run to run. And a
function in such a package may still declare `needs { std.sys.Clock }` and leave it to its caller to provide
one. This project's rule is stricter than Blood's, so `scripts/purity.sh` refuses both in the source. That is
a text search, not a proof.

**Consequences.** Someone must drive it: the host decides when to run, sets the time and feeds in I/O. An idle
runtime returns `Idle` and does not sleep. Timers are missing from 0.1; they will be a queue ordered by
logical time, with the host asking when the next one is due.

**What it does not give.** This is a compile-time property of this package's source. It says nothing about
native code the host links in, and it is not a sandbox: the operating system enforces nothing here.
