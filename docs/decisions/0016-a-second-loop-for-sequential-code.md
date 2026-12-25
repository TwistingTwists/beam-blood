# 16. Sequential code has a loop of its own

Accepted, December 2026.

**Context.** The interpreter was one function with one loop for every instruction. Sequential code took 3.1 times as long as with the interpreter
of the BEAM, and almost all of that time went into the loop itself: finding out where an operand is, counting a reduction, asking whether the heap has
room. A function with every instruction in it is too large for the compiler to keep in registers what it needs all the time.

**Decision.**

1. **The loader looks at the operands once more** after it has translated a module. Where it finds only registers and small integers it takes
   an instruction made for those. What each instruction means stays in one place, the generic form.
2. **`fast` has the instructions of sequential code, `run` those that call the host, wait, or end a turn.** `fast` leaves at the first
   instruction that it does not have or cannot finish, and `run` does that one. Calls and what goes with them are in both, for `fast` cannot suspend a
   process. `medium` has those that do enough work of their own for a call to cost little.
3. **How the work is done must not show.** The same reductions are spent, and garbage is collected at the same places. `fast` counts
   down in a register and pays in one sum when it leaves, and before a message goes to a name, because then somebody may ask.
4. **`--plain` turns all of it off**: no special instructions, every call by `run`, a look at the heap each time.
   [`compat/inside`](../../compat/inside) runs programs that look at their own reductions, memory and collections in both ways, and any
   difference fails the check. OTP cannot be the judge of that, because a reduction and a heap are something else there.

**Result.** Medians, the old and the new engine in random order. [The README](../../vm/README.md#speed) has the numbers against the BEAM.

| | Before | After | |
| --- | ---: | ---: | --- |
| Sequential code, 13 programs, sum in microseconds, 11 runs | 1,246,762 | 836,844 | 0.67 |
| Processes and messages, 15 programs, the same, 9 runs | 1,195,309 | 1,182,014 | 0.99 |

`reverse`, `fib` and `tak` gained most, a half. `maps` gained nothing, because its time goes into the maps. Of the programs with processes `crowd` and
`search_behind` take 0.85 of the time. Three are slower: `timers` 10%, `call` 7%, `call_behind` 6%. A likely reason, not measured by itself: they
leave `fast` at nearly every call of a built-in function, and entering it has a price.

**Cost.** 670 lines more in `exec.blood`, and calls are written twice. Five faults were planted in the bookkeeping, and the
check finds each of them (`scripts/mutate.py inside`). While the patch was being brought in it also found a real one: a
message to a name paid twice for what came before it.

**What did not work.** A shorter `fast`, in which instructions shared how they end and the two calls of funs a helper, cost 5% of all sequential code
with the same number of machine instructions. Where the compiler puts the end of an instruction matters that much here. So `fast` is measured in cycles after each change, not
judged by its length.
