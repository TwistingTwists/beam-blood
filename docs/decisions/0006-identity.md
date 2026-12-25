# 6. An address is a generation and a slot, and a slot can be used up

Accepted.

**Decision.** `Pid` is 64 bits: 32 of generation, 32 of slot. Ending an actor increases the generation. A slot
at its last generation is retired and never used again. Monitor references work the same way.

**Why not a counter.** A map from a 64-bit counter to a slot costs a lookup on every send. **Why not
`std.SlotMap`.** Its generation is 32 bits too, and passing the end of it is a trap. For a runtime, that is
a crash after enough churn on one slot. Retiring loses 40 bytes instead.

**The BEAM** reuses process identifiers after they wrap around, so a stale one can reach a stranger. Here it
cannot.

**Guests can forge addresses.** `Pid.from_raw` accepts any word, because a guest keeps addresses in its own
heap and Erlang has `list_to_pid`. A forged address can reach a live actor. For `Native` actors that do
not call `from_raw`, holding a `Pid` remains the only way to send. That is a convention with one function
to search for. Blood has no way to give a function to one package and hide it from another.
