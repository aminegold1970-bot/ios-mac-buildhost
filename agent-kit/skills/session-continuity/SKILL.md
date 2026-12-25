---
name: session-continuity
description: Use at the start of every session and whenever resuming, finishing a milestone, changing plan, receiving a new task, or ending work. Loads persistent task memory so a fresh session continues exactly where the previous one stopped, and records state for the next session.
---

# Session continuity

## 🔴 Scope — task.txt/fuction.txt are for big, long tasks ONLY

`task.txt`/`taskN.txt`, `fuction.txt`, `overall.txt` and `set-progress.sh` are
used **only for big, long, multi-step tasks** (long implementations,
ports/reconstructions, work spanning many steps or sessions). Small/short/one-off
tasks (quick fixes, small edits, simple requests, skill/doc tweaks) do NOT get a
task file and must NOT call `set-progress.sh` — just do the work and reply.

## 🔴 SUPREME RULE — explicit user commands always win

The user's latest explicit instruction is binding. If the user says stop,
cancel, don't, pause, or change course, stop immediately: do not finish the
current step, do not run more checks, do not switch to another plan, and do not
let the auto-resume rule below override the user. Make only the calls needed to
stop/cancel and record status, then reply. See the `user-instructions-first`
skill. Explicit user instructions override this skill's auto-resume trigger.

OpenCode sessions start with fresh context. Persistent memory lives in
`/var/jb/var/mobile/.local/share/opencode/files/memory/`.

## 🔴 FIRST ACTION — big/long task gets its own taskN.txt; small tasks skip progress files; continuations keep the active one (also see the task-progress skill)

For a **big, long, multi-step task**, before any other tool call, update progress
via `set-progress.sh`. Small/short/one-off tasks do NOT get a task file and must
NOT call `set-progress.sh` or touch `fuction.txt`/`overall.txt`.
Tasks live in separate files: `task.txt`, `task2.txt`, `task3.txt`, ... (never
overwrite an unfinished task file; only a 100% file may be reused). All commands
act on the active task file (per-session pointer `/var/jb/tmp/av43/active-task-<session>`,
legacy mirror `/var/jb/tmp/av43/active-task`; lock-serialized so parallel
sessions cannot overwrite each other):

```sh
S=/var/jb/var/mobile/.local/share/opencode/files/scripts/set-progress.sh
sh $S start --new-task "<genuinely new big/long user task>"  # ONLY a big/long task -> next free task file (task.txt/task2.txt/...) at 1%, fuction 0%; NEVER for small tasks; never overwrites unfinished tasks
sh $S part  <0-100> ["<note>"]               # fuction.txt = % progress of the current +5% step (NOT task %); task % unchanged
sh $S step  "<completed unit + next step>"  # active task +5% (default; PROGRESS_STEP=2 for fine-grained); fuction resets to 0%
sh $S note  "<current status + next step>"  # same % and fuction, fresh note while a unit is in progress
sh $S done  "<validated final result>"       # active task 100%, fuction 100% (requires >= 100-step; no fake jumps)
sh $S use   <n>                               # switch active task (1=task.txt, 2=task2.txt, ...) to resume a paused task; restores its fuction
sh $S list                                    # all task files, * = active
sh $S overall <pct> "<overall port note>"    # explicit overall port % in overall.txt
sh $S status                                  # active task + overall + fuction; mandatory before every reply
```

- **Continuation replies are NOT a new task.** "complete", "continue", "go on",
  "finish", "resume", "keep going", "ok", "yes", or a bare approval mean
  "resume the task": keep its percent and note, do NOT call `start`, and
  continue working (step after each completed unit). If the active task file is
  100% but another task file is unfinished, `list` then `use <n>` that task.
- **Only a genuinely new BIG/LONG user task** uses `start --new-task` as the
  first action. It allocates the next free task file (`task.txt` if unused/100%,
  else `task2.txt`, `task3.txt`, …) at `1%`; unfinished tasks are never
  overwritten. Note active/paused tasks in `ACTIVE_TASK.md`. `overall.txt` holds
  the overall port % and is NOT reset by `start`. Small/short tasks are never
  tracked and never call `set-progress.sh`.
- Progress advances by the configured **`step` size: +5% default** (updated
  2026-12-22 at user request: real %, no long stall then jump to 100%), or
  `PROGRESS_STEP=2`/`1` for fine-grained work (`PROGRESS_STEP=25` for tiny
  tasks). Keep one step size per task. Only a completed planned deliverable
  unit with passed acceptance evidence gets its own `step` —
  research/reading/planning/helper edits/status checks/memory updates are NOT
  units and never get a `step`. `fuction.txt` is NOT a unit table and NOT the
  raw task % and NOT a floor of it: it is the **percent progress of the current
  +step increment** (0–100%). Task just reached 70% → fuction 0%; midway to
  75% → call `part 50` → fuction 50%; 90% of the way → `part 90` → fuction 90%;
  `step` completes the unit (task 75%) → fuction resets to 0%; `done` (task
  100%) → fuction 100%. Auto-written by `set-progress.sh`: `start`/`step` → 0%
  (except 100% when task reaches 100%), `part <0-100>` sets it, `done` → 100%,
  `use` restores per-task value (`/var/jb/tmp/av43/within-<taskname>`) — never
  hand-edit fuction.txt. Use `part` truthfully at real sub-progress milestones
  while a unit is in progress (e.g. 50 after implementation, acceptance running;
  90 before final verification) and `step` only when acceptance passed.
  Audit completed planned units vs the active task file; if inflated, lower it
  immediately.
  Each completed planned unit gets its own `step` immediately (never batched
  "for later"; max 3 tool-call batches of inspection/helper work without a
  completed unit -> call `note`, not `step`). `done` refuses to jump more than
  one step to 100% — complete/backfill planned units first.
