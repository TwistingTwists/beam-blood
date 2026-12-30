# Experimental Blood BEAM results · 29 December 2026

These measurements cover the experimental AOT build on Blood 0.0.26, preserved as source on experiments/aot. See the [0.2.0 release measurements](changelog/0.2.0.md#performance) for all 32 workloads on the main runtime. The goal of running existing applications unchanged remains open.

## Compatibility

| Check | Observed result |
| --- | --- |
| Elixir | 9,549 passed, 0 failed, 13 Windows-only exclusions |
| Regression calls | 33,822 matched OTP 28.5 and 33,822 matched OTP 29.1.2. The 67,644 comparisons repeat the suite across two releases. |
| OTP 29 emulator inventory | 499 of 553 functions present. Presence does not guarantee correct behavior. |
| Phoenix LiveView | HTTP 200 and two WebSocket clicks moved the counter from 0 to 1 to 2 |
| Ash | Lolas supervisor started and queried PostgreSQL 18.7 with citext 1.8 |

The app checks were smoke tests. Boot comparisons are separate from regression calls and have two existing comparator exceptions.

## Execution time against OTP 29.1.2 JIT

All 17 answers matched. Six rotating rounds, median milliseconds per workload. OTP time divided by candidate time gives a 3.88× speedup for tuples and 2.95× for tail sum. Closures took 4% longer and maps 8% longer, rounded. Blood won 2 of 17 workloads. The geometric mean of Blood time divided by OTP time was 2.48×.

| Workload | OTP ms | Candidate ms | Candidate / OTP time |
|---|---:|---:|---:|
| fib | 27.542 | 60.915 | 2.21× |
| tak | 32.450 | 86.119 | 2.65× |
| reverse | 70.484 | 118.204 | 1.68× |
| quicksort | 75.475 | 266.550 | 3.53× |
| queens | 14.614 | 112.433 | 7.69× |
| sieve | 48.525 | 141.856 | 2.92× |
| floats | 37.778 | 134.552 | 3.56× |
| tuples | 29.872 | 7.695 | 0.26× |
| maps | 97.440 | 104.971 | 1.08× |
| parse | 18.511 | 129.231 | 6.98× |
| build | 16.774 | 124.249 | 7.41× |
| closures | 33.087 | 34.263 | 1.04× |
| catches | 72.854 | 249.792 | 3.43× |
| sum | 5.021 | 1.702 | 0.34× |
| tree | 2.913 | 6.689 | 2.30× |
| json | 8.128 | 60.371 | 7.43× |
| uri | 17.922 | 108.559 | 6.06× |
| Geometric mean | | | 2.48× |

## Phoenix HTTP

Both runtimes served the same compiled LiveView counter on loopback with one scheduler each. The order was OTP, Blood, Blood, OTP. Each trial used five warmup requests per client, then 100 measured requests at each concurrency level. Throughput uses total requests divided by total elapsed time. Latency percentiles pool both trials.

| Runtime | Clients | Requests | Requests/s | p50 ms | p95 ms | p99 ms |
|---|---:|---:|---:|---:|---:|---:|
| otp | 1 | 200 | 1219.7 | 0.811 | 0.899 | 0.969 |
| otp | 4 | 200 | 1667.1 | 2.368 | 2.581 | 3.024 |
| blood | 1 | 200 | 696.6 | 1.417 | 1.565 | 1.620 |
| blood | 4 | 200 | 751.3 | 5.280 | 5.617 | 5.804 |

At four clients, Blood handled 45% of OTP’s request rate. This exercise measured rendering and local HTTP handling. The Ash database smoke test ran separately.

## Measurement details

- Linux x86-64, Intel Core i5-4200U, four logical CPUs.
- The source snapshot is `experiments/aot` at `bca02ae`. The build used Blood 0.0.26 with `--opt 1` and selected BEAM inputs for ahead-of-time compilation.
- See `scripts/build-aot.ts`, `scripts/bench-aot.ts` and `bench/vm/sequential.erl` on that branch for the build, rotating runs and workloads. The table compares the compiled candidate directly with stock OTP 29.1.2 JIT. Lower time ratios are better.
- Executable SHA-256 for the measured build and Elixir rerun was `4f83c233e01fa78688bb2892216294ae9a360c0e4eddade7bba0c6144ff4b73b`.
- The original input bundle, application fixtures and raw logs remain local. The public source alone does not reproduce the exact build.
