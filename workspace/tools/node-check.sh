#!/usr/bin/env bash
# Check the minimal node release.
#
#   tools/node-check.sh
#
# Builds the image from node/Dockerfile (devices copied in), starts it on an
# internal docker network with a throwaway key and checks that
#   - ~meta@1.0/info answers and reports mode prod;
#   - every device's recipes pass against it;
#   - a built-in device the keep-list removed answers 404;
#   - the log has no device_not_loadable error.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
cd "$WS"
[ -f node/Dockerfile ] || die "no node/Dockerfile: run node tools/generators/cli.mjs node"
devices=$(device_dirs)
[ -n "$devices" ] || die "no device under devices/"

hash=$({ cat hb.pins node/Dockerfile node/config.json node/start.sh
         for d in $devices; do find "devices/$d/src" -type f | sort | xargs cat; done; } | sha12)
tag="hbx-node:$hash"
build_once "$tag" node/Dockerfile "$WS" --build-arg "HB_REF=$HB_REF"

ensure_net
c=hbx-node-check
docker rm -f "$c" >/dev/null 2>&1 || true
trap 'docker rm -f "$c" >/dev/null 2>&1 || true' EXIT
node tools/throwaway-key.mjs out/node-check/key.json
docker run -d --name "$c" --network "$HBX_NET" -e "HB_KEY_JSON=$(cat out/node-check/key.json)" "$tag" >/dev/null
wait_node "$c"

curlx() { "$WS/bin/hbx" --net "$HBX_NET" curl "$@"; }
info=$(curlx -s -i "http://$c:8734/~meta@1.0/info")
case "$info" in *"mode: prod"*) echo "ok     node runs in mode prod" ;; *) die "node is not in mode prod" ;; esac

for d in $devices; do
  "$WS/bin/hbx" --net "$HBX_NET" sh /work/tools/recipe-run.sh "/work/devices/$d/recipes" "http://$c:8734"
done

code=$(curlx -s -o /dev/null -w '%{http_code}' "http://$c:8734/~lua@5.3a/info")
[ "$code" = 404 ] || die "a removed device answered $code, want 404"
echo "ok     a removed device (lua@5.3a) answers 404"

bad=$(docker logs "$c" 2>&1 | grep -c 'device_not_loadable' || true)
[ "$bad" = 0 ] || { docker logs "$c" 2>&1 | grep 'device_not_loadable' | head -3 >&2; die "$bad device_not_loadable error(s) in the node log"; }
echo "ok     no device_not_loadable in the node log"
echo "node-check: ok"
