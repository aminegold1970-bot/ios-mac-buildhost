# Task U20 — Final audit + delivery (Drunken Goddess native iPhone port v1.2)

- **Unit:** U20 (of 20; final +5% of task4)
- **Role:** MAIN AGENT ONLY (orchestrator) — agents must NOT touch task-progress files
- **Report file:** `U20_FINAL_AUDIT.md` (workspace/memory), plus updates to project memory

## Goal
Close out the v1.2 update:

1. **Verify all units U1–U19** are accepted with evidence (no pending row without an explicit
   disclosure). Audit the DONE rows against `/var/jb/var/mobile/task4.txt`:
   - `set-progress.sh status` / `list` — confirm task4 percentage == number of accepted units × 5%;
   - backfill any missing `step` calls with separate calls (never batch units); lower inflated
     percent immediately if a unit is not actually done.
2. **Update project memory:**
   - `memory/projects/Goddess/status.md` — final v1.2 state, deliveries, known gaps;
   - `memory/projects/Goddess/evidence-ledger.md` — updated evidence/disclosures for v1.2;
   - `memory/projects/Goddess/v12-unit-plan.md` — mark all rows DONE with evidence, or
     explicitly disclose what is not.
3. **Update `overall.txt`** only via explicit milestone call
   (`set-progress.sh overall <pct> "<note>"`) if a real overall milestone was reached;
   task steps never move overall.
4. **Final delivery summary** for the user:
   - canonical IPA path + size + sha256 + version,
   - what changed in v1.2 (settings 1.0.1, pause menu, View Hand, HardModifiers, text/version),
   - verification evidence (sim shots/logs, validator pass),
   - remaining gaps/disclosures (original 3D approximations, missing assets, truncated
     `Bar_Souls.json`, out-of-scope features),
   - one IPA only under `/var/jb/tmp/dg/`.
5. Finish with `set-progress.sh done "<result>"` only when everything is truly validated, and
   record final status in memory (`ACTIVE_TASK.md` / project notes as appropriate).

## Acceptance check (unit U20)
- Ledger/status updated with disclosures;
- `set-progress.sh status` audited and consistent (task4 % == accepted units);
- single canonical IPA exists and is the validated build.
