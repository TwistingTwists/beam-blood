# Timed application scenarios

With OTP 29, GNU timeout, Bun and a compatible Elixir compiler on PATH,
run `VM=./vm-cli bun compat/virtual_time/apps/run.ts`. Set `ELIXIRC` to
select another compiler. Use `--erlang-only` to omit the Elixir fixture.

The runner checks ordinary return values on stock OTP in fresh monitored
processes. It checks virtual deadlines independently with the same BEAM
files on Blood in off, on and check modes, using scheduler seed 42.

| Scenario | Expected observation |
| --- | --- |
| OTP gen_server | A 5 ms reply succeeds. A slower request times out 25 ms later. |
| Reply and timeout at 25 ms | Either result is legal. The next request succeeds and the mailbox contains no stale reply. |
| OTP supervisor | The first restart leaves a one-second window. Two subsequent stops at 2100 ms exceed the limit. The supervisor shuts down. |
| Monitored sender | Read messages in arrival order and require the payload before DOWN. |
| Cancellation at expiry | The virtual expiry batch delivers the message exactly once before cancellation. |
| Retry | The third attempt succeeds after delays of 10 and 20 ms. |
| Elixir recurring job | All thirty daily deadlines match the trace. OTP runs the same loop with a one-millisecond interval. |

The standalone entry point runs OTP library code without booting the kernel
logger. For the expected supervisor shutdown only, the fixture disables
supervisor reporting with OTP's logger_config when that service is absent.
The test exercises one real OTP supervisor and its workers. It does not
exercise a full OTP application boot or a production job queue.
