# Task U14 — 1.0.1 Game menu / WB_GameMenu pause overlay (Drunken Goddess native iPhone port v1.2)

- **Unit:** U14 (of 20; +5% of task4)
- **Agent role:** A04
- **Report file:** `A04_GAMEMENU.md` (workspace root)
- **Workspace type:** source copy (minimal is fine; `Resources/wb` must be present)

First read `AGENTS.md`, `SESSION_CONTEXT.md`, the skills, and the relevant `context/` files
(`v12-unit-plan.md` row 14, `v12-inventory.md`, `v12-delta-evidence.md`).

## Goal
Implement the **1.0.1 Game menu** on Drunken Deception in `Sources/MatchUI.swift`:
- Wire `GameMenuOpenButton` (MENU) to the `WB_GameMenu` pause overlay during match phases
  (including while the Drunken Deception card screen is active).
- Pause match timers, world sprites, tweens and HUD while the menu is open.
- Support **Settings** / **Title** (with confirm `QuitDialogue`) / **Back**.
- Closing the menu must return to the exact same card/match state and resume paused timers in
  the right order.

Use:
- `Resources/wb/WB_GameMenu.json`
- `Resources/wb/WB_GameMenu_QuitDialogue.json`
- `Resources/wb/WB_GameMenu_SoulButton.json`
- Wire Title/Back/Settings to real Flow/StageVC or SettingsUI behavior where available.

Pitfall: `BarStageView` subclasses `MTKView`, which already has a `paused` property — if you pause
the bar stage, avoid a conflicting stored property (use a distinct name such as `menuPaused` or
the inherited property appropriately).

Fix concrete gaps with minimal edits in these areas only. Do **not** touch card effect math
(U10), round-end growth (U13), hand widget layout (U9), or `Flow.swift` unless an actual
callback bug requires a local minimal patch (record it).

## Acceptance check (unit U14)
- Compiles cleanly; simulator screenshot of `WB_GameMenu` over the deception card screen;
- Closing returns to the same card state (no state loss / timer corruption).

## Verification
- `xcrun swiftc -parse Sources/*.swift` → clean output (required).
- Optionally `sh build.sh simulator` if it works; otherwise record the exact pre-existing
  build error and mark simulator verification pending on the full host.

## Deliverable: `A04_GAMEMENU.md`
1. What was implemented / audited (file:line).
2. Exact changes (file:line + rationale), including pause/resume timer handling.
3. Verification commands + real results.
4. Remaining gaps / disclosures.
5. Finish with a concise summary message. Save the report early and update it as you go.

## Current state note
U14 is the current task4 lead item ("U14: implementing WB_GameMenu/TrickList in MatchUI.swift").
A04 was interrupted by provider free-limit errors on 2026-12-24 ~18:56 UTC; partial edits may
exist in the previous workspace. First check for an existing `A04_GAMEMENU.md` and review the
current `MatchUI.swift` state before redoing work.
