Agent 7 — Unit U20: Final audit + delivery (Drunken Goddess native iPhone port v1.2) — MAIN AGENT ONLY

You are Agent 7, the main orchestrator agent, working on the Drunken Goddess Reflux native iPhone port (v1.2 update). Do NOT delegate this unit to a worker agent — only the main agent may touch task-progress files and final memory.

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U20_final_audit_delivery.md
4. The skills in skills/ — especially task-progress, session-continuity, faithful-reconstruction, user-instructions-first
5. Relevant context/: v12-unit-plan.md, status.md, evidence-ledger.md

Your task in short: close out the v1.2 update after U1–U19:
1. Verify every unit U1–U19 is accepted with evidence (no pending row without explicit disclosure). Audit DONE rows against /var/jb/var/mobile/task4.txt using `set-progress.sh status` / `list`: task4 % must equal accepted units × 5%. Backfill missing units with separate `step` calls (never batch units); lower inflated % immediately if a unit is not actually done; `note` between steps and `part +5` for sub-progress if a unit is in progress.
2. Update project memory: memory/projects/Goddess/status.md (final v1.2 state, deliveries, gaps), memory/projects/Goddess/evidence-ledger.md (v1.2 evidence/disclosures), memory/projects/Goddess/v12-unit-plan.md (mark rows DONE with evidence or disclose not done).
3. Update /var/jb/var/mobile/overall.txt ONLY via explicit `set-progress.sh overall <pct> "<note>"` if a real overall milestone was reached (task steps never move overall).
4. Final delivery summary for the user: canonical IPA path + size + sha256 + version, what changed in v1.2 (1.0.1 settings, pause menu, View Hand, 1.0.2 HardModifiers, text/version), verification evidence (sim shots/logs, validator PASS), remaining gaps/disclosures (original 3D approximations, missing assets, truncated Bar_Souls.json, out-of-scope features), and that only ONE IPA exists under /var/jb/tmp/dg/.
5. Call `set-progress.sh done "<result>"` only when everything is truly validated; record final status in memory (ACTIVE_TASK.md / project notes as appropriate).

Deliverable: U20_FINAL_AUDIT.md (workspace/memory) plus the memory updates and final user summary. Be honest: disclose every unverified item.

Rules recap: do NOT let worker agents edit task*.txt / fuction.txt / overall.txt; never create GitHub repos, push remotes, upload anything or install software without permission; never write secrets/tokens in memory/files; work strictly under /var/jb; report honestly.
