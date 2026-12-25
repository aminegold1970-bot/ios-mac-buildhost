import UIKit
import Metal
import MetalKit
import AVFoundation
import CoreVideo
import simd

// MARK: - Fam animation moves (FamAnim.json "off" / "slide" / "near")

struct FamMove {
    var off = SIMD3<Float>(0, 0, 0)
    var slideFrom: Float = 0
    var slideTo: Float = 0
    var slideSec: Float = 0
    var nearAt: Float = -1
    var nearScale: Float = 1
    var nearOff = SIMD3<Float>(0, 0, 0)
    var nearBy: Float = 0

    static func from(off: [Float]?, slide: [Float]?, near: [Float]?) -> FamMove {
        var m = FamMove()
        if let o = off, o.count >= 3 { m.off = SIMD3<Float>(o[0], o[1], o[2]) }
        if let s = slide, s.count >= 3 { m.slideFrom = s[0]; m.slideTo = s[1]; m.slideSec = s[2] }
        if let n = near, n.count >= 6 {
            m.nearAt = n[0]; m.nearScale = n[1]
            m.nearOff = SIMD3<Float>(n[2], n[3], n[4]); m.nearBy = n[5]
        }
        return m
    }
}

// MARK: - Fam movie player (AVPlayer -> Metal texture)

final class FamMoviePlayer {
    private let player = AVPlayer()
    private var output: AVPlayerItemVideoOutput?
    private var item: AVPlayerItem?
    private var videoCache: CVMetalTextureCache?
    private var lastPixelBuffer: CVPixelBuffer?
    private var lastTexture: MTLTexture?
    private var lastCVMetal: CVMetalTexture?
    private var endObserver: NSObjectProtocol?
    private(set) var currentName: String = ""
    private(set) var currentLoop = false
    private(set) var isPlaying = false
    var onEnded: ((String) -> Void)?
    let moviesDir: URL

    init(moviesDir: URL, device: MTLDevice) {
        self.moviesDir = moviesDir
        CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &videoCache)
        player.actionAtItemEnd = .pause
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = false
    }

    deinit {
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    func fileURL(_ name: String, loop: Bool) -> URL? {
        let fm = FileManager.default
        var rel = name
        if loop {
            let loopRel = name + "_LOOP"
            if fm.fileExists(atPath: moviesDir.appendingPathComponent(loopRel + ".mp4").path) { rel = loopRel }
        }
        let u = moviesDir.appendingPathComponent(rel + ".mp4")
        return fm.fileExists(atPath: u.path) ? u : nil
    }

    func hasMovie(_ name: String) -> Bool { fileURL(name, loop: false) != nil }

    func open(name: String, loop: Bool) {
        guard name != currentName || loop != currentLoop || !isPlaying, let url = fileURL(name, loop: loop) else { return }
        stopInternal()
        currentName = name
        currentLoop = loop
        let it = AVPlayerItem(url: url)
        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]
        let out = AVPlayerItemVideoOutput(pixelBufferAttributes: attrs)
        it.add(out)
        output = out
        item = it
        lastPixelBuffer = nil
        lastTexture = nil
        lastCVMetal = nil
        if let o = endObserver { NotificationCenter.default.removeObserver(o) }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: it, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            if self.currentLoop {
                self.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                    self.player.play()
                }
            } else {
                self.isPlaying = false
                self.onEnded?(self.currentName)
            }
        }
        player.replaceCurrentItem(with: it)
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
        isPlaying = true
    }

    private func stopInternal() {
        player.pause()
        isPlaying = false
        if let o = endObserver { NotificationCenter.default.removeObserver(o); endObserver = nil }
        output = nil
        item = nil
        lastPixelBuffer = nil
        lastTexture = nil
        lastCVMetal = nil
    }

    func stop() {
        stopInternal()
        currentName = ""
    }

    /// Pulls the latest video frame into a Metal texture (call once per rendered frame).
    func texture() -> MTLTexture? {
        guard let out = output, let cache = videoCache else { return lastTexture }
        let time = out.itemTime(forHostTime: CACurrentMediaTime())
        if out.hasNewPixelBuffer(forItemTime: time), let pb = out.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            lastPixelBuffer = pb
            let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
            var cv: CVMetalTexture?
            let status = CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pb, nil, .bgra8Unorm, w, h, 0, &cv)
            if status == kCVReturnSuccess, let cv = cv, let tex = CVMetalTextureGetTexture(cv) {
                lastCVMetal = cv
                lastTexture = tex
            }
        }
        return lastTexture
    }
}

