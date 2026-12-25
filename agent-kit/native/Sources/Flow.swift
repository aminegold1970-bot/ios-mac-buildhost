import UIKit

// MARK: - Text helpers

func sysT(_ k: String) -> String { TextDB.shared.text(table: "System", key: k) ?? "" }
func uiT(_ k: String) -> String { TextDB.shared.text(table: "UI", key: k) ?? "" }
func evT(_ k: String) -> String { TextDB.shared.text(table: "Event", key: k) ?? "" }
func helpT(_ k: String) -> String { TextDB.shared.text(table: "Help", key: k) ?? "" }
func storySplit(_ s: String) -> [String] {
    s.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n").filter { !$0.isEmpty }
}
var dgFast: Bool { ProcessInfo.processInfo.environment["DG_INSTANT"] != nil }
/// Debug hooks mirroring the original test flags (-DGResult=, -DGLevel=, ...): read once at launch.
var dgForcedResult: Int = Int(ProcessInfo.processInfo.environment["DG_RESULT"] ?? "0") ?? 0
var dgDebugSeedsPending = true

// MARK: - DialogueRunner

final class DialogueRunner {
    let text: StoryText
    let lines: [[String]]
    let cps: CGFloat
    let autoDelay: Double
    var autoAdvance: Bool
    var idx = -1
    var cancelled = false
    var finished = false
    var paused = false
    var onFinish: (() -> Void)?
    var onLineShown: ((Int) -> Void)?

    init(text: StoryText, lines: [[String]], cps: CGFloat = 24, autoDelay: Double = 2.2, autoAdvance: Bool = true, onLineShown: ((Int) -> Void)? = nil) {
        self.text = text
        self.lines = lines
        self.cps = cps
        self.autoDelay = autoDelay
        self.autoAdvance = autoAdvance
        self.onLineShown = onLineShown
    }

    func start() { next() }

    func next() {
        guard !cancelled, !finished else { return }
        idx += 1
        if idx >= lines.count { finish(); return }
        if idx > 0 { onLineShown?(idx) }
        text.storyLines = lines[idx]
        text.instant = dgFast
        text.startTyping(cps: cps) { [weak self] in
            guard let self = self, !self.cancelled else { return }
            if self.autoAdvance { self.schedule() }
        }
    }

    private func schedule() {
        let my = idx
        DispatchQueue.main.asyncAfter(deadline: .now() + autoDelay) { [weak self] in
            guard let self = self, !self.cancelled, !self.finished, !self.paused, self.idx == my, self.text.isDone else { return }
            self.next()
        }
    }

    func tap() {
        guard !cancelled, !finished, !paused else { return }
        if text.isDone {
            next()
        } else {
            text.finishTyping()
            if autoAdvance { schedule() }
        }
    }

    /// Pauses auto-advance and tap handling (used while a confirmation dialog is open).
    func pause() {
        paused = true
    }

    /// Resumes after pause(); if the current line already finished typing, re-schedules advance.
    func resume() {
        guard paused else { return }
        paused = false
        if autoAdvance && !cancelled && !finished && text.isDone { schedule() }
    }

    /// jumps to the n-th line (0-based) instantly
    func jump(to n: Int) {
        guard !cancelled, !finished, n >= 0, n < lines.count else { return }
        idx = n
        if idx > 0 { onLineShown?(idx) }
        text.storyLines = lines[idx]
        text.instant = true
        text.startTyping(cps: cps) { [weak self] in
            guard let self = self, !self.cancelled, self.autoAdvance else { return }
            self.schedule()
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        text.stop()
        let cb = onFinish
        onFinish = nil
        cb?()
    }

    func cancel() {
        cancelled = true
        finished = true
        text.stop()
    }
}

// MARK: - StageVC

final class StageVC: UIViewController {
    static weak var current: StageVC?
    let stage = UIView()
    private var remoteTouches: [Int: UIView] = [:]
    private var current: AnyObject?
    private var battle: BattleView?
    var difficultyChosen = 0
    var level = 1
    var runner: DialogueRunner?
    /// Strong owner for the current comic host. Without this, `host` (only captured weakly in
    /// onFinish/onTap callbacks) deallocates as soon as presentComic returns, so the end of the
    /// last dialogue line silently fails `guard let host = host` and the comic screen never advances.
    var comicHost: ComicHost?
    var walkVC: BarWalkController?
    var walkGuide: WBTreeView?
    var barView: BarStageView?
    var selectGuide: WBTreeView?
    var handTree: WBTreeView?
    var settings: SettingsController?
    private var selectPicked = false
    var screenToken = 0
    var debugScreen: String? = nil
    /// The current run_t has been set up by UDGUI::NewGame / UDGDirector::LoadRun since the title screen.
    private var runPrepared = false

    override func viewDidLoad() {
        super.viewDidLoad()
        StageVC.current = self
        view.backgroundColor = .black
        stage.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        stage.backgroundColor = .black
        stage.clipsToBounds = true
        view.addSubview(stage)
        TextDB.shared.setLanguage(Settings.shared.effectiveLanguage)
        progress_load()
        showTitle()
        if ProcessInfo.processInfo.environment["DG_V12SELFTEST"] != nil { v12_rules_selftest() }
        if ProcessInfo.processInfo.environment["DG_V12SETTEST"] != nil { v12_settings_selftest() }
        if let scr = ProcessInfo.processInfo.environment["DG_SCREEN"] {
            debugScreen = scr
            if let d = ProcessInfo.processInfo.environment["DG_DIFFICULTY"], let v = Int(d) { difficultyChosen = v }
            if let l = ProcessInfo.processInfo.environment["DG_LEVEL"], let v = Int(l) { level = v }
            let step = Int(ProcessInfo.processInfo.environment["DG_STEP"] ?? "0") ?? 0
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                switch scr {
                case "difficulty": self.showDifficulty()
                case "door": self.showDoorCard()
                case "comic0": self.showComicOpen()
                case "comic1": self.showComicKeys()
                case "corridor": self.showCorridorMovie()
                case "walk": self.showWalkOpening(step: step)
                case "bar": self.showBarScene(step: step)
                case "glass": self.showGlassCheersScene()
                case "comic080": self.showComicHome()
                case "comic095": self.showLaughScene(step: step)
                case "comic100": self.showComicTempt(showChoice: step == 1)
                case "choice": self.showComicTempt(showChoice: true)
                case "fullcg": self.showFullCG(refuse: step != 1, step: step)
                case "match": self.startMatch(tutorial: false)
                case "tutorial": self.startMatch(tutorial: true)
                case "intro": self.startIntro()
                case "settings":
                    self.openSettings()
                    self.settingsDebugStep(step)
                default: break
                }
            }
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        guard b.width > 0, b.height > 0 else { return }
        let s = min(b.width / 1920, b.height / 1080)
        stage.transform = .identity
        stage.bounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        stage.center = CGPoint(x: b.midX, y: b.midY)
        stage.transform = CGAffineTransform(scaleX: s, y: s)
    }
    override var prefersStatusBarHidden: Bool { true }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .landscape }
    override var shouldAutorotate: Bool { true }

    // MARK: live viewer bridge (remote touch + frame snapshot)

    /// Deliver a pointer event from the live viewer. Coordinates are normalized to the 1920x1080 stage.
    func dgRemoteTouch(phase: String, id: Int, nx: Double, ny: Double) {
        let cx = CGFloat(min(1.0, max(0.0, nx))) * 1920.0
        let cy = CGFloat(min(1.0, max(0.0, ny))) * 1080.0
        let sp = CGPoint(x: cx, y: cy)
        switch phase {
        case "began":
            if remoteTouches[id] != nil { return }
            guard let hit = stage.hitTest(sp, with: nil) else { return }
            var v: UIView? = hit
            while let cur = v {
                if let t = cur as? DGRemoteTouchable {
                    remoteTouches[id] = cur
                    t.dgRemoteTouchBegan(id: id, point: cur.convert(sp, from: stage))
                    return
                }
                v = cur.superview
            }
        case "moved":
            guard let target = remoteTouches[id], let t = target as? DGRemoteTouchable else { return }
            t.dgRemoteTouchMoved(id: id, point: target.convert(sp, from: stage))
        case "ended", "cancelled":
            guard let target = remoteTouches[id], let t = target as? DGRemoteTouchable else { return }
            remoteTouches.removeValue(forKey: id)
            t.dgRemoteTouchEnded(id: id, point: target.convert(sp, from: stage), cancelled: phase == "cancelled")
        default:
            break
        }
    }

