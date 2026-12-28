#!/usr/bin/env python3
"""OTP's own compiler, on OTP and on this project's VM: both compile the same modules, and the files have to be equal, byte for byte.

    compat/otp/compile.py                 a selection, about 15 seconds
    compat/otp/compile.py all             every module of stdlib, about a minute
    compat/otp/compile.py lists maps      only these
    VM=path HEAP=0 BUDGET=7               as for compare.py

The compiler is the largest program in OTP that needs nothing but itself. Some 100 modules of it run for each file.
"""
import concurrent.futures, glob, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
SELECTION = ["lists", "gen_server", "gen_statem", "erl_scan", "maps", "string", "binary", "json", "sets", "proplists", "io_lib_pretty", "calendar", "supervisor", "queue"]
WORKERS = max(1, (os.cpu_count() or 2) - 1)

COMPILE = """Of = fun(A) -> code:lib_dir(A) ++ "/include" end,
R = [catch compile:file(F, [{outdir, "."}, deterministic, debug_info, {i, Of(stdlib)}, {i, Of(kernel)}, {i, filename:dirname(F)}, report_errors]) || F <- init:get_plain_arguments()],
io:format("~w~n", [[X || X <- R, element(1, X) =/= ok]]), halt()."""


def main():
    work = tempfile.mkdtemp(prefix="otp-compile-")
    try:
        vm = os.environ.get("VM") or os.path.join(work, "vm")
        if "VM" not in os.environ and subprocess.run([os.path.join(ROOT, "scripts", "blood"), "build", "vm.cli.main", "--opt", "3", "-o", vm], cwd=ROOT).returncode: sys.exit("the VM cannot be built")
        about = subprocess.run(["erl", "-noshell", "-eval", 'io:format("~s ~s ~s ~s", [code:root_dir(), code:lib_dir(stdlib), erlang:system_info(otp_release), erlang:system_info(version)]), halt().'], stdout=subprocess.PIPE, check=True).stdout.decode().splitlines()[-1]
        root, library, release, version = about.rsplit(" ", 3)
        sources = sorted(glob.glob(f"{library}/src/*.erl"), key=os.path.getsize, reverse=True)
        if sys.argv[1:] != ["all"]: sources = [s for s in sources if os.path.basename(s)[:-4] in (sys.argv[1:] or SELECTION)]
        flags = [f for name in ("HEAP", "BUDGET") if name in os.environ for f in (f"--{name.lower()}", os.environ[name])]
        here = [vm, *flags, "--", "-root", root, "-bindir", f"{root}/erts-{version}/bin", "-progname", "erl", "--", "-home", os.environ["HOME"], "--"]
        environment = {**os.environ, "ROOTDIR": root, "BINDIR": f"{root}/erts-{version}/bin", "EMU": "beam", "PROGNAME": "erl", "ERL_CRASH_DUMP": "/dev/null"}

        def run(side, program, files):
            directory = os.path.join(work, side)
            os.makedirs(directory, exist_ok=True)
            done = subprocess.run([*program, "-noshell", "-eval", COMPILE, "-extra", *files], cwd=directory, env=environment if side == "here" else {**os.environ, "ERL_CRASH_DUMP": "/dev/null"}, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            said = done.stdout.decode("utf8", "replace").strip()
            return "" if said == "[]" else f"{side}, status {done.returncode}: {said[:2000]}"

        with concurrent.futures.ThreadPoolExecutor(WORKERS) as pool:
            # The largest first, one by one: they take the longest. OTP does all at once.
            jobs = [pool.submit(run, "here", here, [s]) for s in sources] + [pool.submit(run, "otp", ["erl"], sources[i::2]) for i in range(2)]
            for j in jobs:
                if j.result(): print(j.result())
        equal, wrong = 0, []
        for s in sources:
            name = os.path.basename(s)[:-4] + ".beam"
            files = [os.path.join(work, side, name) for side in ("otp", "here")]
            if all(map(os.path.exists, files)) and open(files[0], "rb").read() == open(files[1], "rb").read(): equal += 1
            else:
                wrong.append(name)
                if "KEEP" in os.environ: [shutil.copy(f, os.path.join(os.environ["KEEP"], f"{side}-{name}")) for f, side in zip(files, ("otp", "here")) if os.path.exists(f)]
        if wrong: print("different:", *wrong)
        print(f"{equal} of {len(sources)} modules of stdlib compiled to the same files as on OTP {release}, erts {version}")
        sys.exit(1 if wrong or not sources else 0)
    finally: shutil.rmtree(work)


if __name__ == "__main__": main()
