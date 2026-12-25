# v1.2 Settings UI (unit 6) — original behavior + native mapping notes

Reference: `reflux-player/Player/Source/DrunkenGoddess/DGMenus.cpp` (UDGSettingMenu, UDGOptionRow,
UDGVolumeRow, UDGOptionList), `DGMenus.h`, `DGUI.cpp` (Open/Close/Confirm/ApplySettings/SaveSettings),
and `Resources/wb/WB_Setting*.json`.

## Open / close
- Title: `Button_Setting` -> `U->Open("WB_Setting", 120)` + `Director()->TitleRemark("CS_Title_Settings")`.
  (DGMenus.cpp:178). Title overlay persists; WB_Setting is a full 1920x1080 screen with
  InputBlocker + BackgroundBlur + BackgroundImage + Content + WB_Common_Frame.
- `WB_Setting_OptionList` / `WB_Setting_Confirm` are separate screens opened at Z 140 / 120.
- OnBack: if `Dirty()` is false -> SE CancelSelected + Close.
  If dirty -> `Confirm("UI", "SYS_05BTN_SET_060", { b in if b { ApplySettings(Pending, Lang); SaveSettings() }; Close })`.
  (i.e. Back with changes asks to save; Yes applies+saves then closes; No discards and closes.)
- DecideButton -> `ApplySettings(Pending, Lang); SaveSettings(); Changed()` (stays on screen,
  DecideButton becomes disabled since not dirty anymore).
- DefaultButton -> `Defaults()`: if Tab == 2 (Language) set `Lang = "en"`, else for every
  slot i where `(VolMaster <= i <= VolVoice) == (Tab == 1)` set `Pending[i] = Defaults()[i]`; Changed().
- Tabs TabBasic/TabSound/TabLanguage -> `SetTab(T)`:
  - clamp T 0..2
  - tab SelectedImage visible iff I == Tab (HitTestInvisible vs Collapsed), RenderOpacity 1
  - `UINavSwitcher.ActiveWidgetIndex = Tab`
  - DescriptionText loc = UI `SYS_05BTN_SET_02<Tab>` (020/021/022)
- Q/E / shoulder keys: cycle tab ((Tab + D + 3) % 3) after clearing focus; SE SwitchTab. (Mobile touch
  has no keys; optional hardware-keyboard hook.)
- DecideButton `SetIsEnabled(Dirty())` where `Dirty() = Pending != Settings->V || Lang != FDGData::Language()`.
- `Changed()` refreshes all rows and language selection marks, and updates DecideButton enabled.

## Row binding (UDGSettingMenu::Ready)
- Option rows (`WB_Setting_OptionRow`, expanded by WBStore): list of names:
  Row_Quality, Row_WindowMode, Row_Resolution, Row_FrameRate, Row_SpecialScreenEffect,
  Row_TextSpeed, Row_LookInvert, Row_KeyboardLayout.
  Phone (not SupportsWindowedMode): hide Row_WindowMode and Row_KeyboardLayout (Collapsed).
  Each has `Item` prop (DGSet raw value; missing = 0).
- Volume rows (`WB_Setting_VolumeRow`): Row_LookSensitivity, Row_SearchFieldOfView,
  Row_SearchMoveSpeed, Row_VolumeMaster, Row_VolumeBGM, Row_VolumeSE, Row_VolumeVoice.
  Props: Item (default 5), MinValue (0), MaxValue (100), Interval (5); JSON values:
  LookSensitivity Item=10 Min=10 Interval=10 (max default 100)
  SearchFOV Item=14 Min=70 Max=110 (interval default 5)
  SearchMoveSpeed Item=15 Min=50 Max=130 Interval=10
  volumes Item 5,6,7,8 default 0..100 / 5.
- Language buttons: filled dynamically into `LanguageButtonPanel` (UniformGridPanel) in PageLanguage:
  component `WB_Setting_ChoiceButtonLang` with ComponentText = UI `SYS_05BTN_LNG_<000..140>`;
  name `Lang_<i>`; grid Row = i/4, Col = i%4, HorizontalAlignment = Fill.
  Clicking a Lang sets `Lang = UI.Languages[i].Key; Changed()` (does NOT change live language
  until Decide/Back-Yes applies). SelectedImage visibility marks current pending Lang.

