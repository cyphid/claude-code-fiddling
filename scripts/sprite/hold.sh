#!/usr/bin/env bash
# Set the keepalive hold. Called by Claude Code hooks and by hand.
#
#   hold.sh at-least 1h   extend the hold to now+1h (never shortens an existing one)
#   hold.sh set 5m        set the hold to exactly now+5m (may shorten)
#   hold.sh off           release
#
# Writes only the deadline; the cc-keepalive service does the actual task
# refresh against the Sprite runtime.
set -euo pipefail

KIT="${KIT:-$HOME/.cc-sprite}"
STATE="$KIT/state/keepalive"
mkdir -p "$(dirname "$STATE")"

secs() {
  local v="${1:-}"
  case "$v" in
    *h) echo $(( ${v%h} * 3600 )) ;;
    *m) echo $(( ${v%m} * 60 )) ;;
    *s) echo "${v%s}" ;;
    ''|*[!0-9]*) echo "bad duration: $v" >&2; exit 1 ;;
    *) echo "$v" ;;
  esac
}

now=$(date +%s)
case "${1:-}" in
  at-least)
    want=$(( now + $(secs "${2:-}") ))
    cur=$(cat "$STATE" 2>/dev/null || echo 0)
    [ "$cur" = "forever" ] && exit 0
    [ "${cur:-0}" -gt "$want" ] 2>/dev/null || echo "$want" > "$STATE"
    ;;
  set)
    [ "$(cat "$STATE" 2>/dev/null)" = "forever" ] && exit 0
    echo $(( now + $(secs "${2:-}") )) > "$STATE"
    ;;
  forever) echo forever > "$STATE" ;;
  off)     rm -f "$STATE" ;;
  status)
    if [ -f "$STATE" ]; then cat "$STATE"; else echo "off"; fi
    ;;
  *) echo "usage: $0 {at-least|set} <dur> | forever | off | status" >&2; exit 1 ;;
esac
