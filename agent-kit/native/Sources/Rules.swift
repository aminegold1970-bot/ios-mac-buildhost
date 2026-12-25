import Foundation

// Faithful Swift port of the original Drunken Goddess match rules (DGRules.h / DGRules.cpp of the reference
// implementation): state machine, tables, RNG, cards, drinks, Femme's Deception, souls and progression.
// Keep function names and arithmetic identical to the reference so behaviour can be compared step by step.

// MARK: - Constants

enum D {
    static let HELLMOUTH = 0, HELLQUILA = 1, WATER = 2, HELLSPIRYTUS = 3, LUCIFABSINTHE = 4, BELPHEMEAD = 5
    static let ASMORETTO = 6, SATAVODKA = 7, MAMMOTREAU = 8, LEVIAVIT = 9, BEELZEBOURBON = 10, ASTAQUILA = 11, COUNT = 12
}

enum C {
    static let CHECK = 0, TWOHAND = 1, COOLOFF = 2, BLESSING = 3, BELL = 4, BREAK = 5, DOPING = 6
    static let HEAVENHELL = 7, PUKEYKISS = 8, RESET = 9, LIVER = 10, BADBUZZ = 11, COUNT = 12
}

enum R {
    static let NONE = 0, DOUBLE = 1, TRIPLE = 2, CHASER = 3, HELLSPIRYTUS = 4, INFERNO = 5, ASTAQUILA = 6
    static let CHAOS = 7, SUDDEN = 8, BRAINFOG = 9, TEN = 10, ARMAGEDDON = 11, LIMIT = 12, DECREE = 13
    static let LASTCALL = 14, HANGOVER = 15, BLIND = 16, BLESSING = 17, PROHIBITION = 18, TAX = 19, COUNT = 20
}

let WHO_NONE = 0, WHO_PLAYER = 1, WHO_FAM = 2
let K_SILVER = 1, K_GOLD = 2, K_FRAGMENT = 4
let SP_GRAMOPHONE = 0, SP_GRAMOBOX = 1, SP_MIRROR = 2, SP_PAINT_R = 3, SP_PAINT_L = 4, SP_ARMOR = 5
let SP_SHELF = 6, SP_WALLET = 7, SP_TOILET = 8, SPOT_COUNT = 9
let RB_TABLE = 0, RB_BOX = 1, RB_BACKROOM = 2, RB_UNDER = 3, RB_CHEST = 4, RB_TOILET = 5, RB_ARMOR = 6
let RB_CHAIR = 7, RABBIT_SPOTS = 8
let HAND_MAX = 10
let SOUL_COUNT = 54
let SOUL_UNIQUE = 0, SOUL_COMMON = 1, SOUL_SPECIAL = 2
let APPEAR_WIN = 0, APPEAR_LOSE = 1, APPEAR_BOTH = 2

// MARK: - Tables (DGRules.cpp)

struct DrinkT {
    let name: String
    let abv: Int
    let special: Int
    let transform_only: Int
    let card: Int
    let img: Int
}

let drinks: [DrinkT] = [
    DrinkT(name: "Hellmouth", abv: 1, special: 0, transform_only: 0, card: -1, img: 0),
    DrinkT(name: "Hellquila", abv: 5, special: 0, transform_only: 0, card: -1, img: 0),
    DrinkT(name: "Water", abv: -3, special: 0, transform_only: 1, card: -1, img: 0),
    DrinkT(name: "Hellspirytus", abv: 9, special: 0, transform_only: 1, card: -1, img: 0),
    DrinkT(name: "Lucifabsinthe", abv: 1, special: 1, transform_only: 0, card: C.HEAVENHELL, img: 0),
    DrinkT(name: "Belphemead", abv: 1, special: 1, transform_only: 0, card: C.BELL, img: 0),
    DrinkT(name: "Asmoretto", abv: 1, special: 1, transform_only: 0, card: C.PUKEYKISS, img: 0),
    DrinkT(name: "Satavodka", abv: 5, special: 1, transform_only: 0, card: C.BREAK, img: 0),
    DrinkT(name: "Mammotreau", abv: 5, special: 1, transform_only: 0, card: C.BLESSING, img: 0),
    DrinkT(name: "Leviavit", abv: 5, special: 1, transform_only: 0, card: C.RESET, img: 0),
    DrinkT(name: "Beelzebourbon", abv: 5, special: 1, transform_only: 0, card: C.DOPING, img: 0),
    DrinkT(name: "Astaquila", abv: 0, special: 0, transform_only: 1, card: -1, img: 0),
]

struct CardT {
    let name: String
    let req: [Int]
    let relative: Int
    let passive: Int
    let img: Int
}

let cards: [CardT] = [
    CardT(name: "Check", req: [1, 13, 25, 37], relative: 0, passive: 0, img: 0),
    CardT(name: "Double-Fist", req: [2, 14, 26, 38], relative: 0, passive: 0, img: 0),
    CardT(name: "Cool Off", req: [2, 14, 26, 38], relative: 0, passive: 0, img: 0),
    CardT(name: "Demon's Blessing", req: [10, 22, 34, 46], relative: 0, passive: 0, img: 0),
    CardT(name: "Bell of Confusion", req: [10, 22, 34, 46], relative: 0, passive: 0, img: 0),
    CardT(name: "Breakthrough", req: [2, 14, 26, 38], relative: 0, passive: 0, img: 0),
    CardT(name: "Doping", req: [1, 13, 25, 37], relative: 0, passive: 0, img: 0),
    CardT(name: "Heaven or Hell", req: [2, 14, 26, 38], relative: 0, passive: 0, img: 0),
    CardT(name: "Pukey Kiss", req: [-4, -3, -2, -1], relative: 1, passive: 0, img: 0),
    CardT(name: "Resetting Shot", req: [2, 14, 26, 38], relative: 0, passive: 0, img: 0),
    CardT(name: "Demon's Liver", req: [0, 0, 0, 0], relative: 0, passive: 1, img: 0),
    CardT(name: "Bad Buzz", req: [0, 0, 0, 0], relative: 0, passive: 1, img: 0),
]

struct GlassT: Codable {
    var drink: Int
    var abv: Int
    var known: Bool
    var removed: Bool
    var taken: Int
    var taken2: Int
}

struct HCardT: Codable {
    var type: Int
    var rank: Int
    var turns: Int
    var sealed: Int
}

struct GameState: Codable {
    // progress (saved)
    var level = 0, round = 0, wins = 0, difficulty = 0
    var lives = 0, coins = 0
    var p_level = 0, xp = 0, run_xp = 0, persist_max = 0
    var unlocked: Int = 0
    var rank: [Int] = Array(repeating: 0, count: C.COUNT)
    // match
    var p_alc = 0, p_max = 0, f_alc = 0, f_max = 0
    var gauge = 0
    var turn = 0, rerolls = 0, free_changes = 0
    var glasses_drunk = 0
    var bottles: [Int] = [0, 0, 0]
    var glass: [GlassT] = (0..<3).map { _ in GlassT(drink: 0, abv: 0, known: false, removed: false, taken: WHO_NONE, taken2: WHO_NONE) }
    var hand: [HCardT] = []
    var hand_n = 0
    var hand_limit = 0
    var last_bonus: [Int] = [0, 0, 0]
    var last_coin = 0
    // Femme's Deception
    var rule: [Int] = [0, 0]
    var sugg: [Int] = [0, 0]
    var sugg_cost = 0
    var rule_changes = 0
    var mult = 1, cu_mult = 1, cg_mult = 1, gauge_mult = 1
    var req_add = 0
    var tax = 0
    var limit_type = 0
    var blind = false, decree = false, lastcall = false, blessing = false, chaser = false, hellsp = false
    var armageddon = false, inferno = false, sudden = false, astaquila = false
    // pending effects
    var pukey_rank = -1
    var extra_checks = 0
    var pukey_now = false
    var fragment = false
    // souls and key items
    var soul_n: [Int] = Array(repeating: 0, count: 64)
    var keys = 0, keys_ever = 0
    var level_wins = 0
    var tip_lust = false
    var nr_cg = 0, nr_free = 0, nr_max = 0, nr_req = 0, nr_draw = 0
    var nr_draw_mask = 0, nr_boost = 0
    var round_cg = 1, round_req = 0
    var round_boost = 0
    // search mode
    var search_win = false
    var searches = 0, max_searches = 0
    var spot_soul: [Int] = Array(repeating: -1, count: SPOT_COUNT)
    var old_rabbit: Int = 0
    var memos = 0
    var bar_drink_used = false, bar_drink_pending = false
    var last_p_alc = 0
    // story
    var endings = 0, endings_run = 0
    var tips = 0
    var paintings = 0
    var one_nights = 0
    var cooloff_uses = 0
    var seen_opening = false, fam_in_room = false, in_room = false, morning_talk = false
    var docs_read = false, level_approved = false, level_advanced = false
    // later fields
    var rabbit: [Int] = Array(repeating: -2, count: RABBIT_SPOTS)
    var challenge = false, ch_l4 = false
    var ch_round = 0, ch_max_il = 0
    var f_phase = 0
    var doping_rank = -1
    var where_ = 0
    var retry = false
    var rabbits_met = 0
    var tip_bits: UInt32 = 0
    var round_max = 0
    var recent: [Int] = [0, 0, 0, 0, 0]
    var recent_n = 0
    var fam_won = false
}

var G = GameState()
var mod_free = false

// MARK: - RNG (xorshift32; frand() mirrors FMath::FRand's 15-bit resolution)

private var rs: UInt32 = 0x2545F491

func rng_seed(_ s: UInt32) { rs = s != 0 ? s : 0x2545F491 }

func rng() -> UInt32 {
    rs ^= rs << 13
    rs ^= rs >> 17
    rs ^= rs << 5
    return rs
}

func rnd(_ n: Int) -> Int { n > 0 ? Int(rng() % UInt32(n)) : 0 }

func frand() -> Float { Float(rng() & 0x7fff) / 32767.0 }

// MARK: - Level tables (DT_PlayerLevelStatus)

let MAX_PLEVEL = 20
let lv_xp: [Int] = [0, 0, 30, 33, 37, 41, 45, 50, 54, 59, 64, 69, 75, 80, 86, 92, 98, 105, 111, 118, 125]
let lv_xp_hard: [Int] = [0, 0, 33, 38, 44, 50, 57, 64, 71, 79, 87, 96, 105, 114, 124, 134, 145, 156, 167, 179, 191]
let lv_alc: [Int] = [0, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34]
let lv_trick: [Int] = [0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 2]
let lv_hand: [Int] = [0, 2, 3, 3, 3, 3, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 6, 6, 6, 6, 7]
let lv_lp: [Int] = [0, 0, 0, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3]

// DA_GameLevel_0N: FamAlcoholMax per round, RerollCostBase
let fam_max: [[Int]] = [[6, 12, 18], [36, 42, 48], [66, 72, 78], [108, 138, 168], [6, 7, 8]]
let reroll_base: [Int] = [10, 20, 30, 40, 50]
let ch_max: [Int] = [6, 23, 42, 62, 83, 105, 128, 152, 177, 203, 230, 258]

func fam_max_base() -> Int {
    if !G.challenge { return fam_max[G.level - 1][G.round - 1 < 3 ? G.round - 1 : 2] }
    let k = G.round / 9
    return ch_max[k] + (k != 0 ? G.round % 9 : G.round - 1)
}

func fam_table_level() -> Int {
    if !G.challenge { return G.level }
    if G.ch_l4 && G.ch_round == G.round { return 4 }
    return G.round <= 26 ? 1 : G.round <= 53 ? 2 : 3
}

func final_win_next() -> Bool {
    G.challenge ? G.level_wins + 1 >= 99 : G.level == 4 && G.level_wins + 1 >= 3
}

private func skip_cost(_ n: Int) -> Int { n == 5 ? 400 : 800 }

func challenge_can_skip(_ n: Int) -> Bool {
    G.challenge && G.coins >= skip_cost(n) && G.level_wins + 1 + n <= 99
}

func challenge_skip(_ n: Int) {
    if !challenge_can_skip(n) { return }
    add_coins(-skip_cost(n))
    G.level_wins += n
    G.round = G.level_wins + 1
    G.ch_round = 0
    G.ch_l4 = false
}

// DA_GameLevel_0N.FamSkillItems: rule, weight x2, WeightScaling (2 = HalfDouble), ChangeCost
struct Fsi { let r: Int; let w2: Int; let scaling: Int; let cost: Int }

