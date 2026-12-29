// Offline integer backend. OTP decodes the input, Blood compiles the generated
// functions. The loader verifies each instruction again against its own IR.
import { MathBlocks } from "./math-blocks";
import { $ } from "bun";

const decode = `
Input=os:getenv("INPUT_BEAM"),
Files=case filelib:is_dir(Input) of true -> filelib:wildcard(filename:join(Input,"*.beam")); false -> [Input] end,
J=fun F({tr,R,_})->F(R);
     F({literal,_})->null;
     F({line,_})->[<<"line">>];
     F(T) when is_tuple(T)->F(tuple_to_list(T));
     F(L) when is_list(L)->try [F(E)||E<-L] catch error:{bad_generator,_}->null end;
     F(A) when is_atom(A)->atom_to_binary(A);
     F(N) when is_integer(N)->N;
     F(_)->null end,
lists:foreach(fun(File)->
    {beam_file,M,_,_,_,Fs}=beam_disasm:file(File),
    Candidates=[Fn || Fn={function,_,_,_,Ops} <- Fs,
        lists:any(fun({test,is_ge,_,_})->true;({test,is_eq_exact,_,_})->true;({gc_bif,'*',_,_,_,_})->true;(_)->false end,Ops)],
    io:put_chars([json:encode([atom_to_binary(M),length(Fs),J(Candidates)]),10])
end, Files),halt().`;

type Arg = number | string | Arg[];

type Instruction = [string, ...Arg[]];

type Routine = [string, string, number, number, Instruction[]];

class Unsupported extends Error {}

function requireOp(condition: boolean): asserts condition {
  if (!condition) throw new Unsupported();
}

function index(arg: Arg) {
  requireOp(Number.isSafeInteger(arg) && Number(arg) >= 0 && Number(arg) < 1024);

  return Number(arg);
}

function register(arg: Arg) {
  requireOp(Array.isArray(arg) && (arg[0] === "x" || arg[0] === "y"));

  return 4 * index(arg[1]) + (arg[0] === "x" ? 0 : 1);
}

