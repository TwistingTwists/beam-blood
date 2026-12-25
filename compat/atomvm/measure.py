#!/usr/bin/env python3
"""Runs AtomVM's own tests on AtomVM and on the Erlang/OTP on PATH, and says which of them milestone 0.2 has
to match: first the table of modules that need nothing but the VM, then the tests of its libraries.

    compat/atomvm/setup.sh              once
    compat/atomvm/measure.py            compares with results-otpNN.tsv and exits 1 on any difference
    compat/atomvm/measure.py --update   writes it

Both run the same .beam files. Those of the table are compiled here by the OTP on PATH from AtomVM's unchanged
sources. AtomVM runs the library tests with its own libraries, OTP with its own.
"""
import collections, concurrent.futures, os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "..", "..", ".cache", "atomvm")
SOURCES = os.path.join(CACHE, "src", "tests", "erlang_tests")
BUILD = os.path.join(CACHE, "build", "tests")
WORKERS = max(1, (os.cpu_count() or 2) - 3)
elixir = shutil.which("elixir")
ELIXIR = [os.path.join(os.path.dirname(os.path.realpath(elixir)), "..", "lib", "elixir", "ebin")] if elixir else []

# What a test imports decides what it needs. Ports are only ever an `echo`, and nodes only a name.
NEEDS = [
    ("crypto", r"^crypto:(?!strong_rand_bytes/)"),
    ("port", r"^erlang:open_port/"),
    ("node", r"^erlang:(setnode|dist_ctrl_\w+)/"),
    ("code", r"^(code(_server)?:|erlang:(loaded|module_loaded|function_exported))"),
    ("ets", r"^ets:"),
    ("process", r"^erlang:(spawn\w*|link|unlink|monitor|demonitor|process_flag|process_info|register|exit/2|alias)"),
]
OUTSIDE = {"crypto", "network", "hardware"}

# Library tests that need more than the VM.
NETWORK = "tcp_socket udp_socket epmd net ssl gen_udp gen_tcp inet net_kernel".split()
HARDWARE = "serial_dist uart gpio serial_dist_socat".split()


def sh(*command, **options):
    return subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **options)


def table():
    """The entries of `tests[]` in AtomVM's test.c: module, expected value, whether only AtomVM runs it."""
    text = open(os.path.join(CACHE, "src", "tests", "test.c")).read()
    text = text[text.index("struct Test tests[]"):]
    text = re.sub(r"//.*", "", text[:text.index("\n};")])
    for kind, arguments in re.findall(r"(TEST_CASE\w*)\(([^)]*)\)", text):
        name, *rest = [a.strip() for a in arguments.split(",")]
        yield name, int(rest[0]) if rest else 0, kind == "TEST_CASE_ATOMVM_ONLY"


def compile_all(out):
    shutil.copytree(os.path.join(BUILD, "erlang_tests", "code_load"), os.path.join(out, "code_load"))
    includes = ["-I", SOURCES, "-I", os.path.join(BUILD, "erlang_tests")]
    files = [f for f in sorted(os.listdir(SOURCES)) if f.endswith((".erl", ".S")) and f != "to_hrl.erl"]
    def one(names):
        for f in names:
            done = sh("erlc", "-DAVM_DISABLE_JIT", *([] if f.endswith(".S") else includes), "-o", out, os.path.join(SOURCES, f))
            if done.returncode: refused.append(f)
    refused = []
    with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool: list(pool.map(one, [files[i::WORKERS] for i in range(WORKERS)]))
    return sorted(refused)


def on_atomvm(name, expected, root):
    try: done = sh(os.path.join(root, "test-erlang"), name, cwd=root, timeout=60)
    except subprocess.TimeoutExpired: return "timeout"
    said = done.stdout.decode("utf8", "replace")
    other = re.search(r"Expected -?\d+, got: (-?\d+)", said)
    if other: return other[1]
    if done.returncode == 0: return str(expected)
    return "no integer" if "not an integer" in said else "failed"


ASK = """erlang:process_flag(trap_exit, false),
S = try %s:start() of R when is_integer(R) -> integer_to_list(R); _ -> "no integer"
catch _:undef -> "undef"; C:_ -> atom_to_list(C) end, io:format("~n@@~s~n", [S]), erlang:halt(0)."""


IMPORTS = """[begin {ok, {M, [{imports, I}]}} = beam_lib:chunks(F, [imports]),
io:format("~s~s~n", [M, [io_lib:format(" ~s:~s/~b", [N, G, A]) || {N, G, A} <- I]]) end || F <- filelib:wildcard("*.beam")], halt()."""


def on_otp(name, beams):
    try: done = sh("erl", "-noshell", "-pa", ".", "-eval", ASK % name, cwd=beams, timeout=60)
    except subprocess.TimeoutExpired: return "timeout"
    said = re.search(r"@@(.*)", done.stdout.decode("utf8", "replace"))
    return said[1].strip() if said else "failed"


