#!/usr/bin/env bash
# Check every targets/<target>.json against that target's kernel.
#
#   tools/targets-check.sh
#
# lapee, snp, andee: tools/check-target.escript, which runs the kernel's own
# rules for an operator config (the LapEE/SNP init validator; the AndEE
# overlay's stripped keys) in the dev container.
# docker-node: a stock node at HB_IMAGE_REF boots with the file and must
# report every pin under ~meta@1.0/info/trusted-devices.
# A pin the config lacks (targets/pins.json not written yet) warns; it fails
# only with REQUIRE_PINS=1.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
cd "$WS"
shopt -s nullglob
files=(targets/*.json)
files=("${files[@]/targets\/pins.json/}")
checked=0
refs=()
for d in $(device_dirs); do refs+=("$(device_ref "$d")"); done
[ ${#refs[@]} -gt 0 ] || die "no device under devices/"

for f in "${files[@]}"; do
  [ -n "$f" ] || continue
  t=$(basename "$f" .json)
  case "$t" in docker-node|lapee|andee|snp) ;; *) die "unknown target file $f" ;; esac
  "$WS/bin/hbx" escript /work/tools/check-target.escript "$t" "/work/$f" "${refs[@]}"
  pins=$(sed -n 's/.*"\([^"]*@1.0\)":.*/\1/p' "$f" | sort -u | wc -l | tr -d ' ')
  if [ "$pins" -lt "${#refs[@]}" ]; then
    echo "warn: $f pins $pins of ${#refs[@]} device(s): sign a release and regenerate" >&2
    [ "${REQUIRE_PINS:-0}" != 1 ] || die "REQUIRE_PINS=1 and $f does not pin every device"
  fi
  if [ "$t" = docker-node ]; then
    ensure_net
    c=hbx-target-check
    docker rm -f "$c" >/dev/null 2>&1 || true
    trap 'docker rm -f "$c" >/dev/null 2>&1 || true' EXIT
    docker run -d --name "$c" --network "$HBX_NET" -v "$WS/$f":/app/config.json:ro "$(stock_image)" >/dev/null
    wait_node "$c"
    got=$("$WS/bin/hbx" --net "$HBX_NET" curl -s -H 'accept: application/json' "http://$c:8734/~meta@1.0/info/trusted-devices")
    for id in $(sed -n 's/.*@1.0": *"\([A-Za-z0-9_-]*\)".*/\1/p' "$f"); do
      case "$got" in *"$id"*) ;; *) die "the node does not report the pin $id: $got" ;; esac
    done
    docker rm -f "$c" >/dev/null
    trap - EXIT
    echo "docker-node: a stock node at HB_IMAGE_REF boots with $f and reports its pins"
  fi
  checked=$((checked + 1))
done
[ "$checked" -gt 0 ] || die "no target config under targets/: run tools/generators/cli.mjs target <target>"
echo "targets-check: $checked target(s) ok"