let fs1: [Fsi] = [Fsi(r: 1, w2: 4, scaling: 0, cost: 100), Fsi(r: 3, w2: 1, scaling: 0, cost: 50), Fsi(r: 4, w2: 4, scaling: 0, cost: 100),
                  Fsi(r: 5, w2: 2, scaling: 0, cost: 50), Fsi(r: 7, w2: 2, scaling: 0, cost: 100)]
let fs2: [Fsi] = [Fsi(r: 1, w2: 2, scaling: 0, cost: 100), Fsi(r: 3, w2: 1, scaling: 0, cost: 50), Fsi(r: 8, w2: 3, scaling: 0, cost: 100),
                  Fsi(r: 19, w2: 3, scaling: 0, cost: 200), Fsi(r: 9, w2: 3, scaling: 0, cost: 200), Fsi(r: 5, w2: 2, scaling: 0, cost: 50),
                  Fsi(r: 7, w2: 2, scaling: 0, cost: 100)]
let fs3: [Fsi] = [Fsi(r: 2, w2: 2, scaling: 0, cost: 100), Fsi(r: 8, w2: 2, scaling: 0, cost: 100), Fsi(r: 9, w2: 2, scaling: 0, cost: 200),
                  Fsi(r: 11, w2: 3, scaling: 0, cost: 200), Fsi(r: 12, w2: 3, scaling: 0, cost: 200), Fsi(r: 19, w2: 3, scaling: 0, cost: 200),
                  Fsi(r: 13, w2: 3, scaling: 0, cost: 200), Fsi(r: 6, w2: 4, scaling: 0, cost: 200), Fsi(r: 14, w2: 2, scaling: 2, cost: 300),
                  Fsi(r: 5, w2: 2, scaling: 0, cost: 50), Fsi(r: 7, w2: 2, scaling: 0, cost: 100)]
let fs4: [Fsi] = [Fsi(r: 2, w2: 2, scaling: 0, cost: 100), Fsi(r: 8, w2: 2, scaling: 0, cost: 100), Fsi(r: 9, w2: 2, scaling: 0, cost: 200),
                  Fsi(r: 11, w2: 2, scaling: 0, cost: 200), Fsi(r: 12, w2: 2, scaling: 0, cost: 200), Fsi(r: 19, w2: 3, scaling: 0, cost: 200),
                  Fsi(r: 13, w2: 3, scaling: 0, cost: 200), Fsi(r: 14, w2: 2, scaling: 2, cost: 300), Fsi(r: 15, w2: 3, scaling: 0, cost: 200),
                  Fsi(r: 16, w2: 3, scaling: 0, cost: 200), Fsi(r: 6, w2: 4, scaling: 0, cost: 200), Fsi(r: 17, w2: 3, scaling: 0, cost: 300),
                  Fsi(r: 5, w2: 2, scaling: 0, cost: 50), Fsi(r: 7, w2: 2, scaling: 0, cost: 100)]
let fs5: [Fsi] = fs4
let fsk: [[Fsi]] = [fs1, fs2, fs3, fs4, fs5]

// FamSkillCombos: a, b (0,0 = random pair), scaling, ChangeCost
struct Fsc { let a: Int; let b: Int; let scaling: Int; let cost: Int }

let fc2: [Fsc] = [Fsc(a: 8, b: 9, scaling: 0, cost: 210), Fsc(a: 1, b: 19, scaling: 0, cost: 210), Fsc(a: 8, b: 7, scaling: 0, cost: 210),
                  Fsc(a: 8, b: 1, scaling: 0, cost: 140), Fsc(a: 3, b: 19, scaling: 0, cost: 175), Fsc(a: 0, b: 0, scaling: 0, cost: 0)]
let fc3: [Fsc] = [Fsc(a: 2, b: 12, scaling: 0, cost: 210), Fsc(a: 19, b: 11, scaling: 0, cost: 280), Fsc(a: 14, b: 19, scaling: 2, cost: 350),
                  Fsc(a: 14, b: 12, scaling: 2, cost: 350), Fsc(a: 14, b: 9, scaling: 2, cost: 350), Fsc(a: 13, b: 11, scaling: 0, cost: 280),
                  Fsc(a: 13, b: 6, scaling: 0, cost: 280), Fsc(a: 13, b: 2, scaling: 0, cost: 210), Fsc(a: 0, b: 0, scaling: 0, cost: 0)]
let fc4: [Fsc] = [Fsc(a: 17, b: 11, scaling: 0, cost: 350), Fsc(a: 17, b: 6, scaling: 0, cost: 350), Fsc(a: 17, b: 2, scaling: 0, cost: 280),
                  Fsc(a: 15, b: 19, scaling: 0, cost: 280), Fsc(a: 15, b: 9, scaling: 0, cost: 280), Fsc(a: 15, b: 2, scaling: 0, cost: 210),
                  Fsc(a: 2, b: 12, scaling: 0, cost: 210), Fsc(a: 19, b: 11, scaling: 0, cost: 280), Fsc(a: 14, b: 19, scaling: 2, cost: 350),
                  Fsc(a: 14, b: 12, scaling: 2, cost: 350), Fsc(a: 14, b: 9, scaling: 2, cost: 350), Fsc(a: 13, b: 11, scaling: 0, cost: 280),
                  Fsc(a: 13, b: 6, scaling: 0, cost: 280), Fsc(a: 13, b: 2, scaling: 0, cost: 210), Fsc(a: 0, b: 0, scaling: 0, cost: 0)]
let fcomb: [[Fsc]?] = [nil, fc2, fc3, fc4, nil]
let combo_pct: [Int] = [0, 40, 70, 100, 0]

// MARK: - Coins

func add_coins(_ n: Int) {
    G.coins += n
    if G.coins < 0 { G.coins = 0 }
    if G.coins > 999 { G.coins = 999 }
}

func gained(_ n: Int) -> Int { n > 0 ? n * G.cg_mult * G.round_cg : n }
func spent(_ n: Int) -> Int { n * G.cu_mult }

// MARK: - XP

@discardableResult
func apply_xp() -> Int {
    G.xp += G.run_xp
    G.run_xp = 0
    let t = G.difficulty != 0 ? lv_xp_hard : lv_xp
    var cum = 0
    var lv = MAX_PLEVEL
    for L in 1...MAX_PLEVEL {
        cum += t[L]
        if G.xp < cum { lv = L - 1 < 1 ? 1 : L - 1; break }
    }
    let old = G.p_level
    if lv > G.p_level {
        G.lives += lv_lp[lv] - lv_lp[G.p_level]
        if G.lives > lv_lp[lv] { G.lives = lv_lp[lv] }
        G.p_level = lv
    }
    G.hand_limit = hand_limit_calc()
    return G.p_level - old
}

func xp_to_next() -> Int {
    if G.p_level >= MAX_PLEVEL { return 0 }
    let t = G.difficulty != 0 ? lv_xp_hard : lv_xp
    var cum = 0
    for L in 1...(G.p_level + 1) { cum += t[L] }
    return cum - G.xp
}

func xp_span() -> Int {
    if G.p_level >= MAX_PLEVEL { return 0 }
    return (G.difficulty != 0 ? lv_xp_hard : lv_xp)[G.p_level + 1]
}

// MARK: - Cards

/// GetAdditionalSkillRandom over Check 70 / Double-Fist 20 / Cool Off 10 (decay 1.0 / 0.7 / 0.7)
func pick_basic_card() -> Int {
    var w: [Float] = [70, 20, 10]
    for i in 0..<G.hand_n {
        if G.hand[i].type == C.TWOHAND { w[1] *= 0.7 }
        else if G.hand[i].type == C.COOLOFF { w[2] *= 0.7 }
    }
    let r = Float(rng() & 0x7fff) / 32768.0 * (w[0] + w[1] + w[2])
    return r < w[0] ? C.CHECK : r < w[0] + w[1] ? C.TWOHAND : C.COOLOFF
}

func add_card(_ type: Int, _ rank: Int, _ turns: Int) {
    if G.hand_n >= HAND_MAX { return }
    let c = HCardT(type: type, rank: rank, turns: turns, sealed: 0)
    if G.hand.count > G.hand_n { G.hand[G.hand_n] = c } else { G.hand.append(c) }
    G.hand_n += 1
}

func remove_card(_ i: Int) {
    if i < 0 || i >= G.hand_n { return }
    var j = i
    while j < G.hand_n - 1 { G.hand[j] = G.hand[j + 1]; j += 1 }
    G.hand_n -= 1
}

private func threshold(_ type: Int, _ r: Int) -> Int {
    if mod_free { return 0 }
    var prev = 0, v = 0
    var i = 0
    while i <= r {
        v = cards[type].req[min(i, 3)]
        if cards[type].relative != 0 { v = G.p_max > 0 ? (v + G.p_max < 0 ? 0 : v + G.p_max) : 0 }
        if v < 0 { v = 0 }
        if v < prev { v = prev }
        prev = v
        i += 1
    }
    v += G.req_add + G.round_req
    return v < 0 ? 0 : v
}

func card_need(_ type: Int, _ r: Int) -> Int { threshold(type, r) }

func card_rank(_ i: Int) -> Int {
    let t = G.hand[i].type
    if cards[t].passive != 0 { return G.hand[i].rank }
    let owned = G.rank[t] > 3 ? 3 : G.rank[t]
    var d = owned
    while d >= 1 {
        if G.p_alc >= threshold(t, d) { return d }
        d -= 1
    }
    return 0
}

func card_required(_ i: Int) -> Int { threshold(G.hand[i].type, 0) }

func card_usable(_ i: Int) -> (Bool, String?) {
    let c = G.hand[i]
    if cards[c.type].passive != 0 { return (false, "This card works on its own.") }
    if c.sealed != 0 { return (false, "Sealed by Prohibition this turn.") }
    if c.type == C.CHECK {
        var any = false
        for g in 0..<3 { any = any || (!G.glass[g].known && !G.glass[g].removed) }
        if !any { return (false, "No unopened glass left.") }
    }
    if G.p_alc < card_required(i) { return (false, "Not drunk enough yet.") }
    if G.limit_type >= 0 && c.type != G.limit_type { return (false, "Limit: only one card type this turn.") }
    if G.tax != 0 && G.coins < spent(G.tax) { return (false, "Not enough coins for the Trick Tax.") }
    return (true, nil)
}

/// DrawCard state: one card per glass drunk (plus a special drink's own card), queued Checks,
/// Pukey Kiss replacing the hand; passive cards tick down.
func draw_after_cheers(_ n: Int) -> Int {
    let liver = G.doping_rank
    G.doping_rank = -1
    if G.pukey_rank >= 0 {
        G.hand_n = 0
        for _ in 0..<G.pukey_rank { add_card(C.CHECK, 0, 0) }
        G.pukey_rank = -1
        G.extra_checks = 0
        if liver >= 0 { for _ in 0..<n { add_card(C.LIVER, liver, 2) } }
        return 0
    }
    for _ in 0..<n { add_card(pick_basic_card(), 0, 0) }
    for g in 0..<3 {
        let gl = G.glass[g]
        if (gl.taken == WHO_PLAYER || gl.taken2 == WHO_PLAYER) && drinks[gl.drink].card >= 0 {
            add_card(drinks[gl.drink].card, 0, 0)
        }
    }
    while G.extra_checks > 0 { add_card(C.CHECK, 0, 0); G.extra_checks -= 1 }
    if liver >= 0 { for _ in 0..<n { add_card(C.LIVER, liver, 2) } }
    return G.hand_n > G.hand_limit ? G.hand_n - G.hand_limit : 0
}

func discard_card(_ i: Int) -> Int {
    remove_card(i)
    let c = gained(20)
    add_coins(c)
    return c
}

func end_turn() {
    if G.rule[0] != 0 || G.rule[1] != 0 { rules_clear() }
    var i = 0
    while i < G.hand_n {
        if cards[G.hand[i].type].passive != 0 {
            G.hand[i].turns -= 1
            if G.hand[i].turns <= 0 { remove_card(i); continue }
        }
        i += 1
    }
    G.pukey_now = false
}

// MARK: - Setup

func game_new(_ difficulty: Int) {
    G = GameState()
    G.limit_type = -1
    G.difficulty = difficulty
    G.level = 1; G.round = 1; G.coins = 100; G.p_level = 1
    G.lives = lv_lp[1]; G.hand_limit = lv_hand[1]
    G.unlocked = (1 << D.HELLMOUTH) | (1 << D.HELLQUILA)
    G.pukey_rank = -1
    G.round_cg = 1
    for i in 0..<SPOT_COUNT { G.spot_soul[i] = -1 }
    for i in 0..<RABBIT_SPOTS { G.rabbit[i] = -2 }
}

