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
