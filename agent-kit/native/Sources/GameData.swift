import UIKit

// Presentation data loaded from the original game's JSON assets (data/Game/Gameplay/MainGame).
// The authoritative rules tables live in Rules.swift (ported from DGRules.cpp); this file only supplies
// presentation fields (icons, names, descriptions, videos, level tables, rule definitions).

struct DrinkDef {
    let num: Int            // 0..11 (D.*)
    let id: Int             // DrinkID (10..120)
    let name: String        // DrinkName
    let nameKey: String     // SYS_02BOT_<id>_00
    let abv: Int            // Alcohol field in JSON (display value; live ABV comes from Rules.abv_of)
    let tp: Int
    let icon: String        // T_BOTTLE_I_... texture name
    let special: Bool
    let transformOnly: Bool
    let ignorePerGlass: Bool
    let followsBartender: Bool
    let specialCard: Int?   // C.* index of the special trick added by this bottle
    var displayName: String { TextDB.shared.text(table: "Drink", key: nameKey) ?? name }
}

struct CardDef {
    let num: Int            // SkillItemID: 1..10 actives, 101..104 Demon's Liver, 201..204 Bad Buzz
    let type: Int           // C.* index
    let passive: Bool
    let rank: Int           // 0..3 for passives; 0 for actives (rank passed separately per hand card)
    let name: String
    let icons: [String]     // per-rank icon names
    let fallbackIcon: String
    let req: [Int]          // per-rank Required Alcohol (empty for passives)
    let rate: Int
    let video: String
    let script: String
    let reactionScript: String
    let afterCheerScript: String
    let descriptionImage: String
    let descriptionImageScale: CGFloat
    let canSelect: Bool
    let autoRemove: Bool
    let autoRemoveTurns: Int
    let special: Bool        // DA_SkillItemV2 bIsSpecial (DrawCards bottle-image rule)
}

struct LevelRow {
    let level: Int
    let xp: Int
    let xpHard: Int
    let alcoholMax: Int
    let trickCount: Int
    let handLimit: Int
    let lp: Int
    let soulCapacity: Int
    let soulVariety: Int
}

struct RoundInfo {
    let internalLevel: Int
    let famTableLevel: Int
    let famAlcoholMax: Int
    let rerollCostBaseOverride: Int
}

struct FamSkillWeight {
    let id: Int
    let weight: CGFloat
    let weightScaling: String
    let changeCost: Int
}

struct AdvanceInfo {
    let enabled: Bool
    let requiredKeyItems: [String]
    let requiredLevelWinCount: Int
    let requireScriptApproval: Bool
}

struct BGMBand {
    let minAlcohol: Int
    let sound: String
}

struct LevelInfo {
    let index: Int          // 1..5
    let rounds: [RoundInfo]
    let famSkills: [FamSkillWeight]
    let advance: AdvanceInfo
    let battleBGM: [BGMBand]
    let searchBGM: String
}

struct RuleDef {
    let id: Int             // 1..19 (matches R.* and FamSkillItem_00xx)
    let name: String
    let cutInCategory: String?  // Rule / Bottle / Card / nil
    let icon: String
    let requiredUnlockedDrinks: [Int]
    let requiredUnlockedSpecialDrinkCount: Int
    let requiredFamAlcoholPercent: Int
    let enabled: Bool
    var nameKey: String { String(format: "SYS_01RUL_%02d_00", id) }
    var bodyKey: String { String(format: "SYS_01RUL_%02d_01", id) }
    var displayName: String { TextDB.shared.text(table: "FamRule", key: nameKey) ?? name }
    var body: String { TextDB.shared.text(table: "FamRule", key: bodyKey) ?? "" }
}

struct TransformRule {
    let sourceType: Int
    let sourceDrink: Int    // D.*
    let sourceAlcoholType: Int
    let targetDrink: Int    // D.*
    let rate: Int
    let requireTargetUnlocked: Bool
}

struct DeckPattern {
    let strongDrinks: Int
    let weakDrinks: Int
    let weight: Int
}

struct HandCard {
    let uid: Int
    let type: Int
    let rank: Int
}

final class GameData {
    static let shared = GameData()

