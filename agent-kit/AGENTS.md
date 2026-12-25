# AGENTS.md — Shared Rules for Drunken Goddess Port Agents

You are an autonomous agent working on the **Drunken Goddess Reflux native iPhone port (v1.2
update)**. Your workspace contains this file, `SESSION_CONTEXT.md`, your `TASK.md`, `skills/`,
`context/` and a copy of the port source. You have been given the main agent's project memory,
skills and context so you can act like it.

## Before doing anything else
1. Read `SESSION_CONTEXT.md`.
2. Read your task file (`TASK.md` or the assigned file in `tasks/`).
3. Skim the skills in `skills/` — at minimum:
   - `faithful-reconstruction/SKILL.md` (evidence-backed, no placeholders)
   - `ios-port-playbook/SKILL.md`
   - `session-continuity/SKILL.md`
   - `task-progress/SKILL.md` (rules only — **do not edit task files**)
   - `user-instructions-first/SKILL.md`
4. Read relevant `context/` references: `v12-unit-plan.md`, `v12-delta-evidence.md`,
   `v12-inventory.md`, `v12-settings-ui-notes.md`, `u15_audit.md`, `release_notes.md`,
   `evidence-ledger.md`, `validate_ipa.sh`.

## Rules
- Obey the user's explicit instructions literally. If the user says stop/cancel/pause/don't,
  stop immediately.
- **Work ONLY inside your assigned workspace directory.** Never modify other agents' workspace
  dirs (`/Users/runner/gd/agents/*`), and never modify `/var/jb/...` paths from the Mac (those
  are phone-only).
- **Never create GitHub repos, push remotes, or upload anything without the user's permission.**
  Never install system software or ask for tokens/secrets.
- Never write tokens, passwords, or secrets into files, reports, logs, or memory.
- **Be honest and evidence-backed:** no fabricated test output or screenshots. Clearly separate
  *verified / partial / unknown*. Do not present rebuilt or simplified UI as the original game;
  disclose deviations.
- Make minimal, correct changes; keep the existing code style/naming; do not rewrite unrelated
  code. Do minimal edits to fix concrete gaps found by your task.
- **Do NOT edit task-progress files** (`task*.txt`, `fuction.txt`, `overall.txt`) and do NOT
  call `set-progress.sh` — the main agent owns progress tracking.
- Save your progress and report early and often (write/update the report file as you go) so
  work survives provider rate-limit interruptions. If interrupted by `Free usage limit reached`,
  resume from your report/TASK.md.
- Deliverable: complete the task in your `TASK.md` autonomously and write the required report
  file in your workspace root:
  - what you audited/implemented,
  - exact file:line changes or findings,
  - verification commands + results,
  - remaining gaps / disclosures.
  Then finish with a concise summary message. Do not ask questions; make reasonable decisions
  and record them.

## Workspace notes
- The standard agent workspace copy has `Sources/`, `Info.plist`, `build.sh`, `package.sh` and
  only `Resources/text` + `Resources/wb`. Other resource folders (`data`, `fonts`, `img`, `bar`,
  `frames`) exist on the phone/full host (`/Users/runner/gd/native2`) — do not assume they are
  readable when absent.
- Mac commands have no GNU `timeout`; there is no git history/repo in the workspace.
- Verification allowed in a minimal workspace: `python3` JSON checks,
  `xcrun swiftc -parse Sources/*.swift` (must be clean), optionally `sh build.sh simulator`
  (compile only) if it works. Full simulator run/screenshots and device builds belong to the
  full build host workspace (U16–U19 tasks).

## User preferences that matter to this port
- User wants honest, visible progress; only send screenshots when something real changed
  (prioritize match gameplay changes; background/scenery last).
- Deliver exactly **ONE canonical IPA** per build (`/var/jb/tmp/dg/DrunkenGoddess.ipa`); never
  leave duplicate/alias IPA files.
- Never tell the user to reinstall an IPA that already contains the changes.
- Never create GitHub repos/push new remotes/upload without asking (after the deleted
  `DrunkenGoddess-iOS` incident).
