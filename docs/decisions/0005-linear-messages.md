# 5. The runtime is generic over `linear` messages

Accepted.

**Decision.** `M: ?Discard`: the message type may be one the compiler refuses to drop. So may the process type.

**Why.** "A failed delivery cannot leak, a message is never lost" (I4, I5) is then checked by the compiler for
every path through the runtime, for all message types, whether or not a test takes that path.

**Cost.** Bounds repeated on every function. Code for cases that cannot happen, such as a free node holding a
message, because the checker cannot know that. A `Message.reclaim` implementation for each type.
Processes with `linear` state cannot be dropped, so `shutdown` is a call and not a scope end.

**Evidence.** The first draft of the scheduler lost a message when a budget ran out. The compiler refused it.
`scripts/mutate.py` repeats this with deliberate mistakes.
