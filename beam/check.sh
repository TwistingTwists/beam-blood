#!/bin/sh
# Compares the Blood reader with OTP's own tools over every module of the installed OTP and Elixir
# and over freshly compiled fixtures, then feeds it damaged files.
#
#   beam/check.sh            needs `erl`, `erlc`, `escript`, `elixir` and `elixirc` on PATH
#   UPDATE=1 beam/check.sh   refreshes the tables for this OTP (28 uses fixtures/otp28)
#
# Nothing is left behind: all output goes to a temporary directory.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
here=$root/beam
work=$(mktemp -d "${TMPDIR:-/tmp}/beam-check.XXXXXX")
trap 'rm -rf "$work"' EXIT
fail() { echo "FAILED: $*" >&2; exit 1; }

otp=$(erl -noshell -eval 'io:put_chars(code:lib_dir()), halt().')
elixir=$(dirname "$(elixir -e 'IO.write(:code.lib_dir(:elixir))')")
version=$(cat "$(dirname "$otp")"/releases/*/OTP_VERSION)
echo "OTP $version, Elixir $(cat "$elixir/../VERSION" 2>/dev/null || elixir --short-version)"

# 1. The opcode table is what this OTP says it is.
escript "$here/gen_opcodes.escript" > "$work/opcodes.blood"
# The reader always builds with the newest table. An OTP 28 refresh must never
# remove the seven newer opcodes, or replace the newer installation's usage counts.
opcodes=$here/opcodes.blood
usage=$here/opcode_usage.tsv
case "$version" in
  28.*)
    opcodes=$here/fixtures/otp28/opcodes.blood.expected
    usage=$here/fixtures/otp28/opcode_usage.tsv
    # Check every shared entry in the actual reader too, even opcodes no fixture uses.
    shared() {
      awk '/^pub const OPCODE_(NAMES|ARITIES):/ { left = 185 }
           /^    / && left > 0 { print; left-- }' "$1"
    }
    shared "$here/opcodes.blood" > "$work/reader"
    shared "$work/opcodes.blood" > "$work/shared"
    cmp -s "$work/reader" "$work/shared" || fail "the reader disagrees with OTP 28 on opcode names or arities"
    ;;
esac
if [ -n "${UPDATE:-}" ]; then cp "$work/opcodes.blood" "$opcodes"; fi
cmp -s "$work/opcodes.blood" "$opcodes" || fail "$opcodes is not what gen_opcodes.escript writes"

# 2. The program and the fixtures do not depend on each other. Each fixture is compiled into a
# directory of its own, since the variants share a module name.
fixtures=$here/fixtures
mkdir "$work/plain" "$work/classic" "$work/debug" "$work/stripped" "$work/tiny" "$work/elixir"
(cd "$root" && scripts/blood --db "$work/db" build beam.cli.main -o "$work/beam-cli" > "$work/build.log" 2>&1) & build=$!
erlc -o "$work/plain" "$fixtures/beam_fixture.erl" & a=$!
# As OTP 27 and earlier wrote them: short atoms, literals compressed with zlib.
erlc +no_long_atoms +compressed_literals -DCLASSIC -o "$work/classic" "$fixtures/beam_fixture.erl" & b=$!
erlc +beam_debug_info +line_coverage +debug_info -o "$work/debug" "$fixtures/beam_fixture.erl" & c=$!
# Without the type table, but with the indexes into it.
erlc +strip_types -o "$work/stripped" "$fixtures/beam_fixture.erl" & f=$!
erlc +slim +deterministic -o "$work/tiny" "$fixtures/beam_tiny.erl" & d=$!
elixirc -o "$work/elixir" "$fixtures/beam_fixture.ex" & e=$!
wait $build || { cat "$work/build.log" >&2; fail "build"; }
for job in $a $b $c $d $e $f; do wait $job || fail "a fixture did not compile"; done

# 3. The comparison.
set -- "fixture=$work/plain" "fixture=$work/classic" "fixture=$work/debug" "fixture=$work/tiny" "fixture=$work/elixir"
fixture_dirs="$*"
escript "$here/compare.escript" "$work/beam-cli" - "$@" || fail "fixtures differ"
# OTP's disassembler cannot read every module without a type table. The instructions must be those of the module with one.
for variant in plain stripped; do "$work/beam-cli" "$work/$variant/beam_fixture.beam" > "$work/$variant.txt" || fail "the $variant fixture"; done
grep -q '^types -$' "$work/stripped.txt" || fail "the stripped fixture has a type table"
[ "$(grep '^instructions' "$work/plain.txt")" = "$(grep '^instructions' "$work/stripped.txt")" ] || fail "the instructions change without a type table"
# Can it fail? A stand-in that changes one digit of the checksum must be caught in every file.
printf '#!/bin/sh\n"%s" "$@" | sed "s/^\\(instructions .*\\)[0-4]\\$/\\19/;t\n s/^\\(instructions .*\\)[5-9]\\$/\\10/"\n' "$work/beam-cli" > "$work/liar"
chmod +x "$work/liar"
# shellcheck disable=SC2086
if escript "$here/compare.escript" "$work/liar" - $fixture_dirs > "$work/liar.log"; then fail "the comparison accepts a wrong checksum"; fi
grep -q 'equal 0,' "$work/liar.log" || fail "the comparison missed a wrong checksum: $(tail -2 "$work/liar.log")"
echo "a wrong checksum is caught in every fixture"
set --
for dir in "$otp"/*/ebin; do set -- "$@" "otp=$dir"; done
for dir in "$elixir"/*/ebin; do set -- "$@" "elixir=$dir"; done
escript "$here/compare.escript" "$work/beam-cli" "$work/usage.tsv" "$@" || fail "installed modules differ"
if [ -n "${UPDATE:-}" ]; then cp "$work/usage.tsv" "$usage"; fi
cmp -s "$work/usage.tsv" "$usage" || fail "$usage is not what this run measured"

# 4. Damaged files: every truncation, as it is and with the size in the container put right, random single bytes, and extreme values in every aligned word.
# A trap ends the program with status 101 and stops this script.
"$work/beam-cli" --stress 1 5000 "$work/tiny/beam_tiny.beam"
"$work/beam-cli" --stress 2 5000 "$work/plain/beam_fixture.beam" "$work/classic/beam_fixture.beam" \
  "$work/debug/beam_fixture.beam" "$work/stripped/beam_fixture.beam" "$work/elixir/Elixir.BeamFixture.beam"
echo "ok"
