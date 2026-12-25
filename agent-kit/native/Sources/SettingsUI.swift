import UIKit

// MARK: - v1.2 WB_Setting UI (unit 6)
// Ports UDGSettingMenu / UDGOptionRow / UDGVolumeRow / UDGOptionList from
// DGMenus.cpp on top of the shared WBTreeView renderer.
//   Tabs: TabBasic / TabSound / TabLanguage (UINavSwitcher pages PageBasic/PageSound/PageLanguage)
//   Option rows: Row_Quality, Row_Resolution, Row_FrameRate, Row_SpecialScreenEffect,
//                Row_TextSpeed, Row_LookInvert (Row_WindowMode/Row_KeyboardLayout hidden on phone)
//   Volume rows: Row_LookSensitivity, Row_SearchFieldOfView, Row_SearchMoveSpeed,
//                Row_VolumeMaster, Row_VolumeBGM, Row_VolumeSE, Row_VolumeVoice
//   Footer: DefaultButton, DecideButton (enabled only when dirty), BackButton (confirm when dirty)
// Sound effects for row editing are deferred until the audio subsystem lands.

final class SettingsController {
    weak var stageVC: StageVC?
    let tree: WBTreeView
    var pending: [Int]
    var pendingLang: String
    var tab = 0
    var optionListTree: WBTreeView? = nil
    var confirmTree: WBTreeView? = nil

    private var langRows: [WBNodeView] = []
    private var sliderItems: [ObjectIdentifier: DGSet] = [:]

    static let tabNames = ["TabBasic", "TabSound", "TabLanguage"]
    static let optionRows: [(String, DGSet)] = [
        ("Row_Quality", .quality),
        ("Row_WindowMode", .windowMode),
        ("Row_Resolution", .resolution),
        ("Row_FrameRate", .frameRate),
        ("Row_SpecialScreenEffect", .specialEffect),
        ("Row_TextSpeed", .textSpeed),
        ("Row_LookInvert", .lookInvert),
        ("Row_KeyboardLayout", .keyboard)
    ]
    static let volumeRows: [(String, DGSet)] = [
        ("Row_LookSensitivity", .lookSensitivity),
        ("Row_SearchFieldOfView", .searchFOV),
        ("Row_SearchMoveSpeed", .searchSpeed),
        ("Row_VolumeMaster", .volMaster),
        ("Row_VolumeBGM", .volBGM),
        ("Row_VolumeSE", .volSE),
        ("Row_VolumeVoice", .volVoice)
    ]

    init?(stage: StageVC) {
        guard let def = WBStore.shared.screen("WB_Setting") else { return nil }
        self.stageVC = stage
        let t = WBTreeView(screen: def)
        self.tree = t
        self.pending = Settings.shared.values
        self.pendingLang = Settings.shared.effectiveLanguage
        configureTreeForSettings()
        bindOptionRows()
        bindVolumeRows()
        buildLanguageButtons()
        bindTabsAndFooter()

        t.frame = stage.stage.bounds
        t.onSliderChange = { [weak self] view, fraction in self?.handleSlider(view, fraction) }
        setTab(0, relayout: false)
        changed()
    }

    // MARK: Setup

    private func configureTreeForSettings() {
        // Keep the switcher panel size stable across tabs: measure every page so the
        // 1500x350 language grid determines the panel width on Basic/Sound too.
        tree.find("UINavSwitcher")?.node.props["_measureAllPages"] = true
        // WidgetSwitcherSlot in this screen omits alignment, which WBView's overlayRect
        // treats as top-left/sized-to-desired; the three pages are designed to fill the
        // switcher (Basic/Sound split into two fill columns, Language centers its grid).
        for name in ["PageBasic", "PageSound", "PageLanguage"] {
            guard let page = tree.find(name) else { continue }
            var slot = page.node.slot ?? [:]
            slot["HorizontalAlignment"] = 0
            slot["VerticalAlignment"] = 0
            page.node.slot = slot
        }
    }

