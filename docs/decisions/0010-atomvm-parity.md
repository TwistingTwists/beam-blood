# 10. Milestone 0.2 is parity with AtomVM, measured with AtomVM's own tests

Accepted, December 2026.

**Context.** Between a runtime that executes no BEAM code and an unmodified Phoenix application lies too much for one
step. [AtomVM](https://github.com/atomvm/AtomVM) is an independent virtual machine, written in C for
microcontrollers, that runs unmodified `.beam` files with a small part of OTP. It has drawn a line that is known to work, and
it has tests that run on itself and on Erlang/OTP.

**Decision.** The guest engine is to run every BEAM module that AtomVM can run. What that means is counted, at AtomVM
commit `3a9ea46b8cf28066caf126c46119dc58f950de5f` of 28 September 2026 and with the scripts in
[compat/atomvm](../../compat/atomvm/README.md):

**0.2 is reached when 485 of 485 tests give the same result here as on AtomVM and on official Erlang/OTP.**

| | Tests | Of | Left out |
| --- | ---: | ---: | --- |
| Modules that need only the VM | 458 | 479 | 13 that AtomVM itself does not run on OTP, so there is nothing to compare. 8 that need a cryptography library |
| Library tests, on AtomVM's libraries | 27 | 41 | 9 need a network, 4 hardware or a serial line. 1, in Elixir, fails with official Elixir |

The same `.beam` files run on all sides. The vm tests count twice, compiled by OTP 28 and by OTP 29. A native trap is a failure,
whatever the result.

Their verdict is one integer or `ok`, which is coarse. So there is a second condition: OTP's own `lists`, `maps`, `string`,
`binary`, `gb_trees`, `gb_sets`, `orddict`, `queue`, `rand` and `base64`, unmodified, show no difference from `erl` over at
least 100,000 generated calls, class and reason of exceptions included.

**Where AtomVM and OTP differ, OTP is right.** AtomVM stops at integers of 256 bits and at binaries of whole bytes, and reports
some errors with less detail. This VM follows OTP, and `erlang:system_info(machine)` answers `"BEAM"`, so tests that ask take
OTP's branch. Parity is about which modules run, not about sharing AtomVM's limits.

The library tests are the exception, because AtomVM's libraries are not OTP's and the tests know it. Each runs twice, once with the
answer `"BEAM"` and once with AtomVM's `"ATOM"`, and has to pass both times. Three have only one side that fits
([which and why](../../compat/atomvm/README.md#how-the-library-tests-run)).

**Alternatives considered.** Sequential code only, the earlier plan for 0.2: kept as the first stage, 377 of the 458 tests
need neither processes nor ports nor code loading. OTP's own test suites: they need `common_test`, files and most
of `kernel` before the first case runs.

**Reached** in December 2026: [485 of 485](../../compat/atomvm/README.md#how-far-this-project-is), and no difference in
[266,200 calls](../../vm/README.md#result) of the ten modules.

**Consequences.** Links, exit signals, selective receive, timers and names move from 0.3 into 0.2. AtomVM is a yardstick:
nothing is copied from it, and its source is read only to count. The commit is pinned, so the bar does not move. A newer
one is a decision and a new count.
