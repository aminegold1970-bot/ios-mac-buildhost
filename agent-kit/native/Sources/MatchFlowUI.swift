import UIKit

// MARK: - WB_Choise (UDGChoice in DGMatchUI.cpp)

/// Two-hand choice dialog: left = keep / change (bLeftKeeps), right = accept / lock in.
final class MatchChoiceController {
    weak var host: WBTreeView?
    private(set) var scope: WBNodeView?
    var onPick: ((Bool) -> Void)?
    var onFast: (() -> Void)?
    var log: ((String) -> Void)?
    var leftKeeps = true
    private var bDone = false
    private var gen = 0
    private var timers: [DispatchWorkItem] = []

    var isOpen: Bool { scope != nil }

    deinit { cancelTimers() }

    private func after(_ delay: Double, _ fn: @escaping () -> Void) {
        let g = gen
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.gen == g, self.scope != nil else { return }
            fn()
        }
        timers.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelTimers() {
        gen += 1
        for t in timers { t.cancel() }
        timers.removeAll()
    }

    // MARK: present / close (UDGChoice::Ready is run once; Set/side re-run for every reroll)

    @discardableResult
    func present(left: String, right: String, leftCost: Int = -1, rightCost: Int = -1) -> Bool {
        guard let h = host else { return false }
        if scope == nil {
            cancelTimers()
            guard let s = h.addComponent("WB_Choise") else { return false }
            scope = s
            bDone = false
            h.setVis(s, "HandCheckButton", 1)
            if let bl = h.button(in: s, named: "NavButtonLeft") {
                bl.onPress = { [weak self] in self?.pressed(false) }
            }
            if let br = h.button(in: s, named: "NavButtonRight") {
                br.onPress = { [weak self] in self?.pressed(true) }
            }
            h.play("FadeIn", scope: s)
        }
        setChoice(left: left, right: right, leftCost: leftCost, rightCost: rightCost)
        return true
    }

    /// UDGChoice::Set: re-run both sides (texts, coin gates, visibility).
    func setChoice(left: String, right: String, leftCost: Int = -1, rightCost: Int = -1) {
        guard scope != nil else { return }
        bDone = false
        side(false, left, leftCost)
        side(true, right, rightCost)
    }

    /// UDGChoice::Side
    private func side(_ right: Bool, _ text: String, _ cost: Int) {
        guard let h = host, let s = scope else { return }
        let S = right ? "Right" : "Left"
        let isOn = !text.isEmpty
        h.setVis(s, "Root_Hand_" + S, isOn ? 3 : 1)
        h.setVis(s, "Hand_" + (right ? "R" : "L"), isOn ? 3 : 1)
        if !isOn { return }
        let lines = text.components(separatedBy: "\n").count
        let imgIdx = cost >= 0 ? 1 : max(0, min(2, lines - 1))
        h.setSwitcher(s, "WidgetSwitcher_Image_" + S, imgIdx)
        h.setSwitcher(s, "WidgetSwitcher_Text_" + S, cost >= 0 ? 1 : 0)
        h.setText(s, "TextBox_" + S, text)
        h.setText(s, "TextBox_UseCoin_\(S)_00", text)
        h.setText(s, "TextBox_UseCoin_\(S)_01", "\(max(cost, 0))")
        let can = cost < 0 || G.coins >= cost
        h.setEnabled(h.button(in: s, named: right ? "NavButtonRight" : "NavButtonLeft"), can)
        for x in ["WidgetSwitcher_Text_", "WidgetSwitcher_Image_"] {
            if let p = h.find(s, x + S) { h.setOpacity(p, can ? 1 : 0.7) }
        }
    }

    /// UDGChoice::SetIsEnabled
    func setEnabled(_ en: Bool) {
        guard let h = host, let s = scope else { return }
        h.setEnabled(h.button(in: s, named: "NavButtonRight"), en)
        h.setEnabled(h.button(in: s, named: "NavButtonLeft"), en)
    }

    func showHandCheck(_ show: Bool) {
        guard let h = host, let s = scope else { return }
        h.setVis(s, "HandCheckButton", show ? 3 : 1)
    }

    func handCheckButton() -> WBNodeView? {
        guard let h = host, let s = scope else { return nil }
        return h.button(in: s, named: "HandCheckButton")
    }

    func firstFocus() -> WBNodeView? {
        guard let h = host, let s = scope else { return nil }
        return h.button(in: s, named: "NavButtonRight")
    }

    /// Testing hook: same path as a hand press (NavButtonLeft/Right -> Pressed).
    func simulatePress(_ right: Bool) {
        pressed(right)
    }

