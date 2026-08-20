#!/usr/bin/env bash
# Runs *on the Sprite*. Wires Claude Code hooks to the keepalive hold, so the
# box holds itself awake exactly while it's working or waiting on you, and
# lets itself pause otherwise.
#
# Merges into ~/.claude/settings.json without disturbing other settings.
set -euo pipefail
KIT="${KIT:-$HOME/.cc-sprite}"
python3 - "$KIT" <<'PY'
import json, os, sys

kit = sys.argv[1]
hold = os.path.join(kit, "hold.sh")
path = os.path.expanduser("~/.claude/settings.json")
os.makedirs(os.path.dirname(path), exist_ok=True)

try:
    with open(path) as f:
        settings = json.load(f)
except (OSError, ValueError):
    settings = {}

def entry(matcher, spec):
    return {
        "matcher": matcher,
        "hooks": [{"type": "command", "command": f"{hold} {spec}"}],
        "_ccSprite": True,
    }

ours = {
    # About to work: hold for an hour.
    "UserPromptSubmit": [entry("*", "at-least 1h")],
    # Long turns: every tool call pushes the deadline out.
    "PostToolUse":      [entry("*", "at-least 30m")],
    # Blocked on a human: pausing here would strand the prompt.
    "Notification":     [entry("permission_prompt|idle_prompt|agent_needs_input|elicitation_dialog",
                               "at-least 1h")],
    # Idle again: keep a short grace window for a quick follow-up, then pause.
    "Stop":             [entry("*", "set 5m")],
    "SessionEnd":       [entry("*", "set 5m")],
}

hooks = settings.setdefault("hooks", {})
for event, entries in ours.items():
    kept = [e for e in hooks.get(event, []) if not e.get("_ccSprite")]
    hooks[event] = kept + entries

with open(path, "w") as f:
    json.dump(settings, f, indent=2)
    f.write("\n")
print(f"wrote hooks to {path}")
PY
