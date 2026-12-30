---
title: "Simulation roadmap"
type: plan
topic: "virtual-time-and-deterministic-simulation"
status: draft
created: "2026-12-30 13:43 UTC"
related: "experiments/001-virtual-time-and-deterministic-simulation"
---

# One BEAM program, two ways to run it

Run the same compiled Erlang and Elixir modules with the normal host clock
for production and a controlled clock for testing. The first demonstration
should simulate a day of retries in seconds. The eventual test is a failing
race that another developer can reproduce and reduce to a small fixture.

This plan follows the [initial design](../../../virtual-time-dst.md) and the
independent review of c7f5b11. Version numbers below are proposed milestones.
A capability only counts once a test exercises it on the VM.

## Lessons from Midgard

Review [leostera/midgard at 43bae7b](https://github.com/leostera/midgard/tree/43bae7b).
In libbeam/core/runtime_clock.c an isolate owns elapsed time and an epoch.
In libbeam/core/world.c, beam_world_advance_time validates the delta, updates
time and schedules the world. In libbeam/core/executor.c, a worker first
checks for runnable work before jumping to the next deadline. Keep host
watchdogs independent. Midgard documents a guarantee for virtual time and
timer ordering. We propose to extend that with schedule recording, explicit
external inputs, fault injection and replay.

## Review decisions

1. A 25 ms timer at zero reads 25 immediately, 1 at 24 ms and expires at
   25 ms. Apply the same policy to cancellation, cached and queued timers.
   Test absolute deadlines and zero separately. Keep production rounding.
2. Initialize guest start and elapsed time at zero, set the exact epoch
   offset and reserve the infinity sentinel. Validate sums before every
   advance, including auto jumps. Check timer creation near the limit.
3. Ignore stale deadlines for dead PIDs before jumping. Resolve names at
   delivery because another process can take a name. Check cached entries too.
4. Separate advancing the clock, inspecting state, executing one turn, and
   draining runnable work. One scheduler can still execute many turns per
   slice. Decisions must be recorded at the actual selection boundary.

## Proposed releases and gates

| Target | Scope | Evidence required |
| --- | --- | --- |
| 0.4 | Per-VM virtual clock, manual stepping, timer correctness | Independent epochs, no host drift, checked ranges, cached and queued timers |
| 0.5 | Auto-advance and single-turn control | A simulated day, busy actor, quiescence, cancelled deadlines, bounded execution |
| 0.6 | Seeded scheduling and strict replay | Two legal race outcomes, 100 repeat runs, first divergent event diagnosed |
| 0.7 | Modeled faults and failure reduction | Remove unnecessary events while retaining the same failure and replay it |
| 0.8 | Simulated distributed nodes | Reproduce partition, restart and recovery while preserving per-sender ordering |

## Test interface and experiments

The proposed host interface supports advance(delta), step(), runUntilIdle(),
pendingTimers() and bounded mailbox inspection. Advancing through several
deadlines in one jump models a pause. Stepping at each deadline models a
live system. Compare the latter with automatic mode. A reply and timeout
at the same instant should exercise both legal orders under exploration.
Keep independent choices separate from guest randomness. Bind replays to
the build, modules, epoch, budgets, inputs and decision log.

Start with a GenServer reply at timeout, a restart intensity window, a
sender dying after delivery, and cancellation at expiry. Extend to retrying
a database connection, healing a partition and 30 simulated days of job
scheduling once external dependencies have explicit models. Reject unknown
effects in strict mode. A real-clock timeout stays outside the guest.

A stable digest may hide a frozen scheduler. Check guest outputs and progress
against a small independent clock model and existing models/random_tests.blood
oracles. Stop a run on event, turn or virtual-time limits and distinguish
completion, blockage and limit exhaustion. Compare interpreter, JIT and
checked JIT with identical inputs on himanshu-local. Check normal mode
against OTP and the release benchmarks before promotion.