## Option rows
- Component has children: SizeBox_Root > NavButton(UINavButtonBase) > HBox > NavText(BCS_FitTextBlock),
  ValueText(TextBlock), ArrowText(TextBlock). ComponentText override maps to NavText; LabelText
  override maps to Label (only VolumeRow has Label). `ValueText` starts with src VALUE and
  ArrowText with src "▼".
- Label text: NavText from ComponentText override at expansion.
- Refresh: `ValueText = Options(Item)[min(Pending[Item], O.Num()-1)]` (for Resolution clamp too;
  other items assume valid option index).
- OnPress (NavButton) -> Drop(row): opens `WB_Setting_OptionList` Z=140, fills with
  Options(Item) as `WB_Setting_ChoiceButton` children name `Item_<i>`, text NavText, Pick(i == Sel)
  (SelectedImage visibility HitTestInvisible/Collapsed + RenderOpacity 1/0), padding (0,2) each;
  on press -> Close list + `Pending[Item] = I; Changed()`. Focus selected item if any.
  List position tick: rooted at canvas; `ListRoot.WidthOverride = rowRect.width`; position
  (rowRect.x, rowRect.bottom + h + 4 > stageH ? rowRect.y - h - 4 : rowRect.bottom + 4);
  RenderOpacity = 0 then after age > 0.05 -> 1. OnBack: SE CancelSelected + Close.
- OnStep/D (keyboard/gamepad left/right, not touch): cycle
  `(min(Pending[Item], N-1) + D + N) % N`, SE MoveSlider, Changed.

## Volume rows
- Component children: SizeBox_Root > Overlay_Root > NavButton(UINavButtonBase), HBox >
  Label(BCS_FitTextBlock), NavText(TextBlock), LeftArrowButton(Button), Slider(Slider),
  RightArrowButton(Button).
- Bind: Item = VarF("Item", 5), Min = VarF("MinValue",0), Max = VarF("MaxValue",100),
  Step = VarF("Interval",5).
  NavButton OnPress = no-op; SoundClick FocusButton.
  NavButton OnStep(D) -> Set(Pending[Item] + D*Step).
  LeftArrowButton (-1) / RightArrowButton (+1): non-navigable, SoundClick MoveSlider,
  OnPress -> Set(Pending[Item] + D*Step).
  Slider: min 0 max 1 step Step/(Max-Min); OnValueChanged -> Slid(V):
  Set(round((Min + V*(Max-Min))/Step)*Step).
- Set(V): N = round(clamp(V, Min, Max)); if N != Pending[Item] { Pending[Item] = N; SE; Changed() }
  else Refresh().
- Refresh: NavText = FromInt(Pending[Item]) + ("%" only if Item == SearchSpeed(15));
  Slider.Value = (V - Min)/(Max - Min).
- Note: values are stepped via clamp/round; all volume rows display plain number except
  SearchMoveSpeed which has "%" suffix.

## Row expansion as already handled by WBStore
- `WBStore.shared.screen("WB_Setting")` expands every `WB_*` child via `expand()`:
  component roots get overrides via `applyOverrides` (ComponentText -> NavText / LabelText -> Label,
  widths/heights, button style/text colors). Need to verify that OptionRow's ValueText/ArrowText
  and VolumeRow's Label/NavText receive the right text mappings; VolumeRow `LabelText` maps to
  "Label" and OptionRow `ComponentText` maps to "NavText" — already in mapText.
- Selectors: component root keeps the node name (Row_Quality etc). `find("Row_Quality")` returns
  expanded component root (cls=WB_Setting_OptionRow, compClass=WB_Setting_OptionRow).
  For OptionRow: NavButton is root's descendant; ValueText direct descendant; for VolumeRow:
  Label, NavText, LeftArrowButton, RightArrowButton, Slider descendants.
- Tab buttons: TabBasic/TabSound/TabLanguage are WB_Setting_TabButton roots with SelectedImage
  (Visibility 1 initially, should be toggled to 3 HitTestInvisible / 1 Collapsed), Label
  (Visibility 3), SectionButton (Button) clickable. Note original `Pick()` toggles visibility
  and render opacity.
