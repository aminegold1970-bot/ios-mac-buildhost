import Foundation
import Metal
import MetalKit
import simd

// MARK: - sim debug log

func dgLog(_ s: String) {
    NSLog("DGLOG %@", s.trimmingCharacters(in: .newlines))
    let p = NSTemporaryDirectory() + "dg.log"
    if !FileManager.default.fileExists(atPath: p) { FileManager.default.createFile(atPath: p, contents: nil) }
    if let h = FileHandle(forWritingAtPath: p) {
        h.seekToEndOfFile()
        h.write(s.data(using: .utf8)!)
        h.closeFile()
    }
}

// MARK: - Uniform layouts (must match BarShaders)

struct BarFrameU {
    var viewProj: simd_float4x4 = matrix_identity_float4x4
    var invViewProj: simd_float4x4 = matrix_identity_float4x4
    var cameraPos: SIMD4<Float> = SIMD4<Float>(0, 1.7, 0.4, 0.04)
    var fogColor: SIMD4<Float> = SIMD4<Float>(1.86, 1.63, 1.79, 0.012)
    var fogParams: SIMD4<Float> = SIMD4<Float>(0.12, 0.0, 0.75, 0.0)
    var ambient: SIMD4<Float> = SIMD4<Float>(0.02, 0.02, 0.028, 0.35)
    var misc: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 0)
    var shadowVP0: simd_float4x4 = matrix_identity_float4x4
    var shadowVP1: simd_float4x4 = matrix_identity_float4x4
    var shadowVP2: simd_float4x4 = matrix_identity_float4x4
    var shadowVP3: simd_float4x4 = matrix_identity_float4x4
    var shadowMisc: SIMD4<Float> = SIMD4<Float>(0, 1.0 / 2048.0, 0.012, 0.00002)
}

struct BarLightU {
    var pos: SIMD4<Float> = .zero
    var dir: SIMD4<Float> = .zero
    var color: SIMD4<Float> = .zero
    var spot: SIMD4<Float> = .zero
}

struct BarObjectU {
    var model: simd_float4x4 = matrix_identity_float4x4
    var normalMat: simd_float4x4 = matrix_identity_float4x4
    var tint: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    var params0: SIMD4<Float> = SIMD4<Float>(-1, -1, 1, 0)
    var params1: SIMD4<Float> = SIMD4<Float>(1, 1, 0, 0)
    var emissiveColor: SIMD4<Float> = .zero
    var uv: SIMD4<Float> = SIMD4<Float>(1, 1, 0, 0)
}

struct BarFamFrameU {
    var viewProj: simd_float4x4 = matrix_identity_float4x4
    var params: SIMD4<Float> = .zero
}

struct BarFamObjectU {
    var model: simd_float4x4 = matrix_identity_float4x4
    var tint: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
    var key: SIMD4<Float> = SIMD4<Float>(0.06, 0.35, 0, 1)
}

struct BarPostU {
    var p0: SIMD4<Float> = SIMD4<Float>(0.2, 1.0, 0.5, 0.1)
    var p1: SIMD4<Float> = SIMD4<Float>(0.4, 1.1, 0.8, -0.01)
    var p2: SIMD4<Float> = SIMD4<Float>(1.1, 0.75, 1.15, 0.2)
    var p3: SIMD4<Float> = SIMD4<Float>(0, 0, 0, 1.0)
}

// MARK: - Material

final class BarMaterial {
    var name: String = ""
    var base: MTLTexture?
    var normal: MTLTexture?
    var maps: MTLTexture?
    var emis: MTLTexture?
    var tint = SIMD4<Float>(1, 1, 1, 1)
    var roughOverride: Float = -1
    var metalOverride: Float = -1
    var spec: Float = 1
    var normalScale: Float = 1
    var aoStrength: Float = 1
    var roughBias: Float = 0
    var emissive = SIMD3<Float>(0, 0, 0)
    var emissiveStrength: Float = 0
    var flags: UInt32 = 0
    var noCull = false
    var additive = false
    var unlit = false
    var uvScale = SIMD2<Float>(1, 1)
    var uvOffset = SIMD2<Float>(0, 0)
    var origResolved = false
}

struct BarDrawable {
    var model: simd_float4x4
    var normalMat: simd_float4x4
    var vb: MTLBuffer
    var vcount: Int
    var ib: MTLBuffer
    var icount: Int
    var mat: BarMaterial
    var actor: String
    var order: Int
}

struct BarGlassDraw {
    var tex: MTLTexture
    var model: simd_float4x4
    var tint: SIMD4<Float> = SIMD4<Float>(1, 1, 1, 1)
}

struct BarDrawState {
    var eye = SIMD3<Float>(0, 1.7, 0.4)
    var forward = SIMD3<Float>(0, 0, -1)
    var aspect: Float = 16.0 / 9.0
    var fovX: Float = 69
    var exposure: Float = 0.0369
    var extraVignette: Float = 0
    var specialEffects = true
    var darken: Float = 0
    var time: Float = 0
    var famTex: MTLTexture?
    var famModel: simd_float4x4?
    var famAlpha: Float = 1
    var waveTex: MTLTexture?
    var waveModel: simd_float4x4?
    var waveFrame: Float = 0
    var waveEnabled = false
    var glasses: [BarGlassDraw] = []
    var fogDensity: Float? = nil
    var ambient = SIMD3<Float>(0.02, 0.021, 0.03)
    var ambientSpec: Float = 0.35
    var showBoard = true
    var famEnabled = true
    var debugMode: Int = 0
    var eventMode: Bool = true
}

// MARK: - Renderer

