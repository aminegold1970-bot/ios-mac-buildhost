#!/usr/bin/env python3
"""Normalize the REA OpenCode registration into OpenCode v2 `mcp.servers` format.

`npx rea-agents@latest setup --client opencode` writes a legacy `mcp.rea` entry with
`enabled: true`. OpenCode 2.x uses `mcp.servers.rea` with the encoded local-server shape
(`type`, `command`, `protocol`, optional `disabled`). This script moves/keeps the entry in
the v2 shape while preserving all other config keys.
"""
import json
import os
import sys
from pathlib import Path


def main():
    cfg = Path(os.path.expanduser("~/.config/opencode/opencode.json"))
    if not cfg.is_file():
        print(f"ERROR: {cfg} not found (did rea setup run?)", file=sys.stderr)
        return 1
    try:
        doc = json.loads(cfg.read_text())
    except Exception as e:
        print(f"ERROR: cannot parse {cfg}: {e}", file=sys.stderr)
        return 1
    if not isinstance(doc, dict):
        print(f"ERROR: {cfg} is not a JSON object", file=sys.stderr)
        return 1

    mcp = doc.get("mcp")
    if not isinstance(mcp, dict):
        mcp = {}
        doc["mcp"] = mcp

    rea = None
    old = mcp.pop("rea", None)
    if isinstance(old, dict):
        rea = dict(old)
    servers = mcp.get("servers")
    if not isinstance(servers, dict):
        servers = {}
        mcp["servers"] = servers
    if isinstance(servers.get("rea"), dict):
        merged = dict(rea or {})
        merged.update(servers["rea"])
        rea = merged

    if not rea or not isinstance(rea.get("command"), list) or not rea["command"]:
        print(f"ERROR: REA server entry missing or has no command in {cfg}", file=sys.stderr)
        return 2

    entry = {
        "type": rea.get("type", "local"),
        "command": [str(x) for x in rea["command"]],
        "protocol": rea.get("protocol", "legacy"),
    }
    for key in ("cwd", "environment"):
        if rea.get(key):
            entry[key] = rea[key]
    if rea.get("enabled") is False or rea.get("disabled") is True:
        entry["disabled"] = True
    servers["rea"] = entry
    doc.setdefault("$schema", "https://opencode.ai/config.json")

    tmp = cfg.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(doc, indent=2) + "\n")
    tmp.replace(cfg)
    print("REA registered for OpenCode v2:", " ".join(entry["command"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
