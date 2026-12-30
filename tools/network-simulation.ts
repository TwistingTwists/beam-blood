// Scripted one-way replication. Run each incarnation in a fresh Blood VM.
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

type Write = { at: number; id: number };

type Fault =
  | { kind: "delay"; id: number; ms: number }
  | { kind: "drop"; id: number }
  | { kind: "partition"; from: number; until: number }
  | { kind: "restart"; from: number; until: number };

export type Scenario = {
  senderEpoch: number;
  replicaEpoch: number;
  seed: number;
  writes: Write[];
  faults: Fault[];
  required: number;
};

function valid(n: number) {
  assert.ok(Number.isSafeInteger(n) && n >= 0, "expected nonnegative safe integer");

  return n;
}

function validate(s: Scenario) {
  valid(s.senderEpoch);
  valid(s.replicaEpoch);
  valid(s.seed);
  const ids = new Set<number>();
  let previous = 0;

  for (const w of s.writes) {
    assert.ok(valid(w.at) >= previous && !ids.has(valid(w.id)), "unsorted writes or duplicate ID");
    previous = w.at;
    ids.add(w.id);
  }

  assert.ok(ids.has(s.required), "missing required write");

  for (const f of s.faults) {
    if ("id" in f) {
      assert.ok(ids.has(f.id));

      if (f.kind === "delay") valid(f.ms);
    } else assert.ok(valid(f.from) < valid(f.until), "empty outage");
  }
}

function invoke(cmd: string[], cwd: string) {
  const child = Bun.spawnSync(["timeout", "-k", "2", "20", ...cmd], {
    cwd, env: { ...process.env, BLOOM_JIT_STATS: undefined },
  });

  const err = child.stderr.toString();
  const out = child.stdout.toString().trim();
  assert.equal(child.exitCode, 0, [cmd[0], out, err].join("\n"));

  return { out, err };
}

function hash(path: string) {
  return createHash("sha256").update(readFileSync(path)).digest("hex");
}

function node(dir: string, args: string[], role: "sender" | "replica", epoch: number,
              seed: number, writes: Write[], expected?: string[]) {
  const source = join(import.meta.dir, "../compat/virtual_time/cluster/network_node.erl");
  const script = writes.map(w => "{" + valid(w.at) + "," + valid(w.id) + "}").join(",");
  invoke(["erlc", "+deterministic", "-Werror", "-DSCRIPT=[" + script + "]", source], dir);
  const flags = ["--virtual-time", String(valid(epoch)), "--seed", String(seed), "--sim-trace"];

  if (expected) {
    const pids = expected.flatMap(x => x.startsWith("sim turn ") ? [x.split(" ")[3]] : []);
    const path = join(dir, "schedule");
    writeFileSync(path, pids.join("\n") + "\n");
    flags.push("--schedule", path);
  }

  const { out, err } = invoke([...args, ...flags, "network_node", role], dir);
  const decisions = err.split(/\r?\n/).filter(x => /^sim (turn|jump) /.test(x));
  assert.ok(decisions.some(x => x.startsWith("sim turn ")), "missing turn trace");
  const lines = out.split(/\r?\n/);
  assert.equal(lines.pop(), "result 0");
  const state = lines.pop();
  const kind = role === "sender" ? "send" : "apply_write";

  const packets = lines.map(line => {
    const match = /^\{(send|apply_write),(\d+),(\d+),(\d+)\}$/.exec(line);
    assert.ok(match, line);
    assert.equal(match[1], kind);
    const at = Number(match[3]);
    assert.equal(Number(match[4]), epoch + at, "wall time leaked");

    return { at, id: Number(match[2]) };
  });

  assert.deepEqual(packets, writes);
  assert.equal(state, "{state,[" + packets.map(w => w.id).join(",") + "]}");

  return { epoch, packets, decisions, module: hash(join(dir, "network_node.beam")) };
}