// MARK: - BarStageView (3D event scene)

final class BarStageView: MTKView, MTKViewDelegate {
    private var renderer: BarRenderer?
    private(set) var fam: FamMoviePlayer?

    // scene mode: Event000 opening sublevel (true) vs MainGame sublevel (false)
    var eventMode: Bool = true {
        didSet {
            if oldValue != eventMode { dgLog("BarStage: eventMode=\(eventMode)\n") }
        }
    }

    // BP_Event000_FamWave: unlit 28-frame flipbook plane, ~2 s lifetime at 14 fps
    private var waveTex: MTLTexture?
    private var waveTried = false
    private var waveStart: Float = -1
    private var waveSiteUE = SIMD3<Float>(100, -133, 170)
    var waveDuration: Float = 2.0
    var waveScale: Float = 1.0
    private var waveLoop = false

    // ADGSprite glass flipbook (CS_EVENT_000_01 AddGlass -> PF_GLASS_A_TYPEA_START then _LOOP)
    private var glassSpawn: Float = -1
    private var glassSiteUE = SIMD3<Float>(0, -142, 131.2)
    private var glassTexCache: [String: MTLTexture] = [:]
    private var glassMarker: UIImageView?
    private var glassSwayT: Float = 0
    private var glassSwayV: Float = 0.55
    var glassScale: Float = 1.0
    private static let glassStartNums = ["0001", "0003", "0005", "0008", "0011", "0014"]
    private static let glassStartEnds: [Float] = [0.083, 0.167, 0.292, 0.417, 0.542, 0.625]
    private static let glassLoopNums = ["0001", "0004", "0007", "0010"]
    private static let glassLoopEnds: [Float] = [0.12, 0.24, 0.36, 0.48]
    var glassActive: Bool { glassSpawn >= 0 }

    // camera rig (UE coordinates: cm; angles degrees)
    var rigBaseUE = SIMD3<Float>(0, 40, 170)
    var rigYawUE: Float = -90
    var rigPitchUE: Float = 0
    var rigRollUE: Float = 0
    var fovX: Float = 69

    // camera offset (rig-local, UE cm)
    private var offFrom = SIMD3<Float>(0, 0, 0)
    private var offTo = SIMD3<Float>(0, 0, 0)
    private var offCur = SIMD3<Float>(0, 0, 0)
    private var rotFrom = SIMD3<Float>(0, 0, 0)
    private var rotTo = SIMD3<Float>(0, 0, 0)
    private var rotCur = SIMD3<Float>(0, 0, 0)
    private var camT: Float = 0
    private var camDur: Float = 0

    // fam state (UE coordinates, cm)
    var famHomeUE = SIMD3<Float>(0, -200, 170.1)
    private var famMove = FamMove()
    private var famMoveT: Float = 0
    private var famHidden = false
    var famVisible = true

    // post state
    var exposureScale: Float = 1.0
    private var vignetteCur: Float = 0
    private var vignetteTarget: Float = 0
    private var vignetteT: Float = 0
    private var vignetteDur: Float = 0
    private var vignetteFrom: Float = 0
    private var darkenCur: Float = 0
    private var darkenTarget: Float = 0
    private var darkenT: Float = 0
    private var darkenDur: Float = 0
    private var darkenFrom: Float = 0

    private var lastTime: CFTimeInterval = 0
    /// UDGGameMenu pause (SetGamePaused): keep drawing the frozen scene (no elapsed/tween advance).
    var paused = false
    private var elapsed: Float = 0
    private var started = false
    private var loggedOnce = false