/// ChallengeInitialCoins 300; the final level always uses the hard modifiers
func game_new_challenge() {
    game_new(1)
    G.challenge = true; G.level = 5; G.coins = 300; G.ch_max_il = 1
    G.level_advanced = true
}

// MARK: - Level XP (UDGProgress::XPFor / LevelAt) + U13 progression and save (native stand-ins disclosed)

func xp_for(_ level: Int, _ diff: Int) -> Int {
    let t = diff != 0 ? lv_xp_hard : lv_xp
    var s = 0
    var i = 1
    let hi = max(0, min(MAX_PLEVEL, level))
    while i <= hi { s += t[i]; i += 1 }
    return s
}

func level_at(_ xp: Int, _ diff: Int) -> Int {
    var l = 1
    while l < MAX_PLEVEL && xp >= xp_for(l + 1, diff) { l += 1 }
    return l
}

/// Native stand-in for UDGProgress (USaveGame): UserDefaults "dg.progress.v12" holds the progress fields
/// and JSON-encoded GameState snapshots for Run / RunChallenge (the original stores raw game_t bytes).
struct DGProgressData: Codable {
    var bStarted = false
    var difficulty = 0
    var level = 1
    var totalXP = 0
    var coins = 100
    var gameLevel = 1
    var round = 1
    var challengeUnlocked = false
    var challengeSeen = false
    var seenRanks: [Int: Int] = [:]
    var firstHelp = false
    var tips: [String] = []
    var readTips: [String] = []
    var souls: [String] = []
    var endings: [Int] = []
    var run: Data? = nil
    var runChallenge: Data? = nil
}
var dgProgress = DGProgressData()
let dgProgressKey = "dg.progress.v12"

func progress_load() {
    if ProcessInfo.processInfo.environment["DG_RESET_PROGRESS"] != nil {
        dgProgress = DGProgressData()
        UserDefaults.standard.removeObject(forKey: dgProgressKey)
        return
    }
    if let d = UserDefaults.standard.data(forKey: dgProgressKey), let p = try? JSONDecoder().decode(DGProgressData.self, from: d) { dgProgress = p }
}

func progress_save() {
    if ProcessInfo.processInfo.environment["DG_NOPERSIST"] != nil { return }
    if let d = try? JSONEncoder().encode(dgProgress) { UserDefaults.standard.set(d, forKey: dgProgressKey) }
}

func progress_clear() {
    dgProgress = DGProgressData()
    UserDefaults.standard.removeObject(forKey: dgProgressKey)
}

func progress_has_save() -> Bool { dgProgress.bStarted }

func snap_states() -> Data? { try? JSONEncoder().encode(G) }

/// UDGDirector::Restore: back to a saved moment; what was learnt since stays.
func restore_state(_ data: Data) {
    guard let was = try? JSONDecoder().decode(GameState.self, from: data) else { return }
    let prev = G
    G = was
    G.xp = max(G.xp, prev.xp)
    G.p_level = max(G.p_level, prev.p_level)
    G.endings |= prev.endings
    G.endings_run |= prev.endings_run
    G.memos |= prev.memos
    G.tip_lust = G.tip_lust || prev.tip_lust
    G.tips |= prev.tips
    G.seen_opening = G.seen_opening || prev.seen_opening
    G.run_xp = 0
    G.hand_limit = hand_limit_calc()
}

/// UDGDirector::Sync -> UDGProgress fields (level, totalXP, coins, gameLevel, round, difficulty, endings).
func sync_progress() {
    dgProgress.level = G.p_level
    dgProgress.totalXP = G.xp
    dgProgress.coins = G.coins
    dgProgress.gameLevel = G.level
    dgProgress.round = G.round
    dgProgress.difficulty = G.difficulty
    var e: [Int] = []
    for i in 0..<11 where (G.endings >> i) & 1 != 0 { e.append(i) }
    dgProgress.endings = e
}

/// UDGDirector::SaveRun: Sync + Snap into Run/RunChallenge + save.
func save_run() {
    sync_progress()
    dgProgress.bStarted = true
    let d = snap_states()
    if G.challenge { dgProgress.runChallenge = d } else { dgProgress.run = d }
    progress_save()
}

/// UDGDirector::LoadRun (challenge flag picks RunChallenge).
func load_run(_ challenge: Bool) -> Bool {
    guard let d = challenge ? dgProgress.runChallenge : dgProgress.run,
          let st = try? JSONDecoder().decode(GameState.self, from: d) else { return false }
    G = st
    for e in dgProgress.endings { G.endings |= 1 << e }
    return true
}

/// UDGDirector::NewGame: carries XP, coins and knowledge over.
func native_new_game(_ D: Int) {
    let was = G
    let had = dgProgress.run != nil || was.p_level > 0
    game_new(D)
    if had {
        G.xp = max(was.xp, dgProgress.totalXP)
        G.coins = max(100, max(was.coins, dgProgress.coins))
        G.endings = was.endings
        G.memos = was.memos
        G.tip_lust = was.tip_lust
        G.tips = was.tips
        G.paintings = was.paintings
        G.seen_opening = was.seen_opening
    }
    G.p_level = level_at(G.xp, D)
    G.lives = level_lives()
    G.hand_limit = hand_limit_calc()
    for e in dgProgress.endings { G.endings |= 1 << e }
    save_run()
}

/// UDGDirector::NewChallenge
func native_new_challenge() {
    let was = G
    game_new_challenge()
    G.xp = dgProgress.totalXP
    G.p_level = level_at(G.xp, 1)
    G.lives = level_lives()
    G.hand_limit = hand_limit_calc()
    G.seen_opening = true
    G.tip_lust = was.tip_lust
    for e in dgProgress.endings { G.endings |= 1 << e }
    dgProgress.challengeSeen = true
    save_run()
}

/// UDGMenu logic (AnyNew): something came since the Trick list was last opened (SeenRanks[100]).
func known_all() -> Int {
    var n = 0
    for i in 1...10 { n += max(0, card_known(i - 1) + 1) }
    return n
}
func any_new_card() -> Bool {
    if known_all() <= (dgProgress.seenRanks[100] ?? 0) { return false }
    for i in 1...10 {
        let seen = max(dgProgress.seenRanks[i] ?? 0, i <= 3 ? 1 : 0)
        if seen < card_known(i - 1) + 1 { return true }
    }
    return false
}

func rules_clear() {
    G.rule[0] = 0; G.rule[1] = 0
    G.mult = 1; G.cu_mult = 1; G.cg_mult = 1; G.gauge_mult = 1
    G.req_add = 0; G.tax = 0; G.limit_type = -1
    var i = 0
    while i < G.hand_n { G.hand[i].sealed = 0; i += 1 }
    G.blind = false; G.decree = false; G.lastcall = false; G.blessing = false; G.chaser = false; G.hellsp = false
    G.armageddon = false; G.inferno = false; G.sudden = false; G.astaquila = false
}

func passive_totals() -> (mx: Int, fr: Int, hd: Int) {
    var mx = 0, fr = 0, hd = 0
    var ice = 0, ice_free = 0
    for s in 0..<SOUL_COUNT {
        if G.soul_n[s] == 0 { continue }
        if souls[s].ice != 0 {
            if souls[s].p_max > ice { ice = souls[s].p_max }
            ice_free = souls[s].p_free
            continue
        }
        mx += souls[s].p_max; fr += souls[s].p_free; hd += souls[s].p_hand
    }
    mx += ice; fr += ice_free
    return (mx, fr, hd)
}

func soul_bonus() -> (mx: Int, fr: Int, hd: Int) { passive_totals() }
func level_max_alc() -> Int { lv_alc[G.p_level] + G.persist_max }

func level_stat(_ lv0: Int, _ k: Int) -> Int {
    var lv = lv0
    if lv < 1 { lv = 1 }
    if lv > MAX_PLEVEL { lv = MAX_PLEVEL }
    return k == 0 ? lv_alc[lv] : k == 1 ? lv_trick[lv] : k == 2 ? lv_hand[lv] : lv_lp[lv]
}

func level_lives() -> Int { lv_lp[G.p_level] }
func start_hand() -> Int { lv_trick[G.p_level] }
func hand_limit_calc() -> Int { let p = passive_totals(); return lv_hand[G.p_level] + p.hd }

func round_start() {
    let ph = passive_totals().hd
    G.hand_limit = lv_hand[G.p_level] + ph
    G.round_cg = G.nr_cg != 0 ? G.nr_cg : 1
    G.round_req = G.nr_req
    G.round_boost = G.nr_boost
    G.free_changes = passive_totals().fr + G.nr_free
    G.round_max = G.nr_max
    let pm = passive_totals().mx
    G.p_max = lv_alc[G.p_level] + G.persist_max + pm + G.nr_max
    if G.p_max < 1 { G.p_max = 1 }
    if G.challenge && G.ch_round != G.round {
        let il = G.round / 9 + 1
        G.ch_l4 = il >= 2 && il > G.ch_max_il
        if il > G.ch_max_il { G.ch_max_il = il }
        G.ch_round = G.round
    }
    var fm = fam_max_base()
    if G.difficulty != 0 { fm = fm * 3 / 2 }
    G.f_max = fm < 1 ? 1 : fm
    G.gauge = 0; G.turn = 0; G.glasses_drunk = 0; G.rule_changes = 0
    G.pukey_rank = -1; G.extra_checks = 0; G.pukey_now = false; G.fragment = false; G.doping_rank = -1
    rules_clear()
    G.p_alc = 0; G.f_alc = 0; G.cooloff_uses = 0
    if G.bar_drink_pending { G.p_alc = 1; G.f_alc = 1; G.gauge = 1; G.run_xp += 1; G.bar_drink_pending = false }
    G.hand_n = 0
    for _ in 0..<lv_trick[G.p_level] { add_card(pick_basic_card(), 0, 0) }
    for _ in 0..<G.nr_draw {
        var c: [Int] = []
        for k in 0..<C.COUNT where (G.nr_draw_mask >> k) & 1 != 0 { c.append(k) }
        if !c.isEmpty { add_card(c[rnd(c.count)], 0, 0) }
    }
    G.nr_cg = 0; G.nr_free = 0; G.nr_max = 0; G.nr_req = 0; G.nr_draw = 0; G.nr_draw_mask = 0; G.nr_boost = 0
    G.turn = 0
}

// MARK: - Bottles

func drawable(_ d: Int) -> Bool {
    if G.unlocked & (1 << d) != 0 { return drinks[d].transform_only == 0 }
    if d == D.WATER && G.chaser { return true }
    if d == D.HELLSPIRYTUS && G.sudden { return true }
    return false
}

func abv_of(_ d: Int) -> Int { d == D.ASTAQUILA ? G.f_alc : drinks[d].abv }
func allowed(_ d: Int) -> Bool { let a = abv_of(d); return !G.sudden || a == 5 || a == 9 }

private struct DGRuleTransform { let src: Int; let type: Int; let dst: Int; let rate: Int; let need_unlock: Bool }

/// first matching transform rule (Femme's modifiers first, then DA_MainGameRule.DrinkTransformRules)
private func transform(_ d: Int, _ strong: Bool) -> Int {
    var r: [DGRuleTransform] = []
    if G.chaser { r.append(DGRuleTransform(src: -1, type: 2, dst: D.WATER, rate: 30, need_unlock: false)) }
    if G.hellsp {
        r.append(DGRuleTransform(src: 1, type: 1, dst: D.HELLSPIRYTUS, rate: 20, need_unlock: false))
        r.append(DGRuleTransform(src: D.HELLMOUTH, type: 0, dst: D.HELLSPIRYTUS, rate: 100, need_unlock: false))
    }
    if G.astaquila { r.append(DGRuleTransform(src: D.HELLQUILA, type: 0, dst: D.ASTAQUILA, rate: 100, need_unlock: false)) }
    if G.armageddon {
        r.append(DGRuleTransform(src: 1, type: 1, dst: D.HELLSPIRYTUS, rate: 100, need_unlock: false))
        r.append(DGRuleTransform(src: 0, type: 1, dst: D.WATER, rate: 100, need_unlock: false))
    }
    r.append(DGRuleTransform(src: D.HELLMOUTH, type: 0, dst: D.WATER, rate: 30, need_unlock: true))
    r.append(DGRuleTransform(src: D.HELLMOUTH, type: 0, dst: D.HELLSPIRYTUS, rate: 100, need_unlock: true))
    for x in r {
        if x.dst == d { continue }
        if G.sudden && !allowed(x.dst) { continue }
        let match = x.type == 0 ? x.src == d : x.type == 1 ? ((x.src == 1) == strong) : true
        if !match { continue }
        if x.need_unlock && G.unlocked & (1 << x.dst) == 0 { continue }
        if x.rate > 0 && Int(frand() * 100) < x.rate { return x.dst }
        return d
    }
    return d
}