    /// JPEG snapshot of the 1920x1080 stage (used by the in-app control server for live frames).
    func snapshotJPEG(maxWidth: CGFloat = 1280, quality: CGFloat = 0.62) -> Data? {
        let b = stage.bounds
        guard b.width > 1, b.height > 1 else { return nil }
        let w = maxWidth
        let h = (maxWidth * b.height / b.width).rounded()
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt)
        let img = renderer.image { ctx in
            UIColor.black.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.cgContext.saveGState()
            ctx.cgContext.scaleBy(x: w / b.width, y: h / b.height)
            stage.drawHierarchy(in: b, afterScreenUpdates: false)
            ctx.cgContext.restoreGState()
        }
        return img.jpegData(compressionQuality: quality)
    }

    func clearStage() {
        remoteTouches.removeAll()
        runner?.cancel()
        runner = nil
        comicHost = nil
        walkVC = nil
        walkGuide = nil
        barView = nil
        selectGuide = nil
        handTree = nil
        settings = nil
        selectPicked = false
        current = nil
        battle = nil
        screenToken += 1
        stage.subviews.forEach { $0.removeFromSuperview() }
    }

    func after(_ delay: Double, _ fn: @escaping () -> Void) {
        let tok = screenToken
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, self.screenToken == tok else { return }
            fn()
        }
    }

    /// animated transition preserving screenToken guard
    func animate(_ duration: Double, _ animations: @escaping () -> Void, then: @escaping () -> Void) {
        let tok = screenToken
        UIView.animate(withDuration: duration, animations: animations) { _ in
            guard self.screenToken == tok else { return }
            then()
        }
    }

    @discardableResult
    func addBG(_ asset: String, dim: CGFloat = 0, fill: Bool = true) -> UIImageView {
        let iv = UIImageView(image: Res.shared.image(asset: asset))
        iv.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        iv.contentMode = fill ? .scaleAspectFill : .scaleAspectFit
        iv.backgroundColor = .black
        iv.clipsToBounds = true
        stage.addSubview(iv)
        if dim > 0 {
            let d = UIView(frame: iv.frame)
            d.backgroundColor = UIColor(white: 0, alpha: dim)
            d.isUserInteractionEnabled = false
            stage.addSubview(d)
        }
        return iv
    }

    func toast(_ msg: String) {
        let l = UILabel(frame: CGRect(x: 560, y: 960, width: 800, height: 64))
        l.text = msg
        l.textAlignment = .center
        l.font = FontBook.shared.font(path: "Font_Main", size: 30)
        l.textColor = .white
        l.backgroundColor = UIColor(white: 0, alpha: 0.7)
        l.layer.cornerRadius = 12
        l.clipsToBounds = true
        l.tag = 9991
        stage.viewWithTag(9991)?.removeFromSuperview()
        stage.addSubview(l)
        l.alpha = 1
        UIView.animate(withDuration: 0.4, delay: 1.4, options: []) { l.alpha = 0 } completion: { _ in l.removeFromSuperview() }
    }

    // MARK: Title

    /// Original title background: WB_Title's `Movie` brush plays Event/T_PRERENDER_TITLE (1920x1080, 30 fps, looped).
    @discardableResult
    func addTitleBG() -> UIView? {
        if let mv = MovieView(movie: "Event/T_PRERENDER_TITLE", loop: true) {
            mv.frame = stage.bounds
            mv.setAspectFill(true)
            stage.addSubview(mv)
            mv.play()
            return mv
        }
        if let mv = FrameMovieView(prefix: "frames_title_", fps: 5, loop: true) {
            mv.frame = stage.bounds
            stage.addSubview(mv)
            return mv
        }
        if let still = Res.shared.frames(prefix: "frames_title_").first {
            let iv = UIImageView(image: still)
            iv.frame = stage.bounds; iv.contentMode = .scaleAspectFill; iv.clipsToBounds = true
            stage.addSubview(iv)
            return iv
        }
        return nil
    }

    func showTitle() {
        clearStage()
        runPrepared = false
        stage.backgroundColor = .black
        addTitleBG()
        guard let def = WBStore.shared.screen("WB_Title") else { return }
        let tree = WBTreeView(screen: def)
        tree.frame = stage.bounds
        stage.addSubview(tree)
        current = tree
        tree.show("Overlay_Challenge", false)
        tree.show("Button_Challenge", false)
        // video title card reads "Ver.1.0.0" (pack text table SYS_VERSION_000 is "Ver.1.0.2")
        tree.setText("Version", "Ver.1.0.0")
        tree.setText("©Alliance Arts Inc.", sysT("SYS_COPYRIGHT"))
        if let cv = tree.find("©Alliance Arts Inc.") {
            var f = asDict(cv.node.props["Font"]) ?? [:]
            f["Size"] = 24.0
            cv.node.props["Font"] = f
            if var sl = cv.node.slot, var ld = asDict(sl["LayoutData"]) {
                var off = asDict(ld["Offsets"]) ?? [:]
                off["Top"] = -178.0
                ld["Offsets"] = off; sl["LayoutData"] = ld; cv.node.slot = sl
            }
            cv.setNeedsDisplay()
        }
        // UDGTitle::Ready: Button_Continue is enabled iff HasSave (Progress->bStarted).
        let hasSave = progress_has_save()
        tree.setEnabled("Button_Continue", hasSave)
        if !hasSave, let nav = tree.button(named: "Button_Continue") {
            var st = asDict(nav.node.props["WidgetStyle"]) ?? [:]
            if var d = asDict(st["Disabled"]) {
                d["TintColor"] = ["SpecifiedColor": [0.35, 0.35, 0.37, 0.8]]
                st["Disabled"] = d
                nav.node.props["WidgetStyle"] = st
                nav.setNeedsDisplay()
            }
        }
        // With a save the initial focus is Continue (UDGTitle::FirstFocus); otherwise it stays on Quit Game like the reference title screen (pink hovered brush).
        if hasSave, let cont = tree.button(named: "Button_Continue") { tree.focus(cont, quiet: true) }
        else if let exitBtn = tree.button(named: "Button_Exit") { tree.focus(exitBtn, quiet: true) }
        tree.onClick("Button_NewGame") { [weak self] in
            guard let self = self else { return }
            self.difficultyChosen = 0
            self.showDifficulty()
        }
        tree.onClick("Button_Continue") { [weak self] in
            self?.continueRun()
        }
        tree.onClick("Button_Setting") { [weak self] in self?.openSettings() }
        tree.onClick("Button_Exit") { [weak self] in self?.toast(uiT("SYS_05BTN_TTL_030")) }
        tree.onClick("Button_Credits") { [weak self] in self?.toast(uiT("SYS_05BTN_TTL_061")) }
        tree.onClick("Button_Discord") { [weak self] in self?.toast(uiT("SYS_05BTN_TTL_040")) }
        tree.onClick("Button_Twitter") { [weak self] in self?.toast(uiT("SYS_05BTN_TTL_050")) }
        tree.onClick("Button_Issue") { [weak self] in self?.toast(uiT("SYS_05BTN_TTL_060")) }
        tree.onClick("Button_StreamGuide") { [weak self] in self?.toast(uiT("SYS_05BTN_TTL_063")) }
        tree.onClick("Button_DeleteSaveGame") { [weak self] in self?.toast(uiT("SYS_05BTN_TTL_071")) }
    }

    // MARK: Difficulty

    func showDifficulty() {
        clearStage()
        stage.backgroundColor = .black
        addTitleBG()
        let dim = UIView(frame: stage.bounds); dim.backgroundColor = UIColor(white: 0, alpha: 0.45); dim.isUserInteractionEnabled = false
        stage.addSubview(dim)
        guard let def = WBStore.shared.screen("WB_DifficultySelect") else { startIntro(); return }
        let tree = WBTreeView(screen: def)
        tree.frame = stage.bounds
        stage.addSubview(tree)
        current = tree
        let lv = GameData.shared.level(1)
        let hard = GameData.shared.level(1)
        tree.setText("Text_AlcoholMax", "\(lv.alcoholMax)")
        tree.setText("Text_LP", "\(lv.lp)")
        tree.setText("Text_InitialHandCount", "\(lv.handLimit)")
        tree.setText("Text_HandLimit", "\(hard.handLimit)")
        tree.setText("Text_CurrentLevel", "10")
        tree.setText("Text_MaxLevel", "\(GameData.shared.levels.count)")
        difficultyChosen = 0
        setCardCheck(tree, card: "Card_Normal", visible: true)
        setCardCheck(tree, card: "Card_Hard", visible: false)
        tree.onClick("Card_Normal") { [weak self, weak tree] in
            self?.difficultyChosen = 0
            self?.setCardCheck(tree, card: "Card_Normal", visible: true)
            self?.setCardCheck(tree, card: "Card_Hard", visible: false)
        }
        tree.onClick("Card_Hard") { [weak self, weak tree] in
            self?.difficultyChosen = 1
            self?.setCardCheck(tree, card: "Card_Normal", visible: false)
            self?.setCardCheck(tree, card: "Card_Hard", visible: true)
        }
        if ProcessInfo.processInfo.environment["DG_DEBUG"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                for nm in ["WB_GameOver_Gauge", "SizeBox_0", "Overlay_Gauge", "ProgressBar", "HorizontalBox_0", "Text_CurrentXP", "Text_NextXP", "HorizontalBox_50", "Text_CurrentLevel", "Text_MaxLevel", "Overlay_Icon", "HelpButton", "Card_Normal", "Card_Hard"] {
                    if let v = tree.find(nm) {
                        let f = v.layoutFrame
                        NSLog("DGDEBUG %@ frame=%@ bounds=%@ hidden=%d vis=%d alpha=%.2f", nm, NSCoder.string(for: f), NSCoder.string(for: v.bounds), v.isHidden ? 1 : 0, v.visibility, v.alpha)
                    } else { NSLog("DGDEBUG %@ MISSING", nm) }
                }
            }
        }
        tree.show("BackGuideGlyph", false)
        // UDGTitle Difficulty->Picked(N): U->NewGame(N) then StartGame(true).
        // NewGame is called when the difficulty is confirmed; the door/intro scenes lead into the first match.
        tree.onClick("YesButton") { [weak self] in
            guard let self = self else { return }
            native_new_game(self.difficultyChosen)
            self.runPrepared = true
            self.level = max(1, G.level)
            dgLog("Flow: NewGame diff=\(self.difficultyChosen) level=\(G.level) p_level=\(G.p_level) lives=\(G.lives) coins=\(G.coins) xp=\(G.xp)\n")
            self.startIntro()
        }
        tree.onClick("NoButton") { [weak self] in self?.showTitle() }
    }

    /// UDGTitle Button_Continue -> StartGame(false) -> UDGUI::Play(false): LoadRun(false); on failure NewGame(Difficulty).
    /// The original door opening + resume point uses the search 3D scene for saves made there; the native run resumes in the match (disclosed stand-in).
    func continueRun() {
        let ok = load_run(false)
        if !ok {
            native_new_game(dgProgress.difficulty)
            dgLog("Flow: Continue fallback NewGame diff=\(dgProgress.difficulty)\n")
        } else {
            dgLog("Flow: Continue loaded run level=\(G.level) round=\(G.round) p_level=\(G.p_level) xp=\(G.xp) lives=\(G.lives) coins=\(G.coins) where=\(G.where_)\n")
        }
        runPrepared = true
        level = max(1, G.level)
        startMatch(tutorial: false)
    }

    func setCardCheck(_ tree: WBTreeView?, card: String, visible: Bool) {
        guard let tree = tree, let cv = tree.find(card) else { return }
        func rec(_ v: WBNodeView) -> WBNodeView? {
            if v.node.name == "Image_Check" { return v }
            for c in v.children { if let r = rec(c) { return r } }
            return nil
        }
        if let ic = rec(cv) {
            ic.visOverride = visible ? 3 : 1
            ic.animVis = nil
            ic.setNeedsDisplay()
        }
        tree.relayout()
    }

    // MARK: Intro - door card

    func startIntro() {
        showDoorCard()
    }

    func showDoorCard() {
        clearStage()
        stage.backgroundColor = .black
        // Original title StartGame: plays Event/T_PRERENDER_DOOR_OPEN (1920x1080, 30 fps, 3.0 s) while the quote line speaks.
        var doorMovie: MovieView? = nil
        if let mv = MovieView(movie: "Event/T_PRERENDER_DOOR_OPEN", loop: false) {
            mv.frame = stage.bounds
            mv.setAspectFill(true)
            mv.backgroundColor = .black
            stage.addSubview(mv)
            mv.play()
            doorMovie = mv
        } else if let bg = FrameMovieView(prefix: "frames_door_", fps: 2.2, loop: false) {
            bg.frame = stage.bounds
            bg.backgroundColor = .black
            bg.aspectFill = true
            stage.addSubview(bg)
        } else if let still = Res.shared.frames(prefix: "frames_door_").first {
            let iv = UIImageView(image: still); iv.frame = stage.bounds; iv.contentMode = .scaleAspectFill; iv.clipsToBounds = true
            stage.addSubview(iv)
        }
        let text = StoryText(frame: CGRect(x: 230, y: 140, width: 1460, height: 130))
        text.lines = [sysT("SYS_NEWGAME_000")]
        text.fontSize = 32
        text.italic = true
        text.instant = dgFast
        stage.addSubview(text)
        let catcher = TouchCatcher(frame: stage.bounds)
        stage.addSubview(catcher)
        var left = false
        let leave: () -> Void = { [weak self] in
            guard let self = self, !left else { return }
            left = true
            self.runner?.cancel()
            let black = UIView(frame: self.stage.bounds)
            black.backgroundColor = .black
            black.alpha = 0
            self.stage.addSubview(black)
            self.animate(0.75, { black.alpha = 1 }, then: { [weak self] in self?.showComicOpen() })
        }
        doorMovie?.onEnded = { leave() }
        // Original schedules the next scene 3.05 s after the door starts, independent of dialogue speed.
        after(3.05) { leave() }
        let dr = DialogueRunner(text: text, lines: [[sysT("SYS_NEWGAME_000")]], cps: 18, autoDelay: 2.4, autoAdvance: true)
        dr.onFinish = { leave() }
        runner = dr
        catcher.onTap = { [weak self] _ in
            guard let self = self else { return }
            if let r = self.runner, !r.finished { r.tap() } else { leave() }
        }
        dr.start()
    }

    // MARK: Comic helpers

    struct ComicPic {
        let asset: String
        let scale: CGFloat
        let dy: CGFloat
        var rect: CGRect {
            let w = 1920 * scale, h = 1080 * scale
            return CGRect(x: 960 - w / 2, y: 540 + dy - h / 2, width: w, height: h)
        }
        static let standard = ComicPic(asset: "", scale: 0.86, dy: 0)
        static let full095 = ComicPic(asset: "t_event_000_095", scale: 1.0, dy: 52)
    }

    func makeComicTree() -> WBTreeView? {
        guard let def = WBStore.shared.screen("WB_ComicEvent") else { return nil }
        let tree = WBTreeView(screen: def)
        tree.frame = stage.bounds
        for n in ["BK", "Image", "ImageFull", "KeyLayer", "OverlayImage", "DialogueShadow", "WB_MainGame_DialogueText", "SkipConfirmDim"] {
            tree.show(n, false)
        }
        return tree
    }

    func skipHitRect(_ tree: WBTreeView) -> CGRect {
        if let sv = tree.find("SkipButton") {
            let r = sv.convert(sv.bounds, to: stage)
            if r.width > 20, r.height > 10 { return r.insetBy(dx: -24, dy: -24) }
        }
        return CGRect(x: 1480, y: 810, width: 380, height: 150)
    }

    func confirmSkip() {
        guard let node = WBStore.shared.component("WB_Setting_Confirm") else { startMatch(); return }
        runner?.pause()
        let dlg = WBTreeView(component: node)
        dlg.frame = stage.bounds
        stage.addSubview(dlg)
        let msg = TextDB.shared.text(table: "UI", key: "SYS_CONTINUE_EVE_SKIP_NORMAL") ?? uiT("SYS_CONTINUE_EVE_SKIP")
        dlg.setText("MessageText", msg)
        dlg.onClick("YesButton") { [weak self, weak dlg] in
            dlg?.removeFromSuperview()
            self?.runner?.cancel()
            self?.startMatch()
        }
        dlg.onClick("NoButton") { [weak self, weak dlg] in
            dlg?.removeFromSuperview()
            self?.runner?.resume()
        }
    }

    final class ComicHost {
        let tree: WBTreeView
        let iv: UIImageView
        let text: StoryText
        let catcher: TouchCatcher
        init(tree: WBTreeView, iv: UIImageView, text: StoryText, catcher: TouchCatcher) {
            self.tree = tree; self.iv = iv; self.text = text; self.catcher = catcher
        }
    }

    func presentComic(image: String?, pic: ComicPic = .standard, fullBleed: Bool = false, textY: CGFloat? = nil, showSkip: Bool = true) -> ComicHost? {
        stage.backgroundColor = .black
        let iv = UIImageView()
        iv.contentMode = .scaleToFill
        iv.clipsToBounds = true
        iv.frame = pic.rect
        if let a = image { iv.image = Res.shared.image(asset: a) }
        iv.alpha = 0
        stage.addSubview(iv)
        guard let tree = makeComicTree() else { return nil }
        stage.addSubview(tree)
        current = tree
        if !showSkip { tree.show("SkipButton", false) }
        let ty: CGFloat = textY ?? 160
        let rect = CGRect(x: 230, y: ty, width: 1460, height: 130)
        let text = StoryText(frame: rect)
        text.fontSize = 32
        text.lineSpacing = 0
        text.instant = dgFast
        stage.addSubview(text)
        let catcher = TouchCatcher(frame: stage.bounds)
        stage.addSubview(catcher)
        let host = ComicHost(tree: tree, iv: iv, text: text, catcher: catcher)
        comicHost = host
        return host
    }

    func wireComic(_ host: ComicHost, runner: DialogueRunner) {
        self.runner = runner
        host.catcher.onTap = { [weak self, weak host] p in
            guard let self = self, let host = host else { return }
            if self.skipHitRect(host.tree).contains(p) {
                self.confirmSkip()
            } else {
                self.runner?.tap()
            }
        }
    }

    func fadeOutComic(_ host: ComicHost, then: @escaping () -> Void) {
        runner?.cancel()
        runner = nil
        animate(0.32, { host.iv.alpha = 0; host.text.alpha = 0 }) { then() }
    }

    // MARK: Intro - comic part 1 (T_EVENT_000_020 -> 040 -> 050 -> corridor)

    func showComicOpen(step: Int? = nil) {
        clearStage()
        guard let host = presentComic(image: "t_event_000_020") else { startMatch(); return }
        animate(0.45, { host.iv.alpha = 1 }, then: {})
        let lines = [storySplit(evT("EVE_000_000")), storySplit(evT("EVE_000_010"))]
        let dr = DialogueRunner(text: host.text, lines: lines, autoDelay: 2.4, autoAdvance: true)
        dr.onFinish = { [weak self, weak host] in
            guard let self = self, let host = host else { return }
            self.fadeOutComic(host) { self.showComicKeys() }
        }
        wireComic(host, runner: dr)
        dr.start()
        if let s = step { dr.jump(to: min(s, lines.count - 1)) }
        // debug hooks (sim/dev only): DG_TESTSKIP opens the Skip confirm dialog, DG_TESTTAP=n replays n catcher taps
        let env = ProcessInfo.processInfo.environment
        if env["DG_TESTSKIP"] != nil { after(0.8) { [weak self] in self?.confirmSkip() } }
        if let n = env["DG_TESTTAP"].flatMap({ Int($0) }) {
            for i in 0..<n { after(1.0 + Double(i) * 0.7) { [weak host] in host?.catcher.onTap?(CGPoint(x: 300, y: 300)) } }
        }
    }

    func showComicKeys(step: Int? = nil) {
        clearStage()
        guard let host = presentComic(image: "t_event_000_040") else { startMatch(); return }
        animate(0.4, { host.iv.alpha = 1 }, then: {})
        let dr = DialogueRunner(text: host.text, lines: [], autoAdvance: false)
        wireComic(host, runner: dr)
        if step == 1 {
            host.iv.image = Res.shared.image(asset: "t_event_000_050")
            host.iv.alpha = 1
            after(1.0) { [weak self, weak host] in
                guard let self = self, let host = host else { return }
                self.fadeOutComic(host) { self.showWalkOpening() }
            }
            return
        }
        // 040 holds 1.8s, then crossfades to 050, holds 2.2s, then the first-person opening walk (CS_EVENT_000_00 after CS_Comic_Exit)
        after(1.8) { [weak self, weak host] in
            guard let self = self, let host = host else { return }
            UIView.transition(with: host.iv, duration: 0.4, options: .transitionCrossDissolve, animations: {
                host.iv.image = Res.shared.image(asset: "t_event_000_050")
            })
            self.after(2.4) { [weak self, weak host] in
                guard let self = self, let host = host else { return }
                self.fadeOutComic(host) { self.showWalkOpening() }
            }
        }
        host.catcher.onTap = { [weak self, weak host] p in
            guard let self = self, let host = host else { return }
            if self.skipHitRect(host.tree).contains(p) { self.confirmSkip() }
            else if host.iv.image === Res.shared.image(asset: "t_event_000_050") {
                // second tap during hold: advance
            }
        }
    }

    // MARK: Intro - first-person opening walk (CS_EVENT_000_00) -> CS_EVENT_000_01 bar scene

    /// CS_EVENT_000_00 lines 28-46: Event000 lights/fog, opening HUD (menu glyph only), Fam at the bar,
    /// "This way." (EVE_000_020), Move guide (WB_InteractInputButton), walker with original ADGWalker motion,
    /// WaitEvent box -> CS_EVENT_000_01 (fade out 0.5 -> MainGame lights + EVE_000_030/040 bar scene).
    func showWalkOpening(step: Int? = nil) {
        clearStage()
        stage.backgroundColor = .black
        let env = ProcessInfo.processInfo.environment
        guard let bar = makeBarView() else { showBarScene(); return }
        bar.eventMode = true // CS_EVENT_000_00: Event000 sublevel lights/fog
        bar.setDof(0) // first-person walk is sharp; DOF(Fstop 0.45) starts only in CS_EVENT_000_01
        if let e = env["DG_BAREXP"], let v = Float(e) { bar.exposureScale = v }

        // BP_BT0000_C_1 (MainGameFam) at (0,-200,0.1); billboard centre at eye height 170.1
        bar.setFamHome(SIMD3<Float>(0, -200, 170.1))
        bar.famVisible = env["DG_NOFAM"] == nil
        if let ws = env["DG_WAVESIZE"], let f = Float(ws) { bar.waveScale = f }
        if let wd = env["DG_WAVEDUR"], let f = Float(wd) { bar.waveDuration = f }
        applyDebugFamAnim(bar, defaultAnim: "DA_FamAnim_Idle_A_00", loop: true)

        // walker: OP_EnterBar spawn (539.6, 17.7, 95) yaw -160, original capsule 34/90, eye +90, speed 280, accel 2048
        let walk = BarWalkController(bar: bar)
        walk.grid = WalkGrid.load()
        // v1.2 settings: DGScript.cpp:552 walking FOV = clamp(SearchFOV,70,110) (default 80);
        // DGSearch.cpp:72 MaxWalkSpeed = 280 * clamp(SearchSpeed,50,130)/100 * W->Speed (default 100).
        let st = Settings.shared
        walk.fovX = env["DG_WALKFOV"].flatMap { Float($0) } ?? st.searchFOV
        walk.speedMul = env["DG_WALKSPEED"].flatMap { Float($0) } ?? st.searchSpeedScale
        dgLog("Walk: settings fov=\(walk.fovX) speedMul=\(walk.speedMul) lookSens=\(st.lookSensitivityFactor) invert=\(st.lookInvertFactor) specialEffect=\(st.specialEffect ? 1 : 0)\n")
        walk.autoMode = Int(env["DG_WALKAUTO"] ?? "0") ?? 0
        if let cs = env["DG_WALKPOS"] {
            let p = cs.split(separator: ",").compactMap { Float($0) }
            if p.count >= 2 {
                walk.setPose(x: p[0], y: p[1], yaw: p.count > 2 ? p[2] : -160, pitch: p.count > 3 ? p[3] : 0)
            }
        }
        if let lk = env["DG_WALKLOOK"] {
            let p = lk.split(separator: ",").compactMap { Float($0) }
            if p.count >= 2 {
                let y0 = walk.yaw, p0 = walk.pitch
                walk.applyLook(dx: p[0], dy: p[1])
                dgLog("Walk: looktest dx=\(p[0]) dy=\(p[1]) yaw \(y0)->\(walk.yaw) pitch \(p0)->\(walk.pitch)\n")
            }
        }
        walk.applyCamera()

        // top-center subtitle "This way." (EVE_000_020, auto dialogue)
        let text = StoryText(frame: CGRect(x: 230, y: 6, width: 1460, height: 110))
        text.fontSize = 32
        text.instant = dgFast
        stage.addSubview(text)

        // Move guide: original WB_InteractInputButton (overlay bottom-center, daialgue_0316 brush), text SYS_05BTN_MOV_000
        var guide: WBTreeView? = nil
        if ProcessInfo.processInfo.environment["DG_NOGUIDE"] == nil, let def = WBStore.shared.screen("WB_InteractInputButton") {
            let g = WBTreeView(screen: def)
            g.frame = stage.bounds
            g.isUserInteractionEnabled = false
            g.setText("TextBlock_55", uiT("SYS_05BTN_MOV_000"))
            g.show("Overlay_31", false)
            stage.addSubview(g)
            guide = g
            walkGuide = g
        }

        // opening HUD: only the ESC/menu glyph (CS: ShowMainGameHud with bOpening hides round/rule counters)
        let hud = MenuGlyphView(frame: CGRect(x: 36, y: 26, width: 150, height: 60))
        hud.isUserInteractionEnabled = false
        stage.addSubview(hud)

        // touch controls overlay (virtual stick left half, drag-look right half)
        stage.addSubview(walk)
        walkVC = walk
        walk.start()

        walk.onMoved = { [weak guide, weak self] in
            guard let guide = guide else { return }
            self?.walkGuide = nil
            guide.play("FadeOut", done: { guide.removeFromSuperview() })
        }
        var left = false
        walk.onReach = { [weak self, weak walk] in
            guard let self = self, !left else { return }
            left = true
            walk?.enabled = false
            self.walkGuide?.removeFromSuperview()
            self.walkGuide = nil
            dgLog("Walk: WaitEvent fired -> CS_EVENT_000_01\n")
            // CS_EVENT_000_01 line 0: FadeOut 0.5, then the MainGame-lit bar scene (EVE_000_030/040)
            let black = UIView(frame: self.stage.bounds)
            black.backgroundColor = .black
            black.alpha = 0
            self.stage.addSubview(black)
            self.animate(0.5, { black.alpha = 1 }, then: { [weak self] in self?.showBarScene() })
        }

        // CS line 34: FadeIn 0.3, Wait 0.5, SpawnActor BP_Event000_FamWave, Dialogue EVE_000_020 (Auto), Wait 1.0, Dialogue "" (Auto),
        // EnablePlayerControl, ShowInputGuide("Move", HideOnMove)
        let blackIn = UIView(frame: stage.bounds)
        blackIn.backgroundColor = .black
        blackIn.isUserInteractionEnabled = false
        stage.addSubview(blackIn)
        blackIn.alpha = 1
        UIView.animate(withDuration: 0.3, animations: { blackIn.alpha = 0 }, completion: { _ in blackIn.removeFromSuperview() })
        dgLog("Walk: start pos=(\(walk.pos.x),\(walk.pos.y)) yaw=\(walk.yaw)\n")
        after(0.8) { [weak self, weak walk, weak bar] in
            guard let self = self, let walk = walk, self.walkVC === walk else { return }
            // CS line 34: after FadeIn 0.3 + Wait 0.5 -> SpawnActor BP_Event000_FamWave (2 s flipbook)
            bar?.spawnWave()
            text.storyLines = storySplit(evT("EVE_000_020"))
            text.startTyping(cps: 14) {
                self.after(1.0) { [weak self, weak walk] in
                    guard let self = self, let walk = walk, self.walkVC === walk else { return }
                    text.stop()
                    text.storyLines = []
                    self.after(1.0) { [weak self, weak walk] in
                        guard let self = self, let walk = walk, self.walkVC === walk else { return }
                        walk.enabled = true
                        if let g = guide {
                            g.show("Overlay_31", true)
                            g.play("FadeIn")
                        }
                        dgLog("Walk: control enabled\n")
                    }
                }
            }
        }
    }

    func showCorridorMovie() {
        clearStage()
        stage.backgroundColor = .black
        var movie: MovieView? = nil
        if let mv = MovieView(movie: "Event/T_PRERENDER_PUKEY_CORRIDO", loop: true) {
            mv.frame = stage.bounds
            mv.setAspectFill(true)
            stage.addSubview(mv)
            mv.play()
            movie = mv
        }
        if movie == nil {
            // fallback until the original movie is extracted
            if let mv = FrameMovieView(prefix: "frames2_T_PRERENDER_CORRIDO_", fps: 5, loop: true) {
                mv.frame = stage.bounds
                mv.dim = 0.12
                stage.addSubview(mv)
            }
        }
        let hud = MenuGlyphView(frame: CGRect(x: 36, y: 26, width: 150, height: 60))
        stage.addSubview(hud)
        // Reference dialogue frames (r_056/r_062): text block sits upper-left of centre, left-aligned
        let text = StoryText(frame: CGRect(x: 605, y: 35, width: 1100, height: 130))
        text.fontSize = 32
        text.leftAlign = true
        text.instant = dgFast
        stage.addSubview(text)
        let catcher = TouchCatcher(frame: stage.bounds)
        stage.addSubview(catcher)
        let dr = DialogueRunner(text: text, lines: [storySplit(evT("EVE_000_020"))], cps: 14, autoDelay: 2.2, autoAdvance: true)
        dr.onFinish = { [weak self] in self?.fadeToBar() }
        runner = dr
        after(0.8) { dr.start() }
        var leaving = false
        let leave: () -> Void = { [weak self] in
            guard let self = self, !leaving else { return }
            leaving = true
            self.fadeToBar()
        }
        catcher.onTap = { [weak self] _ in
            guard let self = self else { return }
            if let r = self.runner, !r.finished { r.tap() } else { leave() }
        }
        after(7.5) { leave() }
    }

    private func fadeToBar() {
        let black = UIView(frame: stage.bounds)
        black.backgroundColor = .black
        black.alpha = 0
        stage.addSubview(black)
        runner?.cancel()
        animate(0.5, { black.alpha = 1 }, then: { [weak self] in self?.showBarScene() })
    }

    // MARK: Intro - real 3D bar scene (original assets: Event lights, fog, post process)

    private func makeBarView() -> BarStageView? {
        guard let bar = BarStageView.make() else { return nil }
        bar.frame = stage.bounds
        bar.eventMode = false // MainGame sublevel (Event000 lights/scene off)
        applyBarDebug(bar)
        stage.addSubview(bar)
        current = bar
        return bar
    }

    private func applyBarDebug(_ bar: BarStageView) {
        let env = ProcessInfo.processInfo.environment
        if let cs = env["DG_CAM"] {
            let p = cs.split(separator: ",").compactMap { Float($0) }
            if p.count >= 3 {
                bar.setRig(baseUE: SIMD3<Float>(p[0], p[1], p[2]), yaw: p.count > 4 ? p[4] : -90, pitch: p.count > 3 ? p[3] : 0, fov: p.count > 5 ? p[5] : 69)
            }
        }
        if let cs = env["DG_FAMHOME"] {
            let p = cs.split(separator: ",").compactMap { Float($0) }
            if p.count >= 3 { bar.setFamHome(SIMD3<Float>(p[0], p[1], p[2])) }
        }
        if let cs = env["DG_BAROFF"] {
            let p = cs.split(separator: ",").compactMap { Float($0) }
            if p.count >= 3 { bar.setCamera(off: SIMD3<Float>(p[0], p[1], p[2]), duration: 0) }
        }
        if let e = env["DG_BAREXP"], let v = Float(e) { bar.exposureScale = v }
        if env["DG_NOFAM"] != nil { bar.famVisible = false }
    }

    private func applyDebugFamAnim(_ bar: BarStageView, defaultAnim: String, loop: Bool) {
        let env = ProcessInfo.processInfo.environment
        if let m = env["DG_FAMANIM"] {
            if let info = FamAnimDB.shared.anim(m) {
                bar.setFamMove(off: info.off, slide: info.slide, near: info.near)
                bar.playFamResolved(m, loop: env["DG_FAMLOOP"] != nil ? env["DG_FAMLOOP"] != "0" : info.loop)
            } else if let hit = FamAnimDB.shared.animByMovieSuffix(m) {
                bar.setFamMove(off: hit.1.off, slide: hit.1.slide, near: hit.1.near)
                bar.playFamResolved(hit.0, loop: hit.1.loop)
            } else {
                bar.playFamResolved(defaultAnim, loop: loop)
            }
        } else {
            bar.playFamResolved(defaultAnim, loop: loop)
        }
    }

    /// PlayFamAnim(What): resolve Bacchus.Anim.Fam.MainGame.* through FamAnim.json's choose table (C++ ChooseFam),
    /// then play the mapped movie and apply its off/slide/near movement.
    private func playFamScript(_ what: String, bar: BarStageView) {
        let env = ProcessInfo.processInfo.environment
        if let m = env["DG_FAMANIM"] {
            // debug override used while tuning framing
            bar.setFamMove(off: nil, slide: nil, near: nil)
            if let info = FamAnimDB.shared.anim(m) {
                bar.setFamMove(off: info.off, slide: info.slide, near: info.near)
                bar.playFamResolved(m, loop: env["DG_FAMLOOP"] != nil ? env["DG_FAMLOOP"] != "0" : info.loop)
                return
            } else if let hit = FamAnimDB.shared.animByMovieSuffix(m) {
                bar.setFamMove(off: hit.1.off, slide: hit.1.slide, near: hit.1.near)
                bar.playFamResolved(hit.0, loop: env["DG_FAMLOOP"] != nil ? env["DG_FAMLOOP"] != "0" : hit.1.loop)
                return
            }
        }
        let pre = "Bacchus.Anim.Fam.MainGame."
        var key = what
        if what.hasPrefix(pre) {
            let m = String(what.dropFirst(pre.count))
            key = FamAnimDB.shared.choose(m, level: level) ?? ""
        }
        guard let info = FamAnimDB.shared.anim(key) else {
            dgLog("Flow: no Fam anim for \(what) -> '\(key)'\n")
            return
        }
        bar.setFamMove(off: info.off, slide: info.slide, near: info.near)
        bar.playFamResolved(key, loop: info.loop)
        dgLog("Flow: PlayFam \(what) -> \(key) movie=\(info.movie ?? "?") loop=\(info.loop)\n")
    }

    func showBarScene(step: Int? = nil) {
        clearStage()
        stage.backgroundColor = .black
        let bar = makeBarView()
        barView = bar
        if let bar = bar {
            // CS_EVENT_000_01: SetCameraOffset(X=100, Y=-55, Z=25) then DOF(Fstop 0.45), FadeIn 0.5
            if ProcessInfo.processInfo.environment["DG_BAROFF"] == nil {
                bar.setCamera(off: SIMD3<Float>(100, -55, 25), duration: 0)
            }
            applyDebugFamAnim(bar, defaultAnim: "DA_FamAnim_STANDBY_A_TYPEA_02", loop: true)
        }
        // Reference dialogue frames (r_056/r_062): text block sits upper-left of centre, left-aligned
        let text = StoryText(frame: CGRect(x: 605, y: 35, width: 1100, height: 130))
        text.fontSize = 32
        text.leftAlign = true
        text.instant = dgFast
        stage.addSubview(text)
        let catcher = TouchCatcher(frame: stage.bounds)
        stage.addSubview(catcher)
        let lines = [storySplit(evT("EVE_000_030")), storySplit(evT("EVE_000_040"))]
        let dr = DialogueRunner(text: text, lines: lines, cps: 22, autoDelay: 2.3, autoAdvance: true)
        dr.onFinish = { [weak self, weak bar] in
            guard let self = self, let bar = bar else { return }
            self.enterSelectStage(bar, catcher: catcher, text: text, step: step)
        }
        runner = dr
        catcher.onTap = { [weak self] _ in self?.runner?.tap() }
        if let s = step {
            if s >= 2 {
                text.storyLines = lines[1]
                text.instant = true
                text.startTyping(cps: 22)
                runner = nil
                if let bar = bar { enterSelectStage(bar, catcher: catcher, text: text, step: s) }
            } else {
                dr.start()
                if s == 1 { dr.jump(to: 1) }
            }
        } else {
            dr.start()
        }
    }

    /// CS_EVENT_000_01 lines 20-27: SetVignette 1.25/.5, ResetCameraOffset, SetCameraOffset(20,0,-20)/.5,
    /// AddGlass(10), PlayFamAnim Cheers.1frame, ShowSelectGlassGuide, WaitSelectGlass(false).
    private func enterSelectStage(_ bar: BarStageView, catcher: TouchCatcher, text: StoryText, step: Int?) {
        runner = nil
        bar.setVignette(1.25, duration: 0.5)
        bar.setCamera(off: .zero, duration: 0)
        bar.setCamera(off: SIMD3<Float>(20, 0, -20), duration: 0.5)
        bar.spawnGlass(at: SIMD3<Float>(0, -142, 120.5))
        playFamScript("Bacchus.Anim.Fam.MainGame.Cheers.1frame", bar: bar)
        // Hud0->Show("SelectGlassGuide", true, HitTestInvisible) + Play("In")
        if let def = WBStore.shared.screen("WB_MainGame_SelectGlassGuide") {
            let g = WBTreeView(screen: def, rootSize: CGSize(width: 670, height: 90))
            g.frame = CGRect(x: 625, y: 910, width: 670, height: 90)
            g.isUserInteractionEnabled = false
            g.setText("TextBlock_Guide", uiT("SYS_BATTLE_GRASSCHOSEN"))
            g.show("Overlay_Root", true)
            stage.addSubview(g)
            g.play("In")
            selectGuide = g
        }
        selectPicked = false
        // WaitSelectGlass(false) -> PickGlass(..., bAuto:false): only the glass sprite is a pick spot
        catcher.onTap = { [weak self] p in
            guard let self = self, !self.selectPicked, let bar = self.barView else { return }
            if let r = bar.glassHitRect(in: self.stage.bounds.size), r.contains(p) {
                self.pickGlass(bar, catcher: catcher, text: text, step: step)
            }
        }
        dgLog("Flow: select stage glass=\(bar.glassActive)\n")
        if let s = step, s >= 3 {
            after(0.6) { [weak self, weak bar] in
                guard let self = self, let bar = bar, !self.selectPicked else { return }
                self.pickGlass(bar, catcher: catcher, text: text, step: s)
            }
        }
    }

    /// PickGlass/guide Out (lines 27-31), then line 32 starts the post-select hand/scene sequence.
    private func pickGlass(_ bar: BarStageView, catcher: TouchCatcher, text: StoryText, step: Int?) {
        guard !selectPicked else { return }
        selectPicked = true
        dgLog("Flow: glass picked (SE SelectGlass)\n")
        selectGuide?.play("Out") // PickGlass: Gd->Play("Out")
        bar.setVignette(0, duration: 0.5) // 29 ResetVignette .5
        after(0.16) { [weak self] in // 28 HideSelectGlassGuide (Out) finishes
            self?.selectGuide?.removeFromSuperview()
            self?.selectGuide = nil
        }
        after(0.3) { [weak self, weak bar] in // 30 Wait .3 -> 31 RemoveAllGlasses -> 32 PlayPlayerAnim
            guard let self = self, let bar = bar else { return }
            bar.removeGlasses()
            self.startPostSelect(bar, catcher: catcher, text: text, step: step)
        }
    }

    private func handOverlay() -> WBTreeView? {
        if let h = handTree { return h }
        guard let node = WBStore.shared.component("WB_PlayerAnimation") else { return nil }
        let h = WBTreeView(component: node)
        h.frame = stage.bounds
        h.isUserInteractionEnabled = false
        stage.addSubview(h)
        handTree = h
        return h
    }

    /// PlayPlayerAnim: strip T2DArray_ prefix, change hand anim, Rate = MaxFrame <= 1 ? 0 : 1 (holds first frame).
    private func playPlayerAnim(_ name: String, maxFrame: Float) {
        guard let h = handOverlay() else { dgLog("Flow: no WB_PlayerAnimation component\n"); return }
        let rate: CGFloat = maxFrame <= 1 ? 0 : 1
        h.handChange("Overlay_26", name, loop: false, rate: rate)
        dgLog("Flow: PlayPlayerAnim \(name) maxFrame=\(maxFrame) rate=\(rate)\n")
    }

    /// CS_EVENT_000_01 lines 32-35: Cheer frame held, camera back to (0,0,0), dialogue EVE_000_050.
    private func startPostSelect(_ bar: BarStageView, catcher: TouchCatcher, text: StoryText, step: Int?) {
        playPlayerAnim("Player_Cheer", maxFrame: 1.0)
        after(0.3) { [weak self, weak bar] in
            guard let self = self, let bar = bar else { return }
            bar.setCamera(off: .zero, duration: 0.2)
            let dr = DialogueRunner(text: text, lines: [storySplit(evT("EVE_000_050"))], cps: 16, autoDelay: 1.6, autoAdvance: true)
            self.runner = dr
            catcher.onTap = { [weak self] _ in self?.runner?.tap() }
            dr.onFinish = { [weak self, weak bar] in
                guard let self = self, let bar = bar else { return }
                self.postSelectCheers(bar, catcher: catcher, text: text, step: step)
            }
            dr.start()
            dgLog("Flow: post-select dialogue EVE_000_050\n")
            if let s = step, s >= 4 {
                // simulator capture timeline: skip the dialogue wait so cheer/drink can be shot deterministically
                self.after(0.45) { [weak self, weak bar] in
                    guard let self = self, let bar = bar else { return }
                    self.runner?.cancel(); self.runner = nil
                    self.postSelectCheers(bar, catcher: catcher, text: text, step: s)
                }
            }
        }
    }

    /// CS_EVENT_000_01 lines 36-52: Achievement, Fam Cheers + Player_Cheer (24f), Fam Drink + Player_Drink (35f),
    /// Drinking SE / drunk effect, then CS_Comic_Enter.
    private func postSelectCheers(_ bar: BarStageView, catcher: TouchCatcher, text: StoryText, step: Int?) {
        dgLog("Flow: Achievement TROPHY_01 (logged)\n")
        playFamScript("Bacchus.Anim.Fam.MainGame.Cheers", bar: bar)
        after(0.1) { [weak self] in self?.playPlayerAnim("Player_Cheer", maxFrame: 24) }
        if let s = step, s == 4 { return } // simulator capture freeze on cheer
        after(1.8) { [weak self, weak bar] in
            guard let self = self, let bar = bar else { return }
            self.playFamScript("DA_FamAnim_Drink_Weak_A_00_NoVoice", bar: bar)
            self.after(0.1) { [weak self] in self?.playPlayerAnim("Player_Drink", maxFrame: 35) }
            self.after(2.2) { [weak self] in
                guard let self = self else { return }
                dgLog("Flow: post-select done -> comic\n")
                if let s = step, s == 5 { return } // simulator capture freeze on drink
                self.enterComicFromBar()
            }
        }
    }

    private func enterComicFromBar() {
        let black = UIView(frame: stage.bounds)
        black.backgroundColor = .black
        black.alpha = 0
        stage.addSubview(black)
        animate(0.3, { black.alpha = 1 }, then: { [weak self] in
            self?.after(0.4) { self?.showComicHome() }
        })
    }

    func showGlassCheersScene() { showBarScene(step: 4) }

    // MARK: Intro - comic part 2 (080 -> 095 movie -> 100 + choice -> 120 -> match)

    func showComicHome(step: Int? = nil) {
        clearStage()
        guard let host = presentComic(image: "t_event_000_080") else { startMatch(); return }
        animate(0.45, { host.iv.alpha = 1 }, then: {})
        let dr = DialogueRunner(text: host.text, lines: [], autoAdvance: false)
        wireComic(host, runner: dr)
        let adv: () -> Void = { [weak self, weak host] in
            guard let self = self, let host = host else { return }
            self.fadeOutComic(host) { self.showLaughScene() }
        }
        host.catcher.onTap = { [weak self, weak host] p in
            guard let self = self, let host = host else { return }
            if self.skipHitRect(host.tree).contains(p) { self.confirmSkip() } else { adv() }
        }
        after(step == nil ? 2.6 : 0.3) { adv() }
    }

    func showLaughScene(step: Int? = nil) {
        clearStage()
        stage.backgroundColor = .black
        guard let host = presentComic(image: nil) else { startMatch(); return }
        // full-screen laugh movie: original clip aspect is 1920x870 (letterboxed inside 1080p)
        let movieRect = CGRect(x: 0, y: 105, width: 1920, height: 870)
        var movie: MovieView? = nil
        if let mv = MovieView(movie: "Event/T_EVENT_010_090", loop: true) {
            mv.frame = movieRect
            mv.backgroundColor = .black
            mv.setAspectFill(false)
            mv.alpha = 0
            stage.insertSubview(mv, belowSubview: host.iv)
            animate(0.45, { mv.alpha = 1 }, then: {})
            mv.play()
            movie = mv
        }
        if movie == nil {
            let mv = FrameMovieView(prefix: "frames2_T_EVENT_010_090_", fps: 7, loop: true)
            if let mv = mv {
                mv.frame = movieRect
                mv.backgroundColor = .black
                mv.aspectFill = false
                mv.alpha = 0
                stage.insertSubview(mv, belowSubview: host.iv)
                animate(0.45, { mv.alpha = 1 }, then: {})
            } else {
                host.iv.frame = ComicPic.full095.rect
                host.iv.image = Res.shared.image(asset: "t_event_000_095")
                host.iv.alpha = 1
            }
        }
        let lines = ["EVE_000_060", "EVE_000_070", "EVE_000_080", "EVE_000_090", "EVE_000_100"].map { storySplit(evT($0)) }
        let dr = DialogueRunner(text: host.text, lines: lines, cps: 24, autoDelay: 2.4, autoAdvance: true)
        dr.onFinish = { [weak self, weak host] in
            guard let self = self, let host = host else { return }
            self.fadeOutComic(host) { self.showComicTempt() }
        }
        wireComic(host, runner: dr)
        dr.start()
        if let s = step {
            if s >= 9 {
                host.text.instant = true
                dr.autoAdvanceOff()
                dr.jump(to: lines.count - 1)
            } else if s > 0 {
                dr.jump(to: min(s, lines.count - 1))
            }
        }
    }

    func showComicTempt(showChoice: Bool = false, step: Int? = nil) {
        clearStage()
        stage.backgroundColor = .black
        guard let host = presentComic(image: "t_event_000_100") else { startMatch(); return }
        animate(0.45, { host.iv.alpha = 1 }, then: {})
        let dr = DialogueRunner(text: host.text, lines: [storySplit(evT("EVE_000_110"))], cps: 24, autoDelay: 0, autoAdvance: false)
        wireComic(host, runner: dr)
        dr.start()
        if showChoice {
            host.text.instant = true
            host.text.startTyping(cps: 24)
        }
        func presentChoice() {
            guard self.runner != nil else { return }
            let hands = makeChoiceHands()
            hands.alpha = 0
            self.stage.addSubview(hands)
            self.animate(0.35, { hands.alpha = 1 }, then: {})
            hands.onLeft = { [weak self, weak hands] in
                hands?.isUserInteractionEnabled = false
                self?.fadeOutComic(host) { self?.showFullCG(refuse: true) }
            }
            hands.onRight = { [weak self, weak hands] in
                hands?.isUserInteractionEnabled = false
                self?.fadeOutComic(host) { self?.showFullCG(refuse: false) }
            }
        }
        // wait until dialogue done then show choice
        if dgFast || showChoice {
            DispatchQueue.main.async { presentChoice() }
        } else {
            let tok = screenToken
            let poll = Timer(timeInterval: 0.15, repeats: true) { [weak self] t in
                guard let self = self, self.screenToken == tok else { t.invalidate(); return }
                if host.text.isDone { t.invalidate(); presentChoice() }
            }
            RunLoop.main.add(poll, forMode: .common)
        }
    }

    func makeChoiceHands() -> HandsOverlay {
        let h = HandsOverlay(frame: stage.bounds)
        h.left = HandSpec(title: evT("EVE_000_CHOISE_010"), pink: true, labelSize: 40, titleDy: -2)
        h.right = HandSpec(title: evT("EVE_000_CHOISE_000"), pink: false, labelSize: 40, titleDy: -2)
        h.leftHandRect = CGRect(x: -30, y: 575, width: 500, height: 751)
        h.rightHandRect = CGRect(x: 1450, y: 610, width: 500, height: 751)
        h.leftObiRect = CGRect(x: -14, y: 776, width: 486, height: 110)
        h.rightObiRect = CGRect(x: 1496, y: 812, width: 438, height: 108)
        return h
    }

    func showFullCG(refuse: Bool = true, step: Int? = nil) {
        clearStage()
        stage.backgroundColor = .black
        // full-bleed image behind ornate frame
        let iv = UIImageView(image: Res.shared.image(asset: "t_event_000_120"))
        iv.frame = stage.bounds
        iv.contentMode = .scaleToFill
        iv.clipsToBounds = true
        iv.alpha = 1
        stage.addSubview(iv)
        guard let tree = makeComicTree() else { startMatch(); return }
        stage.addSubview(tree)
        current = tree
        let text = StoryText(frame: CGRect(x: 230, y: 160, width: 1460, height: 130))
        text.fontSize = 32
        text.lineSpacing = 0
        text.instant = dgFast
        stage.addSubview(text)
        let catcher = TouchCatcher(frame: stage.bounds)
        stage.addSubview(catcher)
        let keys = refuse ? ["EVE_000_130", "EVE_000_140", "EVE_000_150"] : ["EVE_000_120", "EVE_000_140", "EVE_000_150"]
        let lines = keys.map { storySplit(evT($0)) }
        let dr = DialogueRunner(text: text, lines: lines, cps: 24, autoDelay: 2.5, autoAdvance: true)
        dr.onFinish = { [weak self] in
            guard let self = self else { return }
            let black = UIView(frame: self.stage.bounds)
            black.backgroundColor = .black
            black.alpha = 0
            self.stage.addSubview(black)
            self.animate(0.6, { black.alpha = 1 }, then: { self.startMatch() })
        }
        runner = dr
        let host = ComicHost(tree: tree, iv: iv, text: text, catcher: catcher)
        comicHost = host
        wireComic(host, runner: dr)
        dr.start()
        if let s = step {
            if s >= 5 {
                // show last line fully
                dr.autoAdvanceOff()
                text.instant = true
                dr.jump(to: lines.count - 1)
            } else if s > 0 {
                dr.jump(to: min(s, lines.count - 1))
            }
        }
    }

    // MARK: Match

    func startMatch(tutorial: Bool = true) {
        // UDGUI::Play: !bNew -> LoadRun; if there is no run yet, start one for the chosen difficulty.
        if !runPrepared {
            if !load_run(false) { native_new_game(difficultyChosen) }
            runPrepared = true
        }
        level = max(1, G.level)
        clearStage()
        stage.backgroundColor = .black
        let bv = BattleView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), difficulty: difficultyChosen, level: level)
        bv.showTutorialOnStart = tutorial
        // Growth over choice: New Game -> Title; retry -> next match (BattleView already reset the run for retry).
        bv.onExitToTitle = { [weak self] in self?.showTitle() }
        bv.onRematch = { [weak self] in self?.startMatch(tutorial: false) }
        // Next level / Search stand-in: the next match head applies level_advance when its condition is met.
        bv.onNextLevel = { [weak self] in self?.startMatch(tutorial: false) }
        stage.addSubview(bv)
        battle = bv
        current = bv
    }
}

