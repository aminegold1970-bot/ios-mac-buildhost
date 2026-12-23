#!/usr/bin/env python3
"""Live simulator mirror + remote control HTTP server for the Goddess build host.

Public:
  GET  /                 full-screen mobile viewer page
  GET  /frame.jpg        latest live frame (proxied from the in-app control server)
  GET  /status           JSON state
  POST /screen/<name>    launch a whitelisted screen
  POST /touch            relay pointer event to the app control server

Token protected (header X-Live-Token):
  POST /exec             body = bash command string -> JSON {rc,out,err}
  POST /upload?path=...  body = file bytes (path must be under /tmp/up/)
  POST /launch           JSON {screen, env:{...}} arbitrary DG_* env
  POST /boot             boot the simulator
  POST /shutdown         shut down all simulators
"""
import glob
import json
import os
import re
import signal
import subprocess
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("LIVE_PORT", "8090"))
TOKEN = os.environ.get("LIVE_TOKEN", "")
BUNDLE = "com.pukey.drunkengoddessreflux"
APP = "/Users/runner/gd/native2/build/simulator/DrunkenGoddess.app"
RAW = "/tmp/live_raw.png"
ROT = "/tmp/live_rot.png"
VIEW = "/tmp/live_view.jpg"
HLS_DIR = "/tmp/hls"
FFMPEG = "/tmp/ffmpeg"
SEG_SECS = 2.25
HLS_WINDOW = 10
APP_CTRL = "http://127.0.0.1:8091"
SIMCTL_VIDEO = os.environ.get("LIVE_SIMCTL_VIDEO", "") == "1"
SIMCTL_SHOT = os.environ.get("LIVE_SIMCTL_SHOT", "") == "1"

LOCK = threading.Lock()
FRAME = {"jpeg": None}
VIDEO_LOCK = threading.Lock()
VIDEO = {"avail": False, "seq": 0, "time": 0.0, "busy": False}
BOOT_STARTED = [False]
BOOT_LOCK = threading.Lock()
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
    "video": False,
    "video_seq": 0,
    "video_err": "",
    "app_ctrl": False,
    "frame_src": "",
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

