# Unreleased · 0.2.0 candidate

## Repeated selective receive

On the experimental `perf/mailbox-index` branch at `20e8038`, a process can skip a verified run of tuples whose tested field has the same immediate value. The process stores the run boundary, arity and field position in 16 bytes. It compares the current binding again and charges the skipped reductions. Insertion of urgent mail, removal inside the run and movement of the prefix invalidate the summary. Short queues and unsupported predicates keep the existing scan.

These results are from an experiment. Version 0.1.0 does not contain the index. The control and candidate used Blood 0.0.27 with `--opt 3 --lto full`, including the same local compiler upgrade on both builds. The reference was Erlang/OTP 29.1.2 JIT. The host was an Intel Core i5-4200U running Linux x86-64.

### Depth sweep

Median milliseconds for 2,000 sequential replies between two actors. The probe warms up, fills the mailbox with unrelated tuples, times only the replies, then checks that skipped messages are in FIFO order. Each cell contains 14 observations across seven rounds. All 42 processes passed.

| Schedulers | Mailbox depth | OTP 29 JIT | Blood control | Blood indexed |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 0 | 2.786 | 2.182 | 2.312 |
| 1 | 10 | 2.680 | 2.436 | 2.532 |
| 1 | 1,000 | 17.341 | 13.998 | 2.686 |
| 1 | 10,000 | 160.077 | 118.530 | 5.789 |
| 4 | 0 | 2.375 | 2.717 | 2.705 |
| 4 | 10 | 2.476 | 2.880 | 2.893 |
| 4 | 1,000 | 16.267 | 14.474 | 3.109 |
| 4 | 10,000 | 147.657 | 118.446 | 5.556 |

At depth 10,000, the gain over Blood was 20.48× with one scheduler and 21.32× with four. On one scheduler, empty and ten-message queues took 5.9% and 4.0% longer. The large gain applies to this uniform prefix and repeated predicate. Mixed messages and other guards can still require a scan.

### Checks

The branch passed 186 interpreter observations, 48 stress comparisons, 15 targeted receive checks and three new VM unit tests. Full application, platform and distribution validation is still pending.

## 32 workloads on the candidate

The [control run](benchmarks/mailbox-control.txt) and [indexed run](benchmarks/mailbox-indexed.txt) were separate six-round sessions with four schedulers. Each alternated Blood and OTP on identical bytecode. All answers matched. The following tables compare the indexed build to the OTP timings from its own session. Times are medians in milliseconds and lower ratios are better. Treat small changes across sessions as uncertain.

### Sequential

Blood was faster in 11 of 17 workloads. The geometric mean of Blood time divided by OTP time was 0.896×.

| Workload | OTP 29 JIT (ms) | Blood JIT (ms) | Blood / OTP |
| --- | ---: | ---: | ---: |
| fib | 28.230 | 24.088 | 0.853× |
| tak | 32.285 | 24.868 | 0.770× |
| reverse | 70.306 | 71.059 | 1.011× |
| quicksort | 76.026 | 68.969 | 0.907× |
| queens | 14.485 | 12.454 | 0.860× |
| sieve | 48.478 | 37.141 | 0.766× |
| floats | 36.702 | 28.837 | 0.786× |
| tuples | 30.054 | 29.080 | 0.968× |
| maps | 97.878 | 31.634 | 0.323× |
| parse | 18.474 | 30.502 | 1.651× |
| build | 16.682 | 24.157 | 1.448× |
| closures | 32.284 | 43.642 | 1.352× |
| catches | 68.710 | 49.698 | 0.723× |
| sum | 4.875 | 2.686 | 0.551× |
| tree | 2.924 | 2.382 | 0.815× |
| json | 8.071 | 9.391 | 1.164× |
| uri | 18.267 | 23.500 | 1.286× |

### Concurrent

Blood was faster in 7 of 15 workloads. The geometric mean of Blood time divided by OTP time was 0.910×.

| Workload | OTP 29 JIT (ms) | Blood JIT (ms) | Blood / OTP |
| --- | ---: | ---: | ---: |
| spawn_one | 352.476 | 357.596 | 1.015× |
| spawn_alive | 336.690 | 293.148 | 0.871× |
| spawn_linked | 208.750 | 235.162 | 1.127× |
| ping | 533.978 | 632.403 | 1.184× |
| pairs | 481.143 | 390.841 | 0.812× |
| ping_100_words | 360.841 | 457.438 | 1.268× |
| ping_100_kb | 35.990 | 35.368 | 0.983× |
| ping_binary | 88.120 | 84.063 | 0.954× |
| ring | 453.603 | 496.680 | 1.095× |
| crowd | 242.909 | 178.748 | 0.736× |
| call | 306.974 | 391.450 | 1.275× |
| call_behind | 122.643 | 130.733 | 1.066× |
| search_behind | 50.236 | 9.843 | 0.196× |
| patient | 657.770 | 613.878 | 0.933× |
| timers | 110.476 | 118.091 | 1.069× |

## Paired messaging retest

To check the difference between the two sessions, we ran just these four cases from concurrent.erl with both Blood builds. Each of eight rounds alternated which build ran first. All timed answers matched. The [paired observations](benchmarks/mailbox-paired.txt) use microseconds. The table gives medians in milliseconds.

| Workload | Blood control | Blood indexed | Rounds faster with index |
| --- | ---: | ---: | ---: |
| ping | 579.152 | 618.551 | 2/8 |
| ring | 503.420 | 492.467 | 4/8 |
| call | 397.775 | 392.822 | 5/8 |
| search_behind | 44.178 | 9.796 | 8/8 |

The index improved search_behind by 4.51×. Ping-pong took 6.8% longer. Investigate the shallow-mailbox cost before merging. The timing difference alone does not identify its cause.
