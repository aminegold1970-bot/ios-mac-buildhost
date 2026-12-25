# Task U13 — Match round end / growth / result (Drunken Goddess native iPhone port v1.2)

- **Unit:** U13 (of 20; +5% of task4)
- **Agent role:** A03
- **Report file:** `A03_ROUND_END.md` (workspace root)
- **Workspace type:** source copy (minimal is fine: `Sources/`, `Resources/wb`, `Resources/text`)

First read `AGENTS.md`, `SESSION_CONTEXT.md`, the skills, and the relevant `context/` files
(`v12-unit-plan.md` row 13, `v12-inventory.md`, `evidence-ledger.md`).

## Goal
Audit and complete the match **round-end, growth and result** flow so it is correct and
wired back into Flow.

Likely files/areas:
- `Sources/MatchUI.swift` — round end/result code (around lines ~1620–2010): `growth()`,
  `MatchGrowthBox`, `WB_GameOver_Gauge` / `_StatusUp`, `WB_LevelUpOk`, retry/next/title
  callbacks.
- `Sources/Rules.swift` — `end_turn`, `result`, `apply_xp`, XP/level/lives/coins progression.
- `Sources/MatchFlowUI.swift` — glue between match UI and Flow.

Check concretely:
- Win/lose round handling, end-of-match over/lives-0 path, max-level clamp.
- Level progression: XP gain, `apply_xp`, lives/coins updates, persistence if applicable.
- Widget states: `WB_GameOver_Gauge`, `WB_GameOver_StatusUp`, `WB_LevelUpOk` visibility/content
  and transitions.
- Result buttons (retry / next / title) wiring to real Flow callbacks; callback retention
  (strong capture), no dead ends, no double-fire.
- Any edge cases, missing state resets, or stale timers when returning to match/title.

Fix concrete gaps with minimal edits only in these areas. Do **not** touch GameMenu (U14),
trick-card effect math (U10), hand widget layout (U9), or `Flow.swift` unless an actual
callback bug requires a local minimal patch (record it explicitly).

## Acceptance check (unit U13)
- Compiles cleanly; simulator screenshots of round/level result views (if full build possible);
- Trace/log confirms XP/level/lives/coins update as expected and result buttons navigate
  correctly.

## Verification
- `xcrun swiftc -parse Sources/*.swift` → clean output (required).
- Optionally `sh build.sh simulator` if the workspace works; otherwise record the exact
  pre-existing build error and say simulator verification is pending on the full host.

## Deliverable: `A03_ROUND_END.md`
1. Audit summary (what was reviewed, file:line).
2. Changes made (file:line + what/why) or "no change needed".
3. Verification commands + results (paste real output).
4. Remaining gaps / disclosures (sample-shots not run, etc.).
5. Finish with a concise summary message. Save the report early and update it as you go so work
   survives interruptions.

## Current state note
A03 was interrupted by provider free-limit errors on 2026-12-24 ~18:56 UTC; partial edits may
exist in the previous workspace. First check for an existing `A03_ROUND_END.md` and review
current `MatchUI.swift`/`Rules.swift` state before redoing work.
