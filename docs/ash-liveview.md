# Run a generated Ash and Phoenix LiveView app on beam-blood

The first end-to-end target is one unchanged application generated with
the command below. Any project name should work. Use pickle_ball_ash for
the first reproducible run. One working host suffices, including Linux
x86-64 or macOS ARM64. Prioritize failures on this path over benchmark
work. AOT and multi-VM simulation are paused.

## Original generator command

Run in Bash in a fresh workspace with an isolated development database.
The command downloads and executes an installer and runs setup. Review the
installer before executing it. Keep the generated lockfile and record
the installer revision or digest, host, OTP, Elixir and beam-blood commit.

```bash
sh <(curl 'https://ash-hq.org/install/pickle_ball_ash?install=phoenix') \
    && cd pickle_ball_ash && mix igniter.install ash ash_phoenix \
    ash_postgres ash_authentication ash_authentication_phoenix ash_admin \
    ash_oban oban_web live_debugger usage_rules cinder \
    --auth-strategy password --auth-strategy magic_link --setup --yes
```

## Acceptance checklist

- [x] Capture a stock OTP control with the generated sources and locked dependencies. Record any generator failures separately.
- [x] Build beam-blood main with JIT enabled. Verify the actual VM executable for Mix and the running server. Record JIT activity.
- [x] From clean build directories compile dependencies and the app with Mix on beam-blood. Run setup and migrations against a fresh isolated PostgreSQL database. Document any steps requiring stock OTP.
- [x] Start the Phoenix server on beam-blood. Exercise password registration and sign-in and a magic link via a local mail capture. Keep credentials and tokens out of logs.
- [x] In the same app, verify the HTTP page, WebSocket connection and an interactive LiveView update without a page reload. Capture the action and rendered result.
- [x] Exercise an Ash write and read through PostgreSQL. Restart the server and verify persistence. Check generated admin and Oban functionality and run the generated tests.
- [x] Save rerun commands, results and failures for this fixture.

## Linux x86-64 result, 2026-12-31

One generated pickle_ball_ash project passed. The installer SHA-256 was
`6a24a02dd59bd5fd04b117ffe74c8ccec6c87d82aca3967fc2773d8ab165ea1c`.
The mix.lock SHA-256 was
`b9b630a0a978a89528bd5ec73cb881cd9f7dc5f4125be92adffe6adf6ee0dc40`.
Repeat with another generated project before generalizing this result.

Stock OTP 29.1.2 and Elixir 1.20.5 generated the project. A host Git URL
rewrite required GIT_CONFIG_GLOBAL=/dev/null for HTTPS downloads. The
automatic initial Git commit lacked an author. Generation still completed.
Hex flagged Assent 0.2.13. Keep this fixture private and use synthetic data.

The v0.4.0 JIT compiled the dependencies and app from source. The VM
reported an ARM Mac to Elixir on Linux. After the fix in 3fd4834 the
app was recompiled and selected x64 tools. The generated tests used a
separate clean build with that fix throughout. All five passed on both
OTP and Blood. Blood reported 8,235 JIT modules compiled in the test run.

### Rerun

Copy the generated sources and dependency sources without build products
to a fresh directory. Use a dedicated PostgreSQL cluster on loopback.
Use an isolated OTP tree with its erts bin/beam.smp pointing to the
Blood CLI, followed by Elixir on PATH. Confirm the executable before
running Mix. Keep the asset tools from the generator available in the
parent of the dev build directory. The Tailwind download stalled during
this run, so the build reused its matching x64 executable and esbuild
and regenerated the CSS and JavaScript.

```bash
export BLOOM_JIT=on
elixir -e 'IO.puts(File.read_link!("/proc/self/exe"))'
BLOOM_JIT_STATS=1 mix compile
mix ash.setup
mix assets.build
mix run --no-compile priv/repo/seeds.exs
MIX_TEST_PARTITION=7 BLOOM_JIT_STATS=1 mix test
```

On both runtimes Phoenix development live reload injected an iframe into
AshAdmin's inline JavaScript. Start the app with development reload
disabled. This leaves the generated files unchanged and LiveView active.

```bash
PORT=41893 PHX_SERVER=true mix run --no-compile --no-start --no-halt -e '
  endpoint = PickleBallAshWeb.Endpoint
  settings = Application.fetch_env!(:pickle_ball_ash, endpoint)
  Application.put_env(:pickle_ball_ash, endpoint, Keyword.put(settings, :live_reload, []))
  {:ok, _} = Application.ensure_all_started(:pickle_ball_ash)
  IO.puts(File.read_link!("/proc/self/exe"))
'
```

In Chromium, register at /register, confirm through /dev/mailbox, then
use separate sessions for password and magic-link sign-in at /sign-in.
After a restart verify the confirmed account through Ash. The run also
inserted an expired token fixture and deleted it with Ash. All three
migrations ran. Two confirmed accounts remained after restart.

Select User in /admin/ and Queues in /oban. Both changed the rendered
page with bidirectional LiveView frames and unchanged browser time origin.
One LiveDebugger send tracing request failed with badarg. These checks
cover dashboard navigation and authentication, not every debugger or
background job feature.
