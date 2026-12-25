Agent 3 — Unit U16: Simulator verification I — settings + 1.0.1 options (Drunken Goddess native iPhone port v1.2)

You are Agent 3 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U16_sim_verify_settings.md
4. The skills in skills/ — at least faithful-reconstruction, ios-port-playbook, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 16), v12-settings-ui-notes.md, v12-inventory.md

Your task in short: on the FULL Mac build workspace with complete Resources/ and Xcode simulator, verify the Settings screen and the new 1.0.1 options end to end: open from Title Button_Setting, WB_Setting tabs Basic/Sound/Language and rows including Row_SpecialScreenEffect, Row_SearchFieldOfView (70–110 default 80), Row_SearchMoveSpeed (50–130% step 10 default 100), Row_LookSensitivity (default 3), volume rows; toggle SpecialEffect, adjust FOV/Speed/Sensitivity and Invert; Defaults restores, Decide saves/persists and disables when clean, dirty Back shows WB_Setting_Confirm (No discards / Yes applies), clean Back returns to Title; language grid (15 languages) applies/persists; new settings actually change gameplay (Special Effect OFF suppresses match/bar effects, FOV drives walk camera, Speed scales walk speed, LookSensitivity used by look controls); no crashes or dg.log errors; screenshots reviewed show real rendered UI. If bugs found: minimal fixes in relevant source, rebuild, re-run, re-shoot, record exact file:line changes.

Workspace: FULL build workspace (/Users/runner/gd/native2-style) with full Resources/ (bar, data, fonts, frames, img, text, wb) and simulator/Xcode. This cannot be done in a minimal source copy. Existing helpers from previous runs: v12uitest.sh (e.g. `v12uitest.sh settings 6 8` → previous result V12UITEST SUMMARY PASS 30/30 PASS), shot78.sh, v12walktest.sh, fetchshot.sh, simrun.sh.

Verify: xcrun swiftc -parse Sources/*.swift clean before/after source edits; real simulator runs/screenshots.

Deliverable: write U16_SIM_SETTINGS_VERIFY.md in the workspace root: environment (host, simulator device/iOS), checklist of every check with PASS/FAIL and evidence (screenshot paths, log lines), bugs found + fixes (file:line) + re-verification, remaining gaps. Save/update it as you go. Finish with a concise summary message.

Rules recap: work only inside your workspace; never touch other agents' dirs or phone /var/jb paths; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).
