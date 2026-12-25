---
name: task-progress
description: Use for big, long, multi-step tasks to track real progress in /var/jb/var/mobile/task*.txt, fuction.txt, and overall.txt via set-progress.sh — one +5% step per completed deliverable unit, pre-reply status gate, continuation replies never reset the task. Do not use task files for small/one-off tasks.
---

# Skill: task-progress

# Live task files + fuction/overall progress — big and long tasks ONLY

## Scope — big and long tasks ONLY

Use `task.txt`/`taskN.txt`, `fuction.txt`, `overall.txt` and
`set-progress.sh` **only for big, long, multi-step tasks** (multi-unit
implementations, ports/reconstructions, work spanning many steps or sessions).

Do **NOT** create a task file or call `set-progress.sh` for small/short/one-off
tasks (quick fixes, small edits, simple questions, skill/doc tweaks, a few
tool calls): just do the work and reply. `overall.txt` remains port/reconstruction
only. If a task is uncertain, treat it as small unless clearly long/multi-unit.

The user watches `/var/jb/var/mobile/task*.txt`, `/var/jb/var/mobile/fuction.txt`
and `/var/jb/var/mobile/overall.txt` continuously for big/long tasks.

- `task.txt`, `task2.txt`, `task3.txt`, ... — **one file per task**, each
  `<pct>% - <note>` where `<pct>` = completed units × step (default 5%), so it
  is always a multiple of the step (0, 5, 10, ..., 100) — never an arbitrary
  in-between number. A genuinely new task gets its own next free task file
  (`task.txt` if unused or 100%, else `task2.txt`, `task3.txt`, ...). **An
  unfinished task file is NEVER overwritten by another task** — only a task
  file that is already at 100% may be reused. The active task file is tracked
  per session (`/var/jb/tmp/av43/active-task-<session>`, with a legacy mirror
  in `/var/jb/tmp/av43/active-task`) and writes are serialized with a lock so
  parallel sessions cannot hijack/overwrite each other's task; `start`/`part`/
  `step`/`note`/`done`/explicit set operate on the active task file. `use <n>`
  switches the active task (resume a paused task, e.g. `use 1` = `task.txt`,
  `use 2` = `task2.txt`); `list` shows all task files with `*` on the active one.
- `fuction.txt` — **percent progress of the current +step increment** (NOT
  task %!): how far along the current +5% step (e.g. 70% → 75%) is. task just
  reached 70% → fuction `0%`; half way through the work for 75% → `50%`; 90% of
  the way to the next +5% → `90%`; step completes and task becomes 75% →
  fuction resets to `0%`; task 100% → `100%`. `set-progress.sh part <0-100>`
  reports progress within the current step; `start`/`step` reset it to 0%,
  `done` sets 100%; per-task value restored by `use`. Auto-written by
  `set-progress.sh`; never hand-edit.
- `overall.txt` — the **overall completion of the port / reconstruction project
  only**: `overall <pct>% - <note>`. Port/reconstruction projects = Madeira,
  MDRG, Goddess, DG64, etc. **Non-port tasks (downgrade fix, CI/tooling,
  skill/script edit, general request) never touch overall.txt.**

**task.txt must show a REAL percent — deliverable-unit based, never tool-call-based.**
It is measured against the task's planned deliverables: plan the concrete
deliverable units before starting (each with its acceptance check; default
20 units × 5%). Current % = completed planned deliverable units × step. A new
task starts at 0% (0 units done); `start --new-task` writes 0%, explicit set
only accepts multiples of the step (otherwise it fails), and `step` adds one
step per completed unit. One
`step` = one completed planned unit **with its acceptance evidence**.
Reading/inspecting files, research notes, planning, and helper/refactor edits
are **NOT** +5 units — they are absorbed into the planned deliverable unit they
support (unless the user's actual request IS that research/report, in which case
its completed sections with evidence are the units). Before the main deliverable
exists, prep/helper work counts only inside its pre-planned share and never more
than 15% of an implementation task total. Uncompiled/unvalidated code is not a
completed unit. If the shown % exceeds completed planned units, correct it down
immediately and record why. Every step = **+5% by default**; `done` requires the
full plan validated and refuses to jump more than one step to 100% (fails if
`cur < 100 - step`).

**overall.txt is milestone-based, NOT a step counter.** `start`, `step`, `note`
and `done` never change it — only an explicit `overall <pct> "<reason>"` call
does. It is an honest estimate of the project's real completion against the
original application's full scope (use the `faithful-reconstruction` evidence
ledger). It is NOT the current task's percent and NOT effort spent, and it
NEVER reaches 100% while any feature is unverified, simplified, a placeholder,
a missing asset, or untested.

