import UIKit
import simd

// MARK: - ADGSprite (port of DGStage.cpp ADGSprite)

@inline(__always) func dgClamp(_ v: Float, _ a: Float, _ b: Float) -> Float { min(max(v, a), b) }
@inline(__always) func dgSmooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    if b <= a { return x < a ? 0 : 1 }
    let k = dgClamp((x - a) / (b - a), 0, 1)
    return k * k * (3 - 2 * k)
}

struct DGPlane {
    var img: UIImage?
    var x: Float = 0
    var h: Float = 1
    var aspect: Float = 1
}

final class DGSprite {
    var pos: SIMD3<Float>
    var sort: Int
    var hidden = false
    var opacity: Float = 1
    var color = DGColor(r: 1, g: 1, b: 1, a: 1)
    var pitch: Float = 0
    var verticalScale: Float = 1
    var size: Float = 1
    var planes: [DGPlane] = []

    // frame animation (ADGSprite::Anim)
    private var frames: [UIImage] = []
    private var ends: [Float] = []
    private var animT: Float = 0
    private var animLoop = false
    private var animVanish = false
    private var animSpeed: Float = 1
    private var animShown = -1
    var onDone: (() -> Void)?

    // tweens
    private var p0: SIMD3<Float> = .zero, p1: SIMD3<Float> = .zero, pt: Float = 0, pl: Float = 0
    private var s0: Float = 1, s1: Float = 1, st: Float = 0, sl: Float = 0
    private var o0: Float = 1, o1: Float = 1, ot: Float = 0, ol: Float = 0
    private var fadeDie = false

    init(at p: SIMD3<Float>, sort: Int) { pos = p; p0 = p; p1 = p; self.sort = sort }

    func picture(_ asset: String?, _ H: Float) {
        frames = []; ends = []
        let img = Res.shared.image(asset: asset)
        let aspect: Float = img.map { Float($0.size.width / max(1, $0.size.height)) } ?? 1
        planes = [DGPlane(img: img, x: 0, h: H, aspect: aspect)]
    }

    static var seqCache: [String: [(UIImage, Float)]] = [:]
    static func sequence(_ name: String) -> [(UIImage, Float)] {
        let key = name.replacingOccurrences(of: "-", with: "_")
        if let c = seqCache[key] { return c }
        var out: [(UIImage, Float)] = []
        if let root = Res.shared.dataJSON("data/Seq.json") as? JObj, let arr = root[key] as? [Any] {
            for v in arr {
                guard let a = v as? [Any], a.count >= 2, let path = a[0] as? String else { continue }
                let t = Float((a[1] as? NSNumber)?.doubleValue ?? 0)
                if let im = Res.shared.image(asset: path) { out.append((im, t)) }
            }
        }
        seqCache[key] = out
        return out
    }

    func anim(_ name: String, _ H: Float, loop: Bool, vanish: Bool, speed: Float = 1, done: (() -> Void)? = nil) {
        let seq = DGSprite.sequence(name)
        frames = seq.map { $0.0 }
        ends = seq.map { $0.1 }
        animT = 0; animShown = -1; animLoop = loop; animVanish = vanish; animSpeed = speed; onDone = done
        if let f = frames.first {
            let aspect = Float(f.size.width / max(1, f.size.height))
            planes = [DGPlane(img: f, x: 0, h: H, aspect: aspect)]
            animShown = 0
        } else {
            planes = [DGPlane(img: nil, x: 0, h: H, aspect: 1)]
        }
        _ = done
    }

    func number(_ v0: Int, unknown: Bool, red: Bool, _ H: Float, _ step: Float, wideStep: Float = 0) {
        var D: [Int] = []
        let V = max(-99, min(99, v0))
        if unknown { D = [10] }
        else {
            if V < 0 { D.append(22) }
            let A = abs(V)
            if A > 9 { D.append((A / 10) % 10) }
            D.append(A % 10)
        }
        var st = step
        if D.count > 2 && wideStep > 0 { st = wideStep }
        var ps: [DGPlane] = []
        for (i, d) in D.enumerated() {
            let slice = d == 22 ? (red ? 23 : 22) : d + (red ? 11 : 0)
            let img = Res.shared.image(asset: String(format: "T_Num_%02d", slice))
            let x = (Float(i) - Float(D.count - 1) * 0.5) * st
            ps.append(DGPlane(img: img, x: x, h: H, aspect: 0.75))
        }
        planes = ps
    }

