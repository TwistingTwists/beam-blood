# 7. Monitors and ownership are one kind of edge, and supervision is a library

Accepted.

**Decision.** An edge says that `watcher` hears of `target`'s end, and with `owns` set, that `target` ends when
`watcher` does. `Supervisor` is built on `spawn_owned` and `Down`, outside the trusted core. Its decision
function is pure.

**Why.** One list to maintain, one place where "exactly once" (I11) is decided, and a supervisor that is
itself an ordinary actor that can be supervised. A pure decision function can be checked exhaustively.

**Consequences.** If a supervisor fails, its children end, because the core does that and not because the
supervisor's code had a chance to. **Not Erlang's links.** Those are symmetric, carry any reason, and can
be trapped. They need their own mechanism when a BEAM engine arrives. An ownership edge is not a step
toward them.
