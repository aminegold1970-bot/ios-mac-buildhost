# Session context — Drunken Goddess native iPhone port (v1.2 update)

Snapshot as of **2026-12-25 ~00:50 UTC**. Read this before starting your task.

## Project snapshot
- **Game:** Drunken Goddess Reflux (Alliance Arts) — native iOS port in Swift/UIKit/Metal.
- **Bundle:** `com.pukey.drunkengoddessreflux` · **Version** 1.0.2 (build 1) · minOS 16.0 ·
  arm64 device build · ad-hoc codesigned · packaged as unsigned `DrunkenGoddess.ipa` for
  TrollStore (iOS 16.5, iPhone SE2).
- **Phone source:** `/var/jb/tmp/goddess/native/`
  - `Sources/*.swift` (22 files: `Anim, BarData, BarRenderer, BarShaders, BarView, Core,
    DGControl, Flow, GameData, MatchCards, MatchFlowUI, MatchUI, MatchWorld, MovieView, Rules,
    Settings, SettingsUI, WB, WBView, Walk, Widgets, main.swift`)
  - `Info.plist`, `build.sh`, `package.sh`, `build_layout.py`, `Resources/{bar,data,fonts,frames,img,text,wb}`
- **Canonical IPA (only one):** `/var/jb/tmp/dg/DrunkenGoddess.ipa`
  - 391,465,321 bytes, sha256 `87d5b5ff1f2add2ad7513109bf8f31766e0920c0bf9eee31b029e2b40ab9a399`,
    updated 2026-12-24 13:45 UTC (v1.2 interim build).
- **Build host:** GitHub Actions `macos-26-intel` runner via repo
  `aminegold1970-bot/ios-mac-buildhost` (`host3.yml`, timeout 355 min). Phone connects with
  `/var/jb/tmp/opencode/bin/macssh` (FreeFrp relay `140.238.31.98:22223`; falls back to
  `tunnel3.txt` Pinggy). Full Mac build dir: `/Users/runner/gd/native2`.
  **At snapshot time no live Mac host is running (last host run was cancelled).** Start a new
  `host3.yml` dispatch before Mac work; see `session/LAUNCH_RUNBOOK.md`.
- **Agent workspaces (when host is up):** `/Users/runner/gd/agents/aNN` (minimal source copies +
  `AGENTS.md`, `SESSION_CONTEXT.md`, `TASK.md`, symlinks to `../shared/{memory,skills,context}`).
- **OpenCode CLI on Mac:** `/Users/runner/oc/package/bin/opencode` (v2.6.7), free model
  `opencode/deepseek-v4.1-flash-free`; fallbacks that worked: `opencode/flint-v1.1-free`,
  `opencode/iceman-free`, `opencode/nemotron-3.5-lightning-free`.
- **Progress files (main agent only):**
  - `/var/jb/var/mobile/task4.txt` = `65% - U14: implementing WB_GameMenu/TrickList in MatchUI.swift; 3 subagents started in parallel for PS4 port prep (engine research, Rules C++ port, WB core C++ port)` (updated 2026-12-24 16:19 UTC)
  - `/var/jb/var/mobile/overall.txt` = `overall 25% - Goddess port/reconstruction ~25%: title/menus/comics verified; opening first-person walk WIP; bar scene partial; first match simplified/partial; rest of game not reconstructed`

## Current work: v1.2 update — 20 units × 5% = 100%
Plan: `context/v12-unit-plan.md` (its status column is partially stale — trust this section).
Original game v1.2 = 1.0.1 settings + pause menu/View Hand + 1.0.2 rules/text/version changes.