final class BarRenderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let packDir: URL
    let layout: BarLayoutData
    let assets: BarAssetsData
    let meta: [String: Any]
    let texStore: BarTextureStore

    private var meshCache: [String: BarMesh?] = [:]
    private var matCache: [String: BarMaterial] = [:]
    private(set) var drawables: [BarDrawable] = []
    private(set) var drawablesEvent: [BarDrawable] = []
    private(set) var drawablesMain: [BarDrawable] = []
    private var lightsEventCache: [BarLightU] = []
    private var lightsMainCache: [BarLightU] = []
    private var lightDefsEvent: [BarLightDef] = []
    private var lightDefsMain: [BarLightDef] = []
    private(set) var famPrim: BarPrim?
    private var metaParams: [String: Any] = [:]
    private var origMats: [String: [String: Any]] = [:]
    private var origByLeaf: [String: [String: Any]] = [:]
    private var origMeshSlots: [String: [[String]]] = [:]
    private var origActorOverrides: [String: [Any]] = [:]
    private var origMatUsed = 0
    private var fanMatUsed = 0

    var whiteTex: MTLTexture!
    private var blackTex: MTLTexture!
    private var zeroTex: MTLTexture!
    private var flatNormalTex: MTLTexture!
    private var defaultMapsTex: MTLTexture!

    // pipelines
    private var pOpaqueCull: MTLRenderPipelineState!
    private var pShadow: MTLRenderPipelineState!
    private var pAddCull: MTLRenderPipelineState!
    private var pAlphaCull: MTLRenderPipelineState!
    private var pFam: MTLRenderPipelineState!
    private var pDofDown: MTLRenderPipelineState!
    private var pDofBlur: MTLRenderPipelineState!
    private var pCombine: MTLRenderPipelineState!
    private var pBright: MTLRenderPipelineState!
    private var pBlur: MTLRenderPipelineState!
    private var pPost: MTLRenderPipelineState!

    // targets
    private var msaaColor: MTLTexture?
    private var msaaDepth: MTLTexture?
    private var sceneDepth: MTLTexture?
    private var sceneLinear: MTLTexture?
    private var famLinear: MTLTexture?
    private var combined: MTLTexture?
    private var dofA: MTLTexture?
    private var dofB: MTLTexture?
    private var bloomA: MTLTexture?
    private var bloomB: MTLTexture?
    private var targetW = 0, targetH = 0
    private var shadowAtlas: MTLTexture?
    private let shadowAtlasSize = 2048
    private let shadowTileSize = 1024
    private var shadowEnabled = true
    private var shadowNormalBias: Float = 0.012
    private var lightMult: [String: Float] = [:]
    private var shadowDepthBias: Float = 0.00002
    private var evShadowNames: [String] = ["SpotLight_25", "SpotLight_23", "SpotLight_26", "SpotLight_29"]
    private var mgShadowNames: [String] = ["SpotLight_3", "SpotLight_1", "DirectionalLight_0"]

    // tuning (overridable with DG_* env for iteration in the simulator)
    private(set) var lightScale: Float = 1.0
    private(set) var eventLightScale: Float = 0.35
    private(set) var mainLightScale: Float = 0.02
    private(set) var ambientScale: Float = 1.0
    private(set) var dofAmount: Float = 1.0
    private(set) var satMul: Float = 1.0
    private(set) var ambientTint = SIMD3<Float>(1, 1, 1)
    private(set) var fogDensity: Float = 0.012
    private(set) var fogColorScale: Float = 1.0
    private(set) var grainScale: Float = 1.0
    // original MI_LightShaftCone_Event000 parameters: EdgePower 2.5, BottomFade 2.5, TopFade 33.333% of 4.2 m
    private(set) var coneEdgePower: Float = 2.5
    private(set) var coneBottomFade: Float = 0.25
    private(set) var coneTopFade: Float = 1.4
    private(set) var coneBoost: Float = 5.0
    private(set) var bottleBoost: Float = 20.0
    private(set) var evGlowScale: Float = 0.55
    private(set) var evBottleCardScale: Float = 0.7
    private(set) var wallBoost: Float = 0.3
    private(set) var evBottleBoost: Float = 20.0
    var eventExposureScale: Float = 1.8
    // EV fill lights (all Event000 spots except SpotLight_25 pool) use the legacy non-inverse-square
    // falloff: inverse-square at the corridor distances drops them ~4x and turns the walk black
    // (sim default went nearly black 2026-12-22; DG_LEGACY=1 restored the matched look).
    var legacyEvLights = true
    var famDimMG: Float = 0.84
    var backPaleMG: Float = 0.55
    var evSpot22Scale: Float = 1.0
    var evSpot23Scale: Float = 1.0

    func setDof(_ v: Float) { dofAmount = v }

    // post-process settings from bar_meta eventPP (Event000) and layout pp (MainGame)
    private var pp = BarPostU()
    private var ppMain = BarPostU()
    private var layoutPP: [[String: Any]] = []
    private(set) var exposureMain: Float = 0.0260417

    static func make(device: MTLDevice, resources: URL) -> BarRenderer? {
        let barDir = resources.appendingPathComponent("bar")
        guard let layout = BarLayoutData.load(from: barDir),
              let assets = BarAssetsData.load(from: barDir),
              let renderer = try? BarRenderer(device: device, packDir: barDir.appendingPathComponent("pack"), layout: layout, assets: assets) else { return nil }
        return renderer
    }

    init(device: MTLDevice, packDir: URL, layout: BarLayoutData, assets: BarAssetsData) throws {
        self.device = device
        self.queue = device.makeCommandQueue()!
        self.packDir = packDir
        self.layout = layout
        self.assets = assets
        let barDir = packDir.deletingLastPathComponent()
        if let d = try? Data(contentsOf: barDir.appendingPathComponent("bar_meta.json")),
           let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            self.meta = j
        } else { self.meta = [:] }
        if let d = try? Data(contentsOf: barDir.appendingPathComponent("bar_material_params.json")),
           let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            self.metaParams = j
        }
        if let d = try? Data(contentsOf: barDir.appendingPathComponent("bar_layout.json")),
           let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
           let arr = j["pp"] as? [[String: Any]] {
            self.layoutPP = arr
        }
        if let d = try? Data(contentsOf: barDir.appendingPathComponent("bar_orig_mats.json")),
           let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            self.origMats = j["materials"] as? [String: [String: Any]] ?? [:]
            self.origMeshSlots = j["meshSlots"] as? [String: [[String]]] ?? [:]
            self.origActorOverrides = j["actorOverrides"] as? [String: [Any]] ?? [:]
            for (k, v) in self.origMats {
                if let leaf = k.split(separator: "/").last.map(String.init) {
                    self.origByLeaf[leaf] = v
                }
            }
        }
        self.texStore = BarTextureStore(device: device, packDir: packDir)
        let env = ProcessInfo.processInfo.environment
        if let v = env["DG_LIGHT"], let f = Float(v) { lightScale = f; eventLightScale = f; mainLightScale = f }
        if let v = env["DG_EVLIGHT"], let f = Float(v) { eventLightScale = f }
        if let v = env["DG_MGLIGHT"], let f = Float(v) { mainLightScale = f }
        if let v = env["DG_CONEE"], let f = Float(v) { coneEdgePower = f }
        if let v = env["DG_CONEB"], let f = Float(v) { coneBottomFade = f }
        if let v = env["DG_CONET"], let f = Float(v) { coneTopFade = f }
        if let v = env["DG_CONEO"], let f = Float(v) { coneBoost = f }
        if let v = env["DG_BOTTLEI"], let f = Float(v) { bottleBoost = f }
        if let v = env["DG_WALLB"], let f = Float(v) { wallBoost = f }
        if let v = env["DG_EVBOTTLE"], let f = Float(v) { evBottleBoost = f }
        if let v = env["DG_EVGLOW"], let f = Float(v) { evGlowScale = f }
        if let v = env["DG_EVCARD"], let f = Float(v) { evBottleCardScale = f }
        if let v = env["DG_AMB"], let f = Float(v) { ambientScale = f }
        if let v = env["DG_DOF"], let f = Float(v) { dofAmount = f }
        if let v = env["DG_SAT"], let f = Float(v) { satMul = f }
        if let v = env["DG_FOGD"], let f = Float(v) { fogDensity = f }
        if let v = env["DG_FOGC"], let f = Float(v) { fogColorScale = f }
        if let v = env["DG_GRAIN"], let f = Float(v) { grainScale = f }
        if env["DG_LEGACY"] != nil { legacyEvLights = true }
        if env["DG_NOSHADOW"] != nil { shadowEnabled = false }
        if let v = env["DG_SHNB"], let f = Float(v) { shadowNormalBias = f }
        if let v = env["DG_SHDB"], let f = Float(v) { shadowDepthBias = f }
        if let v = env["DG_SHLIGHTS"] { let parts = v.split(separator: ",").map(String.init); if !parts.isEmpty { evShadowNames = parts; mgShadowNames = parts } }
        if let v = env["DG_SHMGLIGHTS"] { let parts = v.split(separator: ",").map(String.init); if !parts.isEmpty { mgShadowNames = parts } }
        if let v = env["DG_LMULT"] {
            for part in v.split(separator: ",") {
                let kv = part.split(separator: "=")
                if kv.count == 2, let f = Float(kv[1]) { lightMult[String(kv[0])] = f }
            }
        }
        if let v = env["DG_FAMDIM"], let f = Float(v) { famDimMG = f }
        if let v = env["DG_BPALE"], let f = Float(v) { backPaleMG = f }
        if let v = env["DG_S22"], let f = Float(v) { evSpot22Scale = f }
        if let v = env["DG_S23"], let f = Float(v) { evSpot23Scale = f }
        if let v = env["DG_AMBCOL"] {
            let p = v.split(separator: ",").compactMap { Float($0) }
            if p.count >= 3 { ambientTint = SIMD3<Float>(p[0], p[1], p[2]) }
        }
        makeFallbackTextures()
        try makePipelines()
        parsePostSettings()
        parseMainPost()
        dgLog("BarPost: exposureBase=\(exposureBase) exposureMain=\(exposureMain) pp=(\(pp.p0)|\(pp.p1)|\(pp.p2)) ppMain=(\(ppMain.p0)|\(ppMain.p1)|\(ppMain.p2))\n")
        buildScene()
        let evL = collectLights(eventMode: true)
        lightsEventCache = evL.lights; lightDefsEvent = evL.defs
        let mgL = collectLights(eventMode: false)
        lightsMainCache = mgL.lights; lightDefsMain = mgL.defs
        let withBase = matCache.values.filter { $0.base != nil && $0.base !== whiteTex }.count
        let withNormal = matCache.values.filter { $0.normal != nil }.count
        let withMaps = matCache.values.filter { $0.maps != nil }.count
        let msg = "BarRenderer: actors=\(layout.actors.count) evVisible=\(layout.actors.filter { actorVisibleInEvent($0) }.count) mgVisible=\(layout.actors.filter { actorVisibleInMain($0) }.count) drawablesEv=\(drawablesEvent.count) drawablesMg=\(drawablesMain.count) meshFails=\(meshFailCount) mats=\(matCache.count) baseTex=\(withBase) normalTex=\(withNormal) mapsTex=\(withMaps) evLights=\(lightsEventCache.count) mgLights=\(lightsMainCache.count) exposureBase=\(exposureBase) origMats=\(origMats.count) origUsed=\(origMatUsed) fanUsed=\(fanMatUsed)\n"
        FileHandle.standardError.write(msg.data(using: .utf8)!)
        dgLog(msg)
        for (tag, lt) in [("EV", lightsEventCache), ("MG", lightsMainCache)] {
            for l in lt {
                let m = "Light[\(tag)]: type=\(l.pos.w) pos=(\(l.pos.x),\(l.pos.y),\(l.pos.z)) dir=(\(l.dir.x),\(l.dir.y),\(l.dir.z)) colW=\(l.color.w) spot=(\(l.spot.x),\(l.spot.y),\(l.spot.z),\(l.spot.w)) attR=\(l.dir.w)\n"
                FileHandle.standardError.write(m.data(using: .utf8)!)
                dgLog(m)
            }
        }
        var counts: [String: Int] = [:]
        for d in drawablesEvent { counts[d.mat.name, default: 0] += 1 }
        for (nm, c) in counts.sorted(by: { $0.key < $1.key }) {
            if let m = matCache[nm] {
                dgLog("MAT \(c)x \(nm) orig=\(m.origResolved) tint=\(m.tint) flags=\(m.flags) rough=\(m.roughOverride) metal=\(m.metalOverride) base=\(m.base != nil) nrm=\(m.normal != nil) maps=\(m.maps != nil) emis=\(m.emissive) es=\(m.emissiveStrength)\n")
            }
        }
    }
    private var meshFailCount = 0

    // MARK: fallback textures

    private func makeTex(_ px: [UInt8], _ w: Int, _ h: Int, _ fmt: MTLPixelFormat) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
        d.usage = [.shaderRead]
        let t = device.makeTexture(descriptor: d)!
        px.withUnsafeBytes { raw in
            t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: raw.baseAddress!, bytesPerRow: w * 4)
        }
        return t
    }

    private func makeFallbackTextures() {
        whiteTex = makeTex([255, 255, 255, 255], 1, 1, .rgba8Unorm)
        blackTex = makeTex([0, 0, 0, 255], 1, 1, .rgba8Unorm)
        zeroTex = makeTex([0, 0, 0, 0], 1, 1, .rgba8Unorm)
        flatNormalTex = makeTex([128, 128, 255, 255], 1, 1, .rgba8Unorm)
        defaultMapsTex = makeTex([255, 128, 0, 255], 1, 1, .rgba8Unorm)
    }

    // MARK: pipelines

    private func makePipelines() throws {
        let lib = try device.makeLibrary(source: BarShaders.scene, options: nil)
        let postLib = try device.makeLibrary(source: BarShaders.post, options: nil)

        func scenePipeline(additive: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "bar_vertex")
            d.fragmentFunction = lib.makeFunction(name: "bar_fragment")
            let v = MTLVertexDescriptor()
            v.attributes[0].format = .float3; v.attributes[0].offset = 0; v.attributes[0].bufferIndex = 0
            v.attributes[1].format = .float3; v.attributes[1].offset = 12; v.attributes[1].bufferIndex = 0
            v.attributes[2].format = .float2; v.attributes[2].offset = 24; v.attributes[2].bufferIndex = 0
            v.layouts[0].stride = 32
            d.vertexDescriptor = v
            let c = d.colorAttachments[0]!
            c.pixelFormat = .rgba16Float
            c.isBlendingEnabled = true
            if additive {
                c.rgbBlendOperation = .add
                c.alphaBlendOperation = .add
                c.sourceRGBBlendFactor = .one
                c.destinationRGBBlendFactor = .one
                c.sourceAlphaBlendFactor = .one
                c.destinationAlphaBlendFactor = .one
            } else {
                c.rgbBlendOperation = .add
                c.alphaBlendOperation = .add
                c.sourceRGBBlendFactor = .sourceAlpha
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .one
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = 4
            return try device.makeRenderPipelineState(descriptor: d)
        }

        pOpaqueCull = try scenePipeline(additive: false)
        pAddCull = try scenePipeline(additive: true)
        pAlphaCull = try scenePipeline(additive: false)
        do {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "bar_vertex")
            d.fragmentFunction = lib.makeFunction(name: "shadow_frag")
            let v = MTLVertexDescriptor()
            v.attributes[0].format = .float3; v.attributes[0].offset = 0; v.attributes[0].bufferIndex = 0
            v.attributes[1].format = .float3; v.attributes[1].offset = 12; v.attributes[1].bufferIndex = 0
            v.attributes[2].format = .float2; v.attributes[2].offset = 24; v.attributes[2].bufferIndex = 0
            v.layouts[0].stride = 32
            d.vertexDescriptor = v
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = 1
            pShadow = try device.makeRenderPipelineState(descriptor: d)
        }

        func postPipeline(_ name: String, _ fmt: MTLPixelFormat) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = postLib.makeFunction(name: "fs_vertex")
            d.fragmentFunction = postLib.makeFunction(name: name)
            d.colorAttachments[0].pixelFormat = fmt
            return try device.makeRenderPipelineState(descriptor: d)
        }
        pBright = try postPipeline("bright_frag", .rgba16Float)
        pBlur = try postPipeline("blur_frag", .rgba16Float)
        pDofDown = try postPipeline("dof_down_frag", .rgba16Float)
        pDofBlur = try postPipeline("dof_blur_frag", .rgba16Float)
        pCombine = try postPipeline("combine_frag", .rgba16Float)
        pPost = try postPipeline("post_frag", .bgra8Unorm)

        let famLib = try device.makeLibrary(source: BarShaders.fam, options: nil)
        do {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = famLib.makeFunction(name: "fam_vertex")
            d.fragmentFunction = famLib.makeFunction(name: "fam_fragment")
            let v = MTLVertexDescriptor()
            v.attributes[0].format = .float3; v.attributes[0].offset = 0; v.attributes[0].bufferIndex = 0
            v.attributes[1].format = .float3; v.attributes[1].offset = 12; v.attributes[1].bufferIndex = 0
            v.attributes[2].format = .float2; v.attributes[2].offset = 24; v.attributes[2].bufferIndex = 0
            v.layouts[0].stride = 32
            d.vertexDescriptor = v
            let c = d.colorAttachments[0]!
            c.pixelFormat = .bgra8Unorm
            c.isBlendingEnabled = true
            c.rgbBlendOperation = .add
            c.alphaBlendOperation = .add
            c.sourceRGBBlendFactor = .one
            c.destinationRGBBlendFactor = .oneMinusSourceAlpha
            c.sourceAlphaBlendFactor = .one
            c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            d.depthAttachmentPixelFormat = .depth32Float
            pFam = try device.makeRenderPipelineState(descriptor: d)
        }
    }

    // MARK: post settings

    private func postColor(_ v: Any?, _ def: Float) -> Float {
        guard let d = v as? [String: Any] else { return def }
        return barNum(d["X"], def)
    }

    private func parsePostSettings() {
        var settings: [String: Any] = [:]
        if let arr = meta["eventPP"] as? [[String: Any]], let first = arr.first, let s = first["settings"] as? [String: Any] {
            settings = s
        }
        let sat = postColor(settings["ColorSaturation"], 0.4)
        let contrast = postColor(settings["ColorContrast"], 1.1)
        let gamma = postColor(settings["ColorGamma"], 0.8)
        let offset = postColor(settings["ColorOffset"], -0.01)
        let midContrast = postColor(settings["ColorContrastMidtones"], 1.1)
        let gainShadows = postColor(settings["ColorGainShadows"], 0.75)
        let gammaShadows = postColor(settings["ColorGammaShadows"], 1.15)
        let blueCorr = barNum(settings["BlueCorrection"], 0.2)
        let bloom = barNum(settings["BloomIntensity"], 0.2)
        let vignette = barNum(settings["VignetteIntensity"], 0.5)
        let grain = barNum(settings["FilmGrainIntensity"], 0.1)
        pp.p0 = SIMD4<Float>(bloom, 1.0, vignette, grain * grainScale)
        pp.p1 = SIMD4<Float>(sat * satMul, contrast, gamma, offset)
        pp.p2 = SIMD4<Float>(midContrast, gainShadows, gammaShadows, blueCorr)
        pp.p3 = SIMD4<Float>(0, 0, 0, 1.0)

        // exposure from AutoExposureMinBrightness(5) / bias(0.5)
        let evMin = barNum(settings["AutoExposureMinBrightness"], 5)
        let bias = barNum(settings["AutoExposureBias"], 0.5)
        exposureBase = 1.0 / (1.2 * pow(2.0, evMin - bias))
    }
    private(set) var exposureBase: Float = 0.0369

    /// MainGame post-process: layout pp volume tagged L.Light_MainGame (enabled). It overrides only Bloom (.2)
    /// and exposure (EV 5 fixed, bias 0); the Event000 grading keys are not in this volume, so UE defaults apply
    /// (neutral grade, vignette .4, no film grain). M_DG_Look_L1 is a post material we approximate with neutral grade.
    private func parseMainPost() {
        var settings: [String: Any] = [:]
        for v in layoutPP {
            let tags = (v["tags"] as? [Any] ?? []).compactMap { $0 as? String }
            if ((v["enabled"] as? NSNumber)?.boolValue ?? false), tags.contains(where: { $0.contains("Light_MainGame") }),
               let s = v["settings"] as? [String: Any] {
                settings.merge(s) { a, b in b }
            }
        }
        let sat = postColor(settings["ColorSaturation"], 1.0)
        let contrast = postColor(settings["ColorContrast"], 1.0)
        let gamma = postColor(settings["ColorGamma"], 1.0)
        let offset = postColor(settings["ColorOffset"], 0.0)
        let midContrast = postColor(settings["ColorContrastMidtones"], 1.0)
        let gainShadows = postColor(settings["ColorGainShadows"], 1.0)
        let gammaShadows = postColor(settings["ColorGammaShadows"], 1.0)
        let blueCorr = barNum(settings["BlueCorrection"], 0.0)
        let bloom = barNum(settings["BloomIntensity"], 0.2)
        let vignette = barNum(settings["VignetteIntensity"], 0.4)
        let grain = barNum(settings["FilmGrainIntensity"], 0.0)
        ppMain.p0 = SIMD4<Float>(bloom, 1.0, vignette, grain * grainScale)
        ppMain.p1 = SIMD4<Float>(sat * satMul, contrast, gamma, offset)
        ppMain.p2 = SIMD4<Float>(midContrast, gainShadows, gammaShadows, blueCorr)
        ppMain.p3 = SIMD4<Float>(0, 0, 0, 1.0)
        let evMin = barNum(settings["AutoExposureMinBrightness"], 5)
        let bias = barNum(settings["AutoExposureBias"], 0.0)
        exposureMain = 1.0 / (1.2 * pow(2.0, evMin - bias))
    }
    private func activePP(_ eventMode: Bool) -> BarPostU { eventMode ? pp : ppMain }

    // MARK: material resolution

    private func paramTable(_ fullName: String, _ leaf: String) -> [String: Any] {
        if let p = metaParams[fullName] as? [String: Any] { return p }
        if let p = metaParams[leaf] as? [String: Any] { return p }
        return [:]
    }

    /// Fallback looks for effect/UI materials whose original packages are still being recovered.
    private static let effectDefaults: [String: [String: Any]] = [
        "MI_BottleLight_Event000": ["additive": true, "unlit": true, "baseColor": [1.0, 0.24, 0.62], "intensity": 1.8],
        "M_DG_Cone": ["additive": true, "unlit": true, "baseColor": [1.0, 0.88, 0.74], "intensity": 0.30],
        "MI_SpotSource_Event000": ["additive": true, "unlit": true, "baseColor": [1.0, 0.92, 0.82], "intensity": 4.0],
        "MI_SPECIALART_000": ["unlit": true, "baseColor": [0.30, 0.26, 0.32], "intensity": 1.0],
        "MI_SPECIALART_010": ["unlit": true, "baseColor": [0.30, 0.26, 0.32], "intensity": 1.0],
        "MI_SPECIALART_020": ["unlit": true, "baseColor": [0.30, 0.26, 0.32], "intensity": 1.0],
        "Black": ["unlit": true, "baseColor": [0.002, 0.002, 0.002], "intensity": 1.0],
        "M_DG_Eye": ["unlit": true, "baseColor": [0.55, 0.62, 0.70], "intensity": 1.0],
        "MI_Ice": ["baseColor": [0.55, 0.65, 0.72], "roughness": 0.08, "metallic": 0.0]
    ]

    private func vec3Any(_ v: Any?, _ def: SIMD3<Float>) -> SIMD3<Float> {
        guard let a = v as? [Any], a.count >= 3 else { return def }
        return SIMD3<Float>(barNum(a[0]), barNum(a[1]), barNum(a[2]))
    }

    private func applyOrigMaterial(_ m: BarMaterial, _ def: [String: Any]) {
        m.origResolved = true
        if let tex = def["tex"] as? [String: Any] {
            if let f = tex["Base"] as? String, let t = texStore.texture(f) { m.base = t }
            if let f = tex["Normal"] as? String, let t = texStore.texture(f) { m.normal = t }
            if let f = tex["Maps"] as? String, let t = texStore.texture(f) { m.maps = t }
            if let f = tex["Emissive"] as? String, let t = texStore.texture(f) { m.emis = t }
        }
        if let b = def["baseSRGB"] as? Bool, b { m.flags |= 1 }
        if let a = def["tint"] as? [Any], a.count >= 3 {
            let al = a.count > 3 ? barNum(a[3], 1) : 1
            m.tint = SIMD4<Float>(barNum(a[0], 1), barNum(a[1], 1), barNum(a[2], 1), al)
        }
        if let v = def["roughness"] { m.roughOverride = barNum(v, -1) }
        if let v = def["metallic"] { m.metalOverride = barNum(v, -1) }
        if let v = def["specular"] { m.spec = barNum(v, 1) }
        if let v = def["normalScale"] { m.normalScale = barNum(v, 1) }
        if let v = def["ao"] { m.aoStrength = barNum(v, 1) }
        if let v = def["roughBias"] { m.roughBias = barNum(v, 0) }
        if let e = def["emissive"] as? [Any], e.count >= 3 {
            m.emissive = SIMD3<Float>(barNum(e[0]), barNum(e[1]), barNum(e[2]))
            m.emissiveStrength = barNum(def["emissiveStrength"], 1)
        }
        if let b = def["unlit"] as? Bool, b { m.unlit = true }
        if let b = def["additive"] as? Bool, b { m.additive = true }
        if let b = def["noCull"] as? Bool, b { m.noCull = true }
        if let b = def["intensity"] {
            let inten = barNum(b, 1)
            if m.unlit {
                m.tint = SIMD4<Float>(m.tint.x * inten, m.tint.y * inten, m.tint.z * inten, m.tint.w)
            } else {
                m.emissiveStrength = inten
            }
        }
        if m.unlit {
            m.flags |= 4
            if m.base == nil { m.base = whiteTex; m.flags &= ~1 }
        } else if m.base == nil {
            // solid-tint original materials (dice, candles, etc.): white base so the tint shows
            m.base = whiteTex
            m.flags &= ~1
        }
        if m.additive {
            m.flags |= 2
            if m.emissiveStrength <= 0 { m.emissiveStrength = 1 }
        }
        if m.noCull { m.flags |= 16 }
        // Event000 backlit bottle planes / spot lantern: brighten the unlit tint so they read as glowing
        if m.unlit {
            let leaf = m.name.split(separator: "/").last.map(String.init) ?? m.name
            // WallGlow light panels (bottlelight_Inst): two-sided unlit planes behind the bottle shelves.
            // DGMatch.cpp WallGlow: dynamic MIDs get vector param Param = (68.330666, 16.63703, 43.608406) * K
            // (K=1 steady outside Match), which drives the pink glow tint. Alpha stays .46087.
            if leaf.hasPrefix("bottlelight_Inst") {
                m.noCull = true; m.flags |= 16
                m.tint = SIMD4<Float>(68.330666 * wallBoost, 16.63703 * wallBoost, 43.608406 * wallBoost, 0.46087)
            }
            if leaf == "MI_BottleLight_Event000" {
                m.tint = SIMD4<Float>(m.tint.x * evBottleBoost, m.tint.y * evBottleBoost, m.tint.z * evBottleBoost, 1.0)
                m.additive = true
                m.emissiveStrength = 1.0
                m.noCull = true; m.flags |= 16 | 2
            } else if leaf == "MI_SpotSource_Event000" {
                m.tint = SIMD4<Float>(m.tint.x * 3.0, m.tint.y * 3.0, m.tint.z * 3.0, m.tint.w)
            }
            if leaf == "MI_LightShaftCone_Event000" || leaf == "M_LightShaftCone" {
                // Original M_LightShaftCone: additive unlit, two-sided, linear color (1, .745, .552),
                // Opacity 0.24, EdgePower 2.5, BottomFade 2.5 cm, TopFade 33.333 cm, Height 420 cm.
                m.tint = SIMD4<Float>(1.0, 0.745, 0.552, 1.0)
                m.emissiveStrength = 0.24 * coneBoost
                m.additive = true
                m.noCull = true
                m.flags |= 2 | 16 | 32
            }
        }
    }

    private func resolveMaterial(_ path: String?) -> BarMaterial {
        guard let p = path, !p.isEmpty else { return defaultMaterial() }
        if let m = matCache[p] { return m }
        let leaf = p.split(separator: "/").last.map(String.init) ?? p
        let m = BarMaterial()
        m.name = p
        if let def = origMats[p] ?? origByLeaf[leaf] {
            applyOrigMaterial(m, def)
            matCache[p] = m
            return m
        }

        var assetKey: String? = nil
        if assets.materials[p] != nil { assetKey = p }
        else if let byLeaf = assets.byLeaf[leaf] ?? assets.byLeaf[leaf.lowercased()] { assetKey = byLeaf }
        if assetKey == nil, let fb = assets.fallback[p] { assetKey = fb }
        if assetKey == nil, let fb = assets.fallback[leaf] { assetKey = fb }
        // fallback may itself be a material key
        if let fb = assetKey, assets.materials[fb] == nil {
            if let byLeaf = assets.byLeaf[fb.split(separator: "/").last.map(String.init) ?? fb] { assetKey = byLeaf }
        }

        let params = paramTable(p, leaf)
        let defaults = BarRenderer.effectDefaults[leaf] ?? [:]
        let hasParams = !params.isEmpty

        if let key = assetKey, let def = assets.materials[key] {
            if let t = def.tex["Base"], let tx = texStore.texture(t.file) {
                m.base = tx
                if t.srgb { m.flags |= 1 }
            }
            if let t = def.tex["Normal"], let tx = texStore.texture(t.file) {
                m.normal = tx
            }
            if let t = def.tex["Maps"], let tx = texStore.texture(t.file) {
                m.maps = tx
            }
            if let t = def.tex["Shine"], let tx = texStore.texture(t.file) {
                m.emis = tx
            }
        }

        // apply parameter tables: explicit params override; otherwise effectDefaults
        let table: [String: Any] = hasParams ? params : defaults
        if let c = table["baseColor"] { m.tint = SIMD4<Float>(vec3Any(c, SIMD3<Float>(1, 1, 1)), m.tint.w) }
        if let a = table["opacity"] { m.tint.w = barNum(a, 1) }
        if let r = table["roughness"] { m.roughOverride = barNum(r, -1) }
        if let mt = table["metallic"] { m.metalOverride = barNum(mt, -1) }
        if let s = table["specular"] { m.spec = barNum(s, 1) }
        if let ns = table["normalScale"] { m.normalScale = barNum(ns, 1) }
        if let ao = table["ao"] { m.aoStrength = barNum(ao, 1) }
        if let rb = table["roughBias"] { m.roughBias = barNum(rb, 0) }
        if let e = table["emissive"] {
            m.emissive = vec3Any(e, .zero)
            m.emissiveStrength = barNum(table["emissiveStrength"], 1)
        }
        if let b = table["unlit"] as? Bool, b { m.unlit = true }
        if let b = table["additive"] as? Bool, b { m.additive = true }
        if let b = table["noCull"] as? Bool, b { m.noCull = true }
        if let b = table["intensity"] {
            let inten = barNum(b, 1)
            if m.unlit {
                // for unlit, fold intensity into tint (base textures are sampled in [0,1];
                // tint can exceed 1 only after sRGB decode, so keep as emissive scalar)
                m.emissive = SIMD3<Float>(repeating: inten)
                m.emissiveStrength = 1
            } else {
                m.emissiveStrength = inten
            }
        }

        // Unlit defaults: effect planes use the base color as their emitted colour
        if m.unlit {
            m.flags |= 4
            if m.base == nil {
                m.base = whiteTex
                m.flags &= ~1
            }
        }
        // additive / opacity blend selection happens at draw time from material flags
        if m.additive { m.flags |= 2 }
        if m.noCull { m.flags |= 16 }

        // Material params table may redirect textures per role
        if let tx = params["textures"] as? [String: Any] {
            if let f = tx["Base"] as? String, let t = texStore.texture(f) {
                m.base = t
                m.flags |= 1
            }
            if let f = tx["Normal"] as? String, let t = texStore.texture(f) { m.normal = t }
            if let f = tx["Maps"] as? String, let t = texStore.texture(f) { m.maps = t }
            if let f = tx["Shine"] as? String, let t = texStore.texture(f) { m.emis = t }
        }
        if let srgb = params["baseSRGB"] as? Bool {
            if srgb { m.flags |= 1 } else { m.flags &= ~1 }
        }

        // Bottle-card materials (MIS_T_*): two-sided unlit textured quads placed in rows in front of the back-bar
        // shelf. Opaque art with a painted dark background; pre-exposure HDR tint makes the bottles self-lit.
        if (leaf.hasPrefix("MIS_T_") || leaf.hasPrefix("MI_T_")) && m.base != nil {
            m.unlit = true
            m.additive = false
            m.noCull = true
            m.flags |= 4 | 16
            m.tint = SIMD4<Float>(bottleBoost, bottleBoost, bottleBoost, 1.0)
            m.emissiveStrength = 1.0
        }

        matCache[p] = m
        return m
    }

    private func defaultMaterial() -> BarMaterial {
        let m = BarMaterial()
        m.name = "<default>"
        m.tint = SIMD4<Float>(0.35, 0.35, 0.35, 1)
        m.base = whiteTex
        return m
    }

    // MARK: scene

    private func mesh(_ path: String) -> BarMesh? {
        if let m = meshCache[path] { return m }
        let name = path.split(separator: "/").last.map(String.init) ?? path
        var result: BarMesh? = nil
        if path.hasPrefix("/Engine/") {
            result = BarMeshLoader.basicShape(name, device: device)
        } else {
            let rel = String(path.drop(while: { $0 == "/" })) + ".glb"
            result = BarMeshLoader.loadGLB(packDir.appendingPathComponent(rel), device: device)
        }
        meshCache[path] = result
        return result
    }

    func actorVisibleInEvent(_ a: BarActorDef) -> Bool {
        if a.tags.contains(where: { $0.contains("Light_MainGame") || $0.contains("Light_Search_Backup") }) { return false }
        if a.tags.contains(where: { $0.contains("Light_Event000") }) { return true }
        return !a.hidden
    }

    func actorVisibleInMain(_ a: BarActorDef) -> Bool {
        if a.tags.contains(where: { $0.contains("Light_Event000") || $0.contains("Light_Search_Backup") }) { return false }
        if a.tags.contains(where: { $0.contains("Light_MainGame") }) { return true }
        return !a.hidden
    }

    private func buildScene() {
        var order = 0
        let hideParts = (ProcessInfo.processInfo.environment["DG_HIDE"] ?? "").split(separator: ",").map(String.init)
        for a in layout.actors {
            if !hideParts.isEmpty && hideParts.contains(where: { a.meshName.contains($0) }) { continue }
            // M_DG_DeckSmoke is a runtime-authored BP smoke actor (Missing folder, label Missing.Smoke); the static
            // export carries it as solid geometry that would occlude the whole bar. It is not part of the select scene.
            if a.mats.contains(where: { ($0 ?? "").contains("DeckSmoke") }) { continue }
            // Runtime helper blocker volumes (hidden actor, no materials) are not rendered in game.
            if a.hidden && a.mats.allSatisfy({ ($0 ?? "").isEmpty }) { continue }
            let visEv = actorVisibleInEvent(a)
            let visMg = actorVisibleInMain(a)
            guard visEv || visMg else { continue }
            guard let mesh = mesh(a.mesh) else { meshFailCount += 1; continue }
            let model = ueModelMatrix(loc: a.loc, rot: a.rot, scale: a.scale)
            _ = order
            let nrm = normalMatrix(model)
            let slots = origMeshSlots[a.meshName] ?? []
            let ov = origActorOverrides[a.key] as? [Any]
            _ = ov
            for (pi, prim) in mesh.prims.enumerated() {
                // UE StaticMesh material slot index of this primitive comes straight from the GLB
                // material name ("slotN_Name"), which is the real slot numbering used by OverrideMaterials.
                let slotIndex = prim.slotIdx ?? pi
                var mp: String? = nil
                // 1. actor material overrides resolved from the Bar map / Index (authoritative)
                if slotIndex < a.mats.count, let s = a.mats[slotIndex], !s.isEmpty {
                    mp = s
                }
                if mp == nil, pi < a.mats.count, let s = a.mats[pi], !s.isEmpty {
                    mp = s
                }
                // 2. original StaticMaterials from the mesh package
                if mp == nil, slotIndex < slots.count, slots[slotIndex].count > 1, !slots[slotIndex][1].isEmpty {
                    mp = slots[slotIndex][1]
                }
                // 3. first actor material
                if mp == nil, let first = a.mats.first(where: { ($0 ?? "").isEmpty == false }) {
                    mp = first
                }
                // 4. slot name match among actor materials (last resort)
                if mp == nil, let slot = prim.slotMat, !slot.isEmpty {
                    if let hit = a.mats.first(where: { ($0 ?? "").split(separator: "/").last.map(String.init) == slot }) {
                        mp = hit
                    }
                }
                let mat = resolveMaterial(mp)
                if visEv {
                    if mat.origResolved { origMatUsed += 1 } else { fanMatUsed += 1 }
                    drawablesEvent.append(BarDrawable(model: model, normalMat: nrm, vb: prim.vb, vcount: prim.vcount, ib: prim.ib, icount: prim.icount, mat: mat, actor: a.name, order: order))
                }
                if visMg {
                    drawablesMain.append(BarDrawable(model: model, normalMat: nrm, vb: prim.vb, vcount: prim.vcount, ib: prim.ib, icount: prim.icount, mat: mat, actor: a.name, order: order))
                }
                order += 1
            }
        }
        // Fam billboard unit quad (built at 1m x 1m; model scales to 1.584 x 2.816)
        let pos: [SIMD3<Float>] = [SIMD3(-0.5, -0.5, 0), SIMD3(0.5, -0.5, 0), SIMD3(0.5, 0.5, 0), SIMD3(-0.5, 0.5, 0)]
        let uv: [SIMD2<Float>] = [SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]
        let idx: [UInt32] = [0, 1, 2, 0, 2, 3]
        famPrim = BarMeshLoader.buildPrim(device: device, positions: pos, uvs: uv, indices: idx, slot: nil, noCull: true)
    }

    // MARK: lights

    private func collectLights(eventMode: Bool) -> (lights: [BarLightU], defs: [BarLightDef]) {
        var out: [BarLightU] = []
        var defs: [BarLightDef] = []
        for l in layout.lights {
            let show: Bool
            if eventMode {
                show = l.tags.contains(where: { $0.contains("Light_Event000") })
            } else {
                show = l.tags.contains(where: { $0.contains("Light_MainGame") }) && l.visible
            }
            guard show else { continue }
            if l.intensity <= 0 { continue }
            var u = BarLightU()
            let pos = ueToGltfPoint(l.loc)
            let q = ueQuatFromRotator(l.rot)
            let fwUE = q.act(SIMD3<Float>(1, 0, 0))
            var fw = normalize(SIMD3<Float>(fwUE.x, fwUE.z, fwUE.y))
            // Event000 SpotLight_25 has no component rotation; the actor is authored to shine straight down
            // (reference: narrow volumetric shaft from ceiling 4.2 m onto the stool/checker pool).
            if eventMode && l.name == "SpotLight_25" { fw = SIMD3<Float>(0, -1, 0) }
            let rawCol = l.color
            let col: SIMD3<Float> = max(rawCol.x, rawCol.y, rawCol.z) > 1.5 ? rawCol / 255.0 : rawCol
            var intensity = l.intensity * (lightMult[l.name] ?? 1.0)
            if eventMode {
                if l.name == "SpotLight_22" { intensity *= evSpot22Scale }
                if l.name == "SpotLight_23" { intensity *= evSpot23Scale }
            }
            switch l.kind {
            case "directionallight":
                u.pos = SIMD4<Float>(pos.x, pos.y, pos.z, 0)
                u.dir = SIMD4<Float>(fw.x, fw.y, fw.z, 0)
                u.color = SIMD4<Float>(col.x, col.y, col.z, intensity)
                u.spot = SIMD4<Float>(0, 0, 1, 0)
            case "pointlight":
                u.pos = SIMD4<Float>(pos.x, pos.y, pos.z, 1)
                u.dir = SIMD4<Float>(0, 0, 0, (l.attenuation ?? 1000) * 0.01)
                u.color = SIMD4<Float>(col.x, col.y, col.z, intensity)
                u.spot = SIMD4<Float>(0, 0, 1, 0)
            default: // spot
                let outer = (l.outerCone ?? 44) * Float.pi / 180
                let inner = min(l.innerCone ?? 10, l.outerCone ?? 44) * Float.pi / 180
                u.pos = SIMD4<Float>(pos.x, pos.y, pos.z, 2)
                u.dir = SIMD4<Float>(fw.x, fw.y, fw.z, (l.attenuation ?? 1000) * 0.01)
                u.color = SIMD4<Float>(col.x, col.y, col.z, intensity)
                u.spot = SIMD4<Float>(cos(outer), cos(inner), 1, 0)
                if let inv = l.inverseSquared, inv == false { u.spot.z = 0 }
                if eventMode && legacyEvLights && l.name != "SpotLight_25" { u.spot.z = 0 }
                // UE default outer cone is 44 deg half-angle? (component OuterConeAngle is the half angle)
            }
            u.spot.w = -1
            out.append(u)
            defs.append(l)
            if out.count >= 32 { break }
        }
        return (out, defs)
    }

    // MARK: shadows

    private func buildShadowSetup(lights: inout [BarLightU], defs: [BarLightDef], eventMode: Bool, eye: SIMD3<Float>, fwd: SIMD3<Float>) -> [(light: Int, vp: simd_float4x4, renderVP: simd_float4x4)] {
        guard shadowEnabled, !defs.isEmpty else { return [] }
        let names = eventMode ? evShadowNames : mgShadowNames
        var out: [(light: Int, vp: simd_float4x4, renderVP: simd_float4x4)] = []
        for name in names {
            if out.count >= 4 { break }
            guard let li = defs.firstIndex(where: { $0.name == name }), li < lights.count else { continue }
            let l = lights[li]
            var lvp: simd_float4x4
            if l.pos.w < 0.5 {
                // directional light: orthographic cascade centered near the view frustum
                let dir = normalize(SIMD3<Float>(l.dir.x, l.dir.y, l.dir.z))
                let center = eye + fwd * 3.0
                let upRef = abs(dir.y) > 0.98 ? SIMD3<Float>(0, 0, -1) : SIMD3<Float>(0, 1, 0)
                let right = normalize(cross(dir, upRef))
                let up2 = cross(right, dir)
                let zaxis = -dir
                let view = simd_float4x4(columns: (
                    SIMD4<Float>(right.x, up2.x, zaxis.x, 0),
                    SIMD4<Float>(right.y, up2.y, zaxis.y, 0),
                    SIMD4<Float>(right.z, up2.z, zaxis.z, 0),
                    SIMD4<Float>(-dot(right, center), -dot(up2, center), -dot(zaxis, center), 1)))
                let ext: Float = 6.0
                let ortho = simd_float4x4(columns: (
                    SIMD4<Float>(1 / ext, 0, 0, 0),
                    SIMD4<Float>(0, 1 / ext, 0, 0),
                    SIMD4<Float>(0, 0, -1.0 / 20.0, 0),
                    SIMD4<Float>(0, 0, 10.0 / 20.0, 1)))
                lvp = ortho * view
            } else {
                // spot light: perspective projection slightly wider than the light cone
                let pos = SIMD3<Float>(l.pos.x, l.pos.y, l.pos.z)
                let dir = normalize(SIMD3<Float>(l.dir.x, l.dir.y, l.dir.z))
                let cosOuter = max(min(l.spot.x, 0.999), -0.5)
                let halfAngle = acos(cosOuter)
                let half = min(max(halfAngle * 1.18 + 0.035, 0.02), 1.22)
                let fov = min(half * 2, 2.44)
                let near: Float = 0.05
                let far = max(l.dir.w, 0.5)
                let f = 1 / tan(fov * 0.5)
                let proj = simd_float4x4(columns: (
                    SIMD4<Float>(f, 0, 0, 0),
                    SIMD4<Float>(0, f, 0, 0),
                    SIMD4<Float>(0, 0, far / (near - far), -1),
                    SIMD4<Float>(0, 0, near * far / (near - far), 0)))
                let upRef = abs(dir.y) > 0.98 ? SIMD3<Float>(0, 0, -1) : SIMD3<Float>(0, 1, 0)
                let right = normalize(cross(dir, upRef))
                let up2 = cross(right, dir)
                let zaxis = -dir
                let view = simd_float4x4(columns: (
                    SIMD4<Float>(right.x, up2.x, zaxis.x, 0),
                    SIMD4<Float>(right.y, up2.y, zaxis.y, 0),
                    SIMD4<Float>(right.z, up2.z, zaxis.z, 0),
                    SIMD4<Float>(-dot(right, pos), -dot(up2, pos), -dot(zaxis, pos), 1)))
                lvp = proj * view
            }
            let tile = out.count
            let ox: Float = (tile % 2 == 0) ? 0.0 : 0.5
            let oy: Float = (tile / 2 == 0) ? 0.0 : 0.5
            let tileT = simd_float4x4(columns: (
                SIMD4<Float>(0.25, 0, 0, 0),
                SIMD4<Float>(0, -0.25, 0, 0),
                SIMD4<Float>(0, 0, 1, 0),
                SIMD4<Float>(0.25 + ox, 0.25 + oy, 0, 1)))
            lights[li].spot.w = Float(tile)
            out.append((li, tileT * lvp, lvp))
        }
        return out
    }

    // MARK: targets

    private func ensureTargets(_ w: Int, _ h: Int) {
        if w == targetW && h == targetH, sceneLinear != nil { return }
        targetW = w; targetH = h
        func make(_ w: Int, _ h: Int, _ fmt: MTLPixelFormat, samples: Int = 1, usage: MTLTextureUsage = [.renderTarget, .shaderRead], store: MTLStorageMode = .private) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: fmt, width: w, height: h, mipmapped: false)
            d.textureType = samples > 1 ? .type2DMultisample : .type2D
            d.sampleCount = samples
            d.usage = usage
            d.storageMode = store
            return device.makeTexture(descriptor: d)!
        }
        msaaColor = make(w, h, .rgba16Float, samples: 4, usage: [.renderTarget], store: .private)
        msaaDepth = make(w, h, .depth32Float, samples: 4, usage: [.renderTarget], store: .private)
        sceneDepth = make(w, h, .depth32Float, usage: [.renderTarget, .shaderRead])
        sceneLinear = make(w, h, .rgba16Float, usage: [.renderTarget, .shaderRead])
        famLinear = make(w, h, .rgba16Float, usage: [.renderTarget, .shaderRead])
        combined = make(w, h, .rgba16Float, usage: [.renderTarget, .shaderRead])
        let hw = max(1, w / 2), hh = max(1, h / 2)
        dofA = make(hw, hh, .rgba16Float, usage: [.renderTarget, .shaderRead])
        dofB = make(hw, hh, .rgba16Float, usage: [.renderTarget, .shaderRead])
        let bw = max(1, w / 2), bh = max(1, h / 2)
        bloomA = make(bw, bh, .rgba16Float, usage: [.renderTarget, .shaderRead])
        bloomB = make(bw, bh, .rgba16Float, usage: [.renderTarget, .shaderRead])
        if shadowAtlas == nil {
            let sd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: shadowAtlasSize, height: shadowAtlasSize, mipmapped: false)
            sd.usage = [.renderTarget, .shaderRead]
            sd.storageMode = .private
            shadowAtlas = device.makeTexture(descriptor: sd)
        }
    }

    // MARK: draw

    func draw(state: BarDrawState, drawable: CAMetalDrawable, drawableSize: CGSize) {
        let drawableTex = drawable.texture
        let w = drawableTex.width, h = drawableTex.height
        guard w > 0, h > 0 else { return }
        ensureTargets(w, h)

        // view-projection
        let aspect = Float(w) / Float(h)
        let fovX = state.fovX * Float.pi / 180
        let tanX = tan(fovX * 0.5)
        let tanY = tanX / aspect
        let near: Float = 0.03, far: Float = 60
        let f = 1 / tanY
        var persp = simd_float4x4(columns: (
            SIMD4<Float>(f / aspect, 0, 0, 0),
            SIMD4<Float>(0, f, 0, 0),
            SIMD4<Float>(0, 0, far / (near - far), -1),
            SIMD4<Float>(0, 0, near * far / (near - far), 0)
        ))
        let eye = state.eye
        let fwd = normalize(state.forward)
        let up0 = SIMD3<Float>(0, 1, 0)
        let right = normalize(cross(fwd, up0))
        let up = cross(right, fwd)
        let zaxis = -fwd
        let view = simd_float4x4(columns: (
            SIMD4<Float>(right.x, up.x, zaxis.x, 0),
            SIMD4<Float>(right.y, up.y, zaxis.y, 0),
            SIMD4<Float>(right.z, up.z, zaxis.z, 0),
            SIMD4<Float>(-dot(right, eye), -dot(up, eye), -dot(zaxis, eye), 1)
        ))
        let vp = persp * view

        var frame = BarFrameU()
        frame.viewProj = vp
        frame.invViewProj = simd_inverse(vp)
        frame.cameraPos = SIMD4<Float>(eye.x, eye.y, eye.z, state.exposure)
        var fogColor = SIMD4<Float>(1.86, 1.63, 1.79, state.fogDensity ?? fogDensity)
        if let f = meta["fogEvent"] as? [String: Any] {
            if let fc = f["Fog Color"] as? [String: Any] {
                fogColor.x = barNum(fc["R"], fogColor.x); fogColor.y = barNum(fc["G"], fogColor.y); fogColor.z = barNum(fc["B"], fogColor.z)
            }
        }
        fogColor.x *= fogColorScale; fogColor.y *= fogColorScale; fogColor.z *= fogColorScale
        frame.fogColor = fogColor
        frame.fogParams = SIMD4<Float>(0.12, 0.0, 0.78, 0.0)
        frame.ambient = SIMD4<Float>(state.ambient.x, state.ambient.y, state.ambient.z, state.ambientSpec)
        var lights = state.eventMode ? lightsEventCache : lightsMainCache
        let lScale = state.eventMode ? eventLightScale : mainLightScale
        for i in lights.indices { lights[i].color.w *= lScale }
        let lightDefs = state.eventMode ? lightDefsEvent : lightDefsMain
        let shadowSetup = buildShadowSetup(lights: &lights, defs: lightDefs, eventMode: state.eventMode, eye: eye, fwd: fwd)
        frame.shadowMisc = SIMD4<Float>(Float(shadowSetup.count), 1.0 / Float(shadowAtlasSize), shadowNormalBias, shadowDepthBias)
        frame.shadowVP0 = shadowSetup.count > 0 ? shadowSetup[0].vp : matrix_identity_float4x4
        frame.shadowVP1 = shadowSetup.count > 1 ? shadowSetup[1].vp : matrix_identity_float4x4
        frame.shadowVP2 = shadowSetup.count > 2 ? shadowSetup[2].vp : matrix_identity_float4x4
        frame.shadowVP3 = shadowSetup.count > 3 ? shadowSetup[3].vp : matrix_identity_float4x4
        frame.misc = SIMD4<Float>(state.time, Float(lights.count), Float(state.debugMode), 0)
        frame.ambient = SIMD4<Float>(state.ambient.x * ambientScale * ambientTint.x, state.ambient.y * ambientScale * ambientTint.y, state.ambient.z * ambientScale * ambientTint.z, state.ambientSpec)

        guard let cb = queue.makeCommandBuffer() else { return }
        let sceneList = state.eventMode ? drawablesEvent : drawablesMain

        // ---- shadow map pass (2x2 atlas of 1024px depth tiles)
        if !shadowSetup.isEmpty, let atlas = shadowAtlas, let ps = pShadow {
            let casterList = sceneList.filter { d in
                if d.mat.unlit || d.mat.additive { return false }
                if (d.mat.flags & (4 | 32)) != 0 { return false }
                let n = d.mat.name
                if n.contains("Cone") || n.contains("bottlelight") || n.contains("SPECIALART") || n.contains("DeckSmoke") { return false }
                return true
            }
            // One pass clears the entire atlas to depth 1; each light renders into its own viewport tile.
            // (Multiple passes would only clear tile 0 and leave the other tiles uninitialized -> fully shadowed.)
            let srp = MTLRenderPassDescriptor()
            srp.depthAttachment.texture = atlas
            srp.depthAttachment.loadAction = .clear
            srp.depthAttachment.storeAction = .store
            srp.depthAttachment.clearDepth = 1.0
            if let se = cb.makeRenderCommandEncoder(descriptor: srp) {
                se.setRenderPipelineState(ps)
                se.setDepthStencilState(depthWrite)
                se.setFrontFacing(.counterClockwise)
                for (ti, sl) in shadowSetup.enumerated() {
                    let col = ti % 2, row = ti / 2
                    se.setViewport(MTLViewport(originX: Double(col * shadowTileSize), originY: Double(row * shadowTileSize), width: Double(shadowTileSize), height: Double(shadowTileSize), znear: 0, zfar: 1))
                    var sf = BarFrameU()
                    sf.viewProj = sl.renderVP
                    se.setVertexBytes(&sf, length: MemoryLayout<BarFrameU>.stride, index: 1)
                    for d in casterList {
                        // UE single-sided materials cast shadows from front faces only (two-sided use noCull)
                        se.setCullMode(d.mat.noCull ? .none : .back)
                        var obj = BarObjectU()
                        obj.model = d.model
                        se.setVertexBytes(&obj, length: MemoryLayout<BarObjectU>.stride, index: 2)
                        se.setVertexBuffer(d.vb, offset: 0, index: 0)
                        se.drawIndexedPrimitives(type: .triangle, indexCount: d.icount, indexType: .uint32, indexBuffer: d.ib, indexBufferOffset: 0)
                    }
                }
                se.endEncoding()
            }
        }

        // ---- scene pass
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = msaaColor
        rpd.colorAttachments[0].resolveTexture = sceneLinear
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].storeAction = .multisampleResolve
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        rpd.depthAttachment.texture = msaaDepth
        rpd.depthAttachment.loadAction = .clear
        rpd.depthAttachment.storeAction = .multisampleResolve
        rpd.depthAttachment.resolveTexture = sceneDepth
        rpd.depthAttachment.clearDepth = 1.0
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { return }
        enc.setVertexBytes(&frame, length: MemoryLayout<BarFrameU>.stride, index: 1)
        enc.setFragmentBytes(&frame, length: MemoryLayout<BarFrameU>.stride, index: 0)
        if let atlas = shadowAtlas { enc.setFragmentTexture(atlas, index: 4) } else { enc.setFragmentTexture(whiteTex, index: 4) }
        var lightArr = lights
        if lightArr.isEmpty { lightArr = [BarLightU()] }
        lightArr.withUnsafeBytes { raw in
            enc.setFragmentBytes(raw.baseAddress!, length: MemoryLayout<BarLightU>.stride * lightArr.count, index: 2)
        }

        enum PassKind { case opaque, additive, alpha }
        func drawList(_ kind: PassKind) {
            for d in sceneList {
                if d.mat.name.contains("M_DG_Cone") { continue } // legacy placeholder material (Event000 uses MI_LightShaftCone_Event000)
                let isAdd = d.mat.additive
                let isAlpha = !isAdd && d.mat.tint.w < 0.999 && d.mat.unlit
                switch kind {
                case .opaque: if isAdd || (d.mat.unlit && isAlpha) { continue }
                case .additive: if !isAdd { continue }
                case .alpha: if !(d.mat.unlit && isAlpha) { continue }
                }
                var obj = BarObjectU()
                obj.model = d.model
                obj.normalMat = d.normalMat
                obj.tint = d.mat.tint
                obj.params0 = SIMD4<Float>(d.mat.roughOverride, d.mat.metalOverride, d.mat.spec, d.mat.emissiveStrength)
                obj.params1 = SIMD4<Float>(d.mat.normalScale, d.mat.aoStrength, d.mat.roughBias, Float(d.mat.flags))
                obj.emissiveColor = SIMD4<Float>(d.mat.emissive.x, d.mat.emissive.y, d.mat.emissive.z, 0)
                obj.uv = SIMD4<Float>(d.mat.uvScale.x, d.mat.uvScale.y, d.mat.uvOffset.x, d.mat.uvOffset.y)
                if kind == .additive {
                    // additive unlit: fold emissive intensity into tint (cone keeps color*opacity here)
                    let inten = d.mat.emissiveStrength
                    let b = d.mat.tint
                    obj.tint = SIMD4<Float>(b.x * inten, b.y * inten, b.z * inten, b.w)
                    if d.mat.flags & 32 != 0 {
                        // cone: x/y cone bottom/top world-Y, z edge power; fade lengths packed in uv
                        obj.emissiveColor = SIMD4<Float>(0.0, 4.2, coneEdgePower, 0.0)
                        obj.uv = SIMD4<Float>(coneBottomFade, coneTopFade, 0, 0)
                    } else if state.eventMode {
                        // Event000 exposure is 3x MainGame; scale additive glow panels / EV bottle lights down to match
                        obj.tint = SIMD4<Float>(obj.tint.x * evGlowScale, obj.tint.y * evGlowScale, obj.tint.z * evGlowScale, obj.tint.w)
                    }
                } else if state.eventMode && (d.mat.flags & 4) != 0 && (d.mat.name.contains("MIS_T_") || d.mat.name.contains("MI_T_")) {
                    // opaque unlit bottle cards: keep Event000 shelf bottles in the same saturation range as MainGame
                    obj.tint = SIMD4<Float>(obj.tint.x * evBottleCardScale, obj.tint.y * evBottleCardScale, obj.tint.z * evBottleCardScale, obj.tint.w)
                }
                if !state.eventMode && backPaleMG > 0.0 && d.mat.name.contains("bottlelight_Inst") {
                    let c = SIMD3<Float>(obj.tint.x, obj.tint.y, obj.tint.z)
                    let m = max(c.x, max(c.y, c.z))
                    let target = SIMD3<Float>(m * 0.82, m * 0.84, m * 0.88)
                    let t = simd_mix(c, target, SIMD3<Float>(repeating: backPaleMG))
                    obj.tint = SIMD4<Float>(t.x, t.y, t.z, obj.tint.w)
                }
                enc.setVertexBytes(&obj, length: MemoryLayout<BarObjectU>.stride, index: 2)
                enc.setFragmentBytes(&obj, length: MemoryLayout<BarObjectU>.stride, index: 1)
                enc.setFragmentTexture(d.mat.base ?? (d.mat.unlit ? whiteTex : blackTex), index: 0)
                enc.setFragmentTexture(d.mat.normal ?? flatNormalTex, index: 1)
                enc.setFragmentTexture(d.mat.maps ?? defaultMapsTex, index: 2)
                enc.setFragmentTexture(d.mat.emis ?? whiteTex, index: 3)
                enc.setVertexBuffer(d.vb, offset: 0, index: 0)
                if state.debugMode == 8 { enc.setCullMode(.none); enc.setFrontFacing(.counterClockwise) }
                else { enc.setCullMode(d.mat.noCull ? .none : .back); enc.setFrontFacing(.counterClockwise) }
                if kind == .opaque {
                    enc.setRenderPipelineState(pOpaqueCull)
                    enc.setDepthStencilState(depthWrite)
                } else if kind == .additive {
                    enc.setRenderPipelineState(pAddCull)
                    enc.setDepthStencilState(depthNoWrite)
                } else {
                    enc.setRenderPipelineState(pAlphaCull)
                    enc.setDepthStencilState(depthNoWrite)
                }
                enc.drawIndexedPrimitives(type: .triangle, indexCount: d.icount, indexType: .uint32, indexBuffer: d.ib, indexBufferOffset: 0)
            }
        }

        drawList(.opaque)
        drawList(.alpha)
        drawList(.additive)
        enc.endEncoding()

        // Femme is composited after the post-process pass (crisp, chroma-keyed, display-referred)
        let famActive = state.famEnabled && state.famTex != nil && state.famModel != nil && famPrim != nil

        // ---- Depth-of-field: blur the 3D scene behind Femme (half-res separable gaussian)
        // Special Effects OFF suppresses post-process special effects (DOF/bloom/vignette/grain).
        let fxOn = state.specialEffects
        let dofOn = fxOn && dofAmount > 0.001 && dofA != nil && dofB != nil
        if dofOn, let da = dofA, let db = dofB {
            func pass(_ pipeline: MTLRenderPipelineState, _ dst: MTLTexture) -> MTLRenderCommandEncoder {
                let pd = MTLRenderPassDescriptor()
                pd.colorAttachments[0].texture = dst
                pd.colorAttachments[0].loadAction = .dontCare
                pd.colorAttachments[0].storeAction = .store
                let e = cb.makeRenderCommandEncoder(descriptor: pd)!
                e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(dst.width), height: Double(dst.height), znear: 0, zfar: 1))
                e.setRenderPipelineState(pipeline)
                return e
            }
            // downsample
            do {
                let e = pass(pDofDown, da)
                e.setFragmentTexture(sceneLinear, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                e.endEncoding()
            }
            // two blur iterations (spread in half-res texels, scaled to output height)
            let hs = Float(h) / 1080.0 * dofAmount
            let spreads: [Float] = [1.2 * hs, 1.8 * hs]
            for sp in spreads {
                do {
                    let e = pass(pDofBlur, db)
                    var dir = SIMD4<Float>(sp, 0, 0, 0)
                    e.setFragmentTexture(da, index: 0)
                    e.setFragmentBytes(&dir, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    e.endEncoding()
                }
                do {
                    let e = pass(pDofBlur, da)
                    var dir = SIMD4<Float>(0, sp, 0, 0)
                    e.setFragmentTexture(db, index: 0)
                    e.setFragmentBytes(&dir, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                    e.endEncoding()
                }
            }
        }

        let modePP = activePP(state.eventMode)
        // camera PP override (SetVignette): replaces the base vignette while > 0; otherwise the volume default applies
        let effVig: Float = !fxOn ? 0 : (state.extraVignette > 0.0001 ? state.extraVignette : modePP.p0.z)

        // ---- Composite: blurred background + crisp Fam layer -> combined
        if let comb = combined {
            var postC = modePP
            postC.p3.x = state.time
            if !fxOn { postC.p0.x = 0; postC.p0.z = 0; postC.p0.w = 0 }
            let pd = MTLRenderPassDescriptor()
            pd.colorAttachments[0].texture = comb
            pd.colorAttachments[0].loadAction = .dontCare
            pd.colorAttachments[0].storeAction = .store
            if let e = cb.makeRenderCommandEncoder(descriptor: pd) {
                e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(w), height: Double(h), znear: 0, zfar: 1))
                e.setRenderPipelineState(pCombine)
                e.setFragmentTexture(dofOn ? dofA : sceneLinear, index: 0)
                e.setFragmentTexture(zeroTex, index: 1)
                e.setFragmentBytes(&postC, length: MemoryLayout<BarPostU>.stride, index: 0)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                e.endEncoding()
            }
        }

        // ---- bloom bright
        var post = modePP
        post.p3.x = state.time
        post.p0.z = effVig
        if !fxOn { post.p0.x = 0; post.p0.w = 0 }
        post.p3.z = 0.0
        post.p3.w = 1.0 - state.darken
        let bgw = bloomA!.width, bgh = bloomA!.height

        func fullscreenPass(_ pipeline: MTLRenderPipelineState, _ tex: MTLTexture, clear: Bool = false) -> MTLRenderCommandEncoder {
            let pd = MTLRenderPassDescriptor()
            pd.colorAttachments[0].texture = tex
            pd.colorAttachments[0].loadAction = clear ? .clear : .dontCare
            pd.colorAttachments[0].storeAction = .store
            let e = cb.makeRenderCommandEncoder(descriptor: pd)!
            e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(tex.width), height: Double(tex.height), znear: 0, zfar: 1))
            e.setRenderPipelineState(pipeline)
            return e
        }

        // bright extract: combined -> bloomA (half res)
        do {
            let e = fullscreenPass(pBright, bloomA!)
            e.setFragmentTexture(combined ?? sceneLinear, index: 0)
            e.setFragmentBytes(&post, length: MemoryLayout<BarPostU>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        // blur H: bloomA -> bloomB
        do {
            let e = fullscreenPass(pBlur, bloomB!)
            var dir = SIMD4<Float>(1, 0, 0, 0)
            e.setFragmentTexture(bloomA, index: 0)
            e.setFragmentBytes(&dir, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        // blur V: bloomB -> bloomA
        do {
            let e = fullscreenPass(pBlur, bloomA!)
            var dir = SIMD4<Float>(0, 1, 0, 0)
            e.setFragmentTexture(bloomB, index: 0)
            e.setFragmentBytes(&dir, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        // second blur iteration for wider glow
        do {
            let e = fullscreenPass(pBlur, bloomB!)
            var dir = SIMD4<Float>(2.0, 0, 0, 0)
            e.setFragmentTexture(bloomA, index: 0)
            e.setFragmentBytes(&dir, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        do {
            let e = fullscreenPass(pBlur, bloomA!)
            var dir = SIMD4<Float>(0, 2.0, 0, 0)
            e.setFragmentTexture(bloomB, index: 0)
            e.setFragmentBytes(&dir, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        _ = (bgw, bgh)

        // ---- final composite to drawable: graded background, then crisp chroma-keyed Femme on top
        let fd = MTLRenderPassDescriptor()
        fd.colorAttachments[0].texture = drawableTex
        fd.colorAttachments[0].loadAction = .clear
        fd.colorAttachments[0].storeAction = .store
        fd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        if let e = cb.makeRenderCommandEncoder(descriptor: fd) {
            e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(w), height: Double(h), znear: 0, zfar: 1))
            e.setRenderPipelineState(pPost)
            e.setFragmentTexture(combined ?? sceneLinear, index: 0)
            e.setFragmentTexture(bloomA, index: 1)
            e.setFragmentBytes(&post, length: MemoryLayout<BarPostU>.stride, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        if famActive, let famTex = state.famTex, let fm = state.famModel, let fp = famPrim {
            let fpd = MTLRenderPassDescriptor()
            fpd.colorAttachments[0].texture = drawableTex
            fpd.colorAttachments[0].loadAction = .load
            fpd.colorAttachments[0].storeAction = .store
            fpd.depthAttachment.texture = sceneDepth
            fpd.depthAttachment.loadAction = .load
            fpd.depthAttachment.storeAction = .dontCare
            if let e = cb.makeRenderCommandEncoder(descriptor: fpd) {
                e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(w), height: Double(h), znear: 0, zfar: 1))
                var ff = BarFamFrameU()
                ff.viewProj = vp
                ff.params = SIMD4<Float>(effVig, 1.0 - state.darken, 0, 0)
                var fo = BarFamObjectU()
                fo.model = fm
                let fmul: Float = state.eventMode ? 1.0 : famDimMG
                fo.tint = SIMD4<Float>(1.0 * fmul, 0.97 * fmul, 0.985 * fmul, state.famAlpha)
                fo.key = SIMD4<Float>(0.06, 0.35, 0, 1) // chroma key on
                e.setVertexBytes(&ff, length: MemoryLayout<BarFamFrameU>.stride, index: 1)
                e.setVertexBytes(&fo, length: MemoryLayout<BarFamObjectU>.stride, index: 2)
                e.setFragmentBytes(&ff, length: MemoryLayout<BarFamFrameU>.stride, index: 0)
                e.setFragmentBytes(&fo, length: MemoryLayout<BarFamObjectU>.stride, index: 1)
                e.setFragmentTexture(famTex, index: 0)
                e.setVertexBuffer(fp.vb, offset: 0, index: 0)
                e.setRenderPipelineState(pFam)
                e.setDepthStencilState(depthTestNoWrite)
                e.drawIndexedPrimitives(type: .triangle, indexCount: fp.icount, indexType: .uint32, indexBuffer: fp.ib, indexBufferOffset: 0)
                e.endEncoding()
            }
        }
        // BP_Event000_FamWave: 28-frame unlit arm flipbook (T_EVENT_000_060_Wave) at (100, -133, 170)
        if state.waveEnabled, let wtex = state.waveTex, let wm = state.waveModel, let fp = famPrim {
            let wpd = MTLRenderPassDescriptor()
            wpd.colorAttachments[0].texture = drawableTex
            wpd.colorAttachments[0].loadAction = .load
            wpd.colorAttachments[0].storeAction = .store
            wpd.depthAttachment.texture = sceneDepth
            wpd.depthAttachment.loadAction = .load
            wpd.depthAttachment.storeAction = .dontCare
            if let e = cb.makeRenderCommandEncoder(descriptor: wpd) {
                e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(w), height: Double(h), znear: 0, zfar: 1))
                var ff = BarFamFrameU()
                ff.viewProj = vp
                ff.params = SIMD4<Float>(effVig, 1.0 - state.darken, 0, 0)
                var fo = BarFamObjectU()
                fo.model = wm
                fo.tint = SIMD4<Float>(1, 1, 1, 1)
                fo.key = SIMD4<Float>(0, 0, state.waveFrame, 2) // atlas mode, no chroma key
                e.setVertexBytes(&ff, length: MemoryLayout<BarFamFrameU>.stride, index: 1)
                e.setVertexBytes(&fo, length: MemoryLayout<BarFamObjectU>.stride, index: 2)
                e.setFragmentBytes(&ff, length: MemoryLayout<BarFamFrameU>.stride, index: 0)
                e.setFragmentBytes(&fo, length: MemoryLayout<BarFamObjectU>.stride, index: 1)
                e.setFragmentTexture(wtex, index: 0)
                e.setVertexBuffer(fp.vb, offset: 0, index: 0)
                e.setRenderPipelineState(pFam)
                e.setDepthStencilState(depthTestNoWrite)
                e.drawIndexedPrimitives(type: .triangle, indexCount: fp.icount, indexType: .uint32, indexBuffer: fp.ib, indexBufferOffset: 0)
                e.endEncoding()
            }
        }
        // ADGSprite glass flipbooks (AddGlass): straight-alpha unlit sprites, composited over the graded frame.
        if !state.glasses.isEmpty, let fp = famPrim {
            let gpd = MTLRenderPassDescriptor()
            gpd.colorAttachments[0].texture = drawableTex
            gpd.colorAttachments[0].loadAction = .load
            gpd.colorAttachments[0].storeAction = .store
            gpd.depthAttachment.texture = sceneDepth
            gpd.depthAttachment.loadAction = .load
            gpd.depthAttachment.storeAction = .dontCare
            if let e = cb.makeRenderCommandEncoder(descriptor: gpd) {
                e.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(w), height: Double(h), znear: 0, zfar: 1))
                var ff = BarFamFrameU()
                ff.viewProj = vp
                ff.params = SIMD4<Float>(effVig, 1.0 - state.darken, 0, 0)
                e.setVertexBytes(&ff, length: MemoryLayout<BarFamFrameU>.stride, index: 1)
                e.setFragmentBytes(&ff, length: MemoryLayout<BarFamFrameU>.stride, index: 0)
                e.setVertexBuffer(fp.vb, offset: 0, index: 0)
                e.setRenderPipelineState(pFam)
                e.setDepthStencilState(depthTestNoWrite)
                for g in state.glasses {
                    var fo = BarFamObjectU()
                    fo.model = g.model
                    fo.tint = g.tint
                    fo.key = SIMD4<Float>(0, 0, 0, 0) // plain straight-alpha sprite, no chroma key / atlas
                    e.setVertexBytes(&fo, length: MemoryLayout<BarFamObjectU>.stride, index: 2)
                    e.setFragmentBytes(&fo, length: MemoryLayout<BarFamObjectU>.stride, index: 1)
                    e.setFragmentTexture(g.tex, index: 0)
                    e.drawIndexedPrimitives(type: .triangle, indexCount: fp.icount, indexType: .uint32, indexBuffer: fp.ib, indexBufferOffset: 0)
                }
                e.endEncoding()
            }
        }
        cb.present(drawable)
        cb.commit()
    }

    private lazy var depthWrite: MTLDepthStencilState = {
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .less
        d.isDepthWriteEnabled = true
        return device.makeDepthStencilState(descriptor: d)!
    }()
    private lazy var depthTestNoWrite: MTLDepthStencilState = {
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .lessEqual
        d.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: d)!
    }()
    private lazy var depthNoWrite: MTLDepthStencilState = {
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .lessEqual
        d.isDepthWriteEnabled = false
        return device.makeDepthStencilState(descriptor: d)!
    }()
}
