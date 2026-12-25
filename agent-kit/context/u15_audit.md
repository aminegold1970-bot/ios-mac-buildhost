# U15 audit — version text / zh-Hant check

Read-only audit of `/var/jb/tmp/goddess/native` (no sources modified, no build, no progress scripts touched).
Inspected: `Sources/{Flow,Core,Settings,SettingsUI,WBView}.swift`, `Resources/wb/WB_Title.json`, all 17 `Resources/text/*.json`, `Info.plist`, `reflux-player/.../{DGMenus,DGData}.cpp`, `release_notes.md`, `v12-delta-evidence.md`, `diffdbg.txt`.

## Verdict

- **Yes — title `Version` should resolve `System/SYS_VERSION_000` (`Ver.1.0.2`)**, matching original `UDGTitle::Ready` (`DGMenus.cpp:148`). The current hardcoded `"Ver.1.0.0"` in `Flow.swift:363` is stale and contradicts the 1.0.2 pack, the executable text table, and `Info.plist`.
- zh-Hant text support and language mapping are already complete: all 17 text tables have 15 languages, `zh-hant` at index 3, and 0 missing/empty zh-Hant cells. `TextDB` matching is case-insensitive.
- **Only one source edit is required:** `/var/jb/tmp/goddess/native/Sources/Flow.swift:362-363` (remove stale comment, call `tree.setText("Version", sysT("SYS_VERSION_000"))`).
- No changes needed in `Core.swift`, `Settings.swift`, `SettingsUI.swift`, `WBView.swift`, `WB_Title.json`, `Info.plist`, or any text JSON. Optional doc cleanup: `/var/jb/tmp/goddess/release_notes.md:17`.
- No `DG_LANG` env hook exists. Simplest simulator zh-Hant check: terminate app, write `dg.settings.lang = zh-hant` into the app's simulator defaults, launch (or use the in-app Settings → Language tab to test runtime switching).

---

## 1. Languages in text tables + zh-Hant values / mapping

### 1.1 Per-table language lists

All 17 tables under `/var/jb/tmp/goddess/native/Resources/text/` have **15 languages** in the same column order:

- `System.json`: `["ja","en","zh-Hans","zh-Hant","ko","fr","de","pl","ru","pt-BR","es","es-419","it","tr","th"]`
- All other 16 tables: `["ja","en","zh-hans","zh-hant","ko","fr","de","pl","ru","pt-br","es","es-419","it","tr","th"]`

So `en` is always index 1 and `zh-hant` always index 3 (only `System.json` uses `zh-Hans`/`zh-Hant`/`pt-BR` capitalization; `TextDB` and `Settings` lowercase everything).

| Table | Rows | Langs | zh-hant idx | Missing/empty zh-hant | zh-hant == en | Notes |
|---|---:|---:|---:|---:|---:|---|
| BarTalk.json | 200 | 15 | 3 | 0 | 0 | lowercase schema |
| Bar_Femme.json | 36 | 15 | 3 | 0 | 0 | lowercase schema |
| Bar_Souls.json | 162 | 15 | 3 | 0 | 0 | lowercase schema |
| Battle.json | 235 | 15 | 3 | 0 | 1 | lowercase schema |
| DEMO.json | 5 | 15 | 3 | 0 | 0 | lowercase schema |
| Drink.json | 12 | 15 | 3 | 0 | 0 | lowercase schema |
| EndingCall.json | 26 | 15 | 3 | 0 | 4 | lowercase schema |
| Event.json | 200 | 15 | 3 | 0 | 0 | lowercase schema |
| FamRule.json | 38 | 15 | 3 | 0 | 0 | lowercase schema |
| Help.json | 14 | 15 | 3 | 0 | 0 | lowercase schema |
| Item.json | 38 | 15 | 3 | 0 | 0 | lowercase schema |
| Past.json | 26 | 15 | 3 | 0 | 0 | lowercase schema |
| SoulsSkill.json | 108 | 15 | 3 | 0 | 0 | lowercase schema |
| System.json | 33 | 15 | 3 | 0 | 4 | capitalized schema (`zh-Hans`,`zh-Hant`,`pt-BR`) |
| Trick.json | 72 | 15 | 3 | 0 | 4 | lowercase schema |
| Trophy.json | 70 | 15 | 3 | 0 | 1 | lowercase schema |
| UI.json | 172 | 15 | 3 | 0 | 32 | lowercase schema |

