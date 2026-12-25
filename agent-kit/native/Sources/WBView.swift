import UIKit

let STAGE_SIZE = CGSize(width: 1920, height: 1080)

private func isCollapsedNode(_ n: WBNode) -> Bool {
    intv(n.props["Visibility"], 0) == 1
}

final class WBNodeView: UIView {
    let node: WBNode
    weak var tree: WBTreeView?
    weak var nodeParent: WBNodeView?
    var children: [WBNodeView] = []

    // dynamic state
    var visOverride: Int? = nil
    var animVis: Int? = nil
    var animOpacity: CGFloat? = nil
    var rt = RenderTransformState()
    var layoutFrame: CGRect = .zero
    var navFocused = false
    var navPressed = false
    var onPress: (() -> Void)? = nil
    var needsFocusFirst = false
    var blurOverride: CGFloat? = nil
    var dynamicText: String? = nil
    var fittedFontSize: CGFloat? = nil
    var fittedWrap: Bool = false
    var movieFrame: UIImage? = nil
    var chromaMovie = false

    // hand animation (WB_PlayerAnimation)
    var handLayer: UIImageView? = nil
    var handLayerReverse: UIImageView? = nil
    var handName: String = ""
    var handLoop: Bool = false
    var handT: CGFloat = 0
    var handLast: Int = -1
    var handRate: CGFloat = 1
    var handBoth: Bool = false
    var handOffset: CGFloat = 0
    var handShowMain = true
    var handFlip: Bool = false
    var handOnDone: (() -> Void)? = nil

    // cached per layout
    var compAnims: [String: JObj] = [:]
    var computedSize: CGSize = .zero

