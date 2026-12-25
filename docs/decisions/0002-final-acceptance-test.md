# 2. Running an unmodified production application is the final acceptance test

Accepted.

**Context.** "BEAM-compatible" needs a definition that cannot be argued with. A large production
application uses parts of OTP that no list would think of.

**Decision.** The test is one large Elixir and Phoenix application that is in production. It is private, so nothing here names it or
says more about it than the test needs. It passes when an unmodified checkout of it

1. boots on this runtime, with its supervision tree up and its endpoint answering, and
2. passes its own test suite,

with no change to its source, its configuration or its dependencies' source. The reference run is the
same commit on official Erlang/OTP with the same Elixir. A test that fails there too does not count. So
the reference is a list of results, one for each test, and passing means the same list.

Native code counts as the runtime's problem: if a dependency ships a NIF, the runtime must load it or
provide the same functions itself.

**Consequences.** This is an acceptance test, not a plan. It says nothing about the order of work, and 0.1
is unaffected by it. The [roadmap](../roadmap.md) ranks milestones by which gap to this test they
close. The gaps are listed in [feasibility](../blood_feasibility.md). It rules out source translation
and ahead-of-time compilation as the main route (ADR 1).
