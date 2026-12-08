# Shared shell helpers for tools/*.sh. Source this file; it sets WS (the
# workspace root) and loads hb.pins.
#
# Docker is the only host requirement.

WS=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." && pwd)
# shellcheck disable=SC1091
. "$WS/hb.pins"

HBX_NET=hbx-net   # internal (no egress) network for every node the tools start

die() { echo "$*" >&2; exit 1; }

sha12() { { shasum -a 256 2>/dev/null || sha256sum; } | cut -c1-12; }

ensure_net() {
  docker network inspect "$HBX_NET" >/dev/null 2>&1 \
    || docker network create --internal "$HBX_NET" >/dev/null
}

# Build an image once; $1 tag, $2 Dockerfile, $3 context, rest build args.
build_once() {
  local tag=$1 file=$2 ctx=$3; shift 3
  docker image inspect "$tag" >/dev/null 2>&1 && return 0
  local lock="${TMPDIR:-/tmp}/hbx-build-${tag//[:\/]/-}.lock"
  while ! mkdir "$lock" 2>/dev/null; do sleep 2; done
  if ! docker image inspect "$tag" >/dev/null 2>&1; then
    echo "building $tag (first use, a few minutes)" >&2
    docker build -q -f "$file" "$@" -t "$tag" "$ctx" >/dev/null || { rmdir "$lock"; die "build of $tag failed"; }
  fi
  rmdir "$lock"
}

# The stock kernel image at HB_IMAGE_REF; prints its tag.
stock_image() {
  local tag
  tag="hbx-stock:$(cat "$WS/hb.pins" "$WS/docker/stock.Dockerfile" "$WS/docker/stock-start.sh" | sha12)"
  build_once "$tag" "$WS/docker/stock.Dockerfile" "$WS/docker" --build-arg "HB_IMAGE_REF=$HB_IMAGE_REF"
  echo "$tag"
}

# Wait until a node answers ~meta@1.0/info. $1 container (also its hostname on $HBX_NET).
wait_node() {
  local i
  for i in $(seq 1 90); do
    "$WS/bin/hbx" --net "$HBX_NET" curl -s -m 3 -o /dev/null -w '%{http_code}' "http://$1:8734/~meta@1.0/info" 2>/dev/null | grep -q 200 && return 0
    [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ] || { docker logs "$1" 2>&1 | tail -20 >&2; die "node $1 exited"; }
    sleep 2
  done
  docker logs "$1" 2>&1 | tail -20 >&2
  die "node $1 did not come up"
}

# Wait for a node inside a detached hbx container itself (no network needed).
wait_local() {
  local i
  for i in $(seq 1 "${2:-150}"); do
    docker exec "$1" curl -sf -m 3 -o /dev/null "http://localhost:8734/~meta@1.0/info" 2>/dev/null && return 0
    [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null)" = true ] || { docker logs "$1" 2>&1 | tail -30 >&2; die "container $1 exited"; }
    sleep 2
  done
  docker logs "$1" 2>&1 | tail -30 >&2
  die "node in $1 did not come up"
}

# Device names (snake_case project dirs) under devices/.
device_dirs() { for d in "$WS"/devices/*/; do [ -f "${d}rebar.config" ] && basename "$d"; done; }

# my_device -> my-device@1.0
device_ref() { printf '%s@1.0' "$(printf '%s' "$1" | tr _ -)"; }
