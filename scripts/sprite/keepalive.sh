#!/usr/bin/env bash
# Service entrypoint: holds the Sprite awake by refreshing a Sprites "task".
#
# Without a live task the Sprite pauses ~30s after the last request, which
# takes the Remote Control connection offline until something wakes it.
# Holding a task keeps it up — and keeps it billing — so the hold is
# deadline-based by default. State lives in $KIT/state/keepalive:
#
#   (missing)      -> no hold; Sprite is free to pause
#   forever        -> hold indefinitely (always-on, always billing)
#   <epoch>        -> hold until that unix timestamp, then release
set -uo pipefail

KIT="${KIT:-$HOME/.cc-sprite}"
STATE="$KIT/state/keepalive"
TASK="${TASK_NAME:-claude-code}"
SOCK=/.sprite/api.sock

api() { curl -sS --max-time 10 --unix-socket "$SOCK" -H 'Content-Type: application/json' "$@"; }

release() { api -X DELETE "http://sprite/v1/tasks/$TASK" >/dev/null 2>&1 || true; }
trap 'release; exit 0' EXIT INT TERM

mkdir -p "$KIT/state"
held=0

while true; do
  want=0
  if [ -f "$STATE" ]; then
    val="$(tr -d '[:space:]' < "$STATE")"
    if [ "$val" = "forever" ]; then
      want=1
    elif [ -n "$val" ] && [ "$val" -gt "$(date +%s)" ] 2>/dev/null; then
      want=1
    else
      rm -f "$STATE"   # deadline passed
    fi
  fi

  if [ "$want" = 1 ]; then
    # 5m expiry refreshed every 60s: four missed beats of slack before the
    # runtime drops the hold on its own.
    api -X PUT "http://sprite/v1/tasks/$TASK" -d '{"expire":"5m"}' >/dev/null 2>&1 \
      || echo "[cc-sprite] keepalive: task refresh failed" >&2
    held=1
  elif [ "$held" = 1 ]; then
    release
    held=0
    echo "[cc-sprite] keepalive: hold released at $(date -Is)"
  fi

  sleep 60
done
