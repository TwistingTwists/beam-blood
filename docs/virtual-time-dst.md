# Virtual time and deterministic simulation testing

Proposed after v0.3.0. Start with one VM, one scheduler and unmodified BEAM
files. Keep the production clock, scheduler and CLI defaults unchanged.
The first useful demonstration is a process that waits a simulated day,
receives a retry message and completes without sleeping for a day.

## What to borrow from Midgard

Source review of leostera/midgard at 43bae7b

| Source | Observation | Decision for Blood |
| --- | --- | --- |
| libbeam/core/runtime_clock.c | An isolate reads elapsed time from zero and wall time from epoch plus elapsed time. | Give each simulated VM an independent clock. Keep profiling, cancellation and the test watchdog on host time. |
| libbeam/src/engine.cpp and libbeam/core/world.c | The host explicitly opts in and validates advance requests. | Reject advances on a real VM, negative deltas and overflow before changing any state. |
| libbeam/core/executor.c, advance_idle_virtual_world | Auto-advance waits until no guest work can run and selects the earliest timer or receive deadline. | Use Blood's existing deadline queries. Do not scan every process or add a second timer queue. |
| libbeam/tests/tests/engine.rs and apps/libbeam_elixir/test/libbeam/virtual_time_test.erl | Manual stepping and automatic timeout tests assert exact guest timestamps. | Start with equivalent observable tests, then exercise BEAM timer cancellation, priorities and selective receive. |

Midgard's libbeam README explicitly limits the guarantee to time and timer
ordering. Seeded exploration, deterministic external inputs, trace replay
and failure minimization are separate work proposed here.

## 1. Establish the time boundary

Write fixtures in compat/virtual_time first. Compile each with OTP 29 once.
Use stock OTP to check returned terms, ordering guarantees, units and errors.
Use an explicit clock model for exact timestamps. Real elapsed milliseconds
and ordering of independent races are unsuitable as exact OTP assertions.

- Follow vm/cli/main.blood through initialization, rounds, poll and idle waits.
  Also inspect vm/libraries.blood look_at_clocks and vm/code.blood Core.has_to_look.
  Changing the outer loop alone leaves BIFs able to refresh host time mid-turn.
- Audit vm/natives_system.blood, vm/exec.blood, vm/timers.blood, time-related
  NIFs, CPU/runtime counters, monitor timestamps, timezone and entropy sources.
  Give each source a policy of modeled, host-only or explicitly unsupported.
  Fail closed on unmodeled guest effects in strict simulation.
- Keep one authoritative elapsed value in signed nanoseconds. Derive
  monotonic, wall and offset together, and set the offset exactly even at
  a one-millisecond epoch. Clock.tell currently tolerates small differences.
  Feed Runtime.advance_clock in runtime/host.blood from the same value
  with an explicit unit conversion. It currently updates actor logical time
  independently of the VM clock. Use checked arithmetic for every conversion.
- Review Clock.after before implementing. Today it rounds to a later tick
  with an extra millisecond. Under virtual time require a positive relative
  delay of 25 ms at zero to expire at 25 ms. Preserve real-clock rounding.
  Test read_timer rounding and absolute deadlines separately.

Exit when the audit lists all reachable host reads, the current real-time
suite stays green and the fixtures expose leakage from either refresh path.

## 2. Manual virtual time first

Propose a test host around the existing run loop with operations to initialize
an epoch, run until quiescent, advance by a duration, inject a scripted input
and inspect pending work. Keep the control channel outside guest mailboxes.
Reject multiple schedulers and any attempted transition to crew mode in this
first implementation. Start with pure modules and a fixed code path.

A manual advance changes the clock once by the requested delta, delivers
already-due events in stable order, then runs ready work at the new instant.
Advancing by zero drains due work. Never mutate state on a rejected request.
Manual mode returns control when blocked, even with future timers.

Acceptance cases

- Two VMs at different epochs remain independent. Repeated reads during a
  turn stay fixed. A host sleep changes neither VM.
- Check 0, 24 and 25 ms for a 25 ms timer. Cover receive after 0, infinity,
  send_after, start_timer, read_timer, cancel_timer, absolute times, dead
  recipients, registered-name changes and messages arriving before timeout.
- Check nested timers when the host steps across multiple deadlines.
  Exercise invalid units, maximum representable time and rejected advances.
  Run fixtures with interpreter, JIT and JIT check mode.

## 3. Auto-advance only at quiescence

Use Vm.expire and Vm.next_due in vm/timers.blood, including the recent
receive and message caches. Verify that cancelled entries cannot create a
spurious jump. Separate host port patience from guest deadlines. Preserve
the existing priority and mailbox semantics.

1. Drain due deliveries, scripted events, pending host replies and newly
   hatched processes. Run bounded turns with Runtime.run_by.
2. Recheck runnable actors, pending loads, replies and library work. A busy
   actor cannot force a time jump. A real external wait requires a modeled
   input or a diagnostic.
3. If idle, select the earliest live guest or scripted deadline. If there
   is none, report completed, blocked or waiting for external input. Advance
   once, drain the whole equal-time batch and repeat.
4. Preserve existing timer ordering by deadline and reference where defined.
   Give exact ties a stable insertion sequence. Specify a deterministic
   ordering for scripted inputs against timers and explore alternate legal
   orders separately. Never reorder one sender's signals to one receiver.
5. Stop on independent turn, event and virtual-time bounds. Keep a real
   watchdog for host hangs. Report a zero-progress loop with its last events.

Prove that a simulated day needs no host sleep, a runnable sender can beat a
timeout, cancelled timers stay silent and a busy loop hits its turn limit
without clock drift. Compare auto mode with manual steps at every deadline.

## 4. Deterministic simulation and replay

Start with the existing single-threaded schedule. runtime/trace.blood has
a transition digest and bounded entries. Keep those for diagnostics and
add a versioned decision log. A digest alone cannot reconstruct inputs.

- Record VM and module hashes, execution mode, budget, epoch, seed, generator
  version, initial state, scripted inputs, clock jumps, timer identifiers,
  enabled choices and selected actions. Use stable logical identifiers.
- Replay recorded choices in order. Reject a mismatched build, missing event,
  changed eligible set or truncated log. Print the first divergence with
  pending timers, runnable processes and recent events.
- Add seeded choices only after exact replay works. Choose among legal
  scheduling alternatives while respecting priorities, reduction budgets,
  monitor/link semantics and signal ordering. Keep the generator independent
  of guest randomness. Model entropy explicitly. Add modeled delays and
  failures at external boundaries before attempting distributed nodes.
- Shrink failing schedules by removing events and shortening delays while
  retaining the same failing assertion. Save the smallest replay as a fixture.

Acceptance requires 100 identical runs of a fixed scenario with matching
observable output and trace digest under one pinned configuration, a seeded
race producing two legal outcomes, exact replay of both and a deliberately
corrupted trace rejected at the correct event. Compare guest observations
across execution modes without requiring identical internal JIT events.

## Rollout

Ship manual time, automatic advancement and replay as independent opt-in
increments. Run real-clock regressions at each step and compare the normal
32 benchmarks with v0.3.0 on the same host. Keep simulation state and logging
out of the normal instruction path. Multicore replay, real sockets, arbitrary
native extensions, full Phoenix applications and distributed faults remain
outside the initial guarantee. Do not advertise deterministic execution for
an effect until its source has been audited and tested.
