#!/usr/bin/env bun
// Record and replay a trusted local VM invocation. Never take an executable,
// module path or guest arguments from a trace supplied by another user.
import { createHash } from "node:crypto";
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";

const [operation, file, separator, ...args] = Bun.argv.slice(2);

if (!["record", "replay", "shrink", "bundle"].includes(operation) || !file || separator !== "--" ||
    !args.includes("--virtual-time") || args.includes("--schedule") || args.includes("--sim-trace") ||
    args.includes("--") || args.includes("--damage") || args.includes("--stats") || args.includes("--interactive")) {
  throw Error("Usage: bun tools/simulate.ts record|replay|shrink|bundle FILE -- --virtual-time MS [--seed N] -pa DIR MODULE FUNCTION");
}

const vm = resolve(process.env.VM ?? "./vm-cli");
const jit = process.env.BLOOM_JIT ?? "off";
const hash = (path: string) => createHash("sha256").update(readFileSync(path)).digest("hex");

// Bundles keep only the guest modules. OTP and executable identity are
// validated against the installed copies on the replay host.
const bundling = operation === "bundle";
const destination = bundling ? join(file, "trace.json") : file;
const saved = bundling || operation === "record" ? undefined : JSON.parse(readFileSync(file, "utf8"));
const portable = bundling || saved?.config?.format === 2;
const supplied = args.length;

if (bundling) {
  if (args.includes("--otp")) throw Error("Use implicit OTP libraries for bundles");

  mkdirSync(file, { mode: 0o700 });
}

if (!args.includes("--otp")) {
  const info = 'io:format("~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';
  const erl = Bun.spawnSync(["erl", "+S", "1", "-noshell", "-eval", info]);
  const [release, version, ...libs] = erl.stdout.toString().trim().split(/\r?\n/);

  if (erl.exitCode || release !== "29" || libs.length !== 3) throw Error("Requires OTP 29");

  args.push("--otp", release, version, ...libs.flatMap(dir => ["-pa", dir]));
}

const modules: [string, string][] = [];
let group = 0;

function identity(input: string[]) {
  let index = 0;

  return portable ? input.map((arg, i) => input[i - 1] === "-pa" ? "modules-" + index++ : arg) : input;
}

for (let i = 0; i < args.length; i++) {
  if (args[i] !== "-pa") continue;

  const dir = resolve(args[++i]);
  const label = "modules-" + group++;
  const copying = bundling && i < supplied;

  if (copying) {
    args[i] = resolve(file, label);
    mkdirSync(args[i], { mode: 0o700 });
  }

  for (const name of readdirSync(dir).filter(x => x.endsWith(".beam")).sort((a, b) => a < b ? -1 : a > b ? 1 : 0)) {
    const path = join(dir, name);

    if (copying) copyFileSync(path, join(args[i], name));

    modules.push([portable ? join(label, name) : path, hash(join(args[i], name))]);
  }
}

const config = { format: portable ? 2 : 1, build: hash(vm), jit, args: identity(args), modules };
const scratch = mkdtempSync(join(tmpdir(), "blood-schedule-"));

function run(input: string[], schedule: string[] = []) {
  let replay: string[] = [];

  if (schedule.length) {
    const path = join(scratch, "schedule");
    writeFileSync(path, schedule.join("\n") + "\n");
    replay = ["--schedule", path];
  }

  const child = Bun.spawnSync(["timeout", "-k", "2", "30", vm, "--sim-trace", ...replay, ...input], {
    env: { ...process.env, BLOOM_JIT: jit, BLOOM_JIT_STATS: undefined },
    maxBuffer: 64 * 1024 * 1024,
  });

  const lines = child.stderr.toString().trim().split(/\r?\n/);
  const events = lines.filter(line => eventsPattern.test(line));
  const status = child.exitCode;
  const out = child.stdout.toString();
  const errors = lines.filter(line => !eventsPattern.test(line)).join("\n");

  if (status !== 0 && status !== 1) throw Error("VM stopped (" + status + ") " + errors.slice(-1000));

  if (!events.some(e => e.startsWith("sim turn "))) throw Error("No scheduler decisions");

  return { status, events, out, errors };
}

const eventsPattern = /^sim (turn \d+ \d+ \d+ \d+|jump \d+)$/;

type Result = ReturnType<typeof run>;

function verify(expected: Result, input: string[]) {
  const pids = expected.events.filter(e => e.startsWith("sim turn ")).map(e => e.split(" ")[3]);
  const actual = run(input, pids);

  for (let i = 0; i < Math.max(expected.events.length, actual.events.length); i++) {
    if (expected.events[i] !== actual.events[i]) {
      throw Error("Divergence at event " + (i + 1) + " expected " + expected.events[i] + " got " + actual.events[i]);
    }
  }

  if (expected.status !== actual.status || expected.out !== actual.out || expected.errors !== actual.errors) {
    throw Error("Guest output, diagnostics or exit status changed");
  }
}

// Remove manual time steps only when the same guest assertion still fails.
// Keep at least one step so that a test never switches to automatic time.
function shrink(original: Result) {
  if (original.status !== 1) throw Error("Expected a failing guest");

  const failure = original.out.split("\n").find(line => line.startsWith("error "));

  if (!failure) throw Error("Expected a guest error in the output");

  let input = args.slice();
  let best = original;
  let attempts = 0;

  for (let i = input.length - 2; i >= 0 && attempts < 128; i--) {
    if (input[i] !== "--advance" || input.indexOf("--advance") === input.lastIndexOf("--advance")) continue;

    attempts++;

    const shorter = input.toSpliced(i, 2);
    let result: Result;

    try {
      result = run(shorter);
    } catch {
      continue;
    }

    if (result.status === 1 && result.out.split("\n").includes(failure)) {
      input = shorter;
      best = result;
    }
  }

  verify(best, input);
  writeFileSync(file + ".reduced", JSON.stringify({ config: { ...config, args: identity(input) }, result: best }) + "\n", { flag: "wx" });
  console.log("Reduced command arguments", JSON.stringify(input));
}

try {
  if (operation === "record" || bundling) {
    const result = run(args);
    writeFileSync(destination, JSON.stringify({ config, result }) + "\n", { flag: "wx" });
    console.log("Recorded", result.events.length, "events, guest status", result.status);
    process.stdout.write(result.out);
  } else {
    const trace = saved;

    if (JSON.stringify(config) !== JSON.stringify(trace.config)) throw Error("Build, modules, settings or command changed");

    verify(trace.result, args);
    console.log("Verified", trace.result.events.length, "events and guest status", trace.result.status);

    if (operation === "shrink") shrink(trace.result);
  }
} finally {
  rmSync(scratch, { recursive: true, force: true });
}