function lower(module: string, [, name, arity, entry, ins]: Routine, id: number) {
  requireOp(arity >= 1 && arity <= 8);
  const first = ins.findIndex((op) => op[0] === "label" && op[1] === entry);
  requireOp(first >= 0);
  const ops = ins.slice(first + 1).filter((op) => op[0] !== "line");
  const test = ops[0];
  const tail = ops.at(-1)?.[0] === "call_only" && !ops.some((op) => op[0] === "call");
  requireOp(
    test?.[0] === "test" &&
      (test[1] === "is_ge" || test[1] === "is_eq_exact") &&
      Array.isArray(test[2]) &&
      Array.isArray(test[3]),
  );
  const dest = test[2][1];
  const split = ops.findIndex((op) => op[0] === "label" && op[1] === dest);
  requireOp(split >= 2 && String(ops[split - 1]) === "return");
  const body = ops.filter((_, i) => i !== split);
  const args = Array.from({ length: arity }, (_, i) => "arg" + i);
  const regs = new Map<number, string>();
  const reset = () => args.forEach((v, i) => regs.set(i * 4, v));
  reset();
  const guard: string[] = [];
  const lines: string[] = tail ? [...args.map((v) => "let " + v + " = " + v + "in"), "loop {"] : [];
  let frame = -1;
  let tests = 0;
  let done = false;
  let offset = 0;

  function read(arg: Arg, field: string) {
    if (Array.isArray(arg) && arg[0] === "integer") {
      const n = index(arg[1]);
      guard.push("if !native_literal(pages, base, " + field + ", " + n + ") { return false }");

      return n + "i64";
    }

    const r = register(arg);
    const v = regs.get(r);
    requireOp(v !== undefined);
    check(field, r);

    return v;
  }

  function check(field: string, n: number | string) {
    guard.push("if " + field + " != " + n + " { return false }");
  }

  function write(arg: Arg, v: string) {
    const r = register(arg);
    requireOp(r % 4 === 0 || r >> 2 < frame);
    check("to", r);
    regs.set(r, v);
  }

  function match(pattern: string) {
    guard.push("let ." + pattern + " = pages.code[at + " + offset + "] else { return false }");
  }

  function call(tailCall = false) {
    const inputs = args.map((_, i) => regs.get(i * 4));
    requireOp(inputs.every((x) => x !== undefined));
    lines.push("if fuel == 0 || depth == 0 { return NATIVE_EXIT }", "fuel -= 1");

    return (
      "native_" +
      id +
      "(" +
      inputs.join(", ") +
      ", depth - 1, height + " +
      (tailCall ? 0 : frame + 1) +
      ", mut peak, mut fuel)"
    );
  }

  for (const op of body) {
    if (offset === split) {
      requireOp(done);
      regs.clear();
      reset();
      done = false;
    }

    requireOp(!done);
    const [kind, a, b, c, d, e] = op;
    const v = "value" + offset;

    switch (kind) {
      case "test": {
        requireOp(
          offset === tests &&
            (a === "is_ge" || a === "is_eq_exact") &&
            Array.isArray(b) &&
            b[1] === dest &&
            Array.isArray(c),
        );
        tests++;
        match((a === "is_ge" ? "IsAtLeast" : "IsSame") + " { a, b, miss }");
        check("miss", "home + " + split);
        lines.push("if " + read(c[0], "a") + (a === "is_ge" ? " >= " : " == ") + read(c[1], "b") + " {");
        break;
      }

      case "move":
        match("Move { from, to }");
        write(b, read(a, "from"));
        break;
      case "gc_bif": {
        requireOp(Array.isArray(b) && b[1] === 0 && Array.isArray(d));

        const whole = new Map<Arg, string>([
          ["*", "Multiply"],
          ["rem", "Rest"],
          ["div", "Quotient"],
          ["band", "And"],
          ["bor", "Or"],
          ["bxor", "Xor"],
          ["bsr", "Right"],
          ["bsl", "Left"],
        ]).get(a);

        if (whole) {
          match("Whole { what: ." + whole + ", a, b, to, miss, .. }");
          const x = read(d[0], "a");
          const y = read(d[1], "b");
          lines.push(
            "let .Some(word" +
              offset +
              ") = on_small(." +
              whole +
              ", small(" +
              x +
              ").word, small(" +
              y +
              ").word) else { return NATIVE_EXIT }",
            "let " + v + " = word" + offset + ".to_i64() >> 4",
          );
        } else {
          requireOp(a === "+" || a === "-");
          match((a === "+" ? "Add" : "Subtract") + " { a, b, to, miss }");
          lines.push(
            "let " + v + " = " + read(d[0], "a") + " " + a + " " + read(d[1], "b"),
            "if !fits(" + v + ") { return NATIVE_EXIT }",
          );
        }

        check("miss", 0);
        write(e, v);
        break;
      }

      case "allocate":
        requireOp(!tail && frame === -1);
        match("Allocate { words }");
        frame = index(a);
        lines.push("if height + " + (frame + 1) + " > peak { peak = height + " + (frame + 1) + " }");
        check("words", frame);
        break;
      case "init_yregs":
        requireOp(body[offset - 1][0] === "allocate");
        match("Clear { .. }");
        break;
      case "trim": {
        const drop = index(a);
        requireOp(frame >= drop);
        match("Trim { words }");
        check("words", drop);

        for (let i = 0; i < frame; i++) {
          const old = regs.get((i + drop) * 4 + 1);

          if (old === undefined) regs.delete(i * 4 + 1);
          else regs.set(i * 4 + 1, old);
        }

        frame -= drop;
        break;
      }

      case "call":
      case "call_only":
      case "call_last": {
        requireOp(
          offset >= split &&
            a === arity &&
            Array.isArray(b) &&
            b[0] === module &&
            b[1] === name &&
            b[2] === arity,
        );
        match(
          kind === "call"
            ? "Call { to, arity }"
            : kind === "call_only"
              ? "CallOnly { to, arity }"
              : "CallLast { to, arity, words }",
        );
        check("to", "home");
        check("arity", arity);

        if (kind === "call") {
          requireOp(frame >= 0);
          lines.push("let " + v + " = " + call(), "if " + v + " == NATIVE_EXIT { return NATIVE_EXIT }");

          for (const r of regs.keys()) if (r % 4 === 0) regs.delete(r);
          regs.set(0, v);
        } else {
          if (kind === "call_last") {
            requireOp(frame === index(c));
            check("words", frame);
          } else requireOp(frame === -1);

          if (tail) {
            // Parallel register assignment. At the last paid call, return precisely
            // its next arguments and let the VM decide whether to yield.
            const next = args.map((_, i) => regs.get(i * 4));
            requireOp(next.every((v) => v !== undefined));
            lines.push(...next.map((value, i) => "let next" + i + " = " + value));
            lines.push("fuel -= 1", "if fuel == 0 {");
            lines.push(...args.map((_, i) => "core.x[" + i + "] = small(next" + i + ").word"));
            lines.push("return NATIVE_RESUME", "}");
            lines.push(...args.map((v, i) => v + " = next" + i), "}");
          } else lines.push("return " + call(true));
          done = true;
        }

        break;
      }

      case "deallocate":
        requireOp(frame === index(a));
        match("Deallocate { words }");
        check("words", frame);
        frame = -1;

        for (const r of regs.keys()) if (r % 4 === 1) regs.delete(r);
        break;
      default: {
        requireOp(String(op) === "return" && frame === -1 && regs.has(0));
        match("Return");
        lines.push("return " + regs.get(0));

        if (offset < split) lines.push("}".repeat(tests));
        done = true;
      }
    }

    offset++;
  }

  requireOp(done);
  const inputs = args.map((_, i) => "core.x[" + i + "]");
  const params = tail ? "mut core: Core" : "depth: u32, height: u32, mut peak: u32";
  const actual = tail ? "mut core" : "64, 0, mut peak";

  return {
    check: `if f.arity == ${arity} && shape_${id}(pages, base, at, home) { pages.code[at] = .Compiled { id: ${id}, home, a, b, miss, exact }\n            continue }`,
    branch: `${id} => { if (${inputs.join(" | ")}) & 15 != TAG_SMALL { return NATIVE_EXIT }\n            native_${id}(${inputs.map((x) => x + ".to_i64() >> 4").join(", ")}, ${actual}, mut fuel) }`,
    code: `priv fn shape_${id}(pages: Pages, base: Corner, at: u64, home: u32) -> bool {
    if at + ${body.length} > pages.code.len() { return false }
    ${guard.join("\n    ")}
    true
}

priv fn native_${id}(${args.map((x) => x + (tail ? "in" : "") + ": i64").join(", ")}, ${params}, mut fuel: u32) -> i64 {
    ${lines.join("\n    ")}
}`,
  };
}