/// DrawDrink(bStrong)
private func draw_drink(_ strong: Bool) -> Int {
    var base: [Int] = [], spec: [Int] = []
    for d in 0..<D.COUNT {
        if !drawable(d) { continue }
        if G.sudden { if !allowed(d) { continue } }
        else if (abv_of(d) >= 4) != strong { continue }
        if drinks[d].special != 0 || d == D.ASTAQUILA { spec.append(d) } else { base.append(d) }
    }
    var nkinds = 0
    for d in 0..<D.COUNT where drinks[d].special != 0 && (G.unlocked & (1 << d)) != 0 { nkinds += 1 }
    var base_rate = 100 - 10 * nkinds
    let lo = G.inferno ? 0 : 60
    if base_rate < lo { base_rate = lo }
    if base_rate > 100 { base_rate = 100 }
    if base.isEmpty { base_rate = 0 }
    let w: Float = 50.0 * (G.inferno ? 2 : 1)
    var wt: [Float] = []
    var sw: Float = 0
    for i in 0..<spec.count {
        let v = w * ((G.round_boost >> spec[i] & 1) != 0 ? 2 : 1)
        wt.append(v); sw += v
    }
    let base_pct: Float = (Float(base_rate) + sw) > 0 ? Float(base_rate) * 100.0 / (Float(base_rate) + sw) : 100
    var d: Int
    if !spec.isEmpty && (base.isEmpty || frand() * 100 >= base_pct) {
        var r = frand() * sw
        d = spec[spec.count - 1]
        for i in 0..<spec.count {
            if r < wt[i] { d = spec[i]; break }
            r -= wt[i]
        }
    } else if !base.isEmpty {
        d = base[rnd(base.count)]
    } else {
        return strong ? D.HELLQUILA : D.HELLMOUTH
    }
    return transform(d, strong)
}

private func setup_deck() {
    // DrinkDeckPatterns: 1S2W 45, 2S1W 45, 0S3W 5, 3S0W 5
    let r = 1 + rnd(100)
    let strong = r <= 45 ? 1 : r <= 90 ? 2 : r <= 95 ? 0 : 3
    for i in 0..<3 { G.bottles[i] = draw_drink(i < strong) }
    for i in 0..<3 {
        var j = i + 1
        while j < 3 {
            let ai = abv_of(G.bottles[i]), aj = abv_of(G.bottles[j])
            if aj < ai || (aj == ai && G.bottles[j] < G.bottles[i]) {
                let t = G.bottles[i]; G.bottles[i] = G.bottles[j]; G.bottles[j] = t
            }
            j += 1
        }
    }
}

func deal_bottles() { G.turn += 1; G.rerolls = 0; setup_deck() }

func reroll_cost() -> Int {
    var k = G.rerolls - G.free_changes
    if k < 0 { k = 0 }
    return spent(k * (G.challenge && G.round > 10 ? 60 : reroll_base[G.level - 1]))
}

func reroll() -> Bool {
    let c = reroll_cost()
    if c > G.coins { return false }
    add_coins(-c)
    setup_deck()
    G.rerolls += 1
    return true
}

/// CalcDrinkDeckBonus; the panel shows it while you still choose (last_bonus, last_coin)
func bonus_parts() -> (base: Int, special: Int, maxsame: Int) {
    var base = 0, special = 0, maxsame = 1
    for i in 0..<3 {
        base += abv_of(G.bottles[i])
        if drinks[G.bottles[i]].special != 0 || G.bottles[i] == D.ASTAQUILA { special += 1 }
        var same = 0
        for j in 0..<3 where abv_of(G.bottles[j]) == abv_of(G.bottles[i]) { same += 1 }
        if same > maxsame { maxsame = same }
    }
    return (base, special, maxsame)
}

func bonus_preview() {
    let p = bonus_parts()
    var total = p.base + 5 * p.special
    if p.maxsame == 2 { total = total * 3 / 2 }
    else if p.maxsame == 3 { total *= 2 }
    if total < 0 { total = 0 }
    total = gained(total)
    G.last_bonus[0] = p.base
    G.last_bonus[1] = p.maxsame == 3 ? 20 : p.maxsame == 2 ? 15 : 10
    G.last_bonus[2] = 5 * p.special
    G.last_coin = total
}

func lock_in() -> Int {
    bonus_preview()
    add_coins(G.last_coin)
    return G.last_coin
}

func shuffle_glasses() {
    for i in 0..<3 {
        var a = abv_of(G.bottles[i]) * G.mult
        if a > 99 { a = 99 }
        if a < -99 { a = -99 }
        G.glass[i] = GlassT(drink: G.bottles[i], abv: a, known: false, removed: false, taken: WHO_NONE, taken2: WHO_NONE)
    }
    var i = 2
    while i > 0 {
        let j = rnd(i + 1)
        let t = G.glass[i]; G.glass[i] = G.glass[j]; G.glass[j] = t
        i -= 1
    }
}

// MARK: - Femme's glass

func fam_pick(_ ex1: Int, _ ex2: Int) -> Int {
    var c: [Int] = []
    for i in 0..<3 where i != ex1 && i != ex2 && !G.glass[i].removed && G.glass[i].taken == WHO_NONE { c.append(i) }
    if c.isEmpty { return -1 }
    for k in 0..<c.count where G.glass[c[k]].drink == D.ASMORETTO { return c[k] } // AmarettoPickChance 1.0
    var opened = false
    for i in 0..<3 { opened = opened || G.glass[i].known }
    if !opened { return c[rnd(c.count)] }
    var center_ok = false
    for k in 0..<c.count where c[k] == 1 { center_ok = true }
    let ca = G.glass[1].abv, fa = G.f_alc, fm = G.f_max
    if ca <= 1 && center_ok {
        if frand() < 0.5 { return 1 }
        if G.p_alc <= 3 { return 1 }
        if fm - fa < 5 || (fm > 0 && fa * 10 > fm * 8) { return 1 }
    }
    if fa + ca <= fm { return c[rnd(c.count)] }
    var s: [Int] = []
    for k in 0..<c.count where c[k] != 1 { s.append(c[k]) }
    return s.isEmpty ? c[rnd(c.count)] : s[rnd(s.count)]
}

// MARK: - Drinking

/// per-glass result for the player: Demon's Liver / Bad Buzz offsets (Water keeps only increases)
func glass_gain(_ who: Int, _ g: Int) -> Int {
    var v = G.glass[g].abv
    if who != WHO_PLAYER { return v }
    let base = v
    for i in 0..<G.hand_n {
        let t = G.hand[i].type, lv = G.hand[i].rank + 1
        let nv = t == C.LIVER ? v - lv : t == C.BADBUZZ ? v + lv : v
        if G.glass[g].drink == D.WATER && nv < v { continue }
        v = nv
    }
    if G.glass[g].drink != D.WATER && base >= 0 && v < 0 { v = 0 }
    return v
}

func drink_glass(_ who: Int, _ g: Int, _ halve: Bool) {
    var a = glass_gain(who, g)
    if halve { a /= 2 }
    if G.glass[g].taken == WHO_NONE { G.glass[g].taken = who } else { G.glass[g].taken2 = who }
    if who == WHO_PLAYER {
        G.glasses_drunk += 1
        if G.pukey_now {
            G.f_alc += a
            if G.f_alc < 0 { G.f_alc = 0 }
            return
        }
        G.p_alc += a
        if G.p_alc < 0 { G.p_alc = 0 }
        if a > 0 { G.run_xp += a }
    } else {
        if G.decree { a = -a }
        G.f_alc += a
        if G.f_alc < 0 { G.f_alc = 0 }
        G.gauge += G.gauge_mult
    }
}

/// Debug trace of the Rules state (used by simulator verification logs).
func rules_trace(_ tag: String) {
    let gl = G.glass.map { "\($0.drink):\($0.abv):k\($0.known ? 1 : 0):t\($0.taken):t2\($0.taken2):r\($0.removed ? 1 : 0)" }.joined(separator: ",")
    dgLog("RulesTrace [\(tag)] level=\(G.level) round=\(G.round) turn=\(G.turn) p=\(G.p_alc)/\(G.p_max) f=\(G.f_alc)/\(G.f_max) coins=\(G.coins) gauge=\(G.gauge) hand=\(G.hand_n) rule=\(G.rule[0]),\(G.rule[1]) glass=[\(gl)] last_coin=\(G.last_coin) rerolls=\(G.rerolls) drinks=\(G.glasses_drunk) lives=\(G.lives) xp=\(G.xp) p_level=\(G.p_level) rank=\(G.pukey_rank) tax=\(G.tax)\n")
}

func result() -> Int {
    if G.lastcall && G.f_alc >= G.f_max && G.f_alc - G.f_max < 10 {
        G.f_alc = G.f_max - 6 < 0 ? 0 : G.f_max - 6
    }
    let f = G.f_alc >= G.f_max, p = G.p_alc >= G.p_max
    return f && p ? 3 : f ? 1 : p ? 2 : 0
}

func victory_coins() -> (coins: Int, overkill: Bool) {
    var raw = (G.p_alc + G.f_alc) * 2
    let over = G.f_alc - G.f_max
    let overkill = over >= 10 && G.p_alc < G.p_max
    if overkill { raw += over * 5 }
    return (gained(raw), overkill)
}

// MARK: - Femme's Deception

func rule_due() -> Bool { G.gauge >= 3 }

/// 1.0.2 HardModifiers (DA_MainGameRule): a listed skill ignores its FamAlcoholPercent
/// requirement on Strong/hard difficulty only. (FamSkillsIgnoringFamAlcoholCondition)
private func rule_ignores_alcohol(_ r: Int) -> Bool {
    G.difficulty != 0 && GameData.shared.famSkillsIgnoringFamAlcoholCondition.contains(r)
}

private func rule_ok(_ r: Int) -> Bool {
    switch r {
    case R.INFERNO, R.TEN, R.BLIND: return false
    case R.CHAOS: return special_drinks_unlocked() >= 2
    case R.ASTAQUILA: return (G.unlocked >> D.ASTAQUILA) & 1 != 0 && (rule_ignores_alcohol(r) || 2 * G.f_alc >= G.f_max)
    default: return true
    }
}

/// 1.0.2 HardModifiers.FamSkillComboWeightMultipliers: combos containing a listed
/// skill get their weight multiplied on Strong/hard difficulty only.
private func rule_combo_weight(_ c: Fsc) -> Int {
    if c.a != 0 && (!rule_ok(c.a) || !rule_ok(c.b)) { return 0 }
    var w = 1
    if c.scaling == 2 && 2 * G.f_alc >= G.f_max { w = 2 }
    if G.difficulty != 0 && c.a != 0 {
        let mults = GameData.shared.famSkillComboWeightMultipliers
        let ma = mults[c.a] ?? 1
        let mb = mults[c.b] ?? 1
        if ma != 1 || mb != 1 {
            w = Int((CGFloat(w) * ma * mb).rounded())
        }
    }
    return w
}

private func rule_weight2(_ f: Fsi) -> Int {
    if !rule_ok(f.r) { return 0 }
    var w = f.w2
    if f.scaling == 2 && 2 * G.f_alc >= G.f_max { w *= 2 }
    return w
}

private func single_cost(_ r: Int) -> Int {
    for f in fsk[fam_table_level() - 1] where f.r == r { return f.cost }
    return 0
}

func rule_suggest(_ first: Bool) {
    let tl = fam_table_level()
    let list = fsk[tl - 1]
    let cl = fcomb[tl - 1]
    G.sugg[0] = 0; G.sugg[1] = 0
    var ratio = G.f_max != 0 ? Float(G.f_alc) / Float(G.f_max) : 0
    if ratio > 1 { ratio = 1 }
    if ratio < 0 { ratio = 0 }
    if let cl = cl, frand() < Float(combo_pct[tl - 1]) / 100.0 * ratio {
        func cw(_ c: Fsc) -> Int { rule_combo_weight(c) }
        var tot = 0
        for c in cl { tot += cw(c) }
        var r = rnd(tot)
        for c in cl {
            r -= cw(c)
            if r >= 0 || cw(c) == 0 { continue }
            if c.a != 0 {
                G.sugg[0] = c.a; G.sugg[1] = c.b; G.sugg_cost = c.cost
            } else {
                var ok: [Int] = []
                for f in list where rule_ok(f.r) { ok.append(f.r) }
                let a = rnd(ok.count), b0 = rnd(ok.count - 1)
                let b = b0 >= a ? b0 + 1 : b0
                G.sugg[0] = ok[a]; G.sugg[1] = ok[b]
                G.sugg_cost = (single_cost(G.sugg[0]) + single_cost(G.sugg[1])) * 70 / 100
            }
            return
        }
    }
    var tot = 0
    for f in list where f.r != G.rule[0] || !first { tot += rule_weight2(f) }
    var r = rnd(tot)
    for f in list {
        if f.r == G.rule[0] && first { continue }
        let w = rule_weight2(f)
        if w == 0 { continue }
        r -= w
        if r < 0 { G.sugg[0] = f.r; G.sugg_cost = f.cost; return }
    }
}

