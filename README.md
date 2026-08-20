# Claude Code on a Fly.io Sprite

A setup kit that turns a [Fly.io Sprite](https://fly.io/sprites) into a persistent,
remote-controlled box you can drive from [claude.ai/code](https://claude.ai/code)
or the Claude mobile app.

---

## How Fly intends Claude Code to run on Sprites

Worth knowing before you pick an approach, because Fly documents three paths and
none of them is "Remote Control" by name:

1. **Interactive, inside the Sprite.** Every Sprite ships with Claude Code
   *preinstalled*, plus an `/.sprite/llm.txt` briefing and prebuilt Skills so the
   agent can drive its own environment. The intended flow is literally
   `sprite console` → `claude`. Because the Sprite is a hardware-isolated VM,
   this is also Fly's pitch for running `--dangerously-skip-permissions` safely:
   worst case you throw the sandbox away.
2. **Managed Agents with a self-hosted environment.** Anthropic runs the agent
   loop and model; each session's tools execute in a `claude-agent-*` Sprite that
   you own, so filesystem and network egress stay in your infrastructure. This is
   API-key driven, for programmatic workloads, not for a personal box.
3. **Agent swarms.** An orchestrating Claude Code holds a Sprites API token and
   farms subtasks out to one Sprite per agent.

If path 1 is all you want, you don't need this repo:

```bash
curl -fsSL https://sprites.dev/install.sh | sh
sprite org auth
sprite create my-sprite     # drops you into a console
claude                      # already installed
```

That gives you a durable sandbox you reach from a terminal. What it doesn't give
you is a session you can pick up from a phone or a browser — that's Remote Control.

**Remote Control is a fourth path, and it works** — it just isn't on Fly's list,
so nothing in their docs sets it up for you. Remote Control is a client of
Anthropic's relay: the machine opens no listening port, it dials out and polls.
A Sprite has full outbound network, so `claude remote-control` connects fine.

The one thing you have to engineer is the Sprite's **pause behavior**, and Fly
does document that — their [Keeping a Sprite Running](https://docs.sprites.dev/keeping-sprites-running/)
page names "background AI agents (Claude Code, Codex)" as its motivating case.

## The problem this kit solves

A Sprite pauses roughly 30 seconds after it stops getting requests. Two stages:

| Stage | What happens | Wake |
| --- | --- | --- |
| **Warm** | VM suspends, process state preserved, compute billing stops | 100–500 ms on the next inbound HTTP request |
| **Cold** | In-memory state dropped, processes gone; disk intact | 1–2 s, processes restart |

Neither is fatal, but both break the naive `sprite console && claude remote-control`
setup: close the terminal, the Sprite pauses, the session goes offline at
claude.ai/code, and nothing on the Anthropic side can wake it — the relay doesn't
know your Sprite's URL.

So the kit installs three **Services** (runtime-owned processes that auto-start on
boot and come back on a cold wake):

- **`claude-rc`** — runs `claude remote-control` in your project directory.
  Restarting it in the same directory re-attaches the sessions the previous
  server was serving, so a cold wake usually drops you back into the same
  session rather than a fresh one. (That re-attach window is about four hours.)
- **`cc-keepalive`** — refreshes a Sprites **task**, which is a hold on the
  current run. While a task is live the Sprite stays up. The hold is
  **deadline-based by default** so a forgotten box can't bill forever.
- **`cc-wake`** — a small status page on `:8080`. Loading it wakes the Sprite,
  shows whether Remote Control is actually up, and gives you buttons to hold the
  box awake. This is the URL you bookmark on your phone.

## Setup

### 1. Install the Sprites CLI and authenticate

```bash
curl -fsSL https://sprites.dev/install.sh | sh
sprite org auth
```

### 2. Create the box and install the kit

```bash
git clone https://github.com/cyphid/claude-code-fiddling
cd claude-code-fiddling
./scripts/local/sprite-cc up claude-box
```

This creates the Sprite (if it doesn't exist), uploads `scripts/sprite/`, runs
`bootstrap.sh`, and registers the three services. It's idempotent — re-run it to
push kit changes.

### 3. Sign in

Remote Control requires a **Pro, Max, Team, or Enterprise** claude.ai login.
API keys are not supported, so this step is interactive and one-time:

```bash
./scripts/local/sprite-cc login
# in the shell:
cd ~/work && claude
# accept the workspace-trust prompt, then: /login
# exit, then:
./scripts/local/sprite-cc restart
```

The workspace-trust prompt matters: Remote Control won't start from an untrusted
directory, and trust is never saved for `$HOME` — hence the dedicated `~/work`.

### 4. Verify

```bash
./scripts/local/sprite-cc status
```

The doctor checks the failure modes that are otherwise silent — missing login,
untrusted workspace, dead services, and the environment variables that disable
Remote Control (`ANTHROPIC_BASE_URL` pointing off `api.anthropic.com`, plus
`DISABLE_TELEMETRY`, `DO_NOT_TRACK`, `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC`
and `DISABLE_GROWTHBOOK`, each of which kills the feature-flag check Remote
Control depends on).

Then open [claude.ai/code](https://claude.ai/code) — the session shows up in the
list with a computer icon and a green dot.

## Daily use

```bash
sprite-cc keepalive 4h      # hold the box awake for a work session
sprite-cc keepalive off     # let it pause again
sprite-cc wake              # wake without opening a shell
sprite-cc logs              # tail the Remote Control log
sprite-cc status            # health check
```

From a phone, bookmark the Sprite's URL (`sprite-cc url`). Loading it wakes the
box and gives you the same hold buttons. The URL stays behind Sprite auth by
default; `sprite url update --auth public` removes that, which also means anyone
with the link can wake — and bill — your box.

**Two ways to run it, pick per session:**

- **Pause-friendly (default).** No hold. The box sleeps between sessions and you
  pay for storage only. Wake it from the bookmark or `sprite-cc wake` before you
  start. Best if you work in bursts.
- **Held awake.** `sprite-cc keepalive 8h` before a long autonomous run, so a mid-turn
  pause can't interrupt Claude. Set the hold to cover the work, not the week.

`keepalive forever` exists but bills continuously; the status page and doctor
both call it out for that reason.

## Cost

Sprites bill compute only while awake — [$0.07/CPU-hour and $0.04375/GB-hour of
memory](https://fly.io/sprites), with idle storage at $0.02/GB-month (plus a hot
NVMe cache tier). Fly's own example puts a 4-hour Claude Code session at roughly
$0.44. A permanently-held 1 CPU / 2 GB box lands near $115/month, which is the
whole reason the hold defaults to a deadline. Subscription plans ($20–$2,000/mo)
set how many Sprites can be active concurrently.

## Configuration

`~/.cc-sprite/config` on the Sprite:

```bash
PROJECT_DIR="$HOME/work"       # where sessions are served from
CC_RC_EXTRA_ARGS=""            # e.g. --spawn worktree --capacity 8
CC_RC_NAME_PREFIX="sprite"     # session-name prefix at claude.ai/code
```

`--spawn worktree` gives each on-demand session its own git worktree, which is
worth turning on once `PROJECT_DIR` is a real repo — otherwise concurrent
sessions edit the same files.

Edit, then `sprite-cc restart`.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| Session missing from claude.ai/code | Sprite paused. `sprite-cc wake`, then check `sprite-cc status`. |
| `claude-rc` restart-looping | Not logged in. `sprite-cc login`. The service backs off 30 s between attempts. |
| Remote Control "not available" | One of the disabling env vars is set, or the account isn't Pro/Max/Team/Enterprise. Run `sprite-cc status`. |
| New session instead of the old one after a wake | The re-attach window (~4 h) elapsed. Old sessions are still in the list at claude.ai/code. |
| Team/Enterprise account, nothing connects | An Owner must enable the Remote Control toggle in [Claude Code admin settings](https://claude.ai/admin-settings/claude-code). |

## Layout

```
scripts/local/sprite-cc         # wrapper you run on your machine
scripts/sprite/bootstrap.sh     # installs/verifies Claude Code, writes config
scripts/sprite/install-services.sh
scripts/sprite/claude-rc.sh     # service: claude remote-control
scripts/sprite/keepalive.sh     # service: Sprites task heartbeat
scripts/sprite/wake.py          # service: :8080 status/wake page
scripts/sprite/doctor.sh        # health checks
```

## References

- [Fly.io Sprites](https://fly.io/sprites) · [Claude sandbox page](https://fly.io/sprites/claude-sandbox)
- [Sprites quickstart](https://docs.sprites.dev/quickstart/) · [Working with Sprites](https://docs.sprites.dev/working-with-sprites/) · [CLI commands](https://docs.sprites.dev/cli/commands/)
- [Keeping a Sprite Running](https://docs.sprites.dev/keeping-sprites-running/) — Services and Tasks
- [Claude Managed Agents on Sprites](https://docs.sprites.dev/integrations/claude-managed-agents/)
- [Claude Code Remote Control](https://code.claude.com/docs/en/remote-control)
