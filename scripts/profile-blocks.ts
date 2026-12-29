// Build a private counting VM. Counters never enter the timed candidate.
import { $ } from "bun";
import { join, resolve } from "node:path";
import { mkdtempSync, rmSync, symlinkSync } from "node:fs";
import { tmpdir } from "node:os";

const out = resolve(Bun.argv[2] ?? "vm-profile");
const dir = mkdtempSync(join(tmpdir(), "beam-profile-"));

async function edit(file: string, from: string, to: string) {
  const path = join(dir, file);
  const text = await Bun.file(path).text();

  if (!text.includes(from)) throw Error("Missing instrumentation point " + from);

  await Bun.write(path, text.replace(from, to));
}

try {
  await $`tar --exclude=.git --exclude=.cache --exclude=.toolchain --exclude=.blood -cf - . | tar -xf - -C ${dir}`;
  symlinkSync(resolve(".toolchain"), join(dir, ".toolchain"));

  const source = await Bun.file("vm/code.blood").text();
  const ops = source.split("priv enum Op {")[1].split("\n}")[0];

  const arms = Array.from(
    ops.matchAll(/^    (\w+)( \{)?/gm),
    ([, name, payload]) => "        ." + name + (payload ? " { .. }" : "") + ' => "' + name + '"',
  );

  await edit("vm/code.blood", "pub struct Core {", "pub struct Core {\n    priv hits: Vec<u64>,");
  await edit("vm/code.blood", "let core = Core {", "let core = Core {\n        hits: [],");
  await edit(
    "vm/exec.blood",
    "let allowed = words_allowed(world, p)\n    loop {",
    `let allowed = words_allowed(world, p)
    while core.hits.len() < world.code.len() { core.hits.push(0) }
    loop {
        core.hits[pc.to_u64()] += 1`,
  );
  await Bun.write(
    join(dir, "vm/block_hits.blood"),
    `namespace vm

priv fn op_name(op: Op) -> str {
    match op {
${arms.join("\n")}
    }
}

pub fn Vm.hot_blocks(vm: Vm) -> Vec<str> {
    let lines: Vec<str> = []
    for i in 0..vm.core.hits.len() {
        let hits = vm.core.hits[i]
        if hits < 100 || i >= vm.world.code.len() { continue }
        let .Some(f) = vm.world.function_at(i.to_u32()) else { continue }
        let module = vm.core.atoms.name(f.module)
        let name = vm.core.atoms.name(f.function)
        let op = op_name(vm.world.code[i])
        lines.push("$hits $module:$name/\${f.arity} +\${i - f.from.to_u64()} $op")
    }
    lines
}
`,
  );
  await edit(
    "vm/cli/main.blood",
    "if o.stats {",
    "if o.stats {\n        for line in rt.engine.hot_blocks() { std.sys.Stdio.eprintln(line) }",
  );
  await $`scripts/blood --db ${join(dir, "db")} build vm.cli.main --opt 1 -o ${out}`.cwd(dir);
} finally {
  rmSync(dir, { recursive: true, force: true });
}
