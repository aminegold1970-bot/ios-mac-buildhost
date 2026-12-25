# Drunken Goddess Port — Messages to Give Each Agent (copy one block per agent)

Each block below is exactly what to tell that agent (the same text is also in `agentN.md`).

---

Agent 1 — Unit U13: Match round end / growth / result (Drunken Goddess native iPhone port v1.2)

You are Agent 1 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U13_round_end_growth_result.md
4. The skills in skills/ — at least faithful-reconstruction, ios-port-playbook, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 13), v12-inventory.md, evidence-ledger.md

Your task in short: audit and complete the match round-end, growth and result flow in Sources/MatchUI.swift (round end/result ~lines 1620-2010, growth(), MatchGrowthBox, WB_GameOver_Gauge/_StatusUp, WB_LevelUpOk, retry/next/title callbacks), Sources/Rules.swift (end_turn, result, apply_xp, level/lives/coins progression) and Sources/MatchFlowUI.swift glue. Verify win/lose rounds, XP/level/lives/coins updates, widget states, result buttons wired back to Flow callbacks, and edge cases (max level, lives 0, over). Fix concrete gaps with minimal edits in these areas only; do NOT touch GameMenu (U14), trick-card effect math (U10), hand widget layout (U9), or Flow.swift unless a local minimal callback bug fix is required (record it).

Workspace: your assigned copy of the port (Sources/, Info.plist, build.sh, package.sh, Resources/). Check for any existing partial work/report (A03_ROUND_END.md) from the earlier interrupted attempt before redoing work. A03 was rate-limited on 2026-12-24 ~18:56 UTC.

