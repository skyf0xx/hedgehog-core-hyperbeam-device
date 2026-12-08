#!/usr/bin/env bash
# Run a device's recipes against the device on a local node.
#
#   tools/recipes.sh <device>
#
# Starts `rebar3 device local` for the device in a container, runs every
# runnable http block of devices/<device>/recipes/*.md (tools/recipe-run.sh)
# and expects a 2xx response (and, after a `text` block, that body), then
# stops the container.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
name=${1:?usage: tools/recipes.sh <device>}
[ -f "$WS/devices/$name/rebar.config" ] || die "no device devices/$name"
c="hbx-local-$name"

docker rm -f "$c" >/dev/null 2>&1 || true
trap 'docker rm -f "$c" >/dev/null 2>&1 || true' EXIT

# `device local` opens a shell and exits on stdin EOF: hold stdin open.
"$WS/bin/hbx" -d --name "$c" -C "devices/$name" \
  sh -c 'sleep infinity | rebar3 device local' >/dev/null
wait_local "$c" 300
docker exec "$c" sh /work/tools/recipe-run.sh "/work/devices/$name/recipes" http://localhost:8734