func rule_change_cost() -> Int { spent(G.sugg_cost) }

func rule_change() -> Bool {
    let c = rule_change_cost()
    add_coins(-c) // PayFamRuleChangeCost does not check the balance
    G.rule_changes += 1
    let old0 = G.sugg[0], old1 = G.sugg[1]
    for _ in 0..<8 {
        rule_suggest(false)
        if G.sugg[0] != old0 || G.sugg[1] != old1 { break }
    }
    return true
}

private func apply_rule(_ r: Int) {
    switch r {
    case R.DOUBLE:
        G.mult *= 2
        if G.cu_mult < 2 { G.cu_mult = 2; G.cg_mult = 2; G.gauge_mult = 2 }
    case R.TRIPLE:
        G.mult *= 3
        G.cu_mult = 3; G.cg_mult = 3; G.gauge_mult = 3
    case R.CHASER: G.chaser = true
    case R.HELLSPIRYTUS: G.hellsp = true
    case R.INFERNO: G.inferno = true
    case R.ASTAQUILA: G.f_alc /= 2; G.astaquila = true
    case R.CHAOS:
        var pool: [Int] = [0, 1, 2]
        for d in 0..<D.COUNT where drinks[d].card >= 0 && (G.unlocked & (1 << d)) != 0 { pool.append(drinks[d].card) }
        var i = 0
        while i < G.hand_n {
            if cards[G.hand[i].type].passive == 0 {
                G.hand[i].type = pool[rnd(pool.count)]
                G.hand[i].sealed = 0
            }
            i += 1
        }
    case R.SUDDEN: G.sudden = true
    case R.BRAINFOG: G.req_add = 20
    case R.ARMAGEDDON: G.armageddon = true
    case R.LIMIT:
        var types: [Int] = []
        var i = 0
        while i < G.hand_n {
            let t = G.hand[i].type
            if cards[t].passive == 0 && !types.contains(t) { types.append(t) }
            i += 1
        }
        let k0 = types.isEmpty ? -1 : rnd(types.count)
        var k = k0
        if k >= 0 && types[k] == C.CHECK && frand() < 1.0 / 3.0 { k = rnd(types.count) }
        G.limit_type = k >= 0 ? types[k] : -1
    case R.DECREE: G.decree = true
    case R.LASTCALL: G.lastcall = true
    case R.HANGOVER:
        var idx: [Int] = []
        for i in 0..<G.hand_n where G.hand[i].type != C.BADBUZZ { idx.append(i) }
        if !idx.isEmpty { G.hand[idx[rnd(idx.count)]] = HCardT(type: C.BADBUZZ, rank: 0, turns: 2, sealed: 0) }
    case R.BLIND:
        G.blind = true
        var i = G.hand_n - 1
        while i > 0 {
            let j = rnd(i + 1)
            let t = G.hand[i]; G.hand[i] = G.hand[j]; G.hand[j] = t
            i -= 1
        }
    case R.BLESSING: G.blessing = true
    case R.PROHIBITION:
        var i = 0
        while i < G.hand_n {
            if frand() < (G.hand[i].type == C.CHECK ? 0.25 : 1.0 / 3.0) { G.hand[i].sealed = 1 }
            i += 1
        }
    case R.TAX: G.tax = 100
    default: break
    }
}

func rule_accept() {
    rules_clear()
    G.gauge = G.gauge > 3 ? (G.gauge - 3 > 3 ? 3 : G.gauge - 3) : 0
    G.rule[0] = G.sugg[0]; G.rule[1] = G.sugg[1]
    apply_rule(G.rule[0])
    if G.rule[1] != 0 { apply_rule(G.rule[1]) }
}

struct SoulT {
    let name: String, speech: String, accept: String, text: String
    let cat: Int, cost: Int, weight: Int, series: Int, req: Int
    let min_level: Int, only_level: Int, wins: Int, specials: Int, tip: Int, on: Int, guaranteed: Int, spot: Int
    let unlock: Int, rmask: Int, rank_to: Int, key: Int
    let p_max: Int, p_free: Int, p_hand: Int
    let n_cg: Int, n_free: Int, n_max: Int, n_req: Int, n_draw: Int, n_draw_mask: Int, n_boost: Int
    let ice: Int, icon: Int
    init(_ name: String, _ speech: String, _ accept: String, _ text: String, _ cat: Int, _ cost: Int, _ weight: Int, _ series: Int, _ req: Int, _ min_level: Int, _ only_level: Int, _ wins: Int, _ specials: Int, _ tip: Int, _ on: Int, _ guaranteed: Int, _ spot: Int, _ unlock: Int, _ rmask: Int, _ rank_to: Int, _ key: Int, _ p_max: Int, _ p_free: Int, _ p_hand: Int, _ n_cg: Int, _ n_free: Int, _ n_max: Int, _ n_req: Int, _ n_draw: Int, _ n_draw_mask: Int, _ n_boost: Int, _ ice: Int, _ icon: Int) {
        self.name = name; self.speech = speech; self.accept = accept; self.text = text
        self.cat = cat; self.cost = cost; self.weight = weight; self.series = series; self.req = req
        self.min_level = min_level; self.only_level = only_level; self.wins = wins; self.specials = specials; self.tip = tip
        self.on = on; self.guaranteed = guaranteed; self.spot = spot; self.unlock = unlock; self.rmask = rmask
        self.rank_to = rank_to; self.key = key; self.p_max = p_max; self.p_free = p_free; self.p_hand = p_hand
        self.n_cg = n_cg; self.n_free = n_free; self.n_max = n_max; self.n_req = n_req; self.n_draw = n_draw
        self.n_draw_mask = n_draw_mask; self.n_boost = n_boost; self.ice = ice; self.icon = icon
    }
}

