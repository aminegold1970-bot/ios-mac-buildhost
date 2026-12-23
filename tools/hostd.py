#!/usr/bin/env python3
"""Supervisor for the live simulator host: local live.py + cloudflared quick tunnel."""
import base64
import json
import os
import re
import subprocess
import threading
import time
import urllib.request

REPO = os.environ.get("GH_REPO", "")
TOKEN = os.environ.get("GH_TOKEN", "")
URL_RE = re.compile(r"https://[a-z0-9-]+\.trycloudflare\.com")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(ROOT)
LIVE = {"p": None}


def log(msg):
    print(time.strftime("[%Y-%m-%dT%H:%M:%SZ] ", time.gmtime()) + msg, flush=True)


def http_ok(url, timeout=5):
    try:
        with urllib.request.urlopen(url, timeout=timeout) as r:
            return r.status == 200
    except Exception:
        return False


def publish(path, content):
    if not REPO or not TOKEN:
        log("no repo/token; cannot publish " + path)
        return False
    api = "https://api.github.com/repos/%s/contents/%s" % (REPO, path)
    headers = {
        "Authorization": "Bearer " + TOKEN,
        "Accept": "application/vnd.github+json",
        "User-Agent": "livehost",
    }
    body = {
        "message": "live " + content.strip(),
        "content": base64.b64encode((content + "\n").encode()).decode(),
    }
    for _ in range(4):
        try:
            try:
                req = urllib.request.Request(api, headers=headers)
                with urllib.request.urlopen(req, timeout=15) as r:
                    sha = json.loads(r.read().decode()).get("sha")
                if sha:
                    body["sha"] = sha
            except Exception:
                pass
            hh = dict(headers)
            hh["Content-Type"] = "application/json"
            req = urllib.request.Request(api, data=json.dumps(body).encode(), method="PUT", headers=hh)
            with urllib.request.urlopen(req, timeout=15) as r:
                log("published %s -> %s (%s)" % (path, content.strip(), r.status))
                return True
        except Exception as e:
            log("publish retry %s: %r" % (path, e))
            time.sleep(3)
    return False


def live_loop():
    while True:
        log("starting live.py")
        with open("/tmp/live.log", "ab") as lf:
            p = subprocess.Popen(["python3", "tools/live.py"], stdout=lf, stderr=subprocess.STDOUT)
        LIVE["p"] = p
        p.wait()
        LIVE["p"] = None
        log("live.py exited rc=%s" % p.returncode)
        time.sleep(2)


def local_watch():
    bad = 0
    while True:
        time.sleep(8)
        p = LIVE["p"]
        if p is None or p.poll() is not None:
            bad = 0
            continue
        if http_ok("http://127.0.0.1:8090/health", 4):
            bad = 0
        else:
            bad += 1
            log("live.py local health bad %d" % bad)
            if bad >= 4:
                log("killing unresponsive live.py pid=%s" % p.pid)
                try:
                    p.kill()
                except Exception:
                    pass
                bad = 0


def main():
    threading.Thread(target=live_loop, daemon=True).start()
    threading.Thread(target=local_watch, daemon=True).start()
    cf = None
    cf_url = None
    cf_log = None
    cf_start = 0.0
    last_check = 0.0
    pub_bad = 0
    k = 0
    while True:
        now = time.time()
        if cf is None or cf.poll() is not None:
            if cf is not None:
                log("cloudflared exited rc=%s" % cf.poll())
            cf_url = None
            pub_bad = 0
            k += 1
            cf_log = "/tmp/cf_%d.log" % k
            lf = open(cf_log, "wb")
            cf = subprocess.Popen(
                ["/tmp/cloudflared", "tunnel", "--url", "http://127.0.0.1:8090",
                 "--no-autoupdate", "--protocol", "http2"],
                stdout=lf, stderr=subprocess.STDOUT)
            lf.close()
            cf_start = now
            last_check = now + 12
            log("cloudflared started pid=%s log=%s" % (cf.pid, cf_log))
        if cf_url is None:
            txt = ""
            try:
                txt = open(cf_log, errors="replace").read()
            except Exception:
                pass
            m = URL_RE.search(txt)
            if m:
                cf_url = m.group(0)
                log("LIVE_URL=" + cf_url)
                publish("live_url.txt", cf_url)
                last_check = time.time() + 15
            elif cf_start and now - cf_start > 45:
                log("cloudflared gave no URL in 45s; restarting")
                try:
                    cf.terminate()
                except Exception:
                    pass
                try:
                    cf.wait(timeout=5)
                except Exception:
                    try:
                        cf.kill()
                    except Exception:
                        pass
                cf = None
                cf_url = None
                cf_start = 0.0
        elif now >= last_check:
            last_check = now + 15
            if not http_ok("http://127.0.0.1:8090/health", 4):
                pass  # local_watch will recycle live.py
            elif http_ok(cf_url.rstrip("/") + "/health", 8):
                if pub_bad:
                    log("tunnel healthy again")
                pub_bad = 0
            else:
                pub_bad += 1
                log("tunnel health bad %d url=%s" % (pub_bad, cf_url))
                if pub_bad >= 3:
                    log("restarting unhealthy cloudflared")
                    try:
                        cf.terminate()
                    except Exception:
                        pass
                    try:
                        cf.wait(timeout=5)
                    except Exception:
                        try:
                            cf.kill()
                        except Exception:
                            pass
                    cf = None
                    cf_url = None
                    cf_start = 0.0
        time.sleep(1)


if __name__ == "__main__":
    main()