    private func bindOptionRows() {
        for (name, item) in SettingsController.optionRows {
            if item.hiddenOnPhone {
                tree.show(name, false)
                continue
            }
            guard let row = tree.find(name) else { continue }
            if let btn = tree.button(in: row, named: "NavButton") {
                btn.onPress = { [weak self, weak row] in
                    guard let self = self, let row = row else { return }
                    self.showOptionList(for: item, rowView: row)
                }
            }
        }
    }

    private func bindVolumeRows() {
        for (name, item) in SettingsController.volumeRows {
            guard let row = tree.find(name) else { continue }
            tree.button(in: row, named: "NavButton")?.onPress = { }
            tree.button(in: row, named: "LeftArrowButton")?.onPress = { [weak self] in
                self?.stepVolume(item, -1)
            }
            tree.button(in: row, named: "RightArrowButton")?.onPress = { [weak self] in
                self?.stepVolume(item, 1)
            }
            if let slider = tree.find(row, "Slider") {
                sliderItems[ObjectIdentifier(slider)] = item
            }
        }
    }

    private func buildLanguageButtons() {
        guard let panel = tree.find("LanguageButtonPanel") else { return }
        for (i, lang) in Settings.languages.enumerated() {
            guard let node = WBStore.shared.component(
                "WB_Setting_ChoiceButtonLang",
                overrides: ["ComponentText": ["table": "UI", "key": "SYS_05BTN_LNG_" + lang.key]]
            ) else { continue }
            node.name = "Lang_\(i)"
            let v = panel.addDynamicChild(node)
            if let btn = tree.button(in: v, named: "NavButton") {
                btn.onPress = { [weak self] in self?.pickLanguage(i) }
            }
            langRows.append(v)
        }
        tree.relayout()
    }

    private func bindTabsAndFooter() {
        for (i, name) in SettingsController.tabNames.enumerated() {
            guard let root = tree.find(name) else { continue }
            tree.button(in: root, named: "SectionButton")?.onPress = { [weak self] in self?.setTab(i) }
        }
        tree.onClick("DefaultButton") { [weak self] in self?.resetDefaults() }
        tree.onClick("DecideButton") { [weak self] in self?.decide() }
        tree.onClick("BackButton") { [weak self] in self?.back() }
    }

    // MARK: State / refresh

    var dirty: Bool {
        pending != Settings.shared.values || pendingLang != Settings.shared.effectiveLanguage
    }

    private func rowName(for s: DGSet) -> String? {
        if let r = SettingsController.optionRows.first(where: { $0.1 == s }) { return r.0 }
        if let r = SettingsController.volumeRows.first(where: { $0.1 == s }) { return r.0 }
        return nil
    }

    private func setImageSelected(_ v: WBNodeView?, _ selected: Bool) {
        guard let v = v else { return }
        v.visOverride = selected ? 3 : 1
        v.animVis = nil
        v.isHidden = !selected
        v.node.props["RenderOpacity"] = selected ? 1.0 : 0.0
        v.applyVisual()
        v.setNeedsDisplay()
    }

    private func refreshRow(_ s: DGSet) {
        guard let name = rowName(for: s), let row = tree.find(name) else { return }
        let value = pending[s.rawValue]
        if s.isOptionRow {
            if let vt = tree.find(row, "ValueText") {
                vt.dynamicText = Settings.displayValue(s, value)
                vt.setNeedsDisplay()
            }
        } else if s.isVolumeRow {
            if let nt = tree.find(row, "NavText") {
                nt.dynamicText = Settings.displayValue(s, value)
                nt.setNeedsDisplay()
            }
            let r = Settings.range(for: s)
            let norm = Double(value - r.min) / Double(max(1, r.max - r.min))
            if let sl = tree.find(row, "Slider") {
                sl.node.props["Value"] = norm
                sl.setNeedsDisplay()
            }
        }
    }

