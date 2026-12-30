# A scripted replication failure across VM instances

Use OTP 29, Bun, GNU timeout and the Blood VM with virtual time enabled.

```sh
VM=./vm-cli bun compat/virtual_time/cluster/run.ts /tmp/minimal-cluster.json
```

The final path is optional. The test writes a reduced replay file there.
To replay a trusted local recording with the same build and JIT mode, run
this from the root of the checkout.

```sh
VM=./vm-cli bun -e 'import { replay } from "./tools/network-simulation.ts"; replay(await Bun.file("/tmp/minimal-cluster.json").json())'
```

Use the exported `simulate`, `replay` and `shrink` functions in
`tools/network-simulation.ts` to change the scenario. Times are in
milliseconds. Write IDs are distinct nonnegative integers. The invariant is
that the final replica contains the required write. The no-fault run must pass.

## Timeline

The sender starts at epoch 1000 and the replica at 2000. Writes 1 through
8 originate every 10 ms. A delay on write 1 causes both 1 and 2 to arrive
at 25 ms in FIFO order. Write 3 is in flight when the replica crashes
at 35 ms. Write 4 arrives during downtime. The replica restarts at 45 ms
with empty volatile state and a new monotonic origin. Its wall clock
now reads 2045. Drop write 5 explicitly. Write 6 arrives 15 ms after
restart. Delay write 7 from 70 to 75 ms, inside a partition lasting from
74 ms up to but excluding 78 ms. Write 8 arrives after recovery.

Replay checks the build, module hashes, guest clocks, write IDs and
scheduler decisions. A deliberate change to the trace must be rejected.
Deletion-based shrinking runs the VMs again after each candidate removal.
For this fixture, only the delay of write 7 and the partition are necessary.
The result is minimal under single-fault deletion.

## Boundary

Each sender and replica incarnation runs in a separate OS process. The
driver reads the sender's emitted records, computes delivery times and
compiles each replica's input tape into the same Erlang fixture. The guest
uses virtual receive timeouts and local messages. A partition drops writes
at send or delivery. A restart discards in-flight writes for the previous
incarnation. Replicas execute sequentially with independent clocks.
The model covers one-way scripted traffic and volatile restarts. Real
distributed Erlang connections, feedback from replicas, disk durability,
OS signal handling and TCP behavior remain untested.
