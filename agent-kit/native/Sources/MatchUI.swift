import UIKit
import simd

final class TouchCatcher: UIView {
    var onTap: ((CGPoint) -> Void)?
    var onMove: ((CGPoint) -> Void)?
    override init(frame: CGRect) { super.init(frame: frame); backgroundColor = .clear; isUserInteractionEnabled = true }
    required init?(coder: NSCoder) { fatalError() }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { onMove?(t.location(in: self)) } }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { onMove?(t.location(in: self)) } }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = touches.first { onTap?(t.location(in: self)) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {}
    func dgRemoteTouchBegan(id: Int, point: CGPoint) { onMove?(point) }
    func dgRemoteTouchMoved(id: Int, point: CGPoint) { onMove?(point) }
    func dgRemoteTouchEnded(id: Int, point: CGPoint, cancelled: Bool) { if !cancelled { onTap?(point) } }
}

// MARK: - Match text helpers (DGMatch.cpp RuleName / FText::Format)

func matchRuleName(_ r: Int) -> String {
    guard r != 0 else { return "" }
    let key = String(format: "SYS_01RUL_%02d_00", r)
    return TextDB.shared.text(table: "FamRule", key: key) ?? GameData.shared.rule(r)?.name ?? ""
}

func matchRuleBody(_ r: Int) -> String {
    guard r != 0 else { return "" }
    let key = String(format: "SYS_01RUL_%02d_01", r)
    return TextDB.shared.text(table: "FamRule", key: key) ?? GameData.shared.rule(r)?.body ?? ""
}

/// FText::Format with the UI strings' single `{0}` placeholder.
func matchFormat(_ fmt: String, _ v: Int) -> String {
    fmt.replacingOccurrences(of: "{0}", with: "\(v)")
}

/// Zero-based card type -> numbered filename helper (shared by the match UI).
func matchStageSize() -> CGSize { CGSize(width: 1920, height: 1080) }

/// State for one UDGDirector::Growth run (DGMatch.cpp Growth 506-537).
private final class MatchGrowthBox {
    var active = true
    var bOver = false
    var bLeftOnly = false
    var retry = ""
    var scope: WBNodeView?
    var gauge: WBNodeView?
    var rows: [WBNodeView?] = [nil, nil, nil, nil]
    var L0 = 1
    var X0 = 0
    var X1 = 0
    var curX = 0
    var curLv = 1
    var skip = false
    var xpDone = false
    var okScope: WBNodeView?
    var ok = false
    var choice: MatchChoiceController?
    var result = 0
    var overPicked = false
    var done: ((Int) -> Void)?
}

// MARK: - BattleView (native match director: DGMatch.cpp Match loop + DGMatchUI.cpp widgets)

final class BattleView: UIView {
    // StageVC (Flow.swift) configuration & callbacks
    var showTutorialOnStart = true
    var onExitToTitle: (() -> Void)?
    var onRematch: (() -> Void)?
    var onNextLevel: (() -> Void)?

    let difficulty: Int
    var level: Int

    // Scene (BarStageView MainGame sublevel + MatchWorldView projected through its camera)
    private(set) var bar: BarStageView?
    private(set) var world: MatchWorldView?
    // WB_MainGame (UDGHand/Hud0): one tree holding the HUD and every match overlay
    private(set) var hud: WBTreeView?

    private var fadeLayer: UIView?
    private var filmLayer: UIView?      // UDGDirector::Film0 (below the HUD overlays)
    private var started = false
    private var cancelled = false
    private var timers: [DispatchWorkItem] = []
    private var animToken = 0

    enum Phase: String { case idle, bottles, cards, drink, draw, famRule, over }
    private(set) var phase: Phase = .idle

    // UDGDirector::UseCard / FrontFilm / PickGlass state
    private var filmCtl: MatchFilmController?
    private var coinCtl: MatchCoinFlipController?
    private var cardFrameScope: WBNodeView?
    private var cardBusy = false
    private var cardToken = 0
    private var bTwo = false
    private var bBell = false
    private var halve = 0
    // PickGlass (DG_Pick widget is not in the extracted resources: world-space hit test + guide label)
    private var pickOverlay: TouchCatcher?
    private var pickCancelBtn: WBTreeView?
    private var pickOk: [Int] = []
    private var pickCompletion: ((Int) -> Void)?
    private var pickFinished = true
    private var pickHover = -1
    private var pickPrevRig: (SIMD3<Float>, Float)?

    // HUD state: UDGRound / UDGRule / UDGCoin
    private var roundIn = false
    private var ruleIn = false
    private var roundShown = 0
    private var ruleHasAny = false
    private var coinValue = 0
    private var coinGoal = 0
    private var coinShown = false
    private var coinStep = 1
    private var bannerShown = false
    private var bonusPanel: WBNodeView?
    // WB_Choise bottle loop (UDGChoice + UDGDirector::Bottles)
    private var choiceCtl: MatchChoiceController?
    private var bottleBusy = false
    private var bottleDebugDone = false
    private var bottleShuffleGen = 0
    private var shuffleMixed = false
    private var shuffleSe0 = false
    private var shuffleSe1 = false
    private var shuffleSe2 = false
    // Drink phase (UDGDirector::Drink + UDGHandAnim + WB_MainGame_DrinkResult)
    private var handsScope: WBNodeView?
    private var drinkGen = 0
    private var drinkYou: [Int] = [-1, -1]
    private var drinkHer: [Int] = [-1, -1]
    private var drinkResultScope: WBNodeView?
    private var drinkSkipPick = false
    private var drinkPicksTarget = 1
    // WB_MainGame_BeforeStart_V2 card fan (UDGHand)
    private var handCtl: MatchHandController?
    private var handCards: [MatchCardVM] = []
    private var lastDrinkGlasses = 0
    // DrawCards phase (UDGDirector::DrawCards + WB_MainGame_DrawCard)
    private var drawScope: WBNodeView?
    private var drawGen = 0
    // FamRule phase (UDGDirector::FamRule + WB_Choise + 1.0.1 View Hand LoadingPause)
    private var famRuleOpen = false
    private var famSuggestionScope: WBNodeView?
    private var famChoiceCtl: MatchChoiceController?
    private var famSuggGen = 0
    private var famRuleDebugDone = false
    private var famFirstSuggestion = true
    private var famHelpScope: WBNodeView?
    private var loadingPauseOpen = false
    private var loadingPauseBackScope: WBNodeView?
    private var loadingPauseRestore: (() -> Void)?
    // Match end / Growth (U13: DGMatch.cpp Match end + Growth)
    private var ended = false
    private var growthBox: MatchGrowthBox?
    // Pause menu (U14: UDGGameMenu / WB_GameMenu)
    private var gameMenuTree: WBTreeView?
    private var gameMenuConfirm: WBTreeView?
    private var menuClosing = false
    private var menuPaused = false
    private var pausedActions: [() -> Void] = []
    private var menuDebugDone = false

    init(frame: CGRect, difficulty: Int, level: Int) {
        self.difficulty = difficulty
        self.level = level
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        buildScene()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { cancelAll() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            cancelAll()
        } else if !started {
            started = true
            after(0.05) { [weak self] in self?.beginMatch() }
        }
    }

    // MARK: scheduling (cancelled when the view leaves the stage)

    func after(_ delay: Double, _ fn: @escaping () -> Void) {
        guard !cancelled else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, !self.cancelled else { return }
            // UDGGameMenu pauses the match (UGameplayStatics::SetGamePaused): timers that come due while
            // the menu is open are held and run, in order, once the menu closes.
            if self.menuPaused { self.pausedActions.append(fn); return }
            fn()
        }
        timers.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelTimers() {
        for t in timers { t.cancel() }
        timers.removeAll()
    }

    private func cancelAll() {
        cancelled = true
        cancelTimers()
        filmCtl?.cancelForExit(); filmCtl = nil
        coinCtl?.cancelForExit(); coinCtl = nil
        pickOverlay?.removeFromSuperview(); pickOverlay = nil
        pickCancelBtn?.removeFromSuperview(); pickCancelBtn = nil
        pickCompletion = nil
        growthCleanup()
        gameMenuTree?.removeFromSuperview(); gameMenuTree = nil
        gameMenuConfirm?.removeFromSuperview(); gameMenuConfirm = nil
        pausedActions.removeAll()
        menuPaused = false
    }

