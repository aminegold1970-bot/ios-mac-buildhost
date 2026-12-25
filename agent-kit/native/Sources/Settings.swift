import Foundation

// MARK: - Settings model (1.0.1 / 1.0.2)
// Mirrors UDGSettings + EDGSet + UDGUI defaults/ranges/options from the 1.2 game:
//   EDGSet order: Quality, WindowMode, Resolution, FrameRate, TextSpeed,
//   VolMaster, VolBGM, VolSE, VolVoice, Language, LookSensitivity, LookInvert,
//   Keyboard, SpecialEffect, SearchFOV, SearchSpeed (16 slots).
// Language is stored separately as a string (slot 9 stays 0, as in V[]).
// Persistence: UserDefaults "dg.settings.v" (16 ints) + "dg.settings.lang".

enum DGSet: Int, CaseIterable {
    case quality = 0
    case windowMode
    case resolution
    case frameRate
    case textSpeed
    case volMaster
    case volBGM
    case volSE
    case volVoice
    case language
    case lookSensitivity
    case lookInvert
    case keyboard
    case specialEffect
    case searchFOV
    case searchSpeed

    static let count = 16

    /// Volume-row items from WB_Setting (values stepped and shown as raw numbers).
    var isVolumeRow: Bool {
        switch self {
        case .volMaster, .volBGM, .volSE, .volVoice, .lookSensitivity, .searchFOV, .searchSpeed:
            return true
        default:
            return false
        }
    }

    /// Option-row items from WB_Setting (cycled over `Settings.options(for:)`).
    var isOptionRow: Bool {
        switch self {
        case .quality, .windowMode, .resolution, .frameRate, .textSpeed, .keyboard, .lookInvert, .specialEffect:
            return true
        default:
            return false
        }
    }

    /// Rows hidden on touch devices (no windowed mode): Row_WindowMode, Row_KeyboardLayout.
    var hiddenOnPhone: Bool { self == .windowMode || self == .keyboard }
}

struct DGSettingRange: Equatable {
    let min: Int
    let max: Int
    let step: Int
}

final class Settings {
    static let shared = Settings()

    static let defaultValuesKey = "dg.settings.v"
    static let defaultLanguageKey = "dg.settings.lang"

    /// UDGSettings::Defaults() on non-Android platforms.
    static let defaultValues: [Int] = {
        var d = [Int](repeating: 0, count: DGSet.count)
        d[DGSet.quality.rawValue] = 2
        d[DGSet.windowMode.rawValue] = 0
        d[DGSet.resolution.rawValue] = 4
        d[DGSet.frameRate.rawValue] = 1
        d[DGSet.textSpeed.rawValue] = 1
        d[DGSet.volMaster.rawValue] = 100
        d[DGSet.volBGM.rawValue] = 100
        d[DGSet.volSE.rawValue] = 100
        d[DGSet.volVoice.rawValue] = 100
        d[DGSet.language.rawValue] = 0
        d[DGSet.lookSensitivity.rawValue] = 30
        d[DGSet.lookInvert.rawValue] = 0
        d[DGSet.keyboard.rawValue] = 0
        d[DGSet.specialEffect.rawValue] = 1
        d[DGSet.searchFOV.rawValue] = 80
        d[DGSet.searchSpeed.rawValue] = 100
        return d
    }()

    static func defaults() -> [Int] { defaultValues }
    static let count = DGSet.count

    /// UDGUI::Resolutions() – size order, index is DGSet::Resolution.
    static let resolutions: [(w: Int, h: Int)] = [
        (854, 480), (1024, 576), (1280, 720), (1600, 900),
        (1920, 1080), (2560, 1440), (3840, 2160)
    ]
    static let resolutionLabels: [String] = resolutions.map { "\($0.w)×\($0.h)" }

    /// UDGUI::Languages() – code, text key suffix of SYS_05BTN_LNG_<key>.
    static let languages: [(code: String, key: String)] = [
        ("en", "000"), ("ja", "010"), ("zh-hans", "020"), ("zh-hant", "030"),
        ("ko", "040"), ("ru", "050"), ("fr", "060"), ("de", "070"),
        ("es", "080"), ("es-419", "090"), ("it", "100"), ("pt-br", "110"),
        ("pl", "120"), ("tr", "130"), ("th", "140")
    ]
    static var languageCodes: [String] { languages.map { $0.code } }

