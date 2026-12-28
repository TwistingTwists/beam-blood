#!/bin/sh
# Runs every experiment and compares what happened with its `expect` file.
# Prints one line each and exits 1 on any difference.
#   experiments/run.sh            all of them
#   experiments/run.sh NAME...    only these, with everything they printed
here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")
blood=$root/scripts/blood

limit() { if command -v timeout > /dev/null; then timeout 60 "$@"; else "$@"; fi; }
want() { sed -n "s/^$1 //p" "$here/$name/expect"; }
differ() { echo "      $*" >> "$out/differs"; }

# Builds happen in a copy, so the compiler leaves nothing in the source tree.
enter() {
  mkdir -p "$out/$1" && cd "$out/$1" || exit 2
  cp "$here/$name/package.blood" package.blood
  cp "$here/$name/$1.blood" main.blood
}

# The program must be refused once, for the declared reason, on the declared line.
refused() {
  enter refused
  limit "$blood" check > said 2>&1 && differ "refused.blood compiles"
  sed -nE 's/^\[[a-z]+\] (rejected|unsupported construct:) ([a-z_]+).* at main\.blood:([0-9]+):.*/\2 \3/p' said > got
  want refused | cmp -s - got || differ "refused.blood: expected $(want refused), got: $(head -3 said)"
}

run() {
  # The subshell keeps the shell's own report of a crash out of the output.
  (limit ./program > said 2>&1) 2> /dev/null
  code=$?
  [ "$code" = "$(want exit)" ] || differ "expected exit $(want exit), got $code: $(head -3 said)"
  # Lines with `#` are measurements that vary. `blood blame` holds a hash.
  grep -v -e '^#' -e '^blood blame:' said > got
  if grep -q '^> ' "$here/$name/expect"; then
    want '>' | diff - got > delta || differ "output differs: $(cat delta)"
  fi
  want has | while read -r text; do grep -qF -- "$text" said || differ "not printed: $text"; done
  want not | while read -r text; do ! grep -qF -- "$text" said || differ "printed: $text"; done
}

accepted() {
  enter accepted
  limit "$blood" build "$name.main" -o ./program > built 2>&1
  status=$?
  symbol=$(want unlinked)
  if [ -n "$symbol" ]; then
    # The linker may report other missing symbols first. Require this one, on a failed link.
    if [ "$status" = 0 ] || [ -x program ]; then
      differ "expected $symbol to be missing, but the build succeeded"
    elif ! grep -q "\"_*$symbol\", referenced from" built &&
         ! grep -Fxq "ld.lld: error: undefined symbol: $symbol" built &&
         ! grep -q ": undefined reference to \`$symbol'$" built; then
      differ "expected $symbol to be missing, got: $(head -3 built)"
    fi
  elif [ -x program ]; then run
  else differ "accepted.blood does not build: $(head -3 built)"
  fi
}

library() {
  enter library
  if [ -f "$here/$name/nif.c" ]; then
    cc -O2 -bundle -undefined dynamic_lookup -I "$ERL_INCLUDE" "$here/$name/nif.c" -o nif.so > built 2>&1 ||
      differ "nif.c does not build: $(head -3 built)"
  fi
  limit "$blood" build "$name" --emit staticlib -o lib.a > built 2>&1 &&
    cc -O2 -I "$here" "$here/$name/host.c" lib.a -o program >> built 2>&1
  if [ -x program ]; then run; else differ "does not build: $(head -3 built)"; fi
}

one() {
  name=$1
  out=$work/$name
  mkdir -p "$out"
  if [ ! -f "$here/$name/expect" ]; then
    echo "FAIL  $name: has no expect file"
    return
  fi
  fact=$(want fact)
  only=$(want only)
  if [ -n "$only" ] && [ "$only" != "$(uname -sm)" ]; then
    echo "skip  $name: only on $only"
    return
  fi
  if [ -f "$here/$name/nif.c" ]; then
    ERL_INCLUDE=$(erl -noshell -eval 'io:put_chars(code:root_dir()), halt().' 2> /dev/null)/usr/include
    if [ ! -f "$ERL_INCLUDE/erl_nif.h" ]; then
      echo "skip  $name: needs Erlang/OTP on PATH"
      return
    fi
  fi
  tried=0
  for kind in refused accepted library; do
    [ -f "$here/$name/$kind.blood" ] || continue
    tried=1
    $kind
  done
  [ -n "$fact" ] && [ $tried = 1 ] || differ "needs a program and a fact"
  if [ -f "$out/differs" ]; then
    printf 'FAIL  %s: %s\n%s\n' "$name" "$fact" "$(cat "$out/differs")"
  else
    printf 'ok    %s: %s\n' "$name" "$fact"
  fi
  if [ -n "$show" ]; then
    for said in "$out"/*/said "$out"/*/built; do
      [ -s "$said" ] && sed "s|^|      |" "$said"
    done
  fi
}

if [ "$1" = --one ]; then
  one "$2"
  exit 0
fi

mkdir -p "$root/.cache"
work=$(mktemp -d "$root/.cache/experiments.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT TERM
show=${1:+yes}
[ -n "$show" ] && JOBS=1
export work show

if [ $# -gt 0 ]; then printf '%s\n' "$@"; else (cd "$here" && for d in */; do echo "${d%/}"; done); fi > "$work/names"
# Timings need a quiet machine, so those run last and one at a time.
while read -r name; do
  if grep -q '^alone$' "$here/$name/expect" 2> /dev/null; then echo "$name" >> "$work/last"; else echo "$name" >> "$work/first"; fi
done < "$work/names"
{
  [ -f "$work/first" ] && xargs -n 1 -P "${JOBS:-4}" "$0" --one < "$work/first"
  [ -f "$work/last" ] && xargs -n 1 "$0" --one < "$work/last"
} | tee "$work/report"

count() { grep -c "^$1 " "$work/report"; }
echo "$(count ok) as expected, $(count FAIL) different, $(count skip) skipped, of $(($(wc -l < "$work/names")))"
[ $(($(count ok) + $(count skip))) = $(($(wc -l < "$work/names"))) ]