    let drinks: [DrinkDef]                 // index = D.* (0..11)
    let cards: [Int: CardDef]              // key = SkillItemID (1..10, 101..104, 201..204)
    let cardByType: [Int: CardDef]         // active cards keyed by C.* index
    let passiveCards: [Int: [CardDef]]     // passive cards keyed by C.* (ordered by rank)
    let levels: [LevelRow]
    let gameLevels: [LevelInfo]            // index 0 = Level 1
    let rules: [RuleDef]                   // index = rule id 1..19
    let initialAlcoholMax: Int
    let initialUnlockedDrinks: [Int]       // D.*
    let famAlcoholMaxMultiplier: CGFloat
    let famSkillsIgnoringFamAlcoholCondition: [Int]
    let famSkillComboWeightMultipliers: [Int: CGFloat]
    let trickCancelOffset: CGPoint
    let transformRules: [TransformRule]
    let deckPatterns: [DeckPattern]
    let checkSkillItem: Int
    let selfDestructTrick: Int
    let selfDestructUseCount: Int
    let famTableLevels: [Int]              // fam_table_level per G.level (1..5) is derived via Rules.fam_table_level

    private static func loadJSON(_ path: String) -> JObj? {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? JObj
    }

    /// "DA_Drink_0030 (Water)" or "DA_SkillItemV2_0001 (Check)" -> trailing integer of the asset name
    static func assetNumber(_ s: String?) -> Int? {
        guard let s = s, let r = s.range(of: "_(\\d+)", options: .regularExpression) else { return nil }
        return Int(s[r].dropFirst())
    }

