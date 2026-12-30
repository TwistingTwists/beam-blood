#!/usr/bin/env bun
import assert from "node:assert/strict";
import { $ } from "bun";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const vm = resolve(process.env.VM ?? "./vm-cli");
const elixir = !Bun.argv.includes("--erlang-only");
const info = 'io:format("~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';
const [otp, version, ...libs] = (await $`erl +S 1 -noshell -eval ${info}`.text()).trim().split(/\r?\n/);

assert.equal(otp, "29", "put OTP 29 on PATH");

const dir = await mkdtemp(join(tmpdir(), "beam-apps-"));
const paths = [dir, ...libs].flatMap(d => ["-pa", d]);

const steps = new Map([
  ["calls", [5, 30]],
  ["boundary", [25, 30]],
  // OTP 29's supervisor hibernates at 1000 ms before the test's next stop.
  ["restarts", [1000, 2100]],
  ["ordering", []],
  ["cancellation", [25]],
  ["retry", [10, 30]],
  ["storage", [10, 30, 70]],
]);

async function reference() {
  await $`erlc +deterministic -Werror -o ${dir} ${join(import.meta.dir, "sim_apps.erl")}`.quiet();

  if (elixir) {
    const compiler = process.env.ELIXIRC ?? "elixirc";

    await $`${compiler} -o ${dir} ${join(import.meta.dir, "sim_jobs.ex")}`;
  }

  // Isolate each test from the shell's trap_exit mailbox. Check return
  // values, leaving exact elapsed times to the virtual clock model.
  const evalCode = `lists:foreach(fun(F) ->
    {P,M}=spawn_monitor(fun() -> 0=apply(sim_apps,F,[]) end),
    receive {'DOWN',M,process,P,Why} -> normal=Why end
    end, [${[...steps.keys()].join(",")}]),
    ${elixir ? "0=sim_jobs:smoke()," : ""} halt().`;

  await $`timeout 15 erl +S 1 -pa ${dir} -kernel logger_level none -noshell -eval ${evalCode}`.quiet();
}

function check(mode: string, test: string, expected: number[]) {
  const name = test === "month" ? "sim_jobs" : "sim_apps";

  const result = Bun.spawnSync([
    "timeout", "-k", "2", "15", vm, ...paths, "--otp", otp, version,
    "--virtual-time", "0", "--sim-trace", "--seed", "42", name, test,
  ], { cwd: dir, env: { ...process.env, BLOOM_JIT: mode } });

  const out = result.stdout.toString().trim().split(/\r?\n/);
  const err = result.stderr.toString();
  const context = [mode, name, test, result.exitCode, ...out, err].join(" ");
  const jumps = Array.from(err.matchAll(/^sim jump (\d+)$/gm), m => Number(m[1]) / 1_000_000);

  assert.equal(result.exitCode, 0, context);
  assert.equal(out.pop(), "result 0", context);
  assert.deepEqual(jumps, expected, context);

  if (test === "boundary") assert.match(out.join(""), /^(pong|timeout)$/);

  if (test === "cancellation") assert.deepEqual(out, ["delivered"]);
}

try {
  await reference();

  if (elixir) steps.set("month", Array.from({ length: 30 }, (_, i) => (i + 1) * 86_400_000));

  for (const mode of ["off", "on", "check"]) {
    for (const [test, expected] of steps) check(mode, test, expected);
    process.stdout.write(mode + " passed " + [...steps.keys()].join(", ") + "\n");
  }
} finally {
  await rm(dir, { recursive: true, force: true });
}