    /// BCS_TextTypeSpeed: a letter every .2 s, every .1 s, three letters every .1 s, all at once.
    static let textSpeedPerLetter: [Double] = [0.2, 0.1, 1.0 / 30.0, 0]
    /// Per-step look factors from DGSearch.cpp (multiplied by 3.75 for the mouse factor).
    static let lookSensitivitySteps: [Float] = [0.2, 0.4, 0.6, 0.8, 1, 1.25, 1.5, 1.75, 2, 2.5]
    static let lookSensitivityScale: Float = 3.75
    static let searchBaseSpeed: Float = 280

    private let defaults: UserDefaults
    private let valuesKey: String
    private let languageKey: String
    private(set) var values: [Int]
    private(set) var language: String

    init(defaults: UserDefaults = .standard, keyPrefix: String = "dg.settings") {
        self.defaults = defaults
        self.valuesKey = keyPrefix + ".v"
        self.languageKey = keyPrefix + ".lang"
        self.values = Settings.defaults()
        self.language = ""
        load()
    }

    // MARK: Metadata

    static func range(for s: DGSet) -> DGSettingRange {
        switch s {
        case .quality: return DGSettingRange(min: 0, max: 2, step: 1)
        case .windowMode: return DGSettingRange(min: 0, max: 2, step: 1)
        case .resolution: return DGSettingRange(min: 0, max: resolutions.count - 1, step: 1)
        case .frameRate: return DGSettingRange(min: 0, max: 2, step: 1)
        case .textSpeed: return DGSettingRange(min: 0, max: 3, step: 1)
        case .volMaster, .volBGM, .volSE, .volVoice: return DGSettingRange(min: 0, max: 100, step: 5)
        case .language: return DGSettingRange(min: 0, max: 0, step: 1)
        case .lookSensitivity: return DGSettingRange(min: 10, max: 100, step: 10)
        case .lookInvert: return DGSettingRange(min: 0, max: 1, step: 1)
        case .keyboard: return DGSettingRange(min: 0, max: 3, step: 1)
        case .specialEffect: return DGSettingRange(min: 0, max: 1, step: 1)
        case .searchFOV: return DGSettingRange(min: 70, max: 110, step: 5)
        case .searchSpeed: return DGSettingRange(min: 50, max: 130, step: 10)
        }
    }

    static func clamp(_ value: Int, for s: DGSet) -> Int {
        let r = range(for: s)
        return min(max(value, r.min), r.max)
    }

    /// UDGSettingMenu::Options(I) – localized labels for option rows; role lists for language; [] for volume rows.
    static func options(for s: DGSet) -> [String] {
        func ui(_ suffix: String) -> String { uiT("SYS_05BTN_SET_" + suffix) }
        switch s {
        case .quality: return ["075", "076", "077"].map(ui)
        case .windowMode: return ["078", "079", "080"].map(ui)
        case .resolution: return resolutionLabels
        case .frameRate: return ["081", "082", "083"].map(ui)
        case .textSpeed: return ["084", "085", "086", "087"].map(ui)
        case .keyboard: return ["071", "072", "073", "074"].map(ui)
        case .lookInvert, .specialEffect: return ["038", "037"].map(ui)
        case .language: return languageCodes.map { languageLabel($0) }
        case .volMaster, .volBGM, .volSE, .volVoice, .lookSensitivity, .searchFOV, .searchSpeed: return []
        }
    }

    static func optionLabel(_ s: DGSet, _ index: Int) -> String {
        let o = options(for: s)
        guard o.indices.contains(index) else { return "" }
        return o[index]
    }

    static func languageLabel(_ code: String) -> String {
        let c = code.isEmpty ? "en" : code.lowercased()
        guard let entry = languages.first(where: { $0.code.lowercased() == c }) else { return code }
        let label = uiT("SYS_05BTN_LNG_" + entry.key)
        return label.isEmpty ? entry.code : label
    }

