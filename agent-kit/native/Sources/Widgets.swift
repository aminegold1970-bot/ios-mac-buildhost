import UIKit

// MARK: - Drawing helpers

/// Draws a (possibly multi-line) attributed string inside `rect`.
func drawStr(_ s: String, in rect: CGRect, font: UIFont, color: UIColor = .white,
             align: NSTextAlignment = .center, italic: Bool = false, strokeWidth: CGFloat = 0,
             strokeColor: UIColor = .black, lineSpacing: CGFloat = 0, shadow: NSShadow? = nil,
             vCenter: Bool = true, wrap: Bool = true) {
    guard !s.isEmpty else { return }
    let ps = NSMutableParagraphStyle()
    ps.alignment = align
    ps.lineSpacing = lineSpacing
    ps.lineBreakMode = wrap ? .byWordWrapping : .byClipping
    var attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: ps]
    if italic { attrs[.obliqueness] = 0.19 }
    if strokeWidth != 0 { attrs[.strokeWidth] = -abs(strokeWidth); attrs[.strokeColor] = strokeColor }
    if let sh = shadow { attrs[.shadow] = sh }
    let str = s as NSString
    let measureW = wrap ? rect.width : 100000
    let br = str.boundingRect(with: CGSize(width: measureW, height: 100000),
                              options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs, context: nil)
    var y = rect.minY
    if vCenter { y = rect.midY - br.height / 2 }
    let w = wrap ? rect.width : min(rect.width, br.width)
    var x = rect.minX
    if !wrap {
        switch align {
        case .center: x = rect.midX - min(rect.width, br.width) / 2
        case .right: x = rect.maxX - min(rect.width, br.width)
        default: break
        }
    }
    str.draw(with: CGRect(x: x, y: y, width: w, height: br.height + 8),
             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs, context: nil)
}

func textShadow(_ dy: CGFloat = 3, _ blur: CGFloat = 5, _ alpha: CGFloat = 0.85) -> NSShadow {
    let sh = NSShadow()
    sh.shadowColor = UIColor(white: 0, alpha: alpha)
    sh.shadowOffset = CGSize(width: 0, height: dy)
    sh.shadowBlurRadius = blur
    return sh
}

/// Draws `img` inside `rect`. `fill` picks aspect-fill (crop) instead of aspect-fit.
func drawImage(_ img: UIImage, in rect: CGRect, fill: Bool = false, alpha: CGFloat = 1, flipped: Bool = false) {
    let isz = img.size
    guard isz.width > 0, isz.height > 0 else { return }
    var r: CGRect
    if fill {
        let s = max(rect.width / isz.width, rect.height / isz.height)
        let w = isz.width * s, h = isz.height * s
        r = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    } else {
        let s = min(rect.width / isz.width, rect.height / isz.height)
        let w = isz.width * s, h = isz.height * s
        r = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }
    let ctx = UIGraphicsGetCurrentContext()
    ctx?.saveGState()
    if fill && (r.width > rect.width + 0.5 || r.height > rect.height + 0.5) {
        ctx?.clip(to: rect)
    }
    if flipped {
        ctx?.translateBy(x: r.midX, y: r.midY)
        ctx?.scaleBy(x: -1, y: 1)
        ctx?.translateBy(x: -r.midX, y: -r.midY)
    }
    img.draw(in: r, blendMode: .normal, alpha: alpha)
    ctx?.restoreGState()
}

/// Draws only the visible hand region (normalized crop of t_choise_wait_00-style 1920x1080 canvas) inside `rect`.
func drawHandCrop(_ img: UIImage, in rect: CGRect, flipped: Bool,
                  cropNorm: CGRect = CGRect(x: 664.0 / 1920.0, y: 146.0 / 1080.0, width: 576.0 / 1920.0, height: 854.0 / 1080.0)) {
    let cw = cropNorm.width * img.size.width
    let ch = cropNorm.height * img.size.height
    guard cw > 0, ch > 0 else { return }
    let s = min(rect.width / cw, rect.height / ch)
    let w = cw * s, h = ch * s
    let dest = CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    let full = CGRect(x: dest.minX - cropNorm.minX * img.size.width * s,
                      y: dest.minY - cropNorm.minY * img.size.height * s,
                      width: img.size.width * s, height: img.size.height * s)
    guard let ctx = UIGraphicsGetCurrentContext() else { return }
    ctx.saveGState()
    ctx.clip(to: dest)
    if flipped {
        ctx.translateBy(x: rect.midX, y: 0)
        ctx.scaleBy(x: -1, y: 1)
        ctx.translateBy(x: -rect.midX, y: 0)
    }
    img.draw(in: full)
    ctx.restoreGState()
}

