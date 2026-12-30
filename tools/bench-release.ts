#!/usr/bin/env bun
// Compile each workload once. Emit raw microseconds and answers on stdout.
import { $ } from "bun";
import { mkdtemp, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { resolve, join } from "node:path";

const vm = resolve(process.env.VM || "./vm-cli");
const rounds = Number(process.argv[2] || 6);

if (!Number.isSafeInteger(rounds) || rounds < 1) throw Error("Invalid number of rounds");

const dir = resolve(import.meta.dir, "../bench/vm");

const info =
  'io:format("~s~n~s~n~s~n~s~n~s~n~s~n",[erlang:system_info(otp_release),erlang:system_info(emu_flavor),erlang:system_info(version),code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().';

const [release, flavor, version, ...libs] = (await $`erl -noshell -eval ${info}`.text())
  .trim()
  .split(/\r?\n/);

if (release !== "29" || flavor !== "jit" || libs.length !== 3) throw Error("Requires OTP 29 JIT");

const paths = libs.flatMap((path) => ["-pa", path]);
const cases = await mkdtemp(join(tmpdir(), "beam-bench-"));
const answers = new Map<string, string>();
const suites = { sequential: 13, aot_time: 2, block_probe: 2, concurrent: 15 };

try {
  const files = [
    "sequential",
    "concurrent",
    "release/aot_time",
    "release/aot_probe",
    "release/block_probe",
  ];

  await $`erlc -W0 +deterministic -o ${cases} ${files.map((name) => join(dir, name + ".erl"))}`.quiet();

  for (let round = 0; round < rounds; round++) {
    for (const [suite, count] of Object.entries(suites)) {
      const start = suite === "block_probe" ? "time" : "start";

      for (const engine of round % 2 ? ["blood", "otp"] : ["otp", "blood"]) {
        const command =
          engine === "otp"
            ? [
                "erl",
                "+S",
                "4",
                "-pa",
                cases,
                "-noshell",
                "-s",
                suite,
                start,
                "-s",
                "erlang",
                "halt",
              ]
            : [
                vm,
                "--schedulers",
                "4",
                "-pa",
                cases,
                ...paths,
                "--otp",
                release,
                version,
                suite,
                start,
              ];

        // Use the host exclusively for each engine to avoid timing CPU contention.
        const lines = (await $`BLOOM_JIT=on timeout 90 ${command}`.text()).trim().split(/\r?\n/);

        if (engine === "blood" && lines.pop() !== "result 0") throw Error(suite + " failed");

        if (lines.length !== count) throw Error("Incomplete " + suite);
        const seen = new Set();

        for (const line of lines) {
          const [, name, us, answer] = line.match(/^\{(\w+),(\d+),(.+)\}$/) || [];

          if (
            !name ||
            !Number(us) ||
            seen.has(name) ||
            (answers.has(name) && answers.get(name) !== answer)
          )
            throw Error("Invalid or inconsistent answer " + line);
          answers.set(name, answer);
          seen.add(name);
        }

        console.log(round, suite, engine, lines.join(" "));
      }
    }
  }

  if (answers.size !== 32) throw Error("Expected 32 workloads");
} finally {
  await rm(cases, { recursive: true, force: true });
}