    private init() {
        let dir = (Bundle.main.resourcePath ?? "") + "/data/Game/Gameplay/MainGame"
        func json(_ p: String) -> JObj? { GameData.loadJSON(p) }

        // ---- Drinks (DA_Drink_0010..0120) ----
        var ds: [DrinkDef] = []
        for i in 1...12 {
            let id = i * 10
            let d = json("\(dir)/Drink/DA_Drink_\(String(format: "%04d", id)).json") ?? [:]
            let drinkId = intv(d["DrinkID"], id)
            let special = boolv(d["bIsSpecial"], false) || drinkId >= 50
            var sp: Int? = nil
            if let s = strv(d["AdditionalSpecialSkill"]) {
                if let n = GameData.assetNumber(s), n >= 1 && n <= 10 { sp = n - 1 }
            }
            ds.append(DrinkDef(num: i - 1, id: id, name: strv(d["DrinkName"]) ?? "Drink",
                               nameKey: "SYS_02BOT_\(drinkId)_00",
                               abv: intv(d["Alcohol"], 0), tp: intv(d["TP"], 1),
                               icon: strv(d["Icon"]) ?? "", special: special,
                               transformOnly: boolv(d["bDrawOnlyByTransform"], false),
                               ignorePerGlass: boolv(d["bIgnorePerGlassAlcoholEffects"], false),
                               followsBartender: boolv(d["bAlcoholFollowsBartender"], false),
                               specialCard: sp))
        }
        self.drinks = ds

        // ---- Skill cards (DA_SkillItemV2_0001..0010 actives, 0101..0104 Demon's Liver, 0201..0204 Bad Buzz) ----
        var cs: [Int: CardDef] = [:]
        var byType: [Int: CardDef] = [:]
        var passive: [Int: [CardDef]] = [:]
        func loadCard(numId: Int, type: Int, passiveCard: Bool, passiveRank: Int) -> CardDef? {
            let d = json("\(dir)/SkillItem/DA_SkillItemV2_\(String(format: "%04d", numId)).json")
            guard let d = d else { return nil }
            let map = asDict(d["SkillDataMap"]) ?? [:]
            let active = asDict(map["ActiveSkill"])
            let buff = asDict(map["BuffDebuff"])
            let sk = active ?? buff ?? [:]
            let icons = (asArr(sk["Icons"]) ?? []).compactMap { strv($0) }
            let fallback = strv(d["Icon"]) ?? ""
            var reqs: [Int] = []
            if let rr = asArr(d["RankRequiredAlcohol"]) { reqs = rr.map { intv($0, 0) } }
            if reqs.isEmpty, let r = d["RequiredAlcohol"], !(r is NSNull) { reqs = [intv(r, 0)] }
            let canSel: Bool = {
                if let v = d["bCanSelect"] { return boolv(v, true) }
                return true
            }()
            let video = strv(sk["SkillVideo"]) ?? ""
            let script = strv(sk["SkillScript"]) ?? ""
            let reaction = strv(sk["ReactionScript"]) ?? ""
            let after = strv(sk["AfterCheerScript"]) ?? ""
            let c = CardDef(num: numId, type: type, passive: passiveCard, rank: passiveRank,
                            name: strv(d["ItemName"]) ?? "Trick", icons: icons, fallbackIcon: fallback,
                            req: reqs, rate: d["RandomDrawRate"] == nil ? 0 : intv(d["RandomDrawRate"], 0),
                            video: video, script: script, reactionScript: reaction, afterCheerScript: after,
                            descriptionImage: strv(d["DescriptionImage"]) ?? "",
                            descriptionImageScale: num(d["DescriptionImageScale"], 1),
                            canSelect: canSel,
                            autoRemove: boolv(d["bAutoRemove"], false),
                            autoRemoveTurns: intv(d["AutoRemoveRemainTurn"], 0),
                            special: boolv(d["bIsSpecial"], false))
            return c
        }
        let activeTypes: [(Int, Int)] = [
            (1, C.CHECK), (2, C.TWOHAND), (3, C.COOLOFF), (4, C.BLESSING), (5, C.BELL),
            (6, C.BREAK), (7, C.DOPING), (8, C.HEAVENHELL), (9, C.PUKEYKISS), (10, C.RESET)
        ]
        for (num, type) in activeTypes {
            if let c = loadCard(numId: num, type: type, passiveCard: false, passiveRank: 0) {
                cs[num] = c; byType[type] = c
            }
        }
        for r in 0..<4 {
            if let c = loadCard(numId: 101 + r, type: C.LIVER, passiveCard: true, passiveRank: r) {
                cs[101 + r] = c; passive[C.LIVER, default: []].append(c)
            }
            if let c = loadCard(numId: 201 + r, type: C.BADBUZZ, passiveCard: true, passiveRank: r) {
                cs[201 + r] = c; passive[C.BADBUZZ, default: []].append(c)
            }
        }
        self.cards = cs
        self.cardByType = byType
        self.passiveCards = passive

        // ---- Player level table DT_PlayerLevelStatus ----
        var lv: [LevelRow] = []
        if let t = json("\(dir)/DT_PlayerLevelStatus.json") {
            for k in 1...20 {
                if let d = asDict(t["\(k)"]) {
                    lv.append(LevelRow(level: k, xp: intv(d["XPToThisLevel"], 0), xpHard: intv(d["XPToThisLevelHard"], 0),
                                       alcoholMax: max(1, intv(d["AlcoholMax"], 15)), trickCount: intv(d["TrickCount"], 0),
                                       handLimit: max(1, intv(d["HandLimit"], 2)), lp: intv(d["LP"], 0),
                                       soulCapacity: intv(d["SoulCapacity"], 0), soulVariety: intv(d["SoulVariety"], 0)))
                }
            }
        }
        if lv.isEmpty { lv = [LevelRow(level: 1, xp: 0, xpHard: 0, alcoholMax: 15, trickCount: 0, handLimit: 2, lp: 0, soulCapacity: 3, soulVariety: 7)] }
        self.levels = lv

        // ---- Fam rule definitions (FamSkillItem_0001..0019) ----
        var rl: [RuleDef] = []
        for id in 1...19 {
            let f = "\(dir)/SkillItem/FamSkill/DA_FamSkillItem_\(String(format: "%04d", id)).json"
            let d = json(f) ?? [:]
            let unlocked = (asArr(d["RequiredUnlockedDrinks"]) ?? []).compactMap { GameData.assetNumber(strv($0)).map { ($0 - 10) / 10 } }
            let rule = RuleDef(id: id, name: strv(d["ItemName"]) ?? "", cutInCategory: strv(d["CutInCategory"]),
                               icon: strv(d["Icon"]) ?? "", requiredUnlockedDrinks: unlocked,
                               requiredUnlockedSpecialDrinkCount: intv(d["RequiredUnlockedSpecialDrinkCount"], 0),
                               requiredFamAlcoholPercent: intv(d["RequiredFamAlcoholPercent"], 0),
                               enabled: boolv(d["bIsEnabled"], true))
            rl.append(rule)
        }
        self.rules = rl

        // ---- DA_MainGameRule ----
        let rule = json("\(dir)/DA_MainGameRule.json") ?? [:]
        self.initialAlcoholMax = intv(rule["InitialAlcoholMax"], 14)
        self.initialUnlockedDrinks = (asArr(rule["InitialUnlockedDrinks"]) ?? []).compactMap {
            GameData.assetNumber(strv($0)).map { ($0 - 10) / 10 }
        }
        let hard = asDict(rule["HardModifiers"]) ?? [:]
        self.famAlcoholMaxMultiplier = num(hard["FamAlcoholMaxMultiplier"], 1)
        self.famSkillsIgnoringFamAlcoholCondition = (asArr(hard["FamSkillsIgnoringFamAlcoholCondition"]) ?? []).compactMap {
            GameData.assetNumber(strv($0))
        }
        var mults: [Int: CGFloat] = [:]
        for v in asArr(hard["FamSkillComboWeightMultipliers"]) ?? [] {
            let o = asDict(v) ?? [:]
            if let id = GameData.assetNumber(strv(o["SkillItem"])) { mults[id] = num(o["Multiplier"], 1) }
        }
        self.famSkillComboWeightMultipliers = mults
        let off = asDict(rule["TrickCancelButtonOffset"]) ?? [:]
        self.trickCancelOffset = CGPoint(x: num(off["X"], -190), y: num(off["Y"], -170))
        var tr: [TransformRule] = []
        for v in asArr(rule["DrinkTransformRules"]) ?? [] {
            let o = asDict(v) ?? [:]
            let sd = (GameData.assetNumber(strv(o["SourceDrink"])) ?? 10)
            let td = (GameData.assetNumber(strv(o["TargetDrink"])) ?? 30)
            tr.append(TransformRule(sourceType: intv(o["SourceType"], 0), sourceDrink: (sd - 10) / 10, sourceAlcoholType: intv(o["SourceAlcoholType"], 0),
                                    targetDrink: (td - 10) / 10, rate: intv(o["Rate"], 0), requireTargetUnlocked: boolv(o["bRequireTargetUnlocked"], false)))
        }
        self.transformRules = tr
        var dp: [DeckPattern] = []
        for v in asArr(rule["DrinkDeckPatterns"]) ?? [] {
            let o = asDict(v) ?? [:]
            dp.append(DeckPattern(strongDrinks: intv(o["StrongDrinkCount"], 0), weakDrinks: intv(o["WeakDrinkCount"], 0), weight: intv(o["Weight"], 0)))
        }
        self.deckPatterns = dp
        self.checkSkillItem = GameData.assetNumber(strv(rule["CheckSkillItem"])) ?? 1
        self.selfDestructTrick = GameData.assetNumber(strv(rule["SelfDestructTrick"])) ?? 3
        self.selfDestructUseCount = intv(rule["SelfDestructUseCount"], 3)

        // ---- DA_GameLevel_01..05 ----
        var gl: [LevelInfo] = []
        for i in 1...5 {
            let d = json("\(dir)/Level/DA_GameLevel_\(String(format: "%02d", i)).json") ?? [:]
            var rounds: [RoundInfo] = []
            for r in asArr(d["Rounds"]) ?? [] {
                let o = asDict(r) ?? [:]
                rounds.append(RoundInfo(internalLevel: intv(o["InternalLevel"], 0), famTableLevel: intv(o["FamTableLevel"], 0),
                                        famAlcoholMax: intv(o["FamAlcoholMax"], 0), rerollCostBaseOverride: intv(o["RerollCostBaseOverride"], 0)))
            }
            var fs: [FamSkillWeight] = []
            for r in asArr(d["FamSkillItems"]) ?? [] {
                let o = asDict(r) ?? [:]
                let id = GameData.assetNumber(strv(o["SkillItem"])) ?? 0
                fs.append(FamSkillWeight(id: id, weight: num(o["Weight"], 1), weightScaling: strv(o["WeightScaling"]) ?? "", changeCost: intv(o["ChangeCost"], 0)))
            }
            let adv = asDict(d["AdvanceCondition"]) ?? [:]
            var bgm: [BGMBand] = []
            for r in asArr(d["BattleBGMByAlcohol"]) ?? [] {
                let o = asDict(r) ?? [:]
                bgm.append(BGMBand(minAlcohol: intv(o["MinAlcohol"], 0), sound: strv(o["Sound"]) ?? ""))
            }
            gl.append(LevelInfo(index: i, rounds: rounds, famSkills: fs,
                                advance: AdvanceInfo(enabled: boolv(adv["bEnabled"], false),
                                                     requiredKeyItems: (asArr(adv["RequiredKeyItems"]) ?? []).compactMap { strv($0) },
                                                     requiredLevelWinCount: intv(adv["RequiredLevelWinCount"], 0),
                                                     requireScriptApproval: boolv(adv["bRequireScriptApproval"], false)),
                                battleBGM: bgm, searchBGM: strv(d["SearchBGM"]) ?? ""))
        }
        self.gameLevels = gl
        self.famTableLevels = []
    }

