import Foundation

// MARK: - Combat Power

/// 战斗力：每只猫 10 起步，满级 100，最低 1（再低胜率公式就没意义了）。
/// 名片里带着（CatProfile.power），旧版本没写的当 10。
///
/// 未登录时的输赢规则（登录后非正式对战只扣体力）：
///
///     普通打架（串门时打起来）：赢 +1，输 −1
///     约架（八角笼，两边都点了头）：按胜率定涨跌，赢 +round(8 × 输的几率)，输 −round(8 × 赢的几率)，至少 1；
///         两边用同一个胜率算，一个涨多少另一个就跌多少。势均力敌 ±4；强的欺负弱的赢了只 +1、输了 −7，
///         弱的爆冷赢了 +7。不管胜率多少，长期期望都是 0：挑软柿子刷分、躲着不应战都占不到便宜
///     飞爪抓来打的：友谊赛，两边战斗力都不变（被抓的一方没得选，不能让人靠主场优势刷它的分）
///
/// 胜率：我 / (我 + 对方)，夹在 5%…95% 之间（弱的也总有翻盘的机会）；
/// 飞爪抓来的在人家地盘上，自家猫的赔率再乘 7/3（战斗力一样时正好 70%，和以前的主场优势一致）
enum CombatPower {
    static let initial = 10
    static let maximum = 100
    static let minimum = 1
    static let minChance = 0.05
    static let maxChance = 0.95
    /// 主场优势：赔率乘数
    static let homeOdds = 0.7 / 0.3
    /// 约架的分量：势均力敌时一场涨跌这一半
    static let arenaStakes = 8.0

    /// 这一架是什么性质（决定涨跌多少）
    enum Bout: Equatable {
        case casual
        /// 飞爪抓来打的友谊赛：不涨不跌（抓的一方照样累）
        case friendly
        case challenger
        case challenged
    }

    static func clamp(_ value: Int) -> Int { min(maximum, max(minimum, value)) }

    /// 名片上的战斗力（旧版本没写的当初始值）
    static func of(_ profile: CatProfile) -> Int { clamp(profile.power ?? initial) }

    /// 体力打折以后的战斗力：体力见底只剩一半的劲
    static func effective(power: Int, stamina: Int) -> Double {
        Double(clamp(power)) * (0.5 + 0.5 * Double(Stamina.clamp(stamina)) / Double(Stamina.maximum))
    }

    /// 我这边打赢的几率（体力不传就当满的）
    static func winChance(mine: Int, theirs: Int, homeEdge: Bool = false, myStamina: Int = Stamina.maximum,
                          theirStamina: Int = Stamina.maximum) -> Double {
        var odds = effective(power: mine, stamina: myStamina) / effective(power: theirs, stamina: theirStamina)
        if homeEdge { odds *= homeOdds }
        return min(maxChance, max(minChance, odds / (1 + odds)))
    }

    /// 这一架打完战斗力涨跌多少。chance 是自己这边开打时的胜率（约架按它定涨跌，别的不看）
    static func delta(_ bout: Bout, won: Bool, chance: Double = 0.5) -> Int {
        switch bout {
        case .casual: return won ? 1 : -1
        case .friendly: return 0
        case .challenger, .challenged:
            let odds = min(maxChance, max(minChance, chance))
            let stake = won ? arenaStakes * (1 - odds) : arenaStakes * odds
            let points = max(1, Int(stake.rounded()))
            return won ? points : -points
        }
    }

    /// 打完以后的战斗力（夹在 1…100）
    static func applying(_ bout: Bout, won: Bool, chance: Double = 0.5, to power: Int) -> Int {
        clamp(clamp(power) + delta(bout, won: won, chance: chance))
    }

    static func duelTerms(chance: Double) -> String {
        if AccountCombat.shared.active { return "战力不变，体力赢扣 20 / 输扣 30" }
        let win = describe(delta: delta(.challenger, won: true, chance: chance))
        let lose = describe(delta: delta(.challenger, won: false, chance: chance))
        return "赢 \(win) / 输 \(lose)"
    }

    /// 涨跌写成「+5」「−10」「±0」
    static func describe(delta: Int) -> String {
        delta > 0 ? "+\(delta)" : delta < 0 ? "−\(-delta)" : "±0"
    }
}

/// 小猫面板键盘下面显示的战斗力和体力
struct CombatBadge: Equatable {
    var power: Int
    var stamina: Int
}

// MARK: - Stamina

/// 体力：0…100，满的起步。打一架就累（输的更累），歇着、吃小鱼干慢慢回来；太累了（低于 15）不打架、不接战书。
/// 名片里带着（CatProfile.stamina），旧版本没写的当满的
///
///     普通打架、放飞爪：赢 −10，输 −20      约架：赢 −20，输 −30      被飞爪抓走的一方不扣
///     在座位上歇着每分钟 +1，出门溜达每分钟 +0.4（App 没开的时候也算歇着）；喂一条小鱼干 +15
enum Stamina {
    static let maximum = 100
    /// 低于这个就太累了
    static let tiredBelow = 15
    static let restPerMinute = 1.0
    static let roamPerMinute = 0.4
    static let perFish = 15

