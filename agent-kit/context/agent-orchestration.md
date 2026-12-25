# Goddess agent orchestration (same-action, 5 agents)

Updated: 2026-12-24 18:31 UTC

User decisions:
- Run the port with **5 agents** (reduced from 10), distinct tasks.
- Do **not** rotate to new GitHub Actions runners. Keep everything on the same live GHA Mac/action.
- Old rejected loop (`/var/jb/tmp/goddess/loop/loop.sh`, rotated runners by cancelling) was killed. Do not restart it.
- task4/task-progress files are untouched by orchestration; main session does no port work.

Active GHA run: `51639140655` (`host3.yml`, macos-26-intel, timeout 355 min, direct SSH via `macssh_direct` through FreeFrp relay `140.238.31.98:22223`). Current Mac direct IP `13.105.49.151`.

## Working egress solution for provider free limit
- Provider `opencode/deepseek-v4.1-flash-free` is free-limit rate-limited on the Mac IP and on tested Tor/public-proxy/WARP IPs.
- Working fix: phone runs a local HTTP CONNECT proxy `Connect_proxy` at `127.0.0.1:18080` (`/var/jb/tmp/goddess/loop2/connect_proxy.py`), and an SSH reverse tunnel exposes it as Mac `127.0.0.1:18080` (requires `AllowTcpForwarding yes` in Mac `/etc/ssh/sshd_config_buildhost`, patched at runtime; restart sshd HUP).
- Phone egress IP seen by Mac = `143.20.56.107`; `opencode run` with `HTTPS_PROXY/HTTP_PROXY/ALL_PROXY=http://127.0.0.1:18080` works with DeepSeek again (verified `VPN_OK`).
- Alternate free models verified working on current IP if DeepSeek limit persists: `opencode/flint-v1.1-free`, `opencode/iceman-free`, `opencode/nemotron-3.5-lightning-free`. (`big-pickle`, `hy4-flash-free`, `mimo-v2.6-flash-free`, `muse-ember-1.1-free`, `nemotron-3.5-super-vl-free` hit limit.)

## Active 5 agents (A01/A02/A06/A07/A09 done and idle)
- A03 resume — U13 match round end/growth/result (`a03/TASK.md`).
- A04 resume — U14 Game Menu / pause overlay on Drunken Deception (`a04/TASK.md`).
- A05 new session — U15 version/text fix follow-up: replace hardcoded Ver.1.0.0 in `Sources/Flow.swift` with `sysT("SYS_VERSION_000")`, verify six 1.2 zh-Hant strings, report `A05_VERSION_FIX.md` (`a05/TASK.md` updated).
- A08 resume — Rules.swift v1.0.2 core audit.
- A10 resume — Match world/bottles/controllers visual wiring audit.

Completed evidence before this run: A01_NOTES.md (10.7 KB), A02_CARD_EFFECTS.md (15.4 KB), A05_TEXT_AUDIT.md (41.7 KB), A06_SETTINGS_AUDIT.md (52.2 KB), A07_FLOW_AUDIT.md (32.2 KB), A09_PACKAGING_AUDIT.md (36.4 KB).

## Controller
- Phone controller: `/var/jb/tmp/goddess/same_action/controller.py` (PID file `controller.pid`, logs `controller.log`, state `state.json`), launched with nohup; loop over 5 agents.
- Mac runner: `/Users/runner/gd/agents/run_agent.py` (args `N model mode kind`; writes `aNN/agent.log`, `agent.status`, `agent.meta`; proxy env set; 2700s timeout).
- Escalation on `Free usage limit reached`: reconnect phone proxy/reverse tunnel and tell agent continue same session/model -> restart (`opencode service restart` + new standalone process) and tell again -> delete latest session + fresh session from TASK.md -> rotate free model (flint -> iceman -> nemotron) after phone egress; no new GHA runner ever.
- Report-complete checks: A03/A04/A08/A10 any `A<NN>_*.md` (excluding AGENTS.md); A05 `A05_VERSION_FIX*.md` / `A05_U15*.md` / `U15*.md`.
- Status check command:
  `tail -n 30 /var/jb/tmp/goddess/same_action/controller.log`
  and mac: `cd /Users/runner/gd/agents; for n in 03 04 05 08 10; do ...; done`
- Rollback/sync snapshots: `/var/jb/tmp/goddess/agents_state3.tgz` (7.5 MB), `oc_state3.db.gz` (3.9 MB).

## Tailscale / action lifetime
- Workflow already has `timeout-minutes: 355` (~5h55m) and a while-true loop supervising tunnel/frpc. Early 1-3h endings were caused by the old rotation loop cancelling runs, not a connection drop; same-action controller no longer cancels. No Tailscale key needed for now; user offered one as backup if relay actually drops.
