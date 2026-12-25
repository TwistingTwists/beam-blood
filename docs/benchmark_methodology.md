# Benchmarks: method and results

How to run them, what each workload measures and where the two sides cannot be compared is in
[bench/](../bench/README.md). Read that first: a table without it misleads. This page has the
recorded results and what may be concluded from them.

## The rules

1. Nothing is extrapolated. A size that did not run has no number.
2. Every number has a unit, a spread and the number of repetitions, each in a process of its own.
3. A program that computes a wrong result has no time.
4. Where the BEAM is better, the table says so, in the same place.
5. What two columns do differently stands beside them, not in a footnote.

## The recorded run

[bench/results/2026-12-24-m2](../bench/results/2026-12-24-m2/summary.md): 739 runs in 574 seconds, 7 repetitions,
13 points skipped for lack of memory, no failures, no swapping.

| | |
| --- | --- |
| Machine | Apple M2, 4 performance and 4 efficiency cores, 8 GB, macOS 27.2.1 |
| Blood | 0.0.22 (`#609f4152`), release build, overflow and bounds checks on |
| Erlang | OTP 28.5, erts 16.4, JIT, one scheduler, `+IOs false`, no busy waiting |

**It misses this project's own standard for a quiet machine**, and the summary says so in its first line. Load was 2.45
before and 3.28 after, and the standard is 1. A screen sharing service that belongs to the machine never let it fall
lower. What was done about that:

- An earlier full run, under more load (7.55 before), serves as a check. Of 488 medians and percentiles of the
  single-scheduler subjects, maxima left out, 462 agree within 5% and 484 within 10%.
