#!/bin/sh
# Installs the pinned Blood into $1 (default .toolchain) after checking it against the checksum
# recorded here, then the packages this repository uses. A nightly or newer release is a deliberate change
# of this file, never a surprise.
set -e
dir=${1:-$(dirname "$0")/../.toolchain}
version=0.0.27
case "$(uname -s) $(uname -m)" in
"Linux x86_64") host=linux-x86_64 sha=cf8ed8424b7a6bf28425c3464ba9f4d4c005bd0a3c424a14df612ece0e28878a ;;
"Linux aarch64") host=linux-arm64 sha=ad4bcbe4fe12e65ca046b0d20f3ee0da6071c7149c9a466cf1626da9133971a8 ;;
"Darwin arm64") host=macos-arm64 sha=cc95dee3f8a31e936fe7514a99278d6b0498cbb72079a117b37cb08515e1ce2a ;;
*) echo "no Blood toolchain for $(uname -sm)" >&2; exit 1 ;;
esac
mkdir -p "$dir"
archive="$dir/blood.tar.gz"
curl -sSfL --retry 3 --proto '=https' -o "$archive" \
  "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-$host.tar.gz"
if command -v sha256sum >/dev/null; then sum=$(sha256sum "$archive"); else sum=$(shasum -a 256 "$archive"); fi
[ "${sum%% *}" = "$sha" ] || { echo "blood $version does not match its checksum" >&2; exit 1; }
tar xzf "$archive" -C "$dir"
rm "$archive"
"$dir/blood" --version

# The packages of package.lock, into the Blood cache. Without them nothing here builds.
if [ $# = 0 ]; then cd "$(dirname "$0")/.." && scripts/blood pkg fetch; fi