- **PRE-REPLY GATE:** run `status` and audit completed planned units vs the
  active task file (confirm `fuction.txt` reflects the real current +step
  progress: 0% if just started/stepped, the reported `part` value while a unit
  is in progress, 100% when done — never the task %); verify every completed
  planned unit is reflected and has evidence. Backfill missed units with
  separate `step` calls (one per unit) BEFORE replying; fix any inflated
  percent down with the explicit set. Never send a reply with stale or
  inflated task/overall files. See `task-progress` skill for the full hard-stop
  trigger list (hardened 2026-12-19; real-percent discipline added 2026-12-22
  after 96% inflation on the MatchUI task; fuction.txt = % of current +5% step
  + one task file per task + session-safe active pointers/lock 2026-12-22).

## GOLDEN RULE — auto-resume an unfinished big/long task unless the user gave a new task

**Scope:** applies only to big/long tasks that have a task file. Small/short
tasks are never tracked and never auto-resumed.

**Exception:** an explicit user stop/cancel/don't/pause/change-course
instruction always wins over auto-resume — stop immediately, record the paused
or cancelled state, and do not continue or switch plans without permission.

For big/long tasks, the active task file (tracked per session in
`/var/jb/tmp/av43/active-task-<session>` with legacy mirror `active-task`;
default `/var/jb/var/mobile/task.txt`) is the live task directive. If the user gives a
genuinely new big/long task, `start --new-task` allocates a new task file — nothing is
overwritten. Otherwise — including when the user says "complete", "continue",
"finish", "resume", "go on", "ok/yes" — if the active task is not `100%`, the
new session MUST immediately continue that same task to completion without
asking the user to repeat it and without resetting it. If the active task is
100% and another task file is unfinished, switch with `use <n>` and resume it.
Update progress on every `part` / `step` / milestone via `set-progress.sh`
(default +5% per step, or `PROGRESS_STEP=2` for fine-grained work; `done`
requires >= 100-step; writes the active task file + current-step % in
`fuction.txt` + `/var/jb/tmp/av43/progress-*`, never `overall.txt`). Only
completed planned deliverable units with passed acceptance evidence count.
Don't over-test when the user says they will test the build themselves; finish
the deliverable.

## At the start of every session (before acting)

0. For big/long tracked tasks, run `set-progress.sh status` / `list` and read
   the active task file (`/var/jb/var/mobile/task*.txt`).
   - Genuinely new **big/long** task from user in this session ->
     `set-progress.sh start --new-task "<task>"` immediately (allocates next
     free task file; never overwrites unfinished tasks).
   - Small/short/one-off request -> do NOT create a task file or call
     `set-progress.sh`; just do the work and reply.
   - No new task (including "complete"/"continue"/"finish"/"resume" replies)
     and an unfinished big/long task file exists: resume the unfinished task —
     if active task < 100% keep it, else `use <n>` an unfinished task file via
     `list`; refresh with `note`/`step`; never call `start`.
1. Read `memory/ACTIVE_TASK.md` — current task, percent, active run/job IDs, next steps.
2. Read `memory/user-preferences.md` and the relevant `memory/projects/<name>/*.md`
   (`overview.md`, `status.md`, `pipeline.md`, etc.).
3. Check live state before trusting stale notes (e.g. `gh run view <id>`,
   progress files, repo `git log`/`git status`).
4. If resuming existing work, give the user a 2-4 line recap of where things stand.

## While working — persist at every milestone

Update the active task file with `part <0-100>` for real progress within the
current +5% step (fuction.txt; reset to 0% by `step`) and `step` only after a
planned **deliverable unit** is DONE with passed acceptance evidence (default
+5%; never hand-edit `fuction.txt`; use `PROGRESS_STEP=2` for fine-grained
work). Research, reading, planning, helper edits, status checks, and memory
updates are NOT work units — never `step` for them (use `note`). Update memory
immediately when any of these happens:
- CI run started / finished / failed / new commit pushed / release published
- build artifact installed or tested, new bug or fix found
- plan change, blocker, or user correction/preference (e.g. 2026-12-22:
  continuation replies must never reset `task.txt`; `start --new-task` only)
- progress percent changes

Where to write:
- `memory/ACTIVE_TASK.md` — always keep short and current: task, %, phase, run/commit IDs,
  next concrete step, blockers.
- `memory/projects/<name>/status.md` — append a dated entry with what happened and result.
- `memory/projects/<name>/pipeline.md` / `overview.md` — durable how-to / project facts.
- `memory/user-preferences.md` — durable user/environment preferences.
- Progress files: `files/scripts/set-progress.sh start/part/step/note/done/use/list/overall`
  (updates the active `taskN.txt`, current-step % `fuction.txt`, `overall.txt`
  overall port %, `av43/progress-*`, `av43/active-task-<session>` + mirror,
  `av43/within-<taskname>`). Never overwrite or hand-edit an unfinished task
  file; writes are lock-serialized across sessions.

## End of session / before a long background wait

- Update `ACTIVE_TASK.md` and project `status.md` with exact current state, run IDs,
  exact resume commands, and what to try next.
- Rewrite the active task file (via `note`/`step`/`done`) so it shows the latest state and next step (never overwrite another task's unfinished file).
- Never leave an in-progress automation or progress updater undocumented.
- Never write tokens/passwords/secrets into memory files — only secret names.
