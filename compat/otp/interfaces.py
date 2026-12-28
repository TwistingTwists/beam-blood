#!/usr/bin/env python3
"""The interfaces of a network namespace with some of each kind, on the BEAM and on this project's VM. Linux only.

    python3 compat/otp/interfaces.py             builds the VM first
    VM=path python3 compat/otp/interfaces.py     with a VM that is already built

It needs `ip` and `unshare` with user namespaces, and changes nothing outside of them. Uses the `erl` on PATH. Exits 1 if a line differs.
"""
import os, shutil, subprocess, sys, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
ENV = {**os.environ, "ERL_CRASH_DUMP": "/dev/null"}
# Addresses are added in another order than the interfaces are made, so that the order of the answers can be seen.
SETUP = """
link set lo up
link add only6 type dummy
link add only4 type dummy
link add both type dummy
link add two4 type dummy
link add label type dummy
link add aliased type dummy
link add down4 type dummy
link add down6 type dummy
link add bare type dummy
link add va type veth peer name vb
link add point type dummy
link add lone type veth peer name unplugged
link set only6 up
link set only4 up
link set both up
link set two4 up
link set label up
link set aliased up
link set bare up
link set va up
link set vb up
link set point up
link set lone up
addr add 10.9.9.1 peer 10.9.9.2/32 dev point
addr add 10.0.7.1/24 broadcast + dev vb
addr add fd00::6/64 dev only6 nodad
addr add 10.0.1.1/24 broadcast + dev only4
addr add fd00:2::1/64 dev both nodad
addr add 10.0.2.1/24 dev both
addr add 10.0.3.2/24 dev two4
addr add 10.0.3.1/24 dev two4
addr add 10.1.3.1/16 dev two4
addr add 10.0.4.1/24 dev label
addr add 10.0.4.2/24 dev label label label:7
addr add 10.0.5.1/24 dev aliased label aliased:only
addr add 10.0.6.1/24 dev down4
addr add fd00:6::1/64 dev down6
addr add fd00:7::1/64 dev va nodad
addr add 10.0.8.1/24 dev lone
"""


def inside(work, vm, root, bindir):
    for line in SETUP.split("\n"):
        if line: subprocess.run(["ip", *line.split()], check=True)
    # The system says a moment later that a veth whose peer is up has a carrier.
    time.sleep(2)
    env = {**ENV, "ROOTDIR": root, "BINDIR": bindir, "EMU": "beam", "PROGNAME": "erl"}
    call = ["-noshell", "-kernel", "logger_level", "none", "-pa", work, "-s", "interfaces", "run", "-s", "init", "stop"]
    said = []
    for side in (["erl"], [vm, "--", "-root", root, "-bindir", bindir, "-progname", "erl", "--", "-home", os.environ["HOME"], "--"]):
        done = subprocess.run([*side, *call], env=env, cwd=work, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, timeout=120)
        said.append(done.stdout.decode().replace("\r", "").splitlines() + [f"status {done.returncode}"])
    otp, own = said
    if os.environ.get("SHOW"):
        for line in otp: print(line)
    different = 0
    for i in range(max(len(otp), len(own))):
        a, b = (x[i] if i < len(x) else "nothing" for x in said)
        if a != b:
            different += 1
            print("   OTP ", a, "\n   here", b)
    print(f"{len(otp)} lines, {different} answered differently than by OTP")
    # Without these it would have broken off, and have compared less than it seems.
    sys.exit(1 if different or otp[-1] != "status 0" or not any(line.startswith("net_getifaddrs ") for line in otp) else 0)


def main():
    if sys.argv[1:2] == ["inside"]: inside(*sys.argv[2:])
    if not sys.platform.startswith("linux"): sys.exit(print("only Linux has namespaces: nothing compared"))
    with tempfile.TemporaryDirectory(prefix="otp-interfaces-") as work:
        vm = os.environ.get("VM")
        if not vm:
            vm = os.path.join(work, "vm")
            built = subprocess.run([os.path.join(ROOT, "scripts", "blood"), "--db", os.path.join(work, "db"), "build", "vm.cli.main", "-o", vm], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if built.returncode: sys.exit(built.stdout.decode())
        root, version = subprocess.run(["erl", "-noshell", "-eval", 'io:format("~s ~s", [code:root_dir(), erlang:system_info(version)]), halt().'], env=ENV, stdout=subprocess.PIPE, check=True).stdout.decode().splitlines()[-1].rsplit(" ", 1)
        subprocess.run(["erlc", "-o", work, os.path.join(HERE, "interfaces.erl")], env=ENV, check=True)
        if not shutil.which("unshare") or not shutil.which("ip"): sys.exit("`unshare` and `ip` are needed")
        again = ["unshare", "--user", "--map-root-user", "--net", sys.executable, os.path.abspath(__file__), "inside", work, os.path.abspath(vm), root, f"{root}/erts-{version}/bin"]
        sys.exit(subprocess.run(again).returncode)


if __name__ == "__main__": main()