`zh-hant == en` entries are intentional shared strings (e.g. `YES`, `NO`, `TURN`, `Ver.1.0.2`, `©Alliance Arts Inc.`, numbers/symbols), not placeholders. `DGMenus.cpp:139-142` also switches the title logo via `WidgetSwitcher_20` for `ja`=1 / `zh-hans`=2 / else 0; no zh-Hant-specific logo switch.

### 1.2 Language list and mapping logic

- `Settings.swift:100-105` language menu order/codes (matches original `UDGUI::Languages()` keys 000–140):
  `en(000), ja(010), zh-hans(020), zh-hant(030), ko(040), ru(050), fr(060), de(070), es(080), es-419(090), it(100), pt-br(110), pl(120), tr(130), th(140)`.
- `Settings.swift:184-189` `sanitizeLanguage`: trims, lowercases, returns canonical code from that list or `""`.
- `Settings.swift:203-212` `load()`: reads `dg.settings.lang` from `UserDefaults.standard`; `Settings.swift:236-239` `save()` writes `dg.settings.lang` (and `dg.settings.v`).
- `Settings.swift:246` `effectiveLanguage`: empty stored language → `"en"`.
- `Core.swift:229-233` `TextDB.setLanguage`: empty → `"en"`, otherwise `lowercased()`.
- `Core.swift:240-245` `langIndex`: compares `langs[i].lowercased() == langCode`, falls back to `en`, then hard index `1`. Handles `zh-Hans`/`zh-Hant` capitalization in `System.json` correctly.
- `Core.swift:258-269` `text(table:key:)`: resolves row array by `langIndex` and returns the string.

**Conclusion:** no mapping or text-table changes are needed. `zh-hant` resolves to column index 3 in every table.

### 1.3 Exact zh-Hant values (verified against JSON)

`zh-Hant` column values, with English shown for context. `\n` denotes a JSON newline escape.

#### System.json

| Key | zh-Hant | English |
|---|---|---|
| `SYS_VERSION_000` | `Ver.1.0.2` | `Ver.1.0.2` |
| `SYS_COPYRIGHT` | `©Alliance Arts Inc.` | `©Alliance Arts Inc.` |
| `SYS_POSE_000` | `什麼什麼？` | `Hm? What is it?` |
| `SYS_POSE_010` | `怎麼了？` | `What's wrong?` |
| `SYS_POSE_020` | `好啊。我等你。` | `Okay. I'll wait for you.` |
| `SYS_POSE_030` | `小憩一下吧。` | `A little break, then.` |
| `SYS_POSE_040` | `在想事情嗎？` | `Lost in thought?` |

#### UI.json — menu / turns / confirm / dialogue

| Key | zh-Hant | English |
|---|---|---|
| `SYS_05BTN_MNU_010` | `醉酒把戲` | `Drunken Deception` |
| `SYS_05BTN_MNU_011` | `設定` | `Settings` |
| `SYS_05BTN_MNU_012` | `標題畫面` | `Title Screen` |
| `SYS_05BTN_MNU_013` | `結束遊戲` | `Quit Game` |
| `SYS_05BTN_MNU_014` | `返回` | `Back` |
| `SYS_05BTN_MNU_015` | `LEVEL` | `LEVEL` |
| `SYS_05BTN_MNU_020` | `醉意值上限` | `Max Intoxication` |
| `SYS_05BTN_MNU_021` | `剩餘機會（蠟燭數）` | `Lives (number of candles)` |
| `SYS_05BTN_MNU_022` | `初始手牌數` | `Starting Hand Size` |
| `SYS_05BTN_MNU_023` | `手牌上限` | `Max Hand Size` |
| `SYS_05BTN_MNU_024` | `靈魂` | `Souls` |
| `SYS_05BTN_MNU_030` | `NEW` | `NEW` |
| `SYS_05BTN_MNU_040` | `要返回標題畫面嗎？\n不會儲存進行中的該局遊戲。` | `Return to the title screen?\nThe current round will not be saved.` |
| `SYS_05BTN_MNU_041` | `要結束遊戲嗎？\n不會儲存進行中的該局遊戲。` | `Quit the game?\nThe current round will not be saved.` |
| `SYS_05BTN_MNU_050` | `？？？` | `???` |
| `SYS_05BTN_MNU_051` | `所需醉意值：{0}` | `Required Intoxication: {0}` |
| `SYS_05BTN_TURN_000` | `Level {0}` | `Level {0}` |
| `SYS_05BTN_TURN_010` | `局 {0}` | `Round {0}` |
| `SYS_05BTN_TURN_020` | `TURN` | `TURN` |
| `SYS_05BTN_SET_061` | `YES` | `YES` |
| `SYS_05BTN_SET_062` | `NO` | `NO` |
| `SYS_DIALOGUE_FEMMEART_03_TITLE` | `豐饒女神` | `Goddess of Fertility` |