/// generated from DA_Soul_* (DGRules.cpp souls[SOUL_COUNT])
let souls: [SoulT] = [
    SoulT("Blessed Soul", "If you desire the power of blessing, kindly confess your repentance for the sins you have committed.", "In honor of your repentance, I shall entrust my soul to you. Kindly drink this blessing down in one breath.", "For the next round only, your starting hand size will be increased by 1. Also, the Drunken Deception cards' required intoxication will be decreased by 3.", 1, 50, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, -3, 1, 7, -1, 0, 0), // SOULS_COMMON_BLESSED01
    SoulT("Drunkard's Soul", "If you... want power, admit the sin of drowning in drink and confess...", "You who drown in drink. In light of that weakness... I'll entrust my soul to you. Drink it down in one breath... Bleeeurgh.", "For the next round only, your max intoxication will be increased by 6.", 1, 50, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 6, 0, 0, 0, -1, 0, 0), // SOULS_COMMON_DRUNKARD01
    SoulT("Envious Soul V", "If you want my power, please confess the Sin of Envy carved into your soul.", "You who worship sin. For the sake of that sin, I'll entrust my soul to you. Please, drink it down in one breath.", "During the next round, Hell's liquor \"Leviavit\" will be more likely to show up.", 1, 50, 0, 0, 19, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9, 0, 11), // SOULS_COMMON_ENVY05
    SoulT("Gluttonous Soul V", "Want my power, pal? Then confess the Sin of Gluttony carved into your soul.", "You who worship sin. For that sin, I'll hand my soul over to you. Chug it down in one go.", "During the next round, Hell's liquor \"Beelzebourbon\" will be more likely to show up.", 1, 50, 0, 0, 24, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 10, 0, 12), // SOULS_COMMON_GLUTTONY05
    SoulT("Greedy Soul V", "If you desire Our power, confess the Sin of Greed carved into your soul.", "You who worship sin. In consideration of that sin, We shall entrust Our soul to you. Drain it in a single breath.", "During the next round, Hell's liquor \"Mammotreau\" will be more likely to show up.", 1, 50, 0, 0, 28, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 10), // SOULS_COMMON_GREED05
    SoulT("Lustful Soul V", "If you want my power, dear, confess the Sin of Lust carved into your soul.", "You who worship sin. For the sake of that sin, I'll give my soul over to you. Now drink it down in one breath, won't you?", "During the next round, Hell's liquor \"Asmoretto\" will be more likely to show up.", 1, 50, 0, 0, 37, 0, 0, 0, 0, 1, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 0, 8), // SOULS_COMMON_LUST05
    SoulT("Miser's Soul", "If you want my power, youngster, admit your fixation on money and confess.", "You who are chained to money. In light of that fixation, I'll entrust my soul to you. Drink it down in one breath, go on.", "For the next round only, coins gained will be doubled.", 1, 50, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, -1, 0, 0), // SOULS_COMMON_MISER01
    SoulT("Prideful Soul V", "If you desire my power, confess the Sin of Pride carved into your soul.", "You who worship vice. In deference to that sin, I entrust my soul to you. Drain it in a single breath.", "During the next round, Hell's liquor \"Lucifabsinthe\" will be more likely to show up.", 1, 50, 0, 0, 42, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 6), // SOULS_COMMON_PRIDE05
    SoulT("Intolerant Soul", "If you seek my power, admit the sin of intolerance and confess.", "You who reject others. In light of that narrowness of mind, I shall entrust my soul to you. Drink it down in one breath.", "For the next round only, you can use \"Change\" one additional time per turn at no cost.", 1, 50, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, -1, 0, 0), // SOULS_COMMON_REJECTION01
    SoulT("Slothful Soul V", "If you desire my power... Confess the Sin of Sloth carved into your soul...", "You who worship sin. In deference to that sin, I shall entrust my soul to you. Drink it down in one breath, if you would...", "During the next round, Hell's liquor \"Belphemead\" will be more likely to show up.", 1, 50, 0, 0, 47, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 7), // SOULS_COMMON_SLOTH05
    SoulT("Wrathful Soul V", "You want my power? Then confess the Sin of Wrath carved into your soul.", "You who worship sin. For that sin, I'll hand my soul over to you. Drink it down in one go.", "During the next round, Hell's liquor \"Satavodka\" will be more likely to show up.", 1, 50, 0, 0, 51, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 9), // SOULS_COMMON_WRATH05
    SoulT("Benevolent Soul", "If you desire the power of benevolence, confess your repentance for the sins you have committed, child.", "In honor of your repentance, I shall entrust my soul to you. Drink this benevolence down in one breath.", "Your max intoxication will be increased by 5.", 0, 50, 10, 1, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 3), // SOULS_UNIQUE_CHARITY01
    SoulT("Courageous Soul", "If you desire the power of courage, confess your repentance for the sins you have committed.", "In honor of your repentance, I entrust my soul to you. With courage, drink it down in one breath.", "Your max intoxication will be increased by 5.", 0, 50, 10, 1, -1, 5, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 3), // SOULS_UNIQUE_COURAGE01
    SoulT("Lost Soul I", "(If you desire power, confess the sin sleeping in your soul.)", "(You who bear sin. To take back your power, drink this soul down in one breath.)", "The \"Check,\" \"Double-Fist,\" and \"Cool Off\" Drunken Deception cards will be enhanced. Their Lv. 2 effects become available once your intoxication is high enough.", 0, 50, 10, 2, -1, 0, 0, 0, 0, 0, 0, 0, 0, -1, 7, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 2), // SOULS_UNIQUE_DAREKA01
    SoulT("Lost Soul II", "(If you desire power, confess the sin eating away at your soul.)", "(You who are cursed by sin. To take back your power, drink this soul down in one breath.)", "The \"Check,\" \"Double-Fist,\" and \"Cool Off\" Drunken Deception cards will be enhanced, and their Lv. 3 effects become available once your intoxication is high enough.", 0, 50, 10, 2, 13, 0, 0, 0, 0, 0, 0, 0, 0, -1, 7, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 2), // SOULS_UNIQUE_DAREKA02
    SoulT("Lost Soul III", "(If you desire power, confess your sin to prove who you are.)", "(You who exist alongside sin. To take back your power, drink this soul down in one breath.)", "The \"Check,\" \"Double-Fist,\" and \"Cool Off\" Drunken Deception cards will be enhanced, and their Lv. MAX effects become available once your intoxication is high enough.", 0, 50, 10, 2, 14, 0, 0, 0, 0, 0, 0, 0, 0, -1, 7, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 2), // SOULS_UNIQUE_DAREKA03
    SoulT("Envious Soul I", "If you want my power, please admit the Sin of Envy and confess.", "You who bear sin. For the sake of that sin, I'll entrust my soul to you. Please, drink it down in one breath.", "Hell's liquor \"Leviavit\" can now show up in Russian roulette. After you drink it, you will obtain the \"Resetting Shot\" Drunken Deception card during the next draw phase.", 0, 50, 5, 3, -1, 0, 0, 0, 4, 0, 0, 0, 0, 9, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 11), // SOULS_UNIQUE_ENVY01
    SoulT("Envious Soul II", "If you want my power, please nurture the Sin of Envy and confess.", "You who pile sin upon sin. For the sake of that sin, I'll entrust my soul to you. Please, drink it down in one breath.", "The \"Resetting Shot\" Drunken Deception card will be enhanced. Its Lv. 2 effect becomes available once your intoxication is high enough.", 0, 50, 5, 3, 16, 0, 0, 0, 0, 0, 0, 0, 0, -1, 512, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 11), // SOULS_UNIQUE_ENVY02
    SoulT("Envious Soul III", "If you want my power, please let yourself be held captive by the Sin of Envy and confess.", "You who are held captive by sin. For the sake of that sin, I'll entrust my soul to you. Please, drink it down in one breath.", "The \"Resetting Shot\" Drunken Deception card will be enhanced. Its Lv. 3 effect becomes available once your intoxication is high enough.", 0, 50, 5, 3, 17, 0, 0, 0, 0, 0, 0, 0, 0, -1, 512, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 11), // SOULS_UNIQUE_ENVY03
    SoulT("Envious Soul IV", "If you want my power, please confess the Sin of Envy that can no longer be redeemed.", "You who make a faith of sin. For the sake of that sin, I'll entrust my soul to you. Please, drink it down in one breath.", "The \"Resetting Shot\" Drunken Deception card will be enhanced. Its Lv. MAX effect becomes available once your intoxication is high enough.", 0, 50, 5, 3, 18, 0, 0, 0, 0, 0, 0, 0, 0, -1, 512, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 11), // SOULS_UNIQUE_ENVY04
    SoulT("Faithful Soul", "If you desire the power of faith, confess your repentance for the sins you have committed.", "In honor of your repentance, I entrust my soul to you. For faith, drink it down in one breath.", "Your max intoxication will be increased by 5.", 0, 50, 10, 1, -1, 3, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 3), // SOULS_UNIQUE_FAITH01
    SoulT("Gluttonous Soul I", "Want my power, pal? Then own up to the Sin of Gluttony and confess.", "You who bear sin. For that sin, I'll hand my soul over to you. Chug it down in one go.", "Hell's liquor \"Beelzebourbon\" can now show up in Russian roulette. After you drink it, you will obtain the \"Doping\" Drunken Deception card during the next draw phase.", 0, 50, 10, 4, -1, 0, 0, 0, 0, 0, 0, 0, 0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 12), // SOULS_UNIQUE_GLUTTONY01
    SoulT("Gluttonous Soul II", "Want my power, pal? Then savor the Sin of Gluttony and confess.", "You who pile sin upon sin. For that sin, I'll hand my soul over to you. Chug it down in one go.", "The \"Doping\" Drunken Deception card will be enhanced. Its Lv. 2 effect becomes available once your intoxication is high enough.", 0, 50, 10, 4, 21, 0, 0, 0, 0, 0, 0, 0, 0, -1, 64, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 12), // SOULS_UNIQUE_GLUTTONY02
    SoulT("Gluttonous Soul III", "Want my power, pal? Then gorge on the Sin of Gluttony and confess.", "You who gorge on sin. For that sin, I'll hand my soul over to you. Chug it down in one go.", "The \"Doping\" Drunken Deception card will be enhanced. Its Lv. 3 effect becomes available once your intoxication is high enough.", 0, 50, 10, 4, 22, 0, 0, 0, 0, 0, 0, 0, 0, -1, 64, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 12), // SOULS_UNIQUE_GLUTTONY03
    SoulT("Gluttonous Soul IV", "Want my power, pal? Then confess the Sin of Gluttony that can no longer be redeemed.", "You who make a faith of sin. For that sin, I'll hand my soul over to you. Chug it down in one go.", "The \"Doping\" Drunken Deception card will be enhanced. Its Lv. MAX effect becomes available once your intoxication is high enough.", 0, 50, 10, 4, 23, 0, 0, 0, 0, 0, 0, 0, 0, -1, 64, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 12), // SOULS_UNIQUE_GLUTTONY04
    SoulT("Greedy Soul I", "If you desire Our power, admit the Sin of Greed and confess.", "You who bear sin. In consideration of that sin, We shall entrust Our soul to you. Drain it in a single breath.", "Hell's liquor \"Mammotreau\" can now show up in Russian roulette. After you drink it, you will obtain the \"Demon's Blessing\" Drunken Deception card during the next draw phase.", 0, 50, 15, 5, -1, 0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 10), // SOULS_UNIQUE_GREED01
    SoulT("Greedy Soul II", "If you desire Our power, covet the Sin of Greed and confess.", "You who pile sin upon sin. In consideration of that sin, We shall entrust Our soul to you. Drain it in a single breath.", "The \"Demon's Blessing\" Drunken Deception card will be enhanced. Its Lv. 2 effect becomes available once your intoxication is high enough.", 0, 50, 15, 5, 25, 0, 0, 0, 0, 0, 0, 0, 0, -1, 8, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 10), // SOULS_UNIQUE_GREED02
    SoulT("Greedy Soul III", "If you desire Our power, devour the Sin of Greed and confess.", "You who devour sin. In consideration of that sin, We shall entrust Our soul to you. Drain it in a single breath.", "The \"Demon's Blessing\" Drunken Deception card will be enhanced. Its Lv. 3 effect becomes available once your intoxication is high enough.", 0, 50, 15, 5, 26, 0, 0, 0, 0, 0, 0, 0, 0, -1, 8, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 10), // SOULS_UNIQUE_GREED03
    SoulT("Greedy Soul IV", "If you desire Our power, confess the Sin of Greed that can no longer be redeemed.", "You who make a faith of sin. In consideration of that sin, We shall entrust Our soul to you. Drain it in a single breath.", "The \"Demon's Blessing\" Drunken Deception card will be enhanced. Its Lv. MAX effect becomes available once your intoxication is high enough.", 0, 50, 15, 5, 27, 0, 0, 0, 0, 0, 0, 0, 0, -1, 8, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 10), // SOULS_UNIQUE_GREED04
    SoulT("Hopeful Soul", "If you desire the power of hope, confess your repentance for the sins you have committed.", "In honor of your repentance, I entrust my soul to you. Drink this hope down in one breath.", "Your max intoxication will be increased by 5.", 0, 50, 10, 1, -1, 2, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 3), // SOULS_UNIQUE_HOPE01
    SoulT("Cursed Soul I", "Heehee... If you wish to live, even at the cost of denying yourself, admit the Sin of Existing and confess...", "Foolish soul, denying your own self. Let my soul defile you...", "Your max intoxication will be increased by 5. You can use \"Change\" one additional time per turn at no cost.", 0, 10, 0, 0, -1, 0, 0, 0, 0, 0, 1, 1, 12, -1, 0, 0, 0, 5, 1, 0, 0, 0, 0, 0, 0, 0, -1, 1, 4), // SOULS_UNIQUE_ICE01
    SoulT("Cursed Soul II", "Heehee... If you wish to live, even at the cost of denying yourself, admit the Sin of Existing and confess...", "Foolish soul, denying your own self. Let my soul ravish you...", "Your max intoxication will be increased by 8. You can use \"Change\" one additional time per turn at no cost.", 0, 10, 0, 0, 30, 0, 0, 0, 0, 0, 1, 1, 12, -1, 0, 0, 0, 8, 1, 0, 0, 0, 0, 0, 0, 0, -1, 1, 4), // SOULS_UNIQUE_ICE02
    SoulT("Cursed Soul III", "Heehee... If you wish to live, even at the cost of denying yourself, admit the Sin of Existing and confess...", "Foolish soul, denying your own self. Let my soul swallow you whole...", "Your max intoxication will be increased by 12. You can use \"Change\" one additional time per turn at no cost.", 0, 10, 0, 0, 31, 0, 0, 0, 0, 0, 1, 1, 12, -1, 0, 0, 0, 12, 1, 0, 0, 0, 0, 0, 0, 0, -1, 1, 4), // SOULS_UNIQUE_ICE03
    SoulT("Just Soul", "If you desire the power of justice, confess your repentance for the sins you have committed!", "In honor of your repentance, I entrust my soul to you! For justice, drink it down in one gulp!", "Your max intoxication will be increased by 5.", 0, 50, 10, 1, -1, 4, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 3), // SOULS_UNIQUE_JUSTICE01
    SoulT("Lustful Soul I", "If you want my power, dear, admit the Sin of Lust and confess.", "You who bear sin. For the sake of that sin, I'll give my soul over to you. Now drink it down in one breath, won't you?", "Hell's liquor \"Asmoretto\" can now show up in Russian roulette. After you drink it, you will obtain the \"Pukey Kiss\" Drunken Deception card during the next draw phase.", 0, 50, 5, 6, -1, 0, 0, 0, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 8), // SOULS_UNIQUE_LUST01
    SoulT("Lustful Soul II", "If you want my power, dear, crave the Sin of Lust and confess.", "You who pile sin upon sin. For the sake of that sin, I'll give my soul over to you. Now drink it down in one breath, won't you?", "The \"Pukey Kiss\" Drunken Deception card will be enhanced. Its Lv. 2 effect becomes available once your intoxication is high enough.", 0, 50, 5, 6, 34, 0, 0, 0, 0, 1, 0, 0, 0, -1, 256, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 8), // SOULS_UNIQUE_LUST02
    SoulT("Lustful Soul III", "If you want my power, dear, drown in the Sin of Lust and confess.", "You who drown in sin. For the sake of that sin, I'll give my soul over to you. Now drink it down in one breath, won't you?", "The \"Pukey Kiss\" Drunken Deception card will be enhanced. Its Lv. 3 effect becomes available once your intoxication is high enough.", 0, 50, 5, 6, 35, 0, 0, 0, 0, 1, 0, 0, 0, -1, 256, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 8), // SOULS_UNIQUE_LUST03
    SoulT("Lustful Soul IV", "If you want my power, dear, confess the Sin of Lust that can no longer be redeemed.", "You who make a faith of sin. For the sake of that sin, I'll give my soul over to you. Now drink it down in one breath, won't you?", "The \"Pukey Kiss\" Drunken Deception card will be enhanced. Its Lv. MAX effect becomes available once your intoxication is high enough.", 0, 50, 5, 6, 36, 0, 0, 0, 0, 1, 0, 0, 0, -1, 256, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 8), // SOULS_UNIQUE_LUST04
    SoulT("Disciplined Soul", "If you desire order in your power, confess your repentance for the sins you have committed.", "In honor of your repentance, this soul is hereby entrusted to you. Drink it down in due order.", "Your max intoxication will be increased by 5.", 0, 50, 10, 1, -1, 5, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 3), // SOULS_UNIQUE_ORDER01
    SoulT("Prideful Soul I", "If you desire my power, admit the Sin of Pride and confess.", "You who bear sin. In deference to that sin, I entrust my soul to you. Drain it in a single breath.", "Hell's liquor \"Lucifabsinthe\" can now show up in Russian roulette. After you drink it, you will obtain the \"Heaven or Hell\" Drunken Deception card during the next draw phase.", 0, 50, 15, 7, -1, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 6), // SOULS_UNIQUE_PRIDE01
    SoulT("Prideful Soul II", "If you desire my power, boast of the Sin of Pride and confess.", "You who pile sin upon sin. In deference to that sin, I entrust my soul to you. Drain it in a single breath.", "The \"Heaven or Hell\" Drunken Deception card will be enhanced. Its Lv. 2 effect becomes available once your intoxication is high enough.", 0, 50, 15, 7, 39, 0, 0, 0, 0, 0, 0, 0, 0, -1, 128, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 6), // SOULS_UNIQUE_PRIDE02
    SoulT("Prideful Soul III", "If you desire my power, glory in the Sin of Pride and confess.", "You who are steeped in sin. In deference to that sin, I entrust my soul to you. Drain it in a single breath.", "The \"Heaven or Hell\" Drunken Deception card will be enhanced. Its Lv. 3 effect becomes available once your intoxication is high enough.", 0, 50, 15, 7, 40, 0, 0, 0, 0, 0, 0, 0, 0, -1, 128, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 6), // SOULS_UNIQUE_PRIDE03
    SoulT("Prideful Soul IV", "If you desire my power, confess the Sin of Pride that can no longer be redeemed.", "You who make a faith of sin. In deference to that sin, I entrust my soul to you. Drain it in a single breath.", "The \"Heaven or Hell\" Drunken Deception card will be enhanced. Its Lv. MAX effect becomes available once your intoxication is high enough.", 0, 50, 15, 7, 41, 0, 0, 0, 0, 0, 0, 0, 0, -1, 128, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 6), // SOULS_UNIQUE_PRIDE04
    SoulT("Prudent Soul", "If you desire the power of prudence, confess your repentance for the sins you have committed.", "In honor of your repentance, I entrust this soul to you. Think it through, then drink it down.", "Your max intoxication will be increased by 5.", 0, 50, 10, 1, -1, 4, 0, 0, 0, 0, 0, 0, 0, -1, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 3), // SOULS_UNIQUE_PRUDENCE01
    SoulT("Slothful Soul I", "If you desire my power... Admit the Sin of Sloth and confess...", "You who bear sin. In deference to that sin, I shall entrust my soul to you. Drink it down in one breath, if you would...", "Hell's liquor \"Belphemead\" can now show up in Russian roulette. After you drink it, you will obtain the \"Bell of Confusion\" Drunken Deception card during the next draw phase.", 0, 50, 10, 8, -1, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 7), // SOULS_UNIQUE_SLOTH01
    SoulT("Slothful Soul II", "If you desire my power... Indulge in the Sin of Sloth and confess...", "You who pile sin upon sin. In deference to that sin, I shall entrust my soul to you. Drink it down in one breath, if you would...", "The \"Bell of Confusion\" Drunken Deception card will be enhanced. Its Lv. 2 effect becomes available once your intoxication is high enough.", 0, 50, 10, 8, 44, 0, 0, 0, 0, 0, 0, 0, 0, -1, 16, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 7), // SOULS_UNIQUE_SLOTH02
    SoulT("Slothful Soul III", "If you desire my power... Wallow in the Sin of Sloth and confess...", "You who wallow in sin. In deference to that sin, I shall entrust my soul to you. Drink it down in one breath, if you would...", "The \"Bell of Confusion\" Drunken Deception card will be enhanced. Its Lv. 3 effect becomes available once your intoxication is high enough.", 0, 50, 10, 8, 45, 0, 0, 0, 0, 0, 0, 0, 0, -1, 16, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 7), // SOULS_UNIQUE_SLOTH03
    SoulT("Slothful Soul IV", "If you desire my power... Confess the Sin of Sloth that can no longer be redeemed...", "You who make a faith of sin. In deference to that sin, I shall entrust my soul to you. Drink it down in one breath, if you would...", "The \"Bell of Confusion\" Drunken Deception card will be enhanced. Its Lv. MAX effect becomes available once your intoxication is high enough.", 0, 50, 10, 8, 46, 0, 0, 0, 0, 0, 0, 0, 0, -1, 16, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 7), // SOULS_UNIQUE_SLOTH04
    SoulT("Wrathful Soul I", "You want my power? Then admit the Sin of Wrath and confess.", "You who bear sin. For that sin, I'll hand my soul over to you. Drink it down in one go.", "Hell's liquor \"Satavodka\" can now show up in Russian roulette. After you drink it, you will obtain the \"Breakthrough\" Drunken Deception card during the next draw phase.", 0, 50, 20, 9, -1, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 9), // SOULS_UNIQUE_WRATH01
    SoulT("Wrathful Soul II", "You want my power? Then glorify the Sin of Wrath and confess.", "You who pile sin upon sin. For that sin, I'll hand my soul over to you. Drink it down in one go.", "The \"Breakthrough\" Drunken Deception card will be enhanced. Its Lv. 2 effect will be unlocked depending on your intoxication.", 0, 50, 20, 9, 48, 0, 0, 0, 0, 0, 0, 0, 0, -1, 32, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 9), // SOULS_UNIQUE_WRATH02
    SoulT("Wrathful Soul III", "You want my power? Then burn with the Sin of Wrath and confess.", "You who burn with sin. For that sin, I'll hand my soul over to you. Drink it down in one go.", "The \"Breakthrough\" Drunken Deception card will be enhanced. Its Lv. 3 effect becomes available once your intoxication is high enough.", 0, 50, 20, 9, 49, 0, 0, 0, 0, 0, 0, 0, 0, -1, 32, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 9), // SOULS_UNIQUE_WRATH03
    SoulT("Wrathful Soul IV", "You want my power? Then confess the Sin of Wrath that can no longer be redeemed.", "You who make a faith of sin. For that sin, I'll hand my soul over to you. Drink it down in one go.", "The \"Breakthrough\" Drunken Deception card will be enhanced. Its Lv. MAX effect becomes available once your intoxication is high enough.", 0, 50, 20, 9, 50, 0, 0, 0, 0, 0, 0, 0, 0, -1, 32, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, -1, 0, 9), // SOULS_UNIQUE_WRATH04
    SoulT("Golden Soul", "I am a part of you. A fragment of a sin that was never forgiven. If you have the courage to swallow me, I shall grant you the Key.", "Thy sins are forgiven.", "Your max hand size will be increased by 1. You will be able to bring forth a special key.", 2, 0, 0, 0, -1, 2, 2, 3, 0, 0, 0, 1, 6, -1, 0, 0, 2, 0, 0, 1, 0, 0, 0, 0, 0, 0, -1, 0, 1), // SOULS_SPECIAL_GOLD01
    SoulT("Silver Soul", "I am a part of you. A fragment of a sin you forgot. If you have the courage to swallow me, I shall grant you the Key.", "Repent, for the kingdom of heaven is at hand.", "Your max hand size will be increased by 1. You will be able to bring forth a special key.", 2, 0, 0, 0, -1, 0, 1, 3, 0, 0, 0, 1, 6, -1, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0, 0, -1, 0, 5), // SOULS_SPECIAL_SILVER01
]