    private func refreshAllRows() {
        for (_, s) in SettingsController.optionRows where !s.hiddenOnPhone { refreshRow(s) }
        for (_, s) in SettingsController.volumeRows { refreshRow(s) }
        tree.relayout()
    }

    func pickLanguage(_ index: Int) {
        guard Settings.languages.indices.contains(index) else { return }
        pendingLang = Settings.languages[index].code
        changed()
    }

    private func refreshLanguages() {
        for (i, row) in langRows.enumerated() {
            let code = i < Settings.languages.count ? Settings.languages[i].code : ""
            setImageSelected(tree.find(row, "SelectedImage"), code == pendingLang)
        }
    }

    func changed() {
        refreshAllRows()
        refreshLanguages()
        tree.setEnabled("DecideButton", dirty)
    }

    // MARK: Tabs

    func setTab(_ index: Int, relayout: Bool = true) {
        let t = max(0, min(2, index))
        tab = t
        for (i, name) in SettingsController.tabNames.enumerated() {
            guard let root = tree.find(name) else { continue }
            setImageSelected(tree.find(root, "SelectedImage"), i == t)
        }
        tree.find("UINavSwitcher")?.node.props["ActiveWidgetIndex"] = t
        if let desc = tree.find("DescriptionText") {
            desc.dynamicText = uiT("SYS_05BTN_SET_02\(t)")
            desc.setNeedsDisplay()
        }
        if relayout { tree.relayout() }
    }

    // MARK: Option rows

    func showOptionList(for s: DGSet, rowView: WBNodeView) {
        closeOptionList()
        guard let listNode = WBStore.shared.component("WB_Setting_OptionList"),
              let stage = stageVC?.stage else { return }
        let options = Settings.options(for: s)
        guard !options.isEmpty else { return }
        let list = WBTreeView(component: listNode)
        list.frame = stage.bounds
        guard let panel = list.find("ItemPanel"), let listRoot = list.find("ListRoot") else { return }
        let selected = max(0, min(pending[s.rawValue], options.count - 1))
        for (i, label) in options.enumerated() {
            guard let item = WBStore.shared.component(
                "WB_Setting_ChoiceButton",
                overrides: ["ComponentText": label]
            ) else { continue }
            item.name = "Item_\(i)"
            var slot = item.slot ?? [:]
            var pad = asDict(slot["Padding"]) ?? [:]
            pad["Top"] = 2.0
            pad["Bottom"] = 2.0
            slot["Padding"] = pad
            item.slot = slot
            let v = panel.addDynamicChild(item)
            setImageSelected(list.find(v, "SelectedImage"), i == selected)
            if let btn = list.button(in: v, named: "NavButton") {
                btn.onPress = { [weak self] in self?.pickOption(s, i) }
            }
        }
        let rowRect = rowView.convert(rowView.bounds, to: stage)
        listRoot.node.props["WidthOverride"] = rowRect.width
        listRoot.node.props["bOverride_WidthOverride"] = true
        var slot = listRoot.node.slot ?? [:]
        slot["bAutoSize"] = true
        var ld = asDict(slot["LayoutData"]) ?? [:]
        ld["Anchors"] = ["Minimum": [0.0, 0.0], "Maximum": [0.0, 0.0]]
        ld["Alignment"] = [0.0, 0.0]
        ld["Offsets"] = ["Left": rowRect.minX, "Top": rowRect.maxY + 4, "Right": 0.0, "Bottom": 0.0]
        slot["LayoutData"] = ld
        listRoot.node.slot = slot
        list.relayout()
        let listH = listRoot.layoutFrame.height
        var y = rowRect.maxY + 4
        if y + listH > stage.bounds.height {
            y = rowRect.minY - listH - 4
        }
        if listH <= stage.bounds.height {
            y = max(0, min(y, stage.bounds.height - listH))
        } else {
            y = max(0, y)
        }
        ld["Offsets"] = ["Left": rowRect.minX, "Top": y, "Right": 0.0, "Bottom": 0.0]
        slot["LayoutData"] = ld
        listRoot.node.slot = slot
        list.relayout()
        list.onBackgroundTap = { [weak self] in self?.closeOptionList() }
        stage.addSubview(list)
        optionListTree = list
    }

