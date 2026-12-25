# Benchmark results

> **The host was busy (load 2.45 before, 3.28 after). These numbers are for calibration, not results.**

> **13 of 726 runs had a mean clock more than 15% below the fastest (2.81 to 3.5 GHz): they ran partly on efficiency cores or a throttled core.**

full mode, 2026-12-24T06:31:59-08:00, 574 s. Every cell is the median over the repetitions, then (min to max). `n` is the number of repetitions, each in its own process.
Percentiles are over the samples of all repetitions together, then (lowest to highest of any one repetition). A percentile with fewer than ten samples beyond it is left out.

Read `bench/README.md` before comparing columns.

| | |
| --- | --- |
| os | macOS 27.2.1 arm64, Darwin 27.2.0 |
| cpu | Apple M2 |
| cores | 8 (4 performance, 4 efficiency) |
| ram_bytes | 8589934592 |
| power | Now drawing from 'AC Power' |
| blood | blood 0.0.22 (#609f4152, store vintage #97d9c993) |
| clang | Apple clang version 21.0.0 (clang-2100.4.1.1) |
| otp | 28.5 |
| beam | Erlang/OTP 28 [erts-16.4] [source] [64-bit] [smp:8:8] [ds:8:8:10] [async-threads:1] [jit] jit |
| python | 3.9.6 |
| commit | HEAD |
| uncommitted_changes | True |
| load_before | [2.45, 3.51, 5.31] |
| load_after | [3.28, 3.43, 4.43] |
| swapouts | 0 |
| clock_step_ns | [41] |
| clock_read_ns | {'blood-native': 10.4, 'blood-guest': 10.4, 'beam': 36.3, 'beam-default': 36.0, 'beam-polling': 42.8} |

Commands:

```
scripts/blood build bench.main -o bench/out/bench
erlc -Wall -Werror -o bench/out/ebin bench/erlang/bench.erl bench/erlang/bench_actors.erl bench/erlang/bench_sup.erl
```

## Skipped and failed

- lifecycle, 1M actors, beam : skipped, needs about 2841 MB going by 100k actors, and 1035 MB may be used
- lifecycle, 1M actors, beam-default : skipped, needs about 3518 MB going by 100k actors, and 1035 MB may be used
- memory, 1M actors, beam : skipped, needs about 2680 MB going by 100k actors, and 1102 MB may be used
- memory, 1M actors, beam-default : skipped, needs about 2687 MB going by 100k actors, and 1105 MB may be used
- ring, 100k actors, in order, beam-default : skipped, needs about 1654 MB going by 10k actors, and 1129 MB may be used
- ring, 1M actors, in order, blood-guest : skipped, needs about 4951 MB going by 100k actors, and 1105 MB may be used
- ring, 1M actors, in order, beam : skipped, needs about 4129 MB going by 100k actors, and 1104 MB may be used
- ring, 1M actors, in order, beam-default : skipped, needs about 15906 MB going by 10k actors, and 1104 MB may be used
- ring, 100k actors, shuffled, beam-default : skipped, needs about 1604 MB going by 10k actors, and 1126 MB may be used
- ring, 1M actors, shuffled, blood-guest : skipped, needs about 4951 MB going by 100k actors, and 1109 MB may be used
- ring, 1M actors, shuffled, beam : skipped, needs about 3779 MB going by 100k actors, and 1109 MB may be used
- ring, 1M actors, shuffled, beam-default : skipped, needs about 15406 MB going by 10k actors, and 1109 MB may be used
- churn, 100k live, beam-default : skipped, needs about 1790 MB going by 10k actors, and 1154 MB may be used

## 1 and 3. Creation and termination, per actor

| point | metric | unit | blood-native | blood-guest | beam |
| --- | --- | --- | ---: | ---: | ---: |
| 1k actors | spawn_cold | ns | 19.1 (18.8 to 20.7) n=7 | 48.2 (47 to 51.1) n=7 | 269.4 (247.3 to 323.4) n=7 |
| 1k actors | spawn_and_start_cold | ns | 29.7 (29.2 to 51.6) n=7 | 65.9 (65 to 68.7) n=7 | 406.9 (376.6 to 489.3) n=7 |
| 1k actors | stop_by_message | ns | 37 (35.8 to 40.1) n=7 | 73.1 (71.9 to 75) n=7 | 394.3 (386.6 to 453.6) n=7 |
| 1k actors | spawn_warm | ns | 6.67 (6.67 to 7.29) n=7 | 29.3 (28.7 to 40.1) n=7 | 156.6 (153.2 to 181.5) n=7 |
| 1k actors | spawn_and_start_warm | ns | 17 (16.9 to 18.5) n=7 | 46.6 (46 to 57.5) n=7 | 278.6 (272.0 to 332.5) n=7 |
| 1k actors | kill | ns | 10.8 (10.6 to 11.7) n=7 | 25.5 (25.2 to 25.7) n=7 | 505.4 (490.6 to 680.6) n=7 |
| 10k actors | spawn_cold | ns | 14.9 (14.7 to 15.2) n=7 | 59.6 (57.5 to 62.8) n=7 | 361.3 (354.8 to 392.3) n=7 |
| 10k actors | spawn_and_start_cold | ns | 25.1 (24.9 to 25.7) n=7 | 80.8 (77 to 85.3) n=7 | 593.4 (582.3 to 719.7) n=7 |
| 10k actors | stop_by_message | ns | 33.6 (33.1 to 34.2) n=7 | 75.6 (74.8 to 80.2) n=7 | 418.2 (415.6 to 426.2) n=7 |
| 10k actors | spawn_warm | ns | 6.7 (6.68 to 7.59) n=7 | 30.1 (29.4 to 32.4) n=7 | 243.9 (234.6 to 260.2) n=7 |
| 10k actors | spawn_and_start_warm | ns | 16.9 (16.9 to 18.1) n=7 | 48.4 (47.6 to 50) n=7 | 394.3 (383.0 to 443.5) n=7 |
| 10k actors | kill | ns | 10.4 (10.3 to 10.4) n=7 | 25.9 (25.8 to 26.9) n=7 | 516.5 (510.5 to 521.2) n=7 |
| 100k actors | spawn_cold | ns | 12.2 (12 to 13.1) n=7 | 44.4 (43.6 to 45.3) n=7 | 452.1 (441.9 to 778.4) n=7 |
| 100k actors | spawn_and_start_cold | ns | 22.8 (22.5 to 23.4) n=7 | 71.9 (70.1 to 73.1) n=7 | 698.3 (690.8 to 1 147) n=7 |
| 100k actors | stop_by_message | ns | 33.7 (33.4 to 36.4) n=7 | 75.9 (74.9 to 76.6) n=7 | 561.6 (560.8 to 569.2) n=7 |
| 100k actors | spawn_warm | ns | 6.94 (6.88 to 7.63) n=7 | 30.2 (30.1 to 30.6) n=7 | 396.6 (378.3 to 406.5) n=7 |
| 100k actors | spawn_and_start_warm | ns | 17.4 (17.2 to 19) n=7 | 50.1 (49.5 to 50.2) n=7 | 635.5 (623.0 to 645.6) n=7 |
| 100k actors | kill | ns | 10.6 (10.5 to 11.5) n=7 | 27.1 (26.5 to 27.2) n=7 | 642.2 (637.5 to 656.2) n=7 |
| 1M actors | spawn_cold | ns | 10.5 (10.4 to 10.6) n=7 | 42.8 (42.4 to 43.2) n=7 |  |
| 1M actors | spawn_and_start_cold | ns | 22.5 (22.2 to 22.6) n=7 | 71.6 (71 to 72.9) n=7 |  |
| 1M actors | stop_by_message | ns | 34.9 (34.5 to 35.1) n=7 | 78 (77.7 to 78) n=7 |  |
| 1M actors | spawn_warm | ns | 7.18 (7.11 to 7.19) n=7 | 31.2 (31 to 31.3) n=7 |  |
| 1M actors | spawn_and_start_warm | ns | 17.8 (17.8 to 17.8) n=7 | 53.7 (53.5 to 54.1) n=7 |  |
| 1M actors | kill | ns | 11 (10.9 to 11) n=7 | 27.4 (27.3 to 27.5) n=7 |  |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default |
| --- | --- | --- | ---: |
| 1k actors | spawn_cold | ns | 455.5 |
| 1k actors | spawn_and_start_cold | ns | 487.9 |
| 1k actors | stop_by_message | ns | 673.0 |
| 1k actors | spawn_warm | ns | 523.2 |
| 1k actors | spawn_and_start_warm | ns | 554.3 |
| 1k actors | kill | ns | 497.6 |
| 10k actors | spawn_cold | ns | 525.2 |
| 10k actors | spawn_and_start_cold | ns | 527.8 |
| 10k actors | stop_by_message | ns | 479.1 |
| 10k actors | spawn_warm | ns | 517.0 |
| 10k actors | spawn_and_start_warm | ns | 518.9 |
| 10k actors | kill | ns | 658.5 |
| 100k actors | spawn_cold | ns | 621.4 |
| 100k actors | spawn_and_start_cold | ns | 622.8 |
| 100k actors | stop_by_message | ns | 675.4 |
| 100k actors | spawn_warm | ns | 612.5 |
| 100k actors | spawn_and_start_warm | ns | 613.9 |
| 100k actors | kill | ns | 762.8 |

## 2. Memory per idle actor

| point | metric | unit | blood-native | blood-guest | beam | beam (hibernated) |
| --- | --- | --- | ---: | ---: | ---: | ---: |
| 1k actors | own_accounting | B | 61 (61 to 61) n=7 | 222.1 (222.1 to 222.1) n=7 | 2 635 (2 635 to 2 635) n=7 | 828.8 (828.7 to 828.8) n=7 |
| 1k actors | process_bytes | B | 16 (16 to 16) n=7 | 176.0 (176.0 to 176.0) n=7 | 2 616 (2 616 to 2 616) n=7 | 2 616 (2 616 to 2 616) n=7 |
| 1k actors | footprint | B | 213.0 (213.0 to 213.0) n=7 | 458.8 (458.8 to 458.8) n=7 | 1 032 (1 032 to 1 032) n=7 | 639.0 (639.0 to 639.0) n=7 |
| 1k actors | peak_footprint | B | 213.0 (213.0 to 213.0) n=7 | 491.5 (491.5 to 491.5) n=7 | 1 081 (1 081 to 1 081) n=7 | 639.0 (639.0 to 639.0) n=7 |
| 1k actors | runtime_at_rest | MB | 1.15 (1.13 to 1.15) n=7 | 1.16 (1.16 to 1.16) n=7 | 64.1 (63.8 to 64.1) n=7 | 64 (63.9 to 64.2) n=7 |
| 10k actors | own_accounting | B | 98.3 (98.3 to 98.3) n=7 | 360.1 (360.1 to 360.1) n=7 | 2 625 (2 625 to 2 625) n=7 | 817.4 (817.4 to 817.4) n=7 |
| 10k actors | process_bytes | B | 16 (16 to 16) n=7 | 176.0 (176.0 to 176.0) n=7 | 2 616 (2 616 to 2 616) n=7 | 2 616 (2 616 to 2 616) n=7 |
| 10k actors | footprint | B | 116.3 (116.3 to 116.3) n=7 | 458.8 (458.8 to 458.8) n=7 | 2 438 (2 438 to 2 440) n=7 | 768.4 (768.4 to 770.1) n=7 |
| 10k actors | peak_footprint | B | 116.3 (116.3 to 116.3) n=7 | 458.8 (458.8 to 458.8) n=7 | 2 446 (2 446 to 2 448) n=7 | 768.4 (768.4 to 770.1) n=7 |
| 10k actors | runtime_at_rest | MB | 1.15 (1.15 to 1.15) n=7 | 1.16 (1.16 to 1.16) n=7 | 63.9 (63.8 to 64.2) n=7 | 64 (63.8 to 64.2) n=7 |
| 100k actors | own_accounting | B | 78.6 (78.6 to 78.6) n=7 | 288.3 (288.3 to 288.3) n=7 | 2 624 (2 624 to 2 624) n=7 | 816.4 (816.4 to 816.4) n=7 |
| 100k actors | process_bytes | B | 16 (16 to 16) n=7 | 176.0 (176.0 to 176.0) n=7 | 2 616 (2 616 to 2 616) n=7 | 2 616 (2 616 to 2 616) n=7 |
| 100k actors | footprint | B | 88.1 (88.1 to 88.1) n=7 | 254.0 (254.0 to 254.0) n=7 | 2 618 (2 618 to 2 618) n=7 | 820.2 (820.2 to 820.3) n=7 |
| 100k actors | peak_footprint | B | 88.1 (88.1 to 88.1) n=7 | 254.0 (254.0 to 254.0) n=7 | 2 619 (2 619 to 2 619) n=7 | 820.2 (820.2 to 820.3) n=7 |
| 100k actors | runtime_at_rest | MB | 1.15 (1.15 to 1.15) n=7 | 1.16 (1.16 to 1.16) n=7 | 64.2 (63.9 to 64.2) n=7 | 64 (63.8 to 64.1) n=7 |
| 1M actors | own_accounting | B | 62.9 (62.9 to 62.9) n=7 | 230.7 (230.7 to 230.7) n=7 |  | 816.4 (816.4 to 816.4) n=7 |
| 1M actors | process_bytes | B | 16 (16 to 16) n=7 | 176.0 (176.0 to 176.0) n=7 |  | 2 616 (2 616 to 2 616) n=7 |
| 1M actors | footprint | B | 63.3 (63.3 to 63.3) n=7 | 224.0 (224.0 to 224.0) n=7 |  | 824.7 (824.7 to 824.7) n=7 |
| 1M actors | peak_footprint | B | 63.3 (63.3 to 63.3) n=7 | 224.0 (224.0 to 224.0) n=7 |  | 824.7 (824.7 to 824.7) n=7 |
| 1M actors | runtime_at_rest | MB | 1.15 (1.13 to 1.15) n=7 | 1.16 (1.16 to 1.16) n=7 |  | 64 (63.8 to 64.1) n=7 |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default | beam-default (hibernated) |
| --- | --- | --- | ---: | ---: |
| 1k actors | own_accounting | B | 2 648 | 821.6 |
| 1k actors | process_bytes | B | 2 616 | 2 616 |
| 1k actors | footprint | B | 1 589 | 1 507 |
| 1k actors | peak_footprint | B | 1 704 | 1 507 |
| 1k actors | runtime_at_rest | MB | 70.6 | 70.3 |
| 10k actors | own_accounting | B | 2 624 | 817.1 |
| 10k actors | process_bytes | B | 2 616 | 2 616 |
| 10k actors | footprint | B | 2 489 | 1 239 |
| 10k actors | peak_footprint | B | 2 502 | 1 240 |
| 10k actors | runtime_at_rest | MB | 71.1 | 71 |
| 100k actors | own_accounting | B | 2 624 | 816.4 |
| 100k actors | process_bytes | B | 2 616 | 2 616 |
| 100k actors | footprint | B | 2 625 | 938.8 |
| 100k actors | peak_footprint | B | 2 626 | 938.8 |
| 100k actors | runtime_at_rest | MB | 70.8 | 70.2 |
| 1M actors | own_accounting | B |  | 816.2 |
| 1M actors | process_bytes | B |  | 2 616 |
| 1M actors | footprint | B |  | 854.5 |
| 1M actors | peak_footprint | B |  | 854.5 |
| 1M actors | runtime_at_rest | MB |  | 70 |

## 4. Two actors, one small message: time per one-way message (each sample is the mean of a batch)

| point | metric | unit | blood-native | blood-guest | beam |
| --- | --- | --- | ---: | ---: | ---: |
| alone | heap_bytes_per_send | B | 0 (0 to 0) n=7 | 314.8 (314.8 to 314.8) n=7 |  |
| alone | buffer_copies_per_send | copies | 0 (0 to 0) n=7 | 0 (0 to 0) n=7 |  |
| alone | one_way_batch_mean P50 | ns | 20 (19.9 to 20.9) n=7 | 118.4 (117.8 to 125.5) n=7 | 223.9 (212.2 to 234.4) n=7 |
| alone | one_way_batch_mean P95 | ns | 21.7 (20.4 to 22.5) n=7 | 126.1 (124.6 to 129.4) n=7 | 238.4 (221.8 to 243.5) n=7 |
| alone | one_way_batch_mean P99 | ns | 25.7 (23.8 to 26.4) n=7 | 130.3 (127.4 to 132.2) n=7 | 245.2 (230.1 to 252.7) n=7 |
| alone | one_way_batch_mean max | ns | 33.5 (25.9 to 33.5) n=7 | 211.4 (133.0 to 211.4) n=7 | 327.0 (242.0 to 327.0) n=7 |
| alone | message_inline_bytes | B | 16 (16 to 16) n=7 | 32 (32 to 32) n=7 |  |
| alone | message_copied | B |  |  | 32 (32 to 32) n=7 |
| alone | receiver_heap_bytes | B |  |  | 4 872 (4 872 to 4 872) n=7 |
| 100k idle beside | heap_bytes_per_send | B | 0 (0 to 0) n=7 | 314.8 (314.8 to 314.8) n=7 |  |
| 100k idle beside | buffer_copies_per_send | copies | 0 (0 to 0) n=7 | 0 (0 to 0) n=7 |  |
| 100k idle beside | one_way_batch_mean P50 | ns | 20 (20 to 20.1) n=7 | 118.0 (117.5 to 121.4) n=7 | 221.0 (215.4 to 229.9) n=7 |
| 100k idle beside | one_way_batch_mean P95 | ns | 21.7 (20.5 to 22.8) n=7 | 125.8 (124.2 to 129.6) n=7 | 238.2 (224.2 to 248.1) n=7 |
| 100k idle beside | one_way_batch_mean P99 | ns | 25.8 (23.7 to 26.7) n=7 | 130.9 (127.1 to 134.1) n=7 | 247.0 (229.1 to 254.3) n=7 |
| 100k idle beside | one_way_batch_mean max | ns | 33.1 (28.2 to 33.1) n=7 | 144.6 (133.0 to 144.6) n=7 | 266.5 (234.7 to 266.5) n=7 |
| 100k idle beside | message_inline_bytes | B | 16 (16 to 16) n=7 | 32 (32 to 32) n=7 |  |
| 100k idle beside | message_copied | B |  |  | 32 (32 to 32) n=7 |
| 100k idle beside | receiver_heap_bytes | B |  |  | 4 872 (4 872 to 4 872) n=7 |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default | beam-polling |
| --- | --- | --- | ---: | ---: |
| alone | message_copied | B | 32 | 32 |
| alone | one_way_batch_mean P50 | ns | 217.8 | 878.6 |
| alone | one_way_batch_mean P95 | ns | 227.0 | 913.1 |
| alone | one_way_batch_mean P99 | ns | 235.6 | 925.8 |
| alone | one_way_batch_mean max | ns | 250.0 | 1 022 |
| alone | receiver_heap_bytes | B | 4 872 | 4 872 |
| 100k idle beside | message_copied | B | 32 | 32 |
| 100k idle beside | one_way_batch_mean P50 | ns | 217.0 | 861.3 |
| 100k idle beside | one_way_batch_mean P95 | ns | 228.1 | 908.1 |
| 100k idle beside | one_way_batch_mean P99 | ns | 234.7 | 916.9 |
| 100k idle beside | one_way_batch_mean max | ns | 240.3 | 929.4 |
| 100k idle beside | receiver_heap_bytes | B | 4 872 | 4 872 |

## 5. Throughput: every actor of a ring holds a token

| point | metric | unit | blood-native | blood-guest | beam |
| --- | --- | --- | ---: | ---: | ---: |
| 1k actors, in order | message | ns | 23.6 (23.5 to 23.7) n=7 | 116.7 (116.6 to 117.0) n=7 | 231.9 (229.2 to 243.9) n=7 |
| 1k actors, in order | turns_per_message | turns | 0.999 (0.999 to 0.999) n=7 | 0.999 (0.999 to 0.999) n=7 |  |
| 10k actors, in order | message | ns | 24.2 (24.1 to 24.3) n=7 | 160.3 (158.3 to 181.4) n=7 | 277.8 (276.3 to 297.2) n=7 |
| 10k actors, in order | turns_per_message | turns | 1 (1 to 1) n=7 | 1 (1 to 1) n=7 |  |
| 100k actors, in order | message | ns | 24.2 (24.1 to 25.3) n=7 | 199.3 (194.3 to 219.9) n=7 | 323.2 (314.3 to 350.6) n=7 |
| 100k actors, in order | turns_per_message | turns | 1 (1 to 1) n=7 | 1 (1 to 1) n=7 |  |
| 1M actors, in order | message | ns | 22.9 (22.8 to 22.9) n=7 |  |  |
| 1M actors, in order | turns_per_message | turns | 1 (1 to 1) n=7 |  |  |
| 1k actors, shuffled | message | ns | 23.8 (23.8 to 23.9) n=7 | 119.2 (119.1 to 123.3) n=7 | 242.1 (240.0 to 252.8) n=7 |
| 1k actors, shuffled | turns_per_message | turns | 0.999 (0.999 to 0.999) n=7 | 0.999 (0.999 to 0.999) n=7 |  |
| 10k actors, shuffled | message | ns | 29.2 (29 to 30.2) n=7 | 172.4 (169.0 to 200.5) n=7 | 303.9 (302.0 to 330.4) n=7 |
| 10k actors, shuffled | turns_per_message | turns | 1 (1 to 1) n=7 | 1 (1 to 1) n=7 |  |
| 100k actors, shuffled | message | ns | 31.3 (30.6 to 32.6) n=7 | 333.3 (327.7 to 382.0) n=7 | 478.6 (474.2 to 511.8) n=7 |
| 100k actors, shuffled | turns_per_message | turns | 1 (1 to 1) n=7 | 1 (1 to 1) n=7 |  |
| 1M actors, shuffled | message | ns | 157.0 (156.6 to 166.5) n=7 |  |  |
| 1M actors, shuffled | turns_per_message | turns | 1 (1 to 1) n=7 |  |  |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default |
| --- | --- | --- | ---: |
| 1k actors, in order | message | ns | 43.5 |
| 10k actors, in order | message | ns | 55.8 |
| 1k actors, shuffled | message | ns | 54.3 |
| 10k actors, shuffled | message | ns | 56.4 |

## 6. Large messages between two actors: time per one-way message (each sample is the mean of a batch)

| point | metric | unit | blood-native (move) | blood-native (deep copy) | blood-guest (list) | beam (list) | beam (binary) | beam (literal) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1k rows | heap_bytes_per_send | B | 0 (0 to 0) n=7 | 23 888 (23 888 to 23 888) n=7 | 375 256 (375 256 to 375 256) n=7 |  |  |  |
| 1k rows | buffer_copies_per_send | copies | 0 (0 to 0) n=7 | 0.995 (0.995 to 0.995) n=7 | 0 (0 to 0) n=7 |  |  |  |
| 1k rows | one_way_batch_mean P50 | ns | 23.5 (23.4 to 24.2) n=7 | 333.3 (332.3 to 352.7) n=7 | 30 097 (29 361 to 30 180) n=7 | 18 008 (17 913 to 18 106) n=7 | 245.3 (238.6 to 252.4) n=7 | 229.1 (221.9 to 242.2) n=7 |
| 1k rows | one_way_batch_mean P95 | ns | 25.1 (24.2 to 26.1) n=7 | 358.1 (335.2 to 412.1) n=7 | 30 381 (29 671 to 31 400) n=7 | 18 490 (18 131 to 19 374) n=7 | 265.1 (249.4 to 275.1) n=7 | 244.9 (234.8 to 251.8) n=7 |
| 1k rows | one_way_batch_mean P99 | ns | 29.7 (28.1 to 30.5) n=7 |  |  |  | 274.9 (254.1 to 282.0) n=7 | 252.6 (241.7 to 259.2) n=7 |
| 1k rows | one_way_batch_mean max | ns | 40 (31.6 to 40) n=7 | 463.3 (375.0 to 463.3) n=7 | 32 338 (30 088 to 32 338) n=7 | 20 493 (18 264 to 20 493) n=7 | 346.2 (262.6 to 346.2) n=7 | 292.8 (248.7 to 292.8) n=7 |
| 1k rows | message_inline_bytes | B | 40 (40 to 40) n=7 | 40 (40 to 40) n=7 | 32 (32 to 32) n=7 |  |  |  |
| 1k rows | payload_bytes | B | 24 000 (24 000 to 24 000) n=7 | 24 000 (24 000 to 24 000) n=7 |  | 48 000 (48 000 to 48 000) n=7 | 24 000 (24 000 to 24 000) n=7 | 48 000 (48 000 to 48 000) n=7 |
| 1k rows | message_copied | B |  |  | 96 096 (96 096 to 96 096) n=7 | 48 040 (48 040 to 48 040) n=7 | 104.0 (104.0 to 104.0) n=7 | 40 (40 to 40) n=7 |
| 1k rows | receiver_heap_bytes | B |  |  |  | 459 040 (459 040 to 459 040) n=7 | 4 872 (4 872 to 4 872) n=7 | 4 872 (4 872 to 4 872) n=7 |
| 10k rows | heap_bytes_per_send | B | 0 (0 to 0) n=7 | 238 808 (238 808 to 238 808) n=7 | 3 096 452 (3 096 452 to 3 096 452) n=7 |  |  |  |
| 10k rows | buffer_copies_per_send | copies | 0 (0 to 0) n=7 | 0.995 (0.995 to 0.995) n=7 | 0 (0 to 0) n=7 |  |  |  |
| 10k rows | one_way_batch_mean P50 | ns | 23.6 (23.5 to 23.8) n=7 | 3 937 (3 865 to 3 946) n=7 | 292 563 (290 382 to 294 149) n=7 | 171 378 (171 000 to 172 686) n=7 | 358.9 (351.5 to 364.6) n=7 | 230.5 (222.7 to 236.5) n=7 |
| 10k rows | one_way_batch_mean P95 | ns | 25.3 (24.6 to 27.1) n=7 | 4 046 (3 988 to 4 094) n=7 | 309 219 (293 470 to 368 002) n=7 | 182 708 (172 102 to 215 850) n=7 | 383.9 (365.1 to 389.6) n=7 | 240.9 (233.4 to 245.8) n=7 |
| 10k rows | one_way_batch_mean P99 | ns | 30.2 (28.9 to 31.2) n=7 |  |  |  | 390.5 (376.7 to 397.0) n=7 | 247.3 (238.4 to 253.5) n=7 |
| 10k rows | one_way_batch_mean max | ns | 36.3 (31.2 to 36.3) n=7 | 4 555 (4 072 to 4 555) n=7 | 445 841 (295 815 to 445 841) n=7 | 232 896 (172 351 to 232 896) n=7 | 455.1 (387.5 to 455.1) n=7 | 268.9 (243.1 to 268.9) n=7 |
| 10k rows | message_inline_bytes | B | 40 (40 to 40) n=7 | 40 (40 to 40) n=7 | 32 (32 to 32) n=7 |  |  |  |
| 10k rows | payload_bytes | B | 240 000 (240 000 to 240 000) n=7 | 240 000 (240 000 to 240 000) n=7 |  | 480 000 (480 000 to 480 000) n=7 | 240 000 (240 000 to 240 000) n=7 | 480 000 (480 000 to 480 000) n=7 |
| 10k rows | message_copied | B |  |  | 960 096 (960 096 to 960 096) n=7 | 480 040 (480 040 to 480 040) n=7 | 104.0 (104.0 to 104.0) n=7 | 40 (40 to 40) n=7 |
| 10k rows | receiver_heap_bytes | B |  |  |  | 3 626 440 (3 146 400 to 3 626 440) n=7 | 2 272 (2 272 to 2 272) n=7 | 4 872 (4 872 to 4 872) n=7 |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default (list) | beam-default (binary) | beam-default (literal) |
| --- | --- | --- | ---: | ---: | ---: |
| 1k rows | message_copied | B | 48 040 | 104.0 | 40 |
| 1k rows | one_way_batch_mean P50 | ns | 18 061 | 258.8 | 224.4 |
| 1k rows | one_way_batch_mean max | ns | 19 507 | 289.4 | 246.9 |
| 1k rows | payload_bytes | B | 48 000 | 24 000 | 48 000 |
| 1k rows | receiver_heap_bytes | B | 459 040 | 4 872 | 4 872 |
| 1k rows | one_way_batch_mean P95 | ns |  | 270.4 | 234.8 |
| 10k rows | message_copied | B | 480 040 | 104.0 | 40 |
| 10k rows | one_way_batch_mean P50 | ns | 170 367 | 368.6 | 231.3 |
| 10k rows | one_way_batch_mean max | ns | 177 541 | 394.0 | 253.2 |
| 10k rows | payload_bytes | B | 480 000 | 240 000 | 480 000 |
| 10k rows | receiver_heap_bytes | B | 3 626 440 | 2 272 | 4 872 |
| 10k rows | one_way_batch_mean P95 | ns |  | 379.8 | 240.2 |

## 7. Fairness: delay between sending and handling, among greedy actors

| point | metric | unit | blood-native | beam |
| --- | --- | --- | ---: | ---: |
| 1 greedy, 1k small | greedy_iteration | ns | 4.01 (4.01 to 4.02) n=7 | 6.89 (6.87 to 6.92) n=7 |
| 1 greedy, 1k small | delay P50 | ns | 16 167 (16 167 to 16 167) n=7 | 24 458 (24 417 to 24 542) n=7 |
| 1 greedy, 1k small | delay P95 | ns | 16 334 (16 334 to 16 833) n=7 | 25 708 (25 500 to 27 875) n=7 |
| 1 greedy, 1k small | delay P99 | ns | 22 708 (21 333 to 23 541) n=7 | 34 833 (33 292 to 36 250) n=7 |
| 1 greedy, 1k small | delay P99.9 | ns | 31 708 (29 417 to 33 875) n=7 | 42 209 (40 000 to 46 666) n=7 |
| 1 greedy, 1k small | delay max | ns | 59 042 (31 667 to 59 042) n=7 | 52 792 (41 583 to 52 792) n=7 |
| 10 greedy, 1k small | greedy_iteration | ns | 3.92 (3.92 to 3.94) n=7 | 6.4 (6.38 to 6.77) n=7 |
| 10 greedy, 1k small | delay P50 | ns | 158 917 (158 917 to 158 958) n=7 | 227 916 (227 292 to 249 250) n=7 |
| 10 greedy, 1k small | delay P95 | ns | 171 959 (170 125 to 174 500) n=7 | 250 625 (242 667 to 255 166) n=7 |
| 10 greedy, 1k small | delay P99 | ns | 180 750 (177 125 to 182 000) n=7 | 261 000 (253 292 to 267 292) n=7 |
| 10 greedy, 1k small | delay P99.9 | ns | 195 417 (186 917 to 206 292) n=7 | 310 458 (269 375 to 360 250) n=7 |
| 10 greedy, 1k small | delay max | ns | 213 792 (195 333 to 213 792) n=7 | 437 125 (285 541 to 437 125) n=7 |
| 100 greedy, 1k small | greedy_iteration | ns | 3.91 (3.9 to 3.96) n=7 | 6.3 (6.26 to 6.32) n=7 |
| 100 greedy, 1k small | delay P50 | ns | 1 596 709 (1 594 708 to 1 602 000) n=7 | 2 272 458 (2 263 125 to 2 278 416) n=7 |
| 100 greedy, 1k small | delay P95 | ns | 1 631 625 (1 616 042 to 1 736 042) n=7 | 2 306 375 (2 287 166 to 2 331 917) n=7 |
| 100 greedy, 1k small | delay P99 | ns | 1 734 500 (1 632 375 to 1 745 167) n=7 | 2 368 083 (2 302 416 to 2 469 500) n=7 |
| 100 greedy, 1k small | delay P99.9 | ns | 1 822 875 (1 647 833 to 1 863 625) n=7 | 2 490 250 (2 304 250 to 2 523 916) n=7 |
| 100 greedy, 1k small | delay max | ns | 1 863 750 (1 647 875 to 1 863 750) n=7 | 2 524 000 (2 304 333 to 2 524 000) n=7 |
| 10 greedy, 100k small | greedy_iteration | ns | 3.93 (3.93 to 3.96) n=7 | 6.42 (6.39 to 6.43) n=7 |
| 10 greedy, 100k small | delay P50 | ns | 158 958 (158 917 to 158 959) n=7 | 228 500 (227 667 to 228 750) n=7 |
| 10 greedy, 100k small | delay P95 | ns | 171 917 (170 250 to 174 083) n=7 | 245 167 (242 209 to 247 541) n=7 |
| 10 greedy, 100k small | delay P99 | ns | 180 709 (177 250 to 185 875) n=7 | 259 417 (253 417 to 262 375) n=7 |
| 10 greedy, 100k small | delay P99.9 | ns | 196 250 (189 000 to 200 834) n=7 | 281 792 (276 792 to 297 000) n=7 |
| 10 greedy, 100k small | delay max | ns | 231 791 (193 583 to 231 791) n=7 | 327 666 (281 750 to 327 666) n=7 |
| 1 greedy with long steps, 1k small | greedy_iteration | ns | 3.88 (3.88 to 3.88) n=7 |  |
| 1 greedy with long steps, 1k small | delay P50 | ns | 24 852 792 (24 829 000 to 24 863 750) n=7 | 25 500 (25 333 to 25 625) n=7 |
| 1 greedy with long steps, 1k small | delay P95 | ns | 24 932 917 (24 896 167 to 24 967 958) n=7 | 26 625 (25 959 to 31 042) n=7 |
| 1 greedy with long steps, 1k small | delay P99 | ns | 24 968 417 (24 900 625 to 25 101 292) n=7 | 32 833 (26 500 to 38 000) n=7 |
| 1 greedy with long steps, 1k small | delay max | ns | 25 101 375 (24 900 667 to 25 101 375) n=7 | 38 208 (26 750 to 38 208) n=7 |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default |
| --- | --- | --- | ---: |
| 1 greedy, 1k small | delay P50 | ns | 2 542 |
| 1 greedy, 1k small | delay P95 | ns | 6 084 |
| 1 greedy, 1k small | delay P99 | ns | 12 083 |
| 1 greedy, 1k small | delay P99.9 | ns | 19 208 |
| 1 greedy, 1k small | delay max | ns | 38 083 |
| 10 greedy, 1k small | greedy_iteration | ns | 1.16 |
| 10 greedy, 1k small | delay P50 | ns | 24 666 |
| 10 greedy, 1k small | delay P95 | ns | 97 042 |
| 10 greedy, 1k small | delay P99 | ns | 193 041 |
| 10 greedy, 1k small | delay P99.9 | ns | 1 666 042 |
| 10 greedy, 1k small | delay max | ns | 5 456 834 |
| 100 greedy, 1k small | greedy_iteration | ns | 1.13 |
| 100 greedy, 1k small | delay P50 | ns | 351 916 |
| 100 greedy, 1k small | delay P95 | ns | 1 163 917 |
| 100 greedy, 1k small | delay P99 | ns | 1 561 125 |
| 100 greedy, 1k small | delay max | ns | 2 542 542 |
| 10 greedy, 100k small | greedy_iteration | ns | 1.16 |
| 10 greedy, 100k small | delay P50 | ns | 30 291 |
| 10 greedy, 100k small | delay P95 | ns | 90 708 |
| 10 greedy, 100k small | delay P99 | ns | 180 500 |
| 10 greedy, 100k small | delay P99.9 | ns | 1 554 875 |
| 10 greedy, 100k small | delay max | ns | 2 271 709 |
| 1 greedy with long steps, 1k small | delay P50 | ns | 2 334 |
| 1 greedy with long steps, 1k small | delay P95 | ns | 6 625 |
| 1 greedy with long steps, 1k small | delay max | ns | 8 375 |

## 8. Round trip of a request while other actors compute

| point | metric | unit | blood-native | beam | beam (high priority) |
| --- | --- | --- | ---: | ---: | ---: |
| 1 greedy | greedy_iteration | ns | 3.92 (3.91 to 4.17) n=7 | 6.4 (6.38 to 6.91) n=7 |  |
| 1 greedy | round_trip P50 | ns | 31 834 (31 833 to 33 583) n=7 | 45 625 (45 500 to 48 250) n=7 | 500.0 (500.0 to 542.0) n=7 |
| 1 greedy | round_trip P95 | ns | 34 917 (32 000 to 40 041) n=7 | 50 667 (47 208 to 70 291) n=7 | 625.0 (583.0 to 666.0) n=7 |
| 1 greedy | round_trip P99 | ns | 43 625 (38 625 to 45 208) n=7 | 64 625 (57 250 to 74 000) n=7 | 750.0 (708.0 to 792.0) n=7 |
| 1 greedy | round_trip P99.9 | ns | 50 042 (47 916 to 55 917) n=7 | 80 541 (63 542 to 115 292) n=7 | 1 750 (1 458 to 2 083) n=7 |
| 1 greedy | round_trip max | ns | 105 250 (53 250 to 105 250) n=7 | 179 459 (70 333 to 179 459) n=7 | 21 958 (7 625 to 21 958) n=7 |
| 8 greedy | greedy_iteration | ns | 3.91 (3.91 to 4) n=7 | 6.31 (6.31 to 6.5) n=7 |  |
| 8 greedy | round_trip P50 | ns | 253 958 (253 916 to 254 083) n=7 | 361 041 (360 500 to 370 291) n=7 | 500.0 (500.0 to 542.0) n=7 |
| 8 greedy | round_trip P95 | ns | 277 500 (268 625 to 284 834) n=7 | 385 917 (376 375 to 398 959) n=7 | 625.0 (542.0 to 666.0) n=7 |
| 8 greedy | round_trip P99 | ns | 286 750 (277 625 to 294 209) n=7 | 399 000 (388 250 to 412 083) n=7 | 750.0 (667.0 to 792.0) n=7 |
| 8 greedy | round_trip P99.9 | ns | 326 250 (291 500 to 402 375) n=7 | 417 875 (407 416 to 562 208) n=7 | 1 916 (1 500 to 2 458) n=7 |
| 8 greedy | round_trip max | ns | 444 833 (302 666 to 444 833) n=7 | 578 292 (430 833 to 578 292) n=7 | 33 375 (7 542 to 33 375) n=7 |
| 64 greedy | greedy_iteration | ns | 3.92 (3.91 to 3.95) n=7 | 6.35 (6.31 to 6.49) n=7 |  |
| 64 greedy | round_trip P50 | ns | 2 047 625 (2 046 167 to 2 052 250) n=7 | 2 912 833 (2 906 166 to 2 929 500) n=7 | 500.0 (500.0 to 542.0) n=7 |
| 64 greedy | round_trip P95 | ns | 2 097 417 (2 074 625 to 2 219 000) n=7 | 3 153 958 (2 947 458 to 3 361 959) n=7 | 625.0 (542.0 to 708.0) n=7 |
| 64 greedy | round_trip P99 | ns | 2 230 500 (2 090 875 to 2 270 917) n=7 | 3 309 500 (3 012 292 to 4 051 292) n=7 | 791.0 (708.0 to 833.0) n=7 |
| 64 greedy | round_trip P99.9 | ns | 2 309 959 (2 206 750 to 2 699 250) n=7 | 4 503 334 (3 179 083 to 5 600 042) n=7 | 3 917 (1 584 to 18 791) n=7 |
| 64 greedy | round_trip max | ns | 2 782 542 (2 215 750 to 2 782 542) n=7 | 5 984 375 (3 265 833 to 5 984 375) n=7 | 20 500 (1 750 to 20 500) n=7 |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default | beam-default (high priority) |
| --- | --- | --- | ---: | ---: |
| 1 greedy | round_trip P50 | ns | 542.0 | 542.0 |
| 1 greedy | round_trip P95 | ns | 12 417 | 708.0 |
| 1 greedy | round_trip P99 | ns | 13 833 | 792.0 |
| 1 greedy | round_trip max | ns | 45 792 | 21 375 |
| 8 greedy | greedy_iteration | ns | 1.15 |  |
| 8 greedy | round_trip P50 | ns | 71 083 | 1 084 |
| 8 greedy | round_trip P95 | ns | 116 666 | 9 750 |
| 8 greedy | round_trip P99 | ns | 191 709 | 21 375 |
| 8 greedy | round_trip max | ns | 3 497 167 | 1 836 542 |
| 64 greedy | greedy_iteration | ns | 1.19 |  |
| 64 greedy | round_trip P50 | ns | 503 167 | 959.0 |
| 64 greedy | round_trip P95 | ns | 846 000 | 15 208 |
| 64 greedy | round_trip P99 | ns | 2 289 750 | 31 625 |
| 64 greedy | round_trip max | ns | 9 292 583 | 249 916 |

## 9. From a child's failure to its replacement handling a message

| point | metric | unit | blood-native | beam |
| --- | --- | --- | ---: | ---: |
| 1 children, 1k restarts | restart_cycle | ns | 235.8 (234.9 to 1 114) n=7 | 3 024 (2 941 to 3 902) n=7 |
| 1 children, 1k restarts | recovery P50 | ns | 167.0 (167.0 to 167.0) n=7 | 2 125 (2 042 to 2 166) n=7 |
| 1 children, 1k restarts | recovery P95 | ns | 208.0 (167.0 to 209.0) n=7 | 3 167 (3 084 to 3 291) n=7 |
| 1 children, 1k restarts | recovery P99 | ns | 292.0 (209.0 to 333.0) n=7 | 5 209 (4 875 to 5 459) n=7 |
| 1 children, 1k restarts | recovery max | ns | 6 666 (1 500 to 6 666) n=7 | 25 417 (9 708 to 25 417) n=7 |
| 1 children, 1k restarts | restarts_per_second | 1/s | 4 241 026 (897 935 to 4 256 841) n=7 | 330 638 (256 309 to 339 972) n=7 |
| 1 children, 10k restarts | restart_cycle | ns | 231.8 (230.7 to 232.7) n=7 | 35 701 (35 620 to 35 978) n=7 |
| 1 children, 10k restarts | recovery P50 | ns | 167.0 (167.0 to 167.0) n=7 | 32 042 (31 875 to 32 209) n=7 |
| 1 children, 10k restarts | recovery P95 | ns | 208.0 (167.0 to 208.0) n=7 | 83 625 (83 417 to 83 917) n=7 |
| 1 children, 10k restarts | recovery P99 | ns | 209.0 (209.0 to 209.0) n=7 | 99 958 (98 500 to 100 958) n=7 |
| 1 children, 10k restarts | recovery P99.9 | ns | 792.0 (375.0 to 958.0) n=7 | 121 584 (119 709 to 124 458) n=7 |
| 1 children, 10k restarts | recovery max | ns | 18 334 (3 000 to 18 334) n=7 | 146 417 (129 209 to 146 417) n=7 |
| 1 children, 10k restarts | restarts_per_second | 1/s | 4 313 366 (4 296 533 to 4 334 478) n=7 | 28 010 (27 795 to 28 074) n=7 |
| 1k children, 1k restarts | restart_cycle | ns | 558.5 (550.6 to 575.0) n=7 | 11 873 (11 778 to 11 951) n=7 |
| 1k children, 1k restarts | recovery P50 | ns | 375.0 (375.0 to 416.0) n=7 | 8 084 (8 042 to 8 166) n=7 |
| 1k children, 1k restarts | recovery P95 | ns | 542.0 (542.0 to 583.0) n=7 | 21 208 (21 083 to 21 250) n=7 |
| 1k children, 1k restarts | recovery P99 | ns | 584.0 (584.0 to 584.0) n=7 | 22 958 (22 541 to 23 208) n=7 |
| 1k children, 1k restarts | recovery max | ns | 10 750 (1 167 to 10 750) n=7 | 121 333 (97 208 to 121 333) n=7 |
| 1k children, 1k restarts | restarts_per_second | 1/s | 1 790 379 (1 739 130 to 1 816 118) n=7 | 84 223 (83 674 to 84 903) n=7 |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default |
| --- | --- | --- | ---: |
| 1 children, 1k restarts | restart_cycle | ns | 3 335 |
| 1 children, 1k restarts | recovery P50 | ns | 2 250 |
| 1 children, 1k restarts | recovery P95 | ns | 3 709 |
| 1 children, 1k restarts | recovery P99 | ns | 7 250 |
| 1 children, 1k restarts | recovery max | ns | 16 542 |
| 1 children, 1k restarts | restarts_per_second | 1/s | 299 816 |
| 1 children, 10k restarts | restart_cycle | ns | 35 872 |
| 1 children, 10k restarts | recovery P50 | ns | 32 375 |
| 1 children, 10k restarts | recovery P95 | ns | 83 708 |
| 1 children, 10k restarts | recovery P99 | ns | 97 875 |
| 1 children, 10k restarts | recovery max | ns | 136 458 |
| 1 children, 10k restarts | restarts_per_second | 1/s | 27 877 |
| 1k children, 1k restarts | restart_cycle | ns | 14 861 |
| 1k children, 1k restarts | recovery P50 | ns | 9 709 |
| 1k children, 1k restarts | recovery P95 | ns | 25 834 |
| 1k children, 1k restarts | recovery P99 | ns | 34 250 |
| 1k children, 1k restarts | recovery max | ns | 138 292 |
| 1k children, 1k restarts | restarts_per_second | 1/s | 67 288 |

## 10. Churn at a constant population: time per actor started and ended

| point | metric | unit | blood-native | blood-guest | beam |
| --- | --- | --- | ---: | ---: | ---: |
| 1k live | spawn_and_finish | ns | 20.8 (20.7 to 22.4) n=70 | 208.0 (207.1 to 229.3) n=70 | 421.0 (403.8 to 471.9) n=70 |
| 1k live | footprint after segment-0 | MB | 1.47 (1.47 to 1.47) n=7 | 1.92 (1.9 to 1.92) n=7 | 65.2 (65 to 65.4) n=7 |
| 1k live | footprint after segment-1 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 65.7 (65.6 to 65.9) n=7 |
| 1k live | footprint after segment-2 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 65.7 (65.6 to 65.9) n=7 |
| 1k live | footprint after segment-3 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 64.8 (64.7 to 65) n=7 |
| 1k live | footprint after segment-4 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 64.8 (64.7 to 65) n=7 |
| 1k live | footprint after segment-5 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 64.1 (64 to 64.3) n=7 |
| 1k live | footprint after segment-6 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 64.2 (64 to 64.4) n=7 |
| 1k live | footprint after segment-7 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 63.1 (62.9 to 64) n=7 |
| 1k live | footprint after segment-8 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 63.1 (62.9 to 63.3) n=7 |
| 1k live | footprint after segment-9 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 63.1 (63 to 63.3) n=7 |
| 1k live | footprint after segment-10 | MB | 1.49 (1.49 to 1.49) n=7 | 1.93 (1.92 to 1.93) n=7 | 63.1 (62.9 to 63.3) n=7 |
| 10k live | spawn_and_finish | ns | 21.4 (21.3 to 21.8) n=70 | 209.7 (208.3 to 259.7) n=70 | 436.6 (422.5 to 505.4) n=70 |
| 10k live | footprint after segment-0 | MB | 3.06 (3.06 to 3.06) n=7 | 8.77 (8.77 to 8.77) n=7 | 90.3 (90.1 to 90.4) n=7 |
| 10k live | footprint after segment-1 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 91.5 (91.4 to 91.6) n=7 |
| 10k live | footprint after segment-2 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 91.5 (90.4 to 91.6) n=7 |
| 10k live | footprint after segment-3 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 90.6 (90.4 to 90.7) n=7 |
| 10k live | footprint after segment-4 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 90.6 (90.4 to 90.7) n=7 |
| 10k live | footprint after segment-5 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 89.1 (88.9 to 89.2) n=7 |
| 10k live | footprint after segment-6 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 89.9 (89.7 to 89.9) n=7 |
| 10k live | footprint after segment-7 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 88.1 (87.9 to 88.1) n=7 |
| 10k live | footprint after segment-8 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 88.8 (88.6 to 88.9) n=7 |
| 10k live | footprint after segment-9 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 88.1 (87.9 to 88.8) n=7 |
| 10k live | footprint after segment-10 | MB | 3.06 (3.06 to 3.06) n=7 | 8.8 (8.8 to 8.8) n=7 | 88.7 (88.1 to 88.9) n=7 |
| 100k live | spawn_and_finish | ns | 24.4 (24.3 to 25.3) n=70 | 225.6 (224.6 to 280.5) n=70 | 485.7 (473.3 to 533.8) n=70 |
| 100k live | footprint after segment-0 | MB | 15.6 (15.6 to 15.6) n=7 | 55.9 (55.9 to 55.9) n=7 | 346.3 (346.3 to 346.8) n=7 |
| 100k live | footprint after segment-1 | MB | 15.6 (15.6 to 15.6) n=7 | 55.9 (55.9 to 56) n=7 | 346.8 (346.8 to 347.3) n=7 |
| 100k live | footprint after segment-2 | MB | 15.6 (15.6 to 15.6) n=7 | 55.9 (55.9 to 56) n=7 | 351.5 (351.4 to 351.9) n=7 |
| 100k live | footprint after segment-3 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 351.5 (351.4 to 351.9) n=7 |
| 100k live | footprint after segment-4 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 349.2 (349.2 to 349.7) n=7 |
| 100k live | footprint after segment-5 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 349.2 (349.2 to 349.7) n=7 |
| 100k live | footprint after segment-6 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 349.0 (349.0 to 349.5) n=7 |
| 100k live | footprint after segment-7 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 349.0 (349.0 to 349.5) n=7 |
| 100k live | footprint after segment-8 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 348.2 (348.1 to 349.1) n=7 |
| 100k live | footprint after segment-9 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 348.2 (348.1 to 348.6) n=7 |
| 100k live | footprint after segment-10 | MB | 15.6 (15.6 to 15.6) n=7 | 56 (55.9 to 56) n=7 | 348.2 (348.1 to 348.6) n=7 |

### For context only: one repetition, not comparable

| point | metric | unit | beam-default |
| --- | --- | --- | ---: |
| 1k live | spawn_and_finish | ns | 256.5 (255.7 to 257.3) n=10 |
| 1k live | footprint after segment-0 | MB | 72.3 |
| 1k live | footprint after segment-1 | MB | 90 |
| 1k live | footprint after segment-2 | MB | 93.1 |
| 1k live | footprint after segment-3 | MB | 98.4 |
| 1k live | footprint after segment-4 | MB | 98.5 |
| 1k live | footprint after segment-5 | MB | 98.1 |
| 1k live | footprint after segment-6 | MB | 99.7 |
| 1k live | footprint after segment-7 | MB | 103.8 |
| 1k live | footprint after segment-8 | MB | 107.6 |
| 1k live | footprint after segment-9 | MB | 106.1 |
| 1k live | footprint after segment-10 | MB | 106.4 |
| 10k live | spawn_and_finish | ns | 271.4 (268.7 to 274.2) n=10 |
| 10k live | footprint after segment-0 | MB | 97.4 |
| 10k live | footprint after segment-1 | MB | 196.5 |
| 10k live | footprint after segment-2 | MB | 195.4 |
| 10k live | footprint after segment-3 | MB | 242.0 |
| 10k live | footprint after segment-4 | MB | 226.7 |
| 10k live | footprint after segment-5 | MB | 223.3 |
| 10k live | footprint after segment-6 | MB | 222.3 |
| 10k live | footprint after segment-7 | MB | 218.3 |
| 10k live | footprint after segment-8 | MB | 201.3 |
| 10k live | footprint after segment-9 | MB | 203.1 |
| 10k live | footprint after segment-10 | MB | 200.1 |

