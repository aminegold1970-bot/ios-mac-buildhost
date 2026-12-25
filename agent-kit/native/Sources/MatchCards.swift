import UIKit

// MARK: - Card view model (FDGCard in DGMatchUI.cpp)

struct MatchCardVM {
    let index: Int
    let type: Int
    let rank: Int
    let num: Int
    let usable: Bool
    let deny: Int        // 0 usable, 2 passive, 3 not drunk enough, 4 other deny
    let need: Int?       // RequiredAlcohol for active cards

    // FDGCard::Title / Text / Icon / Need (DGMatchUI.cpp lines 36-54)
    var title: String {
        let txt = TextDB.shared
        if num > 100 { return txt.text(table: "Trick", key: String(format: "SYS_00TRK_%d_00_%02d", num, rank + 1)) ?? "" }
        let a = txt.text(table: "Trick", key: String(format: "SYS_00TRK_%02d_00", num)) ?? ""
        let b = txt.text(table: "Trick", key: String(format: "SYS_00TRK_00_%02d", rank + 1)) ?? ""
        return b.isEmpty ? a : "\(a) \(b)"
    }
    var text: String {
        TextDB.shared.text(table: "Trick", key: String(format: "SYS_00TRK_%02d_%02d", num, rank + 1)) ?? ""
    }
    var icon: String {
        guard let def = GameData.shared.cardDef(type: type, rank: rank) else { return "T_CARD_I_99_Background" }
        if !def.icons.isEmpty { return def.icons[max(0, min(rank, def.icons.count - 1))] }
        if !def.fallbackIcon.isEmpty { return def.fallbackIcon }
        return "T_CARD_I_99_Background"
    }

    /// CardNum(T) (DGMatch.cpp): 101 for Demon's Liver, 201 for Bad Buzz, type+1 otherwise.
    static func cardNum(_ t: Int) -> Int { t == C.LIVER ? 101 : (t == C.BADBUZZ ? 201 : t + 1) }

    /// FDGCard CardOf(I, bAll)
    static func cardOf(_ i: Int, all: Bool = false) -> MatchCardVM? {
        guard i >= 0 && i < G.hand_n else { return nil }
        let t = G.hand[i].type
        let (ok, why) = card_usable(i)
        let usable = all || ok
        var deny = 0
        if !usable {
            let s = why ?? ""
            if s.hasPrefix("Not drunk") { deny = 3 }
            else if cards[t].passive != 0 { deny = 2 }
            else { deny = 4 }
        }
        let rank = card_rank(i)
        let def = GameData.shared.cardDef(type: t, rank: rank)
        let need: Int? = (def != nil && !(def!.req.isEmpty) && rank < def!.req.count) ? card_need(t, rank) : nil
        return MatchCardVM(index: i, type: t, rank: rank, num: cardNum(t), usable: usable, deny: deny, need: need)
    }

    /// Cards in hand; `count` limits how many to build (DrawCards snapshots the hand before drawing).
    static func hand(all: Bool = false, count: Int? = nil) -> [MatchCardVM] {
        let n = max(0, min(count ?? G.hand_n, G.hand_n))
        var out: [MatchCardVM] = []
        for i in 0..<n { if let vm = cardOf(i, all: all) { out.append(vm) } }
        return out
    }
}

// MARK: - Hand / card fan overlay (UDGHand + UDGCardView + UDGCardPanel)

final class MatchHandController {
    weak var host: WBTreeView?
    private(set) var scope: WBNodeView?
    private(set) var cards: [MatchCardVM] = []
    private var cardViews: [WBNodeView] = []
    private var manyViews: [WBNodeView] = []
    private var navMap: [ObjectIdentifier: Int] = [:]
    private var activeIdx = -1
    private var panelOpen = false
    private var rightDone = false
    private var storedFocusHandler: ((WBNodeView?) -> Void)?
    private var backOverride: (() -> Void)?
    private var rightGen = 0
    private var cardCost = 0
    // UDGHand::Discard state
    private var bDiscard = false
    private var discardMust = 0
    private var discardTicks: [Int] = []
    private var discardLocked: [Int] = []
    private var discardDone: (([Int]) -> Void)?