    func closeOptionList() {
        optionListTree?.removeFromSuperview()
        optionListTree = nil
    }

    func pickOption(_ s: DGSet, _ index: Int) {
        let options = Settings.options(for: s)
        guard options.indices.contains(index) else { closeOptionList(); return }
        pending[s.rawValue] = index
        closeOptionList()
        changed()
    }

    // MARK: Volume rows

    func stepVolume(_ s: DGSet, _ direction: Int) {
        let r = Settings.range(for: s)
        setVolume(s, pending[s.rawValue] + direction * r.step)
    }

    func setVolume(_ s: DGSet, _ raw: Int) {
        let r = Settings.range(for: s)
        let n = min(max(raw, r.min), r.max)
        if n != pending[s.rawValue] {
            pending[s.rawValue] = n
            changed()
        } else {
            refreshRow(s)
        }
    }

    private func handleSlider(_ view: WBNodeView, _ fraction: CGFloat) {
        guard let s = sliderItems[ObjectIdentifier(view)] else { return }
        let r = Settings.range(for: s)
        let f = Double(min(1, max(0, fraction)))
        let raw = Double(r.min) + f * Double(r.max - r.min)
        let stepped = Int((raw / Double(r.step)).rounded()) * r.step
        setVolume(s, stepped)
    }

    // MARK: Defaults / apply / back

    func resetDefaults() {
        if tab == 2 {
            pendingLang = "en"
        } else {
            let d = Settings.defaults()
            let volMin = DGSet.volMaster.rawValue, volMax = DGSet.volVoice.rawValue
            for i in 0..<Settings.count {
                let isVolume = i >= volMin && i <= volMax
                if isVolume == (tab == 1) { pending[i] = d[i] }
            }
        }
        changed()
    }

    private func applyPending() {
        Settings.shared.apply(values: pending, language: pendingLang)
        Settings.shared.save()
        pending = Settings.shared.values
        pendingLang = Settings.shared.effectiveLanguage
        stageVC?.refreshAllTexts()
        setTab(tab, relayout: false)
        changed()
    }

    func decide() {
        guard dirty else { return }
        applyPending()
    }

    func back() {
        if optionListTree != nil { closeOptionList(); return }
        if dirty {
            showConfirm()
        } else {
            close()
        }
    }

    func showConfirm() {
        guard confirmTree == nil,
              let node = WBStore.shared.component("WB_Setting_Confirm"),
              let stage = stageVC?.stage else { return }
        let dlg = WBTreeView(component: node)
        dlg.frame = stage.bounds
        dlg.setText("MessageText", uiT("SYS_05BTN_SET_060"))
        dlg.onClick("YesButton") { [weak self] in
            guard let self = self else { return }
            self.closeConfirm()
            self.applyPending()
            self.close()
        }
        dlg.onClick("NoButton") { [weak self] in
            guard let self = self else { return }
            self.closeConfirm()
            self.close()
        }
        stage.addSubview(dlg)
        confirmTree = dlg
    }

    func closeConfirm() {
        confirmTree?.removeFromSuperview()
        confirmTree = nil
    }

    func close() {
        closeOptionList()
        closeConfirm()
        tree.removeFromSuperview()
        if stageVC?.settings === self {
            stageVC?.settings = nil
        }
    }

    // MARK: Debug UI self-test (DG_SCREEN=settings DG_STEP=6)

