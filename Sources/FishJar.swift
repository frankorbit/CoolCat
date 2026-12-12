import Foundation

// MARK: - Wager

/// 围观八角笼押小鱼干：和「庄家」对赌，赔率按开打时的胜率算（谁都不用给谁转账，只在自己机器上记账）。
///
///     押哪边胜率是 p：赢了连本带利拿回 ⌊押的 ÷ p⌋（至少拿回本钱），输了押的就没了
///     势均力敌（50%）押 2 条赢回 4 条；押冷门（25%）押 1 条赢回 4 条；押大热门（95%）押 5 条只赢回 5 条
///     向下取整：长期期望略小于 0，刷不出鱼干
///     一场最多押 5 条，只能押一边；准备时间倒数完就不能再押
enum Wager {
    static let maxStake = 5

    /// 押中了连本带利拿回多少（chance：押的那边开打时的胜率）
    static func payout(stake: Int, chance: Double) -> Int {
        guard stake > 0 else { return 0 }
        let odds = min(CombatPower.maxChance, max(CombatPower.minChance, chance))
        return max(stake, Int((Double(stake) / odds).rounded(.down)))
    }

    /// 赔率写成「×1.9」（押 1 条理论上拿回多少）
    static func describe(chance: Double) -> String {
        let odds = min(CombatPower.maxChance, max(CombatPower.minChance, chance))
        return String(format: "×%.1f", 1 / odds)
    }
}

// MARK: - Fish Jar

/// 鱼干罐：押注用的小鱼干（和每天喂猫的 6 条分开算）。第一次用有 10 条；每天第一次打开时不到 5 条的补到 5 条（低保），
/// 押赢了往里加、押了先从里面扣（这场没打成退回来）。存在 UserDefaults 的 CoolCat.FishJar / CoolCat.FishJarDay
final class MyFishJar {
    static let shared = MyFishJar()
    static let key = "CoolCat.FishJar"
    static let dayKey = "CoolCat.FishJarDay"
    static let initial = 10
    static let allowance = 5
    /// 罐子装不下更多了（防止数字太离谱）
    static let capacity = 9_999

    private let defaults: UserDefaults
    private var day: String
    private(set) var value: Int

    init(defaults: UserDefaults = .standard, today: String = MyFishJar.today()) {
        self.defaults = defaults
        day = defaults.string(forKey: Self.dayKey) ?? ""
        value = (defaults.object(forKey: Self.key) as? Int) ?? Self.initial
        refill(today: today)
    }

    /// 新的一天：不到低保的补到低保
    func refill(today: String = MyFishJar.today()) {
        guard today != day else { return }
        day = today
        value = max(value, Self.allowance)
        save()
    }

    /// 拿出几条（押注）：不够就一条也不拿
    func take(_ count: Int, today: String = MyFishJar.today()) -> Bool {
        refill(today: today)
        guard count > 0, value >= count else { return false }
        value -= count
        save()
        return true
    }

    /// 放回去几条（押赢了、这场没打成退回来）
    func add(_ count: Int) {
        guard count > 0 else { return }
        value = min(Self.capacity, value + count)
        save()
    }

    private func save() {
        defaults.set(value, forKey: Self.key)
        defaults.set(day, forKey: Self.dayKey)
    }

    /// 按本地日历算的「今天」（yyyy-MM-dd）
    static func today(_ date: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
