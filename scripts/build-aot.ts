// Run only in a private source snapshot. The control and candidate use the same flags.
import { $ } from "bun";
import { join, resolve } from "node:path";
import { readdirSync, existsSync } from "node:fs";

const dir = resolve(process.env.VM ?? "..", "..");
const work = join(dir, "work");
const db = join(work, "db");
const vm = join(dir, "vm");
const inputs = join(dir, "inputs");

if (resolve(".") !== join(dir, "source") || !existsSync(join(dir, "worker.mjs")))
  throw Error("Use beam.ts run build --aot");

await $`erlc -o ${work} bench/vm/sequential.erl bench/vm/aot_probe.erl bench/vm/aot_time.erl bench/vm/block_probe.erl`;

const files = existsSync(inputs)
  ? readdirSync(inputs)
      .sort((a, b) => a.localeCompare(b))
      .map((f) => join(inputs, f))
  : [join(work, "sequential.beam"), join(work, "aot_probe.beam"), join(work, "block_probe.beam")];

const generated = join(dir, "logs/native.blood");

const profile = join(dir, "profile");
const selection = existsSync(profile) ? ["--profile", profile] : [];

await $`bun scripts/beam-aot.ts ${selection} ${files} > ${generated}`;

await $`scripts/blood --db ${db} build vm.cli.main --opt 1 -o ${join(work, "control")}`;

await $`cp ${generated} vm/aot.blood`;

await $`scripts/blood --db ${db} build vm.cli.main --opt 1 -o ${vm}`;
