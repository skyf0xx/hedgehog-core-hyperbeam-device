#!/usr/bin/env bash
# Rehearse how a node loads a device by pin, on the stock kernel.
#
#   tools/rehearse.sh <device>
#
# Route A: a throwaway key signs the device into a local fs store
# (tools/sign-local.escript, no upload); a stock kernel node at HB_IMAGE_REF
# starts with only a `trusted-devices` pin to the implementation ID, the
# production shape, and the device's recipes run against it. The node sits on
# an internal docker network: nothing leaves the machine.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
name=${1:?usage: tools/rehearse.sh <device>}
[ -f "$WS/devices/$name/rebar.config" ] || die "no device devices/$name"
ref=$(device_ref "$name")
out="$WS/out/rehearse/$name"
c="hbx-rehearse-$name"

mkdir -p "$out"
rm -rf "$out/signed"
[ -f "$out/key.json" ] || node "$WS/tools/throwaway-key.mjs" "$out/key.json"

echo "signing $name with a throwaway key"
"$WS/bin/hbx" -C "devices/$name" -e ERL_LIBS=/work/devices/$name/_build/default/lib \
  escript /work/tools/sign-local.escript "/work/out/rehearse/$name/key.json" "/work/out/rehearse/$name/signed" \
  > "$out/sign.log" 2>&1 || true
[ -f "$out/signed/ids.json" ] || { tail -30 "$out/sign.log" >&2; die "signing failed"; }
impl=$(sed -n 's/.*"impl-id":"\([^"]*\)".*/\1/p' "$out/signed/ids.json")
[ -n "$impl" ] || die "no implementation ID in ids.json"
printf '{ "trusted-devices": { "%s": "%s" } }\n' "$ref" "$impl" > "$out/config.json"
echo "pin: $ref -> $impl"

image=$(stock_image)
ensure_net
docker rm -f "$c" >/dev/null 2>&1 || true
trap 'docker rm -f "$c" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$c" --network "$HBX_NET" \
  -v "$out/config.json":/app/config.json:ro \
  -v "$out/signed/fs":/app/cache-mainnet/fs \
  "$image" >/dev/null
wait_node "$c"

pins=$("$WS/bin/hbx" --net "$HBX_NET" curl -s -H 'accept: application/json' "http://$c:8734/~meta@1.0/info/trusted-devices")
case "$pins" in *"$impl"*) echo "node holds the pin" ;; *) die "node does not report the pin: $pins" ;; esac

"$WS/bin/hbx" --net "$HBX_NET" sh /work/tools/recipe-run.sh "/work/devices/$name/recipes" "http://$c:8734"
echo "rehearse: $name loads by pin on the stock kernel"