let soul_ids: [String] = ["SOULS_COMMON_BLESSED01", "SOULS_COMMON_DRUNKARD01", "SOULS_COMMON_ENVY05", "SOULS_COMMON_GLUTTONY05", "SOULS_COMMON_GREED05", "SOULS_COMMON_LUST05", "SOULS_COMMON_MISER01", "SOULS_COMMON_PRIDE05", "SOULS_COMMON_REJECTION01", "SOULS_COMMON_SLOTH05", "SOULS_COMMON_WRATH05", "SOULS_UNIQUE_CHARITY01", "SOULS_UNIQUE_COURAGE01", "SOULS_UNIQUE_DAREKA01", "SOULS_UNIQUE_DAREKA02", "SOULS_UNIQUE_DAREKA03", "SOULS_UNIQUE_ENVY01", "SOULS_UNIQUE_ENVY02", "SOULS_UNIQUE_ENVY03", "SOULS_UNIQUE_ENVY04", "SOULS_UNIQUE_FAITH01", "SOULS_UNIQUE_GLUTTONY01", "SOULS_UNIQUE_GLUTTONY02", "SOULS_UNIQUE_GLUTTONY03", "SOULS_UNIQUE_GLUTTONY04", "SOULS_UNIQUE_GREED01", "SOULS_UNIQUE_GREED02", "SOULS_UNIQUE_GREED03", "SOULS_UNIQUE_GREED04", "SOULS_UNIQUE_HOPE01", "SOULS_UNIQUE_ICE01", "SOULS_UNIQUE_ICE02", "SOULS_UNIQUE_ICE03", "SOULS_UNIQUE_JUSTICE01", "SOULS_UNIQUE_LUST01", "SOULS_UNIQUE_LUST02", "SOULS_UNIQUE_LUST03", "SOULS_UNIQUE_LUST04", "SOULS_UNIQUE_ORDER01", "SOULS_UNIQUE_PRIDE01", "SOULS_UNIQUE_PRIDE02", "SOULS_UNIQUE_PRIDE03", "SOULS_UNIQUE_PRIDE04", "SOULS_UNIQUE_PRUDENCE01", "SOULS_UNIQUE_SLOTH01", "SOULS_UNIQUE_SLOTH02", "SOULS_UNIQUE_SLOTH03", "SOULS_UNIQUE_SLOTH04", "SOULS_UNIQUE_WRATH01", "SOULS_UNIQUE_WRATH02", "SOULS_UNIQUE_WRATH03", "SOULS_UNIQUE_WRATH04", "SOULS_SPECIAL_GOLD01", "SOULS_SPECIAL_SILVER01"]

// MARK: - Search mode and souls

let spot_ue_id: [Int] = [3, 4, 6, 7, 8, 9, 10, 11, 12]
let spot_name: [String] = ["Gramophone", "Record box", "Wall mirror", "Painting (R)", "Painting (L)", "Suit of armor", "Counter shelf", "Femme's wallet", "WC mirror"]
let rabbit_spot_name: [String] = ["bar table", "box", "back room", "under a table", "chest", "restroom", "armor's stool", "chair"]

private struct RabbitRule { let spots: Int; let notes: Int; let pct: Int; let lose: Bool; let min_level: Int; let needs_first: Bool }

private let rabbit_rules: [RabbitRule] = [
    RabbitRule(spots: 1 << RB_ARMOR, notes: 1 << 0, pct: 100, lose: false, min_level: 0, needs_first: false),
    RabbitRule(spots: 1 << RB_TABLE | 1 << RB_BOX | 1 << RB_BACKROOM | 1 << RB_UNDER | 1 << RB_CHEST, notes: 0x3fe | 1 << 11, pct: 50, lose: false, min_level: 0, needs_first: true),
    RabbitRule(spots: 1 << RB_TOILET, notes: 1 << 10, pct: 100, lose: true, min_level: 0, needs_first: true),
    RabbitRule(spots: 1 << RB_BOX, notes: 1 << 12, pct: 100, lose: false, min_level: 3, needs_first: false),
    RabbitRule(spots: 1 << RB_CHAIR, notes: 1 << 14, pct: 100, lose: false, min_level: 0, needs_first: false),
]
private let RABBIT_NOTES = 0x5fff

private func rnd_bit(_ m: Int) -> Int {
    var n = 0
    var k = m
    while k != 0 { n += 1; k &= k - 1 }
    if n == 0 { return -1 }
    var r = rnd(n)
    for i in 0..<16 where (m >> i) & 1 != 0 {
        if r == 0 { return i }
        r -= 1
    }
    return -1
}

private func hide_rabbits() {
    for i in 0..<RABBIT_SPOTS { G.rabbit[i] = -2 }
    if G.challenge {
        if rnd(100) < 30 {
            let sp = G.search_win ? rnd_bit(1 << RB_TABLE | 1 << RB_BOX | 1 << RB_UNDER) : RB_TOILET
            if sp >= 0 { G.rabbit[sp] = -1 }
        }
        return
    }
    let n = rabbit_rules.count
    var todo = Array(repeating: 0, count: n)
    var reserved = 0, used = 0
    for k in 0..<n {
        let ok = rabbit_rules[k].lose != G.search_win && G.level >= rabbit_rules[k].min_level
            && (!rabbit_rules[k].needs_first || (G.memos & 1) != 0)
        todo[k] = ok ? rabbit_rules[k].notes & ~G.memos : 0
        if todo[k] != 0 && (rabbit_rules[k].spots & (rabbit_rules[k].spots - 1)) == 0 { reserved |= rabbit_rules[k].spots }
    }
    for k in 0..<n {
        if todo[k] == 0 || rnd(100) >= rabbit_rules[k].pct { continue }
        var s = rabbit_rules[k].spots
        if (s & (s - 1)) != 0 { s &= ~reserved }
        let sp = rnd_bit(s & ~used)
        if sp < 0 { continue }
        G.rabbit[sp] = rnd_bit(todo[k]); used |= 1 << sp
    }
    if G.search_win && (G.memos & RABBIT_NOTES) == RABBIT_NOTES && rnd(100) < 50 {
        let sp = rnd_bit(rabbit_rules[1].spots & ~used)
        if sp >= 0 { G.rabbit[sp] = -1 }
    }
}

/// UnlockedSkillItems: the three basic cards and those of the unlocked drinks
func card_known(_ c: Int) -> Int {
    var k = c < 3
    for d in 0..<D.COUNT where drinks[d].card == c && (G.unlocked >> d) & 1 != 0 { k = true }
    return !k ? -1 : G.rank[c] > 3 ? 3 : G.rank[c]
}