    static func make() -> BarStageView? {
        guard let dev = MTLCreateSystemDefaultDevice() else { return nil }
        guard let resources = Bundle.main.resourceURL else { return nil }
        guard let r = BarRenderer.make(device: dev, resources: resources) else { return nil }
        let v = BarStageView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), device: dev)
        v.renderer = r
        v.fam = FamMoviePlayer(moviesDir: resources.appendingPathComponent("bar/movies"), device: dev)
        v.configure()
        return v
    }

    private func configure() {
        colorPixelFormat = .bgra8Unorm
        framebufferOnly = true
        preferredFramesPerSecond = 60
        isPaused = false
        enableSetNeedsDisplay = false
        autoResizeDrawable = false
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        delegate = self
        isMultipleTouchEnabled = false
        // The stage is authored at 1920x1080; on Retina screens don't let the drawable grow to 5760x3240.
        contentScaleFactor = 1.0
        layer.contentsScale = 1.0
        drawableSize = bounds.size
        if let r = renderer {
            rigBaseUE = SIMD3<Float>(0, 40, 170)
            rigYawUE = -90
            rigPitchUE = 0
            fovX = 69
            _ = r
        }
        lastTime = CACurrentMediaTime()
    }

    // MARK: camera API

    func setRig(baseUE: SIMD3<Float>, yaw: Float, pitch: Float, fov: Float) {
        rigBaseUE = baseUE; rigYawUE = yaw; rigPitchUE = pitch; fovX = fov
    }

    func setCamera(off: SIMD3<Float>, rot: SIMD3<Float> = .zero, duration: Double, fov: Float? = nil) {
        offFrom = offCur
        rotFrom = rotCur
        offTo = off
        rotTo = rot
        camT = 0
        camDur = Float(max(0, duration))
        if let f = fov { fovX = f }
        if camDur <= 0 { offCur = off; rotCur = rot }
    }

    // MARK: fam API

    func setFamHome(_ ue: SIMD3<Float>) { famHomeUE = ue }

    func setFamMove(off: [Float]? = nil, slide: [Float]? = nil, near: [Float]? = nil) {
        famMove = FamMove.from(off: off, slide: slide, near: near)
        famMoveT = 0
    }

    func playFam(_ movie: String, loop: Bool) {
        guard let f = fam else { return }
        famHidden = false
        f.open(name: movie, loop: loop)
    }

    func playFamResolved(_ key: String, loop: Bool) {
        // key is a FamAnim.json anim name like "DA_FamAnim_Idle_A_00" or "T_FAM_STANDBY_A_TYPEA_01"
        guard let f = fam else { return }
        var movie = key
        if let info = FamAnimDB.shared.anim(key), let m = info.movie { movie = m }
        if f.hasMovie(movie) {
            playFam(movie, loop: loop)
        } else if let info = FamAnimDB.shared.anim(key), let m = info.movie, f.hasMovie(m) {
            playFam(m, loop: loop)
        }
    }

    func setFamHidden(_ h: Bool) { famHidden = h }

    func stopFam() { fam?.stop() }

    // MARK: wave API (CS_EVENT_000_00 SpawnActor BP_Event000_FamWave)

    func spawnWave(at ue: SIMD3<Float>? = nil) {
        if let p = ue { waveSiteUE = p }
        if waveTex == nil && !waveTried {
            waveTried = true
            waveTex = Self.loadStraightRGBA(rel: "img/t_event_000_060_wave.png", device: device)
            dgLog("BarStage: wave tex=\(waveTex != nil ? "ok \(waveTex!.width)x\(waveTex!.height)" : "nil")\n")
        }
        if waveTex != nil {
            waveStart = elapsed
            waveLoop = false
            dgLog("BarStage: spawnWave at=(\(waveSiteUE.x),\(waveSiteUE.y),\(waveSiteUE.z)) dur=\(waveDuration)\n")
        }
    }

    func stopWave() { waveStart = -1 }

    // MARK: glass API

    /// AddGlass(10): one glass at GlassAt[0]=(0,-142,120.5) + 10.7cm sprite offset; START 6 frames @0.625s then LOOP 4 frames.
    func spawnGlass(at ue: SIMD3<Float>? = nil) {
        if let p = ue { glassSiteUE = p }
        glassSpawn = elapsed
        glassSwayT = 0
        if glassMarker == nil {
            // Unknown-drink marker: original T2DA_Number slice 10 (cream "?") extracted from the pak via Importer
            // texslicedump (317x438 RGBA). Drawn as a billboard sprite at the NumberSway holder position.
            let iv = UIImageView()
            iv.isUserInteractionEnabled = false
            iv.backgroundColor = .clear
            iv.contentMode = .scaleAspectFit
            iv.image = Res.shared.image(asset: "T_Num_10")
            let h: CGFloat = 150
            iv.bounds = CGRect(x: 0, y: 0, width: (h * 317.0 / 438.0).rounded(), height: h)
            addSubview(iv)
            glassMarker = iv
            dgLog("BarStage: glassMarker T_Num_10 image=\(iv.image != nil ? "ok" : "nil")\n")
        }
        glassMarker?.isHidden = false
        dgLog("BarStage: spawnGlass at=(\(glassSiteUE.x),\(glassSiteUE.y),\(glassSiteUE.z))\n")
    }

    func removeGlasses() {
        glassSpawn = -1
        glassMarker?.isHidden = true
    }

    private func glassTexture(_ name: String) -> MTLTexture? {
        if let t = glassTexCache[name] { return t }
        guard let t = Self.loadStraightRGBA(rel: "img/" + name + ".png", device: device) else { return nil }
        glassTexCache[name] = t
        return t
    }

    private static func hermiteKeys(_ k: [[Float]], _ t: Float) -> Float {
        if t <= k[0][0] { return k[0][1] }
        for i in 1..<k.count {
            if t < k[i][0] {
                let d = k[i][0] - k[i - 1][0], s = (t - k[i - 1][0]) / d
                let s2 = s * s, s3 = s2 * s
                return (2 * s3 - 3 * s2 + 1) * k[i - 1][1] + (s3 - 2 * s2 + s) * d * k[i - 1][2] + (3 * s2 - 2 * s3) * k[i][1] + (s3 - s2) * d * k[i][2]
            }
        }
        return k[k.count - 1][1]
    }
    private static func glassSway(_ t: Float) -> Float {
        hermiteKeys([[-0.4482, -0.3147, 0], [0, 0.0008, 0], [0.4601, 1.2258, 0.0743], [1.0157, 0.0737, -1.8567], [1.5443, -0.7866, -0.0861], [2, 0, 0]], t) * 0.5
    }
    private static func glassSwayTurn(_ t: Float) -> Float {
        hermiteKeys([[-0.5, -1, 0], [0, 0, 0], [0.5, 1, 0], [1, 0, -2], [1.5, -1, 0], [2, 0, 0]], t) * 8
    }

    // MARK: camera projection (view coordinates for overlays / touch hitting)

    func currentEyeForwardUE() -> (SIMD3<Float>, SIMD3<Float>) {
        let yawRad = rigYawUE * Float.pi / 180
        let mx = SIMD3<Float>(cos(yawRad), sin(yawRad), 0)
        let my = SIMD3<Float>(-sin(yawRad), cos(yawRad), 0)
        let mergedRot = SIMD3<Float>(rigPitchUE + rotCur.x, rigYawUE + rotCur.y, rigRollUE + rotCur.z)
        let camUE = rigBaseUE + mx * offCur.x + my * offCur.y + SIMD3<Float>(0, 0, offCur.z)
        let q = ueQuatFromRotator(SIMD3<Float>(mergedRot.x, mergedRot.y, 0))
        let fwUE = q.act(SIMD3<Float>(1, 0, 0))
        let eye = SIMD3<Float>(camUE.x, camUE.z, camUE.y) * 0.01
        let fw = normalize(SIMD3<Float>(fwUE.x, fwUE.z, fwUE.y))
        return (eye, fw)
    }

    func projectUE(_ ue: SIMD3<Float>, in size: CGSize) -> CGPoint? {
        guard size.width > 0, size.height > 0 else { return nil }
        let (eye, fwd) = currentEyeForwardUE()
        let p = SIMD3<Float>(ue.x, ue.z, ue.y) * 0.01
        let d = p - eye
        let z = dot(d, fwd)
        guard z > 0.02 else { return nil }
        let aspect = Float(size.width / size.height)
        let tanX = tan(fovX * Float.pi / 360)
        let tanY = tanX / aspect
        let right = normalize(cross(fwd, SIMD3<Float>(0, 1, 0)))
        let up = cross(right, fwd)
        let nx = dot(d, right) / (z * tanX)
        let ny = dot(d, up) / (z * tanY)
        return CGPoint(x: CGFloat(nx * 0.5 + 0.5) * size.width, y: CGFloat(0.5 - ny * 0.5) * size.height)
    }

    /// Screen-space hit area around the active glass (ADGSprite 30cm sprite; visible glass ~12cm × 16cm).
    func glassHitRect(in size: CGSize) -> CGRect? {
        guard glassSpawn >= 0, size.width > 0, size.height > 0 else { return nil }
        let (eye, fwd) = currentEyeForwardUE()
        let sp = glassSiteUE + SIMD3<Float>(0, 0, 10.7)
        let p = SIMD3<Float>(sp.x, sp.z, sp.y) * 0.01
        let z = dot(p - eye, fwd)
        guard z > 0.05, let c = projectUE(sp, in: size) else { return nil }
        let tanX = tan(fovX * Float.pi / 360)
        let pxPerMeter = size.width / CGFloat(2 * z * tanX)
        let hw = 0.10 * pxPerMeter * CGFloat(glassScale)
        let hh = 0.125 * pxPerMeter * CGFloat(glassScale)
        // the glass artwork fills the middle of the 1200px sprite canvas, its centre ~12.5% below the plane centre
        return CGRect(x: c.x - hw, y: c.y - hh + 0.0375 * pxPerMeter * CGFloat(glassScale), width: hw * 2, height: hh * 2)
    }

    /// Loads a straight-alpha RGBA8 PNG as an unorm RGBA8 texture (un-premultiplies CG's premultiplied buffer).
    static func loadStraightRGBA(rel: String, device: MTLDevice?) -> MTLTexture? {
        guard let dev = device,
              let res = Bundle.main.resourceURL,
              let src = CGImageSourceCreateWithURL(res.appendingPathComponent(rel) as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        let w = img.width, h = img.height
        guard w > 0, h > 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ok: Bool = buf.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info) else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        // CGContext output is premultipliedLast; the atlas shader expects straight alpha from the PNG.
        buf.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self)
            for i in stride(from: 0, to: w * h * 4, by: 4) {
                let a = Int(p[i + 3])
                if a > 0 && a < 255 {
                    p[i] = UInt8(min(255, (Int(p[i]) * 255 + a / 2) / a))
                    p[i + 1] = UInt8(min(255, (Int(p[i + 1]) * 255 + a / 2) / a))
                    p[i + 2] = UInt8(min(255, (Int(p[i + 2]) * 255 + a / 2) / a))
                }
            }
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead]
        guard let tex = dev.makeTexture(descriptor: desc) else { return nil }
        buf.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: base, bytesPerRow: w * 4)
            }
        }
        return tex
    }

    // MARK: post API

    func setDof(_ v: Float) { renderer?.setDof(v) }

    func setVignette(_ v: Float, duration: Double) {
        vignetteFrom = vignetteCur
        vignetteTarget = v
        vignetteT = 0
        vignetteDur = Float(max(0, duration))
        if vignetteDur <= 0 { vignetteCur = v }
    }

    func setDarken(_ d: Float, duration: Double) {
        darkenFrom = darkenCur
        darkenTarget = d
        darkenT = 0
        darkenDur = Float(max(0, duration))
        if darkenDur <= 0 { darkenCur = d }
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private static func smooth(_ k: Float) -> Float {
        let t = min(max(k, 0), 1)
        return t * t * (3 - 2 * t)
    }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        var dt = paused ? 0 : Float(now - lastTime)
        lastTime = now
        if dt > 0.1 { dt = 0.1 }
        elapsed += dt

        guard let renderer = renderer, let drawable = view.currentDrawable else { return }

        // camera tween
        if camDur > 0 && camT < camDur {
            camT = min(camDur, camT + dt)
            let k = Self.smooth(camT / camDur)
            offCur = offFrom + (offTo - offFrom) * k
            rotCur = rotFrom + (rotTo - rotFrom) * k
        } else if camDur > 0 {
            offCur = offTo; rotCur = rotTo; camDur = 0
        }
        // vignette/darken tweens
        if vignetteDur > 0 {
            vignetteT = min(vignetteDur, vignetteT + dt)
            vignetteCur = vignetteFrom + (vignetteTarget - vignetteFrom) * Self.smooth(vignetteT / vignetteDur)
        }
        if darkenDur > 0 {
            darkenT = min(darkenDur, darkenT + dt)
            darkenCur = darkenFrom + (darkenTarget - darkenFrom) * Self.smooth(darkenT / darkenDur)
        }

        // camera from rig + offset (UE rotation matrix M of yaw)
        let yawRad = rigYawUE * Float.pi / 180
        let mx = SIMD3<Float>(cos(yawRad), sin(yawRad), 0)
        let my = SIMD3<Float>(-sin(yawRad), cos(yawRad), 0)
        let mergedRot = SIMD3<Float>(rigPitchUE + rotCur.x, rigYawUE + rotCur.y, rigRollUE + rotCur.z)
        var camUE = rigBaseUE + mx * offCur.x + my * offCur.y + SIMD3<Float>(0, 0, offCur.z)
        let q = ueQuatFromRotator(SIMD3<Float>(mergedRot.x, mergedRot.y, 0))
        let fwUE = q.act(SIMD3<Float>(1, 0, 0))
        let eye = SIMD3<Float>(camUE.x, camUE.z, camUE.y) * 0.01
        let fw = normalize(SIMD3<Float>(fwUE.x, fwUE.z, fwUE.y))

        var state = BarDrawState()
        state.eventMode = eventMode
        state.eye = eye
        state.forward = fw
        state.fovX = fovX
        state.exposure = (eventMode ? renderer.exposureBase * renderer.eventExposureScale : renderer.exposureMain) * exposureScale
        state.time = elapsed
        state.extraVignette = vignetteCur
        state.specialEffects = Settings.shared.specialEffect
        state.darken = darkenCur
        if let d = ProcessInfo.processInfo.environment["DG_BARMODE"], let v = Int(d) { state.debugMode = v }
        if !loggedOnce {
            loggedOnce = true
            let m = "BarStage: eye=(\(eye.x),\(eye.y),\(eye.z)) fw=(\(fw.x),\(fw.y),\(fw.z)) fovX=\(fovX) drawable=\(drawable.texture.width)x\(drawable.texture.height) exposure=\(state.exposure) fam=\(state.famEnabled) fx=\(state.specialEffects ? 1 : 0)\n"
            FileHandle.standardError.write(m.data(using: .utf8)!)
            dgLog(m)
        }

        // fam move pose
        let moveScale: Float = 1
        _ = moveScale
        famMoveT += dt
        var P = famHomeUE + famMove.off
        var S: Float = 1
        if famMove.slideSec > 0 {
            let ph = famMoveT.truncatingRemainder(dividingBy: famMove.slideSec) / famMove.slideSec
            P.x += famMove.slideFrom + (famMove.slideTo - famMove.slideFrom) * ph
        }
        if famMove.nearAt >= 0 && famMoveT >= famMove.nearAt {
            P += famMove.nearOff
            S = famMove.nearScale
            if famMove.nearBy != 0 {
                P = P + (camUE - P) * famMove.nearBy
                S *= (1 - famMove.nearBy)
            }
        }
        if famVisible && !famHidden, let f = fam {
            let tex = f.texture()
            if let t = tex {
                let pos = SIMD3<Float>(P.x, P.z, P.y) * 0.01
                let dx = eye.x - pos.x, dz = eye.z - pos.z
                let yawToCam = atan2(dx, dz)
                let w = 2.816 * S, h = 1.584 * S
                var m = simd_float4x4(columns: (
                    SIMD4<Float>(w * cos(yawToCam), 0, -w * sin(yawToCam), 0),
                    SIMD4<Float>(0, h, 0, 0),
                    SIMD4<Float>(h * 0, 0, 0, 0),
                    SIMD4<Float>(pos.x, pos.y, pos.z, 1)
                ))
                // columns: X axis = Ry(yaw) * (w,0,0) = (w*cos, 0, -w*sin); Y = (0,h,0); Z = Ry(yaw)*(0,0,1) = (sin, 0, cos)
                m.columns.2 = SIMD4<Float>(sin(yawToCam), 0, cos(yawToCam), 0)
                state.famTex = t
                state.famModel = m
                state.famEnabled = true
            } else {
                state.famEnabled = false
            }
        } else {
            state.famEnabled = false
        }

        // BP_Event000_FamWave flipbook: 7x4 atlas of 512px cells, 28 frames @14fps, 2 s lifespan, 0.7 m plane
        if let wt = waveTex, waveStart >= 0 {
            var age = elapsed - waveStart + (waveLoop ? 0 : 0)
            if age < 0 { age = 0 }
            if age < waveDuration || waveLoop {
                if waveLoop { age = age.truncatingRemainder(dividingBy: waveDuration) }
                let fi = min(27, max(0, Int(age * 14)))
                let pos = SIMD3<Float>(waveSiteUE.x, waveSiteUE.z, waveSiteUE.y) * 0.01
                let dx = eye.x - pos.x, dz = eye.z - pos.z
                let yawToCam = atan2(dx, dz)
                let s = 0.7 * waveScale
                var m = simd_float4x4(columns: (
                    SIMD4<Float>(s * cos(yawToCam), 0, -s * sin(yawToCam), 0),
                    SIMD4<Float>(0, s, 0, 0),
                    SIMD4<Float>(sin(yawToCam), 0, cos(yawToCam), 0),
                    SIMD4<Float>(pos.x, pos.y, pos.z, 1)
                ))
                m.columns.2 = SIMD4<Float>(sin(yawToCam), 0, cos(yawToCam), 0)
                state.waveTex = wt
                state.waveModel = m
                state.waveFrame = Float(fi)
                state.waveEnabled = true
            } else {
                waveStart = -1
            }
        }

        // AddGlass flipbook: 30cm billboard at the counter, START -> LOOP; "?" marker (NumberSway) floats 15.4cm above.
        glassSwayT = (glassSwayT + dt * glassSwayV).truncatingRemainder(dividingBy: 1.95)
        if glassSpawn >= 0 {
            let age = max(0, elapsed - glassSpawn)
            // ADGSprite::Make(GlassAt + (0,0,10.7)): actor origin is the centre of the 30cm billboard
            let sp = glassSiteUE + SIMD3<Float>(0, 0, 10.7)
            let pos = SIMD3<Float>(sp.x, sp.z, sp.y) * 0.01
            let dx = eye.x - pos.x, dz = eye.z - pos.z
            let yawToCam = atan2(dx, dz)
            let s: Float = 0.30 * glassScale
            var m = simd_float4x4(columns: (
                SIMD4<Float>(s * cos(yawToCam), 0, -s * sin(yawToCam), 0),
                SIMD4<Float>(0, s, 0, 0),
                SIMD4<Float>(sin(yawToCam), 0, cos(yawToCam), 0),
                SIMD4<Float>(pos.x, pos.y, pos.z, 1)
            ))
            m.columns.2 = SIMD4<Float>(sin(yawToCam), 0, cos(yawToCam), 0)
            let looping = age >= 0.625
            let nums = looping ? Self.glassLoopNums : Self.glassStartNums
            let ends = looping ? Self.glassLoopEnds : Self.glassStartEnds
            let ta = looping ? (age - 0.625).truncatingRemainder(dividingBy: 0.48) : age
            var fi = 0
            while fi < ends.count - 1 && ta >= ends[fi] { fi += 1 }
            let rel = "t_glass_a_typea_\(looping ? "loop" : "start")_\(nums[fi])"
            if let gt = glassTexture(rel) {
                state.glasses.append(BarGlassDraw(tex: gt, model: m, tint: SIMD4<Float>(1, 1, 1, 1)))
            }
            // marker position from DGMatch NumberSway (Glass + (L, 2+L, 10+L) + Rt*(0,0,5.4*scale))
            let L = Self.glassSway(glassSwayT)
            let pr = Self.glassSwayTurn(glassSwayT) * Float.pi / 180
            let offR = SIMD3<Float>(5.4 * glassScale * sin(pr), 0, 5.4 * glassScale * cos(pr))
            let markerUE = glassSiteUE + SIMD3<Float>(0, 0, 10.7) + SIMD3<Float>(L, 2 + L, 10 + L) + offR
            if let mk = glassMarker {
                if let pt = projectUE(markerUE, in: bounds.size) {
                    mk.center = pt
                    mk.isHidden = false
                } else {
                    mk.isHidden = true
                }
            }
        }

        renderer.draw(state: state, drawable: drawable, drawableSize: view.drawableSize)
        _ = started
    }
}

