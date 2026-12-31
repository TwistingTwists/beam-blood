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

- [ ] Capture a stock OTP control with the generated sources and locked dependencies. Record any generator failures separately.
- [ ] Build beam-blood main with JIT enabled. Verify the actual VM executable for Mix and the running server. Record JIT activity.
- [ ] From clean build directories compile dependencies and the app with Mix on beam-blood. Run setup and migrations against a fresh isolated PostgreSQL database. Document any steps requiring stock OTP.
- [ ] Start the Phoenix server on beam-blood. Exercise password registration and sign-in and a magic link via a local mail capture. Keep credentials and tokens out of logs.
- [ ] In the same app, verify the HTTP page, WebSocket connection and an interactive LiveView update without a page reload. Capture the action and rendered result.
- [ ] Exercise an Ash write and read through PostgreSQL. Restart the server and verify persistence. Check generated admin and Oban functionality and run the generated tests.
- [ ] Save exact rerun commands, results and failures. Fix runtime incompatibilities and rerun unchanged sources. Repeat with a second project name before claiming generality.

Earlier Linux checks used Lolas for Ash startup and SQL and a separate
Phoenix counter for LiveView. Neither establishes this integrated result.