    /// UDGChoice::Pressed
    private func pressed(_ right: Bool) {
        guard let h = host, let s = scope, !bDone else { return }
        if right {
            bDone = true
            if let hr = h.find(s, "Hand_R") { h.handChangeView(hr, "Choise_Yes", loop: false) }
            h.play("Yes", scope: s)
            onFast?()
            let cb = onPick
            after(0.3) { [weak self] in self?.log?("Match: SE ClickRightHand2\n") }
            after(0.8) { cb?(true) }
            return
        }
        if let l = h.find(s, "Hand_L") { h.applyTransform(l, scale: CGPoint(x: 1, y: 1)) }
        after(0.25) { [weak self] in self?.log?("Match: SE ClickLeftHand2\n") }
        let cb = onPick
        if leftKeeps {
            h.play("No_Loop", scope: s)
            cb?(false)
            if let l = h.find(s, "Hand_L") {
                h.handChangeView(l, "Choise_No", loop: false) { [weak self, weak h, weak l] in
                    guard let self = self, self.scope != nil, let h = h, let l = l else { return }
                    h.applyTransform(l, scale: CGPoint(x: -1, y: 1))
                    h.handChangeView(l, "Choise_Wait", loop: true)
                }
            }
        } else {
            bDone = true
            h.play("No", scope: s)
            if let l = h.find(s, "Hand_L") { h.handChangeView(l, "Choise_No", loop: false) }
            after(0.8) { cb?(false) }
        }
    }

    func close() {
        cancelTimers()
        if let h = host, let s = scope { h.removeScope(s) }
        scope = nil
        onPick = nil
        onFast = nil
        bDone = false
    }
}

// MARK: - WB_MainGame_RunSkill (UDGDirector::FrontFilm / SkillMovie)

/// Trick / skill film overlay. The shipped original plays a video file from the pak media; that media is
/// not part of the extracted data set, so the card film uses the card's own art as a stand-in (logged).
final class MatchFilmController {
    weak var host: WBTreeView?
    private(set) var scope: WBNodeView?
    private var cancelTree: WBTreeView?
    private var art: UIImageView?
    private var timer: DispatchWorkItem?
    private(set) var cancelledBack = false
    private var ended = false
    var isOpen: Bool { scope != nil }

    init(host: WBTreeView) { self.host = host }

    func present(card: MatchCardVM?, bCard: Bool, total: Double = 0.9, done: @escaping (Bool) -> Void) {
        guard let h = host else { done(false); return }
        let v = h.addComponent("WB_MainGame_RunSkill")
        scope = v
        cancelledBack = false
        ended = false
        if let v = v {
            for n in ["MovieBackScaleBox", "MovieDialogue", "Image", "Dark", "DarkFade"] { h.setVis(v, n, 1) }
            if let sk = h.find(v, "SkipButton") {
                sk.isHidden = false
                h.button(in: v, named: "SkipButton")?.onPress = { [weak self] in self?.finish(done) }
            }
            if bCard, let c = card, let img = Res.shared.image(asset: c.icon) {
                let iv = UIImageView(image: img)
                iv.contentMode = .scaleAspectFit
                iv.frame = CGRect(x: 735, y: 150, width: 450, height: 800)
                iv.isUserInteractionEnabled = false
                v.addSubview(iv); art = iv
            }
            if bCard {
                if let node = WBStore.shared.component("WB_Common_TrickCancelButton") {
                    let t = WBTreeView(component: node)
                    t.frame = CGRect(x: 1510, y: 850, width: 220, height: 60)
                    h.addSubview(t)
                    cancelTree = t
                    t.button(named: "SkipButton")?.onPress = { [weak self] in
                        self?.cancelledBack = true
                        self?.finish(done)
                    }
                }
            }
        }
        let item = DispatchWorkItem { [weak self] in self?.finish(done) }
        timer = item
        DispatchQueue.main.asyncAfter(deadline: .now() + (bCard ? max(total, 0.35) : 0.25), execute: item)
        dgLog("Match: film \(bCard ? "card" : "skill") \(card?.title ?? "") stand-in (video media not extracted)\n")
    }

    private func finish(_ done: @escaping (Bool) -> Void) {
        guard !ended else { return }
        ended = true
        timer?.cancel(); timer = nil
        art?.removeFromSuperview(); art = nil
        cancelTree?.removeFromSuperview(); cancelTree = nil
        if let h = host, let s = scope { h.removeScope(s) }
        scope = nil
        done(cancelledBack)
    }

