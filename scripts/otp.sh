#!/bin/sh
# Makes an installation of OTP that runs on this project's VM, from its installed files:
#
#     scripts/otp.sh OTP VM DIRECTORY [--with-sctp | --without-sctp]
#
# OTP is the installation root containing bin, erts-* and lib, VM the built `vm.cli.main`. Everything in DIRECTORY
# is a link to what is in OTP, but for `beam.smp`, which is a link to VM, and the programs that look for the rest from where they
# are, which are copies. Next to it are the modules that the BEAM has inside itself, so that a release finds them, too, which gets
# the programs but not all of `lib`. So `erl`, `erlc`, `escript`, and whatever starts them, such as `elixir` and `mix`, need no change.
#
# On Linux, inherit SCTP markers from scripts/otp-sctp.mk or an earlier package. Without them the driver stays off
# and the socket NIF uses runtime detection. Pass a flag to specify the build for both.
set -eu
usage() { sed -n '2,12s/^# \{0,1\}//p' "$0" >&2; exit 2; }
case $# in
    3) sctp=inherit ;;
    4) case $4 in --with-sctp | --without-sctp) sctp=$4 ;; *) usage ;; esac ;;
    *) usage ;;
esac
otp=$(cd "$1" && pwd -P)
vm=$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")
[ -x "$vm" ] || { echo "$0: there is no $vm" >&2; exit 1; }
erts=$(cd "$otp" && ls -d erts-*)
mkdir "$3" "$3/bin" "$3/$erts" "$3/$erts/bin"
to=$(cd "$3" && pwd -P)
for f in "$otp"/*; do case ${f##*/} in bin | "$erts") ;; *) ln -s "$f" "$to/" ;; esac; done
for f in "$otp/$erts"/*; do [ "${f##*/}" = bin ] || ln -s "$f" "$to/$erts/"; done
# Skip donor emulators, including debug builds. Rebuild preloaded from lib when repackaging.
for dir in "$erts/bin" bin; do
    for f in "$otp/$dir"/*; do
        case ${f##*/} in
            beam | beam.smp | beam.*.smp) continue ;;
            preloaded | sctp_inet | sctp_configured) [ "$dir" = bin ] || continue ;;
        esac
        cp "$f" "$to/$dir/"
    done
done
ln -s "$vm" "$to/$erts/bin/beam.smp"
cp -R "$otp/lib/$erts/ebin" "$to/$erts/bin/preloaded"

# sctp_inet requests the driver. Only sctp_configured tells the socket NIF
# that this is a known build decision, including an explicit disable.
[ "$(uname -s)" = Linux ] || exit 0
bin=$to/$erts/bin
case $sctp in
    --with-sctp) touch "$bin/sctp_configured" "$bin/sctp_inet" ;;
    --without-sctp) touch "$bin/sctp_configured" ;;
    inherit)
        for marker in sctp_configured sctp_inet; do
            [ ! -f "$otp/$erts/bin/$marker" ] || touch "$bin/$marker"
        done ;;
esac
