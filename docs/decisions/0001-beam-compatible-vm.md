# 1. The long-term objective is a BEAM-compatible virtual machine in Blood

Accepted.

**Context.** The project began as a new actor runtime inspired by the BEAM. Its owner then set the
direction: a VM that eventually runs unmodified Erlang, Elixir and Phoenix.

**Decision.** Every design choice is judged by whether a BEAM engine could use it. Official Erlang/OTP is
the reference for behaviour, through differential tests and not through reading. No document or output
says "BEAM-compatible" about anything that has not been seen to run unmodified `.beam` files.

Milestone 0.1 keeps its scope: no BEAM interpreter, no compiler, no distribution.

**Alternative considered.** Compiling Erlang or Elixir to native code through Blood. It cannot reach the
goal. A test suite started with `mix test` compiles modules and loads them while it runs, and so does
much of the Elixir toolchain. A closed-world native program has no way to run code that did not exist
when it was built. An interpreter does. Native compilation can come later as a faster engine for code
known ahead of time.

**Consequences.** One process type and one term type for all guest code. Behaviour from loaded
instructions. Dynamic loading and code replacement designed in from the start. Speed below the BEAM's
JIT must be expected for guest code, see the feasibility document.