Note: the actual turn keys are prefixed `SYS_05BTN_TURN_*`; bare `TURN_000/010/020` do not exist.

#### UI.json — title and settings labels

| Key | zh-Hant | English |
|---|---|---|
| `SYS_05BTN_TTL_000` | `新遊戲` | `New Game` |
| `SYS_05BTN_TTL_010` | `繼續` | `Continue` |
| `SYS_05BTN_TTL_020` | `設定` | `Settings` |
| `SYS_05BTN_TTL_030` | `結束遊戲` | `Quit Game` |
| `SYS_05BTN_TTL_040` | `Discord` | `Discord` |
| `SYS_05BTN_TTL_050` | `X(Twitter)` | `X (Twitter)` |
| `SYS_05BTN_TTL_061` | `CREDIT` | `CREDITS` |
| `SYS_05BTN_TTL_070` | `刪除存檔` | `Delete Save Data` |
| `SYS_05BTN_LNG_030` | `繁體中文` | `繁體中文` |
| `SYS_05BTN_SET_000` | `SETTING` | `SETTINGS` |
| `SYS_05BTN_SET_060` | `要套用設定嗎？` | `Apply settings?` |
| `SYS_05BTN_SET_075` | `低` | `LOW` |
| `SYS_05BTN_SET_ADD_000` | `特殊特效` | `Special Effects` |
| `SYS_05BTN_SET_020` | `變更基本設定。` | `Change general settings.` |
| `SYS_05BTN_SET_021` | `變更聲音設定。` | `Change sound settings.` |
| `SYS_05BTN_SET_022` | `變更語言設定。` | `Change language settings.` |

#### Battle.json / Bar_Femme.json / Trick.json

| Table / Key | zh-Hant | English |
|---|---|---|
| Battle `BATTLE_F-TRICK_LIMIT_000` | `你喜歡被人束縛吧？` | `You like being tied down, don't you?` |
| Battle `BATTLE_F-TRICK_LIMIT_010` | `讓我來束縛你吧？` | `Let me tie you down, okay?` |
| Battle `BATTLE_WIN_PHASE010_010` | `不行了……！！` | `Too much!` |
| Bar_Femme `BAR_F_START000_PHASE000_010` | `……我輸了……不過如果對手是達令，\n我或許還能再戰好幾次呢……？` | `I lost... But with you, Darling,\nI could probably go again and again... as many times as you want?` |
| Trick `SYS_00TRK_01_00` | `檢查` | `Check` |
| Trick `SYS_00TRK_00_01` | `Lv. 1` | `Lv. 1` |
| Trick `SYS_00TRK_01_02` | `點火，確認一個酒杯裡的內容物。\n有30%的機率隨機再確認一杯。` | `Light a fire to check the contents of a glass.\n30% chance to check another random glass.` |

#### SoulsSkill.json

