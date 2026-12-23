#!/usr/bin/env python3
"""Live simulator mirror + remote control HTTP server for the Goddess build host.

Public (read-only / whitelisted):
  GET  /                 live viewer page
  GET  /frame.jpg        latest simulator screenshot (landscape jpeg)
  GET  /status           JSON state
  POST /screen/<name>    launch a whitelisted screen

Token protected (header X-Live-Token):
  POST /exec             body = bash command string -> JSON {rc,out,err}
  POST /upload?path=...  body = file bytes (path must be under /tmp/up/)
  POST /launch           JSON {screen, env:{...}} arbitrary DG_* env
"""
import json
import os
import subprocess
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("LIVE_PORT", "8090"))
TOKEN = os.environ.get("LIVE_TOKEN", "")
BUNDLE = "com.pukey.drunkengoddessreflux"
APP = "/Users/runner/gd/native2/build/simulator/DrunkenGoddess.app"
RAW = "/tmp/live_raw.png"
ROT = "/tmp/live_rot.png"
VIEW = "/tmp/live_view.jpg"

LOCK = threading.Lock()
FRAME = {"jpeg": None}
STATE = {
    "udid": None,
    "booted": False,
    "screen": "home",
    "msg": "starting",
    "seq": 0,
    "frame_time": 0.0,
    "fps": 0.0,
    "size": 0,
    "last_err": "",
    "app_installed": False,
    "started": time.time(),
}

SCREENS = {
    "title": {},
    "intro": {"DG_SCREEN": "intro"},
    "walk": {"DG_SCREEN": "walk", "DG_WALKAUTO": "1"},
    "bar": {"DG_SCREEN": "bar"},
    "glass": {"DG_SCREEN": "glass"},
    "choice": {"DG_SCREEN": "choice", "DG_STEP": "1"},
    "match": {"DG_SCREEN": "match"},
    "tutorial": {"DG_SCREEN": "tutorial"},
    "settings": {"DG_SCREEN": "settings"},
    "cards": {"DG_SCREEN": "match", "DG_MATCHPHASE": "cards"},
    "difficulty": {"DG_SCREEN": "difficulty"},
}

