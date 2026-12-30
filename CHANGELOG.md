# beam-blood changelog

Each release includes its compatibility results and 32 benchmark comparisons. See the [release guide](docs/releases.md) for the reproduction steps.

[Work in progress](changelog/unreleased.md)

| Version | Released | Notes |
| --- | --- | --- |
| [0.4.0](changelog/0.4.0.md) | 2026-12-30 | Test timeouts without sleeping, replay scheduler choices and reduce failing simulations using an opt-in virtual clock. |
| [0.3.0](changelog/0.3.0.md) | 2026-12-30 | The x86-64 JIT keeps the cursor in registers across guarded byte loops. The decimal parser ran 3.30× as fast as v0.2.0 in a paired experiment. |
| [0.2.0](changelog/0.2.0.md) | 2026-12-30 | Repeated selective receives can skip uniform mailbox prefixes. Ping-pong took 6.8% longer in a paired retest. |
| [0.1.0](changelog/0.1.0.md) | 2026-12-30 | Faster native execution, safer code retirement and corrected socket tracing. |