    func runUITest() {
        var pass = 0, fail = 0
        func check(_ ok: Bool, _ what: String) {
            if ok { pass += 1 } else { fail += 1 }
            NSLog("V12UITEST %@ %@", ok ? "PASS" : "FAIL", what)
        }
        guard let vc = stageVC else { return }
        check(!dirty, "initial state is clean")
        let decideNav = tree.button(named: "DecideButton")
        check(decideNav?.node.props["_disabled"] != nil, "DecideButton disabled initially")
        check(tree.find("Row_WindowMode")?.collapsed == true && tree.find("Row_KeyboardLayout")?.collapsed == true,
              "phone hides Row_WindowMode and Row_KeyboardLayout")
        check(tree.find("Row_SpecialScreenEffect") != nil && tree.find("Row_SearchFieldOfView") != nil
              && tree.find("Row_SearchMoveSpeed") != nil && tree.find("Row_LookSensitivity") != nil,
              "1.0.1 rows present (SpecialEffect/FOV/MoveSpeed/LookSensitivity)")

        // Option row: open WB_Setting_OptionList from Row_Quality, pick a different option.
        let q0 = pending[DGSet.quality.rawValue]
        let qTarget = q0 == 0 ? 2 : 0
        if let row = tree.find("Row_Quality") {
            tree.button(in: row, named: "NavButton")?.onPress?()
        }
        check(optionListTree != nil, "Row_Quality opens option list")
        let expectedCount = Settings.options(for: .quality).count
        check(optionListTree?.find("Item_\(expectedCount - 1)") != nil,
              "option list filled with \(expectedCount) choices")
        if let item = optionListTree?.find("Item_\(qTarget)") {
            optionListTree?.button(in: item, named: "NavButton")?.onPress?()
        }
        check(optionListTree == nil, "picking an option closes the list")
        check(pending[DGSet.quality.rawValue] == qTarget, "quality pending changed to \(qTarget)")
        check(tree.find(tree.find("Row_Quality")!, "ValueText")?.text == Settings.displayValue(.quality, qTarget),
              "Row_Quality ValueText reflects \(Settings.displayValue(.quality, qTarget))")
        check(dirty && tree.button(named: "DecideButton")?.node.props["_disabled"] == nil,
              "DecideButton enabled when dirty")

        // Volume row arrows: SearchMoveSpeed +10% (50...130 step 10).
        let sp0 = pending[DGSet.searchSpeed.rawValue]
        let spExpected = sp0 < 130 ? sp0 + 10 : sp0 - 10
        if let row = tree.find("Row_SearchMoveSpeed") {
            tree.button(in: row, named: sp0 < 130 ? "RightArrowButton" : "LeftArrowButton")?.onPress?()
        }
        check(pending[DGSet.searchSpeed.rawValue] == spExpected, "Row_SearchMoveSpeed arrow -> \(spExpected)")
        check(tree.find(tree.find("Row_SearchMoveSpeed")!, "NavText")?.text == "\(spExpected)%",
              "Row_SearchMoveSpeed NavText shows \(spExpected)%")
        let spSlider = tree.find(tree.find("Row_SearchMoveSpeed")!, "Slider")
        check(abs(num(spSlider?.node.props["Value"], -1) - Double(spExpected - 50) / 80.0) < 0.001,
              "Row_SearchMoveSpeed slider normalized \(spExpected)")

        // Volume row slider: SearchFieldOfView dragged to an extreme (70..110 step 5).
        let fov0 = pending[DGSet.searchFOV.rawValue]
        let fovTarget = fov0 == 70 ? 110 : 70
        let fovFrac: CGFloat = fovTarget == 70 ? 0.0 : 1.0
        if let row = tree.find("Row_SearchFieldOfView"), let sl = tree.find(row, "Slider") {
            tree.onSliderChange?(sl, fovFrac)
        }
        check(pending[DGSet.searchFOV.rawValue] == fovTarget, "Row_SearchFieldOfView slider -> \(fovTarget)")
        check(tree.find(tree.find("Row_SearchFieldOfView")!, "NavText")?.text == "\(fovTarget)",
              "Row_SearchFieldOfView NavText shows \(fovTarget)")

        // Sound tab + Default resets only volumes (5..8), basic tab Default resets non-volumes.
        setTab(1)
        check(tree.find("UINavSwitcher")?.node.props["ActiveWidgetIndex"] as? Int == 1
              && tree.find("DescriptionText")?.text == uiT("SYS_05BTN_SET_021"),
              "TabSound activates page 1 + description 021")
        if let defBtn = tree.button(named: "DefaultButton") { defBtn.onPress?() }
        check(pending[DGSet.volMaster.rawValue] == 100 && pending[DGSet.volBGM.rawValue] == 100
              && pending[DGSet.volSE.rawValue] == 100 && pending[DGSet.volVoice.rawValue] == 100,
              "TabSound Default restores volume rows 100")
        setTab(0)
        if let defBtn = tree.button(named: "DefaultButton") { defBtn.onPress?() }
        check(pending[DGSet.quality.rawValue] == Settings.defaults()[DGSet.quality.rawValue]
              && pending[DGSet.searchSpeed.rawValue] == 100 && pending[DGSet.searchFOV.rawValue] == 80,
              "TabBasic Default restores non-volume rows incl. FOV 80/Speed 100")

        // Language tab: grid built, pick Japanese, decide applies/saves + refreshes texts.
        setTab(2)
        check(tree.find("Lang_0") != nil && tree.find("Lang_14") != nil, "language grid filled 15 buttons")
        let jaIndex = Settings.languages.firstIndex(where: { $0.code == "ja" }) ?? 1
        if let jaRow = tree.find("Lang_\(jaIndex)") {
            tree.button(in: jaRow, named: "NavButton")?.onPress?()
        }
        check(pendingLang == "ja" && dirty, "language pick ja marks dirty")
        check(tree.find(tree.find("Lang_\(jaIndex)")!, "SelectedImage")?.isHidden == false,
              "selected language button shows SelectedImage")
        if let dec = tree.button(named: "DecideButton") { dec.onPress?() }
        check(!dirty && tree.button(named: "DecideButton")?.node.props["_disabled"] != nil,
              "Decide saves and disables")
        check(Settings.shared.effectiveLanguage == "ja" && TextDB.shared.language == "ja"
              && uiT("SYS_05BTN_SET_075") == "低",
              "Decide applies ja language to TextDB (075 = 低)")
        let reread = Settings(defaults: .standard, keyPrefix: "dg.settings")
        check(reread.effectiveLanguage == "ja" && reread.values == pending,
              "Decide persisted settings + language to UserDefaults")
        let enIndex = Settings.languages.firstIndex(where: { $0.code == "en" }) ?? 0
        if let enRow = tree.find("Lang_\(enIndex)") {
            tree.button(in: enRow, named: "NavButton")?.onPress?()
        }
        if let dec = tree.button(named: "DecideButton") { dec.onPress?() }
        check(Settings.shared.effectiveLanguage == "en" && uiT("SYS_05BTN_SET_075") == "LOW",
              "switch back to en restores English option labels")
        setTab(0)

        // Back when clean closes; dirty Back shows confirm, No discards, Yes saves+closes.
        let savedBeforeNo = Settings.shared.values
        if let backBtn = tree.button(named: "BackButton") { backBtn.onPress?() }
        let closedClean = (vc.settings == nil)
        check(closedClean, "Back when clean closes WB_Setting and returns to title")
        vc.openSettings()
        guard let c2 = vc.settings else {
            check(false, "reopen settings for confirm flow")
            NSLog("V12UITEST SUMMARY %@ %d/%d PASS", fail == 0 ? "PASS" : "FAIL", pass, pass + fail)
            return
        }
        let a0 = c2.pending[DGSet.quality.rawValue]
        let aTarget = a0 == 0 ? 2 : 0
        if let row = c2.tree.find("Row_Quality") {
            c2.tree.button(in: row, named: "NavButton")?.onPress?()
        }
        if let item = c2.optionListTree?.find("Item_\(aTarget)") {
            c2.optionListTree?.button(in: item, named: "NavButton")?.onPress?()
        }
        if let backBtn = c2.tree.button(named: "BackButton") { backBtn.onPress?() }
        check(c2.confirmTree != nil && c2.confirmTree?.find("MessageText")?.text == uiT("SYS_05BTN_SET_060"),
              "dirty Back opens WB_Setting_Confirm with UI/SYS_05BTN_SET_060")
        if let noBtn = c2.confirmTree?.button(named: "NoButton") { noBtn.onPress?() }
        check(vc.settings == nil && Settings.shared.values == savedBeforeNo,
              "Confirm No discards pending changes and closes")

        vc.openSettings()
        guard let c3 = vc.settings else {
            check(false, "reopen settings for confirm Yes flow")
            NSLog("V12UITEST SUMMARY %@ %d/%d PASS", fail == 0 ? "PASS" : "FAIL", pass, pass + fail)
            return
        }
        let b0 = c3.pending[DGSet.quality.rawValue]
        let bTarget = b0 == 0 ? 1 : 0
        if let row = c3.tree.find("Row_Quality") {
            c3.tree.button(in: row, named: "NavButton")?.onPress?()
        }
        if let item = c3.optionListTree?.find("Item_\(bTarget)") {
            c3.optionListTree?.button(in: item, named: "NavButton")?.onPress?()
        }
        if let backBtn = c3.tree.button(named: "BackButton") { backBtn.onPress?() }
        let expectedSaved = c3.pending
        if let yesBtn = c3.confirmTree?.button(named: "YesButton") { yesBtn.onPress?() }
        let reread2 = Settings(defaults: .standard, keyPrefix: "dg.settings")
        check(vc.settings == nil && reread2.values == expectedSaved && reread2.value(.quality) == bTarget,
              "Confirm Yes applies+saves pending changes and closes")

        vc.openSettings()
        if let c4 = vc.settings {
            // Open each remaining tab for layout sanity and leave on Basic.
            c4.setTab(1); c4.setTab(2)
            let tabOK = c4.tab == 2 && c4.tree.find("DescriptionText")?.text == uiT("SYS_05BTN_SET_022")
            c4.setTab(0)
            check(tabOK && c4.tab == 0, "all three tabs switch with matching descriptions")
        }
        NSLog("V12UITEST SUMMARY %@ %d/%d PASS", fail == 0 ? "PASS" : "FAIL", pass, pass + fail)
    }
}

