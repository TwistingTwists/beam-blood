# 3. The scheduler and the execution engine meet at one trait

Accepted. Replaces the first design, where the scheduler called `Behavior.step` for each event.

**Context.** The first scheduler took an event from a mailbox and called a step function with it. That
fits actors written in Blood and nothing else: an interpreter needs many instructions per event, and
decides itself when to look at its mailbox.

**Decision.** `Engine.execute(process, context) -> Execution`, one call per turn. The engine is a value the
runtime owns, which gives a VM a home for its modules and atoms. Processes are plain data.
`Execution` has six answers: `Yielded`, `Waiting`, `Completed`, `Raised`, `Exited`, `Fault`.

The budget is in the context and not a parameter, because sending, receiving and collecting garbage
must be able to charge for work.

**Consequences.** `Native` and `guest.Vm` run on the same scheduler. An engine can break fairness by not
paying, and the scheduler can only charge it one reduction so that a run still ends. The engine is a
type parameter, so one runtime has one engine: Blood has no trait objects to mix several. An engine
that wants to contain another must do so with an enum.
