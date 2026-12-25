import UIKit

final class WBNode {
    var name: String
    var cls: String
    var props: JObj
    var slot: JObj?
    var children: [WBNode] = []
    var compClass: String? = nil
    var rootName: String? = nil   // blueprint root name before instance renaming (animation tracks target it)
    var anims: [String: JObj] = [:]
    var defaults: JObj = [:]

    init(name: String, cls: String, props: JObj, slot: JObj?) {
        self.name = name; self.cls = cls; self.props = props; self.slot = slot
    }
}

final class WBScreenDef {
    let name: String
    let root: WBNode
    let anims: [String: JObj]
    let defaults: JObj
    init(name: String, root: WBNode, anims: [String: JObj], defaults: JObj) {
        self.name = name; self.root = root; self.anims = anims; self.defaults = defaults
    }
}

func mergeDeep(_ old: Any?, _ new: Any?) -> Any? {
    if let od = asDict(old), let nd = asDict(new) {
        var r = od
        for (k, v) in nd { r[k] = mergeDeep(r[k], v) }
        return r
    }
    return new ?? old
}

final class WBStore {
    static let shared = WBStore()
    private var rawCache: [String: JObj?] = [:]

    func raw(_ name: String) -> JObj? {
        if let c = rawCache[name] { return c }
        var out: JObj? = nil
        if let d = Res.shared.dataJSON("wb/\(name).json") as? JObj { out = d }
        rawCache[name] = out
        return out
    }
    func hasDef(_ cls: String) -> Bool { cls.hasPrefix("WB_") && raw(cls) != nil }

    private func parseNode(_ j: JObj) -> WBNode {
        let n = WBNode(name: strv(j["n"]) ?? "", cls: strv(j["c"]) ?? "", props: asDict(j["p"]) ?? [:], slot: asDict(j["slot"]))
        if let ch = j["ch"] as? [Any] { n.children = ch.compactMap { asDict($0).map { parseNode($0) } } }
        return n
    }
    private func animsDict(_ j: JObj) -> [String: JObj] {
        var out: [String: JObj] = [:]
        if let arr = j["anims"] as? [Any] {
            for a in arr { if let d = asDict(a), let n = d["n"] as? String { out[n] = d } }
        }
        return out
    }
    private func descendants(_ n: WBNode, _ out: inout [WBNode]) {
        out.append(n)
        for c in n.children { descendants(c, &out) }
    }
    private func findDesc(_ root: WBNode, _ name: String) -> WBNode? {
        var all: [WBNode] = []; descendants(root, &all)
        return all.first { $0.name == name }
    }

    /// Blueprint setup done by the small shared components' PreConstruct (see DGScreen.cpp)
    private func applyOverrides(_ root: WBNode, _ ov: JObj, defaults: JObj) {
        let mapText: [String: [String]] = [
            "ComponentText": ["NavText"], "LabelText": ["Label"], "In Text": ["TextBlock", "Text"],
            "TitleText": ["Text_Title"], "DescriptionText": ["Text_Description"],
            "HeadingText": ["HeadingTextBlock"], "HeadingSerifText": ["HeadingSerifTextBlock"],
            "Name": ["TextBlock_Name"]
        ]
        for (k, targets) in mapText {
            if let v = ov[k] {
                for t in targets { if let d = findDesc(root, t) { d.props["Text"] = v; break } }
            }
        }
        // size overrides
        if let sb = findDesc(root, "SizeBox_0") {
            if let w = ov["In Width Override"], num(w) > 0 { sb.props["WidthOverride"] = w; sb.props["bOverride_WidthOverride"] = true }
            if let h = ov["In Height Override"], num(h) > 0 { sb.props["HeightOverride"] = h; sb.props["bOverride_HeightOverride"] = true }
        }
        // button style
        if let nb = findDesc(root, "NavButton") {
            let src: String? = (ov["Button Style"] != nil) ? "Button Style" : (boolv(ov["bOverride_Style"]) ? "StyleOverride" : nil)
            if let s = src {
                var style = asDict(defaults[s]) ?? [:]
                if let v = asDict(ov[s]) { for (k, x) in v { style[k] = mergeDeep(style[k], x) } }
                nb.props["WidgetStyle"] = style
            }
            if boolv(ov["bUseTextColor"]), let nt = findDesc(root, "NavText") {
                let a = parseColor(ov["TextDefaultColor"], .white)
                let b = parseColor(ov["TextNavigatedColor"], .white)
                nt.props["ColorAndOpacity"] = ["SpecifiedColor": [a.r, a.g, a.b, a.a]]
                root.props["_navDefaultColor"] = [a.r, a.g, a.b, a.a]
                root.props["_navNavColor"] = [b.r, b.g, b.b, b.a]
                // the button widget handed to focus()/setEnabled() is NavButton, so keep the colours there too
                nb.props["_navDefaultColor"] = [a.r, a.g, a.b, a.a]
                nb.props["_navNavColor"] = [b.r, b.g, b.b, b.a]
            }
            if boolv(ov["bOverride_Font"]), let fo = ov["FontOverride"], let nt = findDesc(root, "NavText") {
                var f = asDict(nt.props["Font"]) ?? [:]
                if let fd = asDict(fo) {
                    if fd["Size"] == nil { f["Size"] = 24.0 }
                    for (k, v) in fd { f[k] = v }
                }
                nt.props["Font"] = f
            }
        }
        // generic: child named like the property
        let rootKeys: Set<String> = ["Visibility", "RenderTransform", "RenderOpacity", "RenderTransformPivot", "ColorAndOpacity", "bIsVariable", "ToolTipText", "bOverride_Cursor"]
        for (k, v) in ov {
            if rootKeys.contains(k) { root.props[k] = v; continue }
            if mapText[k] != nil || k == "Button Style" || k == "bOverride_Style" || k == "StyleOverride" || k == "In Width Override" || k == "In Height Override" || k == "bUseTextColor" || k == "TextDefaultColor" || k == "TextNavigatedColor" || k == "bOverride_Font" || k == "FontOverride" || k == "Font" { continue }
            if let d = findDesc(root, k) { d.props[k] = mergeDeep(d.props[k], v) }
            root.props[k] = v
        }
    }

