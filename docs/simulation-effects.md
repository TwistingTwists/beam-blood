# What a virtual-time guest can observe

Use a fresh VM, a single scheduler and a fixed set of BEAM modules. A
schedule seed selects runnable processes. It never provides cryptographic
randomness. Virtual time is a testing feature. Run only trusted programs
in a controlled working directory.

## Effects in a single virtual VM

| Source | Guest behavior | Where to check |
| --- | --- | --- |
| Monotonic time, wall time, offset, startup | Start at zero elapsed with the supplied Unix epoch in milliseconds. Ignore host samples, including refreshes during a turn. | vm/virtual_time.blood, vm/code.blood, vm/libraries.blood |
| Timers, receive timeouts | Exact deadlines use elapsed nanoseconds. A host jump alone executes no guest code. Dead PID entries at the queue head are discarded before choosing an automatic jump. Names resolve when delivered. | vm/timers.blood, vm/exec.blood, vm/virtual_time.blood |
| Local calendar time | UTC, independent of the host time zone. | vm/dates.blood |
| Environment | Start empty. Guest writes affect only this VM. | vm/natives_system.blood |
| Host metadata | Initial directory field `/`, PID string `"0"`, one logical processor, unknown CPU quota, OS version tuple of zeros and no attached terminal. CPU availability uses the same synthetic count. | vm/system_info.blood, vm/virtual_time.blood |
| Entropy | The built-in `crypto:strong_rand_bytes/1` raises `low_entropy` on valid requests, even if a key was installed. Use explicit test data. | vm/natives_system.blood |
| Native extensions and drivers | Loading a guest NIF library or dynamic driver fails. VM-hosted BEAM shims remain available. Opening a port returns an unsupported operation from the internal primitive. | vm/libraries.blood, vm/driver_table.blood, vm/ports.blood |
| Signals and descriptors | OS signal changes are refused, incoming host signals are ignored by the guest, and descriptor counts use the unhosted result. | vm/system_info.blood, vm/libraries.blood |
| CPU and profiling clocks | Guest CPU time starts at zero. Host duration does not generate long-GC or long-schedule events. | vm/exec.blood, vm/libraries.blood |

Virtual epoch plus elapsed time may reach 9,000,000,000,000,000,000 ns.
A rejected jump leaves the clock unchanged. The finite range leaves
headroom below the receive infinity sentinel. This range is a simulator
constraint.

## Remaining sources of variation

- The CLI reads modules from the actual code path and writes output to the
  host. Preserve the exact VM, OTP release, loaded files, paths, flags, budget
  and command for each replay. Files can change between runs.
- Platform-specific values, OS type, math routines, JIT availability, host
  limits and build capabilities can differ across machines. Compare
  observable terms across execution modes. Use the same build for a strict
  trace comparison.
- The clock does not simulate filesystem contents, remote Erlang nodes,
  arbitrary NIFs, real network traffic or a whole OTP boot. A modeled network
  in a test is an explicit input. Host-side timeouts and benchmark durations
  remain real.
- The initial directory field is guest metadata. It does not confine host
  file access. Virtual mode is not a security sandbox.

## Recheck

Run `scripts/blood test vm/virtual_time_tests.blood` for the clock, timer
queue, UTC, environment, crypto failure, CPU probe, signal and port tests.
Run `scripts/blood test vm/number_tests.blood vm/dates_tests.blood` for
ordinary time-offset and calendar behavior. For guest-level checks build
the CLI and run `VM=./vm-cli bun compat/virtual_time/run.ts` with OTP 29.
