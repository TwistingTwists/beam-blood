#!/bin/sh
# Builds OTP 28.5 without its JIT in .cache/otp-emu, to compare interpreters. About three minutes and 500 MB.
set -eu
cd "$(dirname "$0")/../.."
mkdir -p .cache/otp-emu
cd .cache/otp-emu
[ -f otp.tar.gz ] || curl -fsSL -o otp.tar.gz https://github.com/erlang/otp/releases/download/OTP-28.5/otp_src_28.5.tar.gz
[ -d otp_src_28.5 ] || tar xzf otp.tar.gz
cd otp_src_28.5
export ERL_TOP="$PWD" LANG=C
without=
for part in javac wx odbc ssl megaco debugger observer dialyzer et termcap; do without="$without --without-$part"; done
# shellcheck disable=SC2086
./configure --disable-jit $without > ../configure.log 2>&1
make -j4 > ../make.log 2>&1
ERL_CRASH_DUMP=/dev/null bin/erl -noshell -eval 'io:format("~p ~s~n", [erlang:system_info(emu_flavor), erlang:system_info(version)]), halt().'
