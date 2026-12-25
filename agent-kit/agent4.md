Agent 4 — Unit U17: Simulator verification II — match end-to-end (Drunken Goddess native iPhone port v1.2)

You are Agent 4 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U17_sim_verify_match_e2e.md
4. The skills in skills/ — at least faithful-reconstruction, ios-port-playbook, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 17), v12-inventory.md, v12-delta-evidence.md

Your task in short: on the FULL Mac build workspace with complete Resources/ and Xcode simulator, verify the full match end-to-end: match start → bottle tray (Lock In / Change reroll) → glass pick UI (MatchWorldView glassAtPoint) → TakeGlass/shuffle → drink/cheers → hand cards → trick card use (CHECK, TWOHAND, COOLOFF, BLESSING, BELL, BREAK, DOPING, HEAVENHELL coin flip, PUKEYKISS, RESET where reachable) → FamRule deception (WB_Choise / SuggestFamRule) + 1.0.1 View Hand → MENU pause (WB_GameMenu, U14) → round end / win-lose / level-up result (U13) → result buttons (retry/next/title). Check every screen renders intended WB/HUD widgets (no black/blank/stale overlays/missing labels), all transitions/buttons work, back returns to same state, timed reactions complete, state trace matches Rules.swift expectations (coins, lives, XP, round/rule changes, drinks/glasses, bonus totals, level progression), dg.log has no crash/errors; take and inspect screenshots at each key beat. If bugs found: minimal fixes in the responsible source, rebuild, re-run, record exact file:line changes + re-verification; never fabricate shots.

Workspace: FULL build workspace (/Users/runner/gd/native2-style) with full Resources/ and simulator/Xcode. Existing helpers from previous runs: v12matchtest.sh, simrun.sh, fetchshot.sh, v12uitest.sh; debug hooks (DG_SCREEN, DG_LOG, DG_INSTANT, DG_TESTTAP, etc.). Reference frames live on phone (/var/jb/tmp/goddess/vr, refshots) — copy needed ones to Mac if required.

Verify: xcrun swiftc -parse Sources/*.swift after source edits; real simulator runs/screenshots/logs.

Deliverable: write U17_SIM_MATCH_E2E.md in the workspace root: environment, step-by-step E2E trace with PASS/FAIL evidence (screenshot names/paths, dg.log lines), bugs found + fixes (file:line) + re-verification, remaining gaps/unreachable items. Save/update it as you go. Finish with a concise summary message.

Rules recap: work only inside your workspace; never touch other agents' dirs or phone /var/jb paths; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).