HTML = r"""<!doctype html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,minimum-scale=1,user-scalable=no,viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes">
<meta name="mobile-web-app-capable" content="yes">
<meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
<meta name="apple-mobile-web-app-title" content="Goddess Live">
<meta name="theme-color" content="#000000">
<title>Drunken Goddess Reflux — Live</title>
<style>
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:#000;color:#fff;
  font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,sans-serif;
  position:fixed;inset:0;overscroll-behavior:none;touch-action:none;
  -webkit-user-select:none;user-select:none;-webkit-touch-callout:none}
#app{position:fixed;inset:0;background:#000;overflow:hidden}
#screen{position:absolute;left:50%;top:50%;width:min(100vw,calc(100dvh*16/9));height:auto;aspect-ratio:16/9;
  transform:translate(-50%,-50%);transform-origin:center center;background:#000;overflow:hidden}
#view{position:absolute;inset:0;width:100%;height:100%;object-fit:fill;display:block;background:#000;pointer-events:none}
#touch{position:absolute;inset:0;touch-action:none;cursor:crosshair}
.rip{position:absolute;width:46px;height:46px;margin:-23px 0 0 -23px;border-radius:50%;
  border:2px solid rgba(255,79,163,.9);background:rgba(255,79,163,.22);pointer-events:none;
  transition:opacity .16s linear,transform .16s ease-out}
.rip.off{opacity:0;transform:scale(1.35)}
#boot{position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);padding:12px 18px;border-radius:14px;
  background:rgba(12,10,16,.82);border:1px solid #2e2644;font-size:14px;color:#cfc7e0;z-index:3;
  text-align:center;line-height:1.45;max-width:80vw}
#boot b{color:#ff4fa3}
#bar{position:absolute;right:max(10px,env(safe-area-inset-right));top:max(10px,env(safe-area-inset-top));
  display:flex;gap:7px;z-index:20;transition:opacity .35s;opacity:.92}
#bar.dim{opacity:.28}
#bar button,#drawer button{appearance:none;border:1px solid rgba(255,255,255,.18);background:rgba(16,13,23,.72);
  color:#fff;border-radius:999px;min-width:42px;height:42px;padding:0 12px;font-size:17px;font-weight:700;
  backdrop-filter:blur(10px);-webkit-backdrop-filter:blur(10px);cursor:pointer}
#bar button:active,#drawer button:active{background:#ff4fa3;border-color:#ff4fa3;color:#160812}
#drawer{position:absolute;left:max(10px,env(safe-area-inset-left));top:max(10px,env(safe-area-inset-top));
  z-index:25;display:none;flex-direction:column;gap:8px;padding:10px;border-radius:16px;
  background:rgba(12,10,17,.86);border:1px solid rgba(255,255,255,.14);
  backdrop-filter:blur(14px);-webkit-backdrop-filter:blur(14px);max-height:calc(100dvh - 24px);overflow:auto}
#drawer.open{display:flex}
#drawer .row{display:flex;gap:7px;flex-wrap:wrap;max-width:78vw}
#drawer button{height:38px;font-size:13px;padding:0 13px}
#drawer button.on{background:#ff4fa3;border-color:#ff4fa3;color:#160812}
#drawer .ttl{font-size:11px;letter-spacing:.12em;text-transform:uppercase;color:#9c93b3;padding:2px 4px 0}
#toast{position:absolute;left:50%;bottom:max(18px,env(safe-area-inset-bottom));transform:translateX(-50%) translateY(12px);
  background:rgba(12,10,17,.88);border:1px solid rgba(255,255,255,.16);padding:9px 15px;border-radius:999px;
  font-size:13px;opacity:0;pointer-events:none;transition:opacity .2s,transform .2s;z-index:30;white-space:nowrap}
#toast.on{opacity:1;transform:translateX(-50%) translateY(0)}
#dot{width:9px;height:9px;border-radius:50%;background:#5ad46f;box-shadow:0 0 10px #5ad46f;align-self:center;margin:0 3px}
#dot.bad{background:#ff5252;box-shadow:0 0 10px #ff5252}
body.rot #screen{width:100dvh;height:100vw;aspect-ratio:auto;transform:translate(-50%,-50%) rotate(90deg)}
body.rot #screen #view{object-fit:fill}
body.pseudo #bar,body.pseudo #drawer{top:max(10px,env(safe-area-inset-top))}
body.clean #bar{opacity:0;pointer-events:none}
</style></head><body>
<div id="app">
  <div id="screen">
    <img id="view" alt="Live game">
    <div id="touch"></div>
  </div>
  <div id="boot"><b>Drunken Goddess Reflux</b><br>connecting to live simulator…</div>
  <div id="bar">
    <span id="dot" title="live"></span>
    <button id="btnMenu" title="Screens">☰</button>
    <button id="btnRot" title="Rotate">⟳</button>
    <button id="btnFs" title="Fullscreen">⛶</button>
  </div>
  <div id="drawer">
    <div class="ttl">Screens</div>
    <div class="row" id="screens"></div>
  </div>
  <div id="toast"></div>
</div>
<script>
(function(){
'use strict';
const view=document.getElementById('view'), screenEl=document.getElementById('screen'),
      touch=document.getElementById('touch'), boot=document.getElementById('boot'),
      bar=document.getElementById('bar'), drawer=document.getElementById('drawer'),
      screensEl=document.getElementById('screens'), toastEl=document.getElementById('toast'),
      dot=document.getElementById('dot');
const names=[['title','Title'],['intro','Intro'],['walk','Walk'],['bar','Bar'],['match','Match'],['settings','Settings'],['cards','Cards'],['difficulty','Difficulty']];
let toastTimer=0, dimTimer=0;
function toast(s){ toastEl.textContent=s; toastEl.classList.add('on'); clearTimeout(toastTimer); toastTimer=setTimeout(()=>toastEl.classList.remove('on'),1800); }
function wakeBar(){ bar.classList.remove('dim'); clearTimeout(dimTimer); if(!drawer.classList.contains('open')) dimTimer=setTimeout(()=>bar.classList.add('dim'),3500); }
for(const [id,label] of names){
  const b=document.createElement('button'); b.textContent=label; b.dataset.id=id;
  b.addEventListener('click',()=>launch(id,b)); screensEl.appendChild(b);
}
async function launch(id,btn){
  screensEl.querySelectorAll('button').forEach(x=>x.classList.toggle('on',x===btn));
  toast('Launching '+id+'…');
  try{
    const r=await fetch('/screen/'+id,{method:'POST',cache:'no-store'});
    const j=await r.json();
    if(!j.ok) toast('Launch failed: '+(j.error||'?'));
  }catch(e){ toast('Network error'); }
  setTimeout(()=>drawer.classList.remove('open'), 180);
}
document.getElementById('btnMenu').addEventListener('click',(e)=>{ e.stopPropagation(); drawer.classList.toggle('open'); wakeBar(); });
function toggleRot(){
  document.body.classList.toggle('rot');
  const on=document.body.classList.contains('rot');
  toast(on?'Rotated 90° — turn phone sideways to play':'Normal fit');
  wakeBar();
}
document.getElementById('btnRot').addEventListener('click',(e)=>{ e.stopPropagation(); toggleRot(); });
function beFullscreen(){
  const el=document.documentElement;
  const fs=el.requestFullscreen||el.webkitRequestFullscreen;
  if(document.fullscreenElement||document.webkitFullscreenElement){
    (document.exitFullscreen||document.webkitExitFullscreen||function(){}).call(document);
    return;
  }
  if(fs){ try{ fs.call(el,{navigationUI:'hide'}); }catch(_){} }
  else { toast('Tip: Share → Add to Home Screen for full-screen'); }
  window.scrollTo(0,1);
  wakeBar();
}
document.getElementById('btnFs').addEventListener('click',(e)=>{ e.stopPropagation(); beFullscreen(); });
[bar,drawer].forEach(el=>el.addEventListener('pointerdown',(e)=>e.stopPropagation()));
document.addEventListener('click',(e)=>{ if(!drawer.contains(e.target) && e.target.id!=='btnMenu') drawer.classList.remove('open'); });
wakeBar();

/* ---- live frames ---- */
let frameFail=0, lastFrame=0, loading=false;
function tick(){
  if(loading) return;
  loading=true;
  const im=new Image();
  im.onload=()=>{
    view.src=im.src; loading=false; frameFail=0; lastFrame=Date.now();
    boot.style.display='none'; dot.classList.remove('bad');
    setTimeout(tick, 12);
  };
  im.onerror=()=>{
    loading=false; frameFail++; dot.classList.add('bad');
    if(frameFail>=3){ boot.style.display='block'; boot.innerHTML='<b>Drunken Goddess Reflux</b><br>'+(frameFail>12?'simulator offline — waiting for host…':'waiting for live frames…'); }
    setTimeout(tick, Math.min(1200, 250+frameFail*100));
  };
  im.src='/frame.jpg?t='+Date.now()+'-'+Math.random().toString(36).slice(2,7);
}
tick();

async function pollStatus(){
  try{
    const j=await (await fetch('/status',{cache:'no-store'})).json();
    if(j.app_ctrl) dot.classList.remove('bad');
    if(j.screen) screensEl.querySelectorAll('button').forEach(x=>x.classList.toggle('on',x.dataset.id===j.screen));
    if(j.msg && j.msg.startsWith('launch failed')) toast(j.msg.slice(0,80));
  }catch(e){}
  setTimeout(pollStatus, 2500);
}
pollStatus();

/* ---- touch forwarding ---- */
let nextId=1, seq=0;
const active=new Map();      // pointerId -> {id, rip}
const queue=[];              // outbound events, coalescing moves per touch id
let inFlight=false, moveTimer=0;
function pump(){
  if(inFlight || !queue.length) return;
  const ev=queue.shift();
  inFlight=true;
  fetch('/touch',{method:'POST',headers:{'Content-Type':'application/json'},cache:'no-store',
    body:JSON.stringify(ev),keepalive:true})
    .then(r=>r.json()).catch(()=>{}).then(()=>{ inFlight=false; pump(); });
}
function enqueue(ev,coalesce){
  if(coalesce){
    for(let i=queue.length-1;i>=0;i--){
      if(queue[i].id===ev.id && queue[i].phase==='moved'){ queue[i]=ev; return; }
      if(queue[i].phase==='began'||queue[i].phase==='ended'||queue[i].phase==='cancelled') break;
    }
  }
  queue.push(ev); pump();
}
function flushMoves(){
  moveTimer=0;
  for(const [pid,st] of active){
    if(st.dirty){ st.dirty=false; enqueue({phase:'moved',id:st.id,x:+st.x.toFixed(4),y:+st.y.toFixed(4)},true); }
  }
}
function mapPoint(e){
  const r=screenEl.getBoundingClientRect();
  const cx=r.left+r.width/2, cy=r.top+r.height/2;
  const ux=(e.clientX-cx)/Math.max(1,r.width), uy=(e.clientY-cy)/Math.max(1,r.height);
  let nx, ny;
  if(document.body.classList.contains('rot')){
    // rotate(90deg) clockwise: visual centered (ux,uy) came from local centered (vdx=uy, vdy=-ux)
    nx=0.5+uy; ny=0.5-ux;
  } else { nx=0.5+ux; ny=0.5+uy; }
  return {x:Math.max(0,Math.min(1,nx)), y:Math.max(0,Math.min(1,ny))};
}
function ripple(st,p){
  const el=document.createElement('div'); el.className='rip';
  el.style.left=(p.x*100)+'%'; el.style.top=(p.y*100)+'%';
  screenEl.appendChild(el); st.rip=el;
  setTimeout(()=>el.classList.add('off'), 220); setTimeout(()=>el.remove(), 420);
}
touch.addEventListener('pointerdown',(e)=>{
  e.preventDefault(); wakeBar();
  try{ touch.setPointerCapture(e.pointerId); }catch(_){}
  const p=mapPoint(e), id=nextId++;
  const st={id,x:p.x,y:p.y,dirty:false}; active.set(e.pointerId,st); ripple(st,p);
  enqueue({phase:'began',id,x:+p.x.toFixed(4),y:+p.y.toFixed(4)},false);
});
touch.addEventListener('pointermove',(e)=>{
  const st=active.get(e.pointerId); if(!st) return;
  e.preventDefault();
  const p=mapPoint(e); st.x=p.x; st.y=p.y; st.dirty=true;
  if(st.rip){ st.rip.style.left=(p.x*100)+'%'; st.rip.style.top=(p.y*100)+'%'; }
  if(!moveTimer) moveTimer=setTimeout(flushMoves, 28);
});
function finish(e,cancel){
  const st=active.get(e.pointerId); if(!st) return;
  e.preventDefault();
  const p=mapPoint(e);
  active.delete(e.pointerId);
  if(st.rip) st.rip.classList.add('off');
  enqueue({phase:cancel?'cancelled':'ended',id:st.id,x:+p.x.toFixed(4),y:+p.y.toFixed(4)},false);
}
touch.addEventListener('pointerup',(e)=>finish(e,false));
touch.addEventListener('pointercancel',(e)=>finish(e,true));
touch.addEventListener('contextmenu',(e)=>e.preventDefault());
document.addEventListener('gesturestart',(e)=>e.preventDefault());
document.addEventListener('dblclick',(e)=>e.preventDefault());
window.addEventListener('resize',()=>{ try{ window.scrollTo(0,1); }catch(_){ } });
setTimeout(()=>{ try{ window.scrollTo(0,1); }catch(_){ } }, 300);
})();
</script></body></html>
"""


