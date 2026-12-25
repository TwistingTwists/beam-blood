#!/usr/bin/env python3
"""Runs AtomVM's tests on this project's VM: the entries of its table that milestone 0.2 has to match. It counts those
that need nothing but one process, those that need more, and those of its libraries separately.

    compat/atomvm/setup.sh                 once
    compat/atomvm/run.py                   all of them, and exits 1 if one fails
    compat/atomvm/run.py MODULE...         only these
    HEAP=0 compat/atomvm/run.py            collects garbage whenever it can, and leaves out two tests that measure heaps
    VM=path compat/atomvm/run.py           with a VM that is already built

The OTP on PATH compiles AtomVM's unchanged sources and supplies the library modules, as they are in its
installation. What a test has to answer is what it answered on that OTP: the column `otp` of results-otpNN.tsv.

The library tests run on AtomVM's libraries, as setup.sh built them. Of OTP they get two modules, `erlang` and
`erts_internal`, which belong to the VM. Many ask which virtual machine they run on, and then expect what it does. So each
runs twice, once told that this is a BEAM and once that it is AtomVM, and both answers count.

LIBRARIES=otp runs only the library tests, and on the installation's libraries instead, once OTP has started as `erl -noshell`
starts it. ERL=path does the same with an `erl` in place of this project's VM.
"""
import concurrent.futures, glob, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
CACHE = os.path.join(ROOT, ".cache", "atomvm")
SOURCES = os.path.join(CACHE, "src", "tests", "erlang_tests")
# They compare the size of a heap before and after, and with HEAP=0 there is nothing left to collect.
MEASURING = {"test_gc", "test_process_info"}
# Library tests that run under one name only.
# As AtomVM, test_string wants an integer of 80 digits to be refused, because AtomVM has none above 256 bits. This VM has them.
# As a BEAM, the other two want what OTP's libraries do and AtomVM's do not: `os:type/0`, and `badarg` for a map that is none.
ONLY = {"test_string": ["BEAM"], "test_os": ["ATOM"], "test_maps": ["ATOM"]}
WORKERS = max(1, (os.cpu_count() or 2) - 1)
# Seconds for one program. Collecting garbage at every chance takes `test_json` 17 of them on a computer that does nothing else.
LIMIT = 90 if "HEAP" in os.environ else 20

# One node compiles all of them. Starting a compiler for each takes ten times as long.
COMPILE = """{ok, Text} = file:read_file("files"), Main = self(),
Options = [{outdir, "."}, {i, "%s"}, {d, 'AVM_DISABLE_JIT'}, debug_info],
Files = string:lexemes(binary_to_list(Text), "\\n"),
Work = fun Work() -> Main ! {next, self()}, receive none -> ok; F ->
  Asm = [from_asm || filename:extension(F) =:= ".S"],
  case compile:file(F, Asm ++ Options) of {ok, _} -> ok; Other -> io:format("~s: ~p~n", [F, Other]) end, Work() end end,
Pids = [spawn_monitor(Work) || _ <- lists:seq(1, erlang:system_info(schedulers))],
Give = fun Give([]) -> ok; Give([F | Rest]) -> receive {next, P} -> P ! F end, Give(Rest) end, Give(Files),
[receive {next, P} -> P ! none end || _ <- Pids], [receive {'DOWN', R, _, _, _} -> ok end || {_, R} <- Pids],
io:format("~s ~s ~s~n", [code:lib_dir(), erlang:system_info(otp_release), erlang:system_info(version)]), halt()."""


LIBRARY = "a library"


def pa(*directories): return [a for d in directories for a in ("-pa", d)]


def rows(release, suite, only):
    with open(os.path.join(HERE, f"results-otp{release}.tsv")) as f: lines = [l.rstrip("\n").split("\t") for l in f if l[0] != "#"]
    found = [dict(zip(lines[0], l)) for l in lines[1:]]
    return [(r["module"], r["otp"], r["needs"]) for r in found
            if r["suite"] == suite and r["milestone"] == "0.2" and (not only or r["module"] in only) and not ("HEAP" in os.environ and r["module"] in MEASURING)]


