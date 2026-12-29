// The tracing trampoline retains four successor PCs. Never span a label,
// reduction point, allocation, branch or other externally visible operation.
type Operand = number | string | Operand[];

type Instruction = [string, ...Operand[]];

type Block = { checks: string[]; body: string[]; width: number };

function small(arg: Operand) {
  if (!Array.isArray(arg) || !Number.isSafeInteger(arg[1])) return;
  const n = Number(arg[1]);

  if (n < 0 || n > 1023) return;

  if (arg[0] === "x") return { reg: true, n };

  if (arg[0] === "integer") return { reg: false, n };
}

function compile(ops: Instruction[]): Block | undefined {
  const checks: string[] = [];
  const body: string[] = [];
  const values = new Map<number, string>();
  const inputs = new Set<number>();
  let width = 0;

  for (const [op, kind, fail, , args, dest] of ops) {
    if (op === "line") continue;

    if (op !== "gc_bif" || !Array.isArray(fail) || fail[0] !== "f" || fail[1] !== 0 || !Array.isArray(args))
      break;

    if (kind !== "*" && kind !== "+" && kind !== "-") break;

    const x = small(args[0]);
    const y = small(args[1]);
    const to = small(dest);

    if (!x || !y || !to?.reg) break;

    const pattern =
      kind === "*"
        ? "Whole { what: .Multiply, a, b, to, miss, .. }"
        : (kind === "+" ? "Add" : "Subtract") + " { a, b, to, miss }";

    checks.push(
      "let ." + pattern + " = pages.code[at + " + width + "] else { return false }",
      "if miss != 0 || to != " + to.n * 4 + " { return false }",
    );

    function read({ n, reg }: { n: number; reg: boolean }, field: string) {
      if (!reg) {
        checks.push("if !native_literal(pages, base, " + field + ", " + n + ") { return false }");

        return 16 * n + "u64";
      }

      checks.push("if " + field + " != " + n * 4 + " { return false }");
      const previous = values.get(n);

      if (previous) return previous;

      inputs.add(n);

      return "core.x[" + n + "]";
    }

    const left = read(x, "a");
    const right = read(y, "b");
    const fn = kind === "*" ? "on_small(.Multiply, " : kind === "+" ? "sum_of(" : "rest_of(";
    const value = "v" + width;
    body.push("let .Some(" + value + ") = " + fn + left + ", " + right + ") else { return 0 }");
    values.set(to.n, value);

    if (++width === 4) break;
  }

  if (width < 2 || !inputs.size) return;

  const mask = [...inputs].map((i) => "core.x[" + i + "]").join(" | ");
  body.unshift("if (" + mask + ") & 15 != TAG_SMALL { return 0 }");

  for (const [r, v] of values) body.push("core.x[" + r + "] = " + v);

  return { checks, body, width };
}

export class MathBlocks {
  private blocks = new Map<string, Block>();

  discover(ops: Instruction[]) {
    let found = 0;

    for (let i = 0; i < ops.length; i++) {
      if (ops[i][0] !== "gc_bif" || ops[i][1] !== "*") continue;

      const block = compile(ops.slice(i, i + 8));

      if (block) {
        this.blocks.set(block.checks.join("\n"), block);
        found++;
      }
    }

    return found;
  }

  get size() {
    return this.blocks.size;
  }

  emit() {
    const blocks = [...this.blocks.values()].sort((a, b) => b.width - a.width);

    const checks = blocks.map(
      ({ width, checks }, i) => `priv fn match_math_${i}(pages: Pages, base: Corner, at: u64) -> bool {
    if at + ${width} > pages.code.len() { return false }
    ${checks.join("\n    ")}
    true
}`,
    );

    const binding = blocks.map(
      (_, i) => `if match_math_${i}(pages, base, at) {
            pages.code[at] = .MathBlock { id: ${i}, native, a, b, to }
            continue
        }`,
    );

    const branches = blocks.map(
      ({ width, body }, i) => `${i} => {
            ${body.join("\n            ")}
            ${width}
        }`,
    );

    return `${checks.join("\n\n")}

priv fn bind_math_blocks(mut pages: Pages, base: Corner) {
    for at in 0..pages.code.len() {
        let .Whole { what: .Multiply, native, a, b, to, miss: 0 } = pages.code[at] else { continue }
        ${binding.join("\n        ")}
    }
}

priv fn run_math_block(id: u32, mut core: Core) -> u32 {
    match id {
        ${branches.join("\n        ")}
        _ => 0
    }
}`;
  }
}
