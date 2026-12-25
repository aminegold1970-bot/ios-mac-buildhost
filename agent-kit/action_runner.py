#!/usr/bin/env python3
"""Helper for the GitHub Actions `agent` workflow (Drunken Goddess port kit).

Subcommands:
  prepare  Resolve which agent the dispatch message asks for (e.g. "you agent 7 do task"),
           stage that agent's workspace on the Mac runner and write REQUEST.md.
  run      Run OpenCode headless on REQUEST.md, falling back across free models when the
           provider reports its free usage limit.

The script is intentionally dependency-free (Python 3 stdlib only) and safe to inspect.
"""
import argparse
import os
import re
import shutil
import sqlite3
import signal
import subprocess
import sys
import time
from pathlib import Path

import checkpoint as ckpt

AGENTS = {
    1: dict(dir="a03", prompt="agent1.md", task="U13_round_end_growth_result.md",
            report="A03_ROUND_END.md", unit="U13",
            title="iPhone port A03 (Agent 1 - U13 round end)"),
    2: dict(dir="a04", prompt="agent2.md", task="U14_game_menu_pause.md",
            report="A04_GAMEMENU.md", unit="U14",
            title="iPhone port A04 (Agent 2 - U14 game menu)"),
    3: dict(dir="a16", prompt="agent3.md", task="U16_sim_verify_settings.md",
            report="U16_SIM_SETTINGS_VERIFY.md", unit="U16", full=True,
            title="iPhone port A16 (Agent 3 - U16 sim settings)"),
    4: dict(dir="a17", prompt="agent4.md", task="U17_sim_verify_match_e2e.md",
            report="U17_SIM_MATCH_E2E.md", unit="U17", full=True,
            title="iPhone port A17 (Agent 4 - U17 sim match e2e)"),
    5: dict(dir="a18", prompt="agent5.md", task="U18_device_build_package.md",
            report="U18_DEVICE_BUILD.md", unit="U18", full=True,
            title="iPhone port A18 (Agent 5 - U18 device build)"),
    6: dict(dir="a19", prompt="agent6.md", task="U19_ipa_validation.md",
            report="U19_IPA_VALIDATION.md", unit="U19", full=True,
            title="iPhone port A19 (Agent 6 - U19 IPA validation)"),
    7: dict(dir="a20", prompt="agent7.md", task="U20_final_audit_delivery.md",
            report="U20_FINAL_AUDIT.md", unit="U20", full=True,
            title="iPhone port A20 (Agent 7 - U20 final audit)"),
}

UNIT_TO_AGENT = {"13": 1, "14": 2, "16": 3, "17": 4, "18": 5, "19": 6, "20": 7}

FALLBACK_MODELS = ["flint-v1.1-free", "iceman-free", "nemotron-3.5-lightning-free",
                   "deepseek-v4.1-flash-free"]


def log(msg):
    print(f"[{time.strftime('%Y-%m-%d %H:%M:%S')}] {msg}", flush=True)


def resolve_agent(message, agent_input):
    """Return agent number 1..7 from the dispatch inputs, or None."""
    ai = (agent_input or "").strip()
    if ai:
        m = re.search(r"([1-7])", ai)
        if m:
            return int(m.group(1))
    msg = (message or "").strip()
    for pat in (r"agent\s*#?\s*([1-7])\b",
                r"\bU(13|14|16|17|18|19|20)\b",
                r"\bunit\s*(13|14|16|17|18|19|20)\b"):
        m = re.search(pat, msg, re.I)
        if m:
            v = m.group(1)
            return int(v) if len(v) == 1 else UNIT_TO_AGENT[v]
    m = re.search(r"\b([1-7])\b", msg)
    if m:
        return int(m.group(1))
    return None


def write_outputs(values):
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a") as f:
            for k, v in values.items():
                v = str(v).replace("\n", " ")
                f.write(f"{k}={v}\n")


def copy_over(src, dst):
    """Copy file/dir tree over dst, overwriting; dirs_exist_ok for py3.8+."""
    if not os.path.exists(src):
        return
    if os.path.isdir(src):
        os.makedirs(dst, exist_ok=True)
        for name in os.listdir(src):
            s = os.path.join(src, name)
            d = os.path.join(dst, name)
            if os.path.isdir(s):
                copy_over(s, d)
            else:
                shutil.copy2(s, d)
    else:
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copy2(src, dst)


def clone_full(native2, work):
    """Clone the restored full build dir to the agent workspace (APFS clone if possible)."""
    if work.exists():
        return
    work.parent.mkdir(parents=True, exist_ok=True)
    r = subprocess.run(["cp", "-Rc", str(native2), str(work)], stderr=subprocess.DEVNULL)
    if r.returncode != 0:
        shutil.copytree(native2, work)


