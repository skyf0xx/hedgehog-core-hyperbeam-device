#!/bin/sh
set -eu
# The node's identity key comes from the environment (a platform secret),
# never from the image.
[ -n "${HB_KEY_JSON:-}" ] || { echo "HB_KEY_JSON is required" >&2; exit 1; }
printf '%s' "$HB_KEY_JSON" > /app/node-key.json
chmod 600 /app/node-key.json
export HB_KEY=/app/node-key.json
export HB_CONFIG=/app/config.json
export HB_MODE=prod
export HB_PORT="${PORT:-8734}"
exec /app/bin/hb foreground