extension Res {
    private static var cropCache: [String: UIImage] = [:]
    /// Crops a normalized sub-rect (in points of the image's logical 1920x1080 canvas or pixel coords) from an asset.
    func crop(asset: String, rect: CGRect) -> UIImage? {
        let key = "\(asset)|\(rect)"
        if let c = Res.cropCache[key] { return c }
        guard let img = image(asset: asset), let cg = img.cgImage else { return nil }
        let sx = CGFloat(cg.width) / img.size.width
        let sy = CGFloat(cg.height) / img.size.height
        let px = CGRect(x: rect.minX * sx, y: rect.minY * sy, width: rect.width * sx, height: rect.height * sy).integral
        guard let cropped = cg.cropping(to: px) else { return nil }
        let out = UIImage(cgImage: cropped, scale: img.scale, orientation: img.imageOrientation)
        Res.cropCache[key] = out
        return out
    }
}

// MARK: - StoryText (typewriter dialogue)

final class StoryText: UIView {
    var lines: [String] = []
    var fontSize: CGFloat = 32
    var fontPath = "Font_Main"
    var italic = true
    var skew: CGFloat = 0.15
    var color = UIColor.white
    var lineSpacing: CGFloat = 0
    var vCenter = true
    var leftAlign = false
    var revealed = 0
    var totalChars: Int { lines.reduce(0) { $0 + $1.count } }
    var isDone: Bool { revealed >= totalChars }
    private var timer: Timer?
    private var doneFired = false
    private var onTyped: (() -> Void)?
    var instant = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
        clearsContextBeforeDrawing = true
        isUserInteractionEnabled = false
    }
    required init?(coder: NSCoder) { fatalError() }

    var storyLines: [String] {
        get { lines }
        set { lines = newValue; revealed = 0; doneFired = false; setNeedsDisplay() }
    }

    func startTyping(cps: CGFloat = 22, onDone: (() -> Void)? = nil) {
        timer?.invalidate(); timer?.invalidate()
        timer = nil
        doneFired = false
        onTyped = onDone
        revealed = 0
        setNeedsDisplay()
        if instant || totalChars == 0 {
            revealed = totalChars
            setNeedsDisplay()
            fireDone()
            return
        }
        let t = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.revealed = min(self.totalChars, self.revealed + max(1, Int(cps / 30.0)))
            self.setNeedsDisplay()
            if self.revealed >= self.totalChars { self.finishTyping() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func finishTyping() {
        timer?.invalidate()
        timer = nil
        if revealed < totalChars {
            revealed = totalChars
            setNeedsDisplay()
        }
        // always notify: when the timer reaches the last char naturally revealed == totalChars,
        // and the old `if revealed < totalChars` guard skipped fireDone() -> auto-advance never ran
        fireDone()
    }

    private func fireDone() {
        guard !doneFired else { return }
        doneFired = true
        let cb = onTyped
        onTyped = nil
        DispatchQueue.main.async { cb?() }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        onTyped = nil
        doneFired = true
    }

    deinit { timer?.invalidate() }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.clear(rect)
        guard !lines.isEmpty, revealed > 0 else { return }
        // build revealed lines (typewriter prefix)
        var rem = revealed
        var shown: [String] = []
        for l in lines {
            if rem <= 0 { break }
            let take = min(rem, l.count)
            shown.append(String(l.prefix(take)))
            rem -= take
        }
        guard !shown.isEmpty else { return }
        let font = FontBook.shared.font(path: fontPath, size: fontSize)
        let lh = font.lineHeight * 0.95 + lineSpacing
        let totalH = CGFloat(shown.count) * lh - lineSpacing
        // optical offset: glyph cap sits below the line-box top; nudge the block up so caps align with reference
        let y0 = (vCenter ? rect.midY - totalH / 2 : rect.minY) - fontSize * 0.16
        let sk = italic ? skew : 0
        let shadowDy = max(2, fontSize * 0.10)
        for (i, line) in shown.enumerated() {
            let w = (line as NSString).size(withAttributes: [.font: font]).width
            let x = (leftAlign ? rect.minX : rect.midX - w / 2) - sk * fontSize * 0.45
            let y = y0 + CGFloat(i) * lh
            let shadowAttrs: [NSAttributedString.Key: Any] = [.font: font, .obliqueness: sk,
                                                              .foregroundColor: UIColor(white: 0, alpha: 0.82)]
            (line as NSString).draw(at: CGPoint(x: x + 0.5, y: y + shadowDy), withAttributes: shadowAttrs)
            let fgAttrs: [NSAttributedString.Key: Any] = [.font: font, .obliqueness: sk, .foregroundColor: color]
            (line as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: fgAttrs)
        }
    }
}