def stage_workspace(num, message, kit):
    info = AGENTS[num]
    gd = Path(os.environ.get("DG_GD_ROOT", "/Users/runner/gd"))
    native2 = gd / "native2"
    agents_dir = gd / "agents"
    work = agents_dir / info["dir"]

    # Always start from the restored full build directory when available: APFS clone is cheap
    # and gives every agent the complete Resources/ tree and build scripts.
    if native2.is_dir():
        clone_full(native2, work)
    work.mkdir(parents=True, exist_ok=True)

    # Overlay the latest source snapshot from the kit over the build cache.
    native = kit / "native"
    if (native / "Sources").is_dir():
        copy_over(str(native / "Sources"), str(work / "Sources"))
    for fname in ("Info.plist", "build.sh", "package.sh", "build_layout.py"):
        if (native / fname).is_file():
            shutil.copy2(native / fname, work / fname)

    # Ensure Resources/text + Resources/wb exist even if the build cache is missing.
    for sub in ("text", "wb"):
        dst = work / "Resources" / sub
        if not dst.is_dir() or not any(dst.iterdir()):
            src = native2 / "Resources" / sub
            if src.is_dir():
                copy_over(str(src), str(dst))
            else:
                log(f"WARN: missing Resources/{sub} (native2 lacks it)")

    # Kit docs + skills + context + tasks.
    for fname in ("AGENTS.md", "SESSION_CONTEXT.md", "PROMPT.txt", "ALL_AGENTS.md", info["prompt"]):
        if (kit / fname).is_file():
            shutil.copy2(kit / fname, work / fname)
    for dname in ("tasks", "context", "skills"):
        if (kit / dname).is_dir():
            copy_over(str(kit / dname), str(work / dname))
    shutil.copy2(kit / "tasks" / info["task"], work / "TASK.md")

    # Install kit skills for OpenCode globally too.
    try:
        sk = Path.home() / ".config" / "opencode" / "skills"
        sk.mkdir(parents=True, exist_ok=True)
        copy_over(str(kit / "skills"), str(sk))
    except Exception as e:
        log(f"WARN: could not install skills to ~/.config/opencode/skills: {e}")

    agent_md = (kit / info["prompt"]).read_text(errors="ignore").strip()
    request = f"""# Request — Agent {num} ({info['unit']})

{agent_md}

---
## Action dispatch details
- User message: {message}
- Agent: {num} — {info['unit']} — task file `{info['task']}`
- Workspace: {work}
- Required report: `{work / info['report']}`

## Environment notes (GitHub Actions macOS runner)
- This is an ephemeral GitHub Actions macOS runner. Phone-only paths (`/var/jb/...`) are NOT
  mounted and the phone is NOT reachable from here. Use the files in this workspace:
  `Sources/`, `Resources/`, `context/`, `skills/`, `tasks/`.
- Source snapshot is the current phone port source; full `Resources/` comes from the restored
  build cache (`native2.tgz`) when available. Check `Resources/` before assuming an asset exists.
- Previous helper scripts mentioned in task text (e.g. `v12uitest.sh`, `simrun.sh`,
  `fetchshot.sh`, `getipa*.sh`) are not part of this workspace. Use Xcode/xcrun simctl/
  xcodebuild or write your own scripts inside the workspace.
- Where task text says to fetch/verify files on the phone (`/var/jb/tmp/dg/...`),
  task-progress files, or phone memory: those are unavailable here. Keep outputs in the
  workspace (e.g. `build/DrunkenGoddess.ipa`) and clearly disclose in the report what could not
  be done on the phone. Never fabricate phone-side output. Do NOT upload to GitHub releases or
  other repos, and do not create repositories.
- Do NOT edit task-progress files (`task*.txt`, `fuction.txt`, `overall.txt`) or call
  `set-progress.sh`; do NOT create GitHub repos / push remotes / upload anything; do NOT write
  secrets or tokens to files.
- Save/update `{info['report']}` early and often so work survives interruptions.
- Checkpointing: the runner automatically saves changed/new workspace files, `~/Downloads`,
  and session state to the GitHub release tag `agent-state` every ~2 minutes. If this runner
  dies, the next run for this agent restores the latest state automatically and continues.
- Put every file you download or fetch (tarballs, scripts, assets, build artifacts you want
  kept) inside `downloads/` in this workspace, so it is checkpointed and included in the final
  artifact. Do not rely on `/tmp` or paths outside the workspace for anything you need later.
- Finish with a concise summary message.
"""
    (work / "REQUEST.md").write_text(request)

    outputs = {
        "agent_n": num,
        "agent_dir": str(work),
        "agent_title": info["title"],
        "agent_report": info["report"],
        "agent_task": info["task"],
        "agent_unit": info["unit"],
    }
    write_outputs(outputs)
    log(f"prepared Agent {num} ({info['unit']}) workspace={work} report={info['report']}")
    return 0