    func level(_ n: Int) -> LevelRow { levels.first { $0.level == n } ?? levels[0] }
    func card(_ id: Int) -> CardDef? { cards[id] }
    func gameLevel(_ n: Int) -> LevelInfo? {
        guard n >= 1 && n <= gameLevels.count else { return nil }
        return gameLevels[n - 1]
    }
    func rule(_ id: Int) -> RuleDef? {
        guard id >= 1 && id <= rules.count else { return nil }
        return rules[id - 1]
    }

    // MARK: - Card presentation (mirrors FDGCard::Icon/Title/Text/Need in DGMatchUI.cpp)

    /// Lookup by card type (C.*) and rank. Demon's Liver / Bad Buzz are passives keyed by rank.
    func cardDef(type: Int, rank: Int) -> CardDef? {
        if type == C.LIVER { return cards[101 + max(0, min(3, rank))] }
        if type == C.BADBUZZ { return cards[201 + max(0, min(3, rank))] }
        return cardByType[type] ?? cards[type + 1]
    }

    func cardTitle(type: Int, rank: Int) -> String {
        let def = cardDef(type: type, rank: rank)
        let num = def?.num ?? (type + 1)
        let txt = TextDB.shared
        if num > 100 {
            return txt.text(table: "Trick", key: String(format: "SYS_00TRK_%d_00_%02d", num, rank + 1)) ?? def?.name ?? ""
        }
        let a = txt.text(table: "Trick", key: String(format: "SYS_00TRK_%02d_00", num)) ?? def?.name ?? ""
        let b = txt.text(table: "Trick", key: String(format: "SYS_00TRK_00_%02d", rank + 1)) ?? ""
        return b.isEmpty ? a : "\(a) \(b)"
    }