- Language buttons: `WB_Setting_ChoiceButtonLang` has SelectedImage Visibility=1 default, and
  Pick marks selected by Visibility = HitTestInvisible (3) / Collapsed (1) and RenderOpacity 1/0.
- Language panel `LanguageButtonPanel` is a `UniformGridPanel` inside `SizeBox_0` in PageLanguage.

## Data / persistence (already Settings.swift unit 5)
- Pending = Settings.shared.values, Lang = Settings.shared.effective language column?
  Original `Lang = FDGData::Language()` (the live text language, default "en" when stored "").
  Settings.apply(values:language:) mirrors original apply semantics; use Settings.shared.language
  vs effectiveLanguage carefully: apply with empty string keeps stored language; for initial
  pending Lang use `Settings.shared.effectiveLanguage` (strings in select UI; "en" default).
- `Dirty()` in native: pending != Settings.shared.values || lang != Settings.shared.effectiveLanguage?
  Original compares `Lang != FDGData::Language()`. FDGData::Language() is the active language set at
  startup ("" -> "en"); Settings.effectiveLanguage matches ("en" when empty). Note apply() only
  stores language when non-empty and different from effectiveLanguage, so pending "en" on initial
  empty stored lang is not dirty unless changed.

## Native implementation plan (unit 6)
- New `SettingsUI.swift` (or extension in Flow.swift):
  - `final class SettingsController` owning the `WBTreeView`, pending values `[Int]`, pending lang.
  - `showSettings(from: StageVC)` builds `WBTreeView(screen: WBStore.shared.screen("WB_Setting"))`,
    hides Row_WindowMode/Row_KeyboardLayout, binds 8 option rows + 7 volume rows, fills 15 language
    buttons into LanguageButtonPanel, wires tabs/Default/Decide/Back, calls SetTab(0)/Changed().
  - Option row press -> drop OptionList (full-screen transparent overlay with ListRoot at computed
    frame) using WBStore.component("WB_Setting_OptionList") + dynamic `WB_Setting_ChoiceButton`
    components added with `addDynamicChild` (or a second WBTreeView layered over stage).
  - Volume row arrows -> adjust pending by step; also slider drag/tap support: WBNodeView currently
    only draws slider; need touch handling for Slider (tap/drag maps value 0..1 -> step).
    Emulate USlider: OnValueChanged(F) -> round((Min + F*(Max-Min))/Step)*Step -> Set; only sound /
    Changed when value actually changes, else just Refresh. Slider Value prop normalized 0..1.
  - Note original title remark script CS_Title_Settings (Resources/data/Scripts.json): picks one
    random branch of 0/1/2/3 and shows Dialogue SYS_SETTINGS_000/010/020/030 with Auto:true in the
    WB_Setting/WB_Title WB_MainGame_DialogueText widget; native has no script/voice runtime yet.
  - Confirm dialog for Back when dirty reuses `WBStore.component("WB_Setting_Confirm")` (same as
    Flow.confirmSkip pattern), message UI/SYS_05BTN_SET_060, Yes applies+saves+closes, No closes.
  - Sounds (SE): native has no audio subsystem yet; note as approximation/unimplemented until audio
    unit (disclose in evidence).
  - Title Button_Setting hook: replace toast with `showSettings()`; original also calls
    `Director()->TitleRemark("CS_Title_Settings")` (DGScript.cpp:118) which stops the current
    director script, spawns script "CS_Title_Settings" and runs it; scripts find the dialogue
    widget on WB_Title / WB_Setting via `WB_MainGame_DialogueText` (DGScript.cpp:306), so the
    remark line is voiced/subtitled there while the settings screen is open. The native port has
    no script/voice subsystem yet -> open settings screen now; remark line deferred (disclose).
  - On language change applied: TextDB setLanguage -> all WB trees' texts need refresh (reload
    screen or re-resolve text keys). Original `RefreshTexts()` on all stack screens. In native,
    WBNodeView resolves Text keys at draw time? Check WBNodeView.text property: it likely reads
    `TextDB.shared.resolve(node.props["Text"])` each draw; verify and call setNeedsDisplay/relayout
    recursively after ApplySettings.
