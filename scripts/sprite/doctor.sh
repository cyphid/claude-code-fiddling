#!/usr/bin/env bash
# Runs *on the Sprite*. Checks the things that silently break Remote Control.
set -uo pipefail

KIT="${KIT:-$HOME/.cc-sprite}"
fail=0
ok()   { printf '  \033[32mok\033[0m    %s\n' "$*"; }
bad()  { printf '  \033[31mFAIL\033[0m  %s\n' "$*"; fail=1; }
note() { printf '  \033[33mnote\033[0m  %s\n' "$*"; }

echo "claude"
if command -v claude >/dev/null 2>&1; then
  ok "$(command -v claude) — $(claude --version 2>/dev/null || echo 'version unknown')"
else
  bad "claude not on PATH"
fi

echo "login"
if [ -s "$HOME/.claude/.credentials.json" ] || [ -s "$HOME/.config/claude/.credentials.json" ]; then
  ok "credentials present"
else
  bad "not logged in — run: sprite-cc login  (API keys do not work with Remote Control)"
fi

echo "environment"
# Each of these disables Remote Control or the feature-flag check it depends on.
for v in ANTHROPIC_BASE_URL ANTHROPIC_API_KEY DISABLE_TELEMETRY DO_NOT_TRACK \
         CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC DISABLE_GROWTHBOOK; do
  if [ -n "${!v:-}" ]; then bad "$v is set — unset it"; else ok "$v unset"; fi
done

echo "workspace trust"
# shellcheck disable=SC1091
[ -f "$KIT/config" ] && . "$KIT/config"
PROJECT_DIR="${PROJECT_DIR:-$HOME/work}"
if grep -qs "$PROJECT_DIR" "$HOME/.claude.json" 2>/dev/null; then
  ok "$PROJECT_DIR seen by claude before"
else
  note "$PROJECT_DIR not yet trusted — run \`claude\` there once and accept the dialog"
fi

echo "services"
if command -v sprite-env >/dev/null 2>&1; then
  for s in claude-rc cc-keepalive cc-wake; do
    out="$(sprite-env services get "$s" 2>&1)"
    case "$out" in
      *running*) ok "$s running" ;;
      *)         bad "$s not running — sprite-env services get $s" ;;
    esac
  done
else
  bad "sprite-env missing (not inside a Sprite?)"
fi

echo "keepalive"
if [ -f "$KIT/state/keepalive" ]; then
  ok "hold set: $(cat "$KIT/state/keepalive")"
else
  note "no hold — the Sprite will pause ~30s after it goes idle"
fi

exit $fail
