import Foundation

// MARK: - Trip Log

/// 自家猫这趟在同事家遇到的事：攒成一张小纸条。吃了亏马上贴在空座位上，回家后整理成「串门小报告」跟着猫
struct VisitTripLog: Equatable {
    private(set) var hits = 0
    private(set) var bullies = 0
    private(set) var fish = 0
    /// 被拴住的时刻、主人家说要拴多久、实际拴了多久（松开或回家时才知道）
    private(set) var leashedAt: Date?
    private(set) var leashSpan: TimeInterval = 0
    private(set) var leashHeld: TimeInterval?
    /// 家里有急事，挣断绳子跑回来的
    private(set) var brokeFree = false
    /// 打了一架：赢了没有、输了落下哪些伤
    private(set) var fightWon: Bool?
    private(set) var injuries: [FightInjury] = []

    var isEmpty: Bool { hits == 0 && bullies == 0 && fish == 0 && leashedAt == nil && fightWon == nil }

    /// 吃亏了（挨揍、被揪尾巴、被拴、打输）：值得主人马上知道
    var gotHurt: Bool { hits > 0 || bullies > 0 || leashedAt != nil || fightWon == false }

    /// - Parameter seconds: 拴多久（主人家发来的，已经过 VisitorLeash.maxDuration 封顶）
    mutating func record(_ event: VisitEvent, seconds: TimeInterval?, at date: Date) {
        switch event {
        case .hit: hits += 1
        case .bully: bullies += 1
        case .feed: fish += 1
        case .leash:
            leashedAt = date
            leashSpan = seconds ?? VisitorLeash.maxDuration
        case .unleash:
            if let leashedAt, leashHeld == nil { leashHeld = min(date.timeIntervalSince(leashedAt), leashSpan) }
        }
    }

    mutating func recordFight(won: Bool, injuries: [FightInjury]) {
        fightWon = won
        self.injuries = won ? [] : injuries
    }

    /// 家里有急事（开会、agent 等你……）：还拴着就挣断绳子跑回来
    mutating func breakFree(at date: Date) {
        guard leashedAt != nil, leashHeld == nil else { return }
        brokeFree = true
        record(.unleash, seconds: nil, at: date)
    }

    /// 回家了：还拴着就按拴到现在算（断线、叫回来了）
    mutating func finish(at date: Date) {
        record(.unleash, seconds: nil, at: date)
    }

    /// 一件事一行，要紧的在前面
    var lines: [String] {
        var lines: [String] = []
        if let won = fightWon {
            if won {
                lines.append("🏆 和它家的猫打了一架，打赢了")
            } else {
                lines.append(injuries.isEmpty ? "🥊 打架打输了" : "🥊 打架打输了：\(FightInjury.describe(injuries))")
            }
        }
        if hits > 0 { lines.append(hits == 1 ? "👊 挨了一拳" : "👊 挨了 \(hits) 拳") }
        if bullies > 0 { lines.append(bullies == 1 ? "😈 被揪了尾巴" : "😈 被揪了 \(bullies) 次尾巴") }
        if leashedAt != nil {
            if let held = leashHeld {
                let base = held < 60 ? "🪢 被拴了一会儿" : "🪢 被拴了 \(Int(held / 60)) 分钟"
                lines.append(brokeFree ? base + "，家里有急事，挣断绳子跑回来了" : base)
            } else {
                let span = leashSpan < 60 ? "\(max(1, Int(leashSpan.rounded()))) 秒"
                    : "\(Int((leashSpan / 60).rounded(.up))) 分钟"
                lines.append("🪢 被拴起来了，要拴 \(span)（菜单栏上有倒计时）")
            }
        }
        if fish > 0 { lines.append(fish == 1 ? "🐟 吃了一条小鱼干" : "🐟 吃了 \(fish) 条小鱼干") }
        return lines
    }
}

/// 小本本里的一趟串门
struct VisitTripRecord: Equatable {
    let date: Date
    let host: String
    let lines: [String]
    /// 吃亏了（日记上盖个红章）
    let gotHurt: Bool

    var summary: String { lines.joined(separator: "、") }
}
