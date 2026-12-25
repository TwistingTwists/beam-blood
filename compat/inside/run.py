#!/usr/bin/env python3
"""Runs inside.erl on this project's VM twice, with `--plain`, where everything is done one by one, and as usual, and compares.

    python3 compat/inside/run.py             builds the VM first
    VM=path python3 compat/inside/run.py     with a VM that is already built

What programs see of themselves is not what they see on OTP: a reduction and a collection are something else there. But how this VM does
its work must not show. Turns of three lengths and two ways of collecting change where everything happens. Exits 1 if a line differs.
"""
import concurrent.futures, os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
ENV = {**os.environ, "ERL_CRASH_DUMP": "/dev/null"}
WAYS = [[], ["--budget", "7"], ["--budget", "1"], ["--heap", "0"], ["--heap", "0", "--budget", "7"], ["--heap", "300"]]


def main():
    with tempfile.TemporaryDirectory(prefix="inside-") as work:
        vm = os.environ.get("VM") or os.path.join(work, "vm")
        if "VM" not in os.environ: subprocess.run([ROOT + "/scripts/blood", "build", "vm.cli.main", "-o", vm], cwd=ROOT, check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["erlc", "-o", work, os.path.join(HERE, "inside.erl")], env=ENV, check=True)
        about = 'io:format("~s ~s ~s", [code:lib_dir(), erlang:system_info(otp_release), erlang:system_info(version)]), halt().'
        library, release, version = subprocess.run(["erl", "-noshell", "-eval", about], env=ENV, stdout=subprocess.PIPE, check=True).stdout.decode().rsplit(" ", 2)
        paths = [a for app in sorted(os.listdir(library)) if app.split("-")[0] in ("erts", "stdlib", "kernel") for a in ("-pa", os.path.join(library, app, "ebin"))]

        def said(options):
            command = [vm, "-pa", work, *paths, "--otp", release, version, *options, "inside"]
            try: return subprocess.run(command, env=ENV, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120).stdout.decode(errors="replace").splitlines()
            except subprocess.TimeoutExpired: return ["did not end"]
        with concurrent.futures.ThreadPoolExecutor(3) as pool:
            usual = list(pool.map(said, WAYS))
            plain = list(pool.map(lambda way: said(["--plain", *way]), WAYS))
    wrong = lines = 0
    for way, a, b in zip(WAYS, plain, usual):
        lines += len(b)
        if b[-1:] != ["result ok"]: a = [*a, "result ok"]
        for i in range(max(len(a), len(b))):
            x, y = (l[i] if i < len(l) else "nothing" for l in (a, b))
            if x == y: continue
            wrong += 1
            if wrong <= 5: print(f"with {' '.join(way) or 'nothing special'}\n   one by one  {x[:400]}\n   as usual    {y[:400]}")
    print(f"{lines} lines in {len(WAYS)} ways of running, {wrong} differ")
    sys.exit(wrong != 0)


main()
