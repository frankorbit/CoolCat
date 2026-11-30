import Foundation

// MARK: - Guest Book

/// 小本本里记的一位客人：长什么样（画头像）、来过几次、在我家遭遇了什么
struct VisitGuestEntry: Equatable {
    var profile: CatProfile
    var visits = 0
    var hits = 0
    var bullies = 0
    var fish = 0
    var leashes = 0
    /// 和我家猫打架：被打赢 / 打赢了我家猫
    var beaten = 0
    var beatUs = 0
    var lastSeen: Date

    var name: String { profile.displayName }

    /// 头像下面的几句小字（我家猫的口气）
    var notes: [String] {
        var notes = [visits <= 1 ? "来玩过 1 次" : "来玩过 \(visits) 次"]
        if hits > 0 { notes.append("挨过我 \(hits) 拳") }
        if bullies > 0 { notes.append("被揪过 \(bullies) 次尾巴") }
        if leashes > 0 { notes.append("被拴过 \(leashes) 回") }
        if fish > 0 { notes.append("蹭了 \(fish) 条鱼") }
        return notes
    }

    /// 盖个章：打架的手下败将 / 打不过的冤家 / 饭友
    var stamp: String? {
        if beatUs > beaten { return "冤家" }
        if beaten > 0 { return "手下败将" }
        if fish >= 2 { return "饭友" }
        return nil
    }
}

/// 小本本：来我家玩过的客人、打架战绩。记仇记恩在 VisitMemory，串门日记在 tripHistory。只在内存里，退出就忘
struct VisitNotebook: Equatable {
    /// 按客人的名字记（名片上只有名字能对上：串门时对方主人家只告诉我们名字）
    private(set) var guests: [String: VisitGuestEntry] = [:]
    private(set) var fightsWon = 0
    private(set) var fightsLost = 0
    /// 最多记几位客人（最久没来的先忘）
    static let guestLimit = 12

    mutating func guestArrived(_ profile: CatProfile, at date: Date) {
        var entry = guests[profile.displayName] ?? VisitGuestEntry(profile: profile, lastSeen: date)
        entry.profile = profile
        entry.visits += 1
        entry.lastSeen = date
        guests[profile.displayName] = entry
        if guests.count > Self.guestLimit,
           let oldest = guests.values.min(by: { $0.lastSeen < $1.lastSeen }) {
            guests[oldest.name] = nil
        }
    }

    /// 我家对客人做了什么（真的演出来那一刻才记，排着没演的不算）
    mutating func did(_ event: VisitEvent, toGuest name: String) {
        guard var entry = guests[name] else { return }
        switch event {
        case .hit: entry.hits += 1
        case .bully: entry.bullies += 1
        case .feed: entry.fish += 1
        case .leash: entry.leashes += 1
        case .unleash: return
        }
        guests[name] = entry
    }

    /// 打了一架（在家和客人打、去同事家打都算）
    /// - Parameter guest: 在自己家和哪位客人打的（去别人家打的是 nil）
    mutating func fought(won: Bool, guest: String?) {
        if won { fightsWon += 1 } else { fightsLost += 1 }
        guard let guest, var entry = guests[guest] else { return }
        if won { entry.beaten += 1 } else { entry.beatUs += 1 }
        guests[guest] = entry
    }

    /// 这只猫长什么样（来过我家才知道；去别人家只知道名字）
    func look(of name: String) -> CatProfile? { guests[name]?.profile }

    /// 最近来过的在前面
    var recentGuests: [VisitGuestEntry] { guests.values.sorted { $0.lastSeen > $1.lastSeen } }
}

/// 打架战绩写成「正」字：每 5 次一个完整的正，剩下的按笔画数（0...4）
enum TallyMarks {
    static func groups(_ count: Int) -> (full: Int, strokes: Int) { (max(0, count) / 5, max(0, count) % 5) }
}