    var onPick: ((Int) -> Void)?
    var onBack: (() -> Void)?
    var onPickGlass: (() -> Void)?
    var onStatusCheck: (() -> Void)?
    /// View Hand (LoadingPause): cards are only to look at; taps never pick/consume.
    var readOnly = false
    var log: ((String) -> Void)?
    var after: ((Double, @escaping () -> Void) -> Void)?
    var animate: ((Double, @escaping () -> Void, @escaping () -> Void) -> Void)?

    var isOpen: Bool { scope != nil }
    var activeIndex: Int { activeIdx }
    var tickedCount: Int { discardTicks.count }
    var discardActive: Bool { bDiscard }
    var discardNeeded: Int { discardMust }
    var discardChosen: Int { discardTicks.count }

    deinit { }

    // MARK: open / close

    /// UDGHand::Ready (scope created once; later calls reuse the open widget, UDGHand::SetCards).
    @discardableResult
    func present(cards list: [MatchCardVM], cost: Int = 0, autoFocus: Bool = false, hideRight: Bool = false, back: (() -> Void)? = nil) -> Bool {
        guard let h = host else { return false }
        backOverride = back
        if scope == nil {
            guard let s = h.addComponent("WB_MainGame_BeforeStart_V2") else { return false }
            scope = s
            storedFocusHandler = h.onFocusChange
            h.onFocusChange = { [weak self] btn in self?.focusChanged(btn) }
            // UDGRightHand::Ready: NavButton onPress (discard confirm / OnPickGlass)
            if let rh = h.find(s, "WB_ChoiseHandItem_Right"), let nb = h.button(in: rh, named: "NavButton") {
                nb.onPress = { [weak self] in
                    guard let self = self, let h = self.host, self.scope != nil else { return }
                    if self.bDiscard { self.confirmDiscard(); return }
                    guard !self.rightDone else { return }
                    self.rightDone = true
                    if let r = self.findRight() {
                        if let hr = h.find(r, "Hand_R") { h.handChangeView(hr, "Choise_Yes", loop: false) }
                        h.play("Yes", scope: r)
                    }
                    let g = self.rightGen
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        guard let self = self, self.rightGen == g else { return }
                        self.log?("Match: SE ClickRightHand2\n")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                        guard let self = self, self.rightGen == g, self.scope != nil else { return }
                        self.onPickGlass?()
                    }
                }
            }
            if let b = h.button(in: s, named: "GameMenuOpenButton") {
                b.onPress = { [weak self] in
                    guard let self = self else { return }
                    if let bk = self.backOverride { bk() } else { self.onBack?() }
                }
            }
            if let b = h.button(in: s, named: "StatusCheckButton") {
                b.onPress = { [weak self] in
                    if let cb = self?.onStatusCheck { cb() } else { self?.log?("Match: status button pressed\n") }
                }
            }
        }
        guard let s = scope else { return false }
        rightGen += 1
        bDiscard = false; discardMust = 0; discardTicks = []; discardLocked = []; discardDone = nil
        rightDone = false
        panelOpen = false
        activeIdx = -1
        // UDGHand::Ready / SetCards: hide info panel + rule badge
        h.setVis(s, "WB_CommonDialogue", 1)
        h.setVis(s, "CurrentFamRule", 1)
        h.setVis(s, "DiscardMessageBox", 1)
        h.setVis(s, "WB_ChoiseHandItem_Right", hideRight ? 1 : 3)
        if let rh = h.find(s, "WB_ChoiseHandItem_Right") {
            if !hideRight { h.play("FadeIn", scope: rh) }
        }
        return setCards(list, cost: cost, autoFocus: autoFocus)
    }

    /// UDGHand::SetCards
    @discardableResult
    func setCards(_ list: [MatchCardVM], cost: Int = 0, autoFocus: Bool = false) -> Bool {
        guard let h = host, let s = scope, let switcher = h.find(s, "WidgetSwitcher") else { return false }
        cards = list
        cardCost = cost
        h.setVis(s, "WB_CommonDialogue", 1)
        panelOpen = false
        activeIdx = -1
        for v in manyViews { v.removeDynamicFromTree() }
        manyViews.removeAll()
        // collapse unused static cards from earlier pages? each page keeps its own card views
        let page = min(list.count, 11)
        h.setSwitcher(s, "WidgetSwitcher", page)
        let pageView = page < switcher.children.count ? switcher.children[page] : nil
        var nodes: [WBNodeView] = []
        if let pv = pageView {
            if page < 11 {
                nodes = pv.children.filter { $0.node.compClass == "WB_MainGame_SkillCard" }
            } else {
                // Overlay_Many: dynamic cards spread with angle -25..30 and translation X*600, X*X*125
                for i in 0..<list.count {
                    let x: CGFloat = list.count > 1 ? 2 * CGFloat(i) / CGFloat(list.count - 1) - 1 : 0
                    let angle = -25 + (30 - (-25)) * ((x + 1) / 2)
                    let ov: JObj = ["Angle": angle,
                                    "RenderTransform": ["Translation": [x * 600, x * x * 125]]]
                    guard let n = WBStore.shared.component("WB_MainGame_SkillCard", overrides: ov) else { continue }
                    n.slot = ["t": "OverlaySlot", "HorizontalAlignment": 2, "VerticalAlignment": 2]
                    let v = pv.addDynamicChild(n)
                    manyViews.append(v)
                    nodes.append(v)
                }
            }
        }
        cardViews = []
        navMap.removeAll()

        for i in 0..<min(list.count, nodes.count) {
            let node = nodes[i]
            let vm = list[i]
            configureCard(node, vm, index: i)
            cardViews.append(node)
        }
        // collapse unused static cards on this page
        if page < 11, nodes.count > list.count {
            for j in list.count..<nodes.count {
                nodes[j].visOverride = 1
                nodes[j].isHidden = true
                nodes[j].navFocused = false
            }
        }
        h.relayout()
        for v in cardViews { h.play("Start", scope: v) }
        if autoFocus, let nb = firstFocusButton() { h.focus(nb, quiet: false) }
        return true
    }

    func close() {
        rightGen += 1
        guard let h = host else { scope = nil; cardViews = []; manyViews = []; navMap.removeAll(); return }
        if let s = scope {
            h.removeScope(s)
        }
        h.onFocusChange = storedFocusHandler
        h.focus(nil, quiet: true)
        storedFocusHandler = nil
        scope = nil
        cards = []
        cardViews = []
        manyViews = []
        navMap.removeAll()
        activeIdx = -1
        panelOpen = false
        rightDone = false
        backOverride = nil
        bDiscard = false; discardMust = 0; discardTicks = []; discardLocked = []; discardDone = nil
        readOnly = false
    }

    private func findRight() -> WBNodeView? {
        guard let h = host, let s = scope else { return nil }
        return h.find(s, "WB_ChoiseHandItem_Right")
    }

    /// UDGHand::FirstFocus: first shown card's button, else the right-hand button.
    func firstFocusButton() -> WBNodeView? {
        guard let h = host, let s = scope else { return nil }
        for v in cardViews {
            if let nb = h.findDesc(v, where: { $0.node.name == "NavButton" }) { return nb }
        }
        if let r = findRight() { return h.button(in: r, named: "NavButton") }
        return nil
    }

    func focusFirst(quiet: Bool = true) {
        if let b = firstFocusButton() { host?.focus(b, quiet: quiet) }
    }

    // MARK: discard mode (UDGHand::Discard / Tick_ / Marks)

    /// Enter discard mode: tick exactly `need` cards (indices not in `kept`), then confirm on the right hand.
    func beginDiscard(need: Int, kept: [Int], done: @escaping ([Int]) -> Void) {
        guard let h = host, let s = scope, need > 0 else { done([]); return }
        bDiscard = true
        discardMust = need
        discardTicks = []
        discardLocked = kept
        discardDone = done
        rightDone = false
        h.setVis(s, "DiscardMessageBox", 3)
        if let dt = h.find(s, "DiscardMessageText") { dt.dynamicText = uiT("SYS_05BTN_ING_080"); dt.setNeedsDisplay() }
        h.setVis(s, "WB_ChoiseHandItem_Right", 4)
        if let rh = findRight() {
            h.play("FadeIn", scope: rh)
            if let tb = h.find(rh, "TextBox_Right") { tb.dynamicText = uiT("SYS_05BTN_ING_081"); tb.setNeedsDisplay() }
        }
        marks()
        log?("Match: discard enter need=\(need) locked=\(kept) hand=\(cards.count) label=\(uiT("SYS_05BTN_ING_080"))\n")
    }

    private func marks() {
        guard let h = host, let s = scope else { return }
        let full = discardTicks.count >= discardMust
        for (i, v) in cardViews.enumerated() where i < cards.count {
            let ticked = discardTicks.contains(i)
            h.setVis(v, "DiscardShade", ticked ? 3 : 1)
            h.setVis(v, "DiscardCheck", ticked ? 3 : 1)
            h.setOpacity(v, (full && !ticked) ? 0.5 : 1)
        }
        if let rh = findRight() {
            let label = "\(uiT("SYS_05BTN_ING_081"))\n(\(discardTicks.count)/\(discardMust))"
            if let tb = h.find(rh, "TextBox_Right") { tb.dynamicText = label; tb.setNeedsDisplay() }
            h.setOpacity(rh, full ? 1 : 0.5)
            h.setEnabled(h.button(in: rh, named: "NavButton"), full)
        } else {
            h.setText(s, "TextBox_Right", "\(uiT("SYS_05BTN_ING_081"))\n(\(discardTicks.count)/\(discardMust))")
            h.setEnabled("NavButton", full)
        }
        h.relayout()
    }

    /// UDGHand::Tick_
    func tickDiscard(_ i: Int) {
        guard let h = host, scope != nil, bDiscard, i >= 0, i < cards.count else { return }
        let cardIndex = cards[i].index
        if discardLocked.contains(cardIndex) || discardLocked.contains(i) {
            log?("Match: SE TrickCardError discard locked idx=\(i) type=\(cards[i].type)\n")
            if i < cardViews.count { h.play("Error", scope: cardViews[i]) }
            return
        }
        if let k = discardTicks.firstIndex(of: i) {
            discardTicks.remove(at: k)
        } else if discardTicks.count < discardMust {
            discardTicks.append(i)
        } else {
            log?("Match: SE TrickCardError discard full idx=\(i)\n")
            return
        }
        log?("Match: SE SelectGlass discard tick idx=\(i) chosen=\(discardTicks.count)/\(discardMust)\n")
        marks()
    }

    /// UDGHand Confirm (right hand pressed while discarding)
    func confirmDiscard() {
        guard let h = host, let s = scope, bDiscard, let cb = discardDone else { return }
        guard discardTicks.count == discardMust else {
            log?("Match: discard confirm denied \(discardTicks.count)/\(discardMust) -> Again()\n")
            rightDone = false
            if let rh = findRight() {
                if let hr = h.find(rh, "Hand_R") { h.handChangeView(hr, "Choise_Wait", loop: true) }
                h.play("Yes", scope: rh, reverse: true)
            }
            return
        }
        let L = discardTicks.sorted(by: >)
        bDiscard = false
        discardDone = nil
        h.setVis(s, "DiscardMessageBox", 1)
        h.setVis(s, "WB_ChoiseHandItem_Right", 1)
        h.setVis(s, "WB_CommonDialogue", 1)
        log?("Match: SE TrickCard_Lost discard confirm indices=\(L)\n")
        for idx in L where idx >= 0 && idx < cardViews.count {
            let v = cardViews[idx]
            // UDGCardView::BurnAway: fade the card out and hide it (no BurnAway anim in extracted data)
            v.animOpacity = 0
            v.visOverride = 1
            v.isHidden = true
            v.applyVisual()
            v.setNeedsDisplay()
            log?("Match: discard burn idx=\(idx) type=\(idx < cards.count ? cards[idx].type : -1)\n")
        }
        cb(L)
    }

    /// Debug helper: tick the first N non-locked cards (used by simulator discard verification).
    func debugAutoDiscard(_ indices: [Int]) {
        guard bDiscard else { return }
        for i in indices where i >= 0 && i < cards.count {
            if dumpDiscardLocked(i) { continue }
            if discardTicks.count < discardMust && !discardTicks.contains(i) { tickDiscard(i) }
        }
        if discardTicks.count == discardMust { confirmDiscard() }
    }
    private func dumpDiscardLocked(_ i: Int) -> Bool { discardLocked.contains(i) || discardLocked.contains(cards[i].index) }

    // MARK: card setup (UDGCardView::SetCard)

    private func configureCard(_ node: WBNodeView, _ vm: MatchCardVM, index: Int) {
        guard let h = host else { return }
        node.node.props["Angle"] = node.node.props["Angle"] ?? 0
        let angle = num(node.node.props["Angle"], 0)
        if let it = asArr(node.node.props["Init Translation"]), it.count >= 2 {
            node.rt.translation = CGPoint(x: num(it[0]), y: num(it[1]))
        }
        if let rtd = asDict(node.node.props["RenderTransform"]), let tr = asArr(rtd["Translation"]), tr.count >= 2 {
            node.rt.translation = CGPoint(x: num(tr[0]), y: num(tr[1]))
        }
        // UDGCardView::SetCard rotates NavButton, Image and DiscardShade (Tick1 keeps all three at Angle);
        // the root card widget only carries Init Translation.
        for n in ["NavButton", "Image", "DiscardShade", "DiscardCheck"] {
            if let c = h.find(node, n) {
                c.rt.angle = angle
                if let rtd = asDict(c.node.props["RenderTransform"]), rtd["Angle"] != nil { c.rt.angle = angle }
                c.applyVisual()
                c.setNeedsDisplay()
            }
        }
        node.visOverride = 4   // SelfHitTestInvisible
        node.isHidden = false
        node.animOpacity = 1
        node.applyVisual()

        if let img = h.find(node, "Image") {
            var brush = asDict(img.node.props["Brush"]) ?? [:]
            brush["ResourceObject"] = vm.icon
            if brush["ImageSize"] == nil { brush["ImageSize"] = [225.0, 400.0] }
            img.node.props["Brush"] = brush
            let v: CGFloat = vm.usable ? 1 : (vm.deny == 3 ? 0.5 : 0.2)
            img.node.props["ColorAndOpacity"] = ["SpecifiedColor": [v, v, v, 1.0]]
            img.setNeedsDisplay()
        }
        h.setVis(node, "DiscardShade", 1)
        h.setVis(node, "DiscardCheck", 1)
        if let nb = h.findDesc(node, where: { $0.node.name == "NavButton" }) {
            // The empty NavButton takes the 225x400 card size from its style brush in UMG; without
            // children our Button measure is 0, so stretch it over the card root.
            var sl = nb.node.slot ?? ["t": "OverlaySlot"]
            sl["HorizontalAlignment"] = 0; sl["VerticalAlignment"] = 0
            nb.node.slot = sl
            navMap[ObjectIdentifier(nb)] = index
            nb.onPress = { [weak self] in self?.tapped(index) }
        }
    }

    // MARK: focus / info panel

    private func focusChanged(_ btn: WBNodeView?) {
        guard let h = host, scope != nil else { return }
        var idx = -1
        if let b = btn, let i = navMap[ObjectIdentifier(b)] { idx = i }
        if idx == activeIdx { return }
        if activeIdx >= 0 && activeIdx < cardViews.count {
            let old = cardViews[activeIdx]
            h.stop("Focus", scope: old)
            h.play("UnFocus", scope: old)
        }
        activeIdx = idx
        guard idx >= 0 && idx < cardViews.count && idx < cards.count else { return }
        let card = cardViews[idx]
        h.stop("UnFocus", scope: card)
        h.play("Focus", scope: card)
        showCardPanel(cards[idx], cost: cardCost)
    }

    private func showCardPanel(_ vm: MatchCardVM, cost: Int = 0) {
        guard let h = host, let s = scope, let panel = h.find(s, "WB_CommonDialogue") else { return }
        let green = DGColor(r: 0, g: 1, b: 0.305, a: 1)
        h.setImage(panel, "DialogueBox_Obi", "/Game/Bacchus/Art/UI/Daialogue/Bacchus_GUI_01_DaialogueBASE-01_psd/Bacchus_GUI_01_DaialogueBASE-01_DialogueBox_Obi", keepSize: true)
        h.setLoc(panel, "Text_Type", table: "UI", key: "SYS_05BTN_ING_020")
        h.setText(panel, "Text_Heading", vm.title)
        h.setText(panel, "00_Text_Main", vm.text)
        h.setColor(panel, "00_Text_Main", green)
        h.setVis(panel, "WidgetSwitcher_Bottom", 3)
        h.setSwitcher(panel, "WidgetSwitcher_Bottom", (vm.need == nil || vm.deny > 3) ? 1 : 0)
        let op: CGFloat = vm.deny == 0 ? 1 : (vm.deny == 3 ? 0.5 : 0.2)
        h.setOpacity(panel, 0)
        if let n = vm.need { h.setText(panel, "00_Text_NeedValue_01", " : \(n)") }
        let needCol: DGColor = vm.deny == 3 ? DGColor(r: 1, g: 0, b: 0, a: 1) : DGColor(r: 1, g: 1, b: 1, a: 1)
        for t in ["00_Text_NeedValue_00", "00_Text_NeedValue_01", "00_Text_NeedValue"] {
            h.setColor(panel, t, needCol)
        }
        h.setVis(panel, "HelpButton_FamTrick", 1)
        h.setVis(panel, "HelpButton_DrunkTrick", 3)
        h.setVis(panel, "HorizontalBox_TrickCost", cost > 0 ? 3 : 1)
        if cost > 0 { h.setText(panel, "Text_TrickCost", "\(cost)") }
        h.setVis(panel, "WB_CommonDialogue", 3)
        panelOpen = true
        h.stop("In", scope: panel)
        h.play("In", scope: panel, done: { [weak self, weak panel] in
            guard let h2 = self?.host, let p = panel else { return }
            h2.setOpacity(p, op)
        })
        log?("Match: SE OpenInfoPanel type=\(vm.type) title=\(vm.title)\n")
        h.relayout()
    }

    // MARK: button actions (UDGHand OnCard / Error / Use)

    func tapped(_ i: Int) {
        if readOnly { return }
        guard i >= 0 && i < cards.count else { return }
        if bDiscard { tickDiscard(i); return }
        let vm = cards[i]
        if !vm.usable {
            log?("Match: SE TrickCardError card deny idx=\(i) type=\(vm.type) deny=\(vm.deny)\n")
            if i < cardViews.count { host?.play("Error", scope: cardViews[i]) }
            return
        }
        log?("Match: card pick idx=\(i) type=\(vm.type) rank=\(vm.rank) num=\(vm.num)\n")
        playUseAnimation(i) { [weak self] in
            self?.onPick?(i)
        }
    }

    private func playUseAnimation(_ i: Int, done: @escaping () -> Void) {
        guard i < cardViews.count, let card = cardViews[i] as WBNodeView? else { done(); return }
        guard let h = host else { done(); return }
        h.stop("Focus", scope: card)
        let base = card.rt
        UIView.animate(withDuration: 0.10, delay: 0, options: [.curveEaseIn], animations: {
            card.rt.translation = CGPoint(x: base.translation.x, y: base.translation.y + 10)
            card.rt.scale = CGPoint(x: base.scale.x * 1.05, y: base.scale.y * 0.96)
            card.applyVisual()
        }, completion: { _ in
            UIView.animate(withDuration: 0.20, delay: 0, options: [.curveEaseIn], animations: {
                card.rt.translation = CGPoint(x: base.translation.x, y: base.translation.y - 90)
                card.rt.scale = CGPoint(x: base.scale.x * 0.95, y: base.scale.y * 0.95)
                card.animOpacity = 0
                card.applyVisual()
            }, completion: { _ in done() })
        })
    }

    func cardButton(_ i: Int) -> WBNodeView? {
        guard i >= 0 && i < cardViews.count else { return nil }
        return host?.findDesc(cardViews[i], where: { $0.node.name == "NavButton" })
    }

    /// Debug helper for simulator tests: focus and press card i (bypasses touch coordinates).
    func simulateTap(_ i: Int) {
        guard scope != nil, i >= 0 && i < cardViews.count else {
            log?("Match: simulateTap invalid i=\(i) cards=\(cards.count)\n")
            return
        }
        if let nb = cardButton(i) {
            host?.focus(nb)
        }
        tapped(i)
    }

    /// Simulator verification log: hand page, each card's frame/angle/usable state, info panel texts.
    func debugLog(_ tag: String) {
        guard let h = host, let s = scope else { log?("Match: hand \(tag) scope=nil\n"); return }
        let sw = h.find(s, "WidgetSwitcher")
        let page = sw.map { intv($0.node.props["ActiveWidgetIndex"], 0) } ?? -1
        var parts: [String] = ["scope=[\(Int(s.frame.minX)),\(Int(s.frame.minY)) \(Int(s.frame.width))x\(Int(s.frame.height))]", "page=\(page)", "cards=\(cards.count)", "views=\(cardViews.count)"]
        let swFrame = sw.map { "[\(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height)) hid=\($0.isHidden) a=\($0.alpha) vis=\($0.visibility) sup=\($0.superview != nil)]" } ?? "nil"
        parts.append("sw=\(swFrame)")
        if let spv = sw?.superview { parts.append("swSV=[\(Int(spv.frame.minX)),\(Int(spv.frame.minY)) \(Int(spv.frame.width))x\(Int(spv.frame.height))]") }
        if let sw = sw, page >= 0, page < sw.children.count {
            let pv = sw.children[page]
            parts.append("pg=[\(Int(pv.frame.minX)),\(Int(pv.frame.minY)) \(Int(pv.frame.width))x\(Int(pv.frame.height)) hid=\(pv.isHidden) a=\(pv.alpha) cls=\(pv.node.cls) kids=\(pv.children.count)]")
        }
        for (i, v) in cardViews.enumerated() {
            let img = h.find(v, "Image")
            let asset = strv(asDict(img?.node.props["Brush"])?["ResourceObject"]) ?? "?"
            let txt = i < cards.count ? "\(cards[i].type)/r\(cards[i].rank)/\(cards[i].usable ? "ok" : "deny\(cards[i].deny)")/n\(cards[i].num)" : "?"
            let abs = v.convert(v.bounds, to: h)
            let imgInfo: String = {
                guard let img = img else { return "img=nil" }
                let ia = img.convert(img.bounds, to: h)
                let has = Res.shared.image(asset: asset) != nil
                return "imgf=[\(Int(img.frame.minX)),\(Int(img.frame.minY)) \(Int(img.frame.width))x\(Int(img.frame.height))] abs=[\(Int(ia.minX)),\(Int(ia.minY)) \(Int(ia.width))x\(Int(ia.height))] hid=\(img.isHidden) a=\(img.alpha) vis=\(img.visibility) has=\(has) ang=\(Int(img.rt.angle)) tr=\(Int(img.rt.translation.y))"
            }()
            parts.append("c\(i)=[\(Int(v.frame.minX)),\(Int(v.frame.minY)) \(Int(v.frame.width))x\(Int(v.frame.height)) vis=\(v.visibility) ang=\(Int(v.rt.angle)) hid=\(v.isHidden) a=\(v.alpha) abs=[\(Int(abs.minX)),\(Int(abs.minY)) \(Int(abs.width))x\(Int(abs.height))] tr=\(Int(v.rt.translation.y)) img=\(asset) \(txt) \(imgInfo)]")
        }
        if let p = h.find(s, "WB_CommonDialogue") {
            let heading = h.find(p, "Text_Heading")?.text ?? ""
            let body = h.find(p, "00_Text_Main")?.text ?? ""
            let pa = p.convert(p.bounds, to: h)
            parts.append("panel=[\(Int(p.frame.minX)),\(Int(p.frame.minY)) \(Int(p.frame.width))x\(Int(p.frame.height)) abs=[\(Int(pa.minX)),\(Int(pa.minY))] vis=\(p.visibility) opacity=\(p.effectiveOpacity) hid=\(p.isHidden) a=\(p.alpha) heading=\(heading) body=\(body.prefix(40))]")
        }
        log?("Match: hand \(tag) " + parts.joined(separator: " | ") + "\n")
    }

    /// Show the active rule badge inside the hand (UDGRule::Set/Slide in UDGDirector::Cards).
    func showRules(_ names: [String], show: Bool) {
        guard let h = host, let s = scope else { return }
        guard show, let first = names.first, !first.isEmpty else {
            h.setVis(s, "CurrentFamRule", 1)
            return
        }
        if let r = h.find(s, "CurrentFamRule") {
            h.setText(r, "TextBlock_SkillName", names[0])
            let second = names.count > 1 ? names[1] : ""
            h.setText(r, "TextBlock_SkillName2", second)
            h.setVis(r, "Overlay_Name2", second.isEmpty ? 1 : 3)
            let tint = DGColor(r: 0.92, g: 0, b: 0.31, a: 1)
            h.setColor(r, "ImageBar", tint)
            h.setColor(r, "ImageBar2", tint)
            r.visOverride = 3
            r.isHidden = false
            h.play("In", scope: r)
            h.relayout()
        }
    }
}
