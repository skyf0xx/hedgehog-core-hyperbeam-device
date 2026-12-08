#!/usr/bin/env bash
# Sign a device release with the Gleam wallet. Docker is the only host
# requirement; no key file ever signs a release.
#
#   tools/sign/run.sh up <device> [--bundler local|<url>] [--allow-public-bundler]
#       start the signing server and print the URL to open in the browser
#       that has the Gleam extension
#   tools/sign/run.sh pin <device>     (local bundler) a consumer node pins the
#                                       signed implementation; recipes must pass
#   tools/sign/run.sh erlang-test <device>   rehearse both waves with a
#                                       throwaway Erlang signer (no browser)
#   tools/sign/run.sh status | reset <device> | down
#
# --bundler defaults to `local`: a bundler container on the internal docker
# network, which never reaches Arweave. A public bundler needs both a URL and
# --allow-public-bundler, and the real wallet: the page refuses the test
# signer then. A finished session writes the implementation IDs to
# targets/pins.json (see tools/generators/cli.mjs target).
set -euo pipefail
. "$(dirname "$0")/../lib.sh"
HERE="$WS/tools/sign"
PORT=8780
BUNDLER=hbx-bundler
CONSUMER=hbx-consumer

cmd=${1:-}; [ $# -eq 0 ] || shift
device=; bundler=local; public=0
while [ $# -gt 0 ]; do
  case "$1" in
    --bundler) bundler=${2:?--bundler needs local or a URL}; shift 2 ;;
    --allow-public-bundler) public=1; shift ;;
    -*) die "unknown option $1" ;;
    *) device=$1; shift ;;
  esac
done

need_device() {
  [ -n "$device" ] || die "usage: tools/sign/run.sh $cmd <device>"
  [ -f "$WS/devices/$device/rebar.config" ] || die "no device devices/$device"
  [ -d "$WS/devices/$device/_build/default/lib/hb" ] || die "devices/$device is not built: run its verify commands first"
  SERVER="hbx-sign-$device"
  OUTDIR="out/sign/$device"
  if [ "$bundler" = local ]; then
    BUNDLER_URL="http://$BUNDLER:8734"
  else
    BUNDLER_URL=$bundler
    [ "$public" = 1 ] || die "a bundler other than the local one needs --allow-public-bundler"
  fi
}

is_up() { [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ]; }

ensure_bundler() {
  [ "$bundler" = local ] || return 0
  ensure_net
  if ! docker inspect "$BUNDLER" >/dev/null 2>&1; then
    docker run -d --name "$BUNDLER" --network "$HBX_NET" \
      -v "$HERE/configs/bundler.json":/app/config.json:ro "$(stock_image)" >/dev/null
  elif ! is_up "$BUNDLER"; then
    docker start "$BUNDLER" >/dev/null
  fi
  wait_node "$BUNDLER"
}

# The dev container's environment for the signing modules.
erl_env() {
  ENVS=(-e "ERL_LIBS=/work/devices/$device/_build/default/lib:/work/devices/$device/_build/default/plugins:/work/out/sign-lib"
        -e HB_PORT=0 -e "HB_BUNDLER=$BUNDLER_URL" -e HB_PINS_FILE=/work/targets/pins.json)
  [ "$public" = 0 ] || ENVS+=(-e HB_ALLOW_PUBLIC_BUNDLER=1)
}

build_modules() {
  mkdir -p "$WS/out/sign-lib/sign/ebin"
  "$WS/bin/hbx" -C "devices/$device" sh -c \
    'erlc -o /work/out/sign-lib/sign/ebin -I _build/default/lib -pa _build/default/lib/hb/ebin /work/tools/sign/erl/hb_sign_flow.erl /work/tools/sign/erl/sign_http.erl'
}