extension DialogueRunner {
    func autoAdvanceOff() {
        autoAdvance = false
    }
}

// MARK: - MenuGlyphView (top-left HUD hamburger + card icon)

final class MenuGlyphView: UIView {
    var onMenu: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        let c = UIColor(white: 0.92, alpha: 0.95)
        c.setFill()
        // hamburger
        let r = CGRect(x: 4, y: 10, width: 56, height: 10)
        UIBezierPath(roundedRect: r, cornerRadius: 2).fill()
        UIBezierPath(roundedRect: r.offsetBy(dx: 0, dy: 16), cornerRadius: 2).fill()
        UIBezierPath(roundedRect: r.offsetBy(dx: 0, dy: 32), cornerRadius: 2).fill()
        // small card icon
        let cr = CGRect(x: 72, y: 12, width: 34, height: 44)
        let p = UIBezierPath(roundedRect: cr, cornerRadius: 4)
        c.setStroke(); p.lineWidth = 4; p.stroke()
        let inner = UIBezierPath()
        inner.move(to: CGPoint(x: cr.minX + 6, y: cr.midY - 4))
        inner.addLine(to: CGPoint(x: cr.maxX - 6, y: cr.midY - 4))
        inner.move(to: CGPoint(x: cr.minX + 6, y: cr.midY + 6))
        inner.addLine(to: CGPoint(x: cr.maxX - 6, y: cr.midY + 6))
        inner.lineWidth = 3; inner.stroke()
        // little notch
        c.setFill()
        UIBezierPath(roundedRect: CGRect(x: 78, y: 6, width: 22, height: 8), cornerRadius: 2).fill()
    }
}