    static func clamp(_ value: Int) -> Int { min(maximum, max(0, value)) }

    /// 名片上的体力（旧版本没写的当满的）
    static func of(_ profile: CatProfile) -> Int { clamp(profile.stamina ?? maximum) }

    static func isTired(_ value: Int) -> Bool { value < tiredBelow }

    /// 打一架累掉多少
    static func cost(_ bout: CombatPower.Bout, won: Bool) -> Int {
        switch bout {
        case .casual, .friendly: return won ? 10 : 20
        case .challenger, .challenged: return won ? 20 : 30
        }
    }
}

/// 登录期间只展示服务器快照。未确认的非正式对战按账号保存，重试沿用同一事件号。
final class AccountCombat {
    static let shared = AccountCombat()
    struct Effort: Codable {
        let event, kind: String
        let won: Bool?
        var day: Int?
    }
    private struct Cache: Codable {
        var power = 0, stamina = 0
        var fedToday: Int?
        var pending: [Effort] = []
        var conductVersion, warnedDay: Int?
        var conductWords: [String]?
    }
    private let defaults: UserDefaults
    private let prefix = "CoolCat.AccountCombat.v1."
    private var cache = Cache()
    private(set) var uid: Int?
    var onPowerChange: (() -> Void)?
    var active: Bool { uid != nil }
    var ready: Bool { cache.power > 0 }
    var power: Int { ready ? cache.power : CombatPower.initial }
    var stamina: Int { cache.stamina }
    var pending: [Effort] { cache.pending }
    var fedToday: Int? {
        cache.fedToday.map { $0 + pending.filter { $0.kind == "feed" }.count }
    }

    var conductVersion: Int { cache.conductVersion ?? 0 }
    private var day: Int { Int((Date().timeIntervalSince1970 + 28800) / 86400) }

    func receiveConduct(version: Int?, words: [String]?, punches: Int, serverTime: Double) {
        guard ready else { return }
        let previous = cache.warnedDay
        if punches > 0 { cache.warnedDay = Int((serverTime + 28800) / 86400) }
        if let version, let words {
            cache.conductVersion = version
            cache.conductWords = words
        }
        if previous != cache.warnedDay || words != nil { save() }
    }

    // Warn immediately when the reaction starts. Relay visits are already counted by sendEvent.
    func recordPunch(relayed: Bool) -> Bool {
        guard ready else { return false }
        let today = day
        let warn = cache.warnedDay != today
        cache.warnedDay = today
        if !relayed { enqueue(kind: "punch", won: nil, day: today) }
        else if warn { save() }
        return warn
    }

    // Match only outgoing direct messages, using the server's dictionary.
    func recordDirectLetter(_ text: String?) {
        guard ready, let text, let words = cache.conductWords else { return }
        var compact = "", tokens = Set<String>(), token = ""
        for scalar in text.unicodeScalars.prefix(40) {
            var cp = scalar.value
            if (0xff01...0xff5e).contains(cp) { cp -= 0xfee0 }
            if (65...90).contains(cp) { cp += 32 }
            if (97...122).contains(cp) || (48...57).contains(cp) {
                compact.unicodeScalars.append(Unicode.Scalar(cp)!)
                token.unicodeScalars.append(Unicode.Scalar(cp)!)
            } else {
                if !token.isEmpty { tokens.insert(token); token = "" }
                if (0x4e00...0x9fff).contains(cp) { compact.unicodeScalars.append(scalar) }
            }
        }
        if !token.isEmpty { tokens.insert(token) }
        if words.contains(where: { $0.utf8.allSatisfy { (97...122).contains($0) } ? tokens.contains($0) : compact.contains($0) }) {
            enqueue(kind: "abuse", won: nil, day: day)
        }
    }

    func recordMeal() {
        guard ready, cache.fedToday != nil else { return }
        enqueue(kind: "feed", won: nil)
    }

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    // 仅在凭据恢复成功时调用。旧版本首次升级可能还没有账号编号。
    func restore() { signIn(defaults.integer(forKey: prefix + "last")) }

    func signIn(_ id: Int) {
        guard uid != id else { return }
        uid = id
        cache = Cache()
        if id > 0 {
            defaults.set(id, forKey: prefix + "last")
            if let data = defaults.data(forKey: prefix + String(id)),
               let saved = try? JSONDecoder().decode(Cache.self, from: data),
               (1...100).contains(saved.power), (0...100).contains(saved.stamina) {
                cache = saved
            }
        }
        onPowerChange?()
    }

    func signOut() {
        uid = nil
        defaults.removeObject(forKey: prefix + "last")
        cache = Cache()
        onPowerChange?()
    }

