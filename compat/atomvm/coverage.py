#!/usr/bin/env python3
"""What AtomVM implements, against what OTP's and Elixir's own modules use, and what milestone 0.2 needs.

    compat/atomvm/coverage.py            prints the numbers, exits 1 if builtins.tsv is out of date
    compat/atomvm/coverage.py --update   writes it

Needs what setup.sh left behind, and the OTP and Elixir that wrote beam/opcode_usage.tsv on PATH.
"""
import os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
VM = os.path.join(ROOT, ".cache", "atomvm", "src", "src", "libAtomVM")
BUILD = os.path.join(ROOT, ".cache", "atomvm", "build")


def said(*command): return subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, check=True).stdout.decode()


def table(path): return [l.split("\t") for l in open(path).read().splitlines() if not l.startswith("#")][1:]


def read(cli, path):
    """What this project's reader finds in the modules under `path`: imports, exports and opcodes of each."""
    modules, m = {}, None
    for line in said(cli, path).splitlines():
        word = line.split(" ")
        if word[0] == "module": m = modules[word[1]] = {"imports": set(), "exports": set(), "ops": set()}
        elif word[0] == "import": m["imports"].add(f"{word[2]}:{word[3]}/{word[4]}")
        elif word[0] == "export": m["exports"].add(f"{word[1]}/{word[2]}")
        elif word[0] == "op": m["ops"].add(int(word[1]))
    return modules


def closure(names, modules):
    seen, todo = set(), list(names)
    while todo:
        name = todo.pop()
        if name in seen or name not in modules: continue
        seen.add(name)
        todo += [i.split(":")[0] for i in modules[name]["imports"]]
    return seen


work = tempfile.mkdtemp(prefix="coverage.")
try:
    cli = os.path.join(work, "beam-cli")
    said(os.path.join(ROOT, "scripts", "blood"), "--db", os.path.join(work, "db"), "build", "beam.cli.main", "-o", cli)
    tests = read(cli, os.path.join(BUILD, "tests", "erlang_tests"))
    library = {}
    for name in ("estdlib", "eavmlib"): library.update(read(cli, os.path.join(BUILD, "libs", name, "src", "beams")))
finally:
    shutil.rmtree(work)

# Opcodes, by number: AtomVM spells some names differently.
opcodes = {int(n) for n in re.findall(r"^X_OPCODE(?:_HANDLER)?\(\s*OP_\w+,\s*(\d+)", open(os.path.join(VM, "opcodes.def")).read(), re.M)}
used = {int(r[1]): r[2] for r in table(os.path.join(ROOT, "beam", "opcode_usage.tsv"))}
print(f"opcodes: AtomVM has {len(opcodes)}; of the {len(used)} in OTP and Elixir it has {len(opcodes & set(used))}, "
      f"not {', '.join(used[n] for n in sorted(set(used) - opcodes))}")

native = set()
for name in ("bifs.gperf", "nifs.gperf"):
    native |= set(re.findall(r"^([a-z_0-9]+:\S+/\d+),", open(os.path.join(VM, name)).read(), re.M))
in_library = {f"{m}:{e}" for m, d in library.items() for e in d["exports"]}
elixir = os.path.join(os.path.dirname(os.path.realpath(shutil.which("elixir"))), "..", "lib")
lines = said("escript", os.path.join(HERE, "builtins.escript"), elixir).splitlines()
builtins = {f: int(n) for f, n in (l.rsplit(" ", 1) for l in lines[1:])}
kind = lambda f: "native" if f in native else "library" if f in in_library else "absent"
count = lambda k, fs: sum(kind(f) == k for f in fs)
print(f"built-in functions imported by the {lines[0].split()[1]} modules of OTP and Elixir: {len(builtins)}; in AtomVM "
      f"{count('native', builtins)} native, {count('library', builtins)} in its Erlang libraries, {count('absent', builtins)} absent")

# The vm part of milestone 0.2.
release = said("erl", "-noshell", "-eval", "io:put_chars(erlang:system_info(otp_release)), halt().")
wanted = [r[1] for r in table(os.path.join(HERE, f"results-otp{release}.tsv")) if r[0] == "vm" and r[6] == "0.2"]
needed, ops = {}, set()
for test in wanted:
    mine = closure([test], tests)
    for f in {f for m in mine for f in tests[m]["imports"] if f.split(":")[0] not in tests}: needed[f] = needed.get(f, 0) + 1
    for m in mine: ops |= tests[m]["ops"]
print(f"the {len(wanted)} vm tests of 0.2 use {len(ops)} opcodes, {len(ops - set(used))} of them in no file of OTP and Elixir, "
      f"and import {len(needed)} functions from outside: {count('native', needed)} native in AtomVM, "
      f"{count('library', needed)} in its libraries, {count('absent', needed)} neither, reached only on OTP")

rows = ["function\tatomvm\tmodules\ttests"]
rows += [f"{f}\t{kind(f)}\t{builtins.get(f, 0)}\t{needed.get(f, 0)}" for f in sorted(set(builtins) | set(needed))]
text, target = "\n".join(rows) + "\n", os.path.join(HERE, "builtins.tsv")
if "--update" in sys.argv: open(target, "w").write(text)
elif not os.path.exists(target) or open(target).read() != text: sys.exit("builtins.tsv is out of date")