### `fuction.txt` — % progress of the current +step increment (no hand edits)

`/var/jb/var/mobile/fuction.txt` says **how much of the current +5% step is
done**, written as `<pct>%` (no note, no table). It is NOT the task percent:
- task.txt 70% (just reached it; the 70→75 step starts) → `fuction.txt` `0%`
- each real sub-progress milestone → call `part +5` → `fuction.txt` advances
  5 → 10 → 15 → ... (+5% increments only, never skip ahead)
- half way through the work for 75% (10 milestones) → `part +5` ×10 → `50%`
- 90% of the way to the next +5% (18 milestones) → `part +5` ×18 → `90%`
- the unit's acceptance check passes → `step` moves task.txt to 75% and
  `fuction.txt` resets to `0%` for the new 75→80 step
- task reaches 100% via `done` → `fuction.txt` `100%`

`set-progress.sh` writes it automatically: `start` → 0%, `part <0-100>` → that
%, `step` → 0% (or 100% if the task reaches 100%), `done` → 100%, explicit set
(only multiples of the +5% step) → 0% (100 if pct=100), `use` restores that
task's stored current-step progress. It is always the % progress of the
current task.txt → next +5% jump (e.g. task at 25% and halfway to 30% →
fuction.txt 50%).
Each task's current-step value is kept in `/var/jb/tmp/av43/within-<taskname>`.
Examples with step 5: task 50% just reached → fuction 0%; 5 real milestones
later (`part +5` ×5) → 25%; midway to 55% (`part +5` ×10) → 50%; 90% of the
way to 55% (`part +5` ×18) → 90%; after `step` task 55% → fuction 0%; task
70% midway to 75% (`part +5` ×10) → 50%; task 100% → 100%.

- **Never hand-write or hand-edit `fuction.txt`** — no table, no units, no
  notes, no template. The script owns the file; any manual edit is a skill
  failure.
- **Invariant (script-enforced): `fuction.txt` = progress (0–100%) of the
  ACTIVE task's current +step increment**, reset to 0% when `step` completes a
  step, 100% when the task is done; it is NOT task % and NOT a floor of task %.
- **Update `fuction.txt` in +5% increments while a unit is in progress
  (mandatory, never wait for the user to complain):** call `part +5` after
  EVERY real sub-progress milestone (0 → 5 → 10 → 15 → ... → 95), e.g. after
  each concrete implementation/verification step; `part <n>` (multiple of 5,
  max 95) sets an absolute value and `part 100` is reserved for `done`. Never
  jump 0% → 50% by typing a big number without the intermediate +5% updates,
  never leave `fuction.txt` at 0% while doing the unit's work, and call `step`
  only once the unit's acceptance check has actually passed. Never use `part`
  to fake completion — task % still advances only via completed planned units.
- **ZERO-FREEZE RULE (mandatory, never repeat the 2026-12-23 mistake):** the
  moment you start or resume real work on the current unfinished unit (first
  concrete action: reading the unit's files/references, writing/editing code,
  running a build/test, or launching a subagent/background job for that unit),
  call `part +5 "<real milestone>"` **before your next tool call or reply**.
  Never do a work session — or delegate a unit to a subagent — while
  `fuction.txt` stays at `0%`. A pure status/question reply that did no unit
  work does not change `fuction.txt`; a turn that did unit work and did not
  finish the unit must end with `fuction.txt` > 0% (or `0%` only if that same
  turn called `step` and started the next unit). If a subagent fails/blocks,
  keep the honest `part` value and use `note` to record the blocker; never
  reset or inflate `fuction.txt` outside the script.
- **Delegation counts as progress at launch:** when handing a unit to a
  subagent/background worker, immediately record the milestone (`part +5
  "subagent launched: <unit>"`). Do not wait silently for it; if it returns
  an error, update `note` with the exact blocker and continue the unit yourself
  from the recorded `fuction.txt` value.
- **Real-percent discipline lives in your calls, not in `fuction.txt`:** plan
  the task's concrete deliverable units up front (each with its acceptance
  check) in your working notes/plan; before a `step`: (1) the unit is a planned
  deliverable, (2) its acceptance check actually passed and evidence is recorded
  (task note / evidence ledger / memory), (3) call `step` once with that
  evidence. Never `step` for reading, planning, status checks, memory edits,
  uncompiled/unverified edits, or a batch of units. If the shown % is higher
  than completed planned units, correct it down immediately with the explicit
  task set (`set-progress.sh <pct> "<reason>"`, active task only), which resets
  `fuction.txt` to 0% for the new step.