case "$cmd" in
  up)
    need_device
    erl_env
    ensure_bundler
    build_modules
    mkdir -p "$WS/out/sign/$device" "$WS/targets"
    docker rm -f "$SERVER" >/dev/null 2>&1 || true
    "$WS/bin/hbx" -d --name "$SERVER" -p "$PORT" -C "devices/$device" "${ENVS[@]}" \
      escript /work/tools/sign/erl/serve.escript "/work/devices/$device" "/work/$OUTDIR" "$PORT" >/dev/null
    [ "$bundler" != local ] || docker network connect "$HBX_NET" "$SERVER" 2>/dev/null || true
    for _ in $(seq 1 90); do
      docker exec "$SERVER" curl -sf -m 2 -o /dev/null "http://localhost:$PORT/api/state" && break
      is_up "$SERVER" || { docker logs "$SERVER" 2>&1 | tail -20 >&2; die "the signing server exited"; }
      sleep 1
    done
    echo
    echo "Ready (bundler: $BUNDLER_URL). Open in the browser that has the Gleam extension:"
    echo "  http://localhost:$PORT/"
    [ "$public" = 1 ] || echo "Rehearsal without the wallet (local bundler only):  http://localhost:$PORT/?test-signer=1"
    echo "After signing:  tools/sign/run.sh pin $device"
    ;;
  pin)
    need_device
    [ "$bundler" = local ] || die "pin checks need the local bundler"
    [ -f "$WS/$OUTDIR/consumer.json" ] || die "no $OUTDIR/consumer.json: sign the release first"
    ensure_net
    docker rm -f "$CONSUMER" >/dev/null 2>&1 || true
    trap 'docker rm -f "$CONSUMER" >/dev/null 2>&1 || true' EXIT
    docker run -d --name "$CONSUMER" --network "$HBX_NET" \
      -v "$WS/$OUTDIR/consumer.json":/app/config.json:ro "$(stock_image)" >/dev/null
    wait_node "$CONSUMER"
    echo "pins on the consumer node:"
    "$WS/bin/hbx" --net "$HBX_NET" curl -s -H 'accept: application/json' "http://$CONSUMER:8734/~meta@1.0/info/trusted-devices" | grep -o '"[a-z0-9-]*@1.0":"[A-Za-z0-9_-]*"'; echo
    "$WS/bin/hbx" --net "$HBX_NET" sh /work/tools/recipe-run.sh "/work/devices/$device/recipes" "http://$CONSUMER:8734"
    echo "PASS: the consumer node loaded the signed implementation and answered 2xx"
    ;;
  erlang-test)
    need_device
    [ "$bundler" = local ] || die "the Erlang test signer uploads to the local bundler only"
    erl_env
    ensure_bundler
    build_modules
    rm -rf "$WS/$OUTDIR"; mkdir -p "$WS/$OUTDIR"
    # Loading the HyperBEAM NIFs makes the VM segfault (exit 139) when an
    # escript halts, after its results are on disk: accept that exit code and
    # check the results instead.
    "$WS/bin/hbx" --net "$HBX_NET" -C "devices/$device" "${ENVS[@]}" sh -c "
      P=/work/tools/sign/erl; R=/work/devices/$device; O=/work/$OUTDIR
      es() { escript \"\$@\" || [ \$? = 139 ]; }
      es \$P/prepare.escript \$R \$O wave1 &&
      es \$P/erlang_signer.escript \$R \$O 1 &&
      es \$P/prepare.escript \$R \$O wave2 &&
      es \$P/erlang_signer.escript \$R \$O 2"
    grep -q '"trusted-devices":{"' "$WS/$OUTDIR/pins.json" 2>/dev/null || die "the Erlang test signer did not finish: no implementation ID in $OUTDIR/pins.json"
    echo "erlang-test: both waves signed and uploaded to the local bundler; pins in $OUTDIR/pins.json and targets/pins.json"
    ;;
  status)
    docker ps -a --filter name=hbx-sign- --filter name="$BUNDLER" --filter name="$CONSUMER" --format '{{.Names}}\t{{.Status}}'
    ;;
  reset)
    need_device
    docker rm -f "$SERVER" "$BUNDLER" "$CONSUMER" >/dev/null 2>&1 || true
    rm -rf "$WS/$OUTDIR"
    echo "session and bundler cleared; run tools/sign/run.sh up $device"
    ;;
  down)
    for c in $(docker ps -a --format '{{.Names}}' | grep -E "^(hbx-sign-|$BUNDLER\$|$CONSUMER\$)" || true); do
      docker rm -f "$c" >/dev/null
    done
    echo "stopped."
    ;;
  *)
    sed -n 2,19p "$0"; exit 2 ;;
esac
