#!/bin/sh
# Give both boots one private Linux display. Only the abstract X11 socket is
# enabled, in a new network namespace. No host X socket, lock or TCP listener.
set -eu
exec unshare --user --map-root-user --net bash -eu -s -- "$(dirname "$0")" <<'EOF'
coproc { exec Xvfb :0 -nolock -nolisten unix -nolisten tcp -noreset -displayfd 1; }
pid=$COPROC_PID
trap 'kill "$pid" 2>/dev/null || :; wait "$pid" || :' EXIT
trap 'exit 1' INT TERM
read -r -t 10 display <&"${COPROC[0]}"
# Do not connect to the host desktop or try to launch a session bus.
export DISPLAY=:$display GDK_BACKEND=x11 XAUTHORITY=/dev/null
export DBUS_SESSION_BUS_ADDRESS=unix:abstract=wx-test
"$1/boot.py" windows
EOF
