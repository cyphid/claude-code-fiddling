#!/usr/bin/env python3
"""Tiny status page on :8080 — the thing you bookmark on your phone.

Loading it wakes the Sprite (any inbound HTTP request does), and it shows
whether the Remote Control server is actually up, plus a button to hold the
box awake for a few hours before you kick off a long task.
"""
import html
import json
import os
import socket
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KIT = os.environ.get("KIT", os.path.expanduser("~/.cc-sprite"))
STATE = os.path.join(KIT, "state", "keepalive")
RC_LOG = "/.sprite/logs/services/claude-rc.log"
SOCK = "/.sprite/api.sock"
PORT = int(os.environ.get("PORT", "8080"))

DURATIONS = {"h": 3600, "m": 60, "d": 86400}


def parse_duration(text):
    text = (text or "").strip().lower()
    if not text:
        return None
    unit = text[-1]
    if unit in DURATIONS:
        try:
            return int(float(text[:-1]) * DURATIONS[unit])
        except ValueError:
            return None
    try:
        return int(text) * 3600
    except ValueError:
        return None


def sh(*cmd):
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=10)
        return (out.stdout + out.stderr).strip()
    except Exception as exc:  # noqa: BLE001 - status page must never 500
        return f"({exc})"


def tasks():
    """GET /v1/tasks over the Sprite management socket."""
    try:
        conn = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        conn.settimeout(5)
        conn.connect(SOCK)
        conn.sendall(b"GET /v1/tasks HTTP/1.1\r\nHost: sprite\r\nConnection: close\r\n\r\n")
        buf = b""
        while chunk := conn.recv(65536):
            buf += chunk
        conn.close()
        body = buf.split(b"\r\n\r\n", 1)[1]
        if b"\r\n" in body and body[:1] not in (b"{", b"["):  # chunked
            body = b"".join(body.split(b"\r\n")[1::2])
        return json.loads(body or b"{}")
    except Exception as exc:  # noqa: BLE001
        return {"error": str(exc)}


def hold_status():
    try:
        val = open(STATE).read().strip()
    except OSError:
        return "off", "Sprite may pause when idle"
    if val == "forever":
        return "forever", "held awake indefinitely — this bills continuously"
    try:
        left = int(val) - int(time.time())
    except ValueError:
        return "off", "unreadable state file"
    if left <= 0:
        return "off", "hold expired"
    return "until", f"held awake for another {left // 3600}h {left % 3600 // 60}m"


PAGE = """<!doctype html><meta charset=utf-8>
<meta name=viewport content="width=device-width,initial-scale=1">
<title>{host} — cc-sprite</title>
<style>
 :root{{color-scheme:light dark;--fg:#111;--bg:#fff;--mut:#666;--line:#ddd;--ok:#0a7d33;--bad:#b3261e}}
 @media(prefers-color-scheme:dark){{:root{{--fg:#e9e9e9;--bg:#151515;--mut:#9a9a9a;--line:#333;--ok:#5ed17f;--bad:#ff8a80}}}}
 body{{font:16px/1.5 ui-sans-serif,system-ui,sans-serif;color:var(--fg);background:var(--bg);margin:0;padding:24px;max-width:44rem}}
 h1{{font-size:1.2rem;margin:0 0 .25rem}} .mut{{color:var(--mut)}}
 .row{{display:flex;gap:.5rem;align-items:baseline;padding:.5rem 0;border-bottom:1px solid var(--line)}}
 .k{{width:9rem;color:var(--mut);flex:none}} .ok{{color:var(--ok)}} .bad{{color:var(--bad)}}
 button{{font:inherit;padding:.5rem .9rem;margin:.25rem .25rem 0 0;border:1px solid var(--line);border-radius:8px;background:transparent;color:inherit}}
 pre{{overflow-x:auto;background:#8881;padding:.75rem;border-radius:8px;font-size:13px}}
 a{{color:inherit}}
</style>
<h1>{host} <span class=mut>is awake</span></h1>
<p class=mut>Woken by this page load at {now}.</p>
<div class=row><span class=k>remote control</span><span class="{rc_cls}">{rc}</span></div>
<div class=row><span class=k>keepalive</span><span>{hold}</span></div>
<div class=row><span class=k>sprite tasks</span><span class=mut>{tasklist}</span></div>
<p>
 <button onclick=hold('4h')>hold 4h</button>
 <button onclick=hold('12h')>hold 12h</button>
 <button onclick=hold('off')>release</button>
</p>
<p><a href="https://claude.ai/code">open claude.ai/code &rarr;</a></p>
<details><summary class=mut>remote control log</summary><pre>{log}</pre></details>
<script>
async function hold(v){{
  await fetch('/keepalive',{{method:'POST',headers:{{'content-type':'application/json'}},body:JSON.stringify({{hold:v}})}});
  location.reload();
}}
</script>
"""


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *_):  # quiet
        pass

    def _send(self, code, body, ctype="text/html; charset=utf-8"):
        raw = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self):
        if self.path.startswith("/healthz"):
            return self._send(200, "ok\n", "text/plain; charset=utf-8")

        svc = sh("sprite-env", "services", "get", "claude-rc")
        running = "running" in svc.lower()
        try:
            log = "".join(open(RC_LOG).readlines()[-25:])
        except OSError:
            log = "(no log yet)"
        _, hold_text = hold_status()
        tl = tasks()
        names = ", ".join(t.get("name", "?") for t in tl.get("tasks", [])) if isinstance(tl, dict) else ""

        self._send(200, PAGE.format(
            host=html.escape(socket.gethostname()),
            now=time.strftime("%Y-%m-%d %H:%M:%S %Z"),
            rc="up" if running else "not running",
            rc_cls="ok" if running else "bad",
            hold=html.escape(hold_text),
            tasklist=html.escape(names or "none"),
            log=html.escape(log),
        ))

    def do_POST(self):
        if not self.path.startswith("/keepalive"):
            return self._send(404, "not found\n", "text/plain; charset=utf-8")
        n = int(self.headers.get("Content-Length") or 0)
        try:
            want = json.loads(self.rfile.read(n) or b"{}").get("hold", "off")
        except ValueError:
            want = "off"

        os.makedirs(os.path.dirname(STATE), exist_ok=True)
        if want in ("off", "", None):
            try:
                os.remove(STATE)
            except OSError:
                pass
        elif want == "forever":
            open(STATE, "w").write("forever\n")
        else:
            secs = parse_duration(want)
            if not secs:
                return self._send(400, '{"error":"bad duration"}', "application/json")
            open(STATE, "w").write(f"{int(time.time()) + secs}\n")
        self._send(200, json.dumps({"hold": hold_status()[1]}), "application/json")


if __name__ == "__main__":
    ThreadingHTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
