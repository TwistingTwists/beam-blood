#!/bin/sh
# Fetches AtomVM at the pinned commit and builds it, interpreter only, into .cache/atomvm.
# Nothing of it is copied into this repository.
#
# Needs git, curl, cmake, ninja, gperf, rebar3, a C compiler and Erlang/OTP on PATH. About two minutes.
set -eu
commit=3a9ea46b8cf28066caf126c46119dc58f950de5f
mbedtls=3.6.5
mbedtls_sha=4a11f1777bb95bf4ad96721cac945a26e04bf19f57d905f241fe77ebeddf46d8
dir=$(cd "$(dirname "$0")/../.." && pwd)/.cache/atomvm
mkdir -p "$dir"
cd "$dir"
export REBAR_CACHE_DIR="$dir/rebar"

if [ "$(git -C src rev-parse HEAD 2> /dev/null)" != "$commit" ]; then
  git init --quiet src
  git -C src fetch --quiet --depth 1 https://github.com/atomvm/AtomVM.git "$commit"
  git -C src checkout --quiet FETCH_HEAD
fi

# Without it AtomVM has no random numbers, and two tests that have nothing to do with cryptography fail.
if [ ! -d mbedtls ]; then
  curl -sSfL --proto '=https' -o mbedtls.tar.bz2 \
    "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$mbedtls/mbedtls-$mbedtls.tar.bz2"
  if command -v sha256sum > /dev/null; then sum=$(sha256sum mbedtls.tar.bz2); else sum=$(shasum -a 256 mbedtls.tar.bz2); fi
  [ "${sum%% *}" = "$mbedtls_sha" ] || { echo "MbedTLS does not match its checksum" >&2; exit 1; }
  tar xjf mbedtls.tar.bz2
  cmake -S "mbedtls-$mbedtls" -B mbedtls-build -G Ninja -DCMAKE_BUILD_TYPE=Release -DENABLE_TESTING=OFF -DENABLE_PROGRAMS=OFF \
    -DUSE_SHARED_MBEDTLS_LIBRARY=ON -DCMAKE_INSTALL_NAME_DIR="$dir/mbedtls/lib" -DCMAKE_BUILD_WITH_INSTALL_NAME_DIR=ON \
    -DCMAKE_INSTALL_PREFIX="$dir/mbedtls" > mbedtls.log
  ninja -C mbedtls-build install >> mbedtls.log
fi

cmake -S src -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DMBEDTLS_ROOT_DIR="$dir/mbedtls" > cmake.log 2>&1 ||
  { tail -20 cmake.log >&2; exit 1; }
ninja -C build > build.log 2>&1 || { tail -20 build.log >&2; exit 1; }
echo "AtomVM $(echo $commit | cut -c1-10) is in $dir/build"
