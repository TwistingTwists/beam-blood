#!/bin/sh
# Makes an installation of OTP that runs on this project's VM, out of one that runs on the BEAM:
#
#     scripts/otp.sh OTP VM DIRECTORY
#
# OTP is the directory of the installation (what `code:root_dir()` says there), VM the built `vm.cli.main`. Everything in DIRECTORY
# is a link to what is in OTP, but for `beam.smp`, which is a link to VM, and the programs that look for the rest from where they
# are, which are copies. Next to it are the modules that the BEAM has inside itself, so that a release finds them, too, which gets
# the programs but not all of `lib`. So `erl`, `erlc`, `escript`, and whatever starts them, such as `elixir` and `mix`, need no change.
set -eu
[ $# = 3 ] || { sed -n '2,8s/^# \{0,1\}//p' "$0" >&2; exit 2; }
otp=$(cd "$1" && pwd -P)
vm=$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")
[ -x "$vm" ] || { echo "$0: there is no $vm" >&2; exit 1; }
erts=$(cd "$otp" && ls -d erts-*)
mkdir "$3" "$3/bin" "$3/$erts" "$3/$erts/bin"
to=$(cd "$3" && pwd -P)
for f in "$otp"/*; do case ${f##*/} in bin | "$erts") ;; *) ln -s "$f" "$to/" ;; esac; done
for f in "$otp/$erts"/*; do [ "${f##*/}" = bin ] || ln -s "$f" "$to/$erts/"; done
for f in "$otp/$erts"/bin/*; do case ${f##*/} in beam.smp) ln -s "$vm" "$to/$erts/bin/beam.smp" ;; *) cp "$f" "$to/$erts/bin/" ;; esac; done
cp -R "$otp/lib/$erts/ebin" "$to/$erts/bin/preloaded"
for f in "$otp"/bin/*; do cp "$f" "$to/bin/"; done