def cmd_prepare(args):
    kit = Path(__file__).resolve().parent
    message = os.environ.get("INPUT_MESSAGE", "")
    agent_input = os.environ.get("INPUT_AGENT", "")
    num = resolve_agent(message, agent_input)
    if not num:
        print("ERROR: could not tell which agent you asked for.\n"
              "Say e.g. 'you agent 7 do task' (or agent 1..7) in the dispatch message,\n"
              "or fill the 'agent' input with a number 1-7.", file=sys.stderr)
        return 2
    rc = stage_workspace(num, message, kit)
    if rc != 0:
        return rc
    info = AGENTS[num]
    gd = Path(os.environ.get("DG_GD_ROOT", "/Users/runner/gd"))
    work = gd / "agents" / info["dir"]
    # Baseline must reflect the pristine staged workspace, before restore.
    try:
        ckpt.prepare_baseline(work, info["dir"])
        res = ckpt.restore_latest_quiet(work, info["dir"])
    except Exception as e:
        log(f"WARN: checkpoint setup/restore failed: {e}")
        res = {"restored": False, "reason": str(e)}
    write_outputs({
        "restored": "1" if res.get("restored") else "0",
        "restored_from": res.get("from", ""),
    })
    log(f"checkpoint restore: {res}")
    return 0


def latest_sid(db_path, directory, title):
    try:
        con = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
        cur = con.cursor()
        cur.execute(
            "select id from session_v2 where directory=? and title=? "
            "order by time_updated desc limit 1", (directory, title))
        row = cur.fetchone()
        con.close()
        return row[0] if row else ""
    except Exception:
        return ""


