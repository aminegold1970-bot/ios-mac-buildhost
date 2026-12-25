# Task U16 — Simulator verification I: settings + 1.0.1 options (Drunken Goddess native iPhone port v1.2)

- **Unit:** U16 (of 20; +5% of task4)
- **Role:** verification agent (usually on full Mac build host)
- **Report file:** `U16_SIM_SETTINGS_VERIFY.md` (workspace root)
- **Workspace:** FULL build workspace (`/Users/runner/gd/native2`-style) with complete `Resources/`
  and simulator/Xcode available.

First read `AGENTS.md`, `SESSION_CONTEXT.md`, the skills, and `context/v12-unit-plan.md` row 16,
`v12-settings-ui-notes.md`, `v12-inventory.md`.

## Goal
Verify on the iOS simulator the **Settings screen and the new 1.0.1 options** end to end, review
screenshots, fix any bugs found, and re-shoot to confirm fixes.

Check at least:
- Settings opens from Title `Button_Setting` and renders `WB_Setting` tabs (Basic/Sound/Language)
  + rows, including the new rows:
  - `Row_SpecialScreenEffect` (toggle Special Effects)
  - `Row_SearchFieldOfView` (Exploration FOV 70–110, default 80)
  - `Row_SearchMoveSpeed` (Movement Speed 50–130% step 10, default 100)
  - `Row_LookSensitivity` (default 3)
  - existing volume rows and other DGSet rows.
- Toggle SpecialEffect; adjust FOV, Speed, Sensitivity (and Invert if present); observe value
  labels update.
- `Defaults` restores defaults; `Decide` saves + persists (relaunch/reload if scriptable) and
  disables when clean; `Back` with dirty changes shows `WB_Setting_Confirm` (No discards /
  Yes applies); clean Back returns to Title.
- Language grid (15 languages) applies and persists; verify at least the ja/en labels previously
  tested (`低/中/高` etc.).
- New settings actually affect gameplay: Special Effect OFF suppresses match/bar effects; FOV
  changes walk camera FOV; Speed scales walk speed; LookSensitivity is used by look controls.
- No crashes, no log errors (`dg.log`), screenshots reviewed for real rendered UI (not blank /
  placeholder).

If bugs are found: make minimal fixes in the relevant source, rebuild, re-run to verify, and
record exact changes (file:line). Do not add placeholder/debug UI to the shipped behavior.
Preserve existing debug env hooks used by test scripts.

## Acceptance check (unit U16)
- Screenshots reviewed for settings + new 1.0.1 options and the runtime effects;
- No crash/log errors; issues fixed and re-shot; evidence recorded in the report.

## Verification tools (full host)
- Simulator build: `sh build.sh simulator`; previously used scripts on the Mac full copy:
  `v12uitest.sh settings 6 8` (previous result: `V12UITEST SUMMARY PASS 30/30 PASS`),
  `shot78.sh`, `v12walktest.sh`, `fetchshot.sh`, `simrun.sh`.
- `xcrun swiftc -parse Sources/*.swift` before/after any source edit.

## Deliverable: `U16_SIM_SETTINGS_VERIFY.md`
1. Environment (host, simulator device/iOS, app build, commands).
2. Checklist of every check with PASS/FAIL and evidence (screenshot paths, log lines).
3. Bugs found + fixes (file:line) + re-verification results.
4. Remaining gaps / screenshots not reviewed / pending items for U17.

## Current state note
U6/U7 implemented settings model/UI/application earlier with 30/30 sim test pass; this unit is the
fresh full review after U9–U14 changes. Prior evidence shots/settings notes live in
`/var/jb/tmp/goddess/` (`v12-settings-ui-notes.md`). Save the report incrementally.