    func cardText(type: Int, rank: Int) -> String {
        let def = cardDef(type: type, rank: rank)
        let num = def?.num ?? (type + 1)
        let r = (num > 100) ? 0 : max(0, min(3, rank))
        return TextDB.shared.text(table: "Trick", key: String(format: "SYS_00TRK_%02d_%02d", num, r + 1)) ?? ""
    }

    /// Icon asset path/name for a card of the given type+rank (FDGCard::Icon).
    func cardIcon(type: Int, rank: Int, faceDown: Bool = false) -> String {
        guard !faceDown, let def = cardDef(type: type, rank: rank) else { return "T_CARD_I_99_Background" }
        if !def.icons.isEmpty {
            return def.icons[max(0, min(rank, def.icons.count - 1))]
        }
        if !def.fallbackIcon.isEmpty { return def.fallbackIcon }
        return "T_CARD_I_99_Background"
    }

    func ruleIcon(_ id: Int) -> String {
        guard let r = rule(id) else { return "T_Bowl01_C" }
        let name = r.icon
        if Res.shared.image(asset: name) != nil { return name }
        // The FamSkill assets mostly reference T_Bowl01_C / RuleIcon (missing textures); the extracted
        // UI rule icons RuleIcon_01.. are available for the subset that has them.
        if Res.shared.image(asset: "RuleIcon_\(String(format: "%02d", id))") != nil {
            return "RuleIcon_\(String(format: "%02d", id))"
        }
        return ""
    }

    /// Rule cut-in key (mirrors UDGDirector::CutIn): combines the categories of the two active rules.
    func cutInKey(_ rules: [Int]) -> String {
        func cat(_ r: Int) -> String {
            switch r {
            case 1, 2, 13, 14, 17, 19: return "Rule"
            case 3, 4, 6, 8, 11: return "Bottle"
            case 7, 9, 12, 15, 16: return "Card"
            default: return ""
            }
        }
        let a = rules.count > 0 ? cat(rules[0]) : ""
        let b = rules.count > 1 ? cat(rules[1]) : ""
        if a.isEmpty && b.isEmpty { return "None" }
        if a.isEmpty || b.isEmpty { return a + b }
        let o: (String) -> Int = { $0 == "Bottle" ? 0 : $0 == "Rule" ? 1 : 2 }
        return o(a) <= o(b) ? a + b : b + a
    }
}