    func cancelForExit() {
        ended = true
        timer?.cancel(); timer = nil
        art?.removeFromSuperview(); art = nil
        cancelTree?.removeFromSuperview(); cancelTree = nil
        if let h = host, let s = scope { h.removeScope(s) }
        scope = nil
    }
}

// MARK: - WB_CoinFlip / WB_CoinFlipResult (Heaven or Hell card)

final class MatchCoinFlipController {
    weak var host: WBTreeView?
    private var flipScope: WBNodeView?
    private var resultScope: WBNodeView?
    private var timer: Timer?
    private var stopGen = 0
    private var elapsed: CFTimeInterval = 0
    private var last: CFTimeInterval = 0
    private var speed: Double = 24
    private var frame = 0
    private var hit = false
    private var autoStop = true
    private var onDone: ((Bool) -> Void)?
    private static let seq = ["t_coinflip_a_0001", "t_coinflip_a_0003", "t_coinflip_a_0004", "t_coinflip_a_0006",
                              "t_coinflip_a_0007", "t_coinflip_a_0009", "t_coinflip_a_0010", "t_coinflip_a_0012",
                              "t_coinflip_a_0013", "t_coinflip_a_0015", "t_coinflip_a_0016", "t_coinflip_a_0018"]

    init(host: WBTreeView) { self.host = host }

    /// Returns true when the coin lands on its front (water); back is Hellspirytus.
    func flip(rank: Int, onDone: @escaping (Bool) -> Void) {
        guard let h = host else { onDone(true); return }
        self.onDone = onDone
        autoStop = ProcessInfo.processInfo.environment["DG_NOAUTO"] == nil
        let sp: [Double] = [60, 40, 24, 12]
        speed = sp[rank & 3]
        stopGen += 1
        let g = stopGen
        hit = false; elapsed = 0; last = CACurrentMediaTime(); frame = 0
        let v = h.addComponent("WB_CoinFlip")
        flipScope = v
        if let v = v, let b = h.button(in: v, named: "Button_24") {
            b.onPress = { [weak self] in self?.hit = true }
        }
        tickFrame(g)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self, let v = self.flipScope else { return }
            let now = CACurrentMediaTime()
            let dt = now - self.last
            self.last = now
            self.elapsed += dt
            let f = Int(self.elapsed * self.speed) % 18
            if f != self.frame {
                self.frame = f
                let k = min(Self.seq.count - 1, Int((Double(f) + 0.5) / 18.0 * Double(Self.seq.count)))
                if let h = self.host, let img = h.find(v, "Image_Flipbook") {
                    var brush = asDict(img.node.props["Brush"]) ?? [:]
                    brush["ResourceObject"] = Self.seq[k]
                    if let im = Res.shared.image(asset: Self.seq[k]) { brush["ImageSize"] = [im.size.width, im.size.height] }
                    img.node.props["Brush"] = brush
                    img.setNeedsDisplay()
                }
            }
            if self.hit || (self.autoStop && self.elapsed > 0.5) { self.stop() }
        }
    }

    private func tickFrame(_ g: Int) {
        guard let v = flipScope, let h = host, let img = h.find(v, "Image_Flipbook") else { return }
        var brush = asDict(img.node.props["Brush"]) ?? [:]
        brush["ResourceObject"] = Self.seq[0]
        if let im = Res.shared.image(asset: Self.seq[0]) { brush["ImageSize"] = [im.size.width, im.size.height] }
        img.node.props["Brush"] = brush
        img.setNeedsDisplay()
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        guard let h = host, let v = flipScope else { return }
        let front = frame + 1 <= 5 || frame + 1 >= 15
        h.removeScope(v)
        flipScope = nil
        let r = h.addComponent("WB_CoinFlipResult")
        resultScope = r
        if let r = r {
            h.setImage(r, "Image_Coin", front ? "t_coinflip_i_typea" : "t_coinflip_i_typeb")
            h.play("Start", scope: r)
        }
        dgLog("Match: coin stopped frame=\(frame + 1) front=\(front)\n")
        let cb = onDone
        let g = stopGen
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            guard let self = self, self.stopGen == g else { return }
            if let h = self.host, let r = self.resultScope { h.removeScope(r) }
            self.resultScope = nil
            self.onDone = nil
            cb?(front)
        }
    }

    func cancelForExit() {
        stopGen += 1
        timer?.invalidate(); timer = nil
        if let h = host {
            if let r = resultScope { h.removeScope(r) }
        }
        if let h = host, let v = flipScope { h.removeScope(v) }
        resultScope = nil
        flipScope = nil
        onDone = nil
    }
}
