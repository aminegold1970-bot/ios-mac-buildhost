import Foundation
import Metal
import simd

// MARK: - JSON helpers

func barDict(_ a: Any?) -> [String: Any]? { a as? [String: Any] }
func barArr(_ a: Any?) -> [Any]? { a as? [Any] }
func barStr(_ a: Any?) -> String? { a as? String }
func barNum(_ a: Any?, _ def: Float = 0) -> Float {
    if let n = a as? NSNumber { return n.floatValue }
    if let s = a as? String { return Float(s) ?? def }
    return def
}
func barVec3(_ a: Any?, _ def: SIMD3<Float> = .zero) -> SIMD3<Float> {
    guard let arr = a as? [Any], arr.count >= 3 else { return def }
    return SIMD3<Float>(barNum(arr[0]), barNum(arr[1]), barNum(arr[2]))
}

// MARK: - UE -> glTF coordinate mapping

/// UE rotator (pitch, yaw, roll) degrees -> UE quaternion.
func ueQuatFromRotator(_ r: SIMD3<Float>) -> simd_quatf {
    let k = Float.pi / 360
    let sp = sin(r.x * k), cp = cos(r.x * k)
    let sy = sin(r.y * k), cy = cos(r.y * k)
    let sr = sin(r.z * k), cr = cos(r.z * k)
    let x = cr * sp * sy - sr * cp * cy
    let y = -cr * sp * cy - sr * cp * sy
    let z = cr * cp * sy - sr * sp * cy
    let w = cr * cp * cy + sr * sp * sy
    return simd_quatf(ix: x, iy: y, iz: z, r: w)
}
/// UE quaternion -> glTF-basis quaternion (reflection swapping Y and Z).
func ueToGltfQuat(_ q: simd_quatf) -> simd_quatf {
    return simd_quatf(ix: -q.imag.x, iy: -q.imag.z, iz: -q.imag.y, r: q.real)
}
/// UE position cm (x, y, z) -> glTF meters (x, z, y).
func ueToGltfPoint(_ p: SIMD3<Float>) -> SIMD3<Float> {
    return SIMD3<Float>(p.x, p.z, p.y) * 0.01
}
/// UE scale -> glTF scale.
func ueToGltfScale(_ s: SIMD3<Float>) -> SIMD3<Float> {
    return SIMD3<Float>(s.x, s.z, s.y)
}
/// Model matrix for an actor with UE transform.
func ueModelMatrix(loc: SIMD3<Float>, rot: SIMD3<Float>, scale: SIMD3<Float>) -> simd_float4x4 {
    let q = ueToGltfQuat(ueQuatFromRotator(rot))
    let r = simd_float3x3(q)
    let s = ueToGltfScale(scale)
    let t = ueToGltfPoint(loc)
    return simd_float4x4(columns: (
        SIMD4<Float>(r.columns.0 * s.x, 0),
        SIMD4<Float>(r.columns.1 * s.y, 0),
        SIMD4<Float>(r.columns.2 * s.z, 0),
        SIMD4<Float>(t, 1)
    ))
}
/// Rotation quaternion in glTF basis for a UE rotator.
func gltfQuat(pitch: Float, yaw: Float, roll: Float) -> simd_quatf {
    return ueToGltfQuat(ueQuatFromRotator(SIMD3<Float>(pitch, yaw, roll)))
}
/// Normal matrix (inverse transpose of upper-left 3x3) packed as 3 columns.
func normalMatrix(_ m: simd_float4x4) -> simd_float4x4 {
    let a = simd_float3x3(columns: (
        SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z),
        SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z),
        SIMD3<Float>(m.columns.2.x, m.columns.2.y, m.columns.2.z)
    ))
    let det = simd_determinant(a)
    let inv = abs(det) > 1e-12 ? simd_inverse(a).transpose : matrix_identity_float3x3
    return simd_float4x4(columns: (
        SIMD4<Float>(inv.columns.0, 0),
        SIMD4<Float>(inv.columns.1, 0),
        SIMD4<Float>(inv.columns.2, 0),
        SIMD4<Float>(0, 0, 0, 1)
    ))
}

