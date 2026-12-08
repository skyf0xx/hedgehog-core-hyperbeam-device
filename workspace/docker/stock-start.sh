#!/bin/sh
# Stock node start: key from $HB_KEY_JSON (a key is generated when unset),
# config from /app/config.json.
set -eu
if [ -n "${HB_KEY_JSON:-}" ]; then
  printf '%s' "$HB_KEY_JSON" > /app/node-key.json
  chmod 600 /app/node-key.json
  export HB_KEY=/app/node-key.json
fi
export HB_CONFIG="${HB_CONFIG:-/app/config.json}"
export HB_MODE="${HB_MODE:-prod}"
export HB_PORT="${PORT:-8734}"
exec /app/bin/hb foreground
