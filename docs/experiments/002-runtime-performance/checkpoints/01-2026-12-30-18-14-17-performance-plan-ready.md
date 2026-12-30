---
title: "Performance plan ready"
type: checkpoint
topic: "runtime-performance"
status: active
created: "2026-12-30 18:14 UTC"
related: "experiments/002-runtime-performance"
---

# Performance plan ready

```mermaid
graph TD
  A[v0.4.0 shared host measurements] --> B[Three experiments planned]
  B --> C[Reproduce on idle Charlie]
  C --> D[Count copies and segment fallbacks]
```

## What

Kata project blood-beam, issue prfh tracks [the plan](../plans/01-2026-12-30-18-13-17-binary-construction-closures-and-monitored-spawning.md).

## Key Takeaways

Blood took 43.3% longer for build, 34.2% longer for closures and 30.1%
longer for spawn_one than OTP 29 in the release sample.

## Issues

The host was shared. No cause has been established.

## Decisions

Start with build and check full bytes. The existing fixture checks length.

## Next

Follow docs/releases.md on an idle Charlie at 59a7775. Run
`VM="$PWD/vm-cli" bun tools/bench-release 6` and save the output.
Inspect the compiled build fixture before instrumenting vm/segments.blood.