    private func expand(_ node: WBNode, isRoot: Bool) -> WBNode {
        if !isRoot && node.cls.hasPrefix("WB_"), let def = raw(node.cls), let tj = asDict(def["tree"]) {
            let compRoot = parseNode(tj)
            compRoot.rootName = compRoot.name
            applyOverrides(compRoot, node.props, defaults: asDict(def["defaults"]) ?? [:])
            compRoot.name = node.name
            compRoot.slot = node.slot
            compRoot.compClass = node.cls
            compRoot.anims = animsDict(def)
            compRoot.defaults = asDict(def["defaults"]) ?? [:]
            if node.cls == "WB_Common_Frame" {
                let hasH = node.props["HeadingText"] != nil
                let hasS = node.props["HeadingSerifText"] != nil
                if let hr = findDesc(compRoot, "HeadingRoot") { hr.props["Visibility"] = hasH ? 3 : 1 }
                if let hs = findDesc(compRoot, "HeadingSerifTextBlock") { hs.props["Visibility"] = hasS ? 0 : 1 }
                if hasH, let hi = findDesc(compRoot, "HeadingFrameImage") {
                    hi.props["Brush"] = mergeDeep(hi.props["Brush"], ["ResourceObject": "/Game/Bacchus/Art/UI/Common/Texture/" + (hasS ? "FRAME_HEADING_SERIF" : "FRAME_HEADING_NORMAL")])
                }
                compRoot.props["_autoPlayFadeIn"] = boolv(node.props["bAutoPlayFadeIn"], boolv(compRoot.defaults["bAutoPlayFadeIn"], true))
            }
            if node.cls == "WB_UINavButton_Text", node.props["Button Style"] == nil, !boolv(node.props["bOverride_Style"]),
               let nb = findDesc(compRoot, "NavButton"), let st = asDict(asDict(def["defaults"])?["Button Style"]) {
                var style = st
                if let ov = asDict(node.props["StyleOverride"]) { for (k, x) in ov { style[k] = mergeDeep(style[k], x) } }
                nb.props["WidgetStyle"] = style
            }
            if node.cls == "WB_ChoiseHandItem_Right" { applyRightHandText(compRoot) }
            compRoot.children = compRoot.children.map { expand($0, isRoot: false) }
            return compRoot
        }
        node.children = node.children.map { expand($0, isRoot: false) }
        return node
    }

    func screen(_ name: String) -> WBScreenDef? {
        guard let d = raw(name), let tj = asDict(d["tree"]) else { return nil }
        let root = expand(parseNode(tj), isRoot: true)
        return WBScreenDef(name: name, root: root, anims: animsDict(d), defaults: asDict(d["defaults"]) ?? [:])
    }

    func component(_ name: String, overrides: JObj? = nil) -> WBNode? {
        guard let def = raw(name), let tj = asDict(def["tree"]) else { return nil }
        let root = parseNode(tj)
        if let ov = overrides, !ov.isEmpty { applyOverrides(root, ov, defaults: asDict(def["defaults"]) ?? [:]) }
        root.compClass = name
        root.anims = animsDict(def)
        root.defaults = asDict(def["defaults"]) ?? [:]
        if name == "WB_Common_Frame" {
            let hasH = overrides?["HeadingText"] != nil
            let hasS = overrides?["HeadingSerifText"] != nil
            if let hr = findDesc(root, "HeadingRoot") { hr.props["Visibility"] = hasH ? 3 : 1 }
            if let hs = findDesc(root, "HeadingSerifTextBlock") { hs.props["Visibility"] = hasS ? 0 : 1 }
            if hasH, let hi = findDesc(root, "HeadingFrameImage") {
                hi.props["Brush"] = mergeDeep(hi.props["Brush"], ["ResourceObject": "/Game/Bacchus/Art/UI/Common/Texture/" + (hasS ? "FRAME_HEADING_SERIF" : "FRAME_HEADING_NORMAL")])
            }
            root.props["_autoPlayFadeIn"] = boolv(overrides?["bAutoPlayFadeIn"], boolv(root.defaults["bAutoPlayFadeIn"], true))
        }
        if name == "WB_UINavButton_Text", overrides?["Button Style"] == nil, !boolv(overrides?["bOverride_Style"]),
           let nb = findDesc(root, "NavButton"), let st = asDict(root.defaults["Button Style"]) {
            nb.props["WidgetStyle"] = st
        }
        if name == "WB_ChoiseHandItem_Right" { applyRightHandText(root) }
        root.children = root.children.map { expand($0, isRoot: false) }
        return root
    }

    /// UDGRightHand::LanguageChanged: TextBox_Right shows the instance's Text_Right override
    /// (BeforeStart_V2 passes SYS_05BTN_ING_030); the raw component default is the XXXXXXXX placeholder.
    private func applyRightHandText(_ root: WBNode) {
        guard let tr = root.props["Text_Right"] ?? root.defaults["Text_Right"],
              let box = findDesc(root, "TextBox_Right") else { return }
        box.props["Text"] = tr
    }
}