// MARK: - FamAnim.json access

struct FamAnimInfo {
    var movie: String?
    var loop: Bool = false
    var off: [Float]?
    var slide: [Float]?
    var near: [Float]?
    var script: String?
}

final class FamAnimDB {
    static let shared = FamAnimDB()
    private var anims: [String: FamAnimInfo] = [:]
    private var chooseMap: [String: [JObj]] = [:]
    private var looseMovieCache: [String: String] = [:] // normalized lowercase suffix -> movie path

    private init() {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("data/FamAnim.json"),
              let d = try? Data(contentsOf: url),
              let root = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        if let arr = root["anims"] as? [String: Any] {
            for (k, v) in arr {
                guard let o = v as? [String: Any] else { continue }
                var info = FamAnimInfo()
                info.movie = o["movie"] as? String
                info.loop = (o["loop"] as? NSNumber)?.boolValue ?? false
                info.off = (o["off"] as? [Any])?.compactMap { ($0 as? NSNumber)?.floatValue }
                info.slide = (o["slide"] as? [Any])?.compactMap { ($0 as? NSNumber)?.floatValue }
                info.near = (o["near"] as? [Any])?.compactMap { ($0 as? NSNumber)?.floatValue }
                info.script = o["script"] as? String
                anims[k] = info
            }
        }
        if let ch = root["choose"] as? [String: Any] {
            for (k, v) in ch {
                if let arr = v as? [[String: Any]] { chooseMap[k] = arr }
            }
        }
    }

