# Memory model

Who owns what, how it moves, and when it is freed.

## Ownership at rest

| Thing | Owner | Freed |
| --- | --- | --- |
| Process (state, or guest heap) | The runtime's process column, one element per live actor | `Engine.terminate`, when the actor ends |
| Message in transit | The node it is queued in | Moves out on receive; `Message.reclaim` if the receiver ends first |
| Message in hand | The step that received it | When that code lets go of it |
| Queue nodes, slots, edges | Pools in `Context` | Reused; returned to the allocator with the runtime |
| Module code | The engine | `Registry.purge`, when no process refers to it |

A process cannot reach another process. That is not a rule it follows: processes are stored *beside* the
`Context` a running one is given, not inside it, so no path exists. The compiler checks the borrow.

## Three ways to send

- **Move** is the default. The receiver gets the same allocation. A test compares the address before
  and after (`I4 a moved payload is neither copied nor reallocated`). The sender's name for the value
  is gone, and using it is a compile error.
- **Copy** is for `Copy` types, and for the guest engine. A guest process owns one heap, so a term in it
  cannot be given away. A send lays the term out in a `Fragment`, which then moves. That is two copies,
  one out and one in. The BEAM copies once, into a fragment or directly into the receiver's heap.
- **Share** is `std.Shared<T>`, an atomically counted immutable value. It can be a field of a message. The
  runtime does nothing special for it. It is the analogue of a large binary on the BEAM.

A refused send hands the message back. This is why `send` answers `Result<(), SendError<M>>` and not a
boolean, and why a `linear` message cannot be lost by ignoring that answer.

## `linear` messages

The runtime is generic over messages that may be `linear`, values the compiler insists are consumed
exactly once. That makes the compiler check the runtime itself, not only its users: every path a
message can take through `context.blood` and `runtime.blood` must end in a move or in
`Message.reclaim`. The first draft of the scheduler took an event and then stopped because the budget
was spent, losing it. It did not compile.

`scripts/mutate.py` measures how far this reaches. Of the deliberate mistakes in it, each one that loses
a payload is refused by the compiler. Mistakes in order, identity, wake-ups and budgets compile, and
only tests catch them. Ownership checks *whether* a value arrives somewhere, not *where* or *when*.

What `linear` does not promise: that `reclaim` does the right thing, that a trap will not cut a path
short (see [failure model](failure_model.md)), or that the checker has no gaps. Blood documents that it
has some.

## Reclaiming an actor

One actor ends: its process is dropped as one value, its mailbox is walked, its edges are unlinked.
The cost is the size of what it owned and does not depend on how many actors there are. No other actor
is stopped, scanned or delayed.

The guest process shows bulk reclamation. All its terms are in one `Vec<u64>`, so ending it is one
`free` however many terms there are. Garbage inside a living process is collected by copying what its
registers and stack reach into a fresh vector. Only that process pays, and the cost is charged to its
own budget.

### Why not a region per actor

`std.mem.Arena` is lexical: it is provided for the extent of a block, and what is allocated in it cannot
leave. An actor's memory must outlive the turn that allocated it, so its region would have to be stored
in the runtime and borrowed again each turn. Blood 0.0.22 has no safe way to say that
(`experiments/` shows the refusal). `std.mem.SlabArena` can, but hands out raw addresses. A heap of
words addressed by offset gives the same bulk release without `Unsafe`, at the price of a bounds check
for each access. For native actors, their state is an ordinary owned value and is dropped field by field.

## Bounds

Nothing grows without a limit that is configured and refuses visibly.

| Resource | Limit | When reached |
| --- | --- | --- |
| Actors | `max_actors` | `spawn` returns the process |
| Messages in one mailbox | `mailbox_capacity` | `send` returns the message |
| Messages in all mailboxes | `max_messages` | `send` returns the message |
| Monitors and owning edges | `max_monitors` | `monitor` fails, an owned `spawn` returns the process |
| Lives of one slot | `max_generation` | The slot is retired |
| Guest heap | `Vm.new(heap_limit)` | The process ends with `system_limit` |
| Trace | `Record { limit }` | Entries stop, the digest goes on |

`Down` events are the exception. They do not count against a mailbox, since refusing one would break
"exactly once". They are bounded by the number of edges.

What the runtime cannot bound is the size of one native message or state. Blood has no allocation budget
per value, and running out of memory is a trap. The guest engine can and does bound its processes.

## Bookkeeping per actor

From `size_of` on arm64, without spare capacity in the tables:

| | Bytes |
| --- | --- |
| Slot | 40 |
| Position of its owner in the process column | 4 |
| Native machine with an 8-byte state | 16 |
| Guest process, before its heap | 176 |
| Queued message node, 8-byte message | 56 |
| Monitor or owning edge | 32 |

What an actor costs in a running program, spare capacity and allocator included, is measured in
`bench/`. Tables double when they grow and do not shrink.