| Key | zh-Hant | English |
|---|---|---|
| `SOULS_UNIQUE_PRIDE01_NAME` | `傲慢之魂Ⅰ` | `Prideful Soul Ⅰ` |
| `SOULS_UNIQUE_PRIDE01_TEXT` | `地獄之酒「路西法苦艾酒」會出現在俄羅斯輪盤中。\n飲用後的下個抽牌階段，獲得醉酒把戲「天堂地獄」。` | `Hell's liquor "Lucifabsinthe" can now show up in Russian roulette.\nAfter you drink it, you will obtain the "Heaven or Hell" Drunken Deception card during the next draw phase.` |
| `SOULS_UNIQUE_PRIDE02_NAME` | `傲慢之魂Ⅱ` | `Prideful Soul Ⅱ` |
| `SOULS_UNIQUE_PRIDE02_TEXT` | `醉酒把戲卡「天堂地獄」獲得強化，\n依醉意值解放 Lv. 2 的效果。` | `The "Heaven or Hell" Drunken Deception card will be enhanced.\nIts Lv. 2 effect becomes available once your intoxication is high enough.` |
| `SOULS_UNIQUE_PRIDE03_NAME` | `傲慢之魂Ⅲ` | `Prideful Soul Ⅲ` |
| `SOULS_UNIQUE_PRIDE03_TEXT` | `醉酒把戲卡「天堂地獄」獲得強化，\n依醉意值解放 Lv. 3 的效果。` | `The "Heaven or Hell" Drunken Deception card will be enhanced.\nIts Lv. 3 effect becomes available once your intoxication is high enough.` |
| `SOULS_UNIQUE_PRIDE04_NAME` | `傲慢之魂Ⅳ` | `Prideful Soul Ⅳ` |
| `SOULS_UNIQUE_PRIDE04_TEXT` | `醉酒把戲卡「天堂地獄」獲得強化，\n依醉意值解放 Lv. MAX 的效果。` | `The "Heaven or Hell" Drunken Deception card will be enhanced.\nIts Lv. MAX effect becomes available once your intoxication is high enough.` |
| `SOULS_COMMON_PRIDE05_NAME` | `傲慢之魂Ⅴ` | `Prideful Soul Ⅴ` |
| `SOULS_COMMON_PRIDE05_TEXT` | *(present in zh-Hant)* | `...` |
| `SOULS_UNIQUE_SLOTH01_NAME` | `怠惰之魂Ⅰ` | `Slothful Soul Ⅰ` |
| `SOULS_UNIQUE_SLOTH01_TEXT` | `地獄之酒「貝爾菲格蜜酒」會出現在俄羅斯輪盤中。\n飲用後的下個抽牌階段，獲得醉酒把戲「錯亂之鐘」。` | `Hell's liquor "Belphemead" can now show up in Russian roulette.\nAfter you drink it, you will obtain the "Bell of Confusion" Drunken Deception card during the next draw phase.` |
| `SOULS_UNIQUE_SLOTH02..04_NAME/TEXT` | `怠惰之魂Ⅱ..Ⅳ` + Traditional text present | `Slothful Soul Ⅱ..Ⅳ` |
| `SOULS_COMMON_SLOTH05_NAME` | `怠惰之魂Ⅴ` | `Slothful Soul Ⅴ` |

Note: level-5 entries use the **`SOULS_COMMON_*05_*`** key prefix, not `SOULS_UNIQUE_*05_*`. All zh-Hant values in `SoulsSkill.json` (including `SOULS_COMMON_*05_*`) are populated; 0 missing/empty cells.

---

## 2. Launch / runtime language application + simulator verification

### 2.1 Launch path

1. `StageVC.viewDidLoad` (`Flow.swift:150`) calls `TextDB.shared.setLanguage(Settings.shared.effectiveLanguage)` **before** `progress_load()` (151) and `showTitle()` (152).
2. `Settings.shared` is initialized from `UserDefaults.standard` (`Settings.swift:62, 121-128`): reads `dg.settings.v` and `dg.settings.lang` (`Settings.swift:64-65, 203-212`).
3. Stored `dg.settings.lang` is canonicalized by `sanitizeLanguage` (`Settings.swift:184-189`); empty/absent stored value means `effectiveLanguage == "en"` (`Settings.swift:246`).
4. `TextDB.setLanguage` stores the lowercased code (`Core.swift:229-233`); `langIndex` matches it case-insensitively against table langs (`Core.swift:240-245`).
5. Therefore setting `dg.settings.lang = zh-hant` (or `zh-Hant`) before cold launch makes `showTitle()` resolve all `WB_Title` `ComponentText`/Text keys in zh-Hant from the first frame.

### 2.2 Runtime path (Settings UI)