- Before every reply audit completed deliverables vs the active task file with
  `status` (and check `fuction.txt` reflects the real current-step progress:
  0% when a step was just recorded, the reported `part` value while a unit is
  in progress, 100% when done). A high-looking percent from non-unit calls is a
  skill failure — correct it.

A stale or skipped task update is a failure. A false percent (task.txt stuck
low then jumping to 100%, or overall 100% while the port is far from complete)
is also a failure.

## 🔴 Failures this skill prevents

- **2026-12-19**: dozens of real work units done while `task.txt` stayed at 1%
  because updates were deferred "until later". Hence: update after EVERY unit.
- **2026-12-21**: `overall.txt` showed 100% while the port was far from done
  because `step` auto-added +2% to overall up to the cap. Hence: overall only
  moves on explicit `overall <pct> "<reason>"`.
- **2026-12-21**: an extra `overall2.txt` track for non-port tasks was added
  and then removed by user request — only `task.txt` + `overall.txt` exist.
- **2026-12-22**: `task.txt` stayed at 11–13% through an entire long task
  (3D visual tuning: many edits, builds, shots) and then `done` jumped it to
  100%. User: "keep it low for long time and jump one time ... make it real %
  no fake %, change it to every +5%". Hence: default step is now **+5%**, and
  `done` **refuses** to jump more than one step to 100% (must be ≥ 95% with the
  default step; backfill missed units with separate `step` calls first).
- **2026-12-22**: user replied "complete" to continue the running Goddess task
  (EV walk lighting) and the assistant called
  `start "Continue active task to completion"`, wiping the 41% task back to
  1%. User: "why reset task.txt when i said complete
  its same task ... no reason to reset it fix skill". Hence: continuation words
  are NEVER a new task — do not call `start`; resume the same task keeping its
  percent. `set-progress.sh start` now **refuses** to reset an unfinished task
  (<100%) unless `--new-task` is passed (tested), so a genuinely new user task
  needs `start --new-task "<task>"`.
- **2026-12-22 (inflated 96% → 15%)**: `task.txt` reached 96% by counting
  investigation tool calls/planning and a helper edit to `WBView.swift` as
  +5 units, while the actual deliverable `MatchUI.swift` was still a 17-line
  stub (no cards/hand/board/HUD/director, no compile, no simulator or device
  run). User: "we worked all day for just 15%?" and "fix skill so its wont show
  wrong number again and make fuction.txt say the % for task.txt to complete
  +5% make no mistake". Hence: percent is planned-deliverable-unit based;
  reading/planning/helper edits are never steps; every task plans concrete
  deliverable units with acceptance evidence and advances one `step` per
  completed unit; any inflated % is corrected immediately.
- **2026-12-22 (fuction.txt)**: user: "still didnt fix fuction.txt it should
  just say % of task.txt every +5% update skill". Earlier the agent had made
  `fuction.txt` a hand-maintained 20-row table that drifted from `task.txt`
  (11% vs 2/20 rows). First fix made it an exact mirror of task.txt %; user
  corrected the meaning (next entry).
- **2026-12-22 (fuction.txt = floor-step checkpoint + one task file per task)**:
  user: "u didnt upderstand what fuction.txt should print its like task.txt in
  50% ... fuction.txt will be 0% if task.txt 50% and its in mid way to get to
  55% fuction.txt will be 50% if task.txt in 90% done to move to next +5% its
  fuction.txt will be 90% update skill and add in skill dont let other task
  overwrite other tasks task.txt make them create there new task file like
  task2.txt task3.txt and go on when task 100% only then they can overwrite".
  First fixed as fuction.txt = floor(active task % / step) × step (superseded
  by the next correction); new tasks allocate the next free file (`task.txt`,
  `task2.txt`, `task3.txt`, ...) and never overwrite an unfinished task; only
  100% task files are reused; `use <n>` resumes a paused task file, `list`
  shows all tasks with active `*`.
- **2026-12-22 (fuction.txt stayed 0% / jumped by typed numbers)**: during
  Goddess unit 6 the assistant left `fuction.txt` at `0%` through the whole
  implementation and then typed `part 50` in one jump; user: "fuction still 0%
  this mean u didnt do any tiny progress ... change fuction % updating from
  +10% to +5%". Fix: `part` now only accepts multiples of 5 and max 95, adds
  relative `part +5`, and the assistant MUST call `part +5` at every real
  sub-progress milestone while a unit is in progress (never wait until reply,
  never jump 0 → 50 in one call).
