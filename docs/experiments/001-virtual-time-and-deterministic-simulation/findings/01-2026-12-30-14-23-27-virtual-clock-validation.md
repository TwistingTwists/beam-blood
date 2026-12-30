---
title: "Virtual clock validation"
type: finding
topic: "virtual-time-and-deterministic-simulation"
status: active
created: "2026-12-30 14:23 UTC"
related: "experiments/001-virtual-time-and-deterministic-simulation"
---

# Results on himanshu-local

The machine ran Linux x86-64 on an Intel Core i5-4200U. Blood 0.0.27
compiled vm.cli.main with `--opt 3 --lto full`. The executable SHA-256
was `cc9885859d35b3de9e7fff967d8d029ec6f948bb03471fb94d56f99d7be48284`.

- All eight clock and scheduling tests passed. Interpreter, JIT and checked
  JIT passed the clock, timer, stale PID, manual advance, limit and race cases.
- The day fixture observed 86,400,000 virtual milliseconds after one jump.
  GNU time reported 0.01 s wall time in one JIT invocation including startup.
  This is a smoke test. It does not simulate a day of CPU work.
- Repeating the same seeded JIT race 100 times gave the same trace and output.
  Other seeds produced the other legal sender order. Replay rejected a
  changed command, corrupt digest, ineligible PID and truncated schedule.
- The modeled link delivered a debit twice. Deduplicating the operation ID
  made the assertion pass across three seeds and all three execution modes.
  Deleting redundant manual advances retained the failure with eight of ten
  steps. The reducer makes no claim of global minimality.
- With simulation off, 34,247 calls and 160 system comparisons passed
  under the existing OTP 29 regression rules. All answers matched in the
  six-round, four-scheduler [release workload run](../../../../changelog/benchmarks/virtual-time-control.txt).
  Blood beat OTP in 12 of 17 sequential and 6 of 15 concurrent cases.
  Geometric mean time ratios were 0.834 and 0.912. v0.3.0 recorded 0.836
  and 0.905 in another session. These runs do not isolate overhead.

See [test commands](../../../../TESTING.md#virtual-time-and-schedule-replay)
and the [reviewed plan](../plans/01-2026-12-30-13-43-03-simulation-roadmap.md).
