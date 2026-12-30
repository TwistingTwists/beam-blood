#!/usr/bin/env bun
import assert from "node:assert/strict";
import { mkdtempSync, rmSync, readFileSync, writeFileSync, renameSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { $ } from "bun";

const dir = mkdtempSync(join(tmpdir(), "replay-test-"));
const tool = join(import.meta.dir, "../../tools/simulate.ts");

function simulate(op: string, name: string, args: string[], expected = 0) {
  const child = Bun.spawnSync([process.execPath, tool, op, join(dir, name), "--", "--virtual-time", "0",
    "--seed", "42", "-pa", dir, ...args]);

  assert.equal(child.exitCode, expected, child.stderr.toString());

  return expected ? child.stderr.toString() : child.stdout.toString();
}

try {
  await $`erlc +deterministic -Werror -o ${dir} ${join(import.meta.dir, "virtual_time.erl")} ${join(import.meta.dir, "network/sim_network.erl")}`.quiet();

  const race = ["virtual_time", "race"];

  assert.match(simulate("record", "race.json", race), /result 0/);

  assert.match(simulate("replay", "race.json", race), /Verified/);

  assert.match(simulate("bundle", "archive", race), /result 0/);

  renameSync(join(dir, "archive"), join(dir, "moved"));

  const moved = Bun.spawnSync([process.execPath, tool, "replay", join(dir,"moved","trace.json"), "--",
    "--virtual-time", "0", "--seed", "42", "-pa", join(dir,"moved","modules-0"), ...race]);

  assert.equal(moved.exitCode, 0, moved.stderr.toString());

  const trace = JSON.parse(readFileSync(join(dir, "race.json"), "utf8"));

  const snapshot = trace.result.events.slice();

  trace.result.events.pop();
  writeFileSync(join(dir, "short.json"), JSON.stringify(trace));

  assert.match(simulate("replay", "short.json", race, 1), /truncated schedule/);

  trace.result.events = snapshot.slice();
  trace.result.events[0] = snapshot[0].replace(/^sim turn 1 \d+ /, "sim turn 1 999 ");
  writeFileSync(join(dir, "illegal.json"), JSON.stringify(trace));

  assert.match(simulate("replay", "illegal.json", race, 1), /ineligible PID at turn 1/);

  assert.match(simulate("replay", "race.json", ["virtual_time","day"], 1), /settings or command changed/);

  trace.result.events = snapshot.slice();
  trace.result.events[0] = trace.result.events[0].replace(/ \d+ 0$/, " 999 0");
  writeFileSync(join(dir, "bad.json"), JSON.stringify(trace));

  assert.match(simulate("replay", "bad.json", race, 1), /Divergence at event 1/);

  const guest = ["sim_network", "unsafe_retry"];
  const script = [0, 20, 10, 10, 10, 30, 20, 20, 20, 100].flatMap(n => ["--advance", String(n)]);
  const input = [...script, ...guest];

  assert.match(simulate("record", "fault.json", input), /badmatch,\s*2/);

  simulate("shrink", "fault.json", input);

  const reduced = JSON.parse(readFileSync(join(dir, "fault.json.reduced"), "utf8"));

  assert.ok(reduced.config.args.filter((x: string) => x === "--advance").length < script.length / 2);

  const steps = reduced.config.args.filter((x: string) => x === "--advance").length;

  process.stdout.write("Verified seeded replay, truncated and ineligible schedules, first-event divergence and duplicate-debit reduction to " + steps + " advances.\n");
} finally {
  rmSync(dir, { recursive: true, force: true });
}