- **2026-12-22 (fuction.txt = % of the current +5% step, NOT task % — final)**:
  user: "u still didnt understand what fuction.txt should be its present of task
  +5% not task % its like task.txt 70% and mid way to get to 75% its
  fuction.txt should print 50%". Correct meaning: fuction.txt is the percent
  progress WITHIN the current +step increment (0–100%): task just reached 70%
  → 0%; midway to 75% → 50%; 90% of the way → 90%; when the step completes
  (task 75%) it resets to 0%; task 100% → 100%. Implemented `part <0-100>`
  (sets fuction for the active task without changing task %), resets on
  `start`/`step`, 100% on `done`, per-task storage + restore on `use`,
  session-scoped active pointer + lock (concurrent sessions cannot overwrite
  each other's task files).
- **2026-12-23 (fuction frozen at 0% during work — zero-freeze fix)**: during
  Goddess units 6–8 the Settings subagent hit its usage limit and failed, and
  MatchUI reference/API work continued, but `fuction.txt` stayed `0%` for
  several turns and `task.txt` stayed at 25% because no planned unit had
  finished. User: "so why task.txt and fuction.txt didnt update at all fix
  skill make no mistake". Root cause: the assistant treated `fuction.txt` as
  only-update-on-code/test-complete, never called `part +5` at the unit's real
  sub-progress milestones, and did not record the failed subagent via `note`.
  Fix: zero-freeze rule above — call `part +5` at the first concrete unit
  action (including unit reference reading, code edits, build/test, and
  subagent launch), never leave `fuction.txt` at 0% through a work session,
  and record failed subagents/blockers with `note` while keeping the honest
  `fuction` value. `task.txt` remains real: it moves only when a planned unit
  passes acceptance, never to make it look busy.
- **2026-12-23 (shared fuction.txt overwritten by another session)**: the
  single `/var/jb/var/mobile/fuction.txt` is shared across parallel sessions;
  another active task (task3) wrote `0%` over this task's `10%` stored value,
  so `status` appeared frozen even though per-task `within-task.txt` held
  10%. Fix: `status` now compares the shared `fuction.txt` against the active
  task's stored current-step value and prints a warning; the per-reply gate
  must restore any mismatch with `set-progress.sh use <n>` (or `part <stored>`)
  before replying, and parallel sessions must not call `note`/`use` for a
  different task while another session is actively replying on this task.

## Hard STOP triggers — obey mechanically, no judgment calls

1. **User gives a genuinely NEW big/long task/request/change of direction** →
   if the task is big and long (multi-unit work or likely many steps/sessions),
   your VERY FIRST tool call is `start --new-task "<concise task>"` (allocates
   the next free task file — `task.txt` if unused/100%, else `task2.txt`,
   `task3.txt`, … — at 1%; an unfinished task file is NEVER overwritten;
   `overall.txt` untouched). **Small/short/one-off tasks are NOT tracked:** do
   NOT call `start`, `part`, `step`, `note`, or `done`, and do not create or
   update task files / `fuction.txt` — just do the work and reply.
   **NOT a new task — never call `start`:** continuation/resume replies such as
   "complete", "continue", "go on", "finish", "finish it", "resume", "keep
   going", "do it", "ok", "yes", or any message that refers to the running
   task. These are the SAME task: keep the current percent and note, resume
   work on the active task file, and advance it only with `step` after
   completed units. While a unit is in progress report real sub-progress with
   `part <0-100> "<what is done; what remains>"` (fuction.txt), resetting to 0%
   on `step`; use `note` to refresh status before a long operation/reply. If
   the active task file is already 100% but another task file is unfinished and
   the user says "complete"/"continue", resume that unfinished task file with
   `use <n>` (see `list`) — never call `start`. If a session is auto-resuming
   an unfinished task with no new user task, also never call `start`.
   If the user explicitly says "do not update task.txt this turn", that
   explicit freeze instruction wins for that turn only.
2. **After every completed planned deliverable unit** → BEFORE doing anything
   else, call `step "<deliverable unit + acceptance evidence + next unit>"`.
   A work unit is a completed **deliverable unit from the task's written plan**
   (e.g. "DGCardView implemented per flow + typecheck passes", "simulator
   match-entry screenshot verified"), NEVER a tool call.
   - **NOT work units (never call `step` for these alone):** reading/inspecting
     files, exploration/research, planning, updating notes/memory, status
     checks, pure progress commands, or helper/refactor/infrastructure code
     that is not itself a planned deliverable. Uncompiled/unverified edits do
     not complete a unit unless the unit's acceptance check explicitly allows
     that stage.
   - Prep/research/helper work counts only inside its pre-planned capped share
     (≤15% total for implementation tasks; if the task itself is
     research/audit, the report/finding sections with evidence are the planned
     units). Before the main deliverable exists/compiles, % cannot exceed
     completed prep units.
   - Every planned unit names its acceptance check (compile/build rc=0, sim
     screenshot reviewed, device IPA validated, etc.); call `step` only after
     that check passes.
   - If N planned deliverable units complete in one batch, call `step` once per
     unit, one call each, in order. Editing N files is NOT automatically N
     units — the plan defines the units.
   - `status` checks, `task.txt` reads/writes, and pure progress commands are
     not work units and never get a `step`.
3. **The 3-call ceiling**: never defer a completed planned deliverable unit.
   If up to 3 planned units complete in successive tool calls/batches without
   being recorded, STOP and call `step` once per unit before continuing. If 3+
   tool calls were pure inspection/planning/helper work (no completed planned
   unit), do NOT invent a `step` — call `note "<what was inspected/planned;
   next planned unit>"` to refresh status instead. No exceptions for "I'll
   update after this build".
4. **Before any long operation** (build, install, simulator run, CI wait,
   background job) call `step` for each completed planned unit or `note` with
   the next planned unit + expected acceptance check; when the operation
   finishes and its planned acceptance check passes, call `step` for that
   unit. An operation is not a unit by itself unless the plan defined it so.
5. **PRE-PART / PRE-REPLY GATE + PLAN AUDIT (mandatory)**: while working on
   the current step, call `part <0-100>` at real sub-progress milestones
   (e.g. 50% when implementation is done and acceptance testing is next, 90%
   before final verification); before every user-facing message, run
   `sh $S status` and audit the active task file against the planned
   deliverables and actual deliverable evidence (and confirm `fuction.txt`
   reflects the current +step progress: 0% if just started/stepped, the real
   `part` value in progress, 100% when done — never the task %). Any completed
   planned deliverable unit must be reflected with its own `step` (backfill one
   per unit, never combined; each `step` resets fuction to 0%). If the shown %
   is higher than completed_units × step (e.g. inflated by research/helper
   edits), correct it down immediately using the explicit task set
   (`set-progress.sh <pct> "<reason>"`, active task only), then `note` if
   wording changed without a new unit. **Zero-freeze check:** if this turn did
   any work on the active unit (inspection for the unit, code edits, build/test,
   subagent launch) and did not call `step`, `fuction.txt` MUST be > 0% at
   reply time; if it is still 0%, call `part +5 "<real milestone>"` before
   replying. If `status` warns that shared `fuction.txt` differs from the
   active task's stored progress (another session/task overwrote it), restore
   it before replying with `set-progress.sh use <n>` or `part <stored>` (never
   hand-edit). Never reply while the active task file, its `fuction.txt` value,
   or (for port/reconstruction milestones, `overall.txt`) is stale or inflated.
6. **Catch-up rule**: if you catch yourself having skipped updates, do NOT
   hide it. Stop, list the unrecorded units, call `step` once for each unit,
   then continue. Never collapse multiple units into one call.

## Commands — never edit task files, fuction.txt or overall.txt by hand

Use `sh /var/jb/var/mobile/.local/share/opencode/files/scripts/set-progress.sh`
(here `S=/var/jb/var/mobile/.local/share/opencode/files/scripts/set-progress.sh`):

```sh
sh $S start --new-task "<task>" # NEW user task: next free task file (task.txt, task2.txt, ...) at 1%, fuction 0%; never overwrites unfinished tasks; overall untouched
sh $S part  +5 ["<note>"]       # fuction.txt += 5% real sub-progress (0→5→…→95; also part <n> multiple of 5); task % unchanged
sh $S step  "<completed unit + next step>"   # active task +5% default; fuction resets to 0%
sh $S note  "<current status + what is happening now>"  # keeps task % and fuction %
sh $S done  "<final result>"  # active task -> 100%, fuction 100% (requires current >= 100-step; overall untouched)
sh $S use   <n>               # switch active task (1=task.txt, 2=task2.txt, ...) to resume a paused task; restores its fuction %
sh $S list                    # show all task files (* = active)
sh $S overall <pct> "<port/reconstruction overall note>"   # ONLY way overall.txt moves
sh $S status                  # prints active task + overall.txt + fuction.txt
```

| Command | Effect |
|---|---|
| `start --new-task "<task>"` | Allocates the lowest free/100%-complete task file (`task.txt`, then `task2.txt`, then `task3.txt`, …) at `1%`, `fuction.txt` `0%`; **never overwrites an unfinished task file**; `overall.txt` unchanged; continuation replies must never call `start` |
| `part <0-95\|+N> ["<note>"]` | Advances `fuction.txt` in +5% increments at real sub-progress milestones: `part +5` adds 5% (0→5→…→95); `part <n>` sets absolute (multiple of 5, max 95; 100 reserved for `done`); task % unchanged; optional note refresh; refused at task 100% |
| `step "<note>"` | Active task **+5% by default** (or `PROGRESS_STEP=N`); `fuction.txt` resets to `0%` (or `100%` if task reaches 100%); `overall.txt` unchanged |
| `note "<note>"` | Same percent and same `fuction.txt` value, fresh note on the active task file; `overall.txt` unchanged |
| `done "<result>"` | Marks active task `100%` and `fuction.txt` `100%` **only if current ≥ 100 − step** (else fails: backfill first); `overall.txt` unchanged |
| `use <n>` | Switch active task to task number `n` (1=`task.txt`, 2=`task2.txt`, …) or filename; restores that task's `fuction.txt` %; use this to resume a paused task |
| `list` | List all task files with `*` marking the active one |
| `overall <pct> "<note>"` | Explicitly sets `overall.txt` (`overall <pct>% - <note>`) — the ONLY way it changes |
| `status` | Prints the active task file, `overall.txt`, and `fuction.txt` |

Step size: default **+5% per step**. One `step` per completed work unit, never
combine units, never make arbitrary jumps. For genuinely large tasks with many
small units use `PROGRESS_STEP=2` (or `1`) for fine granularity; for genuinely
small tasks (≤ a few units) declare `PROGRESS_STEP=25` (or 10) on that task
and use the same value for `step` and `done`. Keep one step size per task.
The legacy `set-progress.sh <pct> "<note>"` explicit set still works (active task).

Files written: active task file (`task.txt`/`task2.txt`/…), `fuction.txt`
(auto % progress of the current +step increment, never hand-edit),
`overall.txt` (only by `overall`), and `/var/jb/tmp/av43/progress-pct`,
`progress-note`, `overall-pct`, `active-task-<session>` (+ global mirror
`active-task`), `within-<taskname>`. Writes are lock-serialized so concurrent
sessions cannot overwrite another task's file.

## Rule 1 — Every new BIG/LONG task gets its own task file, as the FIRST action

Whenever the user gives you a **genuinely new big/long** task or request (new
multi-unit project, long implementation, port/reconstruction, bug report requiring
substantial work, change of direction), your FIRST tool call must be
`start --new-task "<concise task description>"`.

Small/short/one-off tasks (quick fixes, small edits, simple questions, skill/doc
tweaks) do **not** get a task file and must **not** call `set-progress.sh` or
touch `fuction.txt`/`overall.txt` — just do the work and reply.

This allocates the next free task file (`task.txt` if unused or 100%, else
`task2.txt`, `task3.txt`, …) at `1%`. **It never overwrites an unfinished task
file** — paused tasks stay in their own file until they reach 100%, and only a
100% task file may be reused. Record the active/paused tasks in
`memory/ACTIVE_TASK.md`. It does **not** reset `overall.txt`. Do not inspect
files, run commands, or answer the user before starting the new big/long task.

**Continuations are the same task.** Words like "complete", "continue", "go
on", "finish", "resume", "keep going", "ok", "yes" (or a bare tap/approval)
when a task is already running do NOT start a new task. Your FIRST action is to
resume that task: keep its percent, then `step` after each completed unit. If
the active task file is already 100% but another task file is unfinished, run
`list` and switch to the unfinished one with `use <n>`. Never call `start` for
continuations.

## Rule 2 — Real percent: progress advances by one step per work unit

- Default: each `step` advances **the active task file only** by **+5%** (cap
  100), or by the `PROGRESS_STEP` value set consistently for that task.
  `overall.txt` is NOT touched by `step`, `start`, `note`, `part`, `use` or
  `done`. `fuction.txt` = % progress of the current +step increment: 0% after
  `start`/`step`, set by `part`, 100% on `done`, restored per task by `use`.
- **Never combine multiple work units into one `step`**, and never hand-edit
  the files. One completed work unit = one `step` call. That keeps the percent
  moving visibly (about +5% per unit) instead of freezing for a long time.
- **No fake finish**: `done` fails when current percent is more than one step
  below 100 (e.g. below 95% with the +5% default). If you reach the end while
  low, that means units were not recorded — backfill them one `step` each
  (catch-up rule), then call `done`. Never bump `PROGRESS_STEP` just to bypass
  the guard on a big task.
- Use `note "<current state + next step>"` to refresh wording without a new
  unit, especially before a long operation or reply.
- Use `done "<result>"` only when the deliverable is truly finished and
  validated. If blocked, stay at the honest current percent and put the exact
  blocker + next command in the note (never mark a blocked task done).
- For port/reconstruction tasks, update `overall.txt` only at real milestones
  with `overall <pct> "<reason>"` (and when the value becomes wrong). Never
  for non-port tasks.

## Overall percent (port/reconstruction only, milestone-based)

`overall.txt` answers "how much of the port/reconstruction's original scope is
really done?", not "how many steps did I run?".

- Estimate from the original application's full scope vs what is actually
  reconstructed and verified (use the `faithful-reconstruction` evidence
  ledger). List the major feature areas, mark each verified / partial /
  missing, and set the percent to match. Simplifications, stand-ins,
  placeholders, missing assets and untested paths count as missing.
- Set it with `overall <pct> "<short breakdown>"` whenever a real milestone is
  reached or the value is wrong. Review it at every milestone and before
  reporting status on the port.
- **100% is only allowed when the Definition of Done is met**: every feature
  evidence-backed, implemented, tested against the original, no placeholders,
  no simplified approximations, and delivered. The script prints a warning at
  100%; if you cannot list why it is truly complete, do not set it.
- If the number is unknown, keep it conservative and say so in the note.
  Never let it drift up because tasks finished.
- Non-port work never changes `overall.txt`.

## Rule 3 — Session start (big/long tracked tasks only)

1. Read `/var/jb/var/mobile/overall.txt`, the active task file (via
   `set-progress.sh status` / `list`, or `/var/jb/var/mobile/task*.txt`), and
   `memory/ACTIVE_TASK.md`.
2. For big/long tasks: if the user has given a new big/long task in this
   session, Rule 1 wins: `start` it immediately (new `taskN.txt`, never
   overwrites unfinished tasks). If the user's request is small/short, do NOT
   create a task file or call `set-progress.sh` — just do it.
3. Otherwise, for existing big/long task files: if the active task is below
   `100%` (including when the user just says "complete", "continue", "finish",
   "resume", "go on"), immediately resume that same task and update progress
   with `note` or `step` as your first action (do not wait for the user to
   repeat it, and do NOT call `start`). If the active task is already 100% but
   another task file is unfinished, switch to it with `use <n>` and resume. Do
   not reset `overall.txt` when resuming.

## Rule 4 — Before long operations and before every reply

Before launching a build/CI wait/background job **and** right before any
message to the user, make sure `task.txt` (and `overall.txt` for port
milestones) reflects the latest completed unit and the next step. Run the
PRE-REPLY GATE above. Never leave them describing an earlier stage.

## Rule 5 — Mirror milestones to memory

At milestones and before ending a session, update
`memory/ACTIVE_TASK.md` and the relevant `memory/projects/<name>/status.md`
with current state, percent, run IDs, and the exact next command. Memory/
notes/status updates are **not** a separate work unit — never call `step` for
them; fold them into the `note` or the milestone/unit they describe. Never
write tokens/passwords/secrets into memory files.

## Rule 6 — Anti-patterns (never do these)

- ❌ Creating a task file, `fuction.txt` entry, or calling `start`/`part`/`step`/`note`/`done`
  for a small/short/one-off task (quick fix, small edit, simple request, skill/doc
  tweak). → Those files are only for big, long, multi-step tasks; just do the work.
- ❌ "I'll bump task.txt once this batch is done." → Update after EACH unit.
- ❌ Working on the current unit (reading its references, editing code, running
  builds/tests, or launching a subagent) while `fuction.txt` stays at `0%` →
  call `part +5` at the first concrete unit milestone and keep advancing it.
  Never confuse `fuction.txt` with `task.txt`: `task.txt` moves only on a
  completed unit; `fuction.txt` must show real progress inside the current +5%
  step. A failed subagent/blocker gets `note`, not a fake `step`.
- ❌ Research / reading / planning / helper edit / memory edit / status check
  counted as a `step`. → Only a completed planned deliverable unit with passed
  acceptance evidence gets a `step`.
- ❌ Letting `fuction.txt` equal the raw task % (or a floor of it) or
  hand-editing it. → `fuction.txt` = % progress within the current +step
  increment: task 70% just reached → 0%; midway to 75% → `part 50` → 50%;
  90% of the way → 90%; step completes (task 75%) → resets 0%; task 100% → 100%.
  Never hand-edit it; use `part <0-100>`.
- ❌ Letting a new task overwrite an unfinished task file (`task.txt`). → New
  tasks get the next free file (`task2.txt`, `task3.txt`, …); only 100% task
  files may be reused. Resume paused tasks with `use <n>`. Parallel sessions
  get session-scoped active pointers + lock so they cannot hijack each other.
- ❌ 3+ tool-call batches of research/helper work with no completed planned
  unit then calling `step`. → Call `note` instead.
- ❌ One `step` call to cover 5 completed units. → Five separate `step` calls.
- ❌ task.txt sitting at 11% through a long task then jumping to 100% on
  `done`. → `done` now fails; backfill each unit first.
- ❌ Creating/using extra overall files (e.g. `overall2.txt`). → Task progress
  lives in `taskN.txt` files + `fuction.txt`; only `overall.txt` for
  ports/reconstructions.
- ❌ Letting a non-port task (fix, CI, skill edit, general request) touch
  `overall.txt`. → It never moves for those.
- ❌ Expecting `step`/`done`/`start` to advance `overall.txt`. → They never do;
  only `overall <pct> "<reason>"`.
- ❌ `overall 100%` while features are simplified, placeholders, missing assets
  or untested. → Only 100% when the Definition of Done is fully met.
- ❌ Resetting `overall.txt` to 1% when a new task starts. → Only the new task
  file starts at 1%; `overall.txt` continues on its own.
- ❌ Replying first, planning to update progress after. → PRE-REPLY GATE first.
- ❌ Writing "I forgot" as an excuse. → Follow the triggers mechanically.

## Example

```sh
S=/var/jb/var/mobile/.local/share/opencode/files/scripts/set-progress.sh
# fuction.txt is auto-written (% of current +5% step) — never hand-edit it
sh $S start --new-task "Fix downgrade crash in app X"   # task.txt=1%, fuction.txt=0% (or task2.txt if task.txt unfinished)
sh $S part +5 "plan/read done"                                  # task=1%, fuction=5%
sh $S part +5 "crash repro traced"                              # task=1%, fuction=10%
# ... part +5 after every real milestone (15,20,...,50) ...
sh $S part +5 "patch drafted; build running"                    # task=1%, fuction=50%
# ... part +5 up to 95 right before final verification ...
sh $S step "Fixed crash: null check in auth.js + simulator repro starts clean"  # 6% (unit 1 DONE), fuction=0% (new 5% step)
sh $S part +5 "regression suite running"                                        # task=6%, fuction=5%
sh $S step "Regression: sign-in flow completed in simulator + build rc=0"       # 11% (unit 2 DONE), fuction=0%
# ... one part-updated and one step per completed planned unit ...
sh $S done "Fix verified: crash gone; all plan units DONE"                      # only once >= 95%, fuction=100%

# New task while another is unfinished -> new task file, old task preserved:
sh $S start --new-task "Update opencode"                # creates task2.txt (fuction=0%), task.txt stays 11%
sh $S use 1                                             # resume task.txt later (fuction restored for it)

# Port / reconstruction task (Madeira/MDRG/Goddess/DG64...): taskN.txt + explicit overall
sh $S start --new-task "Madeira: fix keychain + store login"
sh $S step "Keychain entitlements patched + CI build passes"     # unit DONE
sh $S overall 60 "Madeira port: stores list games; keychain fix awaiting device test; DXMT tuning partial"
# ... record every DONE unit one step at a time ...
sh $S done "Keychain fixed; stores sign in and list games"
# overall.txt stays at 60% (tasks ending do NOT raise it)
```

File contents (`fuction.txt` is written automatically; never hand-edit):

```md
task.txt / task2.txt / ...: <pct>% - <task note>     (one file per task; never overwrite unfinished)
fuction.txt:                <0-100>% progress of the current +step increment (NOT task %; 0% just reached a step,
                            e.g. task 70% midway to 75% -> 50%, 90% of the way -> 90%, step->75% resets 0%, task 100% -> 100%)
overall.txt:                overall <pct>% - <port overall note>   (ports/reconstructions only)
```

Base directory for this skill: /var/jb/var/mobile/.config/opencode/skills/task-progress
Relative paths in this skill (e.g., scripts/, reference/) are relative to this base directory.