// MARK: - Layout / asset definitions

struct BarActorDef {
    let name: String
    let key: String
    let label: String
    let mesh: String
    let meshName: String
    let mats: [String?]
    let loc: SIMD3<Float>
    let rot: SIMD3<Float>
    let scale: SIMD3<Float>
    let tags: [String]
    let hidden: Bool
    let folder: String
}

struct BarLightDef {
    let name: String
    let kind: String
    let tags: [String]
    let loc: SIMD3<Float>
    let rot: SIMD3<Float>
    let intensity: Float
    let color: SIMD3<Float>
    let outerCone: Float?
    let innerCone: Float?
    let attenuation: Float?
    let visible: Bool
    let inverseSquared: Bool?
}

struct BarLayoutData {
    let actors: [BarActorDef]
    let lights: [BarLightDef]
    let cameraLoc: SIMD3<Float>
    let cameraYaw: Float
    let cameraFov: Float
    let fameLoc: SIMD3<Float>

    static func load(from dir: URL) -> BarLayoutData? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("bar_layout.json")),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var actors: [BarActorDef] = []
        if let arr = root["actors"] as? [[String: Any]] {
            for a in arr {
                let mats: [String?] = (a["mats"] as? [Any] ?? []).map { $0 as? String }
                actors.append(BarActorDef(
                    name: barStr(a["name"]) ?? "",
                    key: barStr(a["key"]) ?? "",
                    label: barStr(a["label"]) ?? "",
                    mesh: barStr(a["mesh"]) ?? "",
                    meshName: barStr(a["meshName"]) ?? "",
                    mats: mats,
                    loc: barVec3(a["loc"]),
                    rot: barVec3(a["rot"]),
                    scale: barVec3(a["scale"], SIMD3<Float>(1, 1, 1)),
                    tags: (a["tags"] as? [Any] ?? []).compactMap { $0 as? String },
                    hidden: (a["hidden"] as? NSNumber)?.boolValue ?? false,
                    folder: barStr(a["folder"]) ?? ""
                ))
            }
        }
        var lights: [BarLightDef] = []
        if let arr = root["lights"] as? [[String: Any]] {
            for l in arr {
                lights.append(BarLightDef(
                    name: barStr(l["name"]) ?? "",
                    kind: barStr(l["kind"]) ?? "",
                    tags: (l["tags"] as? [Any] ?? []).compactMap { $0 as? String },
                    loc: barVec3(l["loc"]),
                    rot: barVec3(l["rot"]),
                    intensity: barNum(l["intensity"]),
                    color: barVec3(l["color"], SIMD3<Float>(255, 255, 255)) / 255,
                    outerCone: (l["outerCone"] as? NSNumber)?.floatValue,
                    innerCone: (l["innerCone"] as? NSNumber)?.floatValue,
                    attenuation: (l["attenuation"] as? NSNumber)?.floatValue,
                    visible: (l["visible"] as? NSNumber)?.boolValue ?? true,
                    inverseSquared: (l["inverseSquared"] as? NSNumber)?.boolValue
                ))
            }
        }
        let cam = root["camera"] as? [String: Any] ?? [:]
        let fem = root["femme"] as? [String: Any] ?? [:]
        return BarLayoutData(
            actors: actors,
            lights: lights,
            cameraLoc: barVec3(cam["loc"], SIMD3<Float>(0, 40, 170)),
            cameraYaw: barNum(cam["rot"] as? [Any] ?? []),
            cameraFov: 69.0,
            fameLoc: barVec3(fem["loc"], SIMD3<Float>(0, -200, 170.1))
        )
    }
}

struct BarTexRef {
    let file: String
    let srgb: Bool
}

struct BarMaterialDef {
    let tex: [String: BarTexRef]
}