- Language tab buttons: `SettingsUI.swift:116-131` builds 15 dynamic buttons from `Settings.languages`, each with `ComponentText` override `["table":"UI","key":"SYS_05BTN_LNG_"+key]`; selection goes through `pickLanguage` (`SettingsUI.swift:193-197`) → `pendingLang` + `changed()`.
- `decide()` (`SettingsUI.swift:356-359`) only applies when `dirty`; `applyPending()` (`SettingsUI.swift:346-353`):
  1. `Settings.shared.apply(values: pending, language: pendingLang)` → `Settings.swift:228-233` sanitizes, updates `language` if non-empty and changed, then calls `TextDB.shared.setLanguage(effectiveLanguage)`.
  2. `Settings.shared.save()` → persists `dg.settings.v` and `dg.settings.lang` (`Settings.swift:236-239`).
  3. `stageVC?.refreshAllTexts()` (`SettingsUI.swift:579-585`) walks every subview of `stage` and invokes `WBTreeView.refreshAllText()` (`WBView.swift:1134-1141`) → sets `setNeedsDisplay()` recursively + `relayout()`.
  4. `setTab(tab)` (`SettingsUI.swift:214-227`) refreshes `DescriptionText` from `uiT("SYS_05BTN_SET_02\(t)")`; `changed()` (`SettingsUI.swift:206-210`) refreshes all rows/languages and Decide enablement.
- Back with dirty state opens `WB_Setting_Confirm` (`SettingsUI.swift:370-390`): **Yes** applies and closes, **No** closes without applying. `close()` (`SettingsUI.swift:397-404`) removes the settings tree, revealing the title tree that remained under it in `stage`.

**Refresh caveat (not blocking for zh-Hant):**
- `WBNodeView.text` prefers `dynamicText` (`WBView.swift:96-99`). `refreshAllText()` (`WBView.swift:1134-1141`) only `setNeedsDisplay()`/relayout; it does **not** clear `dynamicText` set by `setText`/`setLoc` (`WBView.swift:1183-1190, 1482-1490`). Only `setProp(key: "Text")` clears it (`WBView.swift:1544`).
- Consequence: nodes whose text was pushed via `setText`/`setLoc` keep their old language after an in-place switch until the screen/tree is rebuilt. Title `Version` and `Copyright` are such nodes (`Flow.swift:363-364`; later `sysT`/`uiT` calls elsewhere). For **zh-Hant**, `SYS_VERSION_000` (`Ver.1.0.2`) and `SYS_COPYRIGHT` (`©Alliance Arts Inc.`) are identical to English, so the title Version/Copyright show the same correct text anyway. Exception to be aware of: `th` has `Ver. 1.0.2` (extra space), so an in-place switch to Thai while the title tree is alive would show the stale spacing until the title tree is rebuilt/relaunched.
- Settings rows/description are explicitly recalced (`refreshRow` sets `dynamicText` via `Settings.displayValue`; `setTab` sets description via `uiT`), and normal table-backed labels (non-dynamic) re-resolve on redraw, so the Settings screen itself updates immediately.

### 2.3 Env hooks and verification recommendation

- `Flow.swift:155-184` reads `DG_SCREEN`, `DG_DIFFICULTY`, `DG_LEVEL`, `DG_STEP`. `DG_SCREEN=settings` calls `openSettings()` then `settingsDebugStep(step)`; `DG_STEP=2` selects the Language tab (`SettingsUI.swift:587-593`).
- **There is no `DG_LANG` (or any env override for language) in the Swift sources.** `live.py` `/launch` only forwards extra `DG_*` env vars, so language cannot be injected via launch env.
- `DG_V12SETTEST` runs `v12_settings_selftest()` (`Flow.swift:154`), which temporary sets `zh-Hant` but restores `TextDB` to the stored/effective language at the end (`Settings.swift:445-460`); do not use it to force zh-Hant.

**Recommended simplest simulator verification (launch path, 3 commands on the simulator host):**

```sh
xcrun simctl terminate booted com.pukey.drunkengoddessreflux
xcrun simctl spawn booted defaults write com.pukey.drunkengoddessreflux dg.settings.lang -string zh-hant
xcrun simctl launch booted com.pukey.drunkengoddessreflux
```

- `com.pukey.drunkengoddessreflux` is the bundle id from `Info.plist:9-10`; `Settings` uses `UserDefaults.standard`, so the standard app domain key `dg.settings.lang` is what is read at launch.
- Run this on the Mac simulator host (in this setup through live.py `/exec` or an equivalent host shell); terminate first so cfprefsd/cached prefs do not overwrite the value.
- Expected title screen after the U15 fix:
  - `Version` = `Ver.1.0.2`
  - `©Alliance Arts Inc.` = `©Alliance Arts Inc.`
  - Title buttons: `新遊戲`, `繼續` (disabled without save), `設定`, `結束遊戲`; secondary labels `Discord`, `X(Twitter)`, `CREDIT`, `刪除存檔`.
