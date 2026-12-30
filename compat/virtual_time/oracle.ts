#!/usr/bin/env bun
// Generate timer inputs independently of Blood. Sort deadlines in the host
// model and check every observable wake, including equal-time batches.
import { $ } from "bun";
import assert from "node:assert/strict";
import { join, resolve } from "node:path";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";

let seed = 4297;

function draw() {
  seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;

  return seed;
}

const expected: string[] = [];
const cases: string[] = [];
let now = 0;

for (let c = 0; c < 100; c++) {
  const timers = Array.from({ length: 12 }, (_, id) => ({ id, at: 1 + draw() % 20, cancel: draw() % 5 === 0 }));
  const kept = timers.filter(t => !t.cancel).sort((a, b) => a.at - b.at || a.id - b.id);

  for (const t of kept) expected.push("{" + [c, t.id, now + t.at].join(",") + "}");

  now += kept.at(-1)?.at ?? 0;
  cases.push("batch(" + c + ",[" + timers.map(t => "{" + [t.id, t.at, t.cancel].join(",") + "}").join(",") + "]," + kept.length + ")");
}

const source = `-module(timer_script).
-export([start/0]).
start() -> ${cases.join(",\n")}, 0.
batch(C, Items, N) -> schedule(Items), drain(C,N).
schedule([]) -> ok;
schedule([{Id,Ms,Cancel}|Tail]) ->
  R = erlang:send_after(Ms,self(),Id),
  Ms = erlang:read_timer(R),
  case Cancel of true -> Ms = erlang:cancel_timer(R); false -> ok end,
  schedule(Tail).
drain(_,0) -> ok;
drain(C,N) ->
  receive Id -> erlang:display({C,Id,erlang:monotonic_time(millisecond)}), drain(C,N-1)
  after 21 -> error(missing_timer) end.
`;

const vm = resolve(process.env.VM ?? "./vm-cli");
const dir = mkdtempSync(join(tmpdir(), "timer-model-"));

try {
  writeFileSync(join(dir, "timer_script.erl"), source);
  await $`erlc -Werror +deterministic -o ${dir} ${join(dir,"timer_script.erl")}`.quiet();

  const info = 'io:format("~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';
  const [otp, version, ...libs] = (await $`erl +S 1 -noshell -eval ${info}`.text()).trim().split(/\r?\n/);

  assert.equal(otp, "29");

  for (const jit of ["off", "on", "check"]) {
    const child = Bun.spawnSync(["timeout","15",vm,"--virtual-time","0","--otp",otp,version,
      ...[dir,...libs].flatMap(d => ["-pa",d]),"timer_script"], { env: { ...process.env, BLOOM_JIT: jit } });

    const lines = child.stdout.toString().trim().split(/\r?\n/);

    assert.equal(child.exitCode, 0, child.stderr.toString() + lines.slice(-2));

    assert.deepEqual(lines, [...expected, "result 0"]);
  }

  process.stdout.write("100 batches, 1200 timers, " + expected.length + " matching deliveries per mode\n");
} finally {
  rmSync(dir, { recursive: true, force: true });
}