struct BarAssetsData {
    let materials: [String: BarMaterialDef]
    let fallback: [String: String]
    let byLeaf: [String: String]

    static func load(from dir: URL) -> BarAssetsData? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("bar_assets.json")),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        var mats: [String: BarMaterialDef] = [:]
        var byLeaf: [String: String] = [:]
        if let md = root["materials"] as? [String: Any] {
            for (k, v) in md {
                guard let m = v as? [String: Any] else { continue }
                var tex: [String: BarTexRef] = [:]
                if let td = m["tex"] as? [String: Any] {
                    for (role, tv) in td {
                        guard let t = tv as? [String: Any], let f = t["file"] as? String else { continue }
                        tex[role] = BarTexRef(file: f, srgb: (t["srgb"] as? NSNumber)?.boolValue ?? (role == "Base"))
                    }
                }
                mats[k] = BarMaterialDef(tex: tex)
                if let leaf = k.split(separator: "/").last.map(String.init) {
                    byLeaf[leaf] = k
                    if let low = Optional(leaf.lowercased()) { byLeaf[low] = k }
                }
            }
        }
        var fb: [String: String] = [:]
        if let missing = root["missing"] as? [[String: Any]] {
            for e in missing {
                if let m = e["mat"] as? String, let f = e["fallback"] as? String, fb[m] == nil { fb[m] = f }
            }
        }
        return BarAssetsData(materials: mats, fallback: fb, byLeaf: byLeaf)
    }
}

// MARK: - DGT texture loading

final class BarTextureStore {
    let device: MTLDevice
    let packDir: URL
    private var cache: [String: MTLTexture] = [:]
    private var failed: Set<String> = []

    init(device: MTLDevice, packDir: URL) {
        self.device = device
        self.packDir = packDir
    }

    func texture(_ rel: String) -> MTLTexture? {
        if let t = cache[rel] { return t }
        if failed.contains(rel) { return nil }
        let url = packDir.appendingPathComponent(rel)
        guard let data = try? Data(contentsOf: url), data.count >= 24 else {
            failed.insert(rel); return nil
        }
        let t = data.withUnsafeBytes { raw -> MTLTexture? in
            guard raw.count >= 24, raw[0] == 0x44, raw[1] == 0x47, raw[2] == 0x54, raw[3] == 0x31 else { return nil }
            let fmt = raw.loadUnaligned(fromByteOffset: 4, as: UInt32.self)
            let w = Int(raw.loadUnaligned(fromByteOffset: 8, as: UInt32.self))
            let h = Int(raw.loadUnaligned(fromByteOffset: 12, as: UInt32.self))
            let mc = Int(raw.loadUnaligned(fromByteOffset: 16, as: UInt32.self))
            guard w > 0, h > 0, mc > 0, w <= 8192, h <= 8192 else { return nil }
            var pixelFormat: MTLPixelFormat
            var bw = 1, bh = 1, bpp = 4
            switch fmt {
            case 3: pixelFormat = .astc_4x4_ldr; bw = 4; bh = 4; bpp = 16
            case 4: pixelFormat = .astc_6x6_ldr; bw = 6; bh = 6; bpp = 16
            case 1:
                if #available(iOS 16.4, *) { pixelFormat = .bc7_rgbaUnorm; bw = 4; bh = 4; bpp = 16 } else { return nil }
            case 2:
                if #available(iOS 16.4, *) { pixelFormat = .bc5_rgUnorm; bw = 4; bh = 4; bpp = 16 } else { return nil }
            case 0: pixelFormat = .bgra8Unorm; bw = 1; bh = 1; bpp = 4
            default: return nil
            }
            let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: w, height: h, mipmapped: mc > 1)
            desc.usage = [.shaderRead]
            desc.storageMode = .shared
            guard let tex = device.makeTexture(descriptor: desc) else { return nil }
            var off = 20
            for level in 0..<mc {
                guard off + 4 <= raw.count else { break }
                let sz = Int(raw.loadUnaligned(fromByteOffset: off, as: UInt32.self))
                off += 4
                guard off + sz <= raw.count else { break }
                let mw = max(1, w >> level), mh = max(1, h >> level)
                let rowBytes = ((mw + bw - 1) / bw) * bpp
                let need = rowBytes * ((mh + bh - 1) / bh)
                if sz >= need && need > 0 {
                    tex.replace(region: MTLRegionMake2D(0, 0, mw, mh), mipmapLevel: level, withBytes: raw.baseAddress!.advanced(by: off), bytesPerRow: rowBytes)
                }
                off += sz
            }
            return tex
        }
        if let t = t { cache[rel] = t } else { failed.insert(rel) }
        return t
    }
}