const compiled: ReturnType<typeof lower>[] = [];

const blocks = new MathBlocks();
const survey = Bun.argv[2] === "--scan";

// Hits are emitted by profile-blocks.ts. A profile can select and order
// functions, never supply code or replace validation of the loaded module.
const files = Bun.argv.slice(survey ? 3 : 2);
const heat = new Map<string, number>();
const guided = files[0] === "--profile";

if (guided) {
  files.shift();
  const file = files.shift();

  if (!file) throw Error("Missing profile path");
  const profile = await Bun.file(file).text();

  for (const line of profile.split("\n")) {
    const entry = /^(\d+) (.+:\S+\/\d+) \+1 \w+\s*$/.exec(line);

    if (!entry) continue;
    const count = Number(entry[1]);

    if (count > 0 && Number.isSafeInteger(count)) heat.set(entry[2], (heat.get(entry[2]) ?? 0) + count);
  }

  if (!heat.size) throw Error("No entry counters in profile");
}

if (!files.length) throw Error("Expected at least one BEAM input");

const ranked: { module: string; fn: Routine; hits: number }[] = [];

for (const input of files) {
  const text = await $.env({ ...process.env, INPUT_BEAM: input })`erl -noshell -eval ${decode}`.text();
  const rows = text.trim().split("\n").filter(Boolean);
  const before = compiled.length;
  let mathBlocks = 0;
  let functions = 0;
  let candidates = 0;

  for (const row of rows) {
    const [module, count, routines]: [string, number, Routine[]] = JSON.parse(row);
    functions += count;
    candidates += routines.length;

    for (const fn of routines) {
      if (guided) {
        const hits = heat.get(module + ":" + fn[1] + "/" + fn[2]);

        if (!hits) continue;

        if (!survey) {
          ranked.push({ module, fn, hits });
          continue;
        }
      }

      mathBlocks += blocks.discover(fn[4]);

      try {
        compiled.push(lower(module, fn, compiled.length));
        console.error("native", module, fn[1], fn[2]);
      } catch (e) {
        if (!(e instanceof Unsupported)) throw e;
      }
    }
  }

  if (survey)
    console.log(
      JSON.stringify({
        input,
        modules: rows.length,
        mathBlocks,
        functions,
        candidates,
        eligible: compiled.length - before,
      }),
    );
}

if (survey) process.exit(0);

for (const { module, fn, hits } of ranked.sort((a, b) => b.hits - a.hits)) {
  blocks.discover(fn[4]);

  try {
    compiled.push(lower(module, fn, compiled.length));
    console.error("native", module, fn[1], fn[2], "entries", hits);
  } catch (e) {
    if (!(e instanceof Unsupported)) throw e;
  }
}

if (guided && !ranked.length) throw Error("Profile has no matching BEAM candidates");

if (!compiled.length && !blocks.size) console.error("Using loader specializations and interpreter fallback");

process.stdout.write(`namespace vm

priv fn native_loops() -> bool { true }

priv fn native_literal(pages: Pages, base: Corner, operand: u32, n: i64) -> bool {
    operand & 3 == IN_CONSTANTS && pages.constants[((operand >> 2) - base.constants).to_u64()] == small(n).word
}

priv fn bind_compiled(mut pages: Pages, base: Corner) {
    byte_blocks(mut pages, base)
    for f in pages.functions {
        let home = f.from + 1
        let at = (home - base.code).to_u64()
        if at >= pages.code.len() { continue }
        let (a, b, miss, exact) = match pages.code[at] {
            .IsAtLeast { a, b, miss } => (a, b, miss, false)
            .IsSame { a, b, miss } => (a, b, miss, true)
            _ => continue
        }
        ${compiled.map((x) => x.check).join("\n        ")}
    }
    bind_math_blocks(mut pages, base)
}

priv fn run_compiled(id: u32, mut core: Core, mut peak: u32, mut fuel: u32) -> i64 {
    match id {
        ${compiled.map((x) => x.branch).join("\n        ")}
        _ => NATIVE_EXIT
    }
}

${blocks.emit()}

${compiled.map((x) => x.code).join("\n\n")}
`);