// MARK: - FrameMovieView (looping frame sequence, aspect fill)

final class FrameMovieView: UIView {
    let frames: [UIImage]
    let fps: CGFloat
    let loop: Bool
    var aspectFill = true
    var dim: CGFloat = 0
    var onEnd: (() -> Void)?
    private var idx = 0
    private var timer: Timer?
    private var ended = false

    init(frames: [UIImage], fps: CGFloat = 6, loop: Bool = true) {
        self.frames = frames
        self.fps = fps
        self.loop = loop
        super.init(frame: .zero)
        backgroundColor = .black
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    convenience init?(prefix: String, fps: CGFloat = 6, loop: Bool = true) {
        let f = Res.shared.frames(prefix: prefix)
        if f.isEmpty { return nil }
        self.init(frames: f, fps: fps, loop: loop)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else { start() }
    }
    func start() {
        guard timer == nil, frames.count > 1 else { setNeedsDisplay(); return }
        ended = false
        let t = Timer(timeInterval: 1.0 / Double(max(1, fps)), repeats: true) { [weak self] _ in
            guard let self = self, !self.ended else { return }
            if self.idx + 1 < self.frames.count {
                self.idx += 1
            } else if self.loop {
                self.idx = 0
            } else {
                self.ended = true
                self.timer?.invalidate(); self.timer = nil
                self.onEnd?()
                return
            }
            self.setNeedsDisplay()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    func stop() {
        timer?.invalidate(); timer = nil
    }
    deinit { timer?.invalidate() }
    override func draw(_ rect: CGRect) {
        guard idx < frames.count else { return }
        if ended && !loop {
            // non-looping clip that ran to its end holds pure black (door card -> black quote card like the video)
            UIColor.black.setFill(); UIRectFill(bounds)
            return
        }
        UIColor.black.setFill(); UIRectFill(bounds)
        drawImage(frames[idx], in: bounds, fill: aspectFill)
        if dim > 0 { UIColor(white: 0, alpha: dim).setFill(); UIRectFill(bounds) }
    }
}

// MARK: - HandsOverlay (bottom-corner palm hands with brush obi + label)

struct HandSpec {
    var title: String
    var coin: Int? = nil
    var pink: Bool = false
    var labelSize: CGFloat = 42
    var titleDy: CGFloat = 0
}

final class HandsOverlay: UIView {
    var left: HandSpec?
    var right: HandSpec?
    var leftHandRect: CGRect = .zero
    var rightHandRect: CGRect = .zero
    var leftObiRect: CGRect = .zero
    var rightObiRect: CGRect = .zero
    var onLeft: (() -> Void)?
    var onRight: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        if let spec = left {
            if let hand = Res.shared.image(asset: "t_choise_wait_00") {
                drawHandCrop(hand, in: leftHandRect, flipped: false)
            }
            drawObi(spec: spec, in: leftObiRect)
        }
        if let spec = right {
            if let hand = Res.shared.image(asset: "t_choise_wait_00") {
                drawHandCrop(hand, in: rightHandRect, flipped: true)
            }
            drawObi(spec: spec, in: rightObiRect)
        }
    }

    private func drawObi(spec: HandSpec, in r: CGRect) {
        let asset = spec.pink ? "bacchus_gui_06_handui_ok_cancel_02_focus_hand_focus_obi_1w_dup_0"
                              : "bacchus_gui_06_handui_ok_cancel_01_normal_hand_normal_obi_1w_dup_0"
        if let obi = Res.shared.image(asset: asset) {
            // stretch to requested rect (brush plate)
            obi.draw(in: r)
        } else {
            UIColor(white: spec.pink ? 1 : 0.1, alpha: 0.9).setFill()
            UIBezierPath(roundedRect: r, cornerRadius: 12).fill()
        }
        let font = FontBook.shared.font(path: "Font_Heading", size: spec.labelSize)
        if let coin = spec.coin {
            drawStr(spec.title, in: CGRect(x: r.minX, y: r.minY + r.height * 0.10, width: r.width, height: r.height * 0.42), font: font, color: .white, italic: true)
            let rowY = r.minY + r.height * 0.60
            let cs: CGFloat = r.height * 0.26
            let cx = r.midX - cs * 0.95
            if let cimg = Res.shared.image(asset: "bacchus_gui_06_handui_ok_cancel_01_normal_hand_money_coin") {
                cimg.draw(in: CGRect(x: cx, y: rowY - cs / 2, width: cs, height: cs))
            } else {
                let p = UIBezierPath(ovalIn: CGRect(x: cx, y: rowY - cs / 2, width: cs, height: cs))
                UIColor(white: 0.95, alpha: 1).setFill(); p.fill()
                UIColor(white: 0.1, alpha: 1).setStroke(); p.lineWidth = 2; p.stroke()
            }
            drawStr("\(coin)", in: CGRect(x: cx + cs * 1.15, y: rowY - cs * 0.55, width: cs * 2.5, height: cs * 1.1),
                    font: font, color: .white, align: .left, vCenter: false)
        } else {
            drawStr(spec.title, in: CGRect(x: r.minX, y: r.minY + spec.titleDy, width: r.width, height: r.height), font: font, color: .white, italic: true)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        handleTouch(at: t.location(in: self))
    }
    private func handleTouch(at p: CGPoint) {
        if left != nil, (leftObiRect.insetBy(dx: -20, dy: -20).contains(p) || leftHandRect.contains(p)) {
            onLeft?(); return
        }
        if right != nil, (rightObiRect.insetBy(dx: -20, dy: -20).contains(p) || rightHandRect.contains(p)) {
            onRight?(); return
        }
    }
    func dgRemoteTouchBegan(id: Int, point: CGPoint) {}
    func dgRemoteTouchMoved(id: Int, point: CGPoint) {}
    func dgRemoteTouchEnded(id: Int, point: CGPoint, cancelled: Bool) {
        if !cancelled { handleTouch(at: point) }
    }
}

// MARK: - Button plate (simple sketchy button used for "Choose" etc.)

final class StoryButton: UIView {
    var title: String = ""
    var fontSize: CGFloat = 34
    var fill = UIColor(white: 0.16, alpha: 0.88)
    var border = UIColor(white: 0.85, alpha: 0.75)
    var onTap: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ rect: CGRect) {
        let r = bounds.insetBy(dx: 2, dy: 2)
        let path = UIBezierPath()
        // slightly ragged brush-like rounded rectangle
        let rad: CGFloat = 6
        path.move(to: CGPoint(x: r.minX + 10, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX - 6, y: r.minY + 1))
        path.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + 10), controlPoint: CGPoint(x: r.maxX + 2, y: r.minY + 2))
        path.addLine(to: CGPoint(x: r.maxX - 1, y: r.maxY - 8))
        path.addQuadCurve(to: CGPoint(x: r.maxX - 8, y: r.maxY), controlPoint: CGPoint(x: r.maxX - 1, y: r.maxY + 1))
        path.addLine(to: CGPoint(x: r.minX + 8, y: r.maxY - 1))
        path.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - 9), controlPoint: CGPoint(x: r.minX - 2, y: r.maxY - 2))
        path.addLine(to: CGPoint(x: r.minX + 1, y: r.minY + 9))
        path.addQuadCurve(to: CGPoint(x: r.minX + 10, y: r.minY), controlPoint: CGPoint(x: r.minX - 1, y: r.minY + 1))
        path.close()
        fill.setFill(); path.fill()
        border.setStroke(); path.lineWidth = 3.5; path.stroke()
        let font = FontBook.shared.font(path: "Font_Main", size: fontSize)
        drawStr(title, in: bounds, font: font, color: .white, align: .center, shadow: textShadow(2, 3, 0.8))
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let t = touches.first, bounds.contains(t.location(in: self)) { onTap?() }
    }
    func dgRemoteTouchBegan(id: Int, point: CGPoint) {}
    func dgRemoteTouchMoved(id: Int, point: CGPoint) {}
    func dgRemoteTouchEnded(id: Int, point: CGPoint, cancelled: Bool) {
        if !cancelled, bounds.contains(point) { onTap?() }
    }
}