- Of the four that do not, three are one real effect, described [below](#an-anomaly-found-and-fixed). The last is
  a P99.9.
- 13 of 726 runs had a mean clock more than 15% below the fastest. Medians of 7 hide them, the ranges show them.

So medians are good to about 5% **on this machine**. Tails, P99.9 and maxima, contain the host's noise. The
multi-core column (`beam-default`) has one repetition per run. Its tails differed by up to 37 times between the runs. It
is context, not evidence.

## Results

Medians. *Native* is a state machine compiled to machine code. *Guest* is the toy interpreter. *BEAM* is
one scheduler. **Native and BEAM are not two implementations of one thing**: the BEAM column pays for a stack, a
collected heap, preemption anywhere, selective receive, tracing and links. Native actors have none of these.

### Where this runtime is ahead

| | Unit | Native | Guest | BEAM |
| --- | --- | ---: | ---: | ---: |
| Create an actor and run its first turn, 1k | ns | 29.7 | 65.9 | 407 |
| The same, 100k | ns | 22.8 | 71.9 | 698 |
| The same, 1M | ns | 22.5 | 71.6 | skipped |
| End by message, 100k | ns | 33.7 | 75.9 | 562 |
| Memory per idle actor, 10k | B | 116 | 459 | 2,438 (hibernated 768) |
| The same, 100k | B | 88 | 254 | 2,618 (hibernated 820) |
| The same, 1M | B | 63 | 224 | skipped (hibernated 825) |
| Runtime at rest | MB | 1.15 | 1.16 | 64 |
| Ping, one way | ns | 20.0 | 118 | 224 |
| Ping beside 100k idle actors | ns | 20.0 | 118 | 221 |
| Ring, shuffled, 1k | ns per message | 23.8 | 119 | 242 |
| Ring, shuffled, 100k | ns per message | 31.3 | 333 | 479 |
| Ring, shuffled, 1M | ns per message | 157 | skipped | skipped |
| Start and end at constant 100k population | ns | 24.4 | 226 | 486 |
| Failure to replacement, 1 child, 1k restarts, P50 / P99 | ns | 167 / 292 | | 2,125 / 5,209 |
| The same, 1k children | ns | 375 / 584 | | 8,084 / 22,958 |

Memory: the actor's state is one number, which flatters Blood. The compiler allots 16 bytes to such an actor and the
rest is the runtime's table. A BEAM process starts with a heap to work in. Add the real state to both.

Memory after ten rounds of churn is what it was after the first: 15.6 MB native, 56 MB guest, 348 MB BEAM at 100k.

### Large messages

| Nanoseconds one way | 1k rows | 10k rows |
| --- | ---: | ---: |
| Native, moved: the sender gives it up | 23.5 | 23.6 |
| Native, deep copy: the sender keeps it | 333 | 3,937 |
| Guest, list copied twice | 30,100 | 292,600 |
| BEAM, list copied once | 18,000 | 171,400 |
| BEAM, binary by reference | 245 | 359 |
| BEAM, literal by reference | 229 | 231 |

Moving does not depend on size. **The BEAM has this too, for binaries and literals, and there for any number of
receivers.** What ownership adds is that any data can travel this way, without being frozen first, to one receiver.

**The guest is 1.7 times slower than the BEAM here.** It has the BEAM's memory model without its years of work: it copies
on the way in and out and allocates 375 KB to deliver 96 KB. A BEAM-compatible VM inherits this cost, not the
native column's.

### Fairness and latency under load

| | Unit | Native | BEAM |
| --- | --- | ---: | ---: |
| Delay among 10 greedy actors, P50 / P99.9 | µs | 159 / 195 | 228 / 310 |
| Delay among 100 greedy actors, P50 / P99.9 | ms | 1.60 / 1.82 | 2.27 / 2.49 |
| **Delay beside one actor with long steps**, P50 / max | µs | **24,853 / 25,101** | **25.5 / 38.2** |
| Round trip beside 8 greedy, P50 / P95 / P99 / P99.9 | µs | 254 / 278 / 287 / 326 | 361 / 386 / 399 / 418 |
| Round trip beside 64 greedy, P50 / P95 / P99 / P99.9 | ms | 2.05 / 2.10 / 2.23 / 2.31 | 2.91 / 3.15 / 3.31 / 4.50 |
| **The same with high priority**, 8 greedy | µs | **no priorities** | **0.5 / 0.63 / 0.75 / 1.9** |

Rows one, two, four and five compare queues. The turns hold the same number of iterations, and native code does an iteration
in 4.0 ns where the JIT takes 6.9. That is all these four rows show.

## Where the BEAM is ahead

These are regressions against the system this project wants to replace, not trade-offs it has won:

1. **Preemption.** One native actor with 25 ms steps delays all others by 25 ms, about a thousand times the BEAM's
   delay. Native code cannot be interrupted. Guests can, because they run by budget.
2. **Priorities.** Half a microsecond against a quarter of a millisecond, for lack of a feature.
3. **Cores.** This runtime uses one. In the single repetition recorded, the BEAM with all cores passed messages around the
   shuffled ring in 54 to 56 ns (1k and 10k actors), against 242 to 304 on one scheduler. This runtime cannot do that at all.
4. **Sharing large data** with many receivers. `Shared<T>` might do it. Not tried.
5. **Large lists**, against the guest engine.
6. **Everything not measured**: selective receive, timers, ETS, I/O, code loading. The runtime has none of them.

## What was learned

**Locality matters more than instructions.** At 1M actors a message takes 22.9 ns when neighbours in the ring
are neighbours in memory and 157 ns when they are not. The code is the same. Any claim about an actor runtime made
in spawn order alone is suspect, including the first of these two numbers.

**Restart history costs OTP, and need not.** Going from 1k to 10k restarts inside one window takes OTP from 2 to 32 µs per
recovery. This runtime stays at 167 ns because it keeps the times in a queue. Its first version went through a list at
every restart. That is a data structure, not a property of the language, and OTP could do the same.

### An anomaly found and fixed

In the first run two actors alone exchanged messages in 39 ns, and in 20 ns beside 100k others. Nothing explains more
actors making it faster. The runtime's tables began so small that the allocator placed them where they
disturbed each other. They now start with room for 16 entries, and both cases take 20 ns. The
first run is not published, because it measured another program.

## What the numbers do not say

- **Nothing about running BEAM code.** The guest has 8 registers, a toy instruction set and no big integers. The interpreter for
  real modules is another engine with [its own numbers](../vm/README.md#speed), made with other programs.
- **Nothing about Phoenix**, or any application.
- **Nothing about Linux, x86 or a server.** One desktop machine.
- **Nothing about 1M ordinary BEAM processes.** They need about 2.7 GB and 1.1 GB could be used without swapping. Hibernated
  ones ran.