def set_state(**kw):
    with LOCK:
        STATE.update(kw)


def app_get(path, timeout=2.0):
    try:
        with urllib.request.urlopen(APP_CTRL + path, timeout=timeout) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        try:
            return e.code, e.read()
        except Exception:
            return e.code, b""
    except Exception:
        return 0, b""


def app_post_json(path, obj, timeout=2.5):
    data = json.dumps(obj, separators=(",", ":")).encode()
    req = urllib.request.Request(APP_CTRL + path, data=data, method="POST",
                                 headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            return r.status, r.read()
    except urllib.error.HTTPError as e:
        try:
            return e.code, e.read()
        except Exception:
            return e.code, b""
    except Exception:
        return 0, b""


def find_device():
    out = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "-j"],
        capture_output=True, text=True, timeout=40, check=True,
    ).stdout
    j = json.loads(out)
    cands = []
    # Prefer the proven-fast iOS 26.2 runtime over newer runtimes on this image.
    for rt, devs in j.get("devices", {}).items():
        if "iOS" not in rt:
            continue
        rank = 0 if "iOS-26-2" in rt else (1 if "iOS" in rt else 2)
        for d in devs:
            if d.get("isAvailable") and "iPhone" in d.get("name", ""):
                cands.append((rank, d))
    if not cands:
        return None
    cands.sort(key=lambda rd: (rd[0], 0 if rd[1].get("name") == "iPhone 17 Pro" else 1, rd[1].get("name", "")))
    return cands[0][1].get("udid")


