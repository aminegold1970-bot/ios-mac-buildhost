import UIKit

struct RenderTransformState {
    var translation = CGPoint.zero
    var scale = CGPoint(x: 1, y: 1)
    var angle: CGFloat = 0
    var shear = CGPoint.zero

    init() {}
    init(_ d: JObj) {
        translation = vec2(d["Translation"])
        scale = vec2(d["Scale"], CGPoint(x: 1, y: 1))
        angle = num(d["Angle"], 0)
        shear = vec2(d["Shear"])
    }
}

func curveValue(_ keys: [Any], _ t: CGFloat) -> CGFloat {
    let k = keys.compactMap { asArr($0) }.filter { $0.count >= 2 }
    guard !k.isEmpty else { return 0 }
    func key(_ i: Int, _ f: Int) -> CGFloat { f < k[i].count ? num(k[i][f]) : 0 }
    let n = k.count
    if t <= key(0, 0) { return key(0, 1) }
    if t >= key(n - 1, 0) { return key(n - 1, 1) }
    var i = 0
    while i < n - 2 && t >= key(i + 1, 0) { i += 1 }
    let t0 = key(i, 0), t1 = key(i + 1, 0), v0 = key(i, 1), v1 = key(i + 1, 1)
    let d = t1 - t0
    let a = d > 0 ? (t - t0) / d : 1
    switch intv(k[i].count > 2 ? k[i][2] : 0) {
    case 1: return v0
    case 2:
        let p1 = v0 + key(i, 4) * d / 3
        let p2 = v1 - key(i + 1, 3) * d / 3
        let b = 1 - a
        return v0 * b * b * b + 3 * p1 * b * b * a + 3 * p2 * b * a * a + v1 * a * a * a
    default: return v0 + (v1 - v0) * a
    }
}

final class AnimPlay {
    var anim: String
    weak var scope: WBNodeView?
    var t: CGFloat = 0
    var len: CGFloat
    var speed: CGFloat
    var reverse: Bool
    var loops: Int
    var done: (() -> Void)?

    init(anim: String, scope: WBNodeView?, len: CGFloat, speed: CGFloat, reverse: Bool, loops: Int, done: (() -> Void)?) {
        self.anim = anim
        self.scope = scope
        self.len = len
        self.speed = speed
        self.reverse = reverse
        self.loops = loops
        self.done = done
    }
}
