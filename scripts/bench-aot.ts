import { $ } from "bun";
import { dirname, join } from "node:path";

const vm = process.env.VM;

if (!vm) throw Error("Expected VM");

const work = join(dirname(vm), "work");
const control = join(work, "control");
const stock = ["erl", "-pa", work, "-noshell", "-s"];

const library = (
  await $`erl -noshell -eval 'io:format("~s~n~s~n~s~n~s~n~s", [erlang:system_info(otp_release), erlang:system_info(version), code:lib_dir(erts,ebin),code:lib_dir(stdlib,ebin),code:lib_dir(kernel,ebin)]),halt().'`.text()
)
  .trim()
  .split("\n");

const [release, version, ...paths] = library;
const options = ["--otp", release, version, "-pa", work, ...paths.flatMap((path) => ["-pa", path])];
const blood = [vm, ...options];
const baseline = [control, ...options];

async function run(command: string[], suite: string, entry = "start") {
  const argv =
    command === stock ? [...stock, suite, entry, "-s", "erlang", "halt"] : [...command, suite, entry];

  const text = await $`timeout 90 ${argv}`.text();
  const lines = text.replaceAll("\r", "").trim().split("\n");

  if (command !== stock && lines.pop() !== "result 0") throw Error(text);

  return lines;
}

const expected = await run(stock, "aot_probe");
const probe = await run(stock, "block_probe");

if (probe.length !== 327) throw Error("Incomplete block probes");

for (const mode of [
  baseline,
  blood,
  [...blood, "--plain"],
  [...blood, "--budget", "7"],
  [...blood, "--budget", "1"],
  [...blood, "--heap", "0"],
]) {
  const output = await run(mode, "aot_probe");
  const blocks = await run(mode, "block_probe");

  if (JSON.stringify(blocks) !== JSON.stringify(probe)) throw Error("Block probe mismatch " + blocks);

  if (JSON.stringify(output) !== JSON.stringify(expected)) throw Error("Guard mismatch " + output);
}

console.log("Guard cases passed", expected);

const answers = new Map<string, string>();
const measurements = new Map<string, number[]>();
const engines = [stock, baseline, blood];
const names = ["otp", "control", "native"];

for (let round = 0; round < 6; round++) {
  for (const index of round % 2 ? [2, 1, 0] : [0, 1, 2]) {
    for (const suite of ["sequential", "aot_time", "block_probe"]) {
      const lines = await run(engines[index], suite, suite === "block_probe" ? "time" : "start");

      if (lines.length !== (suite === "sequential" ? 13 : 2)) throw Error("Incomplete " + suite);

      for (const line of lines) {
        const row = line.match(/^\{(\w+),(\d+),(.+)\}$/);

        if (!row) throw Error(line);

        const [, name, time, answer] = row;

        if (answers.has(name) && answers.get(name) !== answer) throw Error("Different answer for " + name);

        answers.set(name, answer);
        const key = name + "/" + names[index];
        const samples = measurements.get(key) ?? [];
        samples.push(Number(time));
        measurements.set(key, samples);
      }
    }
  }
}

console.log(JSON.stringify(Object.fromEntries(measurements)));

console.log("median microseconds: program otp control native control/native");

for (const name of answers.keys()) {
  const medians = names.map((engine) => {
    const values = measurements.get(name + "/" + engine);

    if (values?.length !== 6) throw Error("Missing " + name);

    values.sort((a, b) => a - b);

    return (values[2] + values[3]) / 2;
  });

  console.log(name, ...medians, (medians[1] / medians[2]).toFixed(2));
}

console.log("all 17 answers matched");