    init(node: WBNode, tree: WBTreeView?) {
        self.node = node
        self.tree = tree
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false
        contentMode = .redraw
        layer.allowsEdgeAntialiasing = true
        compAnims = node.anims
        if let r = asDict(node.props["RenderTransform"]) { rt = RenderTransformState(r) }
        if node.compClass == "WB_PlayerAnimation" {
            let l = UIImageView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            l.contentMode = .scaleToFill
            l.isHidden = true
            addSubview(l)
            handLayer = l
            let r = UIImageView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
            r.contentMode = .scaleToFill
            r.isHidden = true
            addSubview(r)
            handLayerReverse = r
            // Prefer the instance's Texture2DArray / Loop overrides (component defaults hold Player_Cheer).
            if let tn = strv(node.props["Texture2DArray"]) ?? strv(node.defaults["Texture2DArray"]) {
                var a = (tn as NSString).lastPathComponent
                if a.hasPrefix("T2DArray_") { a = String(a.dropFirst("T2DArray_".count)) }
                handName = a
                handLoop = boolv(node.props["Loop"] ?? node.defaults["Loop"])
            }
        }
        for c in node.children {
            let v = WBNodeView(node: c, tree: tree)
            v.nodeParent = self
            children.append(v)
            addSubview(v)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    var visibility: Int { animVis ?? visOverride ?? intv(node.props["Visibility"], 0) }
    var collapsed: Bool { visibility == 1 }
    var hiddenVis: Bool { visibility == 1 || visibility == 2 }
    var effectiveOpacity: CGFloat {
        let base = num(node.props["RenderOpacity"], 1)
        return max(0, min(1, animOpacity ?? base))
    }
    var text: String {
        if let d = dynamicText { return d }
        return TextDB.shared.resolve(node.props["Text"])
    }

    // MARK: dynamic children (UDGScreen AddScreen / ClearChildren)

    @discardableResult
    func addDynamicChild(_ node: WBNode, below: WBNodeView? = nil) -> WBNodeView {
        let v = WBNodeView(node: node, tree: tree)
        v.nodeParent = self
        if let b = below, let idx = children.firstIndex(where: { $0 === b }) {
            children.insert(v, at: idx)
            insertSubview(v, belowSubview: b)
        } else {
            children.append(v)
            addSubview(v)
        }
        tree?.autoplayDynamic(v)
        return v
    }

    func isScopeDescendant(of root: WBNodeView) -> Bool {
        var cur: WBNodeView? = self
        while let c = cur {
            if c === root { return true }
            cur = c.nodeParent
        }
        return false
    }

    func removeDynamicFromTree() {
        for c in children { c.removeDynamicFromTree() }
        children.removeAll()
        removeFromSuperview()
        tree?.purgeScopes(under: self)
        nodeParent = nil
    }

    // MARK: layout

    func refreshTransforms() {
        if let r = asDict(node.props["RenderTransform"]) { rt = RenderTransformState(r) }
        applyVisual()
    }

    func applyVisual() {
        let pivot = vec2(node.props["RenderTransformPivot"], CGPoint(x: 0.5, y: 0.5))
        let b = bounds
        let c = CGPoint(x: b.midX, y: b.midY)
        let p = CGPoint(x: b.minX + pivot.x * b.width, y: b.minY + pivot.y * b.height)
        let ang = rt.angle * .pi / 180
        let linear = CGAffineTransform(rotationAngle: ang).scaledBy(x: rt.scale.x, y: rt.scale.y)
        let qx = p.x - c.x, qy = p.y - c.y
        let mqx = linear.a * qx + linear.c * qy, mqy = linear.b * qx + linear.d * qy
        // UIView applies `transform` around bounds center: local center maps to center + t.
        // UE keeps the pivot point fixed on screen, so local c must land on p + M*(c - p).
        let tx = qx - mqx + rt.translation.x
        let ty = qy - mqy + rt.translation.y
        self.transform = CGAffineTransform(a: linear.a, b: linear.b, c: linear.c, d: linear.d, tx: tx, ty: ty)
        self.alpha = effectiveOpacity
    }

    func setFrame(_ f: CGRect) {
        layoutFrame = f
        self.transform = .identity
        self.bounds = CGRect(origin: .zero, size: f.size)
        self.center = CGPoint(x: f.midX, y: f.midY)
        applyVisual()
    }

    // MARK: measuring

    func childDesired(_ c: WBNodeView, _ avail: CGSize) -> CGSize {
        if c.collapsed { return .zero }
        return c.measure(avail)
    }

    func measure(_ avail: CGSize) -> CGSize {
        let cls = node.cls
        let p = node.props
        var size: CGSize = .zero
        switch cls {
        case "CanvasPanel":
            for c in children { let d = c.measure(avail); size.width = max(size.width, d.width); size.height = max(size.height, d.height) }
        case "Overlay":
            for c in children where !c.collapsed {
                let pad = padding(c.node.slot?["Padding"])
                let d = c.measure(CGSize(width: max(0, avail.width - pad.left - pad.right), height: max(0, avail.height - pad.top - pad.bottom)))
                size.width = max(size.width, d.width + pad.left + pad.right)
                size.height = max(size.height, d.height + pad.top + pad.bottom)
            }
        case "HorizontalBox":
            var w: CGFloat = 0, h: CGFloat = 0
            for c in children where !c.collapsed {
                let pad = padding(c.node.slot?["Padding"])
                let d = c.measure(avail)
                // UMG desired size includes every child (Auto and Fill); Fill only affects arrangement.
                w += d.width
                w += pad.left + pad.right
                h = max(h, d.height + pad.top + pad.bottom)
            }
            size = CGSize(width: w, height: h)
        case "VerticalBox":
            var w: CGFloat = 0, h: CGFloat = 0
            for c in children where !c.collapsed {
                let pad = padding(c.node.slot?["Padding"])
                let d = c.measure(avail)
                h += d.height
                h += pad.top + pad.bottom
                w = max(w, d.width + pad.left + pad.right)
            }
            size = CGSize(width: w, height: h)
        case "SizeBox":
            let inner = children.first { !$0.collapsed }
            let d = inner?.measure(avail) ?? .zero
            var w = boolv(p["bOverride_WidthOverride"]) ? num(p["WidthOverride"], d.width) : d.width
            var h = boolv(p["bOverride_HeightOverride"]) ? num(p["HeightOverride"], d.height) : d.height
            if boolv(p["bOverride_MinDesiredWidth"]) || p["MinDesiredWidth"] != nil { w = max(w, num(p["MinDesiredWidth"], 0)) }
            if boolv(p["bOverride_MaxDesiredWidth"]) || p["MaxDesiredWidth"] != nil { let mx = num(p["MaxDesiredWidth"], 0); if mx > 0 { w = min(w, mx) } }
            if boolv(p["bOverride_MinDesiredHeight"]) || p["MinDesiredHeight"] != nil { h = max(h, num(p["MinDesiredHeight"], 0)) }
            if boolv(p["bOverride_MaxDesiredHeight"]) || p["MaxDesiredHeight"] != nil { let mx = num(p["MaxDesiredHeight"], 0); if mx > 0 { h = min(h, mx) } }
            size = CGSize(width: w, height: h)
        case "ScaleBox":
            let inner = children.first { !$0.collapsed }
            let d = inner?.measure(avail) ?? .zero
            let s = num(p["UserSpecifiedScale"], 1)
            size = CGSize(width: d.width * s, height: d.height * s)
        case "WidgetSwitcher":
            if boolv(p["_measureAllPages"]) {
                // UMG WidgetSwitcher desired size covers every page so switching tabs doesn't resize the panel.
                for c in children {
                    let d = c.measure(avail)
                    size.width = max(size.width, d.width)
                    size.height = max(size.height, d.height)
                }
            } else {
                let idx = activeIndex
                if idx < children.count { size = children[idx].measure(avail) }
            }
        case "ScrollBox":
            let inner = children.first { !$0.collapsed }
            size = inner?.measure(avail) ?? .zero
        case "Border":
            let pad = padding(p["Padding"])
            let inner = children.first { !$0.collapsed }
            let d = inner?.measure(CGSize(width: max(0, avail.width - pad.left - pad.right), height: max(0, avail.height - pad.top - pad.bottom))) ?? .zero
            size = CGSize(width: d.width + pad.left + pad.right, height: d.height + pad.top + pad.bottom)
        case "Button", "UINavButtonBase":
            if let inner = children.first {
                let pad = padding(inner.node.slot?["Padding"])
                let d = inner.measure(CGSize(width: max(0, avail.width - pad.left - pad.right), height: max(0, avail.height - pad.top - pad.bottom)))
                size = CGSize(width: d.width + pad.left + pad.right, height: d.height + pad.top + pad.bottom)
            }
        case "Image":
            let b = asDict(p["Brush"]) ?? [:]
            let isz = vec2(b["ImageSize"])
            if isz.x > 0 && isz.y > 0 { size = CGSize(width: isz.x, height: isz.y) }
            else if let r = strv(b["ResourceObject"]), let im = Res.shared.image(asset: r) { size = im.size }
            else { size = .zero }
        case "TextBlock":
            size = measureTextBlock(avail: avail)
        case "BCS_FitTextBlock":
            size = measureFitText(avail: avail)
        case "ProgressBar":
            let ws = asDict(p["WidgetStyle"]) ?? [:]
            if let bg = asDict(ws["BackgroundImage"]), let isz = bg["ImageSize"] { let v = vec2(isz); size = CGSize(width: v.x, height: v.y) }
            else if let fi = asDict(ws["FillImage"]), let isz = fi["ImageSize"] { let v = vec2(isz); size = CGSize(width: v.x, height: v.y) }
            else if let bg = asDict(ws["BackgroundImage"]), let r = strv(bg["ResourceObject"]), let im = Res.shared.image(asset: r) { size = im.size }
        case "Slider":
            // UMG USlider desired height comes from its thumb brush (the volume-row slots center it).
            let ws = asDict(p["WidgetStyle"]) ?? [:]
            var thumbSize = CGSize(width: 120, height: 26)
            if let th = asDict(ws["NormalThumbImage"]), let isz = th["ImageSize"] {
                let v = vec2(isz)
                if v.x > 0 && v.y > 0 { thumbSize = CGSize(width: max(120, v.x), height: v.y) }
            } else if let th = asDict(ws["HoveredThumbImage"]), let isz = th["ImageSize"] {
                let v = vec2(isz)
                if v.x > 0 && v.y > 0 { thumbSize = CGSize(width: max(120, v.x), height: v.y) }
            }
            size = thumbSize
        case "Spacer":
            if p["Size"] != nil { let v = vec2(p["Size"]); size = CGSize(width: max(0, v.x), height: max(0, v.y)) } else { size = .zero }
        case "BCS_ButtonGuideGlyph":
            let act = guideAction() ?? -1
            if act == 3 || act == 5 { size = guideGlyphSize() }
            else { size = .zero }
        default:
            if !children.isEmpty {
                for c in children where !c.collapsed { let d = c.measure(avail); size.width = max(size.width, d.width); size.height = max(size.height, d.height) }
            }
        }
        computedSize = size
        return size
    }

    var activeIndex: Int {
        if let i = node.props["ActiveWidgetIndex"] { return intv(i) }
        return 0
    }

    // Slate font sizes are in points rendered at 96 DPI (4/3 logical pixels per Slate point).
    private func rawFontSize() -> CGFloat {
        if let fp = node.props["Font"] {
            if fp is String { return 24 }
            let d = asDict(fp) ?? [:]
            return d["Size"] != nil ? num(d["Size"], 24) : 24
        }
        return 24
    }
    private func textFontSize() -> CGFloat { rawFontSize() * 4.0 / 3.0 }
    private func textFont(_ size: CGFloat? = nil) -> UIFont {
        let s = size ?? textFontSize()
        if let fp = node.props["Font"] {
            if fp is String {
                return FontBook.shared.fontFromProp(fp, size: s)
            }
            return FontBook.shared.fontFromProp(fp, size: s)
        }
        return FontBook.shared.font(path: "Font_Main", size: s)
    }
    private func textParagraph(wrap: Bool, alignment: Int) -> NSParagraphStyle {
        let ps = NSMutableParagraphStyle()
        switch alignment { case 1: ps.alignment = .center; case 2: ps.alignment = .right; default: ps.alignment = .left }
        ps.lineBreakMode = wrap ? .byWordWrapping : .byClipping
        let lh = num(node.props["LineHeightPercentage"], 1)
        if lh > 0 && abs(lh - 1) > 0.001 { ps.lineHeightMultiple = lh }
        return ps
    }
    private func textAttrs(font: UIFont, wrap: Bool, alignment: Int, color: DGColor? = nil) -> [NSAttributedString.Key: Any] {
        var a: [NSAttributedString.Key: Any] = [:]
        let ps = textParagraph(wrap: wrap, alignment: alignment)
        a[.paragraphStyle] = ps
        a[.font] = font
        let col = color ?? parseColor(node.props["ColorAndOpacity"], .white)
        a[.foregroundColor] = col.ui
        if let off = node.props["ShadowOffset"] {
            let o = vec2(off)
            if o != .zero {
                let sh = NSShadow()
                sh.shadowOffset = CGSize(width: o.x, height: o.y)
                sh.shadowColor = parseColor(node.props["ShadowColorAndOpacity"], .black).ui
                a[.shadow] = sh
            }
        }
        if let fp = asDict(node.props["Font"]), let o = asDict(fp["OutlineSettings"]), num(o["OutlineSize"]) > 0 {
            let oc = parseColor(o["OutlineColor"], DGColor(r: 0, g: 0, b: 0, a: 0.85))
            a[.strokeColor] = oc.ui
            a[.strokeWidth] = -Double(max(1, num(o["OutlineSize"])))
        }
        return a
    }
    private func wrapWidth(avail: CGSize) -> CGFloat? {
        let p = node.props
        let w = num(p["WrapTextAt"], 0)
        if w > 0 { return w }
        if boolv(p["AutoWrapText"]) && avail.width > 0 && avail.width < 10000 { return avail.width }
        return nil
    }
    func measureTextBlock(avail: CGSize) -> CGSize {
        let s = text
        if s.isEmpty { return .zero }
        let font = textFont()
        let j = intv(node.props["Justification"], 0)
        let ww = wrapWidth(avail: avail)
        let attrs = textAttrs(font: font, wrap: ww != nil, alignment: j)
        let str = s.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\\n", with: "\n")
        let r = (str as NSString).boundingRect(with: CGSize(width: ww ?? 100000, height: 100000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs, context: nil)
        return CGSize(width: ceil(r.width), height: ceil(r.height))
    }
    func measureFitText(avail: CGSize) -> CGSize {
        let s = text
        if s.isEmpty { return .zero }
        let full = textFontSize()
        let font = textFont(full)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let str = s.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\\n", with: "\n")
        let r = (str as NSString).boundingRect(with: CGSize(width: 100000, height: 100000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs, context: nil)
        let pad = padding(node.props["Margin"])
        return CGSize(width: ceil(r.width) + pad.left + pad.right, height: ceil(r.height) + pad.top + pad.bottom)
    }

    /// UDGFitText::Fit port. room = inner bounds minus Margin
    func computeFit(room: CGSize) -> (CGFloat, Bool) {
        let p = node.props
        let full = textFontSize()
        let str = text.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\\n", with: "\n")
        let mFont = textFont(full)
        let wantW = (str as NSString).size(withAttributes: [.font: mFont]).width + 1
        if room.width < 2 || wantW <= 0 { return (full, false) }
        let noWrapMin = num(p["NoWrapMinScale"], 0.5)
        let minScale = num(p["MinScale"], 0.5)
        var scale = max(noWrapMin, min(room.width / wantW, 1))
        let wrap = room.width / wantW < noWrapMin || (!str.contains("\n") && room.height > full * 3 && wantW > room.width)
        let lhPct = num(p["LineHeightPercentage"], 1)
        if wrap {
            scale = 1
            while scale > minScale {
                let lineH = full * scale * 1.75 * lhPct
                if ceil(wantW * scale * 1.08 / room.width) * lineH <= room.height { break }
                scale -= 0.05
            }
        }
        let fs = (full * max(scale, minScale) * 4).rounded() / 4
        return (fs, wrap)
    }

    // MARK: layout pass

    func layoutNode(_ f: CGRect) {
        if f.size != layoutFrame.size { layoutFrame = f } else { layoutFrame = f }
        setFrame(f)
        // children skipped by layouts (collapsed or non-active switcher pages) must not stay visible
        for c in children where c.collapsed { c.isHidden = true }
        let cls = node.cls
        let b = CGRect(origin: .zero, size: f.size)
        switch cls {
        case "CanvasPanel":
            for c in children { c.layoutNode(canvasRect(c, in: b.size)) }
        case "Overlay":
            for c in children { c.layoutNode(overlayRect(c, in: b)) }
        case "HorizontalBox":
            layoutBox(horizontal: true, in: b)
        case "VerticalBox":
            layoutBox(horizontal: false, in: b)
        case "SizeBox":
            if let c = children.first {
                let pad = padding(c.node.slot?["Padding"])
                let area = b.inset(by: pad)
                let ha = intv(c.node.slot?["HorizontalAlignment"], 0), va = intv(c.node.slot?["VerticalAlignment"], 0)
                c.layoutNode(alignedRect(c, in: area, ha: ha, va: va))
            }
        case "ScaleBox":
            if let c = children.first {
                let stretch = intv(node.props["Stretch"], 2)
                let dir = intv(node.props["StretchDirection"], 0)
                let us = num(node.props["UserSpecifiedScale"], 1)
                let d = c.measure(b.size)
                if stretch == 5 || stretch == 6 { c.layoutNode(b) }
                else if d.width > 0 && d.height > 0 {
                    var s = us
                    if stretch == 2 { s *= min(b.width / d.width, b.height / d.height) } else if stretch == 3 { s *= b.width / d.width } else if stretch == 4 { s *= b.height / d.height }
                    if dir == 1 { s = min(s, 1) } else if dir == 2 { s = max(s, 1) }
                    let w = d.width * s, h = d.height * s
                    c.layoutNode(CGRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h))
                } else { c.layoutNode(b) }
            }
        case "WidgetSwitcher":
            let idx = activeIndex
            for (i, c) in children.enumerated() {
                if i == idx { c.layoutNode(overlayRect(c, in: b)) }
                else { c.isHidden = true }
            }
        case "ScrollBox":
            if let c = children.first {
                let pad = padding(c.node.slot?["Padding"])
                let area = b.inset(by: pad)
                let d = c.measure(area.size)
                c.layoutNode(CGRect(x: area.minX, y: area.minY, width: area.width, height: max(area.height, d.height)))
            }
        case "UniformGridPanel":
            let n = children.count
            let cols = max(1, Int(ceil(sqrt(Double(max(1, n))))))
            let rows = max(1, Int(ceil(Double(n) / Double(cols))))
            let sp = padding(node.props["SlotPadding"])
            let cw = (b.width - sp.left * CGFloat(cols + 1)) / CGFloat(cols)
            let ch = (b.height - sp.top * CGFloat(rows + 1)) / CGFloat(rows)
            for (i, c) in children.enumerated() {
                let r = i / cols, col = i % cols
                let fr = CGRect(x: sp.left + CGFloat(col) * (cw + sp.left), y: sp.top + CGFloat(r) * (ch + sp.top), width: max(0, cw), height: max(0, ch))
                c.layoutNode(fr)
            }
        case "Border":
            if let c = children.first {
                let pad = padding(node.props["Padding"])
                let area = b.inset(by: pad)
                let ha = intv(node.props["HorizontalAlignment"], 0), va = intv(node.props["VerticalAlignment"], 0)
                c.layoutNode(alignedRect(c, in: area, ha: ha, va: va))
            }
        case "Button", "UINavButtonBase":
            if let c = children.first {
                let pad = padding(c.node.slot?["Padding"])
                let area = b.inset(by: pad)
                let ha = intv(c.node.slot?["HorizontalAlignment"], 0), va = intv(c.node.slot?["VerticalAlignment"], 0)
                c.layoutNode(alignedRect(c, in: area, ha: ha, va: va))
            }
        default:
            for c in children { c.layoutNode(overlayRect(c, in: b)) }
        }
        // special: WB_PlayerAnimation
        if node.compClass == "WB_PlayerAnimation" {
            layoutHand()
        }
        if cls == "BCS_FitTextBlock" {
            let pad = padding(node.props["Margin"])
            let room = CGSize(width: max(0, b.width - pad.left - pad.right), height: max(0, b.height - pad.top - pad.bottom))
            let (fs, wrap) = computeFit(room: room)
            if fittedFontSize != fs || fittedWrap != wrap { fittedFontSize = fs; fittedWrap = wrap }
        }
        // hidden state
        if cls != "WidgetSwitcher" {
            isHidden = hiddenVis
        } else {
            isHidden = hiddenVis
        }
        setNeedsDisplay()
    }

    private func alignedRect(_ c: WBNodeView, in area: CGRect, ha: Int, va: Int) -> CGRect {
        let d = c.collapsed ? .zero : c.measure(area.size)
        var w = d.width, h = d.height, x = area.minX, y = area.minY
        switch ha {
        case 0: w = area.width; x = area.minX
        case 1: x = area.minX
        case 2: x = area.midX - w / 2
        case 3: x = area.maxX - w
        default: break
        }
        switch va {
        case 0: h = area.height; y = area.minY
        case 1: y = area.minY
        case 2: y = area.midY - h / 2
        case 3: y = area.maxY - h
        default: break
        }
        return CGRect(x: x, y: y, width: max(0, w), height: max(0, h))
    }

    private func overlayRect(_ c: WBNodeView, in b: CGRect) -> CGRect {
        if c.collapsed { return .zero }
        // SOverlay::OnArrangeChildren (AlignChild): Fill shrinks by both paddings; otherwise the child
        // keeps its desired size, is aligned in the full allotted rect, then shifted by leading padding.
        let pad = padding(c.node.slot?["Padding"])
        // UOverlaySlot defaults to top-left when alignment is omitted (explicit 0,0 means Fill)
        let ha = intv(c.node.slot?["HorizontalAlignment"], 1), va = intv(c.node.slot?["VerticalAlignment"], 1)
        let d = c.measure(b.size)
        let totalW = pad.left + pad.right, totalH = pad.top + pad.bottom
        var x = b.minX, y = b.minY, w = d.width, h = d.height
        switch ha {
        case 0:
            x = b.minX + pad.left; w = max(0, b.width - totalW)
        default:
            w = max(0, min(d.width, b.width - totalW))
            switch ha {
            case 2: x = b.minX + (b.width - w) / 2 + pad.left - pad.right
            case 3: x = b.maxX - w - pad.right
            default: x = b.minX + pad.left
            }
        }
        switch va {
        case 0:
            y = b.minY + pad.top; h = max(0, b.height - totalH)
        default:
            h = max(0, min(d.height, b.height - totalH))
            switch va {
            case 2: y = b.minY + (b.height - h) / 2 + pad.top - pad.bottom
            case 3: y = b.maxY - h - pad.bottom
            default: y = b.minY + pad.top
            }
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func canvasRect(_ c: WBNodeView, in size: CGSize) -> CGRect {
        let slot = c.node.slot ?? [:]
        let ld = asDict(slot["LayoutData"]) ?? [:]
        let anchors = asDict(ld["Anchors"]) ?? [:]
        let aMin = vec2(anchors["Minimum"], .zero)
        let aMax = vec2(anchors["Maximum"], aMin)
        let off = asDict(ld["Offsets"]) ?? [:]
        let left = num(off["Left"], 0), top = num(off["Top"], 0), right = num(off["Right"], 0), bottom = num(off["Bottom"], 0)
        let align = vec2(ld["Alignment"], .zero)
        let auto = boolv(slot["bAutoSize"])
        let desired = c.collapsed ? .zero : c.measure(size)
        var x: CGFloat = 0, y: CGFloat = 0, w: CGFloat = 0, h: CGFloat = 0
        // X
        if abs(aMax.x - aMin.x) < 1e-6 {
            w = auto ? desired.width : max(0, right)
            x = aMin.x * size.width + left - align.x * w
        } else {
            // UE SConstraintCanvas: stretched axis right/bottom offsets are margins from the far anchor.
            let mn = aMin.x * size.width + left
            let mx = aMax.x * size.width - right
            x = mn; w = max(0, mx - mn)
        }
        // Y
        if abs(aMax.y - aMin.y) < 1e-6 {
            h = auto ? desired.height : max(0, bottom)
            y = aMin.y * size.height + top - align.y * h
        } else {
            let mn = aMin.y * size.height + top
            let mx = aMax.y * size.height - bottom
            y = mn; h = max(0, mx - mn)
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    private func layoutBox(horizontal: Bool, in b: CGRect) {
        let kids = children.filter { !$0.collapsed }
        guard !kids.isEmpty else { return }
        let mainTotal = horizontal ? b.width : b.height
        var autoTotal: CGFloat = 0
        var fillWeight: CGFloat = 0
        var pads: [UIEdgeInsets] = []
        var desireds: [CGSize] = []
        var fills: [Bool] = []
        for c in kids {
            let pad = padding(c.node.slot?["Padding"])
            pads.append(pad)
            let sl = asDict(c.node.slot?["Size"])
            let isFill = intv(sl?["SizeRule"], 0) == 1
            fills.append(isFill)
            let d = c.measure(b.size)
            desireds.append(d)
            let mainPad = horizontal ? pad.left + pad.right : pad.top + pad.bottom
            if isFill { fillWeight += max(0.0001, num(sl?["Value"], 1)) } else { autoTotal += (horizontal ? d.width : d.height) + mainPad }
        }
        let remaining = max(0, mainTotal - autoTotal)
        var cursor: CGFloat = horizontal ? b.minX : b.minY
        for (i, c) in kids.enumerated() {
            let pad = pads[i]
            let d = desireds[i]
            let mainPad = horizontal ? pad.left + pad.right : pad.top + pad.bottom
            let mainSize: CGFloat
            if fills[i] {
                let sl = asDict(c.node.slot?["Size"])
                let wgt = max(0.0001, num(sl?["Value"], 1))
                mainSize = remaining * wgt / max(0.0001, fillWeight)
            } else {
                mainSize = (horizontal ? d.width : d.height) + mainPad
            }
            let innerMain = max(0, mainSize - mainPad)
            let hAlign = intv(c.node.slot?["HorizontalAlignment"], 0)
            let vAlign = intv(c.node.slot?["VerticalAlignment"], 0)
            if horizontal {
                let areaY = b.minY + pad.top
                let areaH = max(0, b.height - pad.top - pad.bottom)
                var x = cursor + pad.left, w = innerMain
                switch hAlign {
                case 1: w = min(d.width, innerMain); x = cursor + pad.left
                case 2: w = min(d.width, innerMain); x = cursor + pad.left + (innerMain - w) / 2
                case 3: w = min(d.width, innerMain); x = cursor + pad.left + innerMain - w
                default: break
                }
                var y = areaY, h = areaH
                switch vAlign {
                case 1: h = min(d.height, areaH); y = areaY
                case 2: h = min(d.height, areaH); y = areaY + (areaH - h) / 2
                case 3: h = min(d.height, areaH); y = areaY + areaH - h
                default: break
                }
                c.layoutNode(CGRect(x: x, y: y, width: w, height: h))
            } else {
                let areaX = b.minX + pad.left
                let areaW = max(0, b.width - pad.left - pad.right)
                let y = cursor + pad.top
                var x = areaX, w = areaW
                switch hAlign {
                case 1: w = min(d.width, areaW); x = areaX
                case 2: w = min(d.width, areaW); x = areaX + (areaW - w) / 2
                case 3: w = min(d.width, areaW); x = areaX + areaW - w
                default: break
                }
                var yy = cursor + pad.top, h = innerMain
                switch vAlign {
                case 1: h = min(d.height, innerMain); yy = cursor + pad.top
                case 2: h = min(d.height, innerMain); yy = cursor + pad.top + (innerMain - h) / 2
                case 3: h = min(d.height, innerMain); yy = cursor + pad.top + innerMain - h
                default: break
                }
                c.layoutNode(CGRect(x: x, y: yy, width: w, height: h))
            }
            cursor += mainSize
        }
    }

    // MARK: drawing

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let b = bounds
        if b.width <= 0 || b.height <= 0 { return }
        let cls = node.cls
        // movie frame overrides
        if let fr = movieFrame {
            drawImageFill(fr, in: b)
            return
        }
        if node.compClass == "WB_PlayerAnimation" { return }
        switch cls {
        case "Image":
            let brush = asDict(node.props["Brush"]) ?? [:]
            let col = parseColor(node.props["ColorAndOpacity"], .white)
            drawBrush(brush, in: b, extraAlpha: col.a, tintOverride: col.r == 1 && col.g == 1 && col.b == 1 ? nil : col)
        case "TextBlock":
            drawTextBlock(b, fit: false)
        case "BCS_FitTextBlock":
            drawTextBlock(b, fit: true)
        case "BCS_ButtonGuideGlyph":
            drawGuideGlyph(b)
        case "Button", "UINavButtonBase":
            drawButton(b)
        case "Border":
            let bg = asDict(node.props["Background"])
            let col = parseColor(node.props["BrushColor"], DGColor(r: 0, g: 0, b: 0, a: 1))
            if let bg = bg, strv(bg["ResourceObject"]) != nil {
                drawBrush(bg, in: b)
            } else if col.a > 0.001 {
                col.ui.setFill(); UIRectFill(b)
            }
        case "BackgroundBlur":
            let a = min(1, max(0, (blurOverride ?? num(node.props["BlurStrength"], 3)) * 0.04))
            UIColor(white: 0, alpha: a).setFill(); UIRectFill(b)
        case "ProgressBar":
            drawProgress(b)
        case "Slider":
            drawSlider(b)
        default:
            break
        }
    }

    private func drawImageFill(_ img: UIImage, in rect: CGRect) {
        img.draw(in: rect, blendMode: .normal, alpha: 1)
    }

    func drawBrush(_ brush: JObj, in rect: CGRect, extraAlpha: CGFloat = 1, tintOverride: DGColor? = nil) {
        let drawAs = intv(brush["DrawAs"], 3)
        let tint = tintOverride ?? parseColor(brush["TintColor"], .white)
        let res = strv(brush["ResourceObject"])
        if drawAs == 0 && (res == nil || res!.isEmpty) { return }
        let o = asDict(brush["OutlineSettings"])
        let radii = asArr(o?["CornerRadii"])
        let radius = num(radii?.first, 0)
        if let r = res, !r.isEmpty {
            if let img = Res.shared.image(asset: r) {
                let a = max(0, min(1, tint.a * extraAlpha))
                if tint.r > 0.995 && tint.g > 0.995 && tint.b > 0.995 {
                    img.draw(in: rect, blendMode: .normal, alpha: a)
                } else {
                    let t = Res.shared.tinted(img, DGColor(r: tint.r, g: tint.g, b: tint.b, a: 1))
                    t.draw(in: rect, blendMode: .normal, alpha: a)
                }
            }
            return
        }
        // no resource: tinted solid / rounded box
        let a = max(0, min(1, tint.a * extraAlpha))
        if a > 0.001 {
            tint.ui.withAlphaComponent(a).setFill()
            if radius > 0 {
                UIBezierPath(roundedRect: rect, cornerRadius: radius).fill()
            } else {
                UIRectFill(rect)
            }
        }
        // brush outline (e.g. WB_Common_SkipButton: dark fill + thin white rounded border)
        if let o = o, o["Width"] != nil {
            let ow = num(o["Width"], 0)
            if ow > 0.01 {
                let oc = parseColor(o["Color"], DGColor(r: 1, g: 1, b: 1, a: 0.6))
                let inset = ow / 2
                let path = UIBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerRadius: max(0, radius - inset))
                path.lineWidth = ow
                oc.ui.withAlphaComponent(max(0, min(1, oc.a * extraAlpha))).setStroke()
                path.stroke()
            }
        }
    }

    private func drawButton(_ b: CGRect) {
        let style = asDict(node.props["WidgetStyle"]) ?? [:]
        let disabled = node.props["_disabled"] != nil
        let key = disabled ? "Disabled" : (navPressed ? "Pressed" : (navFocused ? "Hovered" : "Normal"))
        if let br = asDict(style[key]) ?? asDict(style["Normal"]) {
            drawBrush(br, in: b)
        }
    }

    private func drawProgress(_ b: CGRect) {
        let style = asDict(node.props["WidgetStyle"]) ?? [:]
        if let bg = asDict(style["BackgroundImage"]) { drawBrush(bg, in: b) }
        let pct = max(0, min(1, num(node.props["Percent"], 0)))
        if pct > 0, let fi = asDict(style["FillImage"]) {
            let fr = CGRect(x: b.minX, y: b.minY, width: b.width * pct, height: b.height)
            let fc = parseColor(node.props["FillColorAndOpacity"], .white)
            UIGraphicsGetCurrentContext()?.saveGState()
            UIGraphicsGetCurrentContext()?.clip(to: fr)
            drawBrush(fi, in: b, extraAlpha: fc.a, tintOverride: fc.r == 1 && fc.g == 1 && fc.b == 1 ? nil : fc)
            UIGraphicsGetCurrentContext()?.restoreGState()
        }
    }

    private func drawSlider(_ b: CGRect) {
        let style = asDict(node.props["WidgetStyle"]) ?? [:]
        let barCol = parseColor(node.props["SliderBarColor"], DGColor(r: 0.45, g: 0.45, b: 0.45, a: 1))
        let handleCol = parseColor(node.props["SliderHandleColor"], .white)
        let barThickness = max(2, min(b.height, num(style["BarThickness"], 8)))
        let bar = asDict(style["NormalBarImage"])
        if let bar = bar, strv(bar["ResourceObject"]) != nil {
            let h = max(4, min(b.height, 12))
            drawBrush(bar, in: CGRect(x: b.minX, y: b.midY - h / 2, width: b.width, height: h),
                      tintOverride: barCol)
        } else {
            barCol.ui.setFill()
            let br = CGRect(x: b.minX, y: b.midY - barThickness / 2, width: b.width, height: barThickness)
            UIBezierPath(roundedRect: br, cornerRadius: barThickness / 2).fill()
        }
        let val = max(0, min(1, num(node.props["Value"], 0)))
        let thumb = asDict(style["NormalThumbImage"]) ?? asDict(style["HoveredThumbImage"])
        var ts = CGSize(width: 18, height: 26)
        if let th = thumb, let isz = th["ImageSize"] {
            let v = vec2(isz)
            if v.x > 0 && v.y > 0 { ts = CGSize(width: v.x, height: v.y) }
        }
        let tr = CGRect(x: b.minX + (b.width - ts.width) * val, y: b.midY - ts.height / 2, width: ts.width, height: ts.height)
        if let th = thumb, strv(th["ResourceObject"]) != nil {
            drawBrush(th, in: tr, tintOverride: handleCol)
        } else if let th = thumb {
            drawBrush(th, in: tr, tintOverride: handleCol)
        } else {
            handleCol.ui.setFill(); UIBezierPath(ovalIn: tr).fill()
        }
    }

    // MARK: BCS_ButtonGuideGlyph (keycap tiles)

    /// Action codes from the original widget: 3 = WASD move, 5 = ESC back.
    private func guideAction() -> Int? {
        guard node.cls == "BCS_ButtonGuideGlyph" else { return nil }
        guard let a = node.props["Action"] else { return nil }
        return intv(a)
    }
    private func guideGlyphSize() -> CGSize {
        let fs = textFontSize()
        let th = round(fs * 0.95)                 // tile height
        let gap = max(2, round(fs * 0.11))        // tile gap
        switch guideAction() ?? -1 {
        case 3: return CGSize(width: th * 4 + gap * 3, height: th)
        case 5: return CGSize(width: round(th * 1.5), height: th)
        default: return .zero
        }
    }
    private func drawGuideGlyph(_ b: CGRect) {
        let act = guideAction() ?? -1
        let keys: [String]
        var wide = false
        switch act {
        case 3: keys = ["W", "A", "S", "D"]
        case 5: keys = ["ESC"]; wide = true
        default: return
        }
        let fs = textFontSize()
        let gap = max(2, round(fs * 0.11))
        let th = min(b.height, round(fs * 0.95))
        let tileW = wide ? round(th * 1.5) : th
        let totalW = tileW * CGFloat(keys.count) + gap * CGFloat(keys.count - 1)
        var x = b.midX - totalW / 2
        let y = b.midY - th / 2
        for k in keys {
            let r = CGRect(x: x, y: y, width: tileW, height: th)
            let path = UIBezierPath(roundedRect: r, cornerRadius: th * 0.18)
            // dark keycap fill with a soft top sheen
            UIColor(red: 0.075, green: 0.060, blue: 0.070, alpha: 0.86).setFill()
            path.fill()
            ctxClipSheen(path, in: r)
            // light outline
            UIColor(white: 0.96, alpha: 0.88).setStroke()
            path.lineWidth = max(1.5, th * 0.06)
            path.stroke()
            // key label (promptfont bold sans)
            let lfs = wide ? th * 0.50 : th * 0.74
            let font = textFont(round(lfs))
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor(white: 1.0, alpha: 0.98)]
            let s = k as NSString
            let br = s.boundingRect(with: CGSize(width: 200, height: 100), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs, context: nil)
            s.draw(at: CGPoint(x: r.midX - ceil(br.width) / 2, y: r.midY - ceil(br.height) / 2), withAttributes: attrs)
            x += tileW + gap
        }
    }
    private func ctxClipSheen(_ path: UIBezierPath, in r: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        ctx.saveGState()
        path.addClip()
        let cs = CGColorSpaceCreateDeviceRGB()
        let cols = [UIColor(white: 1, alpha: 0.16).cgColor, UIColor(white: 1, alpha: 0.0).cgColor] as CFArray
        if let g = CGGradient(colorsSpace: cs, colors: cols, locations: [0, 0.55]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
        }
        ctx.restoreGState()
    }

    private func drawTextBlock(_ b: CGRect, fit: Bool) {
        let raw = text
        if raw.isEmpty { return }
        let str = raw.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\\n", with: "\n")
        let j = intv(node.props["Justification"], 0)
        var font: UIFont
        var wrap: Bool
        var drawRect = b
        if fit {
            let pad = padding(node.props["Margin"])
            drawRect = b.inset(by: pad)
            let fs = fittedFontSize ?? textFontSize()
            font = textFont(fs)
            wrap = fittedWrap
        } else {
            font = textFont()
            wrap = wrapWidth(avail: b.size) != nil
        }
        let attrs = textAttrs(font: font, wrap: wrap, alignment: j)
        let opts: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
        let ww: CGFloat = wrap ? drawRect.width : 100000
        let br = (str as NSString).boundingRect(with: CGSize(width: ww, height: 100000), options: opts, attributes: attrs, context: nil)
        var y = drawRect.midY - ceil(br.height) / 2
        if fit {
            let va = intv(node.props["FitVerticalAlignment"], 0)
            if va == 1 { y = drawRect.minY } else if va == 2 { y = drawRect.maxY - ceil(br.height) }
        }
        var x = drawRect.minX
        // non-wrapped: draw in a rect just wide enough for the single line, so alignment does not push it off-screen
        let lineW = ceil(br.width) + 2
        let drawW = wrap ? drawRect.width : lineW
        if !wrap {
            switch j { case 1: x = drawRect.midX - lineW / 2; case 2: x = drawRect.maxX - lineW; default: break }
        }
        (str as NSString).draw(with: CGRect(x: x, y: y, width: drawW, height: ceil(br.height) + 4), options: opts, attributes: attrs, context: nil)
    }

    // MARK: hand animation

    func layoutHand() {
        guard let l = handLayer else { return }
        // WB_PlayerAnimation root fills its slot; the 1920x1080 frame is drawn into that widget rect
        // (DGMatchUI.cpp UDGHandAnim::Tick1 sets the Image brush at 1920x1080, SImage paints it to bounds).
        let full = CGRect(origin: .zero, size: bounds.size)
        l.transform = .identity
        l.frame = full
        if let r = handLayerReverse { r.transform = .identity; r.frame = full }
        applyHandTransforms()
    }
    func applyHandTransforms() {
        guard let l = handLayer else { return }
        let flip = handFlip ? -1.0 : 1.0
        l.transform = CGAffineTransform(translationX: handOffset, y: 0).scaledBy(x: CGFloat(flip), y: 1)
        if let r = handLayerReverse {
            r.transform = CGAffineTransform(translationX: -handOffset, y: 0).scaledBy(x: CGFloat(-flip), y: 1)
            r.isHidden = !handBoth || r.image == nil
        }
        l.isHidden = l.image == nil || !handShowMain
    }
    func handSetBoth(_ two: Bool, offset: CGFloat) {
        handBoth = two; handOffset = offset; handLast = -1
        applyHandTransforms()
    }
    func handSetShowMain(_ show: Bool) {
        handShowMain = show
        applyHandTransforms()
    }
    func handChange(_ name: String, loop: Bool, done: (() -> Void)? = nil) {
        handName = name; handLoop = loop; handT = 0; handLast = -1; handOnDone = done
        handTick(0)
    }
    func handTick(_ dt: CGFloat) {
        guard !handName.isEmpty else { return }
        let map = HandAnim.map(handName)
        if map.isEmpty { return }
        handT += dt * handRate
        var f = Int(floor(handT * 24))
        let ended = f >= map.count
        if handLoop { f = f % map.count } else { f = min(f, map.count - 1) }
        if f != handLast {
            handLast = f
            let asset = String(format: "T_%@_%02d", handName, map[f])
            let img = Res.shared.image(asset: asset)
            // original WB_PlayerAnimation uses its chroma-key material; the exported hand frames carry a
            // near-transparent teal backdrop (alpha 8), so strip low-alpha pixels before drawing
            let keyed = ChromaKey.shared.keyHand(img)
            handLayer?.image = keyed
            handLayerReverse?.image = keyed
            applyHandTransforms()
        }
        if ended && !handLoop, let d = handOnDone { handOnDone = nil; d() }
    }
}

enum HandAnim {
    static let maps: [String: [Int]] = [
        "Choise_No": [0,0,0,1,1,1,2,2,2,3,3,3,3,4,4,4,5,5,5,0,0,0,0,1,1,1,2,2,2,3,3,3],
        "Choise_Wait": [0,0,0,0,0,0,1,1,1,1,1,1,2,2,2,2,2,2,3,3,3,3,3,3,3],
        "Choise_Yes": [0,0,0,1,1,1,2,2,3,3,4,4,4,4,4],
        "Player_Cheer": [0,0,0,1,1,1,2,2,2,3,3,4,4,5,5,5,6,6,6,6,6,6,6,6],
        "Player_Drink": [0,0,1,1,1,2,2,2,3,3,3,3,4,4,4,5,5,5,6,6,6,7,7,7,8,8,8,9,9,9,10,10,11,11,11],
        "Player_WaitCheer": [0]
    ]
    static func map(_ name: String) -> [Int] { maps[name] ?? [] }
}

// MARK: - WBTreeView

final class WBTreeView: UIView {
    let screenName: String
    var rootView: WBNodeView!
    var rootAnims: [String: JObj] = [:]
    var rootDefaults: JObj = [:]
    var plays: [AnimPlay] = []
    var movies: [FrameMovie] = []
    var focusedButton: WBNodeView? = nil
    var onFocusChange: ((WBNodeView?) -> Void)? = nil
    var age: CFTimeInterval = 0
    private var displayLink: CADisplayLink? = nil
    private var dbgTickLogged = false
    private var dbgMoveLogged = false
    private var lastTime: CFTimeInterval = 0
    private var pressCandidate: WBNodeView? = nil
    private var sliderDrag: WBNodeView? = nil
    private var remoteTouchId: Int? = nil
    var onSliderChange: ((WBNodeView, CGFloat) -> Void)? = nil
    var onBackgroundTap: (() -> Void)? = nil
    var tickHandlers: [(CGFloat) -> Void] = []
    var onBackSwipe: (() -> Void)? = nil
    /// UDGGameMenu pause: the match HUD tree freezes (age, animations, movies, tick handlers) while a menu is open.
    var tickPaused = false
    /// Non-nil for trees that instantiate a component widget (e.g. WB_MainGame_SelectGlassGuide) whose root
    /// does not fill the 1920x1080 stage; the root is laid out at this fixed size instead.
    private var fixedRootSize: CGSize? = nil

    init(screen: WBScreenDef, rootSize: CGSize? = nil) {
        screenName = screen.name
        rootAnims = screen.anims
        rootDefaults = screen.defaults
        fixedRootSize = rootSize
        let sz = rootSize ?? STAGE_SIZE
        super.init(frame: CGRect(origin: .zero, size: sz))
        backgroundColor = .clear
        isUserInteractionEnabled = true
        contentScaleFactor = 2
        layer.allowsEdgeAntialiasing = true
        rootView = WBNodeView(node: screen.root, tree: self)
        addSubview(rootView)
        rootView.layoutNode(CGRect(origin: .zero, size: sz))
        autoplayComponents(rootView)
        startDisplayLink()
    }
    init(component: WBNode, treeOwner: WBTreeView? = nil) {
        screenName = component.compClass ?? component.name
        rootAnims = component.anims
        rootDefaults = component.defaults
        super.init(frame: CGRect(origin: .zero, size: STAGE_SIZE))
        backgroundColor = .clear
        isUserInteractionEnabled = true
        contentScaleFactor = 2
        rootView = WBNodeView(node: component, tree: self)
        addSubview(rootView)
        rootView.layoutNode(CGRect(origin: .zero, size: STAGE_SIZE))
        autoplayComponents(rootView)
        startDisplayLink()
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { displayLink?.invalidate() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            displayLink?.invalidate()
            displayLink = nil
        } else if displayLink == nil {
            startDisplayLink()
        }
        if !dbgMoveLogged && ProcessInfo.processInfo.environment["DG_WBDEBUG"] != nil {
            dbgMoveLogged = true
            dgLog("WB: move win=\(window != nil) dl=\(displayLink != nil) root=\(rootView?.node.name ?? "?")\n")
        }
    }

    private func startDisplayLink() {
        lastTime = CACurrentMediaTime()
        let dl = CADisplayLink(target: self, selector: #selector(onFrame))
        dl.add(to: .main, forMode: .common)
        displayLink = dl
    }
    @objc private func onFrame() {
        let now = CACurrentMediaTime()
        let dt = min(0.1, max(0, CGFloat(now - lastTime)))
        lastTime = now
        tick(dt)
        if !dbgTickLogged && age > 0.5 && ProcessInfo.processInfo.environment["DG_WBDEBUG"] != nil {
            dbgTickLogged = true
            dgLog("WB: tick age=\(String(format: "%.2f", age)) plays=\(plays.count) root=\(rootView?.node.name ?? "?")\n")
        }
    }
    func tick(_ dt: CGFloat) {
        if tickPaused { return }
        age += Double(dt)
        // animations
        var doneFns: [() -> Void] = []
        var i = 0
        while i < plays.count {
            let p = plays[i]
            p.t += dt * p.speed
            let ended = p.t >= p.len
            if ended && p.loops != 1 {
                if p.loops > 1 { p.loops -= 1 }
                p.t = p.len > 0 ? p.t.truncatingRemainder(dividingBy: p.len) : 0
            }
            let over = ended && p.loops == 1 && p.t >= p.len
            pose(p.anim, p.reverse ? p.len - p.t : p.t, scope: p.scope)
            if over { if let d = p.done { doneFns.append(d) }; plays.remove(at: i) } else { i += 1 }
        }
        // frame movies
        for m in movies { m.tick(dt) }
        movies.removeAll { $0.finished && !$0.loop && $0.endedFlag }
        // hands
        tickHands(rootView, dt)
        for h in tickHandlers { h(dt) }
        for d in doneFns { d() }
    }
    private func tickHands(_ v: WBNodeView, _ dt: CGFloat) {
        if v.node.compClass == "WB_PlayerAnimation" { v.handTick(dt) }
        for c in v.children { tickHands(c, dt) }
    }

    func relayout() {
        let sz: CGSize
        if let f = fixedRootSize { sz = f }
        else { sz = bounds.size == .zero ? STAGE_SIZE : bounds.size }
        rootView.layoutNode(CGRect(origin: .zero, size: sz))
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if rootView != nil {
            let sz = fixedRootSize ?? (bounds.size == .zero ? STAGE_SIZE : bounds.size)
            rootView.layoutNode(CGRect(origin: .zero, size: sz))
        }
    }

    /// Re-resolve text keys (after a language change) and refresh every label in the tree.
    func refreshAllText() {
        func rec(_ v: WBNodeView) {
            v.setNeedsDisplay()
            for c in v.children { rec(c) }
        }
        rec(rootView)
        relayout()
    }

    // MARK: lookup

    func find(_ name: String) -> WBNodeView? {
        if let v = search(rootView, name) { return v }
        return nil
    }
    private func search(_ v: WBNodeView, _ name: String) -> WBNodeView? {
        if v.node.name == name { return v }
        for c in v.children { if let r = search(c, name) { return r } }
        return nil
    }
    func findAll(_ name: String) -> [WBNodeView] {
        var out: [WBNodeView] = []
        func rec(_ v: WBNodeView) { if v.node.name == name { out.append(v) }; for c in v.children { rec(c) } }
        rec(rootView)
        return out
    }
    private func isButtonClass(_ cls: String) -> Bool { cls == "Button" || cls == "UINavButtonBase" }
    func button(named name: String?) -> WBNodeView? {
        if let n = name, !n.isEmpty {
            guard let v = find(n) else { return nil }
            if isButtonClass(v.node.cls) { return v }
            // find NavButton descendant or first button descendant
            if let nb = findDesc(v, where: { $0.node.name == "NavButton" && isButtonClass($0.node.cls) }) { return nb }
            if let b = findDesc(v, where: { isButtonClass($0.node.cls) }) { return b }
            return nil
        }
        if let nb = find("NavButton"), isButtonClass(nb.node.cls) { return nb }
        return findDesc(rootView, where: { isButtonClass($0.node.cls) && $0.onPress != nil })
            ?? findDesc(rootView, where: { isButtonClass($0.node.cls) })
    }
    func findDesc(_ v: WBNodeView, where pred: (WBNodeView) -> Bool) -> WBNodeView? {
        if pred(v) { return v }
        for c in v.children { if let r = findDesc(c, where: pred) { return r } }
        return nil
    }
    func onClick(_ name: String?, _ fn: @escaping () -> Void) {
        guard let b = button(named: name) else { return }
        b.onPress = fn
    }
    func setText(_ name: String, _ text: String) {
        guard let v = find(name) else { return }
        v.dynamicText = text
        v.setNeedsDisplay()
        relayout()
    }
    func setLoc(_ name: String, table: String, key: String) {
        if let s = TextDB.shared.text(table: table, key: key) { setText(name, s) }
    }
    func setImage(_ name: String, _ asset: String, keepSize: Bool = false) {
        guard let v = find(name) else { return }
        var brush = asDict(v.node.props["Brush"]) ?? [:]
        brush["ResourceObject"] = asset
        if !keepSize, let img = Res.shared.image(asset: asset) { brush["ImageSize"] = [img.size.width, img.size.height] }
        v.node.props["Brush"] = brush
        v.setNeedsDisplay()
    }
    func show(_ name: String, _ visible: Bool, _ onVis: Int = 3) {
        guard let v = find(name) else { return }
        v.visOverride = visible ? onVis : 1
        v.animVis = nil
        relayout()
    }
    func setVisibility(_ name: String, _ vis: Int) {
        guard let v = find(name) else { return }
        v.visOverride = vis
        v.setNeedsDisplay()
        relayout()
    }
    func setProp(_ name: String, _ key: String, _ value: Any) {
        guard let v = find(name) else { return }
        v.node.props[key] = value
        if key == "RenderTransform", let d = asDict(value) { v.rt = RenderTransformState(d); v.applyVisual() }
        v.setNeedsDisplay()
        if key == "Text" || key == "Font" || key == "ActiveWidgetIndex" { relayout() }
    }
    func setSwitcherIndex(_ name: String, _ idx: Int) {
        guard let v = find(name) else { return }
        v.node.props["ActiveWidgetIndex"] = idx
        relayout()
    }
    func setColor(_ name: String, _ c: DGColor) {
        guard let v = find(name) else { return }
        v.node.props["ColorAndOpacity"] = ["SpecifiedColor": [c.r, c.g, c.b, c.a]]
        v.setNeedsDisplay()
    }
    func setOpacity(_ name: String, _ o: CGFloat) {
        guard let v = find(name) else { return }
        v.node.props["RenderOpacity"] = o
        v.applyVisual()
    }
    func setBrushTint(_ name: String, _ c: DGColor) {
        guard let v = find(name) else { return }
        var b = asDict(v.node.props["Brush"]) ?? [:]
        b["TintColor"] = ["SpecifiedColor": [c.r, c.g, c.b, c.a]]
        v.node.props["Brush"] = b
        v.setNeedsDisplay()
    }
    func setEnabled(_ name: String?, _ en: Bool) {
        guard let b = button(named: name) else { return }
        setEnabled(b, en)
    }
    /// Scoped/button-level enable (UDGButton::SetIsEnabled): interaction gate + dimmed drawing + nav color.
    func setEnabled(_ b: WBNodeView?, _ en: Bool) {
        guard let b = b else { return }
        b.node.props.removeValue(forKey: "_disabled")
        if !en { b.node.props["_disabled"] = true }
        applyNavColor(b, focused: focusedButton === b)
        b.setNeedsDisplay()
    }

    // MARK: focus

    func focus(_ b: WBNodeView?, quiet: Bool = false) {
        if focusedButton === b { return }
        let old = focusedButton
        if let o = old {
            o.navFocused = false
            applyNavColor(o, focused: false)
            o.setNeedsDisplay()
        }
        focusedButton = b
        if let nb = b {
            nb.navFocused = true
            applyNavColor(nb, focused: true)
            nb.setNeedsDisplay()
        }
        if !quiet { onFocusChange?(b) }
    }
    private func applyNavColor(_ b: WBNodeView, focused: Bool) {
        guard let nt = findDesc(b, where: { $0.node.name == "NavText" }) else { return }
        if b.node.props["_disabled"] != nil {
            // disabled nav buttons keep their default text colour, dimmed (video: red "Continue" on grey brush)
            if let c = b.node.props["_navDefaultColor"] as? [Any] {
                let col = parseColor(c, .white)
                nt.node.props["ColorAndOpacity"] = ["SpecifiedColor": [col.r, col.g, col.b, col.a * 0.32]]
            } else if let st = asDict(b.node.props["WidgetStyle"]), let df = st["DisabledForeground"] {
                let col = parseColor(df, DGColor(r: 0.527, g: 0.527, b: 0.527, a: 1))
                nt.node.props["ColorAndOpacity"] = ["SpecifiedColor": [col.r, col.g, col.b, col.a]]
            } else {
                nt.node.props["ColorAndOpacity"] = ["SpecifiedColor": [0.527, 0.527, 0.527, 1]]
            }
            nt.setNeedsDisplay()
            return
        }
        let key = focused ? "_navNavColor" : "_navDefaultColor"
        if let c = b.node.props[key] as? [Any] {
            nt.node.props["ColorAndOpacity"] = ["SpecifiedColor": c]
        } else if let c = b.node.props[focused ? "TextNavigatedColor" : "TextDefaultColor"] as? [Any] {
            nt.node.props["ColorAndOpacity"] = ["SpecifiedColor": c]
        } else {
            nt.node.props["ColorAndOpacity"] = ["SpecifiedColor": [1, 1, 1, 1]]
        }
        nt.setNeedsDisplay()
    }

    // MARK: touch

    private func isInteractive(_ v: WBNodeView) -> Bool {
        var cur: WBNodeView? = v
        while let c = cur {
            if c.collapsed || c.visibility == 2 { return false }
            if c.effectiveOpacity <= 0.01 { return false }
            cur = c.nodeParent
        }
        return true
    }
    private func buttonHit(at point: CGPoint) -> WBNodeView? {
        var best: WBNodeView? = nil
        func rec(_ v: WBNodeView, _ topmost: Bool) {
            if v.collapsed || v.isHidden { return }
            // children drawn later are on top: visit in reverse
            for c in v.children.reversed() { rec(c, true) }
            if isButtonClass(v.node.cls), v.onPress != nil {
                let local = v.convert(point, from: self)
                if v.bounds.contains(local) && isInteractive(v) {
                    if best == nil { best = v }
                }
            }
        }
        rec(rootView, false)
        return best
    }
    private func sliderHit(at point: CGPoint) -> WBNodeView? {
        var best: WBNodeView? = nil
        func rec(_ v: WBNodeView) {
            if v.collapsed || v.isHidden { return }
            for c in v.children.reversed() { rec(c) }
            if v.node.cls == "Slider", isInteractive(v) {
                let local = v.convert(point, from: self)
                if v.bounds.contains(local) && best == nil { best = v }
            }
        }
        rec(rootView)
        return best
    }
    private func sliderFraction(_ v: WBNodeView, _ pt: CGPoint) -> CGFloat {
        let local = v.convert(pt, from: self)
        guard v.bounds.width > 0 else { return 0 }
        return min(1, max(0, (local.x - v.bounds.minX) / v.bounds.width))
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        beginTouch(at: t.location(in: self))
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        moveTouch(at: t.location(in: self))
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        endTouch(at: t.location(in: self))
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        cancelTouch()
    }

    private func beginTouch(at pt: CGPoint) {
        if let sl = sliderHit(at: pt) {
            pressCandidate = nil
            sliderDrag = sl
            onSliderChange?(sl, sliderFraction(sl, pt))
            return
        }
        if let b = buttonHit(at: pt) {
            if b.node.props["_disabled"] != nil { return }
            if focusedButton !== b {
                focus(b)
                if b.needsFocusFirst { pressCandidate = nil; return }
            }
            pressCandidate = b
            b.navPressed = true
            b.setNeedsDisplay()
        } else {
            pressCandidate = nil
            onBackgroundTap?()
        }
    }
    private func moveTouch(at pt: CGPoint) {
        if let sl = sliderDrag {
            onSliderChange?(sl, sliderFraction(sl, pt))
            return
        }
        guard let pc = pressCandidate else { return }
        let local = pc.convert(pt, from: self)
        let inside = pc.bounds.contains(local)
        if pc.navPressed != inside { pc.navPressed = inside; pc.setNeedsDisplay() }
    }
    private func endTouch(at pt: CGPoint) {
        if let sl = sliderDrag {
            sliderDrag = nil
            onSliderChange?(sl, sliderFraction(sl, pt))
            return
        }
        if let pc = pressCandidate {
            pc.navPressed = false
            pc.setNeedsDisplay()
            let local = pc.convert(pt, from: self)
            if pc.bounds.contains(local), isInteractive(pc) {
                if let hit = buttonHit(at: pt), hit === pc { pc.onPress?() }
                else if buttonHit(at: pt) == nil { pc.onPress?() }
            }
        }
        pressCandidate = nil
    }
    private func cancelTouch() {
        if let pc = pressCandidate { pc.navPressed = false; pc.setNeedsDisplay() }
        pressCandidate = nil
        sliderDrag = nil
    }

    // MARK: remote touch (live viewer)

    func dgRemoteTouchBegan(id: Int, point: CGPoint) {
        guard remoteTouchId == nil else { return }
        remoteTouchId = id
        beginTouch(at: point)
    }
    func dgRemoteTouchMoved(id: Int, point: CGPoint) {
        guard remoteTouchId == id else { return }
        moveTouch(at: point)
    }
    func dgRemoteTouchEnded(id: Int, point: CGPoint, cancelled: Bool) {
        guard remoteTouchId == id else { return }
        remoteTouchId = nil
        if cancelled { cancelTouch() } else { endTouch(at: point) }
    }

    // MARK: dynamic component helpers

    @discardableResult
    func addOverlay(_ node: WBNode, fullStage: Bool = true, below: WBNodeView? = nil) -> WBNodeView {
        if fullStage {
            node.slot = ["t": "CanvasPanelSlot", "LayoutData": [
                "Anchors": ["Minimum": [0.0, 0.0], "Maximum": [1.0, 1.0]],
                "Offsets": ["Left": 0.0, "Top": 0.0, "Right": 0.0, "Bottom": 0.0],
                "Alignment": [0.0, 0.0]
            ]]
        }
        let v = rootView.addDynamicChild(node, below: below)
        relayout()
        return v
    }
    func addComponent(_ name: String, overrides: JObj? = nil, fullStage: Bool = true, below: WBNodeView? = nil) -> WBNodeView? {
        guard let n = WBStore.shared.component(name, overrides: overrides) else { return nil }
        return addOverlay(n, fullStage: fullStage, below: below)
    }
    func removeScope(_ v: WBNodeView?) {
        guard let v = v else { return }
        v.removeDynamicFromTree()
        relayout()
    }
    func purgeScopes(under root: WBNodeView) {
        plays.removeAll { p in
            guard let sc = p.scope else { return false }
            return sc.isScopeDescendant(of: root)
        }
        movies.removeAll { m in
            if m.view.isScopeDescendant(of: root) { m.stop(); return true }
            return false
        }
    }
    func autoplayDynamic(_ v: WBNodeView) {
        if v.node.compClass == "WB_Common_Frame" {
            let auto = v.node.props["_autoPlayFadeIn"] as? Bool ?? true
            if auto { play("FadeIn", scope: v) }
        }
        for c in v.children { autoplayDynamic(c) }
    }
    func find(_ scope: WBNodeView, _ name: String) -> WBNodeView? {
        if scope.node.name == name { return scope }
        for c in scope.children { if let r = find(c, name) { return r } }
        return nil
    }
    func button(in scope: WBNodeView, named name: String) -> WBNodeView? {
        guard let v = find(scope, name) else { return nil }
        if isButtonClass(v.node.cls) { return v }
        return findDesc(v, where: { isButtonClass($0.node.cls) })
    }
    func setText(_ scope: WBNodeView?, _ name: String, _ text: String) {
        guard let scope = scope, let v = find(scope, name) else { return }
        v.dynamicText = text; v.setNeedsDisplay()
        relayout()
    }
    func setLoc(_ scope: WBNodeView?, _ name: String, table: String, key: String) {
        guard let scope = scope, let v = find(scope, name) else { return }
        if let s = TextDB.shared.text(table: table, key: key) { v.dynamicText = s; v.setNeedsDisplay(); relayout() }
    }
    func setImage(_ scope: WBNodeView?, _ name: String, _ asset: String, keepSize: Bool = false) {
        guard let scope = scope, let v = find(scope, name) else { return }
        var brush = asDict(v.node.props["Brush"]) ?? [:]
        brush["ResourceObject"] = asset
        if !keepSize, let img = Res.shared.image(asset: asset) { brush["ImageSize"] = [img.size.width, img.size.height] }
        v.node.props["Brush"] = brush
        v.setNeedsDisplay()
    }
    func setVis(_ scope: WBNodeView?, _ name: String, _ vis: Int) {
        guard let scope = scope, let v = find(scope, name) else { return }
        v.visOverride = vis; v.animVis = nil; v.isHidden = (vis == 1 || vis == 2); v.setNeedsDisplay()
        relayout()   // collapsed -> visible children need fresh frames (hidden ones were laid out at zero size)
    }
    func setVis(_ v: WBNodeView?, _ vis: Int) {
        guard let v = v else { return }
        v.visOverride = vis; v.animVis = nil; v.isHidden = (vis == 1 || vis == 2); v.setNeedsDisplay()
        relayout()
    }
    func setSwitcher(_ scope: WBNodeView?, _ name: String, _ idx: Int) {
        guard let scope = scope, let v = find(scope, name) else { return }
        v.node.props["ActiveWidgetIndex"] = idx; relayout()
    }
    func setColor(_ scope: WBNodeView?, _ name: String, _ c: DGColor) {
        guard let scope = scope, let v = find(scope, name) else { return }
        v.node.props["ColorAndOpacity"] = ["SpecifiedColor": [c.r, c.g, c.b, c.a]]
        v.setNeedsDisplay()
    }
    func setColor(_ v: WBNodeView?, _ c: DGColor) {
        guard let v = v else { return }
        v.node.props["ColorAndOpacity"] = ["SpecifiedColor": [c.r, c.g, c.b, c.a]]
        v.setNeedsDisplay()
    }
    func setTransform(_ scope: WBNodeView?, _ name: String, translation: CGPoint? = nil, angle: CGFloat? = nil, scale: CGPoint? = nil) {
        guard let scope = scope, let v = find(scope, name) else { return }
        var r = asDict(v.node.props["RenderTransform"]) ?? [:]
        if let t = translation { r["Translation"] = [t.x, t.y] }
        if let a = angle { r["Angle"] = a }
        if let s = scale { r["Scale"] = [s.x, s.y] }
        v.node.props["RenderTransform"] = r
        v.rt = RenderTransformState(r)
        v.applyVisual()
    }
    func applyTransform(_ v: WBNodeView?, translation: CGPoint? = nil, angle: CGFloat? = nil, scale: CGPoint? = nil) {
        guard let v = v else { return }
        if let t = translation { v.rt.translation = t }
        if let a = angle { v.rt.angle = a }
        if let s = scale { v.rt.scale = s }
        v.applyVisual()
    }
    func setProp(_ scope: WBNodeView?, _ name: String, _ key: String, _ value: Any) {
        guard let scope = scope, let v = find(scope, name) else { return }
        v.node.props[key] = value
        if key == "RenderTransform", let d = asDict(value) { v.rt = RenderTransformState(d); v.applyVisual() }
        if key == "Text" || key == "Font" || key == "ActiveWidgetIndex" { v.dynamicText = nil }
        v.setNeedsDisplay()
        relayout()
    }
    func setOpacity(_ v: WBNodeView?, _ o: CGFloat) {
        guard let v = v else { return }
        v.animOpacity = o; v.applyVisual()
    }
    func handChangeView(_ v: WBNodeView?, _ anim: String, loop: Bool, rate: CGFloat = 1, done: (() -> Void)? = nil) {
        guard let v = v else { done?(); return }
        v.handRate = rate
        v.handChange(anim, loop: loop, done: done)
    }

    // MARK: animations

    func animDef(_ name: String, scope: WBNodeView?) -> JObj? {
        if let s = scope, let a = s.compAnims[name] { return a }
        if let a = rootAnims[name] { return a }
        // search any component scope in tree with this anim (fallback)
        return nil
    }
    func play(_ anim: String, scope: WBNodeView? = nil, speed: CGFloat = 1, reverse: Bool = false, loops: Int = 1, done: (() -> Void)? = nil) {
        guard let def = animDef(anim, scope: scope) else { done?(); return }
        stop(anim, scope: scope)
        let len = num(def["len"], 0)
        let p = AnimPlay(anim: anim, scope: scope, len: len, speed: speed, reverse: reverse, loops: loops, done: done)
        plays.append(p)
        pose(anim, reverse ? len : 0, scope: scope)
    }
    func stop(_ anim: String, scope: WBNodeView? = nil) {
        plays.removeAll { $0.anim == anim && $0.scope === scope }
    }
    func pose(_ anim: String, _ t: CGFloat, scope: WBNodeView? = nil) {
        guard let def = animDef(anim, scope: scope) else { return }
        let base = scope ?? rootView!
        for trAny in arrv(def["tracks"]) {
            guard let tr = asDict(trAny) else { continue }
            let wn = strv(tr["w"]) ?? ""
            var target: WBNodeView?
            if wn.isEmpty { target = base }
            else {
                target = search(base, wn) ?? search(rootView, wn)
                // expanded component roots are renamed to the instance name (Card_11 ...); their
                // animation tracks still reference the blueprint root name (Overlay_13, Overlay_1, ...).
                if target == nil, base.node.compClass != nil, let rn = base.node.rootName, wn == rn { target = base }
                if target == nil, base.node.compClass == "WB_MainGame_SkillCard", wn == "Overlay_13" { target = base }
                if target == nil {
                    let cc = base.node.compClass ?? ""
                    if (cc == "WB_MainGame_DrawCard" && wn == "WB_MainGame_DrawCard_C_5")
                        || (cc == "WB_Choise" && wn == "WB_Choise_C_3")
                        || (cc == "WB_Coin" && wn == "WB_Coin_C_12")
                        || (cc == "WB_GameOver_StatusUp" && wn == "WB_GameOver_StatusUp_C_21") { target = base }
                }
            }
            guard let x = target else { continue }
            let prop = strv(tr["prop"]) ?? ""
            let ch = asDict(tr["ch"]) ?? [:]
            func val(_ key: String) -> CGFloat? {
                guard let o = asDict(ch[key]) else { return nil }
                if let k = asArr(o["k"]), !k.isEmpty { return curveValue(k, t) }
                if let d = o["d"], !(d is NSNull) { return num(d) }
                return nil
            }
            switch prop {
            case "RenderOpacity":
                if let f = val("FloatCurve") { x.animOpacity = f; x.applyVisual() }
            case "BlurStrength":
                if let f = val("FloatCurve") { x.blurOverride = f; x.setNeedsDisplay() }
            case "Visibility":
                if let raw = asDict(ch["raw"]), let vals = asArr(raw["Values"]), let times = asArr(raw["Times"]), !vals.isEmpty {
                    var v = intv(vals[0])
                    for (i, tm) in times.enumerated() where i < vals.count { if t >= num(tm) - 0.0001 { v = intv(vals[i]) } }
                    x.animVis = v
                    relayout()
                }
            case "RenderTransform":
                var r = x.rt
                if let f = val("Translation") { r.translation.x = f }
                if let f = val("Translation@1") { r.translation.y = f }
                if let f = val("Rotation") {
                    // UDGCardView::Tick1 keeps Image/DiscardShade at the card's Angle every frame,
                    // overriding the animation track's Rotation (which resets to 0).
                    if base.node.compClass == "WB_MainGame_SkillCard" && (wn == "Image" || wn == "DiscardShade") {
                        r.angle = num(base.node.props["Angle"], f)
                    } else { r.angle = f }
                }
                if wn != "Hand_L" && wn != "Hand_R" {
                    if let f = val("Scale") { r.scale.x = f }
                    if let f = val("Scale@1") { r.scale.y = f }
                }
                if let f = val("Shear") { r.shear.x = f }
                if let f = val("Shear@1") { r.shear.y = f }
                x.rt = r
                x.applyVisual()
            default: break
            }
        }
    }
    private func autoplayComponents(_ v: WBNodeView) {
        if v.node.compClass == "WB_Common_Frame" {
            let auto = v.node.props["_autoPlayFadeIn"] as? Bool ?? true
            if auto { play("FadeIn", scope: v) }
        }
        for c in v.children { autoplayComponents(c) }
    }

    // MARK: movies (frame sequences)

    @discardableResult
    func movie(_ name: String, frames: [UIImage], fps: CGFloat = 12, loop: Bool = false, chroma: Bool = false, onEnd: (() -> Void)? = nil) -> FrameMovie? {
        guard let v = find(name) else { onEnd?(); return nil }
        movies.removeAll { $0.view === v }
        let m = FrameMovie(view: v, frames: frames, fps: fps, loop: loop, chroma: chroma, onEnd: onEnd)
        movies.append(m)
        return m
    }
    func stopMovies() {
        for m in movies { m.stop() }
        movies.removeAll()
    }

    // MARK: hands

    func handChange(_ name: String, _ anim: String, loop: Bool, rate: CGFloat = 1, done: (() -> Void)? = nil) {
        guard let v = find(name), v.node.compClass == "WB_PlayerAnimation" else { done?(); return }
        v.handRate = rate
        v.handChange(anim, loop: loop, done: done)
    }
    func handBoth(_ name: String, _ two: Bool, offset: CGFloat = 0) {
        guard let v = find(name), v.node.compClass == "WB_PlayerAnimation" else { return }
        v.handSetBoth(two, offset: offset)
    }
    func handShowImage(_ name: String, _ show: Bool) {
        guard let v = find(name), v.node.compClass == "WB_PlayerAnimation" else { return }
        v.handSetShowMain(show)
    }
}

final class FrameMovie {
    let view: WBNodeView
    let frames: [UIImage]
    let fps: CGFloat
    let loop: Bool
    var t: CGFloat = 0
    var index: Int = -1
    var finished = false
    var endedFlag = false
    var onEnd: (() -> Void)? = nil
    var stopped = false
    init(view: WBNodeView, frames: [UIImage], fps: CGFloat, loop: Bool, chroma: Bool, onEnd: (() -> Void)?) {
        self.view = view; self.frames = frames; self.fps = fps; self.loop = loop; self.onEnd = onEnd
        view.chromaMovie = chroma
        apply(0)
    }
    func apply(_ i: Int) {
        guard i >= 0 && i < frames.count else { return }
        index = i
        var img = frames[i]
        if view.chromaMovie { img = ChromaKey.shared.key(img) }
        view.movieFrame = img
        view.setNeedsDisplay()
    }
    func tick(_ dt: CGFloat) {
        if stopped || frames.isEmpty || finished { return }
        t += dt
        let total = CGFloat(frames.count) / fps
        if t >= total {
            if loop {
                t = t.truncatingRemainder(dividingBy: total)
            } else {
                finished = true
                if let d = onEnd { onEnd = nil; d() }
                return
            }
        }
        let i = min(frames.count - 1, max(0, Int(t * fps)))
        if i != index { apply(i) }
    }
    func stop() { stopped = true; view.movieFrame = nil; view.setNeedsDisplay() }
}

final class ChromaKey {
    static let shared = ChromaKey()
    private var cache: [ObjectIdentifier: UIImage] = [:]
    private var cubeData: Data? = nil
    private func makeCube() -> Data {
        if let c = cubeData { return c }
        let dim = 32
        var data = [Float](repeating: 0, count: dim * dim * dim * 4)
        var idx = 0
        for b in 0..<dim {
            for g in 0..<dim {
                for r in 0..<dim {
                    let rf = Float(r) / Float(dim - 1), gf = Float(g) / Float(dim - 1), bf = Float(b) / Float(dim - 1)
                    // green screen key: remove green-dominant pixels
                    let a: Float = (gf > 0.35 && gf > rf * 1.35 && gf > bf * 1.35) ? 0 : 1
                    data[idx] = rf; data[idx + 1] = gf; data[idx + 2] = bf; data[idx + 3] = a
                    idx += 4
                }
            }
        }
        let d = Data(bytes: data, count: data.count * MemoryLayout<Float>.size)
        cubeData = d
        return d
    }
    /// Player hand frames (T_Player_*): drop the near-transparent chroma backdrop (alpha < 20 -> 0).
    func keyHand(_ img: UIImage?) -> UIImage? {
        guard let img = img else { return nil }
        let key = ObjectIdentifier(img)
        if let c = cache[key] { return c }
        guard let cg = img.cgImage else { return img }
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let cs = CGColorSpaceCreateDeviceRGB()
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: cs, bitmapInfo: info) else { return img }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        buf.withUnsafeMutableBytes { raw in
            let p = raw.bindMemory(to: UInt8.self)
            for i in stride(from: 3, to: w * h * 4, by: 4) where p[i] < 20 {
                p[i] = 0; p[i - 1] = 0; p[i - 2] = 0; p[i - 3] = 0
            }
        }
        guard let out = ctx.makeImage() else { return img }
        let res = UIImage(cgImage: out, scale: img.scale, orientation: img.imageOrientation)
        cache[key] = res
        return res
    }

    func key(_ img: UIImage) -> UIImage {
        let key = ObjectIdentifier(img)
        if let c = cache[key] { return c }
        guard let ci = CIImage(image: img), let f = CIFilter(name: "CIColorCube") else { return img }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(32, forKey: "inputCubeDimension")
        f.setValue(makeCube(), forKey: "inputCubeData")
        guard let out = f.outputImage else { return img }
        let ctx = CIContext(options: nil)
        guard let cg = ctx.createCGImage(out, from: ci.extent) else { return img }
        let res = UIImage(cgImage: cg, scale: img.scale, orientation: img.imageOrientation)
        cache[key] = res
        return res
    }
}
