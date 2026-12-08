#!/bin/sh
# Run every runnable block of a device's recipes against a node.
#
#   recipe-run.sh <recipes-dir> <base-url>
#
# Meant for inside the dev container (sh, awk, curl); tools/recipes.sh and
# the other checks call it through bin/hbx. A block is runnable when it is
# fenced as `http` (a `METHOD /path` line, optional `Name: value` header
# lines, a blank line, an optional body) and has no placeholder: `<...>`,
# `$(` or a backtick. A `text` block right after an http block is the
# expected response body. Every response must be 2xx. Exit 1 on any failure,
# or when no block ran.
set -eu
DIR=$1
BASE=${2%/}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

fail=0
ran=0
for f in "$DIR"/*.md; do
  [ -f "$f" ] || continue
  rm -f "$TMP"/req.* "$TMP"/exp.*
  awk -v out="$TMP" '
    function flush() {
      if (lang == "http") {
        n++; file = out "/req." n; printf "%s", body > file; close(file); last = n
      } else if (lang == "text" && last > 0) {
        file = out "/exp." last; printf "%s", body > file; close(file); last = 0
      } else if (lang != "") { last = 0 }
      lang = ""; body = ""
    }
    /^```/ {
      if (inblock) { flush(); inblock = 0; next }
      inblock = 1; lang = substr($0, 4); sub(/[ \t].*$/, "", lang); body = ""; next
    }
    inblock { body = body $0 "\n"; next }
    NF > 0 { last = 0 }
  ' "$f"
  for req in "$TMP"/req.*; do
    [ -f "$req" ] || continue
    n=${req##*.}
    if grep -q '<[^ >][^>]*>\|\$(\|`' "$req"; then
      echo "skip   $(basename "$f") block $n: placeholder"
      continue
    fi
    read -r method path < "$req"
    # headers: lines after the first up to the first blank line; body: the rest
    : > "$TMP/hdr"; : > "$TMP/data"
    awk -v h="$TMP/hdr" -v d="$TMP/data" 'NR==1{next} !blank && /^[ \t]*$/ {blank=1; next} !blank {print > h; next} {print > d}' "$req"
    set -- -s -m 60 -X "$method" -o "$TMP/body" -w '%{http_code}'
    while IFS= read -r line; do [ -z "$line" ] || set -- "$@" -H "$line"; done < "$TMP/hdr"
    [ ! -s "$TMP/data" ] || set -- "$@" --data-binary "@$TMP/data"
    code=$(curl "$@" "$BASE$path" || echo 000)
    ran=$((ran + 1))
    case $code in
      2??) ;;
      *) echo "FAIL   $(basename "$f") $method $path -> $code"; head -c 300 "$TMP/body"; echo; fail=1; continue ;;
    esac
    if [ -f "$TMP/exp.$n" ]; then
      printf '%s' "$(cat "$TMP/exp.$n")" > "$TMP/want"
      printf '%s' "$(cat "$TMP/body")" > "$TMP/got"
      if cmp -s "$TMP/want" "$TMP/got"; then
        echo "ok     $(basename "$f") $method $path -> $code (body matches)"
      else
        echo "FAIL   $(basename "$f") $method $path -> $code, body differs"
        echo "  want: $(head -c 200 "$TMP/want")"; echo "  got:  $(head -c 200 "$TMP/got")"
        fail=1
      fi
    else
      echo "ok     $(basename "$f") $method $path -> $code"
    fi
  done
done
[ "$ran" -gt 0 ] || { echo "no runnable recipe block under $DIR" >&2; exit 1; }
exit $fail