    func tint(_ c: DGColor) { color = c }
    func moveTo(_ p: SIMD3<Float>, _ sec: Float) {
        p0 = pos; p1 = p; pt = 0; pl = sec
        if sec <= 0 { pos = p; pl = 0 }
    }
    func scaleTo(_ s: Float, _ sec: Float, from: Float = -1) {
        if from >= 0 { size = from }
        s0 = size; s1 = s; st = 0; sl = sec
        if sec <= 0 { size = s; sl = 0 }
    }
    func fade(_ to: Float, _ sec: Float, die: Bool = false) {
        o0 = opacity; o1 = to; ot = 0; ol = max(sec, 0.001); fadeDie = die
    }

    func tick(_ dt: Float) {
        if pl > 0 {
            pt += dt
            let a = dgClamp(pt / pl, 0, 1)
            pos = p0 + (p1 - p0) * (a * a * (3 - 2 * a))
            if a >= 1 { pl = 0 }
        }
        if sl > 0 {
            st += dt
            let a = dgClamp(st / sl, 0, 1)
            size = s0 + (s1 - s0) * (1 - (1 - a) * (1 - a))
            if a >= 1 { sl = 0 }
        }
        if ol > 0 {
            ot += dt
            let a = dgClamp(ot / ol, 0, 1)
            opacity = o0 + (o1 - o0) * a
            if a >= 1 { ol = 0; if fadeDie { hidden = true } }
        }
        if !frames.isEmpty {
            animT += dt * animSpeed
            let L = ends.last ?? 0
            let bEnd = animT >= L
            if bEnd && animLoop && L > 0 { animT = animT.truncatingRemainder(dividingBy: L) }
            var f = 0
            while f < frames.count - 1 && animT >= ends[f] { f += 1 }
            if f != animShown {
                animShown = f
                if !planes.isEmpty { planes[0].img = frames[f] }
            }
            if bEnd && !animLoop {
                let done = onDone; onDone = nil
                let vanish = animVanish
                frames = []; ends = []
                done?()
                if vanish { hidden = true }
            }
        }
    }
}

// MARK: - MatchWorldView (stage sprites projected through the real MainGame camera)

final class MatchWorldView: UIView {
    weak var bar: BarStageView?
    var onFrame: ((CGFloat) -> Void)?

    private var link: CADisplayLink?
    private var lastT: CFTimeInterval = 0
    /// UDGGameMenu pause (SetGamePaused): freeze world animation while the pause overlay is open.
    var paused = false
    var sprites: [DGSprite] = []

    // bottles / tray
    var bottle: [DGSprite?] = [nil, nil, nil]
    var bottleNo: [DGSprite?] = [nil, nil, nil]
    var bottleAura: [DGSprite?] = [nil, nil, nil]
    var bottleId: [Int] = [0, 0, 0]
    var bottleHot = -1
    var trayX: Float = 0
    var trayZ: SIMD3<Float> = .zero          // current value / velocity / unused
    private var trayZVal: Float = 0
    private var trayZFrom: Float = 0, trayZTo: Float = 0, trayZT: Float = 0, trayZDur: Float = 0.25
    private var swayT: [Float] = [0, 0, 0]
    private var swayV: [Float] = [0.5, 0.5, 0.5]
    private var hopT: [Float] = [9, 9, 9]
    var trayHintActive = false

    // glasses
    var glass: [DGSprite?] = [nil, nil, nil]
    var glassNo: [DGSprite?] = [nil, nil, nil]
    var ring: [DGSprite?] = [nil, nil, nil]
    var glassAt: [SIMD3<Float>] = MatchWorldView.spot
    private var gSwayT: [Float] = [0, 0, 0]
    private var gSwayV: [Float] = [0.5, 0.5, 0.5]
    private var ringT: [Float] = [0, 0, 0]
    private(set) var ringHiddenForShuffle = false