// Partition cuts at send and arrival. A crash invalidates every old packet,
// even if its arrival falls after restart. Only surviving writes occupy FIFO.
function route(packets: Write[], faults: Fault[]) {
  const outages = faults.filter(f => f.kind === "restart").sort((a, b) => a.from - b.from);
  const starts = [0];

  for (const outage of outages) {
    assert.ok(outage.from >= starts[starts.length - 1], "overlapping restarts");
    starts.push(outage.until);
  }

  const inboxes = starts.map((): Write[] => []);
  const dropped: { id: number; reason: string }[] = [];

  for (const { id, at } of packets) {
    const index = starts.findLastIndex(t => t <= at);
    const inbox = inboxes[index];
    let arrival = at;

    for (const f of faults) if (f.kind === "delay" && f.id === id) arrival += f.ms;
    arrival = valid(Math.max(arrival, starts[index] + (inbox.at(-1)?.at ?? 0)));

    const failure = faults.find(f => {
      if (f.kind === "drop") return id === f.id;

      if (f.kind === "delay") return false;

      if (f.kind === "restart") return at < f.until && arrival >= f.from;

      return (at >= f.from && at < f.until) || (arrival >= f.from && arrival < f.until);
    });

    if (failure) dropped.push({ id, reason: failure.kind });
    else inbox.push({ id, at: arrival - starts[index] });
  }

  return { starts, inboxes, dropped };
}

type NodeTrace = ReturnType<typeof node>;

export function simulate(scenario: Scenario, recorded?: NodeTrace[]) {
  validate(scenario);
  const dir = mkdtempSync(join(tmpdir(), "beam-cluster-"));

  try {
    const info = 'io:format("~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';
    const [otp, version, ...libs] = invoke(["erl", "+S", "1", "-noshell", "-eval", info], dir).out.split(/\r?\n/);
    assert.equal(otp, "29");
    assert.equal(libs.length, 3);
    const vm = resolve(process.env.VM ?? "./vm-cli");
    const args = [vm, "-pa", dir, ...libs.flatMap(d => ["-pa", d]), "--otp", otp, version];
    const sender = node(dir, args, "sender", scenario.senderEpoch, scenario.seed, scenario.writes, recorded?.[0]?.decisions);
    const { starts, inboxes, dropped } = route(sender.packets, scenario.faults);

    const replicas = starts.map((start, i) =>
      node(dir, args, "replica", scenario.replicaEpoch + start, scenario.seed, inboxes[i], recorded?.[i + 1]?.decisions));

    const ok = replicas[replicas.length - 1].packets.some(p => p.id === scenario.required);

    return {
      format: 1, scenario: structuredClone(scenario), build: hash(vm), otp, version,
      jit: process.env.BLOOM_JIT ?? "off", nodes: [sender, ...replicas], dropped,
      failure: ok ? null : "missing write " + scenario.required,
    };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

type Recording = ReturnType<typeof simulate>;

export function replay(record: Recording) {
  assert.deepEqual(simulate(record.scenario, record.nodes), record, "cluster replay diverged");
}

export function shrink(record: Recording) {
  assert.ok(record.failure, "need a failing run");
  replay(record);
  let current = record;

  for (let i = 0; i < current.scenario.faults.length;) {
    const next = structuredClone(current.scenario);
    next.faults.splice(i, 1);
    const trial = simulate(next);

    if (trial.failure === record.failure) {
      current = trial;
      i = 0;
    } else i++;
  }

  for (let i = 0; i < current.scenario.writes.length;) {
    const next = structuredClone(current.scenario);
    const [write] = next.writes.splice(i, 1);

    if (write.id === next.required) {
      i++;
      continue;
    }

    next.faults = next.faults.filter(f => !("id" in f) || f.id !== write.id);
    const trial = simulate(next);

    if (trial.failure === record.failure) {
      current = trial;
      i = 0;
    } else i++;
  }

  replay(current);

  return current;
}