def ensure_boot():
    with BOOT_LOCK:
        if BOOT_STARTED[0]:
            return
        BOOT_STARTED[0] = True
    threading.Thread(target=boot_loop, daemon=True).start()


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
        if not STATE["booted"] or not app_ready():
            time.sleep(0.5)
            continue
        with VIDEO_LOCK:
            busy = VIDEO["busy"]
            fresh = (time.time() - VIDEO["time"]) < 10.0
        if busy or fresh:
            time.sleep(0.4)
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


def _simctl_bin():
    try:
        r = subprocess.run(["xcrun", "-f", "simctl"], capture_output=True, text=True, timeout=15)
        p = r.stdout.strip()
        if p and os.path.exists(p):
            return p
    except Exception:
        pass
    for p in ("/Applications/Xcode_26.6.app/Contents/Developer/usr/bin/simctl",
              "/Library/Developer/PrivateFrameworks/CoreSimulator.framework/Versions/A/Resources/bin/simctl"):
        if os.path.exists(p):
            return p
    return "xcrun"


SIMCTL = _simctl_bin()
APP_BIN = APP + "/DrunkenGoddess"


def app_ready():
    return os.path.exists(APP_BIN)


def _stop_stale_recorders():
    try:
        r = subprocess.run(["pgrep", "-f", "simctl io .* recordVideo"],
                           capture_output=True, text=True, timeout=5)
        for line in r.stdout.split():
            try:
                os.kill(int(line), signal.SIGINT)
            except Exception:
                pass
    except Exception:
        pass