    func anim(_ name: String) -> FamAnimInfo? { anims[name] }

    /// C++ UDGDirector::ChooseFam: pick the anim row for the current level (event: level 1, ten -1, f_alc from G).
    func choose(_ what: String, level: Int, fAlc: Float = 0) -> String? {
        guard let list = chooseMap[what] else { return nil }
        var ok: [JObj] = []
        for o in list {
            if let lv = (o["level"] as? NSNumber)?.floatValue, lv != 0, Int(lv) != level { continue }
            let ten = (o["ten"] as? NSNumber)?.intValue ?? -1
            if ten >= 0 && ten != 0 { continue } // ch_l4 is false in the event
            if let alc = o["alc"] as? [Any], alc.count == 2 {
                if let a = (alc[0] as? NSNumber)?.floatValue, fAlc < a { continue }
                if let b = (alc[1] as? NSNumber)?.floatValue, fAlc > b { continue }
            }
            ok.append(o)
        }
        if ok.isEmpty { ok = list }
        // C++ picks one at random when several rows match; all rows for the same key share frames in the event.
        return (ok.first?["anim"] as? String) ?? (list.first?["anim"] as? String)
    }

    /// Finds an animation whose movie basename contains the normalized suffix (e.g. "STANDBY_A_TYPEA_02").
    func animByMovieSuffix(_ suffix: String) -> (String, FamAnimInfo)? {
        let s = suffix.uppercased()
        for (k, v) in anims {
            guard let m = v.movie else { continue }
            if m.uppercased().contains(s) { return (k, v) }
        }
        return nil
    }
}
