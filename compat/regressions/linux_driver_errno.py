#!/usr/bin/env python3
"""Compare every one-byte erl_errno_id input through the existing OTP test driver.

    python3 compat/regressions/linux_driver_errno.py path/to/vm [path/to/otp/bin]
"""
from pathlib import Path
import subprocess
import sys
import tempfile

from run import ABOUT, ENV

PROBE = """-module(driver_errno).
-export([start/0]).
start() ->
    ok = erl_ddll:load(".", "driver"),
    P = open_port({spawn_driver, "driver"}, []),
    [erlang:display({N, port_control(P, 0, [38, N, 0])}) || N <- lists:seq(0, 255)],
    true = port_close(P),
    ok.
"""


def compare(vm, tools, work):
    def run(*args):
        return subprocess.run(args, cwd=work, env=ENV, check=True, stdout=subprocess.PIPE, timeout=30).stdout

    erl = tools / "erl"
    library, release, version = run(erl, "-noshell", "-eval", ABOUT).decode().rsplit(" ", 2)
    driver = Path(__file__).resolve().parents[1] / "otp" / "driver.c"
    run("cc", "-O1", "-shared", "-fPIC", "-Wno-deprecated-declarations", "-I", Path(library).parent / "usr/include",
        "-o", "driver.so", driver)
    (work / "driver_errno.erl").write_text(PROBE)
    run(tools / "erlc", "driver_errno.erl")
    paths = [a for app in ("erts", "stdlib", "kernel") for path in Path(library).glob(f"{app}-*/ebin") for a in ("-pa", path)]
    expected = run(erl, "-noshell", "-pa", work, "-eval", "driver_errno:start(), halt().").splitlines()
    actual = run(vm, "-pa", work, *paths, "--otp", release, version, "driver_errno", "start").splitlines()
    if len(expected) != 256 or len(actual) != 257 or actual[-1] != b"result ok":
        sys.exit(f"OTP {release}: incomplete driver probe ({len(expected)} and {len(actual)} lines)")
    if any(not line.startswith(f"{{{code},".encode()) for code, line in enumerate(expected)):
        sys.exit(f"OTP {release}: expected one result per code in order")
    wrong = [(a, b) for a, b in zip(expected, actual) if a != b]
    for a, b in wrong:
        print(f"  erl {a.decode()}\n  VM  {b.decode()}")
    print(f"OTP {release}: 256 driver errno values, {len(wrong)} differ")
    return bool(wrong)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as temp:
        tools = Path(sys.argv[2]).resolve() if len(sys.argv) > 2 else Path()
        sys.exit(compare(Path(sys.argv[1]).resolve(), tools, Path(temp)))