HTML = """<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
<title>Drunken Goddess Reflux — Live</title>
<style>
:root{--pink:#ff4fa3;--bg:#0b0a10;--panel:#17131f;--txt:#f2eff7;--mut:#9c93b3}
*{box-sizing:border-box}
body{margin:0;background:radial-gradient(1200px 600px at 50% -10%,#2a1130 0,var(--bg) 62%);color:var(--txt);font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;min-height:100vh}
header{display:flex;align-items:center;justify-content:space-between;gap:10px;padding:10px 14px}
.brand{font-weight:800;letter-spacing:.4px;font-size:14px;white-space:nowrap}
.brand span{color:var(--pink);font-weight:700}
#st{font-size:12px;color:var(--mut);font-variant-numeric:tabular-nums;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
nav{display:flex;gap:6px;overflow-x:auto;padding:0 12px 9px;scrollbar-width:none}
nav::-webkit-scrollbar{display:none}
button{flex:0 0 auto;background:var(--panel);color:var(--txt);border:1px solid #2e2644;border-radius:999px;padding:7px 13px;font-size:13px;font-weight:600;cursor:pointer}
button:active{background:var(--pink);border-color:var(--pink);color:#12060d}
button.on{background:var(--pink);border-color:var(--pink);color:#12060d}
#stage{display:flex;align-items:center;justify-content:center;padding:0 8px 10px}
#frame{width:100%;max-width:1180px;height:auto;border-radius:12px;background:#000;box-shadow:0 10px 40px rgba(0,0,0,.65);display:block;min-height:120px}
#hint{color:var(--mut);font-size:12px;padding:0 14px 18px;text-align:center;line-height:1.5}
</style></head><body>
<header><div class="brand">DRUNKEN GODDESS REFLUX <span>· live sim</span></div><div id="st">connecting…</div></header>
<nav id="nav"></nav>
<div id="stage"><img id="frame" alt="Live simulator"></div>
<div id="hint">Live mirror of the iOS simulator build (~2 fps). Tap a button to switch screens.</div>
<script>
const names=[["title","Title"],["intro","Intro"],["walk","Walk"],["bar","Bar"],["match","Match"],["settings","Settings"],["cards","Cards"]];
const nav=document.getElementById('nav'), frame=document.getElementById('frame'), st=document.getElementById('st');
let active="";
for(const [id,label] of names){
  const b=document.createElement('button'); b.textContent=label; b.dataset.id=id;
  b.onclick=()=>go(id,b); nav.appendChild(b);
}
async function go(id,btn){
  document.querySelectorAll('nav button').forEach(x=>x.classList.remove('on'));
  if(btn) btn.classList.add('on');
  active=id; st.textContent='launching '+id+'…';
  try{
    const r=await fetch('/screen/'+id,{method:'POST'});
    const j=await r.json();
    if(!j.ok) st.textContent='launch failed: '+(j.error||j.err||'?');
  }catch(e){ st.textContent='launch error'; }
}
function tick(){
  const im=new Image();
  im.onload=()=>{ frame.src=im.src; setTimeout(tick, 40); };
  im.onerror=()=>{ setTimeout(tick, 500); };
  im.src='/frame.jpg?t='+Date.now();
}
tick();
setInterval(async()=>{
  try{
    const j=await (await fetch('/status',{cache:'no-store'})).json();
    if(j.screen && j.screen!==active){
      document.querySelectorAll('nav button').forEach(x=>x.classList.toggle('on', x.dataset.id===j.screen));
      if(!active) active=j.screen;
    }
    if(j.msg && j.msg.startsWith('launch failed')) st.textContent=j.msg;
    else if(j.msg && j.msg.startsWith('boot')) st.textContent=j.msg;
    else st.textContent=(j.screen||'sim')+' · '+(j.fps||0).toFixed(1)+' fps';
    if(!active){
      document.querySelectorAll('nav button').forEach(x=>x.classList.toggle('on', x.dataset.id===j.screen));
    }
  }catch(e){}
}, 1000);
</script></body></html>
"""


def set_state(**kw):
    with LOCK:
        STATE.update(kw)


def find_device():
    out = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "-j"],
        capture_output=True, text=True, timeout=40, check=True,
    ).stdout
    j = json.loads(out)
    cands = []
    for rt, devs in j.get("devices", {}).items():
        if "iOS" not in rt:
            continue
        for d in devs:
            if d.get("isAvailable") and "iPhone" in d.get("name", ""):
                cands.append(d)
    if not cands:
        return None
    cands.sort(key=lambda d: (0 if d.get("name") == "iPhone 17 Pro" else 1, d.get("name", "")))
    return cands[0].get("udid")


def boot_loop():
    while True:
        try:
            udid = find_device()
            if not udid:
                set_state(msg="no iPhone simulator found")
                time.sleep(5)
                continue
            set_state(udid=udid, msg="booting simulator")
            subprocess.run(["xcrun", "simctl", "boot", udid], capture_output=True, timeout=120)
            subprocess.run(["xcrun", "simctl", "bootstatus", udid, "-b"], capture_output=True, timeout=1200)
            set_state(booted=True, msg="simulator ready")
            return
        except Exception as e:
            set_state(last_err="boot: " + str(e)[:180], msg="boot retry")
            time.sleep(4)


