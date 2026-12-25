# Session context — Drunken Goddess native iPhone port (v1.2 update)

You are one of **10 parallel OpenCode DeepSeek agents** (A01..A10) working on separate tasks for the same project on the Mac host. Each agent has its own copy of the port sources under `/Users/runner/gd/agents/aNN`. The main orchestrator merges results later; do not touch other agents' dirs.

## Project snapshot (as of 2026-12-24 ~17:20 UTC)
- Game: Drunken Goddess Reflux (Alliance Arts), native iOS port in Swift/UIKit/Metal at `/var/jb/tmp/goddess/native` on the phone; build copy on Mac is each agent's workspace.
- Bundle id `com.pukey.drunkengoddessreflux`, version 1.0.2 (build 1), minOS 16.0, arm64 device build, ad-hoc codesigned, packaged as `DrunkenGoddess.ipa` (canonical single IPA `/var/jb/tmp/dg/DrunkenGoddess.ipa` on phone).
- Already delivered earlier: intro walk/bar 3D scene (partial), title/settings, comics/choice, first match board, etc. See `memory/projects/Goddess/status.md`.
- Current work: **v1.2 update**, tracked as task4 (`/var/jb/var/mobile/task4.txt`, last ~65%) with 20 units in `memory/projects/Goddess/v12-unit-plan.md`.
  - DONE/verified earlier: U1-U8 (delta evidence, inventory, baseline compile, Rules HardModifiers 1.0.2, Settings model 34/34, SettingsUI WB_Setting 30/30, settings applied, match foundation), U11 bottles/glass/drink/result, U12 FamRule deception + View Hand, U15 text/version (Flow.swift title now `sysT("SYS_VERSION_000")` = "Ver.1.0.2"; all zh-Hant tables audited; `Bar_Souls.json` truncated at 152,064 bytes mid-row `SOULS_COMMON_REJECTION01_010`, `xcrun swiftc -parse` clean).
  - Work in progress / recent: U9 hand/card widgets (MatchCards.swift), U10 trick-card effects (MatchUI.swift/Rules.swift), U13 round end/growth/result (MatchUI.swift/Rules.swift), U14 GameMenu pause overlay (MatchUI.swift; partial work seeded into A04).
  - Pending verification/packaging: U16 simulator verification I, U17 simulator verification II, U18 device build/package/fetch, U19 IPA validation, U20 final audit/delivery.
- Known gaps/disclosures: original 3D board effects/textures missing/approximated; FamTrickHelp overlay not visible; some resource JSONs missing; Search 3D scenes out of scope; multiplayer out of scope. Resources/text/*.json 15 tables, `Bar_Souls.json` truncated.

## Environment
- Mac host user `runner`, Xcode 26.6; OpenCode CLI `/Users/runner/oc/package/bin/opencode` (v2.6.7), model `opencode/deepseek-v4.1-flash-free`, invoked with `opencode run --standalone --auto --thinking --title "iPhone port A0x" -m opencode/deepseek-v4.1-flash-free "$(cat TASK.md)"`.
- Each workspace has symlinks: `memory` -> `../shared/memory`, `skills` -> `../shared/skills`, `context` -> `../shared/context`.
- Shared memory/skills were copied from the main agent's phone workspace `/var/jb/var/mobile/.local/share/opencode/files/memory` and `/var/jb/var/mobile/.config/opencode/skills`.
- Phone-only source path `/var/jb/tmp/goddess/native` is not accessible from the Mac; use your workspace files.
- Mac commands cannot use GNU `timeout`; no `git` history (no repo).

## User preferences (important)
- User wants honest, visible progress; only send screenshots when something real changed.
- Never create GitHub repos / push remotes / upload without asking.
- Work only under allowed dirs; do not install system software casually.
- Deliver exactly ONE canonical IPA per build; never ask user to reinstall an IPA that already contains changes.
- `task-progress` files/overall are handled by the main agent; agents should NOT edit task files.