    static func sanitizeLanguage(_ raw: String) -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        let low = s.lowercased()
        return languages.first(where: { $0.code.lowercased() == low })?.code ?? ""
    }

    static func sanitize(_ raw: [Int]) -> [Int] {
        var v = defaults()
        for i in 0..<min(DGSet.count, raw.count) {
            guard let s = DGSet(rawValue: i), s != .language else { continue }
            v[i] = clamp(raw[i], for: s)
        }
        v[DGSet.language.rawValue] = 0
        return v
    }

    // MARK: Persistence / apply

    private func load() {
        var v = Settings.defaults()
        if let saved = defaults.array(forKey: valuesKey) {
            for i in 0..<min(DGSet.count, saved.count) {
                if let n = saved[i] as? NSNumber { v[i] = n.intValue }
            }
        }
        values = Settings.sanitize(v)
        language = Settings.sanitizeLanguage(defaults.string(forKey: languageKey) ?? "")
    }

    func setValue(_ s: DGSet, _ raw: Int) {
        guard s != .language else { return }
        values[s.rawValue] = Settings.clamp(raw, for: s)
    }

    func setLanguage(_ raw: String) {
        language = Settings.sanitizeLanguage(raw)
        TextDB.shared.setLanguage(effectiveLanguage)
    }

    /// UDGUI::ApplySettings – replaces values (clamped) and language, applies text language.
    /// As in the original, `if (!Lang.IsEmpty() && Lang != FDGData::Language())`: an empty or
    /// unchanged language leaves the stored language alone (English default may stay "").
    /// Persisting is separate (`save()`), as in the original ApplySettings + SaveSettings.
    func apply(values newValues: [Int], language newLang: String) {
        values = Settings.sanitize(newValues)
        let l = Settings.sanitizeLanguage(newLang)
        if !l.isEmpty && l != effectiveLanguage { language = l }
        TextDB.shared.setLanguage(effectiveLanguage)
    }

    /// UDGUI::SaveSettings – UserDefaults "dg.settings.v" + "dg.settings.lang".
    func save() {
        defaults.set(values, forKey: valuesKey)
        defaults.set(language, forKey: languageKey)
    }

    /// Applies the currently stored values (launch side-effects: language).
    func applyCurrent() {
        apply(values: values, language: language)
    }

    var effectiveLanguage: String { language.isEmpty ? "en" : language }
    func value(_ s: DGSet) -> Int { values[s.rawValue] }
    var quality: Int { value(.quality) }
    var frameRate: Int { value(.frameRate) }
    var textSpeed: Int { value(.textSpeed) }
    var specialEffect: Bool { value(.specialEffect) != 0 }
    var lookInverted: Bool { value(.lookInvert) != 0 }

    // MARK: Derived values (DGSearch.cpp / DGMenus.cpp / DGUI.cpp)

    /// Frame rate limit: 0 -> 30 fps, 1 -> 60 fps, 2 -> V-Sync (0 = unlimited).
    var frameRateLimit: Int {
        switch frameRate {
        case 0: return 30
        case 1: return 60
        default: return 0
        }
    }
    var vSync: Bool { frameRate == 2 }

    var textSpeedDelay: Double {
        let i = max(0, min(3, textSpeed))
        return Settings.textSpeedPerLetter[i]
    }

    /// DGSearch.cpp: Steps[clamp(round(Get/10), 1, 10) - 1] * 3.75.
    var lookSensitivityIndex: Int {
        let step = Int((Double(value(.lookSensitivity)) / 10.0).rounded())
        return max(1, min(10, step)) - 1
    }
    var lookSensitivityFactor: Float {
        Settings.lookSensitivitySteps[lookSensitivityIndex] * Settings.lookSensitivityScale
    }
    var lookInvertFactor: Float { lookInverted ? -1 : 1 }
    /// Original mouse-look: moved * 0.07 * lookSensitivityFactor.
    var lookDegreesPerPoint: Float { 0.07 * lookSensitivityFactor }

    /// DGScript.cpp: FOV clamp(Get(SearchFOV), 70, 110).
    var searchFOV: Float { Float(Settings.clamp(value(.searchFOV), for: .searchFOV)) }
    /// DGSearch.cpp: 280 * clamp(Get(SearchSpeed), 50, 130) / 100 * W->Speed.
    var searchSpeedScale: Float { Float(Settings.clamp(value(.searchSpeed), for: .searchSpeed)) / 100 }
    var searchWalkSpeed: Float { Settings.searchBaseSpeed * searchSpeedScale }
    func walkSpeed(base: Float) -> Float { base * searchSpeedScale }

    /// DGUI::Vol(W) = VolMaster / 100 * Vol(W) / 100 (clamped 0...100).
    func volume(_ s: DGSet) -> Float {
        let master = Float(Settings.clamp(value(.volMaster), for: .volMaster)) / 100
        let row = Float(Settings.clamp(value(s), for: s)) / 100
        return master * row
    }
    var masterVolume: Float { Float(Settings.clamp(value(.volMaster), for: .volMaster)) / 100 }
    var bgmVolume: Float { volume(.volBGM) }
    var seVolume: Float { volume(.volSE) }
    var voiceVolume: Float { volume(.volVoice) }

    /// UDGOptionRow::Refresh / UDGVolumeRow::Refresh display strings for a pending value.
    static func displayValue(_ s: DGSet, _ raw: Int) -> String {
        let v = clamp(raw, for: s)
        if s.isVolumeRow {
            // UDGVolumeRow::Refresh: NavText = FromInt(V) + "%" for Row_SearchMoveSpeed only.
            return String(v) + (s == .searchSpeed ? "%" : "")
        }
        let opts = options(for: s)
        if s == .resolution {
            let i = max(0, min(v, opts.count - 1))
            return opts.indices.contains(i) ? opts[i] : ""
        }
        return opts.indices.contains(v) ? opts[v] : ""
    }

    /// UDGOptionRow::Refresh / UDGVolumeRow::Refresh display strings.
    func valueLabel(_ s: DGSet) -> String {
        if s == .language { return Settings.languageLabel(effectiveLanguage) }
        return Settings.displayValue(s, value(s))
    }
}

