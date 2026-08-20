#!/usr/bin/env bash
# Runs *on the Sprite*. Registers the three runtime services.
#
# A Sprite "service" is owned by the runtime: it starts on boot, restarts if it
# crashes, and comes back on a cold wake. That's what makes Remote Control
# survive the Sprite pausing.
set -euo pipefail

KIT="${KIT:-$HOME/.cc-sprite}"
# shellcheck disable=SC1091
. "$KIT/state/env"

command -v sprite-env >/dev/null 2>&1 || {
  echo "sprite-env not found — are you running this inside a Sprite?" >&2; exit 1; }

ENVS="HOME=$HOME,KIT=$KIT"

svc() {  # svc <name> <args...>  — replace any existing definition
  local name="$1"; shift
  sprite-env services delete "$name" >/dev/null 2>&1 || true
  sprite-env services create "$name" "$@"
}

echo "==> registering claude-rc"
svc claude-rc --cmd /bin/bash --args "$KIT/claude-rc.sh" --env "$ENVS"

echo "==> registering cc-keepalive"
svc cc-keepalive --cmd /bin/bash --args "$KIT/keepalive.sh" --env "$ENVS"

echo "==> registering cc-wake (status page on :8080)"
svc cc-wake --cmd /usr/bin/python3 --args "$KIT/wake.py" --env "$ENVS" --http-port 8080

sprite-env services list
echo
echo "Logs: /.sprite/logs/services/<name>.log"