def cmd_run(args):
    work = Path(args.workspace).resolve()
    report = args.report
    title = args.title
    primary = (args.model or "deepseek-v4.1-flash-free").strip()
    if "/" in primary:
        primary = primary.split("/", 1)[1]
    if not re.fullmatch(r"[A-Za-z0-9._-]+", primary):
        print(f"ERROR: invalid model name: {args.model!r}", file=sys.stderr)
        return 2
    models = [primary]
    for m in FALLBACK_MODELS:
        if m not in models:
            models.append(m)

    request = (work / "REQUEST.md").read_text(errors="ignore")
    continue_msg = (
        "Continue your assigned task from TASK.md (and REQUEST.md) exactly where you stopped. "
        "Your previous run was interrupted by the provider free usage limit. Complete the "
        f"required work and write/update the required report file {report} now. Do not edit "
        "task-progress files and do not touch files outside the workspace.")
    opencode = os.environ.get("OPENCODE_BIN", "opencode")
    try:
        per_attempt = int(os.environ.get("DG_AGENT_ATTEMPT_TIMEOUT", "2700"))
        heartbeat_s = int(os.environ.get("DG_AGENT_HEARTBEAT", "30"))
    except ValueError:
        per_attempt, heartbeat_s = 2700, 30

    resumed = os.environ.get("DG_RESUMED", "") == "1"
    unit = os.environ.get("AGENT_UNIT", "")
    resume_msg = (
        "Your previous run was interrupted before finishing. Your workspace, downloaded files "
        "and session were restored from the latest checkpoint. Continue your assigned task from "
        "TASK.md and REQUEST.md exactly where you stopped: inspect existing files/reports, do "
        "not redo completed work, finish the remaining work, and write/update the required "
        f"report {report}. Do not edit task-progress files and do not touch files outside the "
        "workspace.")
    checkpointer = ckpt.make_checkpointer(work, work.name, unit)
    if checkpointer:
        checkpointer.start()

    env = os.environ.copy()
    for k in ("HTTPS_PROXY", "HTTP_PROXY", "ALL_PROXY", "https_proxy", "http_proxy", "all_proxy"):
        env.pop(k, None)
    # Never expose the checkpoint/upload token to the agent process itself.
    for k in ("DG_CHECKPOINT_TOKEN", "GH_TOKEN", "GITHUB_TOKEN"):
        env.pop(k, None)

    log_path = work / "agent.log"
    db_path = os.path.expanduser("~/.local/share/opencode/opencode.db")
    initial_sid = latest_sid(db_path, str(work), title) if resumed else ""
    if resumed:
        log(f"RESUME mode: restored checkpoint, previous session={initial_sid or 'none'}")
    status = "ERROR"
    last_model = models[0]
    attempts = 0
    start_all = time.time()
    last_rc = -1
    current_proc = {"p": None}
    sig_state = {"handled": False}

    def _on_signal(signum, frame):
        if sig_state["handled"]:
            return
        sig_state["handled"] = True
        log(f"received signal {signum}; saving final checkpoint before exit")
        try:
            (work / "agent.status").write_text(
                f"INTERRUPTED signal={signum} model={last_model} attempts={attempts}\n")
        except Exception:
            pass
        try:
            if checkpointer:
                checkpointer.stop(final=True)
        except Exception as e:
            log(f"signal checkpoint failed: {e}")
        p = current_proc.get("p")
        if p is not None:
            try:
                os.killpg(p.pid, 9)
            except Exception:
                pass
        os._exit(128 + signum)

    for sig in (signal.SIGTERM, signal.SIGINT):
        try:
            signal.signal(sig, _on_signal)
        except Exception:
            pass

    try:
        with open(log_path, "ab", buffering=0) as logf:
            for idx, model in enumerate(models):
                attempts = idx + 1
                last_model = model
                if idx == 0:
                    if initial_sid:
                        sid = initial_sid
                        prompt = resume_msg
                    elif resumed:
                        sid = ""
                        prompt = resume_msg
                    else:
                        sid = ""
                        prompt = request
                else:
                    sid = latest_sid(db_path, str(work), title) or initial_sid
                    prompt = continue_msg
                cmd = [opencode, "run", "--standalone", "--auto", "--thinking",
                       "--title", title, "-m", f"opencode/{model}"]
                if sid:
                    cmd += ["--session", sid]
                cmd.append(prompt)

                logf.write((f"\n\n===== [{time.strftime('%Y-%m-%d %H:%M:%S')}] attempt {idx + 1} "
                            f"model=opencode/{model} sid={sid or 'new'} =====\n").encode())
                log(f"attempt {idx + 1}/{len(models)} model=opencode/{model} cwd={work}")
                offset = log_path.stat().st_size
                t0 = time.time()
                timed_out = False
                try:
                    p = subprocess.Popen(cmd, cwd=str(work), env=env, stdin=subprocess.DEVNULL,
                                         stdout=logf, stderr=subprocess.STDOUT,
                                         start_new_session=True)
                    current_proc["p"] = p
                except Exception as e:
                    log(f"failed to start opencode: {e}")
                    last_rc = 125
                    status = "ERROR"
                    break
                while p.poll() is None:
                    elapsed = time.time() - t0
                    if elapsed > per_attempt:
                        timed_out = True
                        try:
                            os.killpg(p.pid, 9)
                        except Exception:
                            pass
                        try:
                            p.wait(timeout=10)
                        except Exception:
                            pass
                        break
                    time.sleep(min(heartbeat_s, max(1, per_attempt - elapsed)))
                    tail = ""
                    try:
                        with open(log_path, "rb") as rf:
                            rf.seek(0, 2)
                            size = rf.tell()
                            rf.seek(max(offset, size - 600))
                            lines = [ln.strip() for ln in rf.read().decode("utf-8", "ignore").splitlines() if ln.strip()]
                            tail = lines[-1][:180] if lines else ""
                    except Exception:
                        pass
                    log(f"[heartbeat] model={model} elapsed={int(time.time() - t0)}s "
                        f"log_bytes={log_path.stat().st_size} last={tail}")
                current_proc["p"] = None
                rc = p.poll() if p.poll() is not None else -9
                if timed_out:
                    rc = 124
                last_rc = rc
                chunk = ""
                try:
                    with open(log_path, "rb") as rf:
                        rf.seek(offset)
                        chunk = rf.read().decode("utf-8", "ignore")
                except Exception:
                    pass
                low = chunk.lower()
                if "free usage limit" in low or "usage limit reached" in low:
                    status = "LIMIT"
                elif timed_out:
                    status = "TIMEOUT"
                elif rc == 0:
                    status = "DONE"
                else:
                    status = "ERROR"
                dur = int(time.time() - t0)
                log(f"attempt {idx + 1} result: {status} rc={rc} dur={dur}s")
                if status == "DONE":
                    break
                if idx + 1 < len(models):
                    log(f"switching to next free model ({models[idx + 1]})")

        final = (f"{status} model={last_model} attempts={attempts} rc={last_rc} "
                 f"dur={int(time.time() - start_all)}s")
        (work / "agent.status").write_text(final + "\n")
        log("FINAL " + final)
        write_outputs({"status": status, "model": last_model, "attempts": attempts})
    finally:
        if checkpointer:
            checkpointer.stop(final=True)
    return 0


def main():
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("prepare")
    r = sub.add_parser("run")
    r.add_argument("--workspace", required=True)
    r.add_argument("--title", required=True)
    r.add_argument("--report", required=True)
    r.add_argument("--model", default="deepseek-v4.1-flash-free")
    args = ap.parse_args()
    if args.cmd == "prepare":
        return cmd_prepare(args)
    return cmd_run(args)


if __name__ == "__main__":
    sys.exit(main())
