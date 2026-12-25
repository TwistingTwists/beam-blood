# Failure model

What can go wrong, who notices, and what is left afterwards. Three kinds, kept strictly apart.

| Kind | Example | Becomes | Runtime goes on | Everything reclaimed |
| --- | --- | --- | --- | --- |
| The program's own failure | A guest divides by zero; a native step fails with `Oops` | `Raised` or `Exited`, a value | Yes | Yes |
| A defect the engine detects first | A `Return` with no `Call` | `Fault { code }`, a value | Yes | Yes |
| A native trap | An overflow in Blood code, a bad index, memory exhausted | The end of the process, or of the call into a library | **No** | **No** |

## Failures that are values

A native actor fails through Blood's `fails` row. A guest raises an exception of class `error`, `exit` or
`throw`. The engine reports how the turn ended and the runtime does the rest. There is no unwinding of
native stack, since an actor has none between turns, and inside a turn the engine simply returns.

This leaves nothing behind. `experiments/clean_termination` ran an actor that failed on every second
message with buffers in hand and was then ended with messages still queued. After 10,000 messages, 0
blocks and 0 bytes were left. The tests named I10 check the same for mailbox, state and edges.

## Life cycle

Running, waiting and queued actors are alive. An actor that ends is `Exiting` until the current turn is over,
which means: not addressable, never run again, still occupying memory. Then it is reclaimed completely.
[The computational model](computational_model.md) lists the steps and their order.

Reasons a monitor can hear:

| `Exit` | Meaning | Closest in Erlang |
| --- | --- | --- |
| `Normal` | The program finished | `normal` |
| `Raised { class, reason }` | An exception nobody caught | `{Reason, Stack}`, `{{nocatch, R}, Stack}` |
| `Exited(reason)` | It asked to end | `Reason` |
| `Fault { code }` | The engine could not go on | none |
| `Killed` | `kill` | `killed` |
| `OwnerExited` | Its owner ended | `shutdown`, sent by a supervisor |
| `NoActor` | It was gone before the monitor was placed | `noproc` |

There are no stack traces yet.

## Supervision

Restart is a decision taken from a `Down`, by ordinary code, outside the core. A restarted actor is a new
one: new address, new state from the specification. Whoever held the old address holds a stale one and
finds out on the next send.

Restart intensity bounds the damage of a fault that comes back at once. When it is exceeded, the
supervisor fails, its children end with it, and the decision moves one level up.

## Native traps

Blood traps on integer overflow, division by zero, an index out of range, a failed `requires`, and memory
exhaustion. The runtime treats every one of them as a defect in native code, never as the way a guest
program fails (ADR [8](decisions/0008-traps.md)).

**In an executable** a trap ends the process with status 101. `defer` does not run. A pool task is no
boundary either. There is nothing to configure.

**In a library** called from C, a trap returns to the caller of the `@export` function, which can read what
happened. It is tempting to call this fault isolation. Three measurements say why it is not.

**1. What the interrupted frames owned is lost.** An earlier experiment saw about 11 KB of memory growth per
trap when the frame owned an 8 KB buffer. `experiments/leak_attribution` counted every allocator call to
find out where it goes on macOS:

| Part of 10,964 resident bytes per trap | Bytes | Whose |
| --- | --- | --- |
| The buffer | 8,192 | The application's, stranded |
| Guard bytes | 8 | Blood's allocator |
| Rounding to a size class | 2,040 | The system's `malloc` |
| Gaps and tables | 724 | The system's `malloc` |
| Bookkeeping per trap by compiler or runtime | 0 | |

A C program that loses `malloc(8200)` grows by the same 10,964 bytes. On Linux the same lost block takes
8,208 bytes, because glibc rounds less. Only the 8,200 are Blood's. A trap in a frame that owns nothing
loses nothing, over 200,000 traps. So the leak is exactly the set of heap blocks alive in the frames
that were cut off, and no tuning of the allocator will bring them back.

**2. Data can be left half changed.** `experiments/torn_transfer` traps between taking a message out of one
mailbox and putting it into the other. The next call answers normally and reports no trap, with 9
messages where there were 10. **That a call returned after a trap says nothing about the state.**

**3. Some things have no owner any more.** Shares of a `Shared` value, locks and file descriptors held by a cut
off frame stay held. Running out of native stack is not a trap at all: it is signal 11, and it ends a
library host too.

### What a host can do

- Keep the runtime in a value the host owns, outside the frame that may trap. `experiments/leak_outside_frame`
  shows that a buffer behind a closed handle survives. But a runtime must be open to run a turn, and an
  open handle is lost with the frame. One trap in one actor then costs every actor.
- Write down what is about to change before changing it. In `torn_transfer` this let the host repair the
  transfer with nothing lost. Doing it for every transition would be a journal, and is not done here.
- What this project recommends: after a trap, throw the runtime away and start again. Contained traps cost
  about 150 ns and the boundary about 4.5 ns per call, so the price is not the problem. The state is.

### Never reclaimed after a trap, while the process lives

1. Heap blocks owned by an interrupted frame, including a value taken out of a handle.
2. Shares held by it, and so the shared value.
3. File descriptors held by it, unless the host closes them by number.
4. Locks held by it, and with them the use of what they guard.

## Compared with the BEAM

For **guest code** the promise is the same: a program's error is found by the machine and ends one
process. The machine itself must be free of defects. A crash in a NIF "will crash the whole VM"
([erl_nif](https://www.erlang.org/doc/apps/erts/erl_nif.html)), and so does a trap here.

For **native actors** it is weaker than Erlang, and that is worth being plain about. An Erlang process that
computes `1 div 0` dies alone. A native Blood actor that does so without `checked_div` takes the whole
program with it. The compiler does not point at the unchecked division. Native actors are therefore
trusted code, like a NIF, and not the way to run code whose failures should be contained.
