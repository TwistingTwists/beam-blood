#!/bin/sh
# Packaging must neither run the donor nor need its emulator. No OTP installation required.
set -eu
package=$(cd "$(dirname "$0")/../../scripts" && pwd)/otp.sh
work=$(mktemp -d "${TMPDIR:-/tmp}/otp-package.XXXXXX")
trap 'rm -rf "$work"' EXIT
cd -P "$work"
mkdir -p donor/bin donor/erts-1/bin donor/lib/erts-1/ebin tools
echo module > donor/lib/erts-1/ebin/sample.beam
# A failed probe could be ignored, so check for a side effect even when packaging succeeds.
cat > vm <<EOF
#!/bin/sh
echo invoked >> "$PWD/attempts"
exit 1
EOF
chmod +x vm
for program in donor/bin/erl donor/erts-1/bin/erlexec donor/erts-1/bin/beam.smp tools/erl; do
    cp vm "$program"
done
PATH="$PWD/tools:$PATH"
export PATH

check() {
    source=$1 dest=$2 expected=$3
    shift 3
    "$package" "$source" vm "$dest" "$@"
    [ ! -e attempts ] || { echo "packaging ran an emulator or launcher: $dest" >&2; exit 1; }
    bin=$dest/erts-1/bin
    [ ! -L "$bin/beam.debug.smp" ]
    [ ! -L "$dest/bin/beam.smp" ]
    [ "$(readlink "$bin/beam.smp")" = "$PWD/vm" ]
    cmp donor/bin/erl "$dest/bin/erl"
    cmp donor/erts-1/bin/erlexec "$bin/erlexec"
    cmp donor/lib/erts-1/ebin/sample.beam "$bin/preloaded/sample.beam"
    state=unknown
    if [ -f "$bin/sctp_configured" ]; then state=disabled; fi
    if [ -f "$bin/sctp_inet" ]; then
        if [ "$state" = disabled ]; then state=enabled; else state=legacy; fi
    fi
    [ "$state" = "$expected" ] || { echo "$dest: expected $expected, got $state" >&2; exit 1; }
}

enabled=unknown disabled=unknown legacy=unknown
if [ "$(uname -s)" = Linux ]; then enabled=enabled disabled=disabled legacy=legacy; fi
check donor guarded unknown
chmod 000 donor/erts-1/bin/beam.smp
check donor unreadable unknown
rm donor/erts-1/bin/beam.smp
# Other emulator names and a broken alias must not be dereferenced either.
ln -s ../erts-1/bin/beam.smp donor/bin/beam.smp
ln -s beam.smp donor/erts-1/bin/beam.debug.smp
check donor missing unknown
check missing still-unknown unknown
check donor opted-in "$enabled" --with-sctp
check donor opted-out "$disabled" --without-sctp
check opted-in inherited "$enabled"
check opted-out inherited-off "$disabled"
check inherited overridden "$disabled" --without-sctp
check inherited-off restored "$enabled" --with-sctp
check overridden still-off "$disabled"
check restored still-on "$enabled"
touch donor/erts-1/bin/sctp_inet
check donor old-marker "$legacy"
touch donor/erts-1/bin/sctp_configured
printf '%s\n' '#!/bin/sh' 'echo Darwin' > tools/uname
chmod +x tools/uname
check donor nonlinux unknown
check donor nonlinux-explicit unknown --with-sctp
status=0
"$package" donor vm invalid --unknown 2>/dev/null || status=$?
[ "$status" = 2 ]
[ ! -e invalid ]
echo "OTP packaging passed"