### DONE — 13/20 units (65%), accepted
- **U1** v1.2 delta evidence (hashes: phone/original vs Mac RAR/`data12`, Resource text/UI/Game match 1.2; delta list) — `v12-delta-evidence.md`
- **U2** inventory mapping (WB screens/widgets + Rules/GameData/MatchWorld APIs) — `v12-inventory.md`
- **U3** baseline simulator build rc=0 (with WBView dynamic overlay/scoped helpers)
- **U4** Rules 1.0.2 `HardModifiers` (Astaquila ignores 50% on Strong, combo weight x2; normal unchanged) + `v12_rules_selftest` 13/13 PASS
- **U5** Settings model (16 DGSet slots, defaults/ranges, 7 resolutions, 15 languages, persistence/sanitize) + `v12_settings_selftest` 34/34 PASS
- **U6** WB_Setting UI (tabs Basic/Sound/Language, rows incl. SpecialScreenEffect/SearchFieldOfView/SearchMoveSpeed/LookSensitivity, Defaults/Decide/Back + dirty confirm) — `V12UITEST SUMMARY PASS 30/30`
- **U7** Settings applied to walk/bar/match (FOV, speed, look sensitivity/invert, special effects, etc.)
- **U8** Match foundation (real BattleView, BarStageView + MatchWorldView, WB_MainGame HUD, round setup from Rules `G`)
- **U9** Match hand/card widgets (`MatchCards.swift` + hand wiring in `MatchUI.swift`) — agent A01 report `A01_NOTES.md` (10.7 KB on Mac `a01` workspace)
- **U10** Match Trick-card effects (all 10 cards through `MatchUI.swift`/`Rules.swift`) — agent A02 report `A02_CARD_EFFECTS.md` (15.4 KB on Mac `a02` workspace)
- **U11** Match bottles/glass/drink/result (Lock In + Change reroll, glass pick, TakeGlass/shuffle, cheers/drink/result, bonus panel, WB_GameOver result overlay) — shots `u11b_*`, `u11c_*`, `u11e_res.png`
- **U12** FamRule deception UI (WB_MainGame_SuggestFamRule + WB_Choise accept/change, 1.0.1 View Hand button with WB_MainGame_BeforeStart_V2 read-only fan) — shots `u12*`
- **U15** 1.2 text/version: title uses `sysT("SYS_VERSION_000")` = `Ver.1.0.2`; six zh-Hant 1.2 strings audited; `Bar_Souls.json` noted truncated at 152,064 bytes mid-row; `swiftc -parse` clean — reports `A05_TEXT_AUDIT.md` (41.7 KB), `A05_VERSION_FIX.md`

### IN PROGRESS / NOT YET ACCEPTED (partial work existed on Mac)
- **U13** Match round end / growth / result — agent A03, workspace `a03` (report target `A03_ROUND_END.md`).
- **U14** 1.0.1 Game menu / `WB_GameMenu` pause overlay on Drunken Deception — agent A04, workspace `a04` (report target `A04_GAMEMENU.md`). task4 note says U14 is being implemented.
- A03/A04/A08/A10 were interrupted repeatedly on 2026-12-24 ~18:56 UTC by provider
  `Free usage limit reached`; only A05 reported DONE in the last run. Their reports/edits may be
  partial or absent.

### PENDING
- **U16** Simulator verification I (settings + new 1.0.1 options) — needs full Resources + simulator host
- **U17** Simulator verification II (match end-to-end incl. FamRule, MENU pause, round/result) — needs full host
- **U18** Device build + package + fetch (single canonical IPA)
- **U19** IPA validation (`validate_ipa.sh`, single IPA, version/minOS/arch/resources/codesign)
- **U20** Final audit + delivery (update ledger/status/memory, task4 % == completed units, overall milestone)

Reports already delivered from the earlier 10-agent batch: `A01_NOTES.md` (10.7 KB),
`A02_CARD_EFFECTS.md` (15.4 KB), `A05_TEXT_AUDIT.md` (41.7 KB), `A06_SETTINGS_AUDIT.md`
(52.2 KB), `A07_FLOW_AUDIT.md` (32.2 KB), `A09_PACKAGING_AUDIT.md` (36.4 KB) — stored on the
Mac agent workspaces (ephemeral) and packed in phone snapshots
`/var/jb/tmp/goddess/agents_state3.tgz` and `oc_state3.db.gz` (2026-12-24 18:10 UTC).
A03/A04/A08/A10 reports were not completed.