def main():
    only = set(sys.argv[1:])
    work = tempfile.mkdtemp(prefix="atomvm-run-")
    try:
        vm, beams = os.environ.get("VM") or os.path.join(work, "vm"), os.path.join(work, "beams")
        os.mkdir(beams)
        # Every module, as tests call helpers that are no entries.
        with open(os.path.join(beams, "files"), "w") as f:
            of_libraries = [r[0] for r in rows("28", "library", only)]
            for name in of_libraries:
                with open(os.path.join(beams, f"run_{name}.erl"), "w") as runner: runner.write(f"-module(run_{name}).\n-export([start/0]).\nstart() -> etest:test([{name}]).\n")
                f.write(f"run_{name}.erl\n")
            f.writelines(p + "\n" for p in sorted(glob.glob(SOURCES + "/*.erl") + glob.glob(SOURCES + "/*.S")) if not p.endswith("/to_hrl.erl"))
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            build = pool.submit(subprocess.run, ["true"] if "VM" in os.environ else [os.path.join(ROOT, "scripts", "blood"), "build", "vm.cli.main", "-o", vm], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            compiled = subprocess.run(["erl", "-noshell", "-eval", COMPILE % os.path.abspath(os.path.join(CACHE, "build", "tests", "erlang_tests"))], cwd=beams,
                                      stdout=subprocess.PIPE, env={**os.environ, "ERL_CRASH_DUMP": "/dev/null"})
            if build.result().returncode: sys.exit(build.result().stdout.decode())
        if compiled.returncode: sys.exit("erl could not compile the tests")
        # Some tests load this one by its path, and it must not be found by its name.
        os.mkdir(os.path.join(beams, "code_load"))
        subprocess.run(["erlc", "-o", "code_load", os.path.join(SOURCES, "code_load", "export_test_module.erl")], cwd=beams, check=True)
        *refused, about = compiled.stdout.decode().strip().split("\n")
        library, release, version = about.rsplit(" ", 2)
        paths = [p for name in ("erts", "stdlib", "kernel") for p in glob.glob(f"{library}/{name}-*/ebin")]
        options = ["--otp", release, version, *(["--heap", os.environ["HEAP"]] if "HEAP" in os.environ else []), *(["--budget", os.environ["BUDGET"]] if "BUDGET" in os.environ else [])]
        build, own = os.path.join(CACHE, "build"), os.path.join(work, "own")
        os.mkdir(own)
        for name in ("erlang", "erts_internal"): shutil.copy(next(p for p in (f"{d}/{name}.beam" for d in paths) if os.path.exists(p)), own)
        theirs = [os.path.join(build, d, "beams") for d in ("libs/etest/src", "libs/alisp/src", "tests/libs/estdlib", "tests/libs/etest", "tests/libs/alisp")]
        with_otp = os.environ.get("LIBRARIES") == "otp"
        if not with_otp: theirs += [own, *[os.path.join(build, "libs", d, "src", "beams") for d in ("estdlib", "eavmlib")]]

        def one(test):
            name, want, needs = test
            if needs != LIBRARY: return said_by(*pa(beams, *paths), name)
            # Both suites have some modules of the same name, so the order matters.
            if with_otp: return booted(name)
            answers = [(m, said_by(*pa(*theirs, beams), "--atomvm", "--machine", m, "run_" + name)) for m in ONLY.get(name, ["BEAM", "ATOM"])]
            return next((f"as {m}, {said}" for m, said in answers if said != "result " + want), answers[0][1])

        def booted(name):
            """Everything as `erlexec` gives it to the emulator."""
            root = os.path.dirname(library)
            program = [os.environ["ERL"]] if "ERL" in os.environ else [vm, *options[3:], "--", "-root", root, "-bindir", f"{root}/erts-{version}/bin", "-progname", "erl", "--", "-home", os.environ["HOME"], "--"]
            environment = {**os.environ, "ROOTDIR": root, "BINDIR": f"{root}/erts-{version}/bin", "PROGNAME": "erl", "EMU": "beam", "ERL_CRASH_DUMP": "/dev/null"}
            run = f"R = try run_{name}:start() catch C:E -> {{C, E}} end, io:format(\"~nresult ~w~n\", [R]), halt()."
            # The last one is looked at first.
            return said_by(*pa(*reversed([*theirs, beams])), "-noshell", "-eval", run, program=program, env=environment)

        def said_by(*command, program=[vm, *options], env=None):
            try: done = subprocess.run([*program, *command], env=env, cwd=beams, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=LIMIT)
            except subprocess.TimeoutExpired: return "timeout"
            if done.returncode not in (0, 1): return f"ended with status {done.returncode}"
            return done.stdout.decode("utf8", "replace").rstrip("\n").split("\n")[-1]

        tests = ([] if with_otp and not only else rows(release, "vm", only)) + [(name, want, LIBRARY) for name, want, _ in rows(release, "library", only)]
        with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool: said = list(pool.map(one, tests))
        wrong = [(name, want, got, needs) for (name, want, needs), got in zip(tests, said) if got != "result " + want]
        for line in refused: print("not compiled:", line)
        for name, want, got, needs in wrong: print(f"{name}: OTP answers {want}, here: {got[:400]}" + ("" if needs in ("-", LIBRARY) else f" (needs {needs})"))
        for kind, chosen in (("sequential tests", lambda needs: needs == "-"), ("tests with processes, ports or code loading", lambda needs: needs not in ("-", LIBRARY)),
                             ("library tests, on " + ("OTP's" if with_otp else "AtomVM's") + " libraries,", lambda needs: needs == LIBRARY)):
            of, bad = sum(chosen(t[2]) for t in tests), sum(chosen(w[3]) for w in wrong)
            if of: print(f"{of - bad} of {of} {kind} answer as on OTP {release}, erts {version}")
        print(f"{len(tests) - len(wrong)} of {len(tests)} entries of AtomVM's table, with OTP {release}")
        sys.exit(1 if wrong or not tests else 0)
    finally: shutil.rmtree(work)


if __name__ == "__main__": main()