    static let spot: [SIMD3<Float>] = [SIMD3(-26.6, -142, 120.5), SIMD3(0, -142, 120.5), SIMD3(26.6, -142, 120.5)]

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentScaleFactor = 1
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        if window != nil && link == nil {
            lastT = CACurrentMediaTime()
            let l = CADisplayLink(target: self, selector: #selector(step))
            l.add(to: .main, forMode: .common)
            link = l
        } else if window == nil {
            link?.invalidate(); link = nil
        }
    }
    deinit { link?.invalidate() }

    @objc private func step() {
        let now = CACurrentMediaTime()
        let dt = Float(min(0.1, max(0, now - lastT)))
        lastT = now
        if paused { return }
        tickWorld(dt)
        onFrame?(CGFloat(dt))
        setNeedsDisplay()
    }

    func tickWorld(_ dt: Float) {
        if trayZDur > 0 {
            trayZT = min(trayZDur, trayZT + dt)
            let k = dgClamp(trayZT / trayZDur, 0, 1)
            trayZVal = trayZFrom + (trayZTo - trayZFrom) * k
            if trayZT >= trayZDur { trayZDur = 0 }
        }
        if bottle.contains(where: { $0 != nil }) { trayPose(dt) }
        tickGlassMoves(dt)
        numberSway(dt)
        for s in sprites { s.tick(dt) }
    }

    // MARK: rendering