## Known gaps / disclosures (carry forward, don't regress)
- Intro 3D corridor/bar/glass scenes are sampled movie frames / stand-ins / a custom Metal
  approximation — not the original UE rendering; partial lighting match.
- Ambience/lighting fidelity partial (EV right pillar lower half dark, floor tiles brighter,
  MG backlight panels slightly uniform).
- Missing original assets/subs: `T2DArray_Choise_*` hands, `M_UI_BurnFireField`,
  `MI_Boot_Fam_ChromaKey`, `MP_MainGame_Runskill`/`DG_Pick` WB JSON, `T_Num_10`.
- `FamTrickHelp` overlay not visible (known gap from U12).
- Match board rebuilt from real WB widgets + `Rules.swift`; original 3D board effects/liquid/glow
  approximated; simplified sub-scenes disclosed.
- `Resources/text/Bar_Souls.json` truncated at 152,064 bytes mid-row
  `SOULS_COMMON_REJECTION01_010`.
- Out of scope for this port: multiplayer/network, Search 3D scenes, Win11 Smart App Control.

## Environment & conventions
- Phone (this device): jailbroken iPhone 12,8 (iPhone SE2), iOS 16.5, arm64, TrollStore.
  Python 3.9, Node 26, clang-16, ldid, otool, `gh` (authenticated `aminegold1970-bot`); use
  python `hashlib` for sha256 (no `shasum` on phone). Never print tokens; never run heavy
  builds on the phone.
- Mac host: user `runner`, Xcode 26.6 / iOS SDK 26.5; workspace sources sync from phone with:
  `tar cf - Sources/*.swift Info.plist build.sh package.sh | macssh 'tar xf - -C /Users/runner/gd/native2'`
  (adjust for full Resources copies). Simulator build: `macssh 'cd /Users/runner/gd/native2 && sh build.sh simulator'`.
  Device build: `sh build.sh device` then `sh package.sh DrunkenGoddess.ipa`.
  Full-host simulator helpers used earlier: `v12uitest.sh`, `v12matchtest.sh`, `simrun.sh`,
  `shot78.sh`, `v12walktest.sh`, `fetchshot.sh`, `m8i.png` / `u11*` / `u12*` shots in
  `/var/jb/tmp/goddess/`.
- Provider free limit is the usual interruption: on `Free usage limit reached`, save the
  report, retry with a different free model or rotated egress; don't cancel the GHA host.
- GHA runner disk is ephemeral: copy agent reports and merged sources back to the phone
  before the host ends.
- Main agent updates progress via
  `/var/jb/var/mobile/.local/share/opencode/files/scripts/set-progress.sh` (`step`, `part`,
  `note`, `done`, `overall`); agents must not touch task files.

## Raw references in `context/`
- `v12-unit-plan.md` — 20-unit plan with acceptance checks/evidence (status rows stale for U9/U10/U15)
- `status.md` — full project history (Dec 21–23, lighting tuning, deliveries)
- `evidence-ledger.md` — 3D intro fidelity ledger (verified/partial/unknown)
- `agent-orchestration.md` — orchestration state as of 2026-12-24 18:31 UTC (5 agents, VPN/egress notes)
- `v12-delta-evidence.md`, `v12-inventory.md`, `v12-settings-ui-notes.md`, `u15_audit.md`
- `release_notes.md` — earlier public release notes (stale: says first match simplified / Ver.1.0.0)
- `validate_ipa.sh` — IPA validator used for U19
- `user-preferences.md` — full user preference notes
- `SESSION_CONTEXT_2026-12-24.md` — the previous 10-agent session context snapshot
