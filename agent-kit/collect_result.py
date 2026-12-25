#!/usr/bin/env python3
"""Collect a finished agent workspace into a small uploadable result directory.

Only report/log/status/changed sources/screenshots are copied; game Resources and build
outputs (including any IPA) stay out of the artifact.
"""
import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

COPY_NAMES = [
    "agent.log", "agent.status", "REQUEST.md", "TASK.md", "AGENTS.md", "SESSION_CONTEXT.md",
]
EXTRA_SUFFIXES = (".md", ".txt", ".patch", ".diff")
MAX_LOG_BYTES = 20 * 1024 * 1024
MAX_SHOTS = 40
MAX_SHOT_BYTES = 5 * 1024 * 1024


def copy_small(src: Path, dst: Path, limit=None):
    if not src.is_file():
        return
    size = src.stat().st_size
    if limit is not None and size > limit:
        # Keep head + tail for very large logs.
        half = limit // 2
        with open(src, "rb") as f:
            head = f.read(half)
            f.seek(max(0, size - half))
            tail = f.read(half)
        dst.write_bytes(head + b"\n[... truncated by collect_result.py ...]\n" + tail)
        print(f"truncated {src.name}: {size} bytes -> {limit} bytes")
    else:
        shutil.copy2(src, dst)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workspace", default="")
    ap.add_argument("--report", default="")
    ap.add_argument("--out", required=True)
    ap.add_argument("--title", default="Agent run")
    ap.add_argument("--message", default="")
    ap.add_argument("--kit-native", default="")
    args = ap.parse_args()

    out = Path(args.out)
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    work = Path(args.workspace) if args.workspace else None

    status = "MISSING"
    report_text = ""
    log_tail = []
    if work and work.is_dir():
        for name in [args.report] + COPY_NAMES:
            if name:
                copy_small(work / name, out / name, MAX_LOG_BYTES if name == "agent.log" else None)
        for p in work.iterdir():
            if p.is_file() and p.suffix.lower() in (".md", ".txt", ".patch", ".diff"):
                if not (out / p.name).exists():
                    copy_small(p, out / p.name)
        if (work / "Sources").is_dir():
            shutil.copytree(work / "Sources", out / "Sources")
        if (work / "downloads").is_dir():
            shutil.copytree(work / "downloads", out / "downloads")
        kit_native = Path(args.kit_native)
        if args.kit_native and (kit_native / "Sources").is_dir():
            r = subprocess.run(
                ["diff", "-ruN", str(kit_native / "Sources"), str(work / "Sources")],
                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, errors="replace")
            (out / "Sources.diff").write_text(r.stdout)
        shots = []
        for root, dirs, files in os.walk(work):
            rel = Path(root).relative_to(work)
            if len(rel.parts) > 1:
                dirs[:] = []
                continue
            for fn in files:
                p = Path(root) / fn
                if p.suffix.lower() in (".png", ".jpg", ".jpeg") and p.stat().st_size <= MAX_SHOT_BYTES:
                    shots.append(p)
        shots.sort(key=lambda p: p.stat().st_mtime, reverse=True)
        shots = shots[:MAX_SHOTS]
        for p in shots:
            dst = out / "screenshots" / p.relative_to(work)
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(p, dst)
        if (work / "agent.status").is_file():
            status = (work / "agent.status").read_text(errors="ignore").strip() or "MISSING"
        if args.report and (work / args.report).is_file():
            report_text = (work / args.report).read_text(errors="ignore")
        if (work / "agent.log").is_file():
            try:
                lines = (work / "agent.log").read_text(errors="ignore").splitlines()
                log_tail = lines[-30:]
            except Exception:
                pass

    summary = [f"## {args.title}"]
    if args.message:
        summary.append(f"- Dispatch message: `{args.message}`")
    if args.workspace:
        summary.append(f"- Workspace: `{args.workspace}`")
    summary.append(f"- Status: `{status}`")
    if args.report:
        present = "present" if (out / args.report).is_file() else "MISSING"
        summary.append(f"- Report `{args.report}`: {present}")
    summary.append("")
    if report_text:
        lines = report_text.splitlines()
        summary.append("### Report (first 80 lines)")
        summary.append("```")
        summary.extend(lines[:80])
        if len(lines) > 80:
            summary.append(f"... ({len(lines) - 80} more lines in artifact)")
        summary.append("```")
    else:
        summary.append("### Report")
        summary.append(f"Required report `{args.report}` was not written." if args.report else "No report configured.")
    summary.append("")
    summary.append("### Last agent.log lines")
    summary.append("```")
    summary.extend(log_tail[-30:])
    summary.append("```")
    text = "\n".join(summary) + "\n"
    (out / "summary.md").write_text(text)
    print(text)
    gh_summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if gh_summary:
        with open(gh_summary, "a") as f:
            f.write(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