- Optional confirmation: `xcrun simctl spawn booted defaults read com.pukey.drunkengoddessreflux dg.settings.lang` → `zh-hant`.
- Cleanup (while app not running): `xcrun simctl spawn booted defaults delete com.pukey.drunkengoddessreflux dg.settings.lang`.
- Font note for visual verification: `WB_Title` button labels are CJK; `Resources/fonts` has no dedicated TC font (registered fonts are Amarante, MiSans-Demibold, NotoSerif-Black, NotoSerifJP-Black, Oswald-Medium, ShipporiAntiqueB1, promptfont), so iOS system fallback supplies Traditional glyphs. Check for missing-glyph boxes visually on the simulator.

**Alternative runtime-path verification (no prefs write):** launch with `DG_SCREEN=settings DG_STEP=2` (on host: `xcrun simctl launch booted com.pukey.drunkengoddessreflux` with `SIMCTL_CHILD_DG_SCREEN=settings SIMCTL_CHILD_DG_STEP=2`), select `繁體中文` in the Language tab, press Decide, confirm `要套用設定嗎？` with Yes; verify Settings labels/description change to zh-Hant immediately (`變更語言設定。`), then close Settings and check title labels + `Ver.1.0.2`. (Before the U15 fix the title version shows hardcoded `Ver.1.0.0` regardless of language.)

---

## 3. Should title `Version` use `Ver.1.0.2` from `SYS_VERSION_000`?

**Decision: YES.** `Flow.swift:363` should use `sysT("SYS_VERSION_000")`, not the literal `"Ver.1.0.0"`.

Evidence:

| Source | Evidence | Implication |
|---|---|---|
| Original `reflux-player/.../DGMenus.cpp:148` | `SetText(TEXT("Version"), FDGData::Text(TEXT("System"), TEXT("SYS_VERSION_000")));` | Original title version is table-driven, not hardcoded. |
| Original `DGData.cpp:51-60` | Resolves active `GLang`, then `en`, then `ja`; empty cell falls through. | With zh-Hant or English active, resolves `SYS_VERSION_000` = `Ver.1.0.2`. |
| `System.json` | `SYS_VERSION_000` = `Ver.1.0.2` in all 15 languages except `th` = `Ver. 1.0.2` | Runtime table value is 1.0.2, not 1.0.0. |
| `WB_Title.json` (`Root/Version`) | `"Text": {"table":"DA_LocalizeTextData_System","key":"SYS_VERSION_DEMO_000"}` | Default asset key resolves to `DEMO` / `DÉMO`, so a runtime override is required (cannot just remove the override). |
| `native/Info.plist:19-20` | `CFBundleShortVersionString` = `1.0.2` | App version already 1.0.2. |
| `v12-delta-evidence.md` | Confirms reference pack/executable is game 1.0.2 and text tables include 1.2 zh-Hant lines | Current target is 1.0.2. |
| Title frame assets | Title video frames contain no baked version text (door-scene background) | No baked `1.0.0` in the background to preserve. |
| `release_notes.md:17` | Stale line: "Title version shows `Ver.1.0.0` to match the reference video (text table says Ver.1.0.2)." | Contradicts current evidence; should be corrected/removed. |

`sysT` is already defined in `Flow.swift:5` as `TextDB.shared.text(table: "System", key: k) ?? ""`, so the change is a one-line replacement.

---

## 4. `WB_Title.json` Version layout / font fit

Node path: `Root/Version` (direct child of Root CanvasPanel).

| Property | Value |
|---|---|
| Class | `TextBlock` |
| Text binding | table `DA_LocalizeTextData_System`, key `SYS_VERSION_DEMO_000` (overridden at runtime by `Flow.swift:363`) |
| ColorAndOpacity | `[0.8, 0.8, 0.8, 1.0]` |
| Font | `FontObject`: `/Game/Bacchus/Gameplay/Font/Composite/Font_Main`, `TypefaceFontName`: `Main`, `Size`: `18.0` |
| bIsVariable | `true` |
| Slot type | `CanvasPanelSlot` |
| Slot LayoutData Offsets | `Left: 150.0`, `Top: 150.0`, `Right: 125.0`, `Bottom: 18.5` |
| Slot bAutoSize | `true` (no explicit Anchors → top-left anchors at 0,0) |
| Animation | Opacity animated by title FadeInV2 (no layout impact) |