def screenshot_loop():
    last_t = 0.0
    while True:
        if not STATE["booted"]:
            time.sleep(0.5)
            continue
        udid = STATE["udid"]
        try:
            subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", RAW],
                           check=True, capture_output=True, timeout=12)
            subprocess.run(["sips", "-r", "270", RAW, "--out", ROT],
                           check=True, capture_output=True, timeout=12)
            subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "60",
                            "--resampleWidth", "1100", ROT, "--out", VIEW],
                           check=True, capture_output=True, timeout=12)
            with open(VIEW, "rb") as f:
                b = f.read()
            now = time.time()
            with LOCK:
                FRAME["jpeg"] = b
                STATE["seq"] += 1
                STATE["frame_time"] = now
                STATE["size"] = len(b)
                dt = now - last_t
                last_t = now
                if dt > 0:
                    inst = min(10.0, 1.0 / dt)
                    STATE["fps"] = round(0.65 * STATE["fps"] + 0.35 * inst, 2) if STATE["fps"] else round(inst, 2)
                STATE["last_err"] = ""
        except Exception as e:
            set_state(last_err="shot: " + str(e)[:180])
            time.sleep(0.25)


def launch(screen, extra_env=None):
    if screen not in SCREENS:
        return {"ok": False, "error": "unknown screen " + str(screen)}
    if not STATE["booted"] or not STATE["udid"]:
        return {"ok": False, "error": "simulator not booted yet: " + str(STATE.get("msg"))}
    udid = STATE["udid"]
    if not os.path.isdir(APP):
        set_state(msg="launch failed: app not installed", last_err="missing " + APP)
        return {"ok": False, "error": "app bundle not installed yet"}
    envs = dict(SCREENS[screen])
    if extra_env:
        for k, v in extra_env.items():
            if isinstance(k, str) and k.startswith("DG_"):
                envs[k] = str(v)
    env = dict(os.environ)
    for k in list(env):
        if k.startswith("SIMCTL_CHILD_DG_"):
            del env[k]
    for k, v in envs.items():
        env["SIMCTL_CHILD_" + k] = v
    try:
        subprocess.run(["xcrun", "simctl", "terminate", udid, BUNDLE],
                       capture_output=True, timeout=25)
    except Exception:
        pass
    try:
        r = subprocess.run(["xcrun", "simctl", "launch", udid, BUNDLE],
                           env=env, capture_output=True, text=True, timeout=40)
    except Exception as e:
        msg = "launch failed: " + str(e)[:140]
        set_state(msg=msg, last_err=msg)
        return {"ok": False, "error": str(e)[:300]}
    ok = r.returncode == 0
    if ok:
        set_state(screen=screen, msg="running " + screen + " " + " ".join(k + "=" + v for k, v in envs.items()), last_err="")
    else:
        set_state(msg="launch failed: " + (r.stderr or r.stdout).strip()[:160],
                  last_err=(r.stderr or r.stdout).strip()[:300])
    return {"ok": ok, "screen": screen, "out": r.stdout.strip()[:300],
            "err": r.stderr.strip()[:300], "env": envs}


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def _send(self, code, body, ctype="application/json", extra=None):
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store, no-cache, must-revalidate, max-age=0")
        self.send_header("Pragma", "no-cache")
        self.send_header("Expires", "0")
        if extra:
            for k, v in extra.items():
                self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD" and body:
            try:
                self.wfile.write(body)
            except BrokenPipeError:
                pass

    def _json(self, code, obj, extra=None):
        self._send(code, json.dumps(obj), "application/json", extra)

    def _authed(self):
        return bool(TOKEN) and self.headers.get("X-Live-Token", "") == TOKEN

    def do_GET(self):
        u = urllib.parse.urlsplit(self.path)
        p = u.path
        if p in ("/", "/index.html"):
            self._send(200, HTML, "text/html; charset=utf-8")
        elif p == "/health":
            self._send(200, "ok\n", "text/plain")
        elif p == "/status":
            with LOCK:
                st = dict(STATE)
            st["now"] = time.time()
            st["age"] = round(st["now"] - (st.get("frame_time") or st["now"]), 2)
            st["installed"] = os.path.isdir(APP)
            self._json(200, st)
        elif p == "/frame.jpg":
            with LOCK:
                b = FRAME["jpeg"]
            if not b:
                self._send(503, "no frame yet\n", "text/plain")
            else:
                self._send(200, b, "image/jpeg")
        else:
            self._json(404, {"error": "not found"})

    def do_HEAD(self):
        self.do_GET()

    def do_POST(self):
        u = urllib.parse.urlsplit(self.path)
        p = u.path
        qs = urllib.parse.parse_qs(u.query)
        if p.startswith("/screen/"):
            name = p.rsplit("/", 1)[-1]
            if name not in SCREENS:
                self._json(404, {"ok": False, "error": "unknown screen"})
                return
            self._json(200, launch(name))
            return
        if not self._authed():
            self._json(401, {"ok": False, "error": "unauthorized"})
            return
        if p == "/launch":
            try:
                n = int(self.headers.get("Content-Length", "0"))
                body = self.rfile.read(n).decode("utf-8") if n > 0 else "{}"
                j = json.loads(body or "{}")
            except Exception as e:
                self._json(400, {"ok": False, "error": "bad json: " + str(e)[:120]})
                return
            self._json(200, launch(j.get("screen", "title"), j.get("env")))
            return
        if p == "/exec":
            n = int(self.headers.get("Content-Length", "0"))
            cmd = self.rfile.read(n).decode("utf-8", "replace") if n > 0 else ""
            if not cmd.strip():
                self._json(400, {"ok": False, "error": "empty command"})
                return
            try:
                tmo = float(qs.get("timeout", ["180"])[0])
            except Exception:
                tmo = 180.0
            tmo = max(1.0, min(tmo, 900.0))
            t0 = time.time()
            try:
                r = subprocess.run(["/bin/bash", "-lc", cmd], capture_output=True, text=True,
                                   timeout=tmo, errors="replace")
                out = r.stdout
                err = r.stderr
                rc = r.returncode
            except subprocess.TimeoutExpired as e:
                out = (e.stdout or "") if isinstance(e.stdout, str) else ""
                err = "TIMEOUT after %ss" % tmo
                rc = 124
            except Exception as e:
                out, err, rc = "", "exec error: " + str(e), 127
            self._json(200, {"ok": rc == 0, "rc": rc, "out": out[-2000000:], "err": err[-2000000:],
                             "secs": round(time.time() - t0, 2)})
            return
        if p == "/upload":
            raw_path = (qs.get("path") or [""])[0]
            dest = os.path.normpath(raw_path)
            if not dest.startswith("/tmp/up/") or ".." in raw_path.split("/"):
                self._json(400, {"ok": False, "error": "path must be under /tmp/up/"})
                return
            try:
                n = int(self.headers.get("Content-Length", "-1"))
            except Exception:
                n = -1
            if n < 0:
                self._json(411, {"ok": False, "error": "Content-Length required"})
                return
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            tmp = dest + ".part"
            got = 0
            try:
                with open(tmp, "wb") as f:
                    while got < n:
                        chunk = self.rfile.read(min(262144, n - got))
                        if not chunk:
                            break
                        f.write(chunk)
                        got += len(chunk)
                os.replace(tmp, dest)
            except Exception as e:
                try:
                    os.unlink(tmp)
                except Exception:
                    pass
                self._json(500, {"ok": False, "error": "write: " + str(e)[:150], "got": got})
                return
            self._json(200 if got == n else 400,
                       {"ok": got == n, "path": dest, "bytes": got, "expected": n})
            return
        self._json(404, {"ok": False, "error": "not found"})


def main():
    print("live server starting on port %d token=%s" % (PORT, "set" if TOKEN else "EMPTY"), flush=True)
    threading.Thread(target=boot_loop, daemon=True).start()
    threading.Thread(target=screenshot_loop, daemon=True).start()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    srv.daemon_threads = True
    print("listening on 127.0.0.1:%d" % PORT, flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