// MARK: - GLB / primitive loading

struct BarPrim {
    var vb: MTLBuffer
    var vcount: Int
    var ib: MTLBuffer
    var icount: Int
    var slotMat: String?
    var slotIdx: Int?
    var noCull: Bool
    var boundsMin: SIMD3<Float>
    var boundsMax: SIMD3<Float>
}

struct BarMesh {
    var prims: [BarPrim]
}

enum BarMeshLoader {
    static func buildPrim(device: MTLDevice, positions: [SIMD3<Float>], uvs: [SIMD2<Float>], indices: [UInt32], slot: String?, noCull: Bool, slotIdx: Int? = nil) -> BarPrim? {
        let n = positions.count
        guard n > 0, indices.count >= 3 else { return nil }
        var normals = [SIMD3<Float>](repeating: .zero, count: n)
        var i = 0
        while i + 2 < indices.count {
            let i0 = Int(indices[i]), i1 = Int(indices[i + 1]), i2 = Int(indices[i + 2])
            i += 3
            guard i0 < n, i1 < n, i2 < n else { continue }
            let p0 = positions[i0], p1 = positions[i1], p2 = positions[i2]
            let fn = simd_cross(p1 - p0, p2 - p0)
            if fn.x != 0 || fn.y != 0 || fn.z != 0 {
                normals[i0] += fn; normals[i1] += fn; normals[i2] += fn
            }
        }
        var verts = [Float]()
        verts.reserveCapacity(n * 8)
        var bmin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var bmax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for k in 0..<n {
            let p = positions[k]
            var nn = normals[k]
            let l = simd_length(nn)
            nn = l > 1e-12 ? nn / l : SIMD3<Float>(0, 1, 0)
            let uv = k < uvs.count ? uvs[k] : SIMD2<Float>(0, 0)
            verts.append(p.x); verts.append(p.y); verts.append(p.z)
            verts.append(nn.x); verts.append(nn.y); verts.append(nn.z)
            verts.append(uv.x); verts.append(uv.y)
            bmin = simd_min(bmin, p); bmax = simd_max(bmax, p)
        }
        guard let vb = device.makeBuffer(bytes: verts, length: verts.count * MemoryLayout<Float>.size, options: .storageModeShared),
              let ib = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.size, options: .storageModeShared) else { return nil }
        return BarPrim(vb: vb, vcount: n, ib: ib, icount: indices.count, slotMat: slot, slotIdx: slotIdx, noCull: noCull, boundsMin: bmin, boundsMax: bmax)
    }

    static func loadGLB(_ url: URL, device: MTLDevice) -> BarMesh? {
        guard let data = try? Data(contentsOf: url), data.count > 28 else { return nil }
        return data.withUnsafeBytes { raw -> BarMesh? in
            guard raw.loadUnaligned(fromByteOffset: 0, as: UInt32.self) == 0x46546C67 else { return nil } // glTF
            let jsonLen = Int(raw.loadUnaligned(fromByteOffset: 12, as: UInt32.self))
            guard jsonLen > 0, 20 + jsonLen <= raw.count else { return nil }
            let jsonData = Data(bytes: raw.baseAddress!.advanced(by: 20), count: jsonLen)
            guard let js = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: Any] else { return nil }
            var binOff = 20 + jsonLen
            var binLen = 20 + jsonLen
            if binOff + 8 <= raw.count {
                let l = Int(raw.loadUnaligned(fromByteOffset: binOff, as: UInt32.self))
                let ty = raw.loadUnaligned(fromByteOffset: binOff + 4, as: UInt32.self)
                if ty == 0x004E4942 { binOff += 8; binLen = min(raw.count, binOff + l) } else { binOff = raw.count; binLen = raw.count }
            }
            let accessors = js["accessors"] as? [[String: Any]] ?? []
            let views = js["bufferViews"] as? [[String: Any]] ?? []
            let gltfMats = js["materials"] as? [[String: Any]] ?? []
            guard let meshes = js["meshes"] as? [[String: Any]], let prims = meshes.first?["primitives"] as? [[String: Any]] else { return nil }

            func readFloats(accessor idx: Int, comps: Int) -> [Float] {
                guard idx >= 0, idx < accessors.count else { return [] }
                let a = accessors[idx]
                guard let bvIdx = a["bufferView"] as? Int, bvIdx < views.count else { return [] }
                let bv = views[bvIdx]
                let count = (a["count"] as? Int) ?? 0
                let accOff = (a["byteOffset"] as? Int) ?? 0
                let bvOff = (bv["byteOffset"] as? Int) ?? 0
                let stride = (bv["byteStride"] as? Int) ?? (comps * 4)
                let base = binOff + bvOff + accOff
                var out = [Float](repeating: 0, count: count * comps)
                guard let aptr = raw.baseAddress else { return [] }
                for i in 0..<count {
                    let o = base + i * stride
                    if o + comps * 4 > binLen { break }
                    for c in 0..<comps { out[i * comps + c] = Float(aptr.loadUnaligned(fromByteOffset: o + c * 4, as: Float.self)) }
                }
                return out
            }
            func readIndices(accessor idx: Int) -> [UInt32] {
                guard idx >= 0, idx < accessors.count else { return [] }
                let a = accessors[idx]
                guard let bvIdx = a["bufferView"] as? Int, bvIdx < views.count else { return [] }
                let bv = views[bvIdx]
                let count = (a["count"] as? Int) ?? 0
                let accOff = (a["byteOffset"] as? Int) ?? 0
                let bvOff = (bv["byteOffset"] as? Int) ?? 0
                let comp = (a["componentType"] as? Int) ?? 5125
                let csz = comp == 5125 ? 4 : (comp == 5123 ? 2 : 1)
                let stride = (bv["byteStride"] as? Int) ?? csz
                let base = binOff + bvOff + accOff
                var out = [UInt32](repeating: 0, count: count)
                guard let aptr = raw.baseAddress else { return [] }
                for i in 0..<count {
                    let o = base + i * stride
                    if o + csz > binLen { break }
                    if comp == 5125 { out[i] = aptr.loadUnaligned(fromByteOffset: o, as: UInt32.self) }
                    else if comp == 5123 { out[i] = UInt32(aptr.loadUnaligned(fromByteOffset: o, as: UInt16.self)) }
                    else { out[i] = UInt32(aptr.loadUnaligned(fromByteOffset: o, as: UInt8.self)) }
                }
                return out
            }

            var outPrims: [BarPrim] = []
            for (pi, p) in prims.enumerated() {
                guard let attrs = p["attributes"] as? [String: Any],
                      let posIdx = attrs["POSITION"] as? Int,
                      let idxIdx = p["indices"] as? Int else { continue }
                let pf = readFloats(accessor: posIdx, comps: 3)
                let n = pf.count / 3
                guard n > 0 else { continue }
                var positions = [SIMD3<Float>](repeating: .zero, count: n)
                for i in 0..<n { positions[i] = SIMD3<Float>(pf[i * 3], pf[i * 3 + 1], pf[i * 3 + 2]) }
                var uvs: [SIMD2<Float>] = []
                if let uvIdx = attrs["TEXCOORD_0"] as? Int {
                    let uf = readFloats(accessor: uvIdx, comps: 2)
                    let un = uf.count / 2
                    uvs = [SIMD2<Float>](repeating: .zero, count: un)
                    for i in 0..<un { uvs[i] = SIMD2<Float>(uf[i * 2], uf[i * 2 + 1]) }
                }
                // GLB meshes are already right-handed glTF (Y-up, CCW front faces): keep the original winding.
                let indices = readIndices(accessor: idxIdx)
                guard indices.count >= 3 else { continue }
                var slotName: String? = nil
                var slotNumber: Int? = nil
                if let mi = p["material"] as? Int, mi < gltfMats.count {
                    let mn = (gltfMats[mi]["name"] as? String) ?? ""
                    // "slot0_MI_Shelf01" -> slot index 0, name "MI_Shelf01"
                    if mn.hasPrefix("slot"), let us = mn.firstIndex(of: "_") {
                        slotNumber = Int(mn[mn.index(mn.startIndex, offsetBy: 4)..<us])
                        slotName = String(mn[mn.index(after: us)...])
                    } else if !mn.isEmpty {
                        slotName = mn
                    }
                }
                if let prim = buildPrim(device: device, positions: positions, uvs: uvs, indices: indices, slot: slotName, noCull: false, slotIdx: slotNumber) {
                    outPrims.append(prim)
                }
            }
            return BarMesh(prims: outPrims)
        }
    }

    /// Procedurally built /Engine/BasicShapes primitives (100 cm unit shapes, centered at origin).
    static func basicShape(_ name: String, device: MTLDevice) -> BarMesh? {
        var positions: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var idx: [UInt32] = []

        func addQuad(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>, _ d: SIMD3<Float>,
                     _ ua: SIMD2<Float>, _ ub: SIMD2<Float>, _ uc: SIMD2<Float>, _ ud: SIMD2<Float>) {
            let base = UInt32(positions.count)
            positions += [a, b, c, d]
            uvs += [ua, ub, uc, ud]
            idx += [base, base + 1, base + 2, base, base + 2, base + 3]
        }

        switch name {
        case "Plane":
            // /Engine/BasicShapes/Plane converted to glTF basis: 1m x 1m lying in XZ, normal +Y
            positions = [SIMD3(-0.5, 0, -0.5), SIMD3(0.5, 0, -0.5), SIMD3(0.5, 0, 0.5), SIMD3(-0.5, 0, 0.5)]
            uvs = [SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0)]
            idx = [0, 2, 1, 0, 3, 2]
        case "Cube":
            // +Z face
            addQuad(SIMD3(-0.5, -0.5, 0.5), SIMD3(0.5, -0.5, 0.5), SIMD3(0.5, 0.5, 0.5), SIMD3(-0.5, 0.5, 0.5),
                    SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0))
            // -Z face
            addQuad(SIMD3(0.5, -0.5, -0.5), SIMD3(-0.5, -0.5, -0.5), SIMD3(-0.5, 0.5, -0.5), SIMD3(0.5, 0.5, -0.5),
                    SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0))
            // +X face
            addQuad(SIMD3(0.5, -0.5, 0.5), SIMD3(0.5, -0.5, -0.5), SIMD3(0.5, 0.5, -0.5), SIMD3(0.5, 0.5, 0.5),
                    SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0))
            // -X face
            addQuad(SIMD3(-0.5, -0.5, -0.5), SIMD3(-0.5, -0.5, 0.5), SIMD3(-0.5, 0.5, 0.5), SIMD3(-0.5, 0.5, -0.5),
                    SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0))
            // +Y face
            addQuad(SIMD3(-0.5, 0.5, 0.5), SIMD3(0.5, 0.5, 0.5), SIMD3(0.5, 0.5, -0.5), SIMD3(-0.5, 0.5, -0.5),
                    SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0))
            // -Y face
            addQuad(SIMD3(-0.5, -0.5, -0.5), SIMD3(0.5, -0.5, -0.5), SIMD3(0.5, -0.5, 0.5), SIMD3(-0.5, -0.5, 0.5),
                    SIMD2(0, 1), SIMD2(1, 1), SIMD2(1, 0), SIMD2(0, 0))
        case "Sphere":
            let slices = 24, stacks = 16
            for iy in 0...stacks {
                let v = Float(iy) / Float(stacks)
                let theta = v * Float.pi
                for ix in 0...slices {
                    let u = Float(ix) / Float(slices)
                    let phi = u * 2 * Float.pi
                    let x = sin(theta) * cos(phi), y = cos(theta), z = sin(theta) * sin(phi)
                    positions.append(SIMD3<Float>(x, y, z) * 0.5)
                    uvs.append(SIMD2<Float>(u, v))
                }
            }
            let row = slices + 1
            for iy in 0..<stacks {
                for ix in 0..<slices {
                    let a = UInt32(iy * row + ix), b = UInt32((iy + 1) * row + ix)
                    let c = UInt32((iy + 1) * row + ix + 1), d = UInt32(iy * row + ix + 1)
                    idx += [a, d, b, d, c, b]
                }
            }
        case "Cylinder", "Cone":
            let seg = 24
            let isCone = name == "Cone"
            for i in 0...seg {
                let u = Float(i) / Float(seg)
                let phi = u * 2 * Float.pi
                let cx = cos(phi), cz = sin(phi)
                positions.append(SIMD3<Float>(cx * 0.5, -0.5, cz * 0.5))
                uvs.append(SIMD2<Float>(u, 1))
                if isCone {
                    positions.append(SIMD3<Float>(0, 0.5, 0))
                    uvs.append(SIMD2<Float>(u, 0))
                } else {
                    positions.append(SIMD3<Float>(cx * 0.5, 0.5, cz * 0.5))
                    uvs.append(SIMD2<Float>(u, 0))
                }
            }
            for i in 0..<seg {
                let b = UInt32(i * 2), t = UInt32(i * 2 + 1), b2 = UInt32((i + 1) * 2), t2 = UInt32((i + 1) * 2 + 1)
                if isCone { idx += [b, t, b2] } else { idx += [b, t, b2, t2, b2, t] }
            }
            // bottom cap (and top cap for cylinder)
            let capBase = UInt32(positions.count)
            positions.append(SIMD3<Float>(0, isCone ? -0.5 : -0.5, 0)); uvs.append(SIMD2<Float>(0.5, 0.5))
            for i in 0...seg {
                let phi = Float(i) / Float(seg) * 2 * Float.pi
                positions.append(SIMD3<Float>(cos(phi) * 0.5, -0.5, sin(phi) * 0.5))
                uvs.append(SIMD2<Float>(0.5 + cos(phi) * 0.5, 0.5 + sin(phi) * 0.5))
            }
            for i in 0..<seg { idx += [capBase, capBase + 1 + UInt32(i), capBase + 2 + UInt32(i)] }
            if !isCone {
                let topBase = UInt32(positions.count)
                positions.append(SIMD3<Float>(0, 0.5, 0)); uvs.append(SIMD2<Float>(0.5, 0.5))
                for i in 0...seg {
                    let phi = Float(i) / Float(seg) * 2 * Float.pi
                    positions.append(SIMD3<Float>(cos(phi) * 0.5, 0.5, sin(phi) * 0.5))
                    uvs.append(SIMD2<Float>(0.5 + cos(phi) * 0.5, 0.5 + sin(phi) * 0.5))
                }
                for i in 0..<seg { idx += [topBase, topBase + 2 + UInt32(i), topBase + 1 + UInt32(i)] }
            }
        default:
            return nil
        }
        guard let prim = buildPrim(device: device, positions: positions, uvs: uvs, indices: idx, slot: nil, noCull: true) else { return nil }
        return BarMesh(prims: [prim])
    }
}