extension StageVC {
    func openSettings() {
        if settings != nil { return }
        guard let c = SettingsController(stage: self) else { return }
        settings = c
        stage.addSubview(c.tree)
        c.tree.relayout()
    }

    func refreshAllTexts() {
        func rec(_ v: UIView) {
            if let t = v as? WBTreeView { t.refreshAllText() }
            for s in v.subviews { rec(s) }
        }
        rec(stage)
    }

    func settingsDebugStep(_ step: Int) {
        guard let c = settings else { return }
        switch step {
        case 1:
            c.setTab(1)
        case 2:
            c.setTab(2)
        case 3:
            if let row = c.tree.find("Row_Quality") {
                c.showOptionList(for: .quality, rowView: row)
            }
        case 4:
            let target = c.pending[DGSet.quality.rawValue] == 0 ? 2 : 0
            c.pickOption(.quality, target)
            c.stepVolume(.searchSpeed, 1)
            c.stepVolume(.searchFOV, 1)
            c.setVolume(.lookSensitivity, 60)
        case 5:
            let target = c.pending[DGSet.quality.rawValue] == 0 ? 2 : 0
            c.pickOption(.quality, target)
            c.back()
        case 6:
            c.runUITest()
        case 7:
            // screenshot of the dirty state on the Sound tab
            c.setTab(1)
            c.stepVolume(.volMaster, -4)
            c.stepVolume(.volBGM, -2)
            c.stepVolume(.volSE, -4)
            c.stepVolume(.volVoice, -1)
        default:
            break
        }
    }
}
