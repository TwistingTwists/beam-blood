#!/usr/bin/env bun
// Run this modeled link under Blood virtual time. A guest assertion must
// catch the unsafe implementation on the very same delivery schedule.
import assert from "node:assert/strict";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { $ } from "bun";

const vm = resolve(process.env.VM ?? "./vm-cli");
const info = 'io:format("~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';
const [otp, version, ...libs] = (await $`erl +S 1 -noshell -eval ${info}`.text()).trim().split(/\r?\n/);

assert.equal(otp, "29", "put OTP 29 on PATH");

const dir = await mkdtemp(join(tmpdir(), "beam-link-"));
const paths = [dir, ...libs].flatMap(d => ["-pa", d]);
const timeline = "[{20,debit},{30,partition},{40,{drop,ack}},{50,{drop,debit}},{80,heal},{120,debit},{140,ack}]";

function check(mode: string, seed: string, safe: boolean) {
  const policy = safe ? "idempotent_retry" : "unsafe_retry";

  const result = Bun.spawnSync([
    "timeout", "-k", "2", "15", vm, ...paths, "--otp", otp, version, "--virtual-time", "0",
    "--seed", seed, "--max-ms", "150", "sim_network", policy,
  ], { cwd: dir, env: { ...process.env, BLOOM_JIT: mode } });

  const text = result.stdout.toString().trim();
  const context = [policy, mode, seed, text, result.stderr.toString()].join(" ");

  assert.equal(result.exitCode, safe ? 0 : 1, context);
  assert.equal(text.split("\n")[0], `{3,${safe ? 1 : 2},${timeline}}`, context);
  assert.match(text, safe ? /\nresult 0$/ : /\nerror .*badmatch,\s*2/, context);
}

try {
  await $`erlc +deterministic -Werror -o ${dir} ${join(import.meta.dir, "sim_network.erl")}`.quiet();

  for (const mode of ["off", "on", "check"]) {
    for (const seed of ["1", "42", "84721"]) {
      check(mode, seed, false);
      check(mode, seed, true);
    }
  }

  process.stdout.write("Modeled link passed. Three attempts, two deliveries, one debit with deduplication.\n");
} finally {
  await rm(dir, { recursive: true, force: true });
}