def video_loop():
    """Optional simctl->HLS path (disabled unless LIVE_SIMCTL_VIDEO=1)."""
    if not SIMCTL_VIDEO:
        return
    if not os.access(FFMPEG, os.X_OK):
        set_state(video_err="ffmpeg missing")
        return
    os.makedirs(HLS_DIR, exist_ok=True)
    for f in list(os.listdir(HLS_DIR)):
        try:
            os.unlink(os.path.join(HLS_DIR, f))
        except Exception:
            pass
    _stop_stale_recorders()
    seq = 0
    segs = []
    fails = 0
    while True:
        if not STATE["booted"] or not STATE["udid"] or not app_ready():
            time.sleep(1)
            continue
        udid = STATE["udid"]
        raw = os.path.join(HLS_DIR, "raw_%d.mp4" % seq)
        seg = os.path.join(HLS_DIR, "seg_%d.ts" % seq)
        p = None
        try:
            for f in glob.glob(raw + "*"):
                try:
                    os.unlink(f)
                except Exception:
                    pass
            with VIDEO_LOCK:
                VIDEO["busy"] = True
            p = subprocess.Popen(
                [SIMCTL, "io", udid, "recordVideo", "--codec=h264", "--force", raw],
                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
            started = time.time()
            size_ok = False
            while time.time() - started < 20:
                if p.poll() is not None:
                    break
                fs = glob.glob(raw + ".sb-*")
                if os.path.exists(raw):
                    fs.append(raw)
                if fs:
                    try:
                        if os.path.getsize(fs[0]) >= 8192:
                            size_ok = True
                            break
                    except Exception:
                        pass
                time.sleep(0.15)
            if p.poll() is None:
                time.sleep(SEG_SECS)
                p.send_signal(signal.SIGINT)
                try:
                    rc = p.wait(timeout=20)
                except subprocess.TimeoutExpired:
                    p.send_signal(signal.SIGINT)
                    try:
                        rc = p.wait(timeout=8)
                    except subprocess.TimeoutExpired:
                        p.kill()
                        rc = p.wait(timeout=5)
            else:
                rc = p.returncode
            with VIDEO_LOCK:
                VIDEO["busy"] = False
            err = ""
            try:
                err = (p.stderr.read() or "").strip()[-260:]
            except Exception:
                pass
            if not os.path.exists(raw) or os.path.getsize(raw) < 4096:
                for f in glob.glob(raw + ".sb-*"):
                    try:
                        os.unlink(f)
                    except Exception:
                        pass
                fails += 1
                set_state(video_err=("rec rc=%s ok=%s %s" % (rc, size_ok, err))[:180])
                if "Resource busy" in err:
                    _stop_stale_recorders()
                    time.sleep(3)
                else:
                    time.sleep(min(5, 1 + fails))
                continue
            r = subprocess.run(
                [FFMPEG, "-y", "-hide_banner", "-loglevel", "error", "-i", raw,
                 "-an", "-c:v", "copy", "-f", "mpegts", seg],
                capture_output=True, text=True, timeout=40)
            if r.returncode != 0 or not os.path.exists(seg):
                fails += 1
                set_state(video_err=("ffmpeg: " + (r.stderr or ""))[-180:])
                time.sleep(1)
                continue
            fails = 0
            seq += 1
            segs.append(seq - 1)
            while len(segs) > HLS_WINDOW:
                old = segs.pop(0)
                try:
                    os.unlink(os.path.join(HLS_DIR, "seg_%d.ts" % old))
                except Exception:
                    pass
            lines = ["#EXTM3U", "#EXT-X-VERSION:3",
                     "#EXT-X-TARGETDURATION:%d" % (int(SEG_SECS) + 2),
                     "#EXT-X-MEDIA-SEQUENCE:%d" % segs[0],
                     "#EXT-X-DISCONTINUITY-SEQUENCE:%d" % segs[0]]
            for i, s in enumerate(segs):
                if i > 0:
                    lines.append("#EXT-X-DISCONTINUITY")
                lines.append("#EXTINF:%.2f," % SEG_SECS)
                lines.append("seg_%d.ts" % s)
            tmp = os.path.join(HLS_DIR, "live.m3u8.tmp")
            with open(tmp, "w") as f:
                f.write("\n".join(lines) + "\n")
            os.replace(tmp, os.path.join(HLS_DIR, "live.m3u8"))
            with VIDEO_LOCK:
                VIDEO["avail"] = True
                VIDEO["seq"] = seq
                VIDEO["time"] = time.time()
            set_state(video=True, video_seq=seq, video_err="")
            try:
                os.unlink(raw)
            except Exception:
                pass
        except Exception as e:
            set_state(video_err="video: " + str(e)[:180])
            with VIDEO_LOCK:
                VIDEO["busy"] = False
            try:
                if p is not None and p.poll() is None:
                    p.kill()
            except Exception:
                pass
            time.sleep(1)


def ensure_installed(udid):
    if STATE.get("app_installed"):
        return True
    if not os.path.isdir(APP):
        return False
    r = subprocess.run(["xcrun", "simctl", "get_app_container", udid, BUNDLE],
                       capture_output=True, text=True, timeout=30)
    if r.returncode != 0:
        subprocess.run(["xcrun", "simctl", "install", udid, APP],
                       capture_output=True, timeout=180)
    set_state(app_installed=True)
    return True


def launch(screen, extra_env=None):
    if screen not in SCREENS:
        return {"ok": False, "error": "unknown screen " + str(screen)}
    if not STATE["booted"] or not STATE["udid"]:
        ensure_boot()
        return {"ok": False, "error": "simulator not booted yet: " + str(STATE.get("msg"))}
    udid = STATE["udid"]
    try:
        ensure_installed(udid)
    except Exception as e:
        set_state(msg="install failed: " + str(e)[:120], last_err=str(e)[:200])
        return {"ok": False, "error": "install failed: " + str(e)[:200]}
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
            code, body = app_get("/health", 0.8)
            set_state(app_ctrl=(code == 200))
            with LOCK:
                st = dict(STATE)
            st["now"] = time.time()
            st["age"] = round(st["now"] - (st.get("frame_time") or st["now"]), 2)
            st["installed"] = os.path.isdir(APP)
            self._json(200, st)
        elif p == "/frame.jpg":
            t0 = time.time()
            code, body = app_get("/frame.jpg", 2.0)
            if code == 200 and body:
                with LOCK:
                    FRAME["jpeg"] = body
                    STATE["seq"] += 1
                    STATE["frame_time"] = time.time()
                    STATE["size"] = len(body)
                    STATE["frame_src"] = "app"
                    STATE["app_ctrl"] = True
                    dt = max(0.001, time.time() - t0)
                    inst = min(60.0, 1.0 / dt)
                    STATE["fps"] = round(0.75 * STATE["fps"] + 0.25 * inst, 2) if STATE["fps"] else round(inst, 2)
                self._send(200, body, "image/jpeg")
                return
            set_state(app_ctrl=False, frame_src="fallback")
            with LOCK:
                b = FRAME["jpeg"]
            if not b:
                self._send(503, "no frame yet\n", "text/plain")
            else:
                self._send(200, b, "image/jpeg")
        elif p == "/live.m3u8":
            try:
                with open(os.path.join(HLS_DIR, "live.m3u8"), "rb") as f:
                    b = f.read()
            except Exception:
                self._send(503, "no video yet\n", "text/plain")
                return
            self._send(200, b, "application/vnd.apple.mpegurl")
        elif p.startswith("/hls/") and p.endswith(".ts"):
            m = re.fullmatch(r"seg_(\d+)\.ts", p.rsplit("/", 1)[-1])
            if not m:
                self._json(404, {"error": "not found"})
                return
            try:
                with open(os.path.join(HLS_DIR, m.group(0)), "rb") as f:
                    b = f.read()
            except Exception:
                self._send(404, "gone\n", "text/plain")
                return
            self._send(200, b, "video/mp2t")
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
        if p == "/touch":
            try:
                n = int(self.headers.get("Content-Length", "0"))
            except Exception:
                n = 0
            if n < 0 or n > 4096:
                self._json(400, {"ok": False, "error": "bad size"})
                return
            body = self.rfile.read(n) if n > 0 else b"{}"
            try:
                j = json.loads(body.decode("utf-8"))
                if not isinstance(j, dict):
                    raise ValueError("not object")
            except Exception:
                self._json(400, {"ok": False, "error": "bad json"})
                return
            code, resp = app_post_json("/touch", j, 1.5)
            if code == 200 and resp:
                self._send(200, resp, "application/json")
            else:
                self._json(502, {"ok": False, "error": "control server unavailable"})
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
        if p == "/boot":
            with BOOT_LOCK:
                BOOT_STARTED[0] = False
            set_state(booted=False, msg="booting simulator")
            ensure_boot()
            self._json(200, {"ok": True, "started": True})
            return
        if p == "/shutdown":
            with BOOT_LOCK:
                BOOT_STARTED[0] = True
            set_state(booted=False, msg="simulator shut down")
            r = subprocess.run(["xcrun", "simctl", "shutdown", "all"],
                               capture_output=True, text=True, timeout=60)
            self._json(200, {"ok": r.returncode == 0, "err": (r.stderr or "")[:200]})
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
    print("live server starting on port %d token=%s app_ctrl=%s simctl_video=%s simctl_shot=%s" %
          (PORT, "set" if TOKEN else "EMPTY", APP_CTRL, SIMCTL_VIDEO, SIMCTL_SHOT), flush=True)
    if SIMCTL_SHOT:
        threading.Thread(target=screenshot_loop, daemon=True).start()
    if SIMCTL_VIDEO:
        threading.Thread(target=video_loop, daemon=True).start()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), Handler)
    srv.daemon_threads = True
    print("listening on 127.0.0.1:%d" % PORT, flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
