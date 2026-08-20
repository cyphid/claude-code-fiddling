#!/usr/bin/env bash
# Runs *on the Sprite*. Installs Claude Code and lays down the kit.
# Idempotent: safe to re-run to upgrade.
set -euo pipefail

KIT="${KIT:-$HOME/.cc-sprite}"
CONFIG="$KIT/config"

log() { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarn:\033[0m %s\n' "$*" >&2; }

mkdir -p "$KIT/state" "$KIT/log"

# ---- config (first run only; edit $KIT/config afterwards) -------------------
if [ ! -f "$CONFIG" ]; then
  cat > "$CONFIG" <<EOF
# Directory the Remote Control server serves sessions from.
PROJECT_DIR="\$HOME/work"

# Extra args appended to \`claude remote-control\`.
# e.g. --spawn worktree  (per-session git worktrees; requires a git repo)
#      --capacity 8
CC_RC_EXTRA_ARGS=""

# Session name prefix shown in the list at claude.ai/code.
CC_RC_NAME_PREFIX="sprite"
EOF
  log "wrote $CONFIG"
fi
# shellcheck disable=SC1090
. "$CONFIG"
PROJECT_DIR="${PROJECT_DIR:-$HOME/work}"
mkdir -p "$PROJECT_DIR"

# ---- record the identity the services must run as --------------------------
cat > "$KIT/state/env" <<EOF
HOME=$HOME
USER=$(id -un)
KIT=$KIT
EOF

# ---- Claude Code -----------------------------------------------------------
# Sprites ship with Claude Code preinstalled, so this is usually a no-op.
if command -v claude >/dev/null 2>&1; then
  log "claude preinstalled: $(claude --version 2>/dev/null || echo unknown)"
  [ "${UPGRADE_CLAUDE:-0}" = "1" ] && { log "upgrading"; claude update || warn "upgrade failed"; }
else
  log "claude not found; installing"
  if curl -fsSL https://claude.ai/install.sh | bash; then
    :
  elif command -v npm >/dev/null 2>&1; then
    warn "install.sh failed, falling back to npm"
    npm install -g @anthropic-ai/claude-code
  else
    echo "could not install Claude Code (no installer, no npm)" >&2
    exit 1
  fi
fi

# The native installer drops the binary in ~/.local/bin; make sure logins see it.
if ! grep -qs 'cc-sprite PATH' "$HOME/.bashrc" 2>/dev/null; then
  printf '\n# cc-sprite PATH\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$HOME/.bashrc"
fi
export PATH="$HOME/.local/bin:$PATH"

CLAUDE_BIN="$(command -v claude || true)"
[ -n "$CLAUDE_BIN" ] || { echo "claude not on PATH after install" >&2; exit 1; }
echo "CLAUDE_BIN=$CLAUDE_BIN" >> "$KIT/state/env"
log "claude: $CLAUDE_BIN ($("$CLAUDE_BIN" --version 2>/dev/null || echo '?'))"

# ---- optional: GitHub CLI --------------------------------------------------
if [ "${INSTALL_GH:-0}" = "1" ] && ! command -v gh >/dev/null 2>&1; then
  log "installing gh"
  (curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
     | dd of=/usr/share/keyrings/githubcli-archive-keyring.gpg 2>/dev/null \
   && echo "deb [signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
     > /etc/apt/sources.list.d/github-cli.list \
   && apt-get update -qq && apt-get install -y -qq gh) || warn "gh install failed (non-fatal)"
fi

chmod +x "$KIT"/*.sh "$KIT"/*.py 2>/dev/null || true

# ---- keepalive hooks -------------------------------------------------------
log "installing keepalive hooks"
bash "$KIT/install-hooks.sh"

log "bootstrap done. Next: register services with  bash $KIT/install-services.sh"
