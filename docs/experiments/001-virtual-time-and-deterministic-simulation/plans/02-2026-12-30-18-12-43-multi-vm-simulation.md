---
title: "Deterministic simulation across BEAM VMs"
type: plan
topic: "virtual-time-and-deterministic-simulation"
status: proposed
created: "2026-12-30 18:12 UTC"
spec: "02"
---

# Deterministic simulation across BEAM VMs

Run a client and replicas as independent BEAM guests. Let a test choose
when packets arrive, a node crashes or a partition heals. When an assertion
fails, save a smaller scenario that reproduces the same failure.

## Starting point

At v0.4.0 (59a7775), tools/beam-session.ts controls one live CLI process.
tools/network-simulation.ts scripts writes across fresh VM incarnations.
Keep compat/virtual_time/cluster/run.ts as the regression for missing write 7.
The next step is to let running guests generate traffic during the simulation.

This extends item 18 of the first simulation roadmap. Reuse single-VM
clock, replay and reduction tests. Coordinate divergence inspection and
legal scheduling choices with items 10 and 11. The existing application
integration work in item 19 stays separate. Release timing is open.

## First test and clock rules

Start two paused sessions with different wall epochs at simulation time zero.
A waits for a 10 ms timeout. B has runnable work and schedules a 5 ms timer.
Drain the current work before choosing a deadline. Both sessions must reach
5 ms together and B must run before A times out. Reverse session creation
order and repeat. A permanently runnable B must exhaust the turn budget
without advancing either clock.

1. At time T, collect runnable guests, expired timers, due packets and
   scripted actions. Choose one legal action and refresh state after it.
   Preserve guest priorities and per-sender signal order. Break ties in
   stable node order by default and record seeded alternatives.
2. Only when no work is ready, pick the earliest live deadline or external
   event across all nodes. Convert local elapsed deadlines to cluster time
   using the incarnation start time. Wall epochs never enter the comparison.
3. Validate the delta for every guest before advancing any. Advance all
   live clocks without delivery, then resume selection. Abort on partial
   controller failure. Add exact nanosecond stepping before testing sub-ms
   deadlines. Never round a deadline down or skip it.
4. Distinguish completion, blocked guests, exhausted budgets and a real
   watchdog timeout. Report the last actions on zero progress.

Midgard 43bae7b, libbeam/core/executor.c, advance_idle_virtual_world,
provides the engine-wide idle check. The shared timeline and minimum across
network events and guest deadlines are proposed here.

## Delivery order and acceptance

| Stage | Change | Evidence required |
| --- | --- | --- |
| 1. Coordinator | Drive paused CLI sessions from Bun. Expose the next live receive or timer deadline and due work. | Pass the first test, a cancelled deadline, a simultaneous expiry and a blocked cluster against an independent event model. |
| 2. Messaging | Expose registered names and bind peers explicitly. Copy encoded terms through a controlled transport. Deliver through signals. | A reply at 5 ms cancels A's 10 ms timeout. At 10 ms explore both legal outcomes. Reject unknown names and stale incarnations. |
| 3. Faults and recovery | Script delay, loss, partition, healing, crash and restart. Define volatile and persisted state separately. Cover links and monitors over the modeled transport. | Reproduce missing write 7, verify idempotent retries and one monitor notification per failure. In a three-node election check at most one leader per term and convergence after healing under fair delivery. |
| 4. Replay and reduction | Record the decisions below. Remove writes, faults and delays while preserving the assertion identity. | Repeat a fixed seed 100 times, replay the minimized failure, reject a corrupted trace at the first divergence and pass a fault-free control. |
| 5. Embedded isolates | Host multiple independent VM instances in one Blood process. Expose create, step, next deadline, advance, send, inspect and close. Keep the CLI adapter as a reference. | Compare guest results with separate processes. Reuse names across isolates, restart one and verify the other's timers, environment, mailboxes and state survive unchanged. |
| 6. Resource budgets | Bound memory, work, queued bytes and message sizes per isolate. Charge before admission and release on teardown. Document unaccounted allocations. | Test below, at and above each limit. An exhausted isolate reports the limit and leaves its peer runnable. |
| 7. WebAssembly feasibility | Probe a threadless build with an explicit host event loop. Document toolchain and host imports. | Run the two-guest timer example and compare its trace, or save the smallest failing build and the missing capability for follow-up. |

## Replay contract and boundaries

Record VM and module hashes, initial epochs, budgets, seed, topology,
incarnation IDs, eligible actions, selected guest turns, clock jumps, packet
IDs, fault decisions and assertion outcomes. Order events independently of
host response timing. Reject mismatched inputs before execution. Recompute
eligibility during replay and report the first mismatch with pending timers
and packets. Never accept a crash or watchdog expiry as the target assertion.

Keep time, I/O and seeded choices in the host. Use runtime/context.blood
for process transitions. Keep actor.Engine unchanged. Guest state must
never contain pointers into a peer heap. Preserve ordinary CLI defaults.
Use trusted guests and the restrictions in docs/simulation-effects.md.
Model results cover the scripted transport only. Verify live Erlang
distribution separately before making compatibility claims.

Use Midgard's libbeam/README.md and libbeam/tests/tests/engine.rs as
references for isolation, embedding and tests. Implement the behavior in
Blood. Check file provenance and retain applicable notices for any reused
source. Before promotion, rerun TESTING.md on Linux with OTP 29, compare
interpreter, JIT and checked JIT guest results, and record normal-mode
regressions and benchmarks against v0.4.0.
