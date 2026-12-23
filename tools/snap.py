#!/usr/bin/env python3
"""Save /Users/runner/gd/native2 (Sources + Resources + build scripts) as release asset `native2.tgz`
in the `buildcache` release so the next ephemeral build host restores it instead of a slow phone push."""
import json
import os
import subprocess
import sys
import time
import urllib.request

REPO = os.environ.get("GH_REPO", "aminegold1970-bot/ios-mac-buildhost")
_tok = os.environ.get("GH_TOKEN") or ""
if not _tok:
    try:
        _tok = open(os.path.expanduser("~/.gh_token")).read().strip()
    except Exception:
        _tok = ""
TOKEN = _tok
API = "https://api.github.com/repos/" + REPO
HDRS = {"Authorization": "Bearer " + TOKEN, "Accept": "application/vnd.github+json",
        "User-Agent": "native2-snapshot"}


def api(method, url, data=None, headers=None):
    h = dict(HDRS)
    h.update(headers or {})
    req = urllib.request.Request(url, data=data, method=method, headers=h)
    with urllib.request.urlopen(req, timeout=180) as r:
        b = r.read()
        return r.status, (json.loads(b.decode()) if b else None)


def main():
    if not TOKEN:
        print("snap: no token", flush=True)
        return 1
    root = "/Users/runner/gd/native2"
    out = "/tmp/native2_snapshot.tgz"
    if not os.path.isdir(os.path.join(root, "Resources")):
        print("snap: no native2/Resources", flush=True)
        return 1
    items = [n for n in ("Sources", "Resources", "build.sh", "package.sh", "Info.plist")
             if os.path.exists(os.path.join(root, n))]
    t0 = time.time()
    subprocess.check_call(["tar", "czf", out, "-C", root] + items)
    sz = os.path.getsize(out)
    print("snap: tar %d bytes in %.1fs" % (sz, time.time() - t0), flush=True)
    rid = None
    try:
        st, rel = api("GET", API + "/releases/tags/buildcache")
        rid = rel["id"]
    except Exception:
        st, rel = api("POST", API + "/releases",
                      json.dumps({"tag_name": "buildcache", "name": "Build cache native2",
                                  "body": "Auto snapshot of /Users/runner/gd/native2 (Sources + Resources); restored by ssh15.yml",
                                  "prerelease": False}).encode(),
                      {"Content-Type": "application/json"})
        rid = rel["id"]
    st, assets = api("GET", API + "/releases/%d/assets" % rid)
    for a in assets or []:
        if a.get("name") == "native2.tgz":
            try:
                api("DELETE", API + "/releases/assets/%d" % a["id"])
            except Exception as e:
                print("snap: delete old asset err", e, flush=True)
    up = "https://uploads.github.com/repos/%s/releases/%d/assets?name=native2.tgz" % (REPO, rid)
    t0 = time.time()
    r = subprocess.run(["curl", "-fsSL", "-X", "POST", "-H", "Authorization: Bearer " + TOKEN,
                        "-H", "Content-Type: application/gzip", "-H", "Accept: application/vnd.github+json",
                        "--data-binary", "@" + out, up], capture_output=True)
    if r.returncode != 0:
        print("snap: upload failed", r.stderr.decode()[:400], flush=True)
        return 1
    try:
        j = json.loads(r.stdout.decode())
        print("snap: uploaded %s (%s bytes) in %.1fs" % (j.get("name"), j.get("size"), time.time() - t0), flush=True)
    except Exception:
        print("snap: uploaded (%d bytes) in %.1fs" % (sz, time.time() - t0), flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
