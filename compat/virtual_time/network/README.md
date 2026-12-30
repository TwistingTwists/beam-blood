# Lost acknowledgement during a partition

Run `VM=./vm-cli bun compat/virtual_time/network/run.ts` with OTP 29, Bun
and GNU timeout on PATH. Two Erlang processes represent a client and
server in one VM. A third process routes packets. All drops and delays
are part of the test model. This exercises local BEAM scheduling and
timers. Real distributed Erlang connections and TCP remain untested.

A debit reaches the server at 20 ms. A partition at 30 ms drops the
acknowledgement at 40 ms and the first retry at 50 ms. The link heals
at 80 ms. The second retry reaches the server at 120 ms and the client
gets its acknowledgement at 140 ms. Every attempt uses operation ID 42.

The runner checks the entire delivery timeline. It requires a duplicate
debit to trip the guest assertion in `unsafe_retry/0`, then requires
`idempotent_retry/0` to apply the debit once. It repeats both policies
across three scheduler seeds in interpreter, JIT and checked JIT modes.