    private func animate(_ dur: Double, _ animations: @escaping () -> Void, then: @escaping () -> Void) {
        animToken += 1
        let tok = animToken
        UIView.animate(withDuration: dur, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState], animations: animations, completion: { [weak self] _ in
            guard let self = self, !self.cancelled, self.animToken == tok else { return }
            then()
        })
    }

    // MARK: scene

    private func buildScene() {
        let b = bounds.width > 0 && bounds.height > 0 ? bounds : CGRect(origin: .zero, size: matchStageSize())
        // MainGame sublevel (BP_DrinkBoard / CR_FirstPerson_MainGame): Event000 lights are off.
        if let bar = BarStageView.make() {
            bar.frame = b
            bar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            bar.eventMode = false
            // EView::Normal = Far rig (0, 40, 170), yaw -90, pitch 0, FOV 70
            bar.setRig(baseUE: SIMD3<Float>(0, 40, 170), yaw: -90, pitch: 0, fov: 70)
            applyBarDebug(bar)
            addSubview(bar)
            self.bar = bar
            let w = MatchWorldView(frame: b)
            w.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            w.bar = bar
            addSubview(w)
            self.world = w
        } else {
            dgLog("Match: BarStageView unavailable\n")
        }
        if let def = WBStore.shared.screen("WB_MainGame") {
            let h = WBTreeView(screen: def)
            h.frame = b
            h.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(h)
            hud = h
            wireHud(h)
            let hc = MatchHandController()
            hc.host = h
            hc.log = { s in dgLog(s) }
            hc.onPick = { [weak self] i in self?.cardPicked(i) }
            hc.onPickGlass = { [weak self] in self?.cardsCancelled() }
            hc.onBack = { [weak self] in self?.gameMenuOpen() }
            handCtl = hc
        } else {
            dgLog("Match: WB_MainGame screen missing\n")
        }
        // Film0: the dark film under the HUD overlays (WB_Common_Frame / RunSkill / CoinFlip sit above it).
        if let h = hud {
            let film = UIView(frame: b)
            film.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            film.backgroundColor = .black
            film.alpha = 0
            film.isUserInteractionEnabled = false
            insertSubview(film, belowSubview: h)
            filmLayer = film
        }
        let fl = UIView(frame: b)
        fl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        fl.backgroundColor = .black
        addSubview(fl)
        fadeLayer = fl
    }

    /// Same debug camera override as the intro/bar scenes (DG_CAM=x,y,z,pitch,yaw,fov).
    private func applyBarDebug(_ bar: BarStageView) {
        let env = ProcessInfo.processInfo.environment
        if let cs = env["DG_CAM"] {
            let p = cs.split(separator: ",").compactMap { Float($0) }
            if p.count >= 3 {
                bar.setRig(baseUE: SIMD3<Float>(p[0], p[1], p[2]), yaw: p.count > 4 ? p[4] : -90, pitch: p.count > 3 ? p[3] : 0, fov: p.count > 5 ? p[5] : 70)
            }
        }
        if let cs = env["DG_MCAM"] {
            let p = cs.split(separator: ",").compactMap { Float($0) }
            if p.count >= 3 {
                bar.setRig(baseUE: SIMD3<Float>(p[0], p[1], p[2]), yaw: p.count > 4 ? p[4] : -90, pitch: p.count > 3 ? p[3] : 0, fov: p.count > 5 ? p[5] : 70)
            }
        }
    }

    private func wireHud(_ h: WBTreeView) {
        h.onClick("GameMenuOpenButton") { [weak self] in self?.menuPressed() }
        h.onClick("StatusCheckButton") { [weak self] in self?.statusPressed() }
        h.show("SelectGlassGuide", false)
        h.show("StatusCheckButton", false)
    }

    // MARK: match start (UDGDirector::Match head)

    private func setupRound() {
        let env = ProcessInfo.processInfo.environment
        // Original Match head: if (G.level < 4 && level_can_advance()) level_advance(); Snap(SnapBattle); SaveRun(); ... round_start();
        // The run itself is set up by UDGUI::NewGame / UDGDirector::LoadRun before the match (Flow.startMatch fallback below).
        G.where_ = 0
        G.in_room = false
        if dgDebugSeedsPending {
            dgDebugSeedsPending = false
            if let l = env["DG_LEVEL"], let v = Int(l) {
                G.level = max(1, min(MAX_PLEVEL, v))
                G.round = 1; G.level_wins = 0
                G.level_approved = false; G.level_advanced = false
                dgLog("Match: debug level=\(G.level)\n")
            }
            if let x = env["DG_XP"], let v = Int(x) {
                G.xp = max(0, v)
                G.p_level = level_at(G.xp, G.difficulty)
                G.lives = level_lives()
                G.hand_limit = hand_limit_calc()
                dgLog("Match: debug xp=\(G.xp) -> p_level=\(G.p_level) lives=\(G.lives)\n")
            }
            if let w = env["DG_WINS"], let v = Int(w) {
                G.level_wins = max(0, v)
                G.round = min(G.level_wins + 1, 3)
            }
            if let l = env["DG_LIVES"], let v = Int(l) { G.lives = v }
            if let c = env["DG_COINS"], let v = Int(c) { G.coins = max(0, v) }
            if let r = env["DG_RUN_XP"], let v = Int(r) { G.run_xp = max(0, v) }
        }
        if G.level < 4 && level_can_advance() {
            level_advance()
            dgLog("Match: level_advance -> level=\(G.level) round=\(G.round)\n")
        }
        level = max(1, G.level)
        save_run()
        round_start()
        G.level_advanced = false
        G.retry = false
        bTwo = false; bBell = false; halve = 0
        cardBusy = false
        ended = false
        if env["DG_MATCHPHASE"] != "cards", let d = env["DG_DEAL"], !d.isEmpty {
            G.hand_n = 0
            let rank = Int(env["DG_RANK"] ?? "0") ?? 0
            for p in d.split(separator: ",") { if let t = Int(p) { add_card(t, rank, 0) } }
            dgLog("Match: debug deal [\(d)] rank=\(rank) hand=\(G.hand_n)\n")
        }
        if let ga = env["DG_GAUGE"], let v = Int(ga) { G.gauge = max(G.gauge, v); dgLog("Match: debug gauge=\(G.gauge)\n") }
        dgLog("Match: setup level=\(G.level) round=\(G.round) diff=\(G.difficulty) p_max=\(G.p_max) f_max=\(G.f_max) hand=\(G.hand_n) coins=\(G.coins) lives=\(G.lives) xp=\(G.xp) p_level=\(G.p_level) run_xp=\(G.run_xp) level_wins=\(G.level_wins)\n")
        rules_trace("setup")
    }

    private func beginMatch() {
        setupRound()
        setHud(true)
        // Fade.To(0, 1) after the 0.5 s start beat.
        let env = ProcessInfo.processInfo.environment
        if let mp = env["DG_MATCHPHASE"] {
            dgLog("Match: DG_MATCHPHASE=\(mp)\n")
            if let fl = fadeLayer { fl.isHidden = true }
            switch mp {
            case "cards": phase = .cards; after(0.3) { [weak self] in self?.debugEnterCards() }
            case "famRule": phase = .famRule; after(0.3) { [weak self] in self?.debugEnterFamRule() }
            default: break
            }
            if phase != .idle { return }
        }
        // Debug shortcut mirroring -DGResult / FDGMod::Result (Match loop Forced check).
        if dgForcedResult != 0 {
            let v = dgForcedResult
            dgForcedResult = 0
            let bOverForce = v == 4
            G.p_alc = (v == 1 || bOverForce) ? G.p_max / 2 : G.p_max
            G.f_alc = v == 2 ? G.f_max / 2 : G.f_max + (bOverForce ? 10 : 0)
            hudNumbers()
            dgLog("Match: debug forced result=\(v) p=\(G.p_alc)/\(G.p_max) f=\(G.f_alc)/\(G.f_max) run_xp=\(G.run_xp)\n")
            if let fl = fadeLayer { fl.isHidden = true }
            after(dgFast ? 0.05 : 0.2) { [weak self] in self?.matchEnd(bOverForce ? 1 : v) }
            return
        }
        fadeIn { [weak self] in
            guard let self = self, self.phase == .idle else { return }
            self.startBottles()
        }
    }

    private func fadeIn(_ done: @escaping () -> Void) {
        guard let fl = fadeLayer else { done(); return }
        fl.isHidden = false
        fl.alpha = 1
        after(0.5) { [weak self] in
            self?.animate(0.8, { fl.alpha = 0 }, then: {
                fl.isHidden = true
                done()
            })
        }
    }

    // MARK: HUD (Hud / HudNumbers / UDGRound / UDGRule / UDGCoin)

    func setHud(_ b: Bool) {
        guard let h = hud else { return }
        h.show("RoundTurnCount", false)
        h.show("CurrentFamRule", false)
        h.show("GameMenuOpenButton", b)
        h.show("WB_Coin", false)
        h.show("StatusCheckButton", false)
        roundIn = false
        ruleIn = false
        roundShown = 0
        coinShown = false
        if b { hudNumbers() }
    }

    func hudNumbers() {
        guard let h = hud else { return }
        ruleHasAny = !matchRuleName(G.rule[0]).isEmpty
        updateRoundTexts(roundIn ? roundShown : G.turn)
        if let r = h.find("CurrentFamRule") {
            h.setText(r, "TextBlock_SkillName", matchRuleName(G.rule[0]))
            h.setText(r, "TextBlock_SkillName2", matchRuleName(G.rule[1]))
            h.setVis(r, "Overlay_Name2", !matchRuleName(G.rule[1]).isEmpty ? 3 : 1)
            let tint = DGColor(r: 0.92, g: 0, b: 0.31, a: 1)
            h.setColor(r, "ImageBar", tint)
            h.setColor(r, "ImageBar2", tint)
        } else {
            h.setText("TextBlock_SkillName", matchRuleName(G.rule[0]))
            h.setText("TextBlock_SkillName2", matchRuleName(G.rule[1]))
            h.show("Overlay_Name2", !matchRuleName(G.rule[1]).isEmpty)
            let tint = DGColor(r: 0.92, g: 0, b: 0.31, a: 1)
            h.setColor("ImageBar", tint)
            h.setColor("ImageBar2", tint)
        }
        setCoin(G.coins, animated: true)
    }

    private func updateRoundTexts(_ turn: Int) {
        guard let h = hud else { return }
        if let r = h.find("RoundTurnCount") {
            h.setText(r, "TextBlock_Level", matchFormat(uiT("SYS_05BTN_TURN_000"), G.level))
            h.setText(r, "TextBlock_Round", matchFormat(uiT("SYS_05BTN_TURN_010"), G.round))
            h.setText(r, "TextBlock_Turn_Count", "\(turn)")
        } else {
            h.setText("TextBlock_Level", matchFormat(uiT("SYS_05BTN_TURN_000"), G.level))
            h.setText("TextBlock_Round", matchFormat(uiT("SYS_05BTN_TURN_010"), G.round))
            h.setText("TextBlock_Turn_Count", "\(turn)")
        }
    }

    /// UDGRound::Slide
    private func slideRound(_ on: Bool) {
        guard let h = hud, let v = h.find("RoundTurnCount") else { return }
        if on {
            roundIn = true
            h.stop("Out", scope: v)
            h.show("RoundTurnCount", true, 3)
            if G.turn < roundShown { roundShown = G.turn }
            updateRoundTexts(roundShown)
            h.play("In", scope: v) { [weak self] in
                self?.after(0.2) { [weak self] in self?.roundCountUp() }
            }
        } else if roundIn {
            roundIn = false
            h.stop("In", scope: v)
            h.play("Out", scope: v) { [weak self] in
                guard let self = self, !self.roundIn, let h = self.hud, let v = h.find("RoundTurnCount") else { return }
                v.visOverride = 1
                h.relayout()
            }
        }
    }

    private func roundCountUp() {
        guard roundIn, let h = hud, let v = h.find("RoundTurnCount") else { return }
        roundShown = G.turn
        updateRoundTexts(roundShown)
        h.play("RoundUp", scope: v)
    }

    /// UDGRule::Slide
    private func slideRule(_ on: Bool) {
        guard let h = hud, let v = h.find("CurrentFamRule") else { return }
        if on {
            if !ruleHasAny { return }
            ruleIn = true
            h.stop("Out", scope: v)
            h.show("CurrentFamRule", true, 3)
            h.play("In", scope: v)
        } else if ruleIn {
            ruleIn = false
            h.stop("In", scope: v)
            h.play("Out", scope: v) { [weak self] in
                guard let self = self, !self.ruleIn, let h = self.hud, let v = h.find("CurrentFamRule") else { return }
                v.visOverride = 1
                h.relayout()
            }
        }
    }

    /// UDGCoin::Slide (DGCoinPanel)
    private func coinSlide(_ b: Bool) {
        guard let h = hud, let coin = h.find("WB_Coin") else { return }
        if b {
            if !coinShown {
                h.stop("ShowChangeValue", scope: coin)
                h.setVis(coin, "Overlay_0", 1)
            }
            h.show("WB_Coin", true, 4)
            coinShown = true
            h.play("In", scope: coin)
        } else {
            guard coinShown else { return }
            coinShown = false
            h.play("In", scope: coin, reverse: true) { [weak self] in
                guard let self = self, !self.coinShown, let h = self.hud, let coin = h.find("WB_Coin") else { return }
                h.setVis(coin, 1)
            }
        }
    }

    /// UDGCoin::Set
    private func setCoin(_ n: Int, animated: Bool = true) {
        guard let h = hud else { return }
        if animated && n == coinGoal { return }
        let by = n - coinGoal
        coinGoal = n
        let coin = h.find("WB_Coin")
        if !animated || !coinShown {
            coinValue = n
            if let coin = coin { h.setText(coin, "Money_text", "\(coinValue)") } else { h.setText("Money_text", "\(coinValue)") }
            return
        }
        coinStep = max((abs(coinGoal - coinValue) + 24) / 25, 1)
        if let coin = coin {
            h.setText(coin, "Money_text", "\(coinValue)")
            h.setText(coin, "Money_text_ChangeValue", by > 0 ? "+\(by)" : "\(by)")
            h.setVis(coin, "Overlay_0", 3)
            h.setVis(coin, "Money_text_ChangeValue", 3)
            h.play("ShowChangeValue", scope: coin)
        }
        coinTick()
    }

    private func coinTick() {
        guard coinValue != coinGoal, let h = hud, let coin = h.find("WB_Coin") else { return }
        let next = coinValue < coinGoal ? min(coinGoal, coinValue + coinStep) : max(coinGoal, coinValue - coinStep)
        coinValue = next
        h.setText(coin, "Money_text", "\(coinValue)")
        h.play("Update", scope: coin)
        if coinValue != coinGoal {
            after(0.02) { [weak self] in self?.coinTick() }
        } else {
            after(0.95) { [weak self] in
                guard let self = self, let h = self.hud, let coin = h.find("WB_Coin") else { return }
                h.setVis(coin, "Overlay_0", 1)
                h.relayout()
            }
        }
    }

    // MARK: menus (GameMenuOpenButton / StatusCheckButton)

    private func menuPressed() {
        dgLog("Match: GameMenuOpenButton pressed phase=\(phase.rawValue)\n")
        gameMenuOpen()
    }

    private func statusPressed() {
        dgLog("Match: StatusCheckButton pressed phase=\(phase.rawValue)\n")
    }

    /// Unit 14 hook: full WB_GameMenu pause overlay.
    private func gameMenuOpen() {
        // implemented with WB_GameMenu (unit 14)
    }

    // MARK: bottles (Bottles(): deal, tray, bonus panel)

    private func startBottles() {
        guard !cancelled else { return }
        phase = .bottles
        bTwo = false; bBell = false; halve = 0
        drinkYou = [-1, -1]; drinkHer = [-1, -1]
        bottleBusy = false
        bottleShuffleGen += 1
        deal_bottles()
        hudNumbers()
        dgLog("Match: bottles turn=\(G.turn) bottles=\(G.bottles) coins=\(G.coins)\n")
        coinSlide(true)
        // FamIdle + View(EView::Bottles, .5f) + Wait(1.f)
        after(dgFast ? 0.15 : 1.0) { [weak self] in self?.presentBottleTray() }
    }

    private func presentBottleTray() {
        guard !cancelled, let w = world, let h = hud else { return }
        let special = w.trayMake(0)
        w.trayMove(true, sec: 0.25)
        dgLog("Match: tray down special=\(special)\n")
        bonus_preview()
        hudNumbers()
        if !bannerShown {
            bannerShown = true
            slideRound(true)
            slideRule(true)
        }
        makeBonusPanel()
        dgLog("Match: bottles ready base=\(bonus_parts().base) special=\(bonus_parts().special) maxsame=\(bonus_parts().maxsame) bonus=\(G.last_coin)\n")
        presentBottleChoice()
        after(0.6) { [weak self] in self?.debugLogHud("ready") }
    }

    private func makeBonusPanel() {
        guard let h = hud else { return }
        let p = bonus_parts()
        if let old = bonusPanel { h.removeScope(old); bonusPanel = nil }
        let bon = h.addComponent("WB_MainGame_DrinkDeckBonus")
        bonusPanel = bon
        if let bon = bon {
            h.play("FadeIn", scope: bon)
            h.setText(bon, "TextBlock_Basic", "\(uiT("SYS_05BTN_ING_011")) : \(p.base)")
            h.setText(bon, "TextBlock_Special", "\(uiT("SYS_05BTN_ING_013")) : \(p.special * 5)")
            let same = p.maxsame >= 3 ? "× 2" : p.maxsame == 2 ? "× 1.5" : "0"
            h.setText(bon, "TextBlock_SameAlcohol", "\(uiT("SYS_05BTN_ING_012")) : \(same)")
            h.setText(bon, "TextBlock_CoinBonus", "+ \(G.last_coin)")
            dgLog("Match: bonus panel texts basic=\(uiT("SYS_05BTN_ING_011")) special=\(uiT("SYS_05BTN_ING_013")) same=\(uiT("SYS_05BTN_ING_012")) coin=+ \(G.last_coin)\n")
        }
    }

    /// Bon->Play("FadeOut") then Drop(Bon).
    private func fadeBonusPanel() {
        guard let h = hud, let bon = bonusPanel else { return }
        bonusPanel = nil
        if h.animDef("FadeOut", scope: bon) != nil {
            h.play("FadeOut", scope: bon) { [weak h, weak bon] in h?.removeScope(bon) }
        } else {
            h.removeScope(bon)
        }
    }

    private func dropBonusPanel() {
        guard let h = hud, let bon = bonusPanel else { return }
        bonusPanel = nil
        h.removeScope(bon)
    }

    // MARK: choice loop (UDGDirector::Bottles while !bOk)

    private func presentBottleChoice() {
        guard !cancelled, let h = hud, phase == .bottles, !bottleBusy else { return }
        let c: MatchChoiceController
        if let cur = choiceCtl { c = cur } else {
            let nc = MatchChoiceController()
            nc.host = h
            nc.leftKeeps = true
            nc.log = { s in dgLog(s) }
            nc.onPick = { [weak self, weak nc] right in
                guard let self = self, let nc = nc, self.choiceCtl === nc, !self.bottleBusy, self.phase == .bottles else { return }
                if right { self.bottleLockIn() } else { self.bottleChange() }
            }
            choiceCtl = nc
            c = nc
        }
        let ok = c.present(left: uiT("SYS_05BTN_ING_000"), right: uiT("SYS_05BTN_ING_001"), leftCost: reroll_cost())
        c.showHandCheck(G.hand_n > 0)
        if let btn = c.handCheckButton() {
            btn.onPress = { [weak self] in self?.bottleHandCheck() }
        }
        c.setEnabled(true)
        dgLog("Match: choice open ok=\(ok) left=\(uiT("SYS_05BTN_ING_000")) right=\(uiT("SYS_05BTN_ING_001")) cost=\(reroll_cost()) coins=\(G.coins) hand=\(G.hand_n)\n")
        // simulator scenario hook: DG_BOTTLE=change,lock (comma separated, DG_BOTTLE_GAP s apart, DG_BOTTLE_DELAY initial)
        let env = ProcessInfo.processInfo.environment
        if !bottleDebugDone, let raw = env["DG_BOTTLE"], !raw.isEmpty {
            bottleDebugDone = true
            let acts = raw.split(separator: ",").map(String.init)
            let gap = Double(env["DG_BOTTLE_GAP"] ?? "") ?? 1.4
            let first = Double(env["DG_BOTTLE_DELAY"] ?? "") ?? 1.2
            func runAct(_ k: Int) {
                guard k < acts.count else { return }
                if acts[k] == "change" { self.choiceCtl?.simulatePress(false) }
                else if acts[k] == "lock" { self.choiceCtl?.simulatePress(true) }
                self.after(gap) { runAct(k + 1) }
            }
            after(first) { runAct(0) }
        }
    }

    /// LoadingPause (1.0.1 View Hand): cards are only to look at; back returns to the same screen.
    private func bottleHandCheck() {
        guard !cancelled, phase == .bottles, !bottleBusy, choiceCtl != nil else { return }
        loadingPausePresent(extraHidden: [choiceCtl?.scope]) { [weak self] in
            guard let self = self, let h = self.hud else { return }
            self.setHud(true)
            self.coinSlide(true)
            if let bon = self.bonusPanel { h.setVis(bon, 0) }
            if let c = self.choiceCtl {
                if let cs = c.scope { h.setVis(cs, 0) }
                c.setEnabled(true)
                c.showHandCheck(G.hand_n > 0)
            }
            dgLog("Match: bottles hand check closed phase=\(self.phase.rawValue)\n")
        }
    }

    /// Left hand (bLeftKeeps = true): reroll() or the Error beat; then the old tray flies up.
    private func bottleChange() {
        guard !bottleBusy, !cancelled, phase == .bottles, let _ = choiceCtl else { return }
        bottleBusy = true
        let ok = reroll()
        dgLog("Match: reroll ok=\(ok) cost=\(reroll_cost()) coins=\(G.coins) rerolls=\(G.rerolls)\n")
        if !ok {
            dgLog("Match: SE Error\n")
            after(dgFast ? 0.1 : 0.6) { [weak self] in self?.bottleChangeCancel() }
        } else {
            bottleChangeCancel()
        }
    }

    /// BP_DrinkBoard.Hide + LoseCoins + SetIsEnabled(false) + Wait(.5) + Drop(Bon) + continue.
    private func bottleChangeCancel() {
        guard !cancelled, phase == .bottles, let h = hud else { return }
        world?.trayHide(); world?.trayMove(false, sec: 0.25); world?.setNeedsDisplay()
        fadeBonusPanel()
        dgLog("Match: SE LoseCoins\n")
        hudNumbers()
        choiceCtl?.setEnabled(false)
        after(dgFast ? 0.12 : 0.5) { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .bottles else { return }
            if let h = self.hud { h.relayout() }
            self.redrawBottleTray()
        }
    }

    private func redrawBottleTray() {
        guard !cancelled, phase == .bottles, let w = world, let _ = hud else { bottleBusy = false; return }
        let special = w.trayMake(0)
        w.trayMove(true, sec: 0.25); w.setNeedsDisplay()
        dgLog("Match: tray down special=\(special) rerolls=\(G.rerolls) cost=\(reroll_cost())\n")
        bonus_preview(); hudNumbers()
        makeBonusPanel()
        choiceCtl?.setEnabled(true)
        choiceCtl?.showHandCheck(G.hand_n > 0)
        if let c = choiceCtl {
            _ = c.present(left: uiT("SYS_05BTN_ING_000"), right: uiT("SYS_05BTN_ING_001"), leftCost: reroll_cost())
            c.setEnabled(true)
            c.showHandCheck(G.hand_n > 0)
        }
        bottleBusy = false
        dgLog("Match: bottles ready base=\(bonus_parts().base) special=\(bonus_parts().special) maxsame=\(bonus_parts().maxsame) bonus=\(G.last_coin)\n")
    }

    /// Right hand: lock_in() -> bonus coins -> open glasses sorted by ABV -> shuffle -> cards.
    private func bottleLockIn() {
        guard !bottleBusy, !cancelled, phase == .bottles, let c = choiceCtl else { return }
        bottleBusy = true
        bottleShuffleGen += 1
        let n = lock_in()
        // U->Close(C) right when the right hand is chosen (before the bonus beat).
        c.close()
        if choiceCtl === c { choiceCtl = nil }
        hudNumbers()
        if n > 0 { dgLog("Match: SE GainCoins +\(n) coins=\(G.coins)\n") }
        dgLog("Match: lock_in bonus=\(n) coins=\(G.coins) bottles=\(G.bottles)\n")
        after(dgFast ? 0.1 : 0.4) { [weak self] in
            guard let self = self, !self.cancelled, let w = self.world else { return }
            self.dropBonusPanel()
            self.viewNormal()
            for i in 0..<3 {
                let d = G.bottles[i]
                let abv = Int(dgClamp(Float(drinks[d].abv * G.mult), -99, 99))
                G.glass[i] = GlassT(drink: d, abv: abv, known: true, removed: false, taken: WHO_NONE, taken2: WHO_NONE)
            }
            G.glass.sort { $0.abv > $1.abv }
            w.glassesMake(start: true)
            w.setNeedsDisplay()
            dgLog("Match: SE PutGlass glasses=\(G.glass.map { "\($0.drink):\($0.abv)" }.joined(separator: ","))\n")
            rules_trace("lock_in")
            let holdPut = Double(ProcessInfo.processInfo.environment["DG_HOLD_PUT"] ?? "") ?? 0
            self.after((dgFast ? 0.15 : 0.61) + holdPut) { [weak self] in
                guard let self = self, !self.cancelled else { return }
                self.coinSlide(false)
                self.slideRound(false)
                self.slideRule(false)
                self.bottleBusy = false
                self.startShuffle()
            }
        }
    }

    // MARK: Shuffle (DGMatch.cpp UDGDirector::Shuffle: 1.17 s glass exchange)

    private func startShuffle() {
        guard !cancelled, let w = world, let _ = hud else { return }
        bottleShuffleGen += 1
        let gen = bottleShuffleGen
        w.hideRingsForShuffle()
        w.setNeedsDisplay()
        let t0 = CACurrentMediaTime()
        let holdMid = Double(ProcessInfo.processInfo.environment["DG_HOLD_MID"] ?? "") ?? 0
        var holdStart: Double = -1
        var heldTotal: Double = 0

        func step() {
            guard !cancelled, bottleShuffleGen == gen, let w = world else { return }
            let now = CACurrentMediaTime()
            let spd: Double = dgFast ? 4 : 1
            var T = Float((now - t0 - heldTotal) * spd)
            if holdMid > 0 && holdStart < 0 && T >= 0.5333 { holdStart = now }
            if holdStart >= 0 && heldTotal < holdMid {
                heldTotal = min(holdMid, now - holdStart)
                T = Float((now - t0 - heldTotal) * spd)
            }
            if T >= 0.5333 && !shuffleMixed {
                shuffleMixed = true
                w.shuffleMidpoint()
                dgLog("Match: shuffle mixed glasses=\(G.glass.map { "\($0.drink):\($0.abv)" }.joined(separator: ","))\n")
            }
            w.shufflePose(min(T, 1.17))
            w.setNeedsDisplay()
            if T >= 0.7 && !shuffleSe0 { shuffleSe0 = true; dgLog("Match: SE PutGlass\n") }
            if T >= 0.7625 && !shuffleSe1 { shuffleSe1 = true; dgLog("Match: SE PutGlass\n") }
            if T >= 0.8667 && !shuffleSe2 { shuffleSe2 = true; dgLog("Match: SE PutGlass\n") }
            if T >= 1.17 {
                w.finishShuffle(); w.setNeedsDisplay()
                dgLog("Match: shuffle done\n")
                rules_trace("shuffle")
                return
            }
            after(1.0 / 30.0) { step() }
        }
        shuffleMixed = false; shuffleSe0 = false; shuffleSe1 = false; shuffleSe2 = false
        step()
        // main loop: Spawn(Shuffle()); co_await Wait(.8f); co_await Cards()
        after((dgFast ? 0.2 : 0.8) + max(0, holdMid)) { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .bottles else { return }
            self.presentCardsHand()
        }
    }

    private func debugLogHud(_ tag: String) {
        guard let h = hud else { return }
        var parts: [String] = []
        for n in ["GameMenuOpenButton", "RoundTurnCount", "CurrentFamRule", "WB_Coin"] {
            if let v = h.find(n) {
                parts.append("\(n)=[\(Int(v.frame.minX)),\(Int(v.frame.minY)) \(Int(v.frame.width))x\(Int(v.frame.height)) hidden=\(v.isHidden) vis=\(v.visibility) txt=\(v.text)]")
            } else { parts.append("\(n)=MISSING") }
        }
        if let r = h.find("RoundTurnCount") {
            let sub = ["TextBlock_Level", "TextBlock_Round", "TextBlock_Turn", "TextBlock_Turn_Count"].map { n -> String in
                if let t = h.find(r, n) { return "\(n)=[\(Int(t.frame.minX)),\(Int(t.frame.minY)) \(Int(t.frame.width))x\(Int(t.frame.height)) hidden=\(t.isHidden) vis=\(t.visibility) txt=\(t.text)]" }
                return "\(n)=MISSING"
            }
            parts.append("roundsub " + sub.joined(separator: " "))
        }
        if let b = bonusPanel {
            let txts = ["TextBlock_Basic", "TextBlock_Special", "TextBlock_SameAlcohol", "TextBlock_CoinBonus", "Text_Heading"].map { n -> String in
                if let t = h.find(b, n) { return "\(n)=[\(Int(t.frame.minX)),\(Int(t.frame.minY)) \(Int(t.frame.width))x\(Int(t.frame.height)) hidden=\(t.isHidden) vis=\(t.visibility) txt=\(t.text)]" }
                return "\(n)=MISSING"
            }
            parts.append("bonus=[\(Int(b.frame.minX)),\(Int(b.frame.minY)) \(Int(b.frame.width))x\(Int(b.frame.height)) hidden=\(b.isHidden)] " + txts.joined(separator: " "))
        } else { parts.append("bonus=nil") }
        dgLog("Match: hud \(tag) " + parts.joined(separator: " | ") + "\n")
    }

    // MARK: camera views (DGMatch.cpp EView / RigAt / RigPitch + script SetCameraOffset)

    private func setView(_ base: SIMD3<Float>, pitch: Float) {
        bar?.setRig(baseUE: base, yaw: -90, pitch: pitch, fov: 70)
        world?.setNeedsDisplay()
    }
    private func viewNormal() { setView(SIMD3<Float>(0, 40, 170), pitch: 0) }
    /// EView::Cards = Far looking 15 down + CS_Battle_Trick_Wait_Select offset X=20.
    private func viewCards() { setView(SIMD3<Float>(0, 20, 170), pitch: -15) }
    /// EView::Near + X=20 (card glass pick, script CS_Battle_Trick_Wait_Select offset).
    private func viewNearPick() { setView(SIMD3<Float>(0, -18, 165), pitch: 0) }
    /// EView::Board = RigAt[4] (60, -35, 180), pitch 0 (DrinkResult board view).
    private func viewBoard() { setView(SIMD3<Float>(60, -35, 180), pitch: 0) }

    // MARK: film / frame (Film0 + WB_Common_Frame)

    private var filmGen = 0
    private func filmFade(_ to: CGFloat, _ dur: Double, then: (() -> Void)? = nil) {
        filmGen += 1
        let g = filmGen
        guard let film = filmLayer else {
            if let t = then { after(0.01) { t() } }
            return
        }
        UIView.animate(withDuration: max(dur, 0.001), delay: 0, options: [.curveEaseInOut, .beginFromCurrentState], animations: {
            film.alpha = to
        }, completion: { [weak self] _ in
            guard let self = self, !self.cancelled, self.filmGen == g else { return }
            then?()
        })
    }

    private func showCardFrame() {
        dropCardFrame()
        guard let h = hud, let s = h.addComponent("WB_Common_Frame") else { return }
        h.setVis(s, "HeadingRoot", 1)   // Frame0->Show("HeadingRoot", false)
        h.setVis(s, 3)                  // HitTestInvisible
        cardFrameScope = s
        dgLog("Match: frame WB_Common_Frame heading hidden\n")
    }

    private func dropCardFrame() {
        if let h = hud, let s = cardFrameScope { h.removeScope(s) }
        cardFrameScope = nil
    }

    // MARK: cards loop (DGMatch.cpp UDGDirector::Cards / UseCard)

    private static let battleScript = ["Check", "TwoHand", "CoolDown", "DemonBlessing", "MadnessBell", "Breakthrough", "Doping", "HeavenHell", "PukeyKiss", "ResetShot"]

    private func cardUsableAnyLeft() -> Bool {
        for k in 0..<G.hand_n { if card_usable(k).0 { return true } }
        return false
    }

    private func presentCardsHand() {
        guard !cancelled, let hc = handCtl, hud != nil else { return }
        // UDGDirector::Cards skips the whole hand loop when there is nothing in hand (round 1 hand limit is 0).
        if G.hand_n == 0 {
            dgLog("Match: hand empty -> cards done (skips WB_MainGame_BeforeStart_V2)\n")
            finishCards()
            return
        }
        phase = .cards
        cardBusy = false
        viewCards()
        setHud(false)
        handCards = MatchCardVM.hand()
        let env = ProcessInfo.processInfo.environment
        let autoFocus = env["DG_NOFOCUS"] == nil
        let ok = hc.present(cards: handCards, autoFocus: autoFocus)
        dgLog("Match: hand open cards=\(G.hand_n) vm=\(handCards.count) p_alc=\(G.p_alc) coins=\(G.coins) tax=\(G.tax) present=\(ok) autoFocus=\(autoFocus)\n")
        if !matchRuleName(G.rule[0]).isEmpty {
            let names = [matchRuleName(G.rule[0]), matchRuleName(G.rule[1])]
            after(0.4) { [weak self] in self?.handCtl?.showRules(names, show: true) }
        }
    }

    private func debugEnterCards() {
        guard handCtl != nil else { dgLog("Match: debug cards no controller hand=\(G.hand_n)\n"); return }
        let env = ProcessInfo.processInfo.environment
        if let a = env["DG_ALC"], let v = Int(a) { G.p_alc = v }
        if let c = env["DG_COINS"], let v = Int(c) { G.coins = v }
        // debug hand for simulator verification (mirrors the original -DGCards test hand)
        if let d = env["DG_DEAL"], !d.isEmpty {
            G.hand_n = 0
            let rank = Int(env["DG_RANK"] ?? "0") ?? 0
            for p in d.split(separator: ",") { if let t = Int(p) { add_card(t, rank, 0) } }
            dgLog("Match: debug deal [\(d)] rank=\(rank) hand=\(G.hand_n)\n")
        }
        presentCardsHand()
        after(0.8) { [weak self] in self?.handCtl?.debugLog("ready") }
        if let f = env["DG_FOCUS"], let v = Int(f) {
            after(1.0) { [weak self] in
                guard let self = self, let b = self.handCtl?.cardButton(v) else { return }
                self.hud?.focus(b)
                self.after(0.5) { [weak self] in self?.handCtl?.debugLog("after-focus") }
            }
        }
        if let t = env["DG_TAP"], let v = Int(t) {
            after(1.4) { [weak self] in
                self?.handCtl?.simulateTap(v)
                self?.after(0.8) { [weak self] in self?.handCtl?.debugLog("after-tap") }
            }
        }
    }

    private func cardPicked(_ i: Int) {
        guard !cancelled, !cardBusy, let hc = handCtl else { return }
        guard i >= 0, i < handCards.count, i < G.hand_n else { return }
        let vm = handCards[i]
        let t = G.hand[i].type
        let r = card_rank(i)
        guard card_usable(i).0 else { dgLog("Match: cardPicked unusable idx=\(i)\n"); return }
        _ = hc
        cardBusy = true
        phase = .cards
        dgLog("Match: OnCard idx=\(i) type=\(t) rank=\(r) num=\(vm.num) p_alc=\(G.p_alc) hand=\(G.hand_n) title=\(vm.title)\n")
        // H->UseCard(I) anim (already played by MatchHandController) + TakeTrickCard beat, then Film0 black .15
        after(dgFast ? 0.05 : 0.30) { [weak self] in
            guard let self = self, !self.cancelled else { return }
            self.filmFade(1, 0.15) { [weak self] in
                guard let self = self, !self.cancelled else { return }
                self.useCardCommence(i, t, r, vm)
            }
        }
    }

    /// Cards(): after UseCard the hand is closed, Frame0 up, Hud(false), View(Normal).
    private func useCardCommence(_ i: Int, _ t: Int, _ r: Int, _ vm: MatchCardVM) {
        showCardFrame()
        handCtl?.close()
        setHud(false)
        viewNormal()
        dgLog("Match: useCard start idx=\(i) type=\(t) rank=\(r)\n")
        runUseCard(i, t, r, vm)
    }

    private func runUseCard(_ i: Int, _ t: Int, _ r: Int, _ vm: MatchCardVM) {
        if card_needs_glass(t) {
            filmFade(0, 0.30)
            let ok = (0..<3).filter { !G.glass[$0].removed && !(t == C.CHECK && G.glass[$0].known) }
            dgLog("Match: pickGlass start type=\(t) ok=\(ok)\n")
            pickGlass(guide: "SYS_BATTLE_GRASSCHOSEN", cancel: true, ok: ok) { [weak self] at in
                guard let self = self, !self.cancelled, self.cardBusy else { return }
                if at < 0 {
                    dgLog("Match: pickGlass cancelled -> card stays hand idx=\(i)\n")
                    self.cancelCardUse(reason: "pick-cancel", i: i, t: t)
                    return
                }
                self.world?.glassSelectToTypeB(at)   // SELECT then PF_GLASS_A_TYPEB loop
                self.world?.setNeedsDisplay()
                self.filmFade(1, 0.25) { [weak self] in
                    guard let self = self, !self.cancelled else { return }
                    self.cardFilmThenUse(i, t, r, vm, at: at)
                }
            }
            return
        }
        cardFilmThenUse(i, t, r, vm, at: -1)
    }

    /// SkillMovie(T, R): card film (stand-in art; the pak video media is not extracted), cancellable with Back.
    private func cardFilmThenUse(_ i: Int, _ t: Int, _ r: Int, _ vm: MatchCardVM, at: Int) {
        dgLog("DG: card \(t) rank \(r) glass \(at) rule \(G.rule[0]) \(G.rule[1]) you \(G.p_alc) Femme \(G.f_alc)\n")
        if t == C.PUKEYKISS {   // Pukey Kiss plays at the cheers, no skill movie now
            cardCommit(i, t, r, vm, at: at)
            return
        }
        guard let h = hud else { cardCommit(i, t, r, vm, at: at); return }
        let film = MatchFilmController(host: h)
        filmCtl = film
        film.present(card: vm, bCard: true, total: dgFast ? 0.45 : 0.9) { [weak self] back in
            guard let self = self, !self.cancelled else { return }
            self.filmCtl = nil
            if back {
                dgLog("Match: card back idx=\(i) type=\(t) stays hand\n")
                if at >= 0 { self.world?.glassLoop(at); self.world?.glassLook(at); self.world?.setNeedsDisplay() }
                self.cancelCardUse(reason: "card-back", i: i, t: t)
                return
            }
            self.cardCommit(i, t, r, vm, at: at)
        }
    }

    private func openGlassFx(_ at: Int, fx: String, se: String, hold: Double) {
        guard at >= 0 else { return }
        if !se.isEmpty { dgLog("Match: SE \(se) glass=\(at)\n") }
        world?.openGlass(at, fx: fx)
        world?.setNeedsDisplay()
        after(0.625) { [weak self] in
            guard let self = self, at >= 0, at < 3 else { return }
            self.world?.glassLook(at)
            self.world?.setNeedsDisplay()
        }
    }

    /// UseCard after the film: pay tax, remove the card, run the card's effect and reaction.
    private func cardCommit(_ i: Int, _ t: Int, _ r: Int, _ vm: MatchCardVM, at: Int) {
        let handBefore = G.hand_n
        let tax = G.tax
        let taxCost = tax != 0 ? spent(tax) : 0
        remove_card(i)
        dgLog("Match: card committed type=\(t) rank=\(r) glass=\(at) hand \(handBefore)->\(G.hand_n) tax=\(tax) cost=\(taxCost) coins=\(G.coins)\n")
        if tax != 0 {
            setHud(true)
            coinSlide(true)
            add_coins(-taxCost)
            dgLog("Match: SE LoseCoins tax paid=\(taxCost) coins=\(G.coins)\n")
            hudNumbers()
            after(2.0) { [weak self] in self?.coinSlide(false) }
        }
        dropCardFrame()
        hud?.show("GameMenuOpenButton", true)
        hudNumbers()
        filmFade(0, 0.30)

        var wait: Double = 0
        switch t {
        case C.CHECK:
            if at >= 0 { G.glass[at].known = true }
            openGlassFx(at, fx: "PF_TRICKEFFECT_FIRE_A", se: "Trick_Check_Ignite", hold: 0)
            dgLog("Match: check opened glass=\(at) known=\(G.glass[at].known) extraPct=\(check_extra_pct(r))\n")
            if rnd(100) < check_extra_pct(r) {
                let L = (0..<3).filter { !G.glass[$0].known && !G.glass[$0].removed }
                if !L.isEmpty {
                    let k = L[rnd(L.count)]
                    G.glass[k].known = true
                    openGlassFx(k, fx: "PF_TRICKEFFECT_FIRE_A", se: "Trick_Check_Ignite", hold: 0)
                    dgLog("Match: check extra success glass=\(k)\n")
                }
            }
            wait = dgFast ? 0.4 : 1.2
        case C.TWOHAND:
            bTwo = true
            halve = twohand_halve_pct(r)
            dgLog("Match: twohand armed halve=\(halve)%\n")
        case C.COOLOFF:
            use_cooloff(r)
            hudNumbers()
            dgLog("Match: cooloff p_alc=\(G.p_alc) p_max=\(G.p_max) uses=\(G.cooloff_uses)\n")
        case C.BLESSING:
            if at >= 0 { use_blessing(r, at) }
            openGlassFx(at, fx: "PF_TRICKEFFECT_THUNDER_A", se: "Trick_DemonBlessing_Effect", hold: 0.5)
            dgLog("Match: blessing glass=\(at) abv=\(at >= 0 ? G.glass[at].abv : 0)\n")
            wait = dgFast ? 0.3 : 0.5
        case C.BELL:
            bBell = rnd(100) < bell_pct(r)
            if !bBell { dgLog("Match: SE Trick_MadnessBell_Fail\n") }
            dgLog("Match: bell rank=\(r) pct=\(bell_pct(r)) success=\(bBell)\n")
        case C.BREAK:
            if at >= 0 { use_break(r, at) }
            dgLog("Match: SE Trick_Breakthrough_Shatter || SE Trick_Hammer glass=\(at) removed=\(at >= 0 ? G.glass[at].removed : false) extraChecks=\(G.extra_checks)\n")
            if at >= 0, let w = world {
                w.spawnEffect(at: w.glassAt[at] + SIMD3<Float>(0, 3, 40.7), fx: "PF_TRICKEFFECT_HAMMER_A", sort: 30, h: 90)
                w.glassFade(at, to: 0, 0.15)
                w.glassLook(at)
                w.setNeedsDisplay()
            }
            wait = dgFast ? 0.4 : 1.0
        case C.DOPING:
            G.doping_rank = r
            dgLog("Match: doping armed rank=\(r)\n")
        case C.HEAVENHELL:
            guard let h = hud else { break }
            let cc = MatchCoinFlipController(host: h)
            coinCtl = cc
            cc.flip(rank: r) { [weak self] front in
                guard let self = self, !self.cancelled, self.cardBusy else { return }
                self.coinCtl = nil
                if at >= 0 { use_heavenhell(front, at) }
                dgLog("Match: heavenhell front=\(front) glass=\(at) drink=\(at >= 0 ? G.glass[at].drink : -1) abv=\(at >= 0 ? G.glass[at].abv : 0) known=\(at >= 0 ? G.glass[at].known : false)\n")
                self.openGlassFx(at, fx: "PF_TRICKEFFECT_SMOKE_A", se: front ? "Trick_HeavenHell_Water" : "Trick_HeavenHell_Spirytus", hold: 0)
                self.hudNumbers()
                self.finishCardReaction(t, r, i: i, handBefore: handBefore, wait: dgFast ? 0.3 : 0.6)
            }
            return
        case C.PUKEYKISS:
            G.pukey_now = true; G.pukey_rank = r
            dgLog("Match: pukey armed rank=\(r) now=\(G.pukey_now)\n")
        case C.RESET:
            use_reset(r)
            dgLog("Match: reset extraChecks=\(G.extra_checks)\n")
        default:
            break
        }
        hudNumbers()
        finishCardReaction(t, r, i: i, handBefore: handBefore, wait: wait)
    }

    /// CS_Trick_<Script>_Reaction: the scripts are a HideFrame + one Battle dialogue line (Fam's reaction).
    private func finishCardReaction(_ t: Int, _ r: Int, i: Int, handBefore: Int, wait: Double) {
        let name = t >= 0 && t < BattleView.battleScript.count ? BattleView.battleScript[t] : "?"
        dgLog("Match: reaction CS_Trick_\(name)_Reaction rank=\(r) (dialogue stand-in wait \(wait)s)\n")
        let react = max(wait, dgFast ? 0.15 : 0.5)
        after(react) { [weak self] in
            guard let self = self, !self.cancelled else { return }
            self.cardUseFinished(i: i, t: t, handBefore: handBefore)
        }
    }

    private func cardUseFinished(i: Int, t: Int, handBefore: Int) {
        guard !cancelled else { return }
        cardBusy = false
        dropCardFrame()
        setHud(true)
        let removed = G.hand_n < handBefore
        dgLog("Match: cardUseFinished type=\(t) hand=\(G.hand_n) removed=\(removed) two=\(bTwo) bell=\(bBell) halve=\(halve) cooloff=\(G.cooloff_uses) p_alc=\(G.p_alc) p_max=\(G.p_max) extraChecks=\(G.extra_checks) doping=\(G.doping_rank) pukey=\(G.pukey_now) coins=\(G.coins)\n")
        if G.cooloff_uses >= 3 { finishCards(); return }
        if removed && (t == C.TWOHAND || t == C.BELL || t == C.BREAK || t == C.PUKEYKISS) { finishCards(); return }
        if G.hand_n == 0 || bTwo || bBell || !cardUsableAnyLeft() { finishCards(); return }
        presentCardsHand()
    }

    /// UseCard aborted (glass pick cancelled / Back on the card film): the card stays in the hand and nothing is paid.
    private func cancelCardUse(reason: String, i: Int, t: Int) {
        cardBusy = false
        filmFade(0, 0.25)
        dropCardFrame()
        setHud(true)
        dgLog("Match: card cancel reason=\(reason) type=\(t) idx=\(i) hand=\(G.hand_n)\n")
        after(0.30) { [weak self] in
            guard let self = self, !self.cancelled else { return }
            if G.hand_n > 0 && !bTwo && !bBell && cardUsableAnyLeft() {
                self.presentCardsHand()
            } else {
                self.finishCards()
            }
        }
    }

    /// Right-hand "Pick a Shot" / hand cancel: OnPickGlass -> R=-1 -> close hand, Hud(true), View(Normal).
    private func cardsCancelled() {
        guard !cardBusy, let hc = handCtl, hc.isOpen else { return }
        hc.close()
        setHud(true)
        viewNormal()
        dgLog("Match: cards cancelled by hand right button\n")
        finishCards()
    }

    private func finishCards() {
        guard !cancelled else { return }
        cardBusy = false
        viewNormal()
        setHud(true)
        dgLog("Match: cards done hand=\(G.hand_n) two=\(bTwo) bell=\(bBell) halve=\(halve) cooloffUses=\(G.cooloff_uses) p_alc=\(G.p_alc) p_max=\(G.p_max) extraChecks=\(G.extra_checks) doping=\(G.doping_rank) pukey=\(G.pukey_now)\n")
        phase = .drink
        startDrinkPhase()
    }

    /// UDGDirector::Drink: pick glass(es), Femme's picks, cheers, drink, WB_MainGame_DrinkResult.
    private func startDrinkPhase() {
        guard !cancelled, let _ = hud else { return }
        phase = .drink
        drinkGen += 1
        dropHands()
        if let d = drinkResultScope { hud?.removeScope(d); drinkResultScope = nil }
        drinkYou = [-1, -1]; drinkHer = [-1, -1]
        setHud(true)
        if G.cooloff_uses < 3 { slideRule(true) }
        dgLog("Match: drink start turn=\(G.turn) p=\(G.p_alc)/\(G.p_max) f=\(G.f_alc)/\(G.f_max) glasses=\(G.glass.map { "\($0.drink):\($0.abv):k\($0.known ? 1 : 0):t\($0.taken):r\($0.removed ? 1 : 0)" }.joined(separator: ",")) hand=\(G.hand_n) two=\(bTwo) bell=\(bBell) cooloff=\(G.cooloff_uses)\n")
        drinkSkipPick = G.glass.contains { $0.removed }
        drinkPicksTarget = drinkSkipPick ? 0 : (bTwo ? 2 : 1)
        drinkPickNext(0)
    }

    private func drinkAfter(_ delay: Double, _ fn: @escaping () -> Void) {
        let d = dgFast ? max(0.012, delay * 0.12) : delay
        after(d) { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .drink else { return }
            fn()
        }
    }

    private func frameT(_ n: Float) -> Double { Double(n) * 0.041667 }

    // MARK: hands (UDGHandAnim / WB_PlayerAnimation)

    private func hand(_ name: String, loop: Bool, rate: CGFloat = 1) {
        guard let h = hud else { return }
        if handsScope == nil {
            handsScope = h.addComponent("WB_PlayerAnimation")
            h.relayout()
        }
        h.handChange("Overlay_26", name, loop: loop, rate: rate)
    }

    private func handBoth(_ two: Bool, _ offset: CGFloat) {
        guard let h = hud, handsScope != nil else { return }
        h.handBoth("Overlay_26", two, offset: offset)
    }

    private func handShowMain(_ show: Bool) {
        guard let h = hud, handsScope != nil else { return }
        h.handShowImage("Overlay_26", show)
    }

    private func handPlayFadeIn() {
        guard let h = hud, let s = handsScope, h.animDef("FadeIn", scope: s) != nil else { return }
        h.play("FadeIn", scope: s)
    }

    private func setHandsOpacity(_ o: CGFloat) {
        guard let h = hud, let s = handsScope else { return }
        h.setOpacity(s, o)
    }

    private func dropHands() {
        guard let h = hud, let s = handsScope else { return }
        h.removeScope(s)
        handsScope = nil
    }

    /// PlayFam("Bacchus.Anim.Fam.MainGame." + key): FamAnim.json choose -> bar billboard movie (stand-in if absent).
    private func drinkFamAct(_ key: String) {
        let full = "Bacchus.Anim.Fam.MainGame." + key
        if let anim = FamAnimDB.shared.choose(key, level: G.level, fAlc: Float(G.f_alc)) {
            bar?.playFamResolved(anim, loop: false)
            dgLog("Match: fam \(full) anim=\(anim)\n")
        } else {
            dgLog("Match: fam \(full) (no FamAnim entry; billboard stand-in)\n")
        }
    }

    // MARK: drink pick loop (PickGlass * 1/2 + TakeGlass)

    private func drinkPickNext(_ k: Int) {
        guard !cancelled, phase == .drink else { return }
        if k >= drinkPicksTarget { drinkPickedDone(); return }
        if k == 0 {
            dgLog("Match: talk CS_Battle_Glass_Wait_Select cooloff=\(G.cooloff_uses) (script stand-in)\n")
        }
        pickGlass(guide: "SYS_BATTLE_GRASSCHOSEN", cancel: false, ok: [0, 1, 2]) { [weak self] at in
            guard let self = self, !self.cancelled, self.phase == .drink else { return }
            if at < 0 {
                dgLog("Match: drink pick cancelled k=\(k) (Picked=-1)\n")
                self.drinkPickedDone()
                return
            }
            self.drinkYou[k] = at
            G.glass[at].taken = WHO_PLAYER
            G.glass[at].taken = WHO_NONE
            self.world?.takeGlass(at); self.world?.setNeedsDisplay()
            self.drinkAfter(0.36) {
                G.glass[at].taken = WHO_PLAYER
                self.world?.hideGlassNumberRing(at); self.world?.setNeedsDisplay()
                dgLog("Match: you take glass[\(k)]=\(at) drink=\(G.glass[at].drink) abv=\(G.glass[at].abv)\n")
                if k == 0 && self.bTwo {
                    // first of two glasses held in the left hand alone; half a second until the next one
                    self.hand("Player_WaitCheer", loop: true, rate: 1)
                    self.handBoth(true, 0)
                    self.handShowMain(false)
                    self.handPlayFadeIn()
                    self.drinkAfter(0.5) { self.drinkPickNext(k + 1) }
                } else {
                    self.drinkAfter(0.02) { self.drinkPickNext(k + 1) }
                }
            }
        }
    }

    /// after the pick loop: Slide(false), CS_Battle_Glass_Selected, Player_WaitCheer 1 s.
    private func drinkPickedDone() {
        guard !cancelled, phase == .drink else { return }
        slideRule(false)
        if !drinkSkipPick {
            dgLog("Match: talk CS_Battle_Glass_Selected (script stand-in)\n")
            let bHeld = handsScope != nil
            hand("Player_WaitCheer", loop: true, rate: 1)
            if handsScope != nil {
                handShowMain(true)
                if !bHeld { handPlayFadeIn() }
            }
            drinkAfter(1.0) { self.drinkAfterPicks() }
        } else {
            drinkAfter(0.5) { self.drinkAfterPicks() }
        }
    }

    /// reset taken, fam_pick x2, TakeGlass for each Her glass, Wait(.3), compute totals + cheers.
    private func drinkAfterPicks() {
        guard !cancelled, phase == .drink else { return }
        for i in drinkYou where i >= 0 { G.glass[i].taken = WHO_NONE }
        let h0 = fam_pick(drinkYou[0], drinkYou[1])
        var h1 = bBell ? fam_pick(drinkYou[0], h0) : -1
        if h1 == drinkYou[1] && h1 >= 0 { h1 = -1 }
        drinkHer = [h0, h1]
        dgLog("Match: femme picks you=\(drinkYou) her=\(drinkHer) bell=\(bBell)\n")
        var tcur = 0.0
        for k in 0..<2 {
            let hi = drinkHer[k]
            if hi >= 0 {
                let delay = tcur
                drinkAfter(delay) {
                    dgLog("Match: SE SelectGlass (Femme glass[\(k)]=\(hi))\n")
                    self.world?.takeGlass(hi); self.world?.setNeedsDisplay()
                    self.drinkAfter(0.36) {
                        self.world?.hideGlassNumberRing(hi); self.world?.setNeedsDisplay()
                    }
                }
                tcur += 0.5
            }
        }
        drinkAfter(tcur + 0.3) { self.drinkCheers() }
    }

    // MARK: cheers / drink / result

    private func drinkCheers() {
        guard !cancelled, phase == .drink, let h = hud else { return }
        let myWas = G.p_alc, herWas = G.f_alc
        var half = [false, false]
        var myAbv = 0, herAbv = 0, myGlasses = 0
        let bKiss = G.pukey_now
        for k in 0..<2 {
            half[k] = bTwo && rnd(100) < halve
            if drinkYou[k] >= 0 {
                let a = glass_gain(WHO_PLAYER, drinkYou[k])
                myAbv += half[k] ? a / 2 : a
                myGlasses += 1
            }
            if drinkHer[k] >= 0 { herAbv += glass_gain(WHO_FAM, drinkHer[k]) }
        }
        let herOwn = max(0, herWas + (G.decree ? -herAbv : herAbv))
        let f1 = max(0, herOwn + (bKiss ? myAbv : 0))
        let bSealed = f1 >= G.f_max && !(G.lastcall && f1 - G.f_max < 10) && (bKiss ? myWas : myWas + myAbv) < G.p_max && G.level == 4 && final_win_next()
        let bFemStrong = herAbv >= 4
        let bAnyStrong = herAbv >= 4 || myAbv >= 4
        let bSkipMe = myGlasses == 0
        dgLog("Match: drink calc you=\(drinkYou) her=\(drinkHer) myAbv=\(myAbv) herAbv=\(herAbv) glasses=\(myGlasses) half=\(half.map { $0 ? 1 : 0 }) sealed=\(bSealed) kiss=\(bKiss) p=\(G.p_alc)/\(G.p_max) f=\(G.f_alc)/\(G.f_max)\n")
        lastDrinkGlasses = myGlasses

        let setBoth: (CGFloat) -> Void = { aside in
            self.handBoth(myGlasses > 1, aside)
            self.setHandsOpacity(bSkipMe ? 0 : 1)
        }

        // cheers: Frame*10
        drinkAfter(frameT(10)) {
            self.drinkFamAct(bSealed ? "Cheers.Final" : "Cheers")
            self.hand("Player_Cheer", loop: false, rate: 1)
            setBoth(0)
            dgLog("Match: talk CS_Battle_Cheers (script stand-in)\n")
            // Frame*25, Femme done (stand-in: fixed beat), Wait(.5 + Frame*10)
            self.drinkAfter(self.frameT(25) + self.frameT(10) + 0.5) {
                // both drink
                self.drinkFamAct(bSealed ? "Drink.Final" : bFemStrong ? "Drink.Strong" : "Drink.Weak")
                self.hand("Player_Drink", loop: false, rate: 1)
                setBoth(350)
                if myAbv >= 5 && !bSkipMe {
                    dgLog("Match: pulse \(!bKiss && myWas + myAbv >= G.p_max ? "limit" : "alcohol") (screen pulse stand-in)\n")
                }
                let t0 = CACurrentMediaTime()
                if dgFast { dgLog("Match: SE Drinking\n") } else { self.drinkAfter(0.22) { dgLog("Match: SE Drinking\n") } }
                if myGlasses > 1 {
                    self.drinkAfter(0.52) { dgLog("Match: SE Drinking\n") }
                }
                let used = { Float(dgFast ? 0.12 : 1.0) * Float(CACurrentMediaTime() - t0) }
                _ = used
                let dropAt = max(0.02, 1.5 - (dgFast ? 0.30 : 0))
                self.drinkAfter(dgFast ? 0.2 : 1.5) {
                    self.dropHands()
                    // Femme drink movie finish stand-in beat
                    self.drinkAfter(dgFast ? 0.05 : 0.8) {
                        if bKiss {
                            dgLog("Match: talk CS_Battle_Trick_PukeyKiss_AfterCheer rank=\(G.pukey_rank) (script stand-in)\n")
                            self.drinkAfter(dgFast ? 0.05 : 0.9) { self.drinkSettle() }
                        } else {
                            self.drinkAfter(0.75) { self.drinkSettle() }
                        }
                    }
                }
                _ = dropAt
            }
        }

        func applyDrinksAndResult() {
            guard !self.cancelled, self.phase == .drink else { return }
            for k in 0..<2 where self.drinkYou[k] >= 0 {
                drink_glass(WHO_PLAYER, self.drinkYou[k], half[k])
            }
            for i in self.drinkHer where i >= 0 {
                drink_glass(WHO_FAM, i, false)
            }
            let bBless = blessing_after_cheers(myAbv, herAbv)
            if bKiss { G.fragment = G.f_alc >= G.f_max }
            dgLog("Match: drinks applied p=\(G.p_alc)/\(G.p_max) f=\(G.f_alc)/\(G.f_max) glasses_drunk=\(G.glasses_drunk) gauge=\(G.gauge) bless=\(bBless) fragment=\(G.fragment)\n")
            rules_trace("drinks")
            self.showDrinkResult(myAbv: myAbv, herAbv: herAbv, herOwn: herOwn, half: half,
                                 bSealed: bSealed, bAnyStrong: bAnyStrong, bKiss: bKiss, bBless: bBless)
        }
        drinkSettleHook = { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .drink else { return }
            self.drinkAfter(self.frameT(bKiss ? 2 : 10)) { applyDrinksAndResult() }
        }
    }

    private var drinkSettleHook: (() -> Void)?

    private func drinkSettle() {
        let hook = drinkSettleHook
        drinkSettleHook = nil
        hook?()
    }

    /// WB_MainGame_DrinkResult overlay timeline (Fam numbers first, then the player's).
    private func showDrinkResult(myAbv: Int, herAbv: Int, herOwn: Int, half: [Bool], bSealed: Bool, bAnyStrong: Bool, bKiss: Bool, bBless: Bool) {
        guard !cancelled, phase == .drink, let h = hud else { return }
        // Hush(); Hud(false); D = Overlay("WB_MainGame_DrinkResult", 12)
        setHud(false)
        let D = h.addComponent("WB_MainGame_DrinkResult")
        drinkResultScope = D
        guard let D = D else { finishDrinkAfterResult(myAbv: myAbv, herAbv: herAbv, bKiss: bKiss); return }
        for n in ["Overlay_0", "Overlay_1", "Overlay_2", "Overlay_3"] { h.setVis(D, n, 1) }

        func mine(_ k: Int) -> Int {
            let a = drinkYou[k] >= 0 ? glass_gain(WHO_PLAYER, drinkYou[k]) : 0
            return half[k] ? a / 2 : a
        }
        func hers(_ k: Int) -> Int {
            let a = drinkHer[k] >= 0 ? glass_gain(WHO_FAM, drinkHer[k]) : 0
            return G.decree ? -a : a
        }
        func put(_ ov: String, _ im: String, _ no: String, _ gl: Int, _ abv: Int) {
            guard gl >= 0, gl < 3 else { return }
            h.setVis(D, ov, 3)
            h.setVis(D, im, 3)
            h.setVis(D, no, 3)
            h.setImage(D, im, MatchWorldView.bottlePic(G.glass[gl].drink))
            self.setDrinkNumber(D, no, abv)
        }
        func countTime(_ by: Int) -> Double {
            0.5 + 0.5 * Double(dgClamp(Float(by - 1) / 4, 0, 1))
        }

        drinkFamAct(bSealed ? "Result.Final" : bAnyStrong ? "Result.Strong" : "Result.Weak")
        dgLog("Match: SE CheersReaction\n")
        viewBoard()
        dgLog("Match: talk CS_Battle_Judge_Start (script stand-in)\n")
        for i in 0..<3 { world?.hideGlassNumberRing(i) }
        world?.setNeedsDisplay()
        // Board->Set(HerOwn, f_max, MyWas, p_max)
        dgLog("Match: board set Fam=\(herOwn)/\(G.f_max) You=\(G.p_alc)/\(G.p_max) f_alc=\(G.f_alc)\n")
        drinkAfter(0.03) {
            h.setVis(D, "HorizontalBox_Player", 1)
            put("Overlay_2", "Image_Drink_Fam_00", "NumberFam00", self.drinkHer[0], hers(0))
            put("Overlay_3", "Image_Drink_Fam_01", "NumberFam01", self.drinkHer[1], hers(1))
            h.play("FadeIn_Fam", scope: D)
            dgLog("Match: SE JudgeBottleSlotin (Fam)\n")
            let famWait = (herOwn >= G.f_max) ? 0.1 + countTime(herAbv) + 0.1 : countTime(herAbv) + 0.2
            self.drinkAfter(famWait) {
                let bOut = G.p_alc >= G.p_max || G.f_alc >= G.f_max
                dgLog("Match: board set Fam=\(G.f_alc)/\(G.f_max) You=\(G.p_alc)/\(G.p_max) out=\(bOut)\n")
                h.setVis(D, "HorizontalBox_Player", 3)
                put("Overlay_1", "Image_Drink_Player_00", "NumberPlayer00", self.drinkYou[0], mine(0))
                put("Overlay_0", "Image_Drink_Player_01", "NumberPlayer01", self.drinkYou[1], mine(1))
                h.play("FadeIn_Player", scope: D)
                if ProcessInfo.processInfo.environment["DG_DBG_RESULT"] != nil {
                    var s = "Match: result dbg root=[\(Int(D.frame.minX)),\(Int(D.frame.minY)) \(Int(D.frame.width))x\(Int(D.frame.height))] hid=\(D.isHidden) |"
                    for n in ["HorizontalBox_Fam", "HorizontalBox_Player", "Overlay_0", "Overlay_1", "Overlay_2", "Overlay_3", "Image_Drink_Fam_00", "NumberFam00", "Image_Drink_Player_00", "NumberPlayer00"] {
                        if let v = h.find(D, n) { s += " \(n)=[\(Int(v.frame.minX)),\(Int(v.frame.minY)) \(Int(v.frame.width))x\(Int(v.frame.height)) h=\(v.isHidden) vis=\(v.visibility) a=\(String(format: "%.2f", v.alpha))]" }
                    }
                    dgLog(s + "\n")
                }
                dgLog("Match: SE JudgeBottleSlotin (Player)\n")
                if bBless { dgLog("Match: SE Playerlimit\n") }
                let playerWait: Double
                if bOut {
                    playerWait = 0.1 + max(0, countTime(myAbv) - 0.1)
                } else {
                    playerWait = countTime(myAbv)
                }
                self.drinkAfter(playerWait) {
                    self.hudNumbers()
                    if !bOut { dgLog("Match: music resume (BGM stand-in)\n") }
                    let holdResult = Double(ProcessInfo.processInfo.environment["DG_HOLD_RESULT"] ?? "") ?? 0
                    self.drinkAfter(1.0 + self.frameT(bOut ? 2 : 6)) {
                        let finish = { [weak self] in
                            guard let self = self else { return }
                            if let cur = self.drinkResultScope { h.removeScope(cur) }
                            self.drinkResultScope = nil
                            self.drinkAfter(0.02) {
                                self.finishDrinkAfterResult(myAbv: myAbv, herAbv: herAbv, bKiss: bKiss)
                            }
                        }
                        if holdResult > 0 {
                            self.after(holdResult) { [weak self] in
                                guard let self = self, !self.cancelled, self.phase == .drink else { return }
                                finish()
                            }
                        } else { finish() }
                    }
                }
            }
        }
    }

    /// the number component: WidgetSwitcher_0 (0: Image00 / 1: ImageLead + Image10 + Image11), T_Num_00..23.
    private func setDrinkNumber(_ scope: WBNodeView, _ name: String, _ abv: Int) {
        guard let h = hud, let n = h.find(scope, name) else { return }
        let v = max(-99, min(99, abv))
        let a = abs(v)
        let b2 = v < 0 || a > 9
        h.setSwitcher(n, "WidgetSwitcher_0", b2 ? 1 : 0)
        func dg(_ w: String, _ x: Int) {
            h.setImage(n, w, String(format: "T_Num_%02d", max(0, min(23, x))))
        }
        if !b2 {
            dg("Image00", a)
        } else {
            h.setVis(n, "ImageLead", v < 0 ? 3 : 1)
            if v < 0 { dg("ImageLead", 22) }
            h.setVis(n, "Image10", a > 9 ? 3 : 1)
            if a > 9 { dg("Image10", a / 10) }
            dg("Image11", a % 10)
        }
        if h.animDef("FadeIn", scope: n) != nil { h.play("FadeIn", scope: n) }
        dgLog("Match: result number \(name)=\(abv) -> v=\(v) two=\(bTwo) a=\(a)\n")
    }

    private func finishDrinkAfterResult(myAbv: Int, herAbv: Int, bKiss: Bool) {
        guard !cancelled, phase == .drink else { return }
        let bOut = G.p_alc >= G.p_max || G.f_alc >= G.f_max
        viewNormal()
        // unused glass nobody took slides back to the middle
        if !bOut {
            for i in 0..<3 where G.glass[i].taken == WHO_NONE && !G.glass[i].removed {
                let x = world?.glassAt[i].x ?? 0
                if abs(x) >= 0.5 {
                    world?.glassSlideToMiddle(i, sec: 0.3)
                    world?.setNeedsDisplay()
                    let gen = drinkGen
                    after(dgFast ? 0.02 : 0.3) { [weak self] in
                        guard let self = self, !self.cancelled, self.drinkGen == gen, self.phase == .drink else { return }
                        self.finishDrinkLog(myAbv: myAbv, herAbv: herAbv)
                    }
                    return
                }
                break
            }
        }
        finishDrinkLog(myAbv: myAbv, herAbv: herAbv)
    }

    private func finishDrinkLog(myAbv: Int, herAbv: Int) {
        guard !cancelled, phase == .drink else { return }
        let r = result()
        dgLog("DG: turn \(G.turn): you drank \(myAbv), Femme \(herAbv) -> you \(G.p_alc)/\(G.p_max), Femme \(G.f_alc)/\(G.f_max)\n")
        dgLog("Match: turn \(G.turn) result=\(r) coins=\(G.coins) gauge=\(G.gauge) hand=\(G.hand_n)\n")
        rules_trace("turn_end r=\(r)")
        phase = r != 0 ? .over : .draw
        if r != 0 {
            matchEnd(r)
        } else {
            startDrawPhase()
        }
    }

    // MARK: Match end + Growth (DGMatch.cpp Match 140-175, Growth 506-537)

    private func matchEnd(_ r: Int) {
        guard !cancelled, !ended else { return }
        ended = true
        phase = .over
        dgLog("DG: round over, result \(r) (Femme \(G.f_alc)/\(G.f_max), you \(G.p_alc)/\(G.p_max), turn \(G.turn))\n")
        G.gauge = 0
        G.last_p_alc = G.p_alc
        rules_trace("round_over r=\(r)")
        setHud(false)
        if r != 3, let fl = filmLayer { fl.isHidden = false; fl.alpha = 1 }
        switch r {
        case 1:
            let w = victory_coins()
            add_coins(w.coins)
            let first = !G.challenge && G.level == 1 && !G.fam_won
            G.fam_won = true
            G.search_win = true
            dgLog("Match: victory coins=+\(w.coins) total=\(G.coins) overkill=\(w.overkill) first=\(first) level=\(G.level) wins=\(G.level_wins) run_xp=\(G.run_xp)\n")
            // CS_EVENT_010_00 / CS_Battle_Win -> SearchSetup(true) (level_won + search_begin + SaveRun) -> Search's
            // CS_Search_StartFromWin ShowLevelUp -> Growth("", false, false). The Search 3D scene is a disclosed stand-in,
            // so the SearchSetup state runs here before the growth screen and Flow continues straight to the next match.
            level_won()
            search_begin(true)
            G.where_ = 1
            G.in_room = false
            save_run()
            rules_trace("search_setup win")
            dgLog("Match: SearchSetup(true) level=\(G.level) round=\(G.round) wins=\(G.level_wins) lives=\(G.lives) xp=\(G.xp) p_level=\(G.p_level) keys=\(G.keys) run_xp=\(G.run_xp)\n")
            growth(retry: "", bLeftOnly: false, bOver: false) { [weak self] _ in
                guard let self = self, !self.cancelled else { return }
                self.dgResultNext("win -> next match (Search stand-in)")
                self.onNextLevel?()
            }
        case 2:
            if G.lives <= 0 {
                // CS_EVENT_020_00 + CS_Battle_GameOver lead to AchieveEnding(1) and Growth("", false, true); ending scenes are a native stand-in (state only).
                G.endings |= 1 << 1
                G.endings_run |= 1 << 1
                if !dgProgress.endings.contains(1) { dgProgress.endings.append(1) }
                save_run()
                rules_trace("game_over ending=1")
                dgLog("Match: game over ending=1 lives=\(G.lives) run_xp=\(G.run_xp) xp=\(G.xp)\n")
                growth(retry: "", bLeftOnly: false, bOver: true) { [weak self] result in
                    guard let self = self, !self.cancelled else { return }
                    if G.challenge { native_new_challenge() } else { native_new_game(G.difficulty) }
                    if result == 1 {
                        save_run()
                        self.dgResultNext("over result=1 -> title")
                        self.onExitToTitle?()
                    } else {
                        G.seen_opening = true
                        G.retry = true
                        self.dgResultNext("over result=2 -> rematch")
                        self.onRematch?()
                    }
                }
            } else {
                // CS_Battle_Lose -> StartSearchMode(false) -> SearchSetup(false): --lives, search_begin(false), SaveRun;
                // then CS_Search_StartFromLose's ShowLevelUp opens the non-over Growth screen.
                G.lives -= 1
                search_begin(false)
                G.where_ = 1
                G.in_room = false
                save_run()
                rules_trace("search_setup lose")
                dgLog("Match: SearchSetup(false) lives=\(G.lives) level=\(G.level) round=\(G.round) keys=\(G.keys) run_xp=\(G.run_xp)\n")
                growth(retry: "", bLeftOnly: false, bOver: false) { [weak self] _ in
                    guard let self = self, !self.cancelled else { return }
                    self.dgResultNext("lose -> next match (Search stand-in)")
                    self.onNextLevel?()
                }
            }
        default:
            // CS_Battle_Draw: victory_coins + add_coins, then RestartMainGame -> Next = Match.
            let w = victory_coins()
            add_coins(w.coins)
            dgLog("Match: draw coins=+\(w.coins) total=\(G.coins) run_xp=\(G.run_xp) -> RestartMainGame\n")
            after(dgFast ? 0.08 : 0.8) { [weak self] in
                guard let self = self, !self.cancelled else { return }
                self.onRematch?()
            }
        }
    }

    private func dgResultNext(_ s: String) {
        dgLog("Match: result \(s)\n")
    }

    /// UDGGauge::Init (DGMenus.cpp 428-434)
    private func udgGaugeInit(_ gauge: WBNodeView?, xp: Int, level: Int, diff: Int) {
        guard let h = hud, let g = gauge else { return }
        let mx = MAX_PLEVEL
        let n = min(max(level, 1), mx - 1)
        let base = xp_for(n, diff)
        let next = xp_for(n + 1, diff) - base
        let have = max(0, min(xp - base, next))
        h.setText(g, "Text_CurrentXP", "\(have)")
        h.setText(g, "Text_NextXP", "\(next)")
        h.setText(g, "Text_CurrentLevel", "\(level)")
        h.setText(g, "Text_MaxLevel", "\(mx)")
        h.setProp(g, "ProgressBar", "Percent", next != 0 ? Double(have) / Double(next) : 1.0)
    }

    private func gAfter(_ delay: Double, _ box: MatchGrowthBox, _ fn: @escaping () -> Void) {
        after(delay) { [weak self, weak box] in
            guard let self = self, let box = box, !self.cancelled, self.growthBox === box, box.active else { return }
            fn()
        }
    }

    private func growthCleanup() {
        guard let b = growthBox else { return }
        b.active = false
        b.choice?.close(); b.choice = nil
        if let s = b.okScope { hud?.removeScope(s); b.okScope = nil }
        if let s = b.scope { hud?.removeScope(s); b.scope = nil }
        b.done = nil
        growthBox = nil
    }

    /// UDGDirector::Growth (DGMatch.cpp 506-537). done receives 0 for the non-over screen, 1/2 for the over choice.
    private func growth(retry: String, bLeftOnly: Bool, bOver: Bool, done: @escaping (Int) -> Void) {
        guard !cancelled else { return }
        if !bOver && G.run_xp <= 0 {
            dgLog("Growth: skip (bOver=false run_xp=0)\n")
            done(0)
            return
        }
        guard let h = hud else { dgLog("Growth: no hud\n"); done(0); return }
        growthCleanup()
        let box = MatchGrowthBox()
        box.bOver = bOver
        box.bLeftOnly = bLeftOnly
        box.retry = retry
        box.L0 = G.p_level
        box.X0 = G.xp
        box.curLv = G.p_level
        box.done = done
        growthBox = box
        guard let sc = h.addComponent("WB_GameOver") else {
            dgLog("Growth: WB_GameOver missing\n")
            growthBox = nil
            done(0)
            return
        }
        box.scope = sc
        h.setVis(sc, "SkipButton", 1)
        if !bOver { h.setVis(sc, "BK", 1) }
        h.play("FadeIn", scope: sc)
        let gauge = h.find(sc, "WB_GameOver_Gauge")
        box.gauge = gauge
        udgGaugeInit(gauge, xp: box.X0, level: box.L0, diff: G.difficulty)
        dgLog("Growth: open bOver=\(bOver) bLeftOnly=\(bLeftOnly) L0=\(box.L0) X0=\(box.X0) run_xp=\(G.run_xp) xp=\(G.xp) coins=\(G.coins) lives=\(G.lives) diff=\(G.difficulty)\n")
        gAfter(dgFast ? 0.05 : 0.7, box) { [weak self] in self?.growthOpen(box) }
    }

    private func growthOpen(_ box: MatchGrowthBox) {
        guard let h = hud, let sc = box.scope else { return }
        // the four values of the level stand there from the start; a level gained puts arrows and new numbers beside them
        let cats = ["SYS_05BTN_MNU_020", "SYS_05BTN_MNU_022", "SYS_05BTN_MNU_023", "SYS_05BTN_MNU_021"]
        if let rb = h.find(sc, "VerticalBox_StatusUpRoot") {
            for k in 0..<4 {
                guard let n = WBStore.shared.component("WB_GameOver_StatusUp") else { continue }
                let row = rb.addDynamicChild(n)
                box.rows[k] = row
                h.setText(row, "Text_Category", uiT(cats[k]))
                h.setText(row, "Text_Old", "\(level_stat(box.L0, k))")
                growthPut1(box, k, level_stat(box.L0, k))
            }
            h.relayout()
        }
        let gained = apply_xp()
        sync_progress()
        save_run()
        box.X1 = G.xp
        box.curX = box.X0
        box.curLv = box.L0
        dgLog("Growth: apply_xp run_xp=\(G.run_xp) xp=\(G.xp) p_level=\(G.p_level) lives=\(G.lives) hand_limit=\(G.hand_limit) levelGain=\(gained)\n")
        rules_trace("growth apply_xp")
        guard let skipBtn = h.button(in: sc, named: "SkipButton") else {
            growthFinishTick(box)
            return
        }
        if let sk = h.find(sc, "SkipButton") {
            h.setLoc(sk, "LabelText", table: "UI", key: "SYS_05BTN_EVT_000")
        }
        skipBtn.onPress = { [weak self, weak box] in
            guard let self = self, let box = box else { return }
            self.growthSkipPressed(box)
        }
        h.setVis(sc, "SkipButton", 3)
        dgLog("Growth: SE ExpGauge_Loop SkipButton shown\n")
        let env = ProcessInfo.processInfo.environment
        if env["DG_GROWTH_SKIP"] != nil {
            gAfter(dgFast ? 0.03 : 0.25, box) { [weak self] in self?.growthSkipPressed(box) }
        } else {
            let iv = dgFast ? 0.004 : 0.05
            gAfter(iv, box) { [weak self] in self?.growthTick(box) }
        }
    }

    private func growthPut1(_ box: MatchGrowthBox, _ k: Int, _ v: Int) {
        guard let h = hud, let row = box.rows[k] else { return }
        let o = level_stat(box.L0, k)
        h.setText(row, "Text_New", "\(v)")
        let vis = v != o ? 3 : 1
        h.setVis(row, "Image_Arrow", vis)
        h.setVis(row, "Text_New", vis)
        if v != o { dgLog("Growth: SE StatUp cat=\(k) \(o)->\(v)\n") }
        h.play("FadeIn", scope: row)
    }

    private func growthUp(_ box: MatchGrowthBox, _ l: Int) {
        guard let h = hud else { return }
        if let g = box.gauge { h.play("LevelUp", scope: g, speed: 0.5) }
        dgLog("Growth: SE LevelUp LevelCountUp level=\(l)\n")
        for k in 0..<4 where level_stat(l, k) != level_stat(box.curLv, k) {
            growthPut1(box, k, level_stat(l, k))
        }
        box.curLv = l
        rules_trace("growth level_up \(l)")
    }

    private func growthSkipPressed(_ box: MatchGrowthBox) {
        guard box.active, !box.skip, !box.xpDone else { return }
        box.skip = true
        dgLog("Growth: SkipButton pressed x=\(box.curX)/\(box.X1)\n")
        growthFinishTick(box)
    }

    private func growthTick(_ box: MatchGrowthBox) {
        guard box.active, !box.xpDone, let gauge = box.gauge else { return }
        if box.skip || box.curX >= box.X1 {
            growthFinishTick(box)
            return
        }
        box.curX += 1
        let l = min(level_at(box.curX, G.difficulty), G.p_level)
        udgGaugeInit(gauge, xp: box.curX, level: max(l, box.curLv), diff: G.difficulty)
        if l > box.curLv { growthUp(box, l) }
        if box.skip || box.curX >= box.X1 {
            growthFinishTick(box)
            return
        }
        let iv = dgFast ? 0.004 : 0.05
        gAfter(iv, box) { [weak self] in self?.growthTick(box) }
    }

    private func growthFinishTick(_ box: MatchGrowthBox) {
        guard box.active, !box.xpDone, let h = hud else { return }
        box.xpDone = true
        if G.p_level > box.curLv { growthUp(box, G.p_level) }
        if let g = box.gauge { udgGaugeInit(g, xp: box.X1, level: G.p_level, diff: G.difficulty) }
        if let sc = box.scope { h.setVis(sc, "SkipButton", 1) }
        dgLog("Growth: SE ExpGauge_Stop x=\(box.X1) p_level=\(G.p_level) lives=\(G.lives) xp=\(G.xp)\n")
        rules_trace("growth gauge end")
        gAfter(dgFast ? 0.02 : 0.2, box) { [weak self] in self?.growthAfterXp(box) }
    }

    private func growthAfterXp(_ box: MatchGrowthBox) {
        guard let h = hud, box.active else { return }
        sync_progress()
        save_run()
        rules_trace("growth end")
        let env = ProcessInfo.processInfo.environment
        if !box.bOver {
            // bNext = false; bWantNext = true; B = U->Open("WB_LevelUpOk", 48); OnClick OkButton; Focus; Show HelpNav false
            if let ok = h.addComponent("WB_LevelUpOk") {
                box.okScope = ok
                let ob = h.button(in: ok, named: "OkButton")
                ob?.onPress = { [weak self, weak box] in
                    guard let self = self, let box = box else { return }
                    self.growthOkPressed(box)
                }
                if let ob = ob { h.focus(ob, quiet: true) }
                h.setVis(ok, "HelpNav", 1)
            }
            dgLog("Growth: WB_LevelUpOk open level=\(G.p_level) xp=\(G.xp)\n")
            if env["DG_OK"] != nil {
                gAfter(dgFast ? 0.05 : 0.35, box) { [weak self, weak box] in
                    guard let self = self, let box = box, let ok = box.okScope,
                          let ob = self.hud?.button(in: ok, named: "OkButton") else { return }
                    self.hud?.focus(ob)
                    self.growthOkPressed(box)
                }
            }
        } else {
            var retry = box.retry
            if retry.isEmpty { retry = uiT("SYS_05BTN_TTL_000") }
            let left = uiT("SYS_05BTN_END_000")
            let right = box.bLeftOnly ? "" : retry
            box.result = 0
            let c = MatchChoiceController()
            c.host = h
            c.leftKeeps = false
            c.log = { s in dgLog(s) }
            c.onPick = { [weak self, weak box] rightHand in
                guard let self = self, let box = box, self.growthBox === box, box.active else { return }
                box.result = rightHand ? 2 : 1
                self.growthOverPick(box)
            }
            box.choice = c
            let ok = c.present(left: left, right: right)
            dgLog("Growth: WB_Choise open ok=\(ok) left=\(left) right=\(right) bLeftOnly=\(box.bLeftOnly)\n")
            if let ch = env["DG_CHOICE"] {
                let chooseRight = ch == "right" || ch == "2" || ch == "yes"
                gAfter(dgFast ? 0.05 : 0.4, box) { [weak self, weak box] in
                    guard let self = self, let box = box, let c = box.choice else { return }
                    c.simulatePress(chooseRight)
                    dgLog("Growth: debug choice press right=\(chooseRight)\n")
                }
            }
        }
    }

    private func growthOkPressed(_ box: MatchGrowthBox) {
        guard let h = hud, box.active, !box.ok else { return }
        box.ok = true
        dgLog("Growth: WB_LevelUpOk OkButton pressed\n")
        if let ok = box.okScope { h.removeScope(ok); box.okScope = nil }
        guard let sc = box.scope else { growthFinishNonOver(box); return }
        h.play("FadeOut", scope: sc, speed: 1.0)
        gAfter(dgFast ? 0.12 : 0.5, box) { [weak self] in
            guard let self = self else { return }
            if let sc = box.scope { self.hud?.removeScope(sc); box.scope = nil }
            self.growthFinishNonOver(box)
        }
    }

    private func growthFinishNonOver(_ box: MatchGrowthBox) {
        guard growthBox === box, box.active else { return }
        box.active = false
        growthBox = nil
        let cb = box.done
        box.done = nil
        dgLog("Growth: closed (non-over) xp=\(G.xp) p_level=\(G.p_level) lives=\(G.lives) hand_limit=\(G.hand_limit)\n")
        cb?(0)
    }

    private func growthOverPick(_ box: MatchGrowthBox) {
        guard let h = hud, box.active, box.result != 0, !box.overPicked else { return }
        box.overPicked = true
        box.choice?.close()
        box.choice = nil
        dgLog("Growth: over picked result=\(box.result)\n")
        if let sc = box.scope { h.play("FadeOut", scope: sc, speed: 0.5) }
        gAfter(dgFast ? 0.12 : 1.0, box) { [weak self, weak box] in
            guard let self = self, let box = box else { return }
            if let fl = self.fadeLayer { fl.isHidden = false; fl.alpha = 1 }
            if let sc = box.scope { self.hud?.removeScope(sc); box.scope = nil }
            self.growthFinishOver(box)
        }
    }

    private func growthFinishOver(_ box: MatchGrowthBox) {
        guard growthBox === box, box.active else { return }
        box.active = false
        growthBox = nil
        let cb = box.done
        box.done = nil
        let res = box.result
        dgLog("Growth: closed (over) result=\(res) xp=\(G.xp) p_level=\(G.p_level) lives=\(G.lives) coins=\(G.coins)\n")
        cb?(res)
    }

    private func debugEnterFamRule() {
        guard !cancelled else { return }
        if G.gauge < 3 { G.gauge = 3 }
        dgLog("Match: debug famRule gauge=\(G.gauge) hand=\(G.hand_n) coins=\(G.coins) f_alc=\(G.f_alc)/\(G.f_max)\n")
        famRuleStart()
    }

    // MARK: DrawCards (DGMatch.cpp UDGDirector::DrawCards + WB_MainGame_DrawCard)

    private func drawAfter(_ delay: Double, _ fn: @escaping () -> Void) {
        let d = dgFast ? max(0.015, delay * 0.12) : delay
        after(d) { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .draw else { return }
            fn()
        }
    }

    /// DrawCards(): draw_after_cheers + hand overlay with the new cards turning over, discard down to the hand limit, Hud(true).
    private func startDrawPhase() {
        guard !cancelled, phase == .draw, let _ = hud else { return }
        let bKiss = G.pukey_rank >= 0
        let was = bKiss ? 0 : G.hand_n
        let oldList = MatchCardVM.hand(all: true, count: was)
        for g in 0..<3 where G.glass[g].taken == WHO_NONE && !G.glass[g].removed {
            G.glass[g].known = true
            world?.glassLook(g)
        }
        world?.setNeedsDisplay()
        let over = draw_after_cheers(lastDrinkGlasses)
        dgLog("Match: draw cards was=\(was) new=\(G.hand_n) added=\(max(0, G.hand_n - was)) kiss=\(bKiss) lastCard=\(lastDrinkGlasses) over=\(over) hand_limit=\(G.hand_limit)\n")
        rules_trace("draw_after_cheers")
        drawGen += 1
        let gen = drawGen
        drawAfter(0.2) { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .draw, self.drawGen == gen, let h = self.hud else { return }
            // GA_MainGameState_DrawCard: down to the hand, the glasses turn into cards and fly into it
            self.world?.clearGlasses()
            self.world?.setNeedsDisplay()
            self.setHud(false)
            self.viewCards()
            if let hc = self.handCtl {
                hc.readOnly = false
                hc.onPick = { [weak self] i in self?.cardPicked(i) }
                hc.present(cards: oldList, autoFocus: false, hideRight: true)
                h.setVis(hc.scope, "StatusCheckButton", 1)
                h.setVis(hc.scope, "GameMenuOpenButton", 1)
            }
            let added = max(0, G.hand_n - was)
            if added > 0 && !bKiss {
                self.presentDrawOverlay(was: was, bKiss: bKiss, over: over, gen: gen)
            } else {
                self.handCtl?.setCards(MatchCardVM.hand(all: true), cost: 0, autoFocus: false)
                dgLog("Match: draw hand set cards=\(G.hand_n) (no new card overlay)\n")
                self.drawDiscardPhase(was: was, bKiss: bKiss, over: over, gen: gen)
            }
        }
    }

    private func presentDrawOverlay(was: Int, bKiss: Bool, over: Int, gen: Int) {
        guard let h = hud, let hc = handCtl else { return }
        guard let d = h.addComponent("WB_MainGame_DrawCard", below: hc.scope) else {
            hc.setCards(MatchCardVM.hand(all: true), cost: 0, autoFocus: false)
            drawDiscardPhase(was: was, bKiss: bKiss, over: over, gen: gen)
            return
        }
        drawScope = d
        h.setVis(d, "DiscardCoin", 1)
        h.play("FadeIn", scope: d)
        dgLog("Match: SE TrickCardServe added=\(max(0, G.hand_n - was))\n")
        let special = drinkYou.filter { $0 >= 0 }.map { G.glass[$0].drink }.filter { drinks[$0].card >= 0 }
        var sp = 0
        var views: [WBNodeView] = []
        if let box = h.find(d, "HorizontalBox_Card") {
            for i in was..<G.hand_n {
                guard let n = WBStore.shared.component("WB_MainGame_SkillCard_Draw") else { continue }
                let v = box.addDynamicChild(n)
                h.relayout()
                var res = "T_GLASS_A_TYPEA_LOOP_0001"
                if let vm = MatchCardVM.cardOf(i, all: true) {
                    let isSpecial = GameData.shared.cardDef(type: vm.type, rank: 0)?.special ?? false
                    if isSpecial && sp < special.count {
                        res = MatchWorldView.bottlePic(special[sp])
                        sp += 1
                    }
                }
                if let iv = h.find(v, "Image") {
                    var brush = asDict(iv.node.props["Brush"]) ?? [:]
                    brush["ResourceObject"] = res
                    if brush["ImageSize"] == nil { brush["ImageSize"] = [225.0, 400.0] }
                    iv.node.props["Brush"] = brush
                    iv.setNeedsDisplay()
                }
                views.append(v)
            }
            h.relayout()
        }
        drawAfter(0.5) { [weak self] in
            guard let self = self, self.phase == .draw, self.drawGen == gen, let h = self.hud else { return }
            dgLog("Match: SE TakeTrickCard\n")
            for (k, v) in views.enumerated() {
                let idx = was + k
                if let vm = MatchCardVM.cardOf(idx, all: true) {
                    if let iv = h.find(v, "Image") {
                        var brush = asDict(iv.node.props["Brush"]) ?? [:]
                        brush["ResourceObject"] = vm.icon
                        brush["ImageSize"] = [225.0, 400.0]
                        iv.node.props["Brush"] = brush
                        iv.setNeedsDisplay()
                    }
                }
                h.play("ChangeToCard", scope: v)
            }
            self.drawAfter(0.5) { [weak self] in
                guard let self = self, self.phase == .draw, self.drawGen == gen, let h = self.hud else { return }
                for v in views { h.play("Draw", scope: v) }
                self.drawAfter(0.3) { [weak self] in
                    guard let self = self, self.phase == .draw, self.drawGen == gen, let h = self.hud else { return }
                    for v in views { h.setVis(v, "Image", 1) }
                    self.handCtl?.setCards(MatchCardVM.hand(all: true), cost: 0, autoFocus: false)
                    dgLog("Match: draw hand set cards=\(G.hand_n) after overlay\n")
                    self.drawAfter(1.0) { [weak self] in
                        guard let self = self, self.phase == .draw, self.drawGen == gen else { return }
                        self.drawDiscardPhase(was: was, bKiss: bKiss, over: over, gen: gen)
                    }
                }
            }
        }
    }

    private func drawDiscardPhase(was: Int, bKiss: Bool, over: Int, gen: Int) {
        guard !cancelled, phase == .draw, drawGen == gen, let h = hud, let hc = handCtl else { return }
        var buzz: [Int] = []
        for i in 0..<G.hand_n where G.hand[i].type == C.BADBUZZ { buzz.append(i) }
        let need = max(0, min(over, G.hand_n - buzz.count))
        guard need > 0, hc.isOpen else {
            if let d = drawScope { h.setVis(d, "DiscardCoin", 1) }
            drawAfter(dgFast ? 0.05 : 0.3) { [weak self] in self?.drawFinish(gen: gen) }
            return
        }
        if let d = drawScope {
            h.setVis(d, "DiscardCoin", 3)
            if let coin = h.find(d, "DiscardCoin") {
                h.setText(coin, "Money_text", "\(G.coins)")
                h.play("In", scope: coin)
            }
        }
        dgLog("Match: discard enter need=\(need) buzz=\(buzz) hand=\(G.hand_n) over=\(over)\n")
        hc.beginDiscard(need: need, kept: buzz) { [weak self] out in
            guard let self = self, !self.cancelled, self.phase == .draw, self.drawGen == gen else { return }
            self.drawDiscardDone(out, gen: gen)
        }
        let env = ProcessInfo.processInfo.environment
        if let spec = env["DG_DISCARD"], !spec.isEmpty {
            let delay = Double(env["DG_DISCARD_DELAY"] ?? "") ?? 0.6
            drawAfter(delay) { [weak self] in
                guard let self = self, self.phase == .draw, self.drawGen == gen, hc.discardActive else { return }
                var picks: [Int] = []
                if spec == "auto" {
                    for i in 0..<hc.cards.count where picks.count < need && !buzz.contains(i) { picks.append(i) }
                } else {
                    picks = spec.split(separator: ",").compactMap { Int($0) }
                }
                hc.debugAutoDiscard(picks)
            }
        }
    }

    private func drawDiscardDone(_ out: [Int], gen: Int) {
        guard !cancelled, phase == .draw, drawGen == gen, let h = hud else { return }
        var total = 0
        for i in out {
            let c = discard_card(i)
            total += c
            dgLog("Match: discard card idx=\(i) gain=\(c) coins=\(G.coins)\n")
        }
        dgLog("Match: SE GainCoins total=\(total) coins=\(G.coins)\n")
        if let d = drawScope, let coin = h.find(d, "DiscardCoin") { h.setText(coin, "Money_text", "\(G.coins)") }
        rules_trace("discard")
        drawAfter(0.8) { [weak self] in self?.drawFinish(gen: gen) }
    }

    private func drawFinish(gen: Int) {
        guard !cancelled, phase == .draw, drawGen == gen, let h = hud else { return }
        handCtl?.close()
        if let d = drawScope {
            if let coin = h.find(d, "DiscardCoin") { h.play("In", scope: coin, reverse: true) }
            h.play("FadeOut", scope: d)
        }
        viewNormal()
        drawAfter(0.5) { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .draw, self.drawGen == gen else { return }
            if let d = self.drawScope { h.removeScope(d); self.drawScope = nil }
            self.setHud(true)
            end_turn()
            rules_trace("end_turn")
            dgLog("Match: end_turn hand=\(G.hand_n) rules=\(G.rule[0]),\(G.rule[1]) due=\(rule_due()) gauge=\(G.gauge)\n")
            self.hudNumbers()
            if rule_due() {
                self.famRuleStart()
            } else {
                self.startBottles()
            }
        }
    }

    // MARK: Femme's Deception (DGMatch.cpp UDGDirector::FamRule + DGMatchUI WB_Choise + 1.0.1 View Hand)

    private func famRuleDelay(_ delay: Double) -> Double { dgFast ? max(0.02, delay * 0.12) : delay }

    private func famRuleStart() {
        guard !cancelled, !famRuleOpen, let _ = hud else { return }
        phase = .famRule
        famRuleOpen = true
        famFirstSuggestion = true
        rule_suggest(true)
        setHud(true)
        coinSlide(true)
        dgLog("Match: FamRule begin gauge=\(G.gauge) sugg=\(G.sugg[0]),\(G.sugg[1]) names=\(matchRuleName(G.sugg[0]))|\(matchRuleName(G.sugg[1])) cost=\(rule_change_cost()) coins=\(G.coins) hand=\(G.hand_n) rule=\(G.rule[0]),\(G.rule[1])\n")
        rules_trace("rule_suggest")
        dgLog("Match: eyes glow begin (stand-in)\n")
        famRulePresentSuggestion(newSuggestion: true)
        if !famRuleDebugDone {
            famRuleDebugDone = true
            scheduleFamDebug()
        }
    }

    private func dropFamSuggestion() {
        guard let h = hud, let s = famSuggestionScope else { return }
        h.removeScope(s)
        famSuggestionScope = nil
    }

    private func famRulePresentSuggestion(newSuggestion: Bool) {
        guard famRuleOpen, phase == .famRule, let _ = hud else { return }
        famSuggGen += 1
        let tok = famSuggGen
        let first = famFirstSuggestion
        famFirstSuggestion = false
        if newSuggestion {
            dropFamSuggestion()
            dgLog("Match: Fam Suggest anim (stand-in) CS_Battle_FamRule_Suggest first=\(first ? 1 : 0) skill=\(G.sugg[0]) partner=\(G.sugg[1])\n")
            let d = famRuleDelay(0.2) + (dgFast ? 0 : (dgFast ? 0 : 0.1))
            after(d) { [weak self] in
                guard let self = self, !self.cancelled, self.famRuleOpen, self.phase == .famRule, self.famSuggGen == tok else { return }
                self.famShowSuggestion(tok: tok)
            }
        } else {
            famShowSuggestion(tok: tok)
        }
    }

    private func applyFamRulePanel(_ p: WBNodeView, rule0: Int, rule1: Int, hideHelp: Bool) {
        guard let h = hud else { return }
        let n0 = matchRuleName(rule0), n1 = matchRuleName(rule1)
        let b0 = matchRuleBody(rule0), b1 = matchRuleBody(rule1)
        let heading = rule1 != 0 ? "\(n0) & \(n1)" : n0
        let body = rule1 != 0 ? "\(b0)\n\(b1)" : b0
        h.setImage(p, "DialogueBox_Obi", "/Game/Bacchus/Art/UI/Daialogue/Bacchus_GUI_01_DaialogueBASE-02_psd/Bacchus_GUI_01_DaialogueBASE-02_Fam_Obi", keepSize: true)
        h.setLoc(p, "Text_Type", table: "UI", key: "SYS_05BTN_ING_040")
        h.setText(p, "Text_Heading", heading)
        h.setText(p, "00_Text_Main", body)
        h.setColor(p, "00_Text_Main", DGColor(r: 1, g: 0, b: 0.102, a: 1))
        h.setColor(p, DGColor(r: 1, g: 1, b: 1, a: 1))
        h.setVis(p, "WidgetSwitcher_Bottom", 1)
        h.setVis(p, "HelpButton_FamTrick", hideHelp ? 1 : 3)
        h.setVis(p, "HelpButton_DrunkTrick", 1)
        h.setVis(p, "HorizontalBox_TrickCost", 1)
    }

    private func famShowSuggestion(tok: Int) {
        guard famRuleOpen, phase == .famRule, let h = hud else { return }
        dgLog("Match: SE OpenInfoPanel\n")
        let s = h.addComponent("WB_MainGame_SuggestFamRule")
        famSuggestionScope = s
        if let s = s, let p = h.find(s, "Dialogue") {
            let r0 = G.sugg[0], r1 = G.sugg[1]
            applyFamRulePanel(p, rule0: r0, rule1: r1, hideHelp: false)
            if let hb = h.button(in: p, named: "HelpButton_FamTrick") {
                hb.onPress = { [weak self] in self?.famRuleHelpPressed() }
            }
            if h.animDef("In", scope: p) != nil { h.play("In", scope: p) }
            let heading = p.children.first(where: { $0.node.name == "Text_Heading" })?.text ?? ""
            dgLog("Match: FamRule suggestion shown rule=\(r0),\(r1) type=\(uiT("SYS_05BTN_ING_040")) heading=\"\(heading)\" panel=[\(Int(p.frame.minX)),\(Int(p.frame.minY)) \(Int(p.frame.width))x\(Int(p.frame.height))] vis=\(p.visibility)\n")
        } else {
            dgLog("Match: FamRule suggestion shown rule=\(G.sugg[0]),\(G.sugg[1]) (Dialogue missing)\n")
        }
        if famChoiceCtl == nil {
            after(famRuleDelay(0.2)) { [weak self] in
                guard let self = self, !self.cancelled, self.famRuleOpen, self.phase == .famRule, self.famSuggGen == tok else { return }
                self.famOpenChoice()
            }
        } else {
            famConfigureChoice()
        }
    }

    private func famOpenChoice() {
        guard famRuleOpen, phase == .famRule, let h = hud, famChoiceCtl == nil else { return }
        let c = MatchChoiceController()
        c.host = h
        c.leftKeeps = true
        c.log = { s in dgLog(s) }
        c.onFast = { [weak self] in self?.famChoiceFast() }
        c.onPick = { [weak self] right in if !right { self?.famChoiceLeft() } }
        famChoiceCtl = c
        let ok = c.present(left: uiT("SYS_05BTN_ING_050"), right: uiT("SYS_05BTN_ING_051"), leftCost: rule_change_cost())
        famConfigureChoice()
        dgLog("Match: FamRule choice open ok=\(ok) left=\(uiT("SYS_05BTN_ING_050")) right=\(uiT("SYS_05BTN_ING_051")) cost=\(rule_change_cost()) coins=\(G.coins) handCheck=\(G.hand_n > 0)\n")
    }

    private func famConfigureChoice() {
        guard let h = hud, let c = famChoiceCtl else { return }
        c.setEnabled(true)
        _ = c.present(left: uiT("SYS_05BTN_ING_050"), right: uiT("SYS_05BTN_ING_051"), leftCost: rule_change_cost())
        c.showHandCheck(G.hand_n > 0)
        if let b = c.handCheckButton() {
            b.onPress = { [weak self] in self?.famRuleHandCheck() }
        }
        if let s = c.scope {
            h.setVis(s, "HandCheckButton", G.hand_n > 0 ? 3 : 1)
        }
        dgLog("Match: FamRule choice set enabled=true left=\(uiT("SYS_05BTN_ING_050")) right=\(uiT("SYS_05BTN_ING_051")) cost=\(rule_change_cost()) coins=\(G.coins)\n")
    }

    private func famChoiceLeft() {
        guard famRuleOpen, phase == .famRule else { return }
        let cost = rule_change_cost()
        let ok = rule_change()
        dgLog("Match: FamRule change ok=\(ok) cost=\(cost) coins=\(G.coins) rule_changes=\(G.rule_changes) sugg=\(G.sugg[0]),\(G.sugg[1])\n")
        rules_trace("rule_change")
        if ok {
            dgLog("Match: SE LoseCoins\n")
            famChoiceCtl?.setEnabled(false)
            hudNumbers()
            dgLog("Match: eyes glow changed (stand-in)\n")
            famRulePresentSuggestion(newSuggestion: true)
        } else {
            dgLog("Match: SE Error\n")
            after(famRuleDelay(0.5)) { [weak self] in
                guard let self = self, self.famRuleOpen, self.phase == .famRule else { return }
                self.famConfigureChoice()
            }
        }
    }

    private func famChoiceFast() {
        guard famRuleOpen, phase == .famRule else { return }
        dgLog("Match: FamRule choice right OnFast cost=\(rule_change_cost()) coins=\(G.coins) gauge=\(G.gauge)\n")
        coinSlide(false)
        // GA_MainGameState_SuggestChangeRules: the coins go as you press, the hands and the rule when the hand has closed.
        // Femme agrees half a second after the hand has closed.
        after(famRuleDelay(0.8)) { [weak self] in
            guard let self = self, self.famRuleOpen, self.phase == .famRule else { return }
            self.dropFamSuggestion()
            self.famChoiceCtl?.close()
            self.famChoiceCtl = nil
            dgLog("Match: FamRule suggestion + choice closed\n")
            self.after(self.famRuleDelay(0.5)) { [weak self] in
                guard let self = self, !self.cancelled, self.famRuleOpen, self.phase == .famRule else { return }
                self.famRuleAccept()
            }
        }
    }

    private func famRuleAccept() {
        guard famRuleOpen, phase == .famRule else { return }
        rule_accept()
        hudNumbers()
        dgLog("Match: FamRule accept SE PlayFam Suggest.Yes CS_Battle_FamRule_CutIn eyesHold=3 gauge=\(G.gauge) rules=\(G.rule[0]),\(G.rule[1])\n")
        rules_trace("rule_accept")
        dgLog("Match: eyes glow activate (stand-in)\n")
        let cut = 0.9 + 0.041667 * 6 + 0.034
        after(famRuleDelay(cut)) { [weak self] in
            guard let self = self, !self.cancelled, self.famRuleOpen, self.phase == .famRule else { return }
            self.famRuleFinish()
        }
    }

    private func famRuleFinish() {
        guard famRuleOpen, phase == .famRule else { return }
        famRuleOpen = false
        famSuggGen += 1
        dropFamSuggestion()
        famChoiceCtl?.close()
        famChoiceCtl = nil
        if loadingPauseOpen { loadingPauseClose() }
        if let hs = famHelpScope, let h = hud { h.removeScope(hs); famHelpScope = nil }
        dgLog("Match: eyes glow end (stand-in)\n")
        dgLog("DG: new rule \(matchRuleName(G.rule[0])) \(matchRuleName(G.rule[1]))\n")
        rules_trace("new_rule")
        setHud(true)
        coinSlide(true)
        after(dgFast ? 0.05 : 0.3) { [weak self] in
            guard let self = self, !self.cancelled, self.phase == .famRule else { return }
            self.startBottles()
        }
    }

    private func famRuleHelpPressed() {
        guard famRuleOpen, let h = hud, famHelpScope == nil else { return }
        dgLog("Match: SE OpenInfoPanel FamTrickHelp rule=\(G.sugg[0])\n")
        let s = h.addComponent("WB_MainGame_FamTrickHelpDialog")
        famHelpScope = s
        if let s = s {
            if let f = h.find(s, "SuggestFamRule"), let p = h.find(f, "Dialogue") {
                applyFamRulePanel(p, rule0: G.sugg[0], rule1: 0, hideHelp: true)
            }
            if let ok = h.button(in: s, named: "OkButton") {
                ok.onPress = { [weak self] in self?.famRuleHelpClose() }
            }
        }
    }

    private func famRuleHelpClose() {
        guard let h = hud, let s = famHelpScope else { return }
        h.removeScope(s)
        famHelpScope = nil
        dgLog("Match: FamTrickHelp closed\n")
    }

    // MARK: 1.0.1 LoadingPause (View Hand during bottles / Femme's Deception proposals)

    private func loadingPausePresent(extraHidden: [WBNodeView?], done: @escaping () -> Void) {
        guard !cancelled, !loadingPauseOpen, let h = hud, let hc = handCtl, !hc.isOpen else { return }
        loadingPauseOpen = true
        loadingPauseRestore = done
        for v in extraHidden { if let v = v { h.setVis(v, 1) } }
        if let bon = bonusPanel { h.setVis(bon, 1) }
        setHud(false)
        hc.readOnly = true
        hc.onPick = nil
        hc.present(cards: MatchCardVM.hand(all: true), autoFocus: true, hideRight: true)
        if let s = hc.scope {
            h.setVis(s, "StatusCheckButton", 1)
            h.setVis(s, "GameMenuOpenButton", 1)
        }
        hc.onPickGlass = { [weak self] in self?.loadingPauseClose() }
        hc.onBack = { [weak self] in self?.loadingPauseClose() }
        guard let b = h.addComponent("WB_MainGame_StatusCheck") else {
            dgLog("Match: LoadingPause WB_MainGame_StatusCheck missing\n")
            return
        }
        loadingPauseBackScope = b
        h.setText(b, "BackGuideGlyph", "")
        if let bb = h.find(b, "BackButton") {
            h.applyTransform(bb, translation: CGPoint(x: -22, y: -94))
        }
        h.button(in: b, named: "BackButton")?.onPress = { [weak self] in self?.loadingPauseClose() }
        dgLog("Match: LoadingPause open cards=\(G.hand_n) vm=\(hc.cards.count) readOnly=\(hc.readOnly) phase=\(phase.rawValue)\n")
    }

    private func loadingPauseClose() {
        guard loadingPauseOpen, let h = hud else { return }
        loadingPauseOpen = false
        handCtl?.close()
        handCtl?.onPick = { [weak self] i in self?.cardPicked(i) }
        handCtl?.onPickGlass = { [weak self] in self?.cardsCancelled() }
        handCtl?.onBack = { [weak self] in self?.gameMenuOpen() }
        if let b = loadingPauseBackScope { h.removeScope(b); loadingPauseBackScope = nil }
        let cb = loadingPauseRestore
        loadingPauseRestore = nil
        cb?()
        dgLog("Match: LoadingPause closed phase=\(phase.rawValue)\n")
    }

    private func famRuleHandCheck() {
        guard famRuleOpen, phase == .famRule, hud != nil else { return }
        loadingPausePresent(extraHidden: [famSuggestionScope, famChoiceCtl?.scope]) { [weak self] in
            guard let self = self, let h = self.hud else { return }
            self.setHud(true)
            self.coinSlide(true)
            if let s = self.famSuggestionScope { h.setVis(s, 0) }
            if let c = self.famChoiceCtl {
                if let cs = c.scope { h.setVis(cs, 0) }
                c.setEnabled(true)
                c.showHandCheck(G.hand_n > 0)
                if let b = c.handCheckButton() { b.onPress = { [weak self] in self?.famRuleHandCheck() } }
            }
            dgLog("Match: FamRule View Hand back -> suggestion shown=\(self.famSuggestionScope != nil) choice=\(self.famChoiceCtl != nil)\n")
        }
    }

    private func scheduleFamDebug() {
        let env = ProcessInfo.processInfo.environment
        guard let raw = env["DG_FAM"], !raw.isEmpty else { return }
        let acts = raw.split(separator: ",").map(String.init)
        let gap = Double(env["DG_FAM_GAP"] ?? "") ?? 1.6
        let first = Double(env["DG_FAM_DELAY"] ?? "") ?? 1.0
        func run(_ k: Int) {
            guard k < acts.count else { return }
            switch acts[k] {
            case "viewhand": self.famRuleHandCheck()
            case "back": self.loadingPauseClose()
            case "change": self.famChoiceCtl?.simulatePress(false)
            case "accept": self.famChoiceCtl?.simulatePress(true)
            case "help": self.famRuleHelpPressed()
            default: break
            }
            self.after(gap) { [weak self] in
                guard let self = self, !self.cancelled, self.phase == .famRule else { return }
                run(k + 1)
            }
        }
        after(first) { [weak self] in
            guard let self = self, !self.cancelled, self.famRuleOpen, self.phase == .famRule else { return }
            run(0)
        }
    }

    // MARK: PickGlass (UDGDirector::PickGlass; DG_Pick widget missing -> world glass hit test + guide label)

    private func pickGlass(guide: String, cancel: Bool, ok: [Int], completion: @escaping (Int) -> Void) {
        let allowed = ok.filter { $0 >= 0 && $0 < 3 && !G.glass[$0].removed && G.glass[$0].taken == WHO_NONE }
        dgLog("Match: pickGlass allowed=\(allowed)\n")
        if allowed.isEmpty { completion(-1); return }
        guard let w = world, let barv = bar, let h = hud else { completion(-1); return }
        pickFinished = false
        pickHover = -1
        pickOk = allowed
        pickCompletion = completion
        pickPrevRig = (barv.rigBaseUE, barv.rigPitchUE)
        // guide label (Hud0->Show(SelectGlassGuide, true, HitTestInvisible) + text + In)
        h.show("SelectGlassGuide", true, 3)
        if let g = h.find("SelectGlassGuide") {
            h.setText(g, "TextBlock_Guide", uiT(guide))
            h.play("In", scope: g)
        }
        dgLog("Match: guide=\(uiT(guide))\n")
        if cancel, let node = WBStore.shared.component("WB_Common_TrickCancelButton") {
            let t = WBTreeView(component: node)
            t.frame = CGRect(x: 1510, y: 850, width: 220, height: 60)
            t.button(named: "SkipButton")?.onPress = { [weak self] in self?.pickGlassFinish(-1) }
            addSubview(t)
            pickCancelBtn = t
        }
        // UDGDirector::PickGlass: View(bCancel ? EView::Normal : EView::Near, .4f)
        if cancel { viewNormal() } else { viewNearPick() }
        for i in 0..<3 { w.glassLook(i) }
        w.setNeedsDisplay()
        let ov = TouchCatcher(frame: bounds)
        ov.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        ov.onTap = { [weak self] p in self?.pickGlassTap(p) }
        ov.onMove = { [weak self] p in self?.pickGlassHover(p) }
        addSubview(ov)
        pickOverlay = ov
        if let p = ProcessInfo.processInfo.environment["DG_PICK"], let v = Int(p) {
            let idx = allowed.contains(v) ? v : (allowed.first ?? -1)
            let pd = Double(ProcessInfo.processInfo.environment["DG_PICK_DELAY"] ?? "") ?? 0.7
            let fire: () -> Void = { [weak self] in self?.pickGlassFinish(idx) }
            if pd > 0 { after(pd, fire) }
        }
    }

    private func pickGlassHover(_ pt: CGPoint) {
        guard !pickFinished, let w = world, let b = bar else { return }
        let hit = w.glassAtPoint(pt, bar: b, size: bounds.size, ok: pickOk)
        guard hit != pickHover else { return }
        pickHover = hit
        for i in 0..<3 { w.glassLook(i, hot: i == hit) }
        w.setNeedsDisplay()
    }

    private func pickGlassTap(_ pt: CGPoint) {
        guard !pickFinished, let w = world, let b = bar else { return }
        let hit = w.glassAtPoint(pt, bar: b, size: bounds.size, ok: pickOk)
        pickGlassFinish(hit)   // tap outside any allowed glass = Back (bCancel)
    }

    private func pickGlassFinish(_ at: Int) {
        guard !pickFinished else { return }
        pickFinished = true
        pickOverlay?.removeFromSuperview(); pickOverlay = nil
        pickCancelBtn?.removeFromSuperview(); pickCancelBtn = nil
        pickHover = -1
        if let h = hud {
            if let g = h.find("SelectGlassGuide") {
                h.play("Out", scope: g) { [weak h] in h?.show("SelectGlassGuide", false) }
            } else { h.show("SelectGlassGuide", false) }
        }
        if let prev = pickPrevRig, let b = bar {
            b.setRig(baseUE: prev.0, yaw: -90, pitch: prev.1, fov: 70)
        }
        pickPrevRig = nil
        if let w = world {
            for i in 0..<3 { w.glassLook(i) }
            w.setNeedsDisplay()
        }
        if at >= 0 { dgLog("Match: SE SelectGlass glass=\(at)\n") } else { dgLog("Match: SE CancelSelected\n") }
        let cb = pickCompletion
        pickCompletion = nil
        pickOk = []
        cb?(at)
    }
}