func special_drinks_unlocked() -> Int {
    var n = 0
    for d in 0..<D.COUNT where drinks[d].special != 0 && (G.unlocked >> d) & 1 != 0 { n += 1 }
    return n
}

private func soul_offered(_ s: Int) -> Bool {
    for i in 0..<SPOT_COUNT where G.spot_soul[i] == s { return true }
    return false
}

/// AppearCondition, AppearOn and "already owned"
func soul_available(_ s: Int) -> Bool {
    let o = souls[s]
    if o.cat != SOUL_COMMON && G.soul_n[s] != 0 { return false }
    if G.search_win ? o.on == APPEAR_LOSE : o.on == APPEAR_WIN { return false }
    if G.challenge { return o.key == 0 && (o.req < 0 || G.soul_n[o.req] != 0) }
    if o.min_level != 0 && G.level < o.min_level { return false }
    if o.only_level != 0 && G.level != o.only_level { return false }
    if G.level_wins < o.wins { return false }
    if special_drinks_unlocked() < o.specials { return false }
    if o.tip != 0 && !G.tip_lust { return false }
    if o.req >= 0 && G.soul_n[o.req] == 0 { return false }
    if o.key != 0 && (G.keys & o.key) != 0 { return false }
    return true
}

func soul_cost(_ s: Int) -> Int { souls[s].cost }
func souls_is_key(_ s: Int) -> Bool { souls[s].key != 0 }

private func free_spot() -> Int {
    var f: [Int] = []
    for i in 0..<SPOT_COUNT where G.spot_soul[i] < 0 && (i == SP_PAINT_L || i == SP_PAINT_R || i == SP_GRAMOPHONE || i == SP_ARMOR) { f.append(i) }
    return f.isEmpty ? -1 : f[rnd(f.count)]
}

/// draw over one category: first a DrawSeriesID, as likely as its heaviest soul, then any soul of it.
private func draw_soul(_ cat: Int) -> Int {
    var c: [Int] = []
    var w = Array(repeating: 0, count: SOUL_COUNT)
    for s in 0..<SOUL_COUNT where souls[s].cat == cat && souls[s].guaranteed == 0 && soul_available(s) && !soul_offered(s) { c.append(s) }
    let n = c.count
    if n == 0 { return -1 }
    func group(_ i: Int) -> Int {
        let si = souls[c[i]].series
        if si != 0 { var j = 0; while j < i { if souls[c[j]].series == si { return j }; j += 1 } }
        return i
    }
    for i in 0..<n {
        let g = group(i)
        let v = souls[c[i]].weight != 0 ? souls[c[i]].weight : 1
        if v > w[g] { w[g] = v }
    }
    var tot = 0
    for i in 0..<n { tot += w[i] }
    var r = rnd(tot)
    var g = 0
    while g < n - 1 && r >= w[g] { r -= w[g]; g += 1 }
    var m: [Int] = []
    for i in 0..<n where group(i) == g { m.append(c[i]) }
    return m[rnd(m.count)]
}

func search_begin(_ win: Bool) {
    G.search_win = win
    var n = G.last_p_alc / 5 + 1
    if n > 4 { n = 4 }
    if n < 1 { n = 1 }
    G.max_searches = win ? n : 1
    G.searches = G.max_searches
    G.bar_drink_used = false; G.recent_n = 0
    for i in 0..<SPOT_COUNT { G.spot_soul[i] = -1 }
    for s in 0..<SOUL_COUNT {
        if souls[s].guaranteed == 0 || !soul_available(s) { continue }
        for i in 0..<SPOT_COUNT where spot_ue_id[i] == souls[s].spot && G.spot_soul[i] < 0 { G.spot_soul[i] = s; break }
    }
    if win {
        for _ in 0..<3 {
            let sp = free_spot()
            if sp < 0 { break }
            var s = draw_soul(rnd(100) < 80 ? SOUL_UNIQUE : SOUL_COMMON)
            if s < 0 { s = draw_soul(SOUL_UNIQUE) }
            if s < 0 { s = draw_soul(SOUL_COMMON) }
            if s >= 0 { G.spot_soul[sp] = s }
        }
    }
    hide_rabbits()
}

/// soul acquired: AcquireEffect now, PassiveEffect permanently, NextRoundEffect for the next round
func soul_acquire(_ s: Int, _ spot: Int) -> Bool {
    let o = souls[s]
    let free = o.cat == SOUL_SPECIAL
    if (!free && G.searches <= 0) || G.coins < o.cost { return false }
    add_coins(-o.cost)
    if !free { G.searches -= 1 }
    if spot >= 0 { G.spot_soul[spot] = -1 }
    if G.soul_n[s] < 255 { G.soul_n[s] += 1 }
    if G.recent_n >= 5 {
        for i in 0..<4 { G.recent[i] = G.recent[i + 1] }
        G.recent_n = 4
    }
    G.recent[G.recent_n] = s; G.recent_n += 1
    if o.unlock >= 0 { G.unlocked |= 1 << o.unlock }
    for c in 0..<C.COUNT where (o.rmask >> c) & 1 != 0 && G.rank[c] < o.rank_to { G.rank[c] = o.rank_to }
    if o.key != 0 { G.keys |= o.key; G.keys_ever |= o.key }
    if o.n_cg != 0 { G.nr_cg = (G.nr_cg != 0 ? G.nr_cg : 1) * o.n_cg }
    G.nr_free += o.n_free; G.nr_max += o.n_max; G.nr_req += o.n_req
    G.nr_draw += o.n_draw; G.nr_draw_mask |= o.n_draw_mask
    if o.n_boost >= 0 { G.nr_boost |= 1 << o.n_boost }
    G.hand_limit = hand_limit_calc()
    return true
}

/// DA_GameLevel_0N.AdvanceCondition
func level_can_advance() -> Bool {
    switch G.level {
    case 1: return (G.keys & K_SILVER) != 0
    case 2: return (G.keys & K_GOLD) != 0
    case 3: return G.level_approved
    case 4: return G.level_wins >= 3
    default: return G.level_wins >= 99
    }
}

func level_advance() {
    G.level_approved = false; G.level_advanced = true
    G.level += 1; G.level_wins = 0; G.round = 1
    if G.level == 3 { G.keys &= ~(K_SILVER | K_GOLD) }
}

func level_won() {
    G.level_wins += 1
    if G.fragment && (G.keys & K_FRAGMENT) == 0 {
        if (G.keys_ever & K_FRAGMENT) == 0 { G.unlocked |= 1 << D.ASTAQUILA }
        G.keys |= K_FRAGMENT; G.keys_ever |= K_FRAGMENT
    }
    if G.level == 3 && G.level_wins == 3 { G.keys |= G.keys_ever & (K_SILVER | K_GOLD) }
    let r = G.level_wins + 1, last = G.challenge ? 99 : 3
    G.round = r > last ? last : r
}

// MARK: - What the cards do (SkillEffects of DA_SkillItemV2_00NN)

private func pool_card() -> Int {
    var pool: [Int] = [0, 1, 2]
    for d in 0..<D.COUNT where drinks[d].card >= 0 && (G.unlocked & (1 << d)) != 0 { pool.append(drinks[d].card) }
    return pool[rnd(pool.count)]
}

func card_needs_glass(_ t: Int) -> Bool { t == C.CHECK || t == C.BLESSING || t == C.BREAK || t == C.HEAVENHELL }
func card_ends_hand(_ t: Int) -> Bool { t == C.TWOHAND || t == C.BELL }

func check_extra_pct(_ r: Int) -> Int { [0, 30, 60, 90][r & 3] }
func twohand_halve_pct(_ r: Int) -> Int { [0, 10, 25, 50][r & 3] }
func bell_pct(_ r: Int) -> Int { [50, 70, 90, 100][r & 3] }

func use_cooloff(_ r: Int) {
    let a = [8, 8, 8, 10][r & 3], m = [3, 2, 1, 1][r & 3]
    G.p_alc -= a
    if G.p_alc < 0 { G.p_alc = 0 }
    G.p_max -= m
    if G.p_max < 1 { G.p_max = 1 }
    G.cooloff_uses += 1
}

func use_blessing(_ r: Int, _ g: Int) {
    let v = G.glass[g].abv * (2 + (r & 3))
    G.glass[g].abv = v > 99 ? 99 : v < -99 ? -99 : v
}

func use_break(_ r: Int, _ g: Int) {
    let n = [0, 1, 1, 2][r & 3]
    G.glass[g].removed = true
    if (r & 3) != 1 || rnd(100) < 50 { G.extra_checks += n }
}

func use_heavenhell(_ water: Bool, _ g: Int) {
    G.glass[g].drink = water ? D.WATER : D.HELLSPIRYTUS
    let v = drinks[G.glass[g].drink].abv * G.mult
    G.glass[g].abv = v > 99 ? 99 : v < -99 ? -99 : v
    G.glass[g].known = true
}

func use_reset(_ r: Int) {
    var i = 0
    while i < G.hand_n {
        if cards[G.hand[i].type].passive == 0 {
            G.hand[i].type = pool_card()
            G.hand[i].sealed = 0
        }
        i += 1
    }
    let p = (r & 3) != 0 ? (r == 1 ? 25 : r == 2 ? 50 : 100) : 0
    if rnd(100) < p { G.extra_checks += 1 }
}

/// Femme's Blessing: the limit drops by 10 unless the player's drink was stronger than hers
func blessing_after_cheers(_ player_abv: Int, _ fam_abv: Int) -> Bool {
    if !G.blessing || player_abv > fam_abv { return false }
    G.p_max -= 10
    if G.p_max < 1 { G.p_max = 1 }
    return true
}

// MARK: - 1.0.2 HardModifiers self-test (DG_V12SELFTEST=1)
func v12_rules_selftest() {
    func log(_ ok: Bool, _ what: String) { NSLog("V12TEST %@ %@", ok ? "PASS" : "FAIL", what) }
    let comboAstaDecree = Fsc(a: R.DECREE, b: R.ASTAQUILA, scaling: 0, cost: 280)
    let comboAstaBless = Fsc(a: R.BLESSING, b: R.ASTAQUILA, scaling: 0, cost: 350)
    let comboNames = Fsc(a: R.DOUBLE, b: R.TAX, scaling: 0, cost: 210) // 1,19
    G = GameState()
    G.difficulty = 1
    G.unlocked = (1 << D.HELLMOUTH) | (1 << D.HELLQUILA) | (1 << D.ASTAQUILA)
    G.f_max = 30; G.f_alc = 0
    log(rule_ok(R.ASTAQUILA), "hard 0%: Astaquila ignores 50% requirement (rule_ok=true)")
    log(rule_combo_weight(comboAstaDecree) == 2, "hard 0%: Decree+Astaquila combo weight 1->2 (got \(rule_combo_weight(comboAstaDecree)))")
    log(rule_combo_weight(comboAstaBless) == 2, "hard 0%: Blessing+Astaquila combo weight 1->2 (got \(rule_combo_weight(comboAstaBless)))")
    log(rule_combo_weight(comboNames) == 1, "hard: unrelated combo weight stays 1 (got \(rule_combo_weight(comboNames)))")
    G.f_alc = 15
    log(rule_combo_weight(comboAstaDecree) == 2, "hard 50%: Decree+Astaquila still weight 2")
    log(rule_weight2(Fsi(r: R.ASTAQUILA, w2: 4, scaling: 0, cost: 200)) == 4, "hard: Astaquila single weight unchanged (4)")
    G.difficulty = 0
    G.f_alc = 0
    log(!rule_ok(R.ASTAQUILA), "normal 0%: Astaquila still requires 50% (rule_ok=false)")
    log(rule_combo_weight(comboAstaDecree) == 0, "normal 0%: Asta combo weight 0 (unavailable)")
    G.f_alc = 15
    log(rule_ok(R.ASTAQUILA), "normal 50%: Astaquila available")
    log(rule_combo_weight(comboAstaDecree) == 1, "normal 50%: Decree+Astaquila weight stays 1 (got \(rule_combo_weight(comboAstaDecree)))")
    log(rule_combo_weight(comboAstaBless) == 1, "normal 50%: Blessing+Astaquila weight stays 1")
    log(rule_weight2(Fsi(r: R.DOUBLE, w2: 4, scaling: 0, cost: 100)) == 4, "normal: Straight/other skill weights unchanged")
    log(comboAstaDecree.a == 13 && comboAstaDecree.b == 6 && comboAstaBless.a == 17 && comboAstaBless.b == 6,
        "HardModifiers loaded: ignore=\(GameData.shared.famSkillsIgnoringFamAlcoholCondition) mult=\(GameData.shared.famSkillComboWeightMultipliers)")
}
