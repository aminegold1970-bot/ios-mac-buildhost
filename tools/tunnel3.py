#!/usr/bin/env python3
import base64, json, os, re, select, socket, subprocess, time, urllib.request
from datetime import datetime, timezone

LOG = os.path.expanduser("~/.pubssh.log")
URL_FILE = os.path.expanduser("~/.pubssh3-url")
KNOWN_HOSTS = os.path.expanduser("~/.ssh/known_hosts_pubtunnel")
OSC = re.compile(r"\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)")
CSI = re.compile(r"\x1b\[[0-9;?]*[ -/]*[@-~]")
CTRL = re.compile(r"[\x00-\x1f\x7f]")
URL_RE = re.compile(r"tcp://[A-Za-z0-9.-]+:\d+")
REPO = os.environ.get("GH_REPO", "")
TOKEN = os.environ.get("GH_TOKEN", "")
API = "https://api.github.com/repos/%s/contents/tunnel3.txt" % REPO

def log(msg):
    line = "[%s] %s" % (datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), msg)
    try:
        with open(LOG, "a") as f: f.write(line + "\n")
    except Exception: pass
    print(line, flush=True)

def publish(url):
    if not REPO or not TOKEN:
        log("no repo/token; cannot publish")
        return False
    for _ in range(5):
        try:
            sha = None
            try:
                req = urllib.request.Request(API, headers={"Authorization": "Bearer "+TOKEN, "Accept": "application/vnd.github+json", "User-Agent": "ios-mac-buildhost3"})
                with urllib.request.urlopen(req, timeout=20) as r:
                    j = json.loads(r.read().decode())
                    sha = j.get("sha")
            except Exception:
                pass
            body = {"message": "tunnel " + url, "content": base64.b64encode((url + "\n").encode()).decode()}
            if sha: body["sha"] = sha
            req = urllib.request.Request(API, data=json.dumps(body).encode(), method="PUT",
                headers={"Authorization": "Bearer "+TOKEN, "Accept": "application/vnd.github+json", "Content-Type": "application/json", "User-Agent": "ios-mac-buildhost3"})
            with urllib.request.urlopen(req, timeout=20) as r:
                log("published %s (HTTP %s)" % (url, r.status))
                return True
        except Exception as e:
            log("publish failed: %r" % (e,))
            time.sleep(5)
    return False

def main():
    os.makedirs(os.path.dirname(KNOWN_HOSTS), exist_ok=True)
    while True:
        cmd = ["ssh", "-T",
               "-o", "StrictHostKeyChecking=accept-new",
               "-o", "UserKnownHostsFile=" + KNOWN_HOSTS,
               "-o", "ServerAliveInterval=15",
               "-o", "ServerAliveCountMax=3",
               "-o", "ExitOnForwardFailure=yes",
               "-o", "LogLevel=ERROR",
               "-p", "443", "-R0:localhost:2222", "tcp@a.pinggy.io"]
        log("starting tunnel")
        p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0)
        fd = p.stdout.fileno()
        buf = b""
        last_url = None
        try:
            while True:
                ready, _, _ = select.select([fd], [], [], 1.0)
                if ready:
                    chunk = os.read(fd, 4096)
                    if not chunk: break
                    buf += chunk
                    while b"\n" in buf:
                        line, buf = buf.split(b"\n", 1)
                        clean = CTRL.sub(" ", CSI.sub("", OSC.sub("", line.decode("utf-8", "replace"))))
                        if "tcp://" not in clean: continue
                        for url in URL_RE.findall(clean):
                            if url != last_url:
                                last_url = url
                                with open(URL_FILE, "w") as f: f.write(url + "\n")
                                log("tunnel url: " + url)
                                publish(url)
                if p.poll() is not None and not select.select([fd], [], [], 0)[0]:
                    break
        except Exception as e:
            log("tunnel error: %r" % (e,))
        finally:
            try: p.terminate()
            except Exception: pass
        log("tunnel exited rc=%s; retry in 3s" % (p.returncode,))
        time.sleep(3)

if __name__ == "__main__":
    main()
