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
