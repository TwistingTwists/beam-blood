#!/usr/bin/env python3
"""Runs regressions.erl, calls whose answers once differed from OTP's, on the OTP on PATH and on this project's VM and compares what they print.

    python3 compat/regressions/run.py             builds the VM first
    VM=path python3 compat/regressions/run.py     with a VM that is already built

    HEAP=0 python3 compat/regressions/run.py      with a collection at every chance
    BUDGET=7 python3 compat/regressions/run.py    with turns of 7 reductions

With OTHER_OTP=/path/to/bin of another release it does the same with that one. Exits 1 if a line differs.
"""
import collections, concurrent.futures, itertools, os, re, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
ENV = {**os.environ, "ERL_CRASH_DUMP": "/dev/null"}
ABOUT = 'io:format("~s ~s ~s", [code:lib_dir(), erlang:system_info(otp_release), erlang:system_info(version)]), halt().'


def compare(vm, bin, work):
    """What there is to say about one release, and how many lines differ."""
    tool = lambda name: os.path.join(bin, name) if bin else name
    out = tempfile.mkdtemp(dir=work)
    # Without the types of the compiler, which a VM may miss but must not demand.
    subprocess.run([tool("erlc"), "-W0", "+strip_types", "-o", out, os.path.join(HERE, "regressions.erl")], env=ENV, check=True)
    library, release, version = subprocess.run([tool("erl"), "-noshell", "-eval", ABOUT], env=ENV, stdout=subprocess.PIPE, check=True).stdout.decode().rsplit(" ", 2)
    paths = [a for app in sorted(os.listdir(library)) if app.split("-")[0] in ("erts", "stdlib", "kernel") for a in ("-pa", os.path.join(library, app, "ebin"))]
    flags = [x for name in ("HEAP", "BUDGET") if name in os.environ for x in (f"--{name.lower()}", os.environ[name])]
    otp = subprocess.Popen([tool("erl"), "-noshell", "-pa", out, "-eval", "regressions:start(), halt()."], env=ENV, stdout=subprocess.PIPE)
    own = subprocess.run([vm, "-pa", out, *paths, "--otp", release, version, *flags, "regressions", "start"], env=ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    otp = otp.communicate()[0].decode("latin1").replace("\r", "").rstrip("\n").split("\n")
    own = own.stdout.decode("latin1").rstrip("\n").split("\n")
    said = []
    if own[-1] == "result ok": own.pop()
    else: said.append(f"the VM did not finish: {own[-1][:300]}")
    # Every part has to have been there, or this would pass without having compared anything.
    parts = collections.Counter(re.match(r"\{(\w+)", l)[1] for l in otp if l.startswith("{"))
    if len(parts) != 10: said.append(f"OTP did not finish: {otp[-1][:300]}")
    wrong = collections.defaultdict(list)
    for a, b in itertools.zip_longest(otp, own, fillvalue="nothing"):
        if a != b: wrong[re.sub(r"^\{(\w+).*", r"\1", a)].append((a, b))
    for part, pairs in wrong.items():
        said.append(f"{part}: {len(pairs)} of {parts[part]} differ")
        for a, b in pairs[:3]: said += [f"  OTP  {a[:300]}", f"  here {b[:300]}"]
    count = sum(map(len, wrong.values()))
    said.append(f"OTP {release}: {len(otp)} calls, {count} differ")
    return said, len(said) > 1


def main():
    with tempfile.TemporaryDirectory(prefix="regressions-") as work:
        vm = os.environ.get("VM")
        if not vm:
            vm = os.path.join(work, "vm")
            built = subprocess.run([os.path.join(ROOT, "scripts", "blood"), "--db", os.path.join(work, "db"), "build", "vm.cli.main", "-o", vm], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if built.returncode: sys.exit(built.stdout.decode())
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            done = list(pool.map(lambda bin: compare(vm, bin, work), [""] + [b for b in [os.environ.get("OTHER_OTP")] if b]))
        for said, _ in done: print("\n".join(said))
        sys.exit(any(bad for _, bad in done))


if __name__ == "__main__": main()
