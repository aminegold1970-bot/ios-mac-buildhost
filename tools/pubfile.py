#!/usr/bin/env python3
"""Publish a small text file to the buildhost repo using GH_TOKEN/GH_REPO."""
import base64
import json
import os
import sys
import time
import urllib.request


def main():
    if len(sys.argv) < 3:
        print("usage: pubfile.py <repo path> <content>")
        return 2
    path, content = sys.argv[1], sys.argv[2]
    repo = os.environ.get("GH_REPO", "")
    tok = os.environ.get("GH_TOKEN", "")
    if not repo or not tok:
        print("missing GH_REPO/GH_TOKEN")
        return 2
    api = "https://api.github.com/repos/%s/contents/%s" % (repo, path)
    headers = {
        "Authorization": "Bearer " + tok,
        "Accept": "application/vnd.github+json",
        "User-Agent": "livehost",
    }
    body = {
        "message": "live " + content.strip(),
        "content": base64.b64encode((content + "\n").encode()).decode(),
    }
    try:
        req = urllib.request.Request(api, headers=headers)
        with urllib.request.urlopen(req, timeout=20) as r:
            sha = json.loads(r.read().decode()).get("sha")
        if sha:
            body["sha"] = sha
    except Exception:
        pass
    for i in range(5):
        try:
            hh = dict(headers)
            hh["Content-Type"] = "application/json"
            req = urllib.request.Request(api, data=json.dumps(body).encode(), method="PUT", headers=hh)
            with urllib.request.urlopen(req, timeout=20) as r:
                print("published", path, "->", r.status, flush=True)
                return 0
        except Exception as e:
            print("publish retry:", e, flush=True)
            time.sleep(4)
    return 1


if __name__ == "__main__":
    sys.exit(main())