    private func save() {
        guard let uid, uid > 0, let data = try? JSONEncoder().encode(cache) else { return }
        defaults.set(data, forKey: prefix + String(uid))
    }

    func receive(uid id: Int, power: Int, stamina: Int, ack: [String], fedToday: Int? = nil) {
        guard id > 0, uid == id, (1...100).contains(power), (0...100).contains(stamina) else { return }
        let oldPower = cache.power
        let count = cache.pending.count
        cache.pending.removeAll { ack.contains($0.event) }
        guard oldPower != power || cache.stamina != stamina || cache.fedToday != fedToday || count != cache.pending.count else { return }
        cache.fedToday = fedToday
        cache.power = power
        cache.stamina = stamina
        save()
        if oldPower != power { onPowerChange?() }
    }

    func spend(_ bout: CombatPower.Bout, won: Bool) {
        guard ready else { return }
        let kind = bout == .challenger || bout == .challenged ? "duel" : "casual"
        enqueue(kind: kind, won: won)
    }

    private func enqueue(kind: String, won: Bool?, day: Int? = nil) {
        let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        cache.pending.append(Effort(event: id, kind: kind, won: won, day: day))
        save()
    }
}

/// 自家猫的体力（存在 UserDefaults：数值和上次结算的时间，重新打开 App 时把关着的这段补成歇着）
final class MyStamina {
    static let shared = MyStamina(account: .shared)
    static let key = "CoolCat.Stamina"
    static let timeKey = "CoolCat.StaminaTime"

    private let defaults: UserDefaults
    private var exact: Double
    private var lastTick: Date
    private var lastSaved: Date = .distantPast

    private let account: AccountCombat?
    var value: Int {
        if let account, account.active { return account.stamina }
        return Int(exact.rounded(.down))
    }
    var isTired: Bool { Stamina.isTired(value) }

    init(defaults: UserDefaults = .standard, now: Date = Date(), account: AccountCombat? = nil) {
        self.account = account
        self.defaults = defaults
        exact = (defaults.object(forKey: Self.key) as? Double) ?? Double(Stamina.maximum)
        lastTick = (defaults.object(forKey: Self.timeKey) as? Date) ?? now
        regen(until: now, resting: true)
        save(now: now)
    }

    /// 每帧 / 每隔一会儿推一下：歇着（在座位上）回得快，出门溜达回得慢；最多半分钟存一次盘
    func tick(now: Date = Date(), resting: Bool) {
        guard account?.active != true else { return }
        regen(until: now, resting: resting)
        if now.timeIntervalSince(lastSaved) > 30 { save(now: now) }
    }

    /// 吃了一条小鱼干
    func feed(now: Date = Date()) {
        guard account?.active != true else { return }
        regen(until: now, resting: true)
        exact = min(Double(Stamina.maximum), exact + Double(Stamina.perFish))
        save(now: now)
    }

    /// 打完一架：扣体力、马上存盘，返回扣之前、之后
    @discardableResult
    func spend(_ bout: CombatPower.Bout, won: Bool, now: Date = Date()) -> (before: Int, after: Int) {
        if let account, account.active {
            account.spend(bout, won: won)
            return (value, value)
        }
        regen(until: now, resting: true)
        let before = value
        exact = max(0, exact - Double(Stamina.cost(bout, won: won)))
        save(now: now)
        return (before, value)
    }

    private func regen(until now: Date, resting: Bool) {
        let minutes = max(0, now.timeIntervalSince(lastTick) / 60)
        lastTick = now
        let rate = resting ? Stamina.restPerMinute : Stamina.roamPerMinute
        exact = min(Double(Stamina.maximum), exact + minutes * rate)
    }

    private func save(now: Date) {
        lastSaved = now
        defaults.set(exact, forKey: Self.key)
        defaults.set(lastTick, forKey: Self.timeKey)
    }
}

/// 自家猫的战斗力（存在 UserDefaults 的 CoolCat.CombatPower 里）
final class MyCombatPower {
    static let shared = MyCombatPower(account: .shared)
    static let key = "CoolCat.CombatPower"

    private let defaults: UserDefaults
    private var localValue: Int
    private let account: AccountCombat?
    var value: Int {
        if let account, account.active { return account.power }
        return localValue
    }

    init(defaults: UserDefaults = .standard, account: AccountCombat? = nil) {
        self.account = account
        self.defaults = defaults
        localValue = CombatPower.clamp((defaults.object(forKey: Self.key) as? Int) ?? CombatPower.initial)
    }

    /// 记一架的输赢：马上存盘（约架开打前就记上，中途退出、断网也躲不掉），返回涨跌前后
    @discardableResult
    func record(_ bout: CombatPower.Bout, won: Bool, chance: Double = 0.5) -> (before: Int, after: Int) {
        let before = value
        guard account?.active != true else { return (before, before) }
        localValue = CombatPower.applying(bout, won: won, chance: chance, to: before)
        defaults.set(value, forKey: Self.key)
        return (before, value)
    }
}
