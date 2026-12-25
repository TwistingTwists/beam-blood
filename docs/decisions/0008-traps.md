# 8. A native trap is a defect of the runtime, never a guest's failure

Accepted.

**Context.** Blood traps on overflow, a bad index, a failed `requires` and exhausted memory. In an executable
that ends the process. In a library, a trap returns to the C caller of an `@export` function. It is
tempting to run each turn behind such a function and call it fault isolation.

**Decision.** Guest errors are found before the native operation that would trap and become values. The export
boundary is kept as an experiment and as a last line of defence for a host. After a trap has crossed it,
the runtime it interrupted is to be abandoned and not resumed.

**Why.** A trap skips `defer` and every drop, so what the interrupted frames owned is lost for good. Worse, it
can stop between two writes that belong together, a message taken from one list and not yet in the
other. The call returns normally afterwards. That it returned is no evidence that the state is sound.
[experiments/](../../experiments/README.md) shows both.

**Consequences.** For guest code this gives what the BEAM gives: a guest cannot crash the machine unless
the machine has a bug. For native actors it does not: their overflow ends the program, as a crash in a NIF
does.
