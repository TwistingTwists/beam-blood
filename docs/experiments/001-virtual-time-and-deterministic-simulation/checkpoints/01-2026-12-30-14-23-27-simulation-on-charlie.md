---
title: "Simulation on Charlie"
type: checkpoint
topic: "virtual-time-and-deterministic-simulation"
status: active
created: "2026-12-30 14:23 UTC"
related: "experiments/001-virtual-time-and-deterministic-simulation"
---

```mermaid
graph TD
    A[Reviewed plan c7f5b11] --> B[Separate VM clock from host time]
    B --> C[Step one actor and record peer choices]
    C --> D[Replay and reduce a lost acknowledgement failure]
    D --> E[Audit host effects and expand fault models]
```

## What

Branch plan/virtual-time-dst through e87e774. Runtime 0016956, runner
596a6b3. The Linux build on Charlie used Blood 0.0.27 and OTP 29.1.2.
Rebuild and run the three suites in TESTING.md. The initial design and
reviewed roadmap explain why manual advancement and execution are separate.

## Key Takeaways

The VM ran through a simulated day in one jump. One hundred identical
seeded runs returned the same trace. Replaying an invalid choice or an
incomplete schedule failed. A modeled partition dropped an acknowledgement
and exposed a duplicate debit. The time script shrank from ten steps to eight.

## Issues

Native host effects, arbitrary process interleavings and distributed
Erlang connections remain outside the reproducibility guarantee. The
simulator does not sandbox guests. A long eligible batch costs a linear
scan per seeded choice. A digest distinguishes ordinary divergence but
does not contain the full eligible set.

## Decisions

Keep the default scheduler order when no seed is requested. Only explore
peers of equal priority from the same oldest arrival batch. Check the VM
and module hashes before replay and retain the real host watchdog.

## Next

Audit entropy, host environment and native effects. Add an independent
time oracle for generated scripts, then model node outages with separate
VM instances. Check messaging costs with a paired baseline before release.
