# Unreleased

## Open performance work

Investigate the [6.8% ping-pong regression](0.2.0.md#paired-messaging-retest) and repeat the shallow-mailbox measurements.

## Virtual time and deterministic simulation testing

- Run single-scheduler module tests with a manual or automatically advancing
  clock, deterministic peer selection, schedule replay and bounded execution.
- Use the Bun driver to reduce failing time scripts. The new modeled network
  example reproduces a duplicate debit after a lost acknowledgement.
- See [commands and limitations](../TESTING.md#virtual-time-and-schedule-replay)
  and [validation results](../docs/experiments/001-virtual-time-and-deterministic-simulation/findings/01-2026-12-30-14-23-27-virtual-clock-validation.md).