def libraries():
    """The library tests: module, its package of tests, what puts it outside."""
    text = open(os.path.join(CACHE, "src", "tests", "libs", "estdlib", "tests.erl")).read()
    for name in sorted(set(re.findall(r"^\s+\[?test_(\w+)\b", text[text.index("get_non_networking_tests(OTP"):], re.M)) | {"sets", "json"}):
        yield "test_" + name, "estdlib/test_estdlib", "network" if name in NETWORK else "hardware" if name in HARDWARE else None
    yield "test_eunit", "etest/test_etest", None
    yield "test_alisp", "alisp/test_alisp", None
    yield "Elixir.Tests", "exavmlib/Tests", None


RUNNER = """-module(run_%s).
-export([start/0]).
start() -> erlang:display({result, try %s of R -> R catch C:_ -> C end}).
"""


def library(test, root):
    """Runs one library test on both sides. `etest` is AtomVM's, and is how it runs them too."""
    name, package, outside = test
    if outside: return [name, "ok", "-", "-", [outside]]
    call = "'Elixir.Tests':start()" if name == "Elixir.Tests" else f"etest:test([{name}])"
    module = "run_" + name.split(".")[-1]
    with open(os.path.join(root, module + ".erl"), "w") as f: f.write(RUNNER % (module[4:], call))
    sh("erlc", module + ".erl", cwd=root)
    build = os.path.join(CACHE, "build")
    libs = os.path.join(BUILD, "libs")
    paths = [os.path.join(build, "libs", l, "src", "beams") for l in ("etest", "alisp")]
    paths += [os.path.join(libs, os.path.dirname(package), "beams"), os.path.join(libs, os.path.dirname(package))]
    commands = [
        [os.path.join(build, "src", "AtomVM"), module + ".beam", os.path.join(libs, package + ".avm"), os.path.join(build, "libs", "atomvmlib.avm")],
        ["erl", "-noshell", "-pa", ".", *[a for p in paths + ELIXIR for a in ("-pa", p)], "-eval", module + ":start(), erlang:halt(0)."],
    ]
    results = []
    for command in commands:
        try: said = sh(*command, cwd=root, timeout=60).stdout.decode("utf8", "replace")
        except subprocess.TimeoutExpired: said = "{result,timeout}"
        found = re.findall(r"\{result,(.*)\}", said)
        results.append(found[-1][:40] if found else "failed")
    return [name, "ok", *results, [outside] if outside else []]


def needs(name, imports):
    """What the module, and every test module it calls, imports."""
    seen, todo, calls = set(), [name], set()
    while todo:
        module = todo.pop()
        if module in seen or module not in imports: continue
        seen.add(module)
        calls |= imports[module]
        todo += [c.split(":")[0] for c in imports[module]]
    return [need for need, pattern in NEEDS if any(re.match(pattern, c) for c in calls)]


def main():
    release = sh("erl", "-noshell", "-eval", 'io:put_chars(erlang:system_info(otp_release)), halt().').stdout.decode()
    root = tempfile.mkdtemp(prefix="atomvm.")
    try:
        beams = os.path.join(root, "erlang_tests")
        os.mkdir(beams)
        shutil.copy(os.path.join(BUILD, "test-erlang"), root)
        refused = compile_all(beams)
        imports = {m: set(i) for m, *i in (l.split() for l in sh("erl", "-noshell", "-eval", IMPORTS, cwd=beams).stdout.decode().splitlines())}
        def one(test):
            name, expected, only = test
            return [name, str(expected), on_atomvm(name, expected, root), "-" if only else on_otp(name, beams), needs(name, imports)]
        with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
            rows = [["vm", *row] for row in pool.map(one, list(table()))]
            rows += [["library", *row] for row in pool.map(lambda test: library(test, root), list(libraries()))]
    finally:
        shutil.rmtree(root)

    verdicts, out = collections.Counter(), ["suite\tmodule\texpected\tatomvm\totp\tneeds\tmilestone"]
    for suite, name, expected, atomvm, otp, need in rows:
        if OUTSIDE & set(need): verdict = "outside: " + ", ".join(n for n in need if n in OUTSIDE)
        elif otp == "-": verdict = "only AtomVM"
        elif otp != expected: verdict = "OTP differs"
        elif atomvm != expected: verdict = "AtomVM differs"
        else: verdict = "0.2"
        verdicts[suite, verdict] += 1
        out.append("\t".join([suite, name, expected, atomvm, otp, " ".join(need) or "-", verdict]))
    text = "\n".join(out) + "\n"
    print(f"OTP {release}: {len(rows)} entries, not compiled: {refused or 'none'}")
    for (suite, verdict), count in sorted(verdicts.items(), key=lambda v: (v[0][0] != "vm", -v[1])): print(f"{count:5} {suite:8}{verdict}")
    target = os.path.join(HERE, f"results-otp{release}.tsv")
    if "--update" in sys.argv: open(target, "w").write(text)
    elif not os.path.exists(target) or open(target).read() != text:
        old = set(open(target).read().splitlines()) if os.path.exists(target) else set()
        print("differs from", os.path.basename(target))
        for line in out:
            if line not in old: print("  ", line)
        sys.exit(1)


main()
