#!/usr/bin/env python3
"""TLS, DTLS and HTTP between the BEAM and this project's VM, with OTP's own `ssl` and `inets`.

    python3 compat/otp/secure.py             builds the VM first
    VM=path python3 compat/otp/secure.py     with a VM that is already built

secure.erl is a server and a client that try the same things in the same order. They run in four pairs: both on the BEAM, one of each in both
ways, and both here. What they say has to be what they say if both are on the BEAM. Once with certificates for elliptic curves and once
with RSA. Uses the `erl` on PATH. Exits 1 if a line differs.
"""
import concurrent.futures, os, re, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..", "..")
ENV = {**os.environ, "ERL_CRASH_DUMP": "/dev/null"}
# With fewer than these it would have broken off, and have compared less than it seems.
LINES = {"client": 44, "server": 33}


def main():
    with tempfile.TemporaryDirectory(prefix="otp-secure-") as work:
        vm = os.environ.get("VM")
        if not vm:
            vm = os.path.join(work, "vm")
            built = subprocess.run([os.path.join(ROOT, "scripts", "blood"), "--db", os.path.join(work, "db"), "build", "vm.cli.main", "-o", vm], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if built.returncode: sys.exit(built.stdout.decode())
        there, release = subprocess.run(["erl", "-noshell", "-eval", 'io:format("~s ~s", [code:root_dir(), erlang:system_info(otp_release)]), halt().'], env=ENV, stdout=subprocess.PIPE, check=True).stdout.decode().splitlines()[-1].rsplit(" ", 1)
        subprocess.run([os.path.join(ROOT, "scripts", "otp.sh"), there, vm, os.path.join(work, "otp")], check=True)
        subprocess.run(["erlc", "-o", work, os.path.join(HERE, "secure.erl")], env=ENV, check=True)
        for kind in ("ec", "rsa"): subprocess.run(["erl", "-noshell", "-pa", work, "-s", "secure", "make", "-s", "init", "stop", "-extra", f"certificates-{kind}", kind], cwd=work, env=ENV, stdin=subprocess.DEVNULL, check=True)

        def start(side, what, cwd):
            erl = os.path.join(work, "otp", "bin", "erl") if side == "here" else "erl"
            with open(os.path.join(cwd, what), "wb") as out:
                return subprocess.Popen([erl, "-noshell", "-kernel", "logger_level", "none", "-pa", work, "-s", "secure", what, "-s", "init", "stop"], cwd=cwd, env=ENV, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT)

        def run(job):
            kind, server, client = job
            cwd = os.path.join(work, "-".join(job))
            os.mkdir(cwd)
            shutil.copy(os.path.join(work, f"certificates-{kind}"), os.path.join(cwd, "certificates"))
            both = {"server": start(server, "server", cwd), "client": start(client, "client", cwd)}
            said = {}
            for what, p in both.items():
                try: status = p.wait(200)
                except subprocess.TimeoutExpired:
                    p.kill()
                    status = p.wait()
                with open(os.path.join(cwd, what), encoding="utf8", errors="replace") as f: said[what] = f.read().replace("\r", "").splitlines() + [f"status {status}"]
            return said

        jobs = [(kind, server, client) for kind in ("ec", "rsa") for server in ("OTP", "here") for client in ("OTP", "here")]
        with concurrent.futures.ThreadPoolExecutor(4) as pool: results = dict(zip(jobs, pool.map(run, jobs)))
        lines, different = 0, 0
        for (kind, server, client), said in results.items():
            for what, own in said.items():
                usual = results[kind, "OTP", "OTP"][what]
                lines += len(own) - 1
                if len(own) != LINES[what] + 1 or own[-1] != "status 0":
                    different += 1
                    print(f"{kind}, server {server}, client {client}: the {what} said {len(own) - 1} lines, {own[-1]}")
                pairs = [(a, b) for a, b in zip(usual, own) if a != b]
                different += len(pairs)
                for a, b in pairs[:3]:
                    at = max(0, len(os.path.commonprefix([a, b])) - 60)
                    print(f"{kind}, server {server}, client {client}, what the {what} says ({a[:40]}…, from {at}):\n   OTP  {a[at:at + 300]}\n   here {b[at:at + 300]}")
        print(f"OTP {release}: {len(jobs)} pairs, {lines} lines, {different} different")
        sys.exit(1 if different else 0)


if __name__ == "__main__": main()
