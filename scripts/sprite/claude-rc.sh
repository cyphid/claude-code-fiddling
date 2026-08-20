#!/usr/bin/env bash
# Service entrypoint: runs the Claude Code Remote Control server.
#
# Restarted by the Sprite runtime on crash and on cold wake. Restarting
# `claude remote-control` in the same directory re-attaches the sessions the
# previous server was serving (for ~4h after it stopped), so a cold wake
# usually lands you back in the same session at claude.ai/code.
set -uo pipefail

KIT="${KIT:-$HOME/.cc-sprite}"
# shellcheck disable=SC1091
[ -f "$KIT/config" ] && . "$KIT/config"

export PATH="$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin"
PROJECT_DIR="${PROJECT_DIR:-$HOME/work}"

# Remote Control refuses to start (or silently loses its feature flag) when
# these are set. Strip them from the service environment.
unset ANTHROPIC_BASE_URL ANTHROPIC_API_KEY \
      DISABLE_TELEMETRY DO_NOT_TRACK \
      CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC DISABLE_GROWTHBOOK

export CLAUDE_REMOTE_CONTROL_SESSION_NAME_PREFIX="${CC_RC_NAME_PREFIX:-sprite}"

mkdir -p "$PROJECT_DIR" "$KIT/log"
cd "$PROJECT_DIR" || exit 1

# Don't spin if the account isn't logged in yet — back off so the log stays
# readable and `sprite-cc login` has a calm machine to attach to.
if [ ! -s "$HOME/.claude/.credentials.json" ] && [ ! -s "$HOME/.config/claude/.credentials.json" ]; then
  echo "[cc-sprite] not logged in yet; run: sprite-cc login" >&2
  sleep 30
  exit 1
fi

echo "[cc-sprite] starting remote control in $PROJECT_DIR at $(date -Is)"
# shellcheck disable=SC2086
exec claude remote-control ${CC_RC_EXTRA_ARGS:-}