Verify: xcrun swiftc -parse Sources/*.swift must be clean; optionally sh build.sh simulator if it works (record pre-existing build errors if blocked).

Deliverable: write A03_ROUND_END.md in your workspace root containing: audit summary with file:line, changes made (file:line + why), real verification commands/results, remaining gaps. Save/update it as you go so work survives interruptions. Finish with a concise summary message.

Rules recap: work only inside your workspace; never touch other agents' dirs or phone /var/jb paths; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).

---

Agent 2 — Unit U14: 1.0.1 Game menu / WB_GameMenu pause overlay (Drunken Goddess native iPhone port v1.2)

You are Agent 2 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U14_game_menu_pause.md
4. The skills in skills/ — at least faithful-reconstruction, ios-port-playbook, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 14), v12-inventory.md, v12-delta-evidence.md

Your task in short: implement the 1.0.1 Game menu on Drunken Deception in Sources/MatchUI.swift. Wire GameMenuOpenButton (MENU) to the WB_GameMenu pause overlay during match phases (including while the Drunken Deception card screen is active); pause match timers, world sprites, tweens and HUD while open; support Settings / Title (with confirm QuitDialogue) / Back; closing must return to the exact same card/match state and resume paused timers in order. Use Resources/wb/WB_GameMenu.json, WB_GameMenu_QuitDialogue.json, WB_GameMenu_SoulButton.json; wire Title/Back/Settings to real Flow/StageVC or SettingsUI behavior where available. Pitfall: BarStageView subclasses MTKView which already has a `paused` property — avoid a conflicting stored property (use e.g. menuPaused or the inherited property). Do NOT touch card effect math (U10), round-end growth (U13), hand widget layout (U9), or Flow.swift unless a local minimal callback fix is required (record it).

Workspace: your assigned copy of the port (Sources/, Info.plist, build.sh, package.sh, Resources/). Check for any existing partial work/report (A04_GAMEMENU.md) from the earlier interrupted attempt before redoing work. U14 is the current task4 lead item; A04 was rate-limited on 2026-12-24 ~18:56 UTC.

Verify: xcrun swiftc -parse Sources/*.swift must be clean; optionally sh build.sh simulator if it works (record pre-existing build errors if blocked).

Deliverable: write A04_GAMEMENU.md in your workspace root containing: what was implemented (file:line), exact changes + rationale including pause/resume timer handling, real verification commands/results, remaining gaps. Save/update it as you go so work survives interruptions. Finish with a concise summary message.

Rules recap: work only inside your workspace; never touch other agents' dirs or phone /var/jb paths; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).

---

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

---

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

---

Agent 5 — Unit U18: Device build + package + fetch (Drunken Goddess native iPhone port v1.2)

You are Agent 5 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U18_device_build_package.md
4. The skills in skills/ — at least faithful-reconstruction, ios-port-playbook, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 18), release_notes.md, validate_ipa.sh

Your task in short: on the FULL Mac build workspace (/Users/runner/gd/native2-style) with complete Resources/ synced from /var/jb/tmp/goddess/native/Resources (bar, data, fonts, frames, img, text, wb) and accepted U13/U14 sources merged, build the v1.2 device app and deliver the single canonical IPA to the phone:
1. Confirm Info.plist version 1.0.2 / bundle com.pukey.drunkengoddessreflux and full Resources present.
2. Run `sh build.sh device` → must print `built build/device/DrunkenGoddess.app` and exit 0 (arm64, iOS 16.0, ad-hoc codesign).
3. Run `sh package.sh DrunkenGoddess.ipa` → exit 0; prints path/size/sha256.
4. Fetch the IPA to phone canonical path /var/jb/tmp/dg/DrunkenGoddess.ipa (replace atomically; existing helpers: /var/jb/tmp/goddess/getipa3.sh or base64 over macssh). Verify unzip -t before/after transfer.
5. Record size, sha256, mtime on phone. Keep exactly ONE IPA under /var/jb/tmp/dg/ (no alias/duplicate names). Never create GitHub repos or upload artifacts without permission. Never tell the user to reinstall an old IPA.

Verify: real exit codes + command output; `unzip -t` valid; phone-side size + sha256 (use python hashlib on phone) match remote; only one IPA in /var/jb/tmp/dg/.

Deliverable: write U18_DEVICE_BUILD.md in the workspace root: commands run + real output/exit status (build tail, package output), canonical IPA path/size/sha256/entry count, warnings/errors and handling, confirmation only one IPA exists. Save/update it as you go. Finish with a concise summary message.

Rules recap: work only inside your workspace/build dir and the stated sync/fetch paths; never touch other agents' dirs; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).

---

Agent 6 — Unit U19: IPA validation (Drunken Goddess native iPhone port v1.2)

You are Agent 6 working on the Drunken Goddess Reflux native iPhone port (v1.2 update).

Before doing anything, read in this order:
1. AGENTS.md (rules)
2. SESSION_CONTEXT.md (project snapshot, unit status, environment, known gaps)
3. Your task file: tasks/U19_ipa_validation.md
4. The skills in skills/ — at least faithful-reconstruction, session-continuity, task-progress (rules only), user-instructions-first
5. Relevant context/: v12-unit-plan.md (row 19), validate_ipa.sh

Your task in short: validate the delivered canonical IPA /var/jb/tmp/dg/DrunkenGoddess.ipa (produced by U18):
1. Single IPA policy: list /var/jb/tmp/dg/ — exactly one IPA (DrunkenGoddess.ipa), no duplicate/alias IPAs; record size, sha256 (python hashlib on phone), mtime.
2. Zip integrity: unzip -t clean; entry count; head of unzip -l.
3. Bundle identity from Payload/DrunkenGoddess.app/Info.plist (unzip -p + plistlib): CFBundleIdentifier = com.pukey.drunkengoddessreflux, CFBundleShortVersionString = 1.0.2, CFBundleVersion expected, MinimumOSVersion = 16.0, platform/UIDeviceFamily keys.
4. Architecture: main binary Payload/DrunkenGoddess.app/DrunkenGoddess is arm64 Mach-O device binary (not simulator).
5. Resources present/updated: app Resources/ dirs wb, text, data, fonts, img, bar, frames with expected files; check v1.2 markers (WB_Setting rows, SYS_VERSION_000 = Ver.1.0.2 / zh-Hant 1.2 strings, WB_GameMenu files, HardModifiers in code) where inspectable.
6. Codesign: ad-hoc signature present (codesign -dv comparable on Mac, or ldid/Mach-O inspection on phone) — state what tool verified what.
7. Run the provided validator (read context/validate_ipa.sh first for its args/requirements): sh context/validate_ipa.sh /var/jb/tmp/dg/DrunkenGoddess.ipa → report PASS/FAIL lines.
8. Record every command + raw result; disclose anything not checkable on phone.

Deliverable: write U19_IPA_VALIDATION.md in the workspace root: IPA path/size/sha256/entry count; table of checks with PASS/FAIL + evidence; disclosures (checks not run/why). Save/update it as you go. Finish with a concise summary message.

Rules recap: work only in your workspace and the stated read-only IPA path; never touch other agents' dirs; do NOT edit task-progress files (task*.txt, fuction.txt, overall.txt) or call set-progress.sh; never create GitHub repos, push remotes, upload anything or install software without permission; never put secrets/tokens in files; be honest and evidence-backed (no fabricated output; separate verified / partial / unknown).

---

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

