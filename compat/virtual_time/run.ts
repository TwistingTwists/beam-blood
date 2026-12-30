#!/usr/bin/env bun
// Run from the checkout with VM set to the executable and OTP 29 on PATH.
import { $ } from "bun";
import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const vm = resolve(process.env.VM ?? "./vm-cli");
const info = 'io:format("~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';
const [otp, version, ...libs] = (await $`erl +S 1 -noshell -eval ${info}`.text()).trim().split(/\r?\n/);

assert.equal(otp, "29", "put OTP 29 on PATH");

assert.equal(libs.length, 3);

const dir = await mkdtemp(join(tmpdir(), "beam-time-"));
const paths = [dir, ...libs].flatMap(d => ["-pa", d]);
const auto = ["--virtual-time", "1"];
const trace = [...auto, "--sim-trace"];

function run(mode: string, test: string, flags: string[], failure?: RegExp) {
  const args = [...paths, "--otp", otp, version, ...flags, "virtual_time", test];

  // Use a real host watchdog even if the simulated clock never advances.
  const result = Bun.spawnSync(["timeout", "-k", "2", "15", vm, ...args], {
    cwd: dir, env: { ...process.env, BLOOM_JIT: mode, BLOOM_JIT_STATS: "1" },
  });

  const out = result.stdout.toString().trim().split(/\r?\n/);
  const err = result.stderr.toString();
  const context = [mode, test, ...flags, result.exitCode, ...out, err].join(" ");

  if (failure) {
    assert.equal(result.exitCode, 2, context);
    assert.match(err, failure, context);
  } else {
    assert.equal(result.exitCode, 0, context);
    assert.equal(out.pop(), "result 0", context);
  }

  return {
    out,
    jumps: Array.from(err.matchAll(/^sim jump (\d+)$/gm), m => Number(m[1])),
    turns: err.split(/\r?\n/).filter(line => line.startsWith("sim turn ")),
  };
}

function checkMode(mode: string, oracle: string) {
  assert.deepEqual(run(mode, "portable", []).out, [oracle]);
  assert.deepEqual(run(mode, "portable", auto).out, [oracle]);
  assert.deepEqual(run(mode, "clocks", trace).jumps, [25_000_000]);
  assert.deepEqual(run(mode, "timers", trace).jumps, [24_000_000, 25_000_000, 32_000_000]);
  assert.deepEqual(run(mode, "stale", trace).jumps, [10_000_000]);
  assert.deepEqual(run(mode, "day", trace).jumps, [86_400_000_000_000]);
  run(mode, "manual", [...auto, "--advance", "0", "--advance", "24", "--advance", "1", "--advance", "75"]);
  run(mode, "manual", [...auto, "--advance", "24"], /manual steps exhausted/);
  run(mode, "day", [...auto, "--max-ms", "86399999"], /time limit/);
  run(mode, "busy", [...auto, "--max-events", "8"], /event limit/);
  run(mode, "busy", [...auto, "--max-turns", "64"], /turn limit/);
  process.stdout.write(mode + " real and virtual clocks, timers, stale PID, day, manual steps and limits passed\n");
}

function checkRace(mode: string) {
  const outcomes = new Set<string>();

  for (let seed = 1; seed <= 32 && outcomes.size < 2; seed++) {
    const flags = [...trace, "--seed", String(seed)];
    const a = run(mode, "race", flags);
    const b = run(mode, "race", flags);

    assert.equal(a.out.length, 1);
    assert.match(a.out[0], /^\{(left,right|right,left)\}$/);
    assert.ok(a.turns.length > 0, "missing decisions");
    assert.deepEqual(a.out, b.out);
    assert.deepEqual(a.turns, b.turns);
    outcomes.add(a.out[0]);
  }

  assert.equal(outcomes.size, 2, mode + " did not explore both sender orders");
  process.stdout.write(mode + " both legal sender orders reproduced with fixed seeds\n");
}

try {
  await $`erlc +deterministic -Werror -o ${dir} ${join(import.meta.dir, "virtual_time.erl")}`.quiet();
  const oracle = (await $`timeout 15 erl +S 1 -pa ${dir} -noshell -eval '0=virtual_time:portable(),halt().'`.text()).trim();

  assert.equal(oracle, "portable_ok");

  for (const flags of [
    ["--advance", "1"], ["--virtual-time", "-1"], [...auto, "--advance", "-1"],
    [...auto, "--schedulers", "2"], [...auto, "--seed", "bogus"],
  ]) run("off", "clocks", flags, /usage:/);

  run("off", "manual", [...auto, "--advance", "9000000000000"], /clock range/);

  const flags = [...trace, "--seed", "42"];
  const first = run("on", "race", flags);

  for (let i = 1; i < 100; i++) {
    assert.deepEqual(run("on", "race", flags), first);
  }

  process.stdout.write("100 identical seeded race outputs and decision traces\n");

  for (const mode of ["off", "on", "check"]) {
    checkMode(mode, oracle);
    checkRace(mode);
  }
} finally {
  await rm(dir, { recursive: true, force: true });
}