    private static let imgCacheNSCache = NSCache<NSString, UIImage>()

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext(), let bar = bar else { return }
        let size = bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let list = sprites.filter { !$0.hidden && $0.opacity > 0.001 && !$0.planes.isEmpty }
        let ordered = list.enumerated().sorted { ($0.element.sort, $0.offset) < ($1.element.sort, $1.offset) }.map { $0.element }
        for s in ordered { drawSprite(s, bar: bar, size: size, cg: cg) }
    }

    private func project(_ p: SIMD3<Float>, _ bar: BarStageView, _ size: CGSize) -> CGPoint? {
        bar.projectUE(p, in: size)
    }

    private func drawSprite(_ s: DGSprite, bar: BarStageView, size: CGSize, cg: CGContext) {
        let q = ueQuatFromRotator(SIMD3<Float>(s.pitch, 0, 0))
        let sc = s.size
        guard let o = project(s.pos, bar, size) else { return }
        let lx = q.act(SIMD3<Float>(1, 0, 0))
        let lz = q.act(SIMD3<Float>(0, 0, 1))
        guard let pxS = project(s.pos + lx, bar, size), let pzS = project(s.pos + lz, bar, size) else { return }
        // per cm screen vectors, scaled by sprite size
        let ex = SIMD2<Float>(Float(pxS.x - o.x), Float(pxS.y - o.y)) * sc
        let ez = SIMD2<Float>(Float(pzS.x - o.x), Float(pzS.y - o.y)) * sc
        let col = s.color
        let bright = max(col.r, max(col.g, col.b), 1)
        let baseAlpha = max(0, min(1, s.opacity * Float(col.a)))
        for pl in s.planes {
            guard let img = pl.img, let cgImg = img.cgImage else { continue }
            let iw = CGFloat(cgImg.width), ih = CGFloat(cgImg.height)
            guard iw > 0, ih > 0 else { continue }
            let center: CGPoint
            if abs(pl.x) < 0.0001 { center = o }
            else if let c = project(s.pos + q.act(SIMD3<Float>(pl.x, 0, 0)), bar, size) { center = c }
            else { continue }
            let W = CGFloat(pl.h * pl.aspect) * CGFloat(sc)
            let H = CGFloat(pl.h) * CGFloat(sc) * CGFloat(s.verticalScale)
            let exC = ex * (Float(W) / Float(iw))
            let ezC = ez * (Float(H) / Float(ih))
            // image x -> +X, image y (down) -> -Z
            let a = CGFloat(exC.x), b = CGFloat(exC.y)
            let c = CGFloat(-ezC.x), d = CGFloat(-ezC.y)
            let tx = center.x - (a * iw * 0.5 + c * ih * 0.5)
            let ty = center.y - (b * iw * 0.5 + d * ih * 0.5)

            var outImg = img
            if bright > 1.0001 {
                let nc = DGColor(r: col.r / CGFloat(bright), g: col.g / CGFloat(bright), b: col.b / CGFloat(bright), a: 1)
                outImg = Res.shared.tinted(img, nc)
            } else if abs(col.r - 1) > 0.002 || abs(col.g - 1) > 0.002 || abs(col.b - 1) > 0.002 {
                outImg = Res.shared.tinted(img, DGColor(r: col.r, g: col.g, b: col.b, a: 1))
            }
            guard let drawImg = outImg.cgImage else { continue }
            cg.saveGState()
            cg.concatenate(CGAffineTransform(a: a, b: b, c: c, d: d, tx: tx, ty: ty))
            cg.setAlpha(CGFloat(baseAlpha))
            cg.interpolationQuality = .high
            cg.draw(drawImg, in: CGRect(x: 0, y: 0, width: iw, height: ih))
            if bright > 1.0001 {
                let extra = CGFloat(min(1, bright - 1)) * CGFloat(baseAlpha) * 0.75
                cg.setAlpha(extra)
                cg.setBlendMode(.plusLighter)
                cg.draw(drawImg, in: CGRect(x: 0, y: 0, width: iw, height: ih))
            }
            cg.restoreGState()
        }
    }

    // MARK: Hermite helpers (DGMatch.cpp Keys/SwayAt/SwayTurn)

    static func keys(_ K: [(Float, Float, Float)], _ T: Float) -> Float {
        if K.isEmpty { return 0 }
        if T <= K[0].0 { return K[0].1 }
        for i in 1..<K.count where T < K[i].0 {
            let dt = K[i].0 - K[i - 1].0
            let s = (T - K[i - 1].0) / dt
            let s2 = s * s, s3 = s2 * s
            return (2 * s3 - 3 * s2 + 1) * K[i - 1].1 + (s3 - 2 * s2 + s) * dt * K[i - 1].2 + (3 * s2 - 2 * s3) * K[i].1 + (s3 - s2) * dt * K[i].2
        }
        return K[K.count - 1].1
    }
    static let swayKeys: [(Float, Float, Float)] = [(-0.4482, -0.3147, 0), (0, 0.0008, 0), (0.4601, 1.2258, 0.0743), (1.0157, 0.0737, -1.8567), (1.5443, -0.7866, -0.0861), (2, 0, 0)]
    static let swayTurnKeys: [(Float, Float, Float)] = [(-0.5, -1, 0), (0, 0, 0), (0.5, 1, 0), (1, 0, -2), (1.5, -1, 0), (2, 0, 0)]
    static func swayAt(_ t: Float) -> Float { keys(swayKeys, t) * 0.5 }
    static func swayTurn(_ t: Float) -> Float { keys(swayTurnKeys, t) * 8 }

    // MARK: bottles

    func trayHide() {
        for s in bottle { s?.hidden = true }
        for s in bottleNo { s?.hidden = true }
        for s in bottleAura { s?.hidden = true }
        bottle = [nil, nil, nil]; bottleNo = [nil, nil, nil]; bottleAura = [nil, nil, nil]
        bottleHot = -1
    }

    func trayMake(_ x: Float) -> Bool {
        trayHide()
        var or = [0, 1, 2]
        or.sort { drinks[G.bottles[$0]].abv > drinks[G.bottles[$1]].abv }
        trayX = x
        trayZVal = 150
        trayZFrom = 150; trayZTo = 150; trayZDur = 0
        var special = false
        for i in 0..<3 {
            let d = G.bottles[or[i]]
            let isSp = drinks[d].special != 0 || d == D.ASTAQUILA
            special = special || isSp
            let at = SIMD3<Float>(Float(i * 15 - 15), -136 + Float(i) * 0.1, 323)
            let s = DGSprite(at: at, sort: 20)
            s.picture(MatchWorldView.bottlePic(d), 60)
            sprites.append(s); bottle[i] = s; bottleId[i] = d
            swayT[i] = Float.random(in: 0..<2); swayV[i] = Float.random(in: 0.3..<0.8); hopT[i] = 9
            if isSp {
                let au = DGSprite(at: SIMD3<Float>(Float(i * 15 - 15), -137, 323), sort: 19)
                au.picture("T_BOTTLE_AURA", 60)
                sprites.append(au); bottleAura[i] = au
            } else { bottleAura[i] = nil }
            let n = DGSprite(at: SIMD3<Float>(Float(i * 15 - 15), -132, 349), sort: 22)
            n.number(Int(dgClamp(Float(drinks[d].abv * G.mult), -99, 99)), unknown: false, red: false, 10, 8)
            sprites.append(n); bottleNo[i] = n
        }
        trayPose(0)
        return special
    }

    func trayMove(_ down: Bool, sec: Float = 0.25) {
        // UDGDirector::TrayMove: TrayZ.Set(150 * (bDown ? 1 - K : K)); TrayMake starts at 150 (up).
        trayZFrom = trayZVal
        trayZTo = down ? 0 : 150
        if sec <= 0 {
            trayZVal = trayZTo; trayZDur = 0
        } else {
            trayZT = 0; trayZDur = sec
        }
    }

    func trayPose(_ dt: Float) {
        let Z = 155 + trayZVal
        for i in 0..<3 {
            swayT[i] = (swayT[i] + dt * swayV[i]).truncatingRemainder(dividingBy: 1.95)
            if swayT[i] < 0 { swayT[i] += 1.95 }
            hopT[i] += dt
            let H: Float = hopT[i] < 0.4 ? 5 * (1 - abs((hopT[i].truncatingRemainder(dividingBy: 0.2)) / 0.1 - 1)) : 0
            let L = MatchWorldView.swayAt(swayT[i])
            let At = SIMD3<Float>(trayX + Float(i * 15 - 15), -140.1 + Float(i) * 0.1, Z)
            bottle[i]?.pos = At + SIMD3<Float>(0, 4, 31.3 + H)
            bottleAura[i]?.pos = At + SIMD3<Float>(0, 3, 31.3)
            if let n = bottleNo[i] {
                let rt = ueQuatFromRotator(SIMD3<Float>(MatchWorldView.swayTurn(swayT[i]), 0, 0))
                n.pos = At + SIMD3<Float>(L, 5 + L, 36.3 + L) + rt.act(SIMD3<Float>(0, 0, 10 * n.size))
                n.pitch = MatchWorldView.swayTurn(swayT[i])
            }
        }
    }

    func setBottleHot(_ h: Int) {
        guard h != bottleHot else { return }
        bottleHot = h
        for i in 0..<3 {
            guard let n = bottleNo[i] else { continue }
            let b = i == h
            n.number(Int(dgClamp(Float(drinks[bottleId[i]].abv * G.mult), -99, 99)), unknown: false, red: b, 10, b ? 6 : 8)
            n.scaleTo(b ? 1.3 : 1.0, 0)
        }
        if h >= 0 && hopT[h] > 0.5 { hopT[h] = 0 }
    }

    /// BottlePoint(): [-9,+9] wide, 19.2 high box at (TrayX+I*15-15, -136, 175.4); nearest centre wins.
    func bottleAt(_ point: CGPoint, bar: BarStageView, size: CGSize) -> Int {
        var best = -1
        var near: CGFloat = 1e9
        let yawRad = bar.rigYawUE * Float.pi / 180
        _ = yawRad
        let q = ueQuatFromRotator(SIMD3<Float>(bar.rigPitchUE, bar.rigYawUE, bar.rigRollUE))
        let rt = q.act(SIMD3<Float>(0, 1, 0))
        for i in 0..<3 where bottle[i] != nil {
            let At = SIMD3<Float>(trayX + Float(i * 15 - 15), -136, 175.4)
            guard let a = bar.projectUE(At - rt * 9 + SIMD3<Float>(0, 0, 19.2), in: size),
                  let b = bar.projectUE(At + rt * 9 - SIMD3<Float>(0, 0, 19.2), in: size) else { continue }
            let minX = min(a.x, b.x), maxX = max(a.x, b.x), minY = min(a.y, b.y), maxY = max(a.y, b.y)
            if point.x > minX && point.x < maxX && point.y > minY && point.y < maxY {
                let d = abs(point.x - (a.x + b.x) / 2)
                if d < near { near = d; best = i }
            }
        }
        return best
    }

    // MARK: glasses

    func clearGlasses() {
        for s in glass { s?.hidden = true }
        for s in glassNo { s?.hidden = true }
        for s in ring { s?.hidden = true }
        glass = [nil, nil, nil]; glassNo = [nil, nil, nil]; ring = [nil, nil, nil]
        ringHiddenForShuffle = false
    }

    func glassesMake(start: Bool) {
        clearGlasses()
        for i in 0..<3 {
            gSwayT[i] = Float.random(in: 0..<1.95); gSwayV[i] = Float.random(in: 0.3..<0.8)
            glassAt[i] = MatchWorldView.spot[i]
            let s = DGSprite(at: MatchWorldView.spot[i] + SIMD3<Float>(0, 0, 10.7), sort: 20)
            sprites.append(s); glass[i] = s
            if start {
                s.anim("PF_GLASS_A_TYPEA_START", 30, loop: false, vanish: false, done: { [weak s] in
                    guard let s = s, !s.hidden else { return }
                    s.anim("PF_GLASS_A_TYPEA_LOOP", 30, loop: true, vanish: false)
                })
            } else {
                s.anim("PF_GLASS_A_TYPEA_LOOP", 30, loop: true, vanish: false)
            }
            glassLook(i)
        }
    }

    func glassLook(_ i: Int, hot: Bool = false) {
        guard i >= 0 && i < 3, glass[i] != nil else { return }
        let x = G.glass[i]
        let At = glassAt[i]
        if ring[i] == nil {
            let r = DGSprite(at: At + SIMD3<Float>(0, 1, 0.6), sort: 18)
            r.picture("t_mat_circle", 21)
            r.verticalScale = cos(78 * Float.pi / 180)
            r.hidden = true
            sprites.append(r); ring[i] = r
        }
        if glassNo[i] == nil {
            let n = DGSprite(at: At, sort: 24)
            sprites.append(n); glassNo[i] = n
        }
        let there = !x.removed && x.taken == WHO_NONE
        glassNo[i]?.hidden = !there
        glassNo[i]?.number(Int(dgClamp(Float(x.abv), -99, 99)), unknown: !x.known, red: hot, 10.5, hot ? 6.0 : 8.4, wideStep: hot ? 5.4 : 7.2)
        glassNo[i]?.size = hot ? 1.333 : 1.0
        glassNo[i]?.tint(.white)
        glass[i]?.tint(hot ? DGColor(r: 2, g: 2, b: 2, a: 1) : .white)
        ring[i]?.tint(DGColor(r: 2.2, g: 1.9, b: 2.1, a: 1))
        ring[i]?.hidden = !there || !x.known || ringHiddenForShuffle
    }

    func hideGlassNumberRing(_ i: Int) {
        glassNo[i]?.hidden = true
        ring[i]?.hidden = true
    }

    func takeGlass(_ i: Int) {
        glassLook(i, hot: true)
        glass[i]?.anim("PF_GLASS_A_TYPEA_SELECT", 30, loop: false, vanish: true)
    }

    func glassSelectToTypeB(_ i: Int) {
        guard let g = glass[i] else { return }
        g.anim("PF_GLASS_A_TYPEA_SELECT", 30, loop: false, vanish: false, done: { [weak g] in
            guard let g = g, !g.hidden else { return }
            g.anim("PF_GLASS_A_TYPEB", 30, loop: true, vanish: false)
        })
    }

    func glassLoop(_ i: Int) {
        glass[i]?.anim("PF_GLASS_A_TYPEA_LOOP", 30, loop: true, vanish: false)
    }

    func glassFade(_ i: Int, to: Float, _ sec: Float) {
        glass[i]?.fade(to, sec, die: false)
    }

    func numberSway(_ dt: Float) {
        for i in 0..<3 {
            guard let r = ring[i] else { continue }
            if r.hidden { ringT[i] = 0 }
            else {
                ringT[i] += dt
                let sc = dgClamp(ringT[i] * 2, 0.001, 1) * (1 + 0.1 * (sin(ringT[i] * 1.256637) * 0.5 + 0.5))
                r.size = sc
            }
        }
        for i in 0..<3 {
            guard let n = glassNo[i], let g = glass[i] else { continue }
            gSwayT[i] = (gSwayT[i] + dt * gSwayV[i]).truncatingRemainder(dividingBy: 1.95)
            if gSwayT[i] < 0 { gSwayT[i] += 1.95 }
            let L = MatchWorldView.swayAt(gSwayT[i])
            let turn = MatchWorldView.swayTurn(gSwayT[i])
            let rt = ueQuatFromRotator(SIMD3<Float>(turn, 0, 0))
            n.pos = g.pos + SIMD3<Float>(L, 2 + L, 10 + L) + rt.act(SIMD3<Float>(0, 0, 5.4 * n.size))
            n.pitch = turn
        }
    }

    // Shuffle keyframes (UDGDirector::Shuffle)
    private static let trX: [[(Float, Float, Float)]] = [
        [(0.16667, -26, 0), (0.36667, 0, 27), (0.53333, 3, 0), (0.59583, 0, -72), (0.7, -26, 0)],
        [(0, 0, 0)],
        [(0.16667, 26, 0), (0.36667, 0, -27), (0.53333, -3, 0), (0.7625, 0, 19.6), (0.86667, 26, 0)]
    ]
    private static let trZ: [[(Float, Float, Float)]] = [
        [(0.16667, 0, 0), (0.36667, 20, 0), (0.59583, 20, 0), (0.7, 0, 0)],
        [(0.16667, 0, 0), (0.36667, 20, 0), (0.65833, 20, 0), (0.7625, 0, 0)],
        [(0.16667, 0, 0), (0.36667, 20, 0), (0.7625, 20, 0), (0.86667, 0, 0)]
    ]

    func hideRingsForShuffle() {
        ringHiddenForShuffle = true
        for r in ring { r?.hidden = true }
    }

    func shuffleMidpoint() {
        shuffle_glasses()
        glassesMake(start: false)
        hideRingsForShuffle()
        for i in 0..<3 {
            if let n = glassNo[i] {
                n.number(Int(dgClamp(Float(G.glass[i].abv), -99, 99)), unknown: !G.glass[i].known, red: false, 10.5, 8.4, wideStep: 7.2)
                n.hidden = false
            }
        }
    }

    func shufflePose(_ T: Float) {
        let L: Float = T < 0.36667 ? 1 - dgSmooth(0, 0.36667, T) : dgSmooth(0.46667, 1.16667, T)
        for i in 0..<3 {
            guard let g = glass[i] else { continue }
            let rest = Float(i - 1) * 26
            let kx = MatchWorldView.keys(MatchWorldView.trX[i], T)
            let kz = MatchWorldView.keys(MatchWorldView.trZ[i], T)
            let mid: Float = (T > 0.3 && T < 0.65) ? (rest - MatchWorldView.spot[i].x) : 0
            let yadd: Float = i == 0 ? -1 : i == 2 ? -0.5 : 0
            let p = MatchWorldView.spot[i] + SIMD3<Float>(kx - rest + mid, yadd, 10.7 + kz)
            g.pos = p
            glassAt[i] = p
            let c = DGColor(r: CGFloat(L), g: CGFloat(L), b: CGFloat(L), a: 1)
            g.tint(c)
            glassNo[i]?.tint(c)
        }
    }

    func finishShuffle() {
        for i in 0..<3 {
            guard let g = glass[i] else { continue }
            glassAt[i] = MatchWorldView.spot[i]
            g.pos = MatchWorldView.spot[i] + SIMD3<Float>(0, 0, 10.7)
            g.tint(.white)
            ringHiddenForShuffle = false
            glassLook(i)
        }
    }

    // Unused glass slides to the middle spot after the DrinkResult overlay (DGMatch.cpp Drink tail).
    private var gMoveFrom: [SIMD3<Float>] = [MatchWorldView.spot[0], MatchWorldView.spot[1], MatchWorldView.spot[2]]
    private var gMoveTo: [SIMD3<Float>] = [MatchWorldView.spot[0], MatchWorldView.spot[1], MatchWorldView.spot[2]]
    private var gMoveT: [Float] = [0, 0, 0]
    private var gMoveDur: [Float] = [0, 0, 0]

    func glassSlideToMiddle(_ i: Int, sec: Float = 0.3) {
        guard i >= 0 && i < 3, glass[i] != nil else { return }
        let from = glassAt[i]
        gMoveFrom[i] = from
        gMoveTo[i] = SIMD3<Float>(0, from.y, from.z)
        gMoveT[i] = 0
        gMoveDur[i] = max(sec, 0.001)
    }

    private func tickGlassMoves(_ dt: Float) {
        for i in 0..<3 where gMoveDur[i] > 0 {
            guard let g = glass[i] else { gMoveDur[i] = 0; continue }
            gMoveT[i] = min(gMoveDur[i], gMoveT[i] + dt)
            let k = dgSmooth(0, 1, gMoveT[i] / gMoveDur[i])
            let p = gMoveFrom[i] + (gMoveTo[i] - gMoveFrom[i]) * k
            glassAt[i] = p
            g.pos = p + SIMD3<Float>(0, 0, 10.7)
            ring[i]?.pos = p + SIMD3<Float>(0, 1, 0.6)
            if gMoveT[i] >= gMoveDur[i] { gMoveDur[i] = 0 }
        }
    }

    // MARK: effects / picking

    func openGlass(_ i: Int, fx: String) {
        guard i >= 0 && i < 3 else { return }
        let e = DGSprite(at: glassAt[i] + SIMD3<Float>(0, 3, 36.7), sort: 30)
        sprites.append(e)
        e.anim(fx, 90, loop: false, vanish: true)
        glassLoop(i)
        glassLook(i)
        glassNo[i]?.hidden = true
    }

    func spawnEffect(at p: SIMD3<Float>, fx: String, sort: Int = 30, h: Float = 90) {
        let e = DGSprite(at: p, sort: sort)
        sprites.append(e)
        e.anim(fx, h, loop: false, vanish: true)
    }

    /// UDGPick spot geometry: spot At = GlassAt[I]+(0,0,11), w=20, h=26.
    func glassRect(_ i: Int, bar: BarStageView, size: CGSize) -> CGRect {
        let At = glassAt[i] + SIMD3<Float>(0, 0, 11)
        let q = ueQuatFromRotator(SIMD3<Float>(bar.rigPitchUE, bar.rigYawUE, bar.rigRollUE))
        let rt = q.act(SIMD3<Float>(0, 1, 0))
        guard let a = bar.projectUE(At - rt * 10 + SIMD3<Float>(0, 0, 13), in: size),
              let b = bar.projectUE(At + rt * 10 - SIMD3<Float>(0, 0, 13), in: size) else { return .zero }
        return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    func glassAtPoint(_ p: CGPoint, bar: BarStageView, size: CGSize, ok: [Int]) -> Int {
        for i in ok where i >= 0 && i < 3 {
            if G.glass[i].removed || G.glass[i].taken != WHO_NONE { continue }
            let r = glassRect(i, bar: bar, size: size)
            if r.width > 0 && r.height > 0 && r.contains(p) { return i }
        }
        return -1
    }

    // MARK: helpers

    static let bottleArt = ["00_Hellmouth_010", "00_Hellquila_020", "01_Water_030", "01_Hellspirytus_040", "01_Lucifabsinthe_050", "01_Belphemead_060", "01_Asmoretto_070", "01_Satavodka_080", "01_Mamontreau_090", "01_Leviavit_100", "01_Beelzebourbon_110", "01_Astarquila_120"]
    static func bottlePic(_ d: Int) -> String { "T_BOTTLE_I_" + bottleArt[max(0, min(11, d))] }
    static func drinkName(_ d: Int) -> String {
        TextDB.shared.text(table: "Drink", key: "SYS_02BOT_\((d + 1) * 10)_00") ?? GameData.shared.drinks[max(0, min(11, d))].displayName
    }
}
