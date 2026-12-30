---
title: "Simulation controls and validation"
type: checkpoint
topic: "virtual-time-and-deterministic-simulation"
status: active
created: "2026-12-30 16:21 UTC"
related: "experiments/001-virtual-time-and-deterministic-simulation"
---

# Simulation controls and validation

```mermaid
graph TD
  A[Bun controller] --> B[Single scheduler]
  B --> C[Guest clock and timers]
  C --> D[State and trace]
  D --> E[Oracle or replay]
  F[Scripted transport] --> G[Fresh VM for each replica incarnation]
  G --> E
```

## What

On Charlie, Linux with Blood 0.0.27 and OTP 29.1.2, the optimized CLI passed
75 unit checks. The ordinary JIT regression comparison matched OTP for
34,247 calls and 160 systems. Reproduce the simulation runs with
[TESTING.md](../../../../TESTING.md#virtual-time-and-schedule-replay).
The tested VM SHA-256 was
`70cee27767e6460aec879fa99dd96f0e4e437f9456435774940339f0273cd3c0`.

## Key Takeaways

- The independent timer model matched 976 deliveries from 1,200 timers per mode.
- The controller advanced time without running a turn, inspected mailbox depths
  and killed a waiting child. The application suite covered a simulated month,
  OTP behaviours and a modeled storage retry in three modes.
- A missing write still reproduced after reducing eight writes and six faults
  to write 7, a five-millisecond delay and a partition from 74 to 78 ms.
  Replay rejected a corrupted decision.
- The [six-round sample](../../../../changelog/benchmarks/simulation-controls.txt)
  measured ordinary execution with virtual time disabled. Blood had lower
  median time on 12/17 sequential and 9/15 concurrent workloads. Other work
  shared the host. Use a dedicated run before attributing speed changes.

## Issues

Guest inspection is bounded. Traces stop at a divergence report after execution.
The scripted transport has no live distribution protocol. Storage faults use
an Erlang process with an in-memory balance.

## Decisions

Keep scheduler seeds independent of guest entropy. Bundle only guest modules
and require matching local VM and OTP hashes. Preserve the required write
and failure identity when minimizing traces.

## Next

Follow the [tracker](../tasks/01-2026-12-30-16-13-50-tasks-simulation-roadmap.md).
First connect replay to the interactive controller at a divergent turn.
Then test legal scheduler choices and distribution signals before running
Phoenix, Ash and Oban against controlled services.