Native layout/rendering fit:
- `WBView.swift:559-590` `canvasRect`: for non-stretched top-left axis with `bAutoSize == true`, `x = left = 150`, `y = top = 150`, `w = desired.width`, `h = desired.height`; `Right`/`Bottom` are not used as a clipping box when auto-sized.
- `WBView.swift:306` `textFontSize = rawFontSize * 4/3` → `18.0 × 4/3 = 24 pt` native. `WBView.swift:307-316` maps `Font_Main` through `FontBook` to `Oswald-Medium` (`Core.swift:184`; bundled `Resources/fonts/Oswald-Medium.ttf`).
- `Ver.1.0.2` is 9 ASCII characters, identical length to the previous `Ver.1.0.0`; the 1-character length delta versus any old value is nil. Observed runtime debug dump (`diffdbg.txt:16`) for `Ver.1.0.2`: `node Version cls=TextBlock frame={{150, 150}, {59, 27}}`.
- Even the non-autosize fallback width `Right=125` is far wider than the observed ~59 px text, and the 1920×1080 canvas has ample room. `©Alliance Arts Inc.` is separately adjusted in `Flow.swift:365-374` (font Size 24, Top −178 after anchor) and does not overlap Version (Version at x=150..209, y=150..177; copyright is bottom-right anchored). Thai `Ver. 1.0.2` adds one space and still fits.

**Conclusion:** no change to `WB_Title.json` is needed; no clipping risk and no font-size/position change required for `Ver.1.0.2` or `Ver. 1.0.2`.

---

## 5. Exact file / line changes needed

No changes have been applied. Recommended edit list:

| # | File | Line(s) | Change | Required? |
|---|---|---|---|---|
| 1 | `/var/jb/tmp/goddess/native/Sources/Flow.swift` | 362–363 | Replace stale comment (`// video title card reads "Ver.1.0.0" ...`) with an accurate comment (e.g. `// UDGTitle::Ready: System/SYS_VERSION_000 ("Ver.1.0.2")`), and replace `tree.setText("Version", "Ver.1.0.0")` with `tree.setText("Version", sysT("SYS_VERSION_000"))`. `sysT` already exists at `Flow.swift:5`. | **Required** |
| 2 | `/var/jb/tmp/goddess/release_notes.md` | 17 | Remove or correct stale note claiming title shows `Ver.1.0.0` to match reference video. | Optional (doc only, outside source) |

Explicitly **no changes needed**:

| Area | File / lines | Why |
|---|---|---|
| Text DB mapping | `Core.swift:229-233, 240-245, 258-269` | Already lowercases both table langs and selected code; `zh-hant` index 3 found in all tables; en fallback intact. |
| Settings language list/sanitize | `Settings.swift:100-105, 184-189, 203-212` | `zh-hant` is present (`030`), canonicalized, loaded from `dg.settings.lang`, empty → `en` (line 246). |
| Runtime apply/refresh | `Settings.swift:228-239`; `SettingsUI.swift:346-353, 579-585` | Applies `TextDB.setLanguage`, saves prefs, calls `refreshAllTexts()`; title Version/Copyright same in en/zh-Hant. |
| DynamicText stale caveat | `WBView.swift:1134-1141` | Optional separate hardening only (clear `dynamicText` on refresh or re-`setLoc`). Not required for zh-Hant U15; affects only `th` spacing if switching language in-place while title tree is alive. |
| Title layout/font | `Resources/wb/WB_Title.json` `Root/Version` | Auto-sized, 24 pt Oswald-Medium, `Ver.1.0.2` fits; default key `SYS_VERSION_DEMO_000` intentionally overridden at runtime. |
| Version metadata | `Info.plist:19-20` | Already `1.0.2`. |
| Text tables | `Resources/text/*.json` | All 17 complete; zh-Hant cells populated; `SYS_VERSION_000` already `Ver.1.0.2`. |