// MARK: - 1.0.1/1.0.2 Settings self-test (DG_V12SETTEST=1)
func v12_settings_selftest() {
    var passed = 0, failed = 0
    func log(_ ok: Bool, _ what: String) {
        if ok { passed += 1 } else { failed += 1 }
        NSLog("V12TEST SET %@ %@", ok ? "PASS" : "FAIL", what)
    }
    let suite = "dg.settings.selftest.\(ProcessInfo.processInfo.processIdentifier)"
    guard let defs = UserDefaults(suiteName: suite) else {
        NSLog("V12TEST SET FAIL cannot create UserDefaults suite \(suite)")
        return
    }
    defs.removePersistentDomain(forName: suite)
    TextDB.shared.setLanguage("en")

    // defaults
    let d = Settings.defaults()
    let expected = [2, 0, 4, 1, 1, 100, 100, 100, 100, 0, 30, 0, 0, 1, 80, 100]
    log(d == expected, "defaults \(d)")
    log(Settings.count == 16 && DGSet.allCases.count == 16 && d.count == 16, "16 DGSet slots in original order")

    // ranges
    var rdesc: [String] = []
    var rangesOK = true
    for s in DGSet.allCases {
        let r = Settings.range(for: s)
        rdesc.append("\(s)=\(r.min)...\(r.max)/\(r.step)")
        if s == .language {
            if r.min != 0 || r.max != 0 { rangesOK = false }
        } else if r.min < 0 || r.max < r.min || r.step <= 0 || (r.max - r.min) % r.step != 0 {
            rangesOK = false
        }
    }
    log(rangesOK, "ranges valid: " + rdesc.joined(separator: " "))
    log(Settings.range(for: .quality) == DGSettingRange(min: 0, max: 2, step: 1)
        && Settings.range(for: .resolution) == DGSettingRange(min: 0, max: 6, step: 1)
        && Settings.range(for: .volMaster) == DGSettingRange(min: 0, max: 100, step: 5)
        && Settings.range(for: .lookSensitivity) == DGSettingRange(min: 10, max: 100, step: 10)
        && Settings.range(for: .searchFOV) == DGSettingRange(min: 70, max: 110, step: 5)
        && Settings.range(for: .searchSpeed) == DGSettingRange(min: 50, max: 130, step: 10),
        "key ranges: quality 0..2, res 0..6, vol 0..100/5, lookSens 10..100/10, FOV 70..110/5, speed 50..130/10")

    // options
    log(Settings.options(for: .quality) == ["LOW", "MEDIUM", "HIGH"], "quality options LOW/MEDIUM/HIGH")
    log(Settings.options(for: .windowMode) == ["WINDOWED", "FULLSCREEN", "BORDERLESS"], "window options WINDOWED/FULLSCREEN/BORDERLESS")
    log(Settings.resolutionLabels == ["854×480", "1024×576", "1280×720", "1600×900", "1920×1080", "2560×1440", "3840×2160"]
        && Settings.options(for: .resolution) == Settings.resolutionLabels,
        "resolution options 7 sizes 854×480..3840×2160")
    log(Settings.options(for: .frameRate) == ["30FPS", "60FPS", "V-Sync"], "frame rate options 30FPS/60FPS/V-Sync")
    log(Settings.options(for: .textSpeed) == ["Slow", "Normal", "Fast", "MAX"], "text speed options Slow/Normal/Fast/MAX")
    log(Settings.options(for: .keyboard) == ["QWERTY", "COLEMAK", "DVORAK", "AZERTY"], "keyboard options QWERTY/COLEMAK/DVORAK/AZERTY")
    log(Settings.options(for: .lookInvert) == ["Off", "On"] && Settings.options(for: .specialEffect) == ["Off", "On"], "LookInvert/SpecialEffect options Off/On (038/037)")
    log(Settings.languageCodes == ["en", "ja", "zh-hans", "zh-hant", "ko", "ru", "fr", "de", "es", "es-419", "it", "pt-br", "pl", "tr", "th"],
        "15 languages en..th (\(Settings.languages.first?.key ?? "?")..\(Settings.languages.last?.key ?? "?"))")
    log(Settings.languageLabel("en") == "English" && Settings.languageLabel("ja") == "日本語", "language labels English/日本語")

    // derived defaults + clamping + apply
    let key = "dg.settings.test"
    let s = Settings(defaults: defs, keyPrefix: key)
    log(s.effectiveLanguage == "en" && s.language.isEmpty, "default language \"\" -> effective en")
    log(abs(s.lookSensitivityFactor - 2.25) < 0.001 && s.lookSensitivityIndex == 2, "lookSensitivity 30 -> step 0.6 * 3.75 = 2.25 (index 2)")
    log(abs(s.searchSpeedScale - 1.0) < 0.001 && s.searchFOV == 80 && abs(s.searchWalkSpeed - 280) < 0.01, "default search speed scale 1.0 (280), FOV 80")
    log(s.specialEffect && abs(s.textSpeedDelay - 0.1) < 0.001 && s.frameRateLimit == 60 && !s.vSync, "defaults SpecialEffect on, text 0.1 s/letter, 60 fps, vsync off")
    log(abs(s.masterVolume - 1.0) < 0.001 && abs(s.seVolume - 1.0) < 0.001 && abs(s.bgmVolume - 1.0) < 0.001 && abs(s.voiceVolume - 1.0) < 0.001,
        "default volumes master/SE/BGM/voice 1.0")

    var v = Settings.defaults()
    v[DGSet.quality.rawValue] = 9
    v[DGSet.windowMode.rawValue] = -3
    v[DGSet.resolution.rawValue] = 99
    v[DGSet.frameRate.rawValue] = 2
    v[DGSet.textSpeed.rawValue] = 3
    v[DGSet.volMaster.rawValue] = 50
    v[DGSet.volBGM.rawValue] = 100
    v[DGSet.volSE.rawValue] = 50
    v[DGSet.volVoice.rawValue] = 200
    v[DGSet.language.rawValue] = 7
    v[DGSet.lookSensitivity.rawValue] = 100
    v[DGSet.lookInvert.rawValue] = 1
    v[DGSet.keyboard.rawValue] = 9
    v[DGSet.specialEffect.rawValue] = 0
    v[DGSet.searchFOV.rawValue] = 200
    v[DGSet.searchSpeed.rawValue] = 130
    s.apply(values: v, language: "ja")
    log(s.value(.quality) == 2 && s.value(.windowMode) == 0 && s.value(.resolution) == 6 && s.value(.keyboard) == 3 && s.value(.language) == 0,
        "apply clamps option rows quality 9->2, window -3->0, res 99->6, keyboard 9->3, language slot 0")
    log(s.value(.volMaster) == 50 && s.value(.volVoice) == 100 && s.value(.lookSensitivity) == 100 && s.value(.searchFOV) == 110 && s.value(.searchSpeed) == 130,
        "apply clamps volumes/FOV/speed/lookSensitivity (50/100/100/110/130)")
    log(abs(s.seVolume - 0.25) < 0.001 && abs(s.bgmVolume - 0.5) < 0.001 && abs(s.voiceVolume - 0.5) < 0.001,
        "volume = master x row: 50% x 50% SE = 0.25, 50% x 100% BGM/voice = 0.5")
    log(abs(s.lookSensitivityFactor - 9.375) < 0.001 && s.lookInvertFactor == -1 && s.lookDegreesPerPoint > 0.6,
        "lookSensitivity 100 -> 2.5 * 3.75 = 9.375, invert -1")
    log(s.searchFOV == 110 && abs(s.searchSpeedScale - 1.3) < 0.001 && abs(s.searchWalkSpeed - 364) < 0.05,
        "search FOV 110, speed 130 -> scale 1.3 (280 * 1.3 = 364)")
    log(s.frameRateLimit == 0 && s.vSync && s.textSpeedDelay == 0 && !s.specialEffect,
        "frameRate 2 -> V-Sync (limit 0), textSpeed 3 -> 0 s/letter, SpecialEffect off")
    log(s.effectiveLanguage == "ja" && uiT("SYS_05BTN_SET_075") == "低", "language ja applied -> 075 label 低")
    s.apply(values: s.values, language: "")
    log(s.language == "ja" && s.effectiveLanguage == "ja", "apply with empty language keeps ja")

    // save -> load roundtrip
    s.save()
    let raw = (defs.array(forKey: key + ".v") ?? []).compactMap { ($0 as? NSNumber)?.intValue }
    log(raw == s.values && defs.string(forKey: key + ".lang") == "ja", "saved raw \(key).v [\(raw.count) ints] + language ja")
    let s2 = Settings(defaults: defs, keyPrefix: key)
    log(s2.values == s.values && s2.language == "ja" && s2.effectiveLanguage == "ja", "roundtrip reload identical values + language ja")

    // invalid saved data is clamped / sanitized
    let badKey = key + ".bad"
    defs.set([99, -5, 99, 99, 99, -1, 999, 50, 50, 7, 999, 9, 99, 9, 1, 999], forKey: badKey + ".v")
    defs.set("xx", forKey: badKey + ".lang")
    let sb = Settings(defaults: defs, keyPrefix: badKey)
    let expBad = [2, 0, 6, 2, 3, 0, 100, 50, 50, 0, 100, 1, 3, 1, 70, 130]
    log(sb.values == expBad, "load clamps invalid saved array -> \(sb.values)")
    log(sb.language.isEmpty && sb.effectiveLanguage == "en", "unknown saved language xx -> \"\" / en")

    let shortKey = key + ".short"
    defs.set([1], forKey: shortKey + ".v")
    let ss = Settings(defaults: defs, keyPrefix: shortKey)
    log(ss.value(.quality) == 1 && ss.value(.resolution) == 4 && ss.value(.searchSpeed) == 100,
        "short saved array keeps defaults for missing slots (quality 1, res 4, speed 100)")

    let langKey = key + ".lang2"
    defs.set("zh-Hant", forKey: langKey + ".lang")
    let sl = Settings(defaults: defs, keyPrefix: langKey)
    log(sl.language == "zh-hant" && sl.effectiveLanguage == "zh-hant", "language code canonicalized zh-Hant -> zh-hant")

    // display values (labels follow the active text language: check ja first, then English)
    let sd = Settings(defaults: defs, keyPrefix: key + ".display")
    sd.setValue(.searchSpeed, 120)
    sd.setValue(.resolution, 3)
    log(sd.valueLabel(.searchSpeed) == "120%" && sd.valueLabel(.resolution) == "1600×900" && sd.valueLabel(.quality) == "高",
        "value labels ja: searchSpeed 120%, resolution 1600×900, quality 高")
    TextDB.shared.setLanguage("en")
    log(sd.valueLabel(.quality) == "HIGH" && sd.valueLabel(.textSpeed) == "Normal", "value labels en: quality HIGH, textSpeed Normal")

    defs.removePersistentDomain(forName: suite)
    TextDB.shared.setLanguage(Settings.shared.effectiveLanguage)
    NSLog("V12TEST SET SUMMARY %@ %d/%d PASS", failed == 0 ? "PASS" : "FAIL", passed, passed + failed)
}
