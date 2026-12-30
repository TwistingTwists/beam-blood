---
title: "tasks for spec 01"
type: tasks
topic: "virtual-time-and-deterministic-simulation"
status: active
created: "2026-12-30 16:13 UTC"
related: "experiments/001-virtual-time-and-deterministic-simulation/plans/01-2026-12-30-13-43-03-simulation-roadmap.md"
spec: "01"
---

# Virtual time and simulation status

The version numbers are proposed milestones. A check means a working
example passed on the Linux test host. It does not imply a published release.
See the [reviewed roadmap](../plans/01-2026-12-30-13-43-03-simulation-roadmap.md),
[initial validation](../findings/01-2026-12-30-14-23-27-virtual-clock-validation.md)
and [test commands](../../../../TESTING.md#virtual-time-and-schedule-replay).

## 0.4 · Guest time

- [x] 1. Isolated clocks, epoch and start time. Reject backwards steps and overflow.
- [x] 2. Exact relative and absolute timers, cancellation, dead PIDs and rebound names.
- [x] 3. Audit and isolate guest-visible host inputs. Cover entropy, environment and native calls.
- [x] 4. Compare generated timer scripts to an independent clock oracle.

## 0.5 · Host control

- [x] 5. Manual jumps, auto-advance on idle, one turn per iteration, busy and idle limits.
- [x] 6. Pause, step, advance without delivery, drain runnable work and inspect timers and bounded mailbox depths.
- [x] 7. Exercise reply/timeout, cancellation, sender exit, supervisor windows and long-running jobs.

## 0.6 · Replay

- [x] 8. Vary peer order legally and compare 100 repetitions of one schedule.
- [x] 9. Record PIDs and hashes, replay, reject drift and detect invalid schedules.
- [ ] 10. Package replay artifacts independently of the original filesystem and inspect divergent turns.
- [ ] 11. Explore wider scheduling choices without violating priority or signal order.

## 0.7 · Faults and reduction

- [x] 12. Reproduce duplicate debit after losing an acknowledgement.
- [x] 13. Reduce the failing ten-step manual script to eight steps and verify it.
- [x] 14. Inject process crashes, message delays and loss through reusable controls.
- [x] 15. Reduce fault lists and message sequences, retaining a reproducible failure.
- [x] 16. Model disk and database failures with retry checks.

## 0.8 · Distributed simulation

- [x] 17. Independent node clocks, partitions, restart, healing and per-sender order.
- [ ] 18. Run distributed Erlang links and monitors over a controlled transport.
- [ ] 19. Test Elixir, Phoenix reconnects, Ash retries and Oban scheduling with controlled dependencies.

## Deferred

- [ ] Replay across real parallel schedulers and arbitrary native extensions. Requires explicit support for all external effects.

## Current evidence

See [Linux validation](../checkpoints/02-2026-12-30-16-21-58-simulation-controls-and-validation.md)
and the [host input audit](../../../simulation-effects.md). Checks cover
trusted module invocations. The storage and transport examples use models.

- 10. Moving a bundle and replaying it works. The driver reports the first
  difference after execution. Pausing there remains open.
- 11. Selection is limited to eligible peers in the oldest arrival batch.
- 18. Separate VMs exchange scripted writes. Distributed links and monitors
  still need a controlled transport.
- 19. The Elixir job ran for 30 simulated days. Phoenix, Ash and Oban
  integration under virtual time remains open.
