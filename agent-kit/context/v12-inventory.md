# v1.2 inventory (unit 2 prep)

## Reference (reflux-player 0.2.6 = game 1.0.2)
- `DGRules.h/.cpp`: game_t G, all rule logic (already ported to `native/Sources/Rules.swift` as top-level funcs on global `G`).
- `DGMatch.cpp` UDGDirector: Match/Bottles/Shuffle/Cards/UseCard/PickGlass/LoadingPause/Drink/DrawCards/FamRule/Growth; board + sprites via `MatchWorldView` (already ported: tray/glass/shuffle/effects/glassAtPoint/bottleAt).
- `DGMatchUI.cpp/.h`: UDGHandAnim (WB_PlayerAnimation), UDGChoice (WB_Choise), UDGRightHand (WB_ChoiseHandItem_Right), UDGCardPanel (WB_CommonDialogue), UDGCardView (WB_MainGame_SkillCard), UDGHand (WB_MainGame_BeforeStart_V2), UDGBonus (WB_MainGame_DrinkDeckBonus), UDGRound (WB_MainGame_RountTurnCount), UDGRule (WB_MainGame_CurrentFamRule), UDGHelp (WB_Guide_Button), UDGHelpPage (WB_MainGame_FamTrickHelpDialog/WB_SoulTrickHelpDialog), UDGScore (WB_MainGame->Score_Fam/Score_Player).
- `DGMenus.cpp`: UDGSettingMenu (WB_Setting: tabs TabBasic/TabSound/TabLanguage, rows Row_* from WB_Setting.json, DefaultButton/DecideButton/BackButton, WB_Setting_OptionList, WB_Setting_ChoiceButton), UDGOptionRow, UDGVolumeRow, UDGLanguageSelect, WB_GameMenu, WB_Setting_Confirm.
- `DGUI.cpp`: EDGSet enum order = Quality, WindowMode, Resolution, FrameRate, TextSpeed, VolMaster, VolBGM, VolSE, VolVoice, Language, LookSensitivity, LookInvert, Keyboard, SpecialEffect, SearchFOV, SearchSpeed (16). Defaults: Q2 W0 Res4 FR1 Text1 Vol100x4 Lang"" LookSens30 Invert0 Keyboard0 SpecialEffect1 SearchFOV80 SearchSpeed100.
- Settings usage: LookSensitivity -> walk look (Steps[10] = .2,.4,.6,.8,1,1.25,1.5,1.75,2,2.5 * 3.75); SearchSpeed -> walk speed 280*clamp(50..130)/100; SearchFOV -> walk FOV clamp(70..110); SpecialEffect -> effect ON/OFF; volumes -> SE/BGM scale.
- 1.0.2 rules: `DA_MainGameRule.json` HardModifiers `FamSkillsIgnoringFamAlcoholCondition: ["DA_FamSkillItem_0006"]`, `FamSkillComboWeightMultipliers: [{SkillItem:"DA_FamSkillItem_0006", Multiplier:2}]`.

## Native files to touch
- `Rules.swift`: `rule_ok` (Ast aquila ignore alcohol condition in hard mode), `rule_weight2` + `rule_suggest` combo weighting for Astaquila (Strong only).
- `GameData.swift`: reads HardModifiers (famSkillsIgnoringFamAlcoholCondition, famSkillComboWeightMultipliers) - already parsed, need accessor / ids.
- `Settings.swift` (new): EDGSet orders/defaults, UserDefaults persistence (UserDefaults.standard "dg.settings.v" + language), clamp.
- `WB_Setting` screen via WBTreeView: `Flow.showSettings()`; hooks Button_Setting. Rows use WB_Setting_OptionRow / WB_Setting_VolumeRow components (expanded automatically by WBStore). Option rows need ValueText update, volume rows NavText/Slider update, tabs switch UINavSwitcher, selected image on tabs, Defaults/Decide/Back, WB_Setting_Confirm dialog when dirty, OptionList for option rows.
- `Walk.swift` BarWalkController: fovX (default 69 -> FOV setting?), speedMul, lookSens; wire `Settings.shared.searchFOV`, `searchSpeed`, `lookSensitivity`.
- `MatchUI.swift`: replace stub BattleView with real WB-based BattleView + match flow; uses MatchWorldView, WBTreeView, WBStore.component, Rules.swift globals, TextDB.
- `WB_MainGame`, `WB_MainGame_BeforeStart_V2`, `WB_GameMenu`, `WB_GameMenu_OpenButton`, `WB_MainGame_SuggestFamRule`, `WB_Choise`, `WB_ChoiseHandItem_Right`, `WB_PlayerAnimation`, `WB_CommonDialogue`, `WB_MainGame_SkillCard`, `WB_MainGame_DrinkDeckBonus`, `WB_MainGame_DrinkResult`, `WB_MainGame_RountTurnCount`, `WB_MainGame_CurrentFamRule`, `WB_CoinFlip`, `WB_CoinFlipResult`, `WB_GameOver`, `WB_LevelUpOk`, `WB_Common_Frame`, `WB_Common_TrickCancelButton`, `WB_Coin`, `WB_CommonOperateGuide`.
