# Task U17 — Simulator verification II: match end-to-end (Drunken Goddess native iPhone port v1.2)

- **Unit:** U17 (of 20; +5% of task4)
- **Role:** verification agent (full Mac build host)
- **Report file:** `U17_SIM_MATCH_E2E.md` (workspace root)
- **Workspace:** FULL build workspace (`/Users/runner/gd/native2`-style) with complete `Resources/`
  and simulator/Xcode available.

First read `AGENTS.md`, `SESSION_CONTEXT.md`, the skills, and `context/v12-unit-plan.md` row 17,
`v12-inventory.md`, `v12-delta-evidence.md`.

## Goal
Verify the **full match end-to-end** on the iOS simulator, review screenshots, fix concrete bugs
found, and re-verify. Cover the chain:

start of match → bottle tray (Lock In / Change reroll) → glass pick UI (`MatchWorldView
glassAtPoint`) → TakeGlass/shuffle → drink/cheers → hand cards (`WB_MainGame_BeforeStart_V2` /
`WB_MainGame_SkillCard`) → trick card use (CHECK, TWOHAND, COOLOFF, BLESSING, BELL, BREAK, DOPING,
HEAVENHELL coin flip, PUKEYKISS, RESET where reachable) → FamRule deception (`WB_Choise` /
SuggestFamRule) + 1.0.1 View Hand → MENU pause (`WB_GameMenu`, U14) → round end / win or lose /
level-up result (U13) → result buttons (retry/next/title).

Check concretely:
- Every screen renders the intended WB/HUD widgets (no black/blank screens, no stale overlays,
  no missing labels).
- All transitions/buttons work; menu/back returns to the same state; timed reactions complete
  (no stuck animation/timer state).
- Match state trace matches `Rules.swift` expectations (coins, lives, XP, round/rule changes,
  drinks/glasses, bonus totals, level progression).
- `dg.log` shows no crash/errors; take screenshots at each key beat and inspect them.

If bugs are found: minimal fixes in the responsible source file, rebuild, re-run, and record
exact changes (file:line) + re-verification. Do not paper over failures or fabricate shots.

## Acceptance check (unit U17)
- End-to-end sim run completes with screenshots reviewed at all key beats;
- No crash/log errors; fixes re-verified.

## Verification tools (full host)
- Build/run simulator scripts used previously on the Mac full copy:
  `sh build.sh simulator`, `v12matchtest.sh`, `simrun.sh`, `fetchshot.sh`,
  `v12uitest.sh`, debug env hooks (`DG_SCREEN`, `DG_LOG`, `DG_INSTANT`, `DG_TESTTAP`, etc.).
- `xcrun swiftc -parse Sources/*.swift` after source edits.
- Compare visuals against original reference frames where relevant (`/var/jb/tmp/goddess/vr/`,
  `refshots/`; note reference frames are on phone — copy needed ones to Mac if required).

## Deliverable: `U17_SIM_MATCH_E2E.md`
1. Environment (host, simulator device/iOS, build command).
2. Step-by-step E2E trace with PASS/FAIL evidence (screenshots paths/names, `dg.log` lines).
3. Bugs found + fixes (file:line) + re-verification results.
4. Remaining gaps / anything unreachable in sim.

## Current state note
U9–U12/U14/U13 changes are recent — this is the fresh full match pass after them. Historical
shots: `u11b_*`, `u11c_*`, `u11e_res.png`, `u12*` in `/var/jb/tmp/goddess/`; old scripts named
`v12matchtest.sh` / `m8i.png`. Save the report incrementally.
