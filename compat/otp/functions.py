#!/usr/bin/env python3
"""Counts which functions of OTP's emulator this project's VM has, and lists those it does not have.

    compat/otp/functions.py               needs an `erl` on PATH; a few seconds
    VM=path compat/otp/functions.py       with a VM that is already built

The emulator says which functions it provides, `erlang:system_info(snifs)`, and the VM says of each whether it has it,
`erlang:is_builtin/3`. Each one that is absent has to be in absent.tsv, with the stage that brings it. Having one is not the same as doing what OTP's does: that is what compare.py looks at. The second
count is over the functions that some module of OTP 29.1.2 or Elixir 1.20.5 imports, from ../atomvm/builtins.tsv.
"""
import collections, fnmatch, glob, os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
ENV = {**os.environ, "ERL_CRASH_DUMP": "/dev/null"}
ASK = """-module(functions).
-export([start/0]).
start() -> [erlang:display({M, F, A}) || {M, F, A} <- all(), erlang:is_builtin(M, F, A)], 0.
all() -> [%s].
"""


def main():
    work = tempfile.mkdtemp(prefix="otp-functions-")
    try:
        vm = os.environ.get("VM") or os.path.join(work, "vm")
        if vm.startswith(work):
            built = subprocess.run([os.path.join(ROOT, "scripts", "blood"), "build", "vm.cli.main", "-o", vm], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if built.returncode: sys.exit(built.stdout.decode())
        said = subprocess.run(["erl", "-noshell", "-eval", """io:format("~s ~s ~s~n", [erlang:system_info(otp_release), erlang:system_info(version), code:lib_dir()]),
            [io:format("~w:~w/~w~n", [M, F, A]) || {M, F, A} <- lists:usort(erlang:system_info(snifs))], halt()."""], cwd=work, env=ENV, stdout=subprocess.PIPE, check=True).stdout.decode()
        about, *there = said.rstrip("\n").split("\n")
        release, version, library = about.split(" ", 2)
        with open(os.path.join(HERE, "..", "atomvm", "builtins.tsv")) as f: imported = [name for name, _, modules, *_ in (line.split("\t") for line in list(f)[1:]) if modules != "0"]
        parts = lambda name: re.fullmatch(r"(.+?):(.+)/(\d+)", name).groups()
        quoted = lambda atom: atom if re.fullmatch(r"[a-z]\w*", atom) and atom not in ("and", "or", "not", "band", "bor", "bnot", "bsl", "bsr", "bxor", "div", "rem", "xor") else "'" + atom.strip("'") + "'"
        every = {(m.strip("'"), f.strip("'"), a) for m, f, a in map(parts, there + imported)}
        with open(os.path.join(work, "functions.erl"), "w") as f: f.write(ASK % ", ".join(f"{{{quoted(m)}, {quoted(f)}, {a}}}" for m, f, a in sorted(every)))
        subprocess.run(["erlc", "functions.erl"], cwd=work, env=ENV, check=True)
        paths = [a for name in ("erts", "stdlib", "kernel") for p in glob.glob(f"{library}/{name}-*/ebin") for a in ("-pa", p)]
        answer = subprocess.run([vm, "-pa", ".", *paths, "--otp", release, version, "functions"], cwd=work, env=ENV, stdout=subprocess.PIPE).stdout.decode()
        if "result 0" not in answer: sys.exit(f"the VM did not finish:\n{answer[-500:]}")
        have = {(m.strip("'"), f.strip("'"), a) for m, f, a in re.findall(r"^\{([^,]+),(.+),(\d+)\}$", answer, re.M)}
        absent = collections.defaultdict(list)
        for name in there:
            m, f, a = (x.strip("'") for x in parts(name))
            if (m, f, a) not in have: absent[m].append(f"{f}/{a}")
        with open(os.path.join(HERE, "absent.tsv")) as f: planned = [line.rstrip("\n").split("\t") for line in list(f)[1:]]
        left = {f"{m}:{name}" for m, names in absent.items() for name in names}
        for patterns, stage, about in planned:
            these = sorted(n for n in left if any(fnmatch.fnmatchcase(n, p) for p in patterns.split(" ")))
            left -= set(these)
            if these: print(f"{stage}: {len(these)}. {about}: {' '.join(these)}")
        if left: print(f"NO STAGE for {' '.join(sorted(left))}")
        print(f"{len(there) - sum(map(len, absent.values()))} of the {len(there)} functions of the emulator of OTP {release}")
        # The last line, so that a check shows it.
        print(f"{sum(tuple(x.strip(chr(39)) for x in parts(n)) in have for n in imported)} of the {len(imported)} that modules of OTP and Elixir import")
        sys.exit(1 if left else 0)
    finally: shutil.rmtree(work)


if __name__ == "__main__": main()
