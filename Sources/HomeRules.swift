import Foundation

/// Local-only profile. Never use the IDs or balance here as proof of cloud ownership.
struct HomeProfile: Codable, Equatable {
    enum Zone: Int, Codable, CaseIterable {
        case shallow, deep, night
        var title: String { ["浅水", "深水", "夜色"][rawValue] }
    }
    struct Fish: Codable, Equatable {
        let id: UUID
        let species: Int
        let special: Bool
        static let names = ["蜜橘鱼", "桃花鱼", "蓝莓鱼", "青柠鱼", "星斑鱼", "月光鱼"]
        var name: String { Self.names[species] + (special ? " · 星尾" : "") }
    }
    enum Furniture: String, Codable, CaseIterable {
        case cushion, tunnel
        var name: String { self == .cushion ? "窗台软垫" : "纸箱隧道" }
        var cost: Int { self == .cushion ? 24 : 60 }
    }
    enum Material: String, Codable, CaseIterable {
        case feed, board, grass
        var name: String {
            switch self {
            case .feed: return "鱼料"
            case .board: return "纸板"
            case .grass: return "猫草"
            }
        }
    }
    struct Entry: Codable, Equatable {
        let day: Int
        let label: String
        let delta: Int
        let balance: Int
    }
    struct Trip: Codable, Equatable {
        let id: UUID
        let reward: Material
        let due: Date
    }
    // Keep catches as the lifetime collection. Only unserved, uneaten IDs are available.
    struct Meals: Codable, Equatable {
        var hungryAt: Date
        var dish: UUID?
        var tankSlot: Int?
        var eaten: Set<UUID> = []
    }
    private(set) var meals: Meals?
    var served: Fish? {
        guard let id = meals?.dish else { return nil }
        return fish.first { $0.id == id }
    }
    func available(_ id: UUID) -> Bool {
        meals?.dish != id && meals?.eaten.contains(id) != true
    }
    var validMeals: Bool {
        guard let meals else { return true }
        guard meals.eaten.isSubset(of: Set(fish.map(\.id))), tank.allSatisfy(available) else { return false }
        guard let id = meals.dish else { return meals.tankSlot == nil }
        return served != nil && !meals.eaten.contains(id) && (0...2).contains(meals.tankSlot ?? 0)
    }
    enum CatchChoice { case keep, release, feed }
    enum Action {
        case open, care
        case reel(Zone, speciesRoll: Int, tailRoll: Int)
        case stockPond(Zone, speciesRoll: Int, tailRoll: Int)
        case resolve(UUID, CatchChoice)
        case display(UUID, replacing: UUID?)
        case remove(UUID)
        case serve(UUID, firstHunger: Date), takeBack(UUID), eat(UUID)
        case buy(Furniture)
        case place(Furniture, Bool)
        case mouse(caught: Bool, discardOverflow: Bool)
        case depart(Material)
        case returnFromTrip(UUID, discardOverflow: Bool)
        case cancelTrip(UUID)
        case fold
    }
    enum Failure: String, Error {
        case invalid = "状态已变化，请重新选择"
        case full = "材料已满，先用掉一份或放弃新增"
        case balance = "爪币不足"
        case early = "明信片还在路上"
        case corrupt = "存档无法读取，已保留原文件"
    }

    private(set) var schema = 1
    let id: UUID
    private(set) var opened = false
    private(set) var balance = 0
    private(set) var day = 0
    private(set) var rewarded = 0
    private(set) var cared = false
    private(set) var ledger: [Entry] = []
    private(set) var owned: Set<Furniture> = []
    private(set) var placed: Set<Furniture> = []
    private(set) var fish: [Fish] = []
    private(set) var tank: [UUID] = []
    private(set) var pending: Fish?
    private(set) var repeats = [0, 0, 0]
    private(set) var ordinary = 0
    private(set) var inventory: [Material: Int] = [:]
    private(set) var trip: Trip?
    private(set) var miceCaught = 0
    private(set) var latest = ""
    private(set) var revision = 0

    init(id: UUID = UUID()) { self.id = id }
    static func dayKey(_ date: Date) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year! * 100 + parts.month!) * 100 + parts.day!
    }
    static let prizes = [12, 8, 6, 4]
    var species: Set<Int> { Set(fish.map(\.species)) }
    var residents: [Fish] { tank.compactMap { id in fish.first { $0.id == id } } }

    private mutating func post(_ label: String, _ amount: Int) {
        balance += amount
        ledger.append(Entry(day: day, label: label, delta: amount, balance: balance))
        if ledger.count > 100 { ledger.removeFirst() }
    }

    private mutating func activity(_ label: String) {
        guard rewarded < Self.prizes.count else { return }
        post(label, Self.prizes[rewarded])
        rewarded += 1
    }

    private mutating func add(_ material: Material, discardOverflow: Bool) throws {
        if inventory[material, default: 0] < 6 {
            inventory[material, default: 0] += 1
            latest += " · " + material.name + " +1"
        } else if !discardOverflow {
            throw Failure.full
        } else {
            latest += " · 已放弃新增" + material.name
        }
    }

    /// Apply to a copy so a rejected command cannot partially mutate the current snapshot.
    func applying(_ action: Action, now: Date) throws -> Self {
        var next = self
        let key = Self.dayKey(now)
        if key > day {
            next.day = key
            next.rewarded = 0
            next.cared = false
        }
        try next.execute(action, now: now)
        if self != next { next.revision += 1 }
        return next
    }

    // Preview and settlement must use the same species, including the guaranteed catch.
    func nextSpecies(in zone: Zone, roll: Int) -> (index: Int, streak: Int) {
        let z = zone.rawValue
        let base = z * 2
        let found = species
        let missing = [base, base + 1].filter { !found.contains($0) }
        let index = missing.count == 2 || (missing.count == 1 && repeats[z] >= 3) ? missing[0] : base + roll
        return (index, missing.count == 1 && found.contains(index) ? repeats[z] + 1 : 0)
    }

    private mutating func execute(_ action: Action, now: Date) throws {
        switch action {
        case .care:
            guard !cared else { return }
            cared = true
            if opened { activity("照顾小猫") }
            return
        case .open:
            guard !opened else { return }
            opened = true
            if cared { activity("照顾小猫") }
            post("初次打开小家", 12)
            latest = "纸箱里有一根鱼竿，去试试看吧"
            return
        default: guard opened else { throw Failure.invalid }
        }
        switch action {
        case .open, .care: break
        case .stockPond(let zone, let roll, let tail):
            // Desktop catches go straight into the aquarium. Save the catch, collection
            // and tank together so a failed write never leaves a half-settled fish.
            try execute(.reel(zone, speciesRoll: roll, tailRoll: tail), now: now)
            if let duplicate = pending { try execute(.resolve(duplicate.id, .keep), now: now) }
            guard let newest = fish.last else { throw Failure.invalid }
            if tank.count == 3, let oldest = tank.first {
                try execute(.remove(oldest), now: now)
            }
            try execute(.display(newest.id, replacing: nil), now: now)
        case .reel(let zone, let roll, let tail):
            guard pending == nil, (0..<2).contains(roll), (0..<100).contains(tail) else { throw Failure.invalid }
            let (index, streak) = nextSpecies(in: zone, roll: roll)
            let found = species
            repeats[zone.rawValue] = streak
            let catchFish = Fish(id: UUID(), species: index, special: ordinary >= 9 || tail < 10)
            ordinary = catchFish.special ? 0 : ordinary + 1
            if found.contains(index) { pending = catchFish } else { fish.append(catchFish) }
            activity("钓到" + catchFish.name)
            latest = (pending == nil ? "首次发现" : "又钓到了") + catchFish.name
        case .resolve(let id, let choice):
            guard let item = pending, item.id == id else { throw Failure.invalid }
            latest = item.name
            switch choice {
            case .keep:
                fish.append(item)
                latest += " 已入藏"
            case .release: latest += " 游回了水里"
            case .feed: try add(.feed, discardOverflow: false)
            }
            pending = nil
        case .serve(let id, let firstHunger):
            guard meals?.dish == nil, available(id), let item = fish.first(where: { $0.id == id }) else {
                throw Failure.invalid
            }
            if meals == nil { meals = Meals(hungryAt: firstHunger) }
            meals?.tankSlot = tank.firstIndex(of: id)
            tank.removeAll { $0 == id }
            meals?.dish = id
            latest = item.name + " 已放进猫碗"
        case .takeBack(let id):
            guard meals?.dish == id else { throw Failure.invalid }
            if let slot = meals?.tankSlot, tank.count < 3 { tank.insert(id, at: min(slot, tank.count)) }
            meals?.dish = nil
            meals?.tankSlot = nil
            latest = "已从猫碗收回"
        case .eat(let id):
            guard meals?.dish == id, let due = meals?.hungryAt, now >= due else { throw Failure.invalid }
            meals?.eaten.insert(id)
            meals?.dish = nil
            meals?.tankSlot = nil
            meals?.hungryAt = now.addingTimeInterval(120)
            latest = "吃饱啦"
        case .display(let id, let previous):
            guard available(id) else { throw Failure.invalid }
            guard let item = fish.first(where: { $0.id == id }), !tank.contains(id) else { throw Failure.invalid }
            if let old = previous {
                guard let slot = tank.firstIndex(of: old) else { throw Failure.invalid }
                tank[slot] = id
            } else {
                guard tank.count < 3 else { throw Failure.invalid }
                tank.append(id)
            }
            latest = item.name + " 住进了鱼缸"
        case .remove(let id):
            guard tank.contains(id) else { throw Failure.invalid }
            tank.removeAll { $0 == id }
            latest = "鱼已收回收藏"
        case .buy(let piece):
            guard !owned.contains(piece) else { return }
            guard balance >= piece.cost else { throw Failure.balance }
            post(piece.name, -piece.cost)
            owned.insert(piece)
            placed.insert(piece)
            latest = piece.name + " 已摆好"
        case .place(let piece, let show):
            guard owned.contains(piece) else { throw Failure.invalid }
            if show { placed.insert(piece) } else { placed.remove(piece) }
            latest = piece.name + (show ? " 已摆好" : " 已收起")
        case .mouse(let caught, let discard):
            latest = caught ? "捉到了小老鼠" : "小老鼠跑了，留下一串脚印"
            try add(.board, discardOverflow: discard)
            if caught { miceCaught += 1 }
            activity("完成捕鼠")
        case .depart(let reward):
            guard trip == nil, reward != .feed else { throw Failure.invalid }
            trip = Trip(id: UUID(), reward: reward, due: now.addingTimeInterval(600))
            latest = "小猫寄出了一张探险明信片"
        case .returnFromTrip(let id, let discard):
            guard let journey = trip, journey.id == id else { throw Failure.invalid }
            guard now >= journey.due else { throw Failure.early }
            latest = "收到探险明信片"
            try add(journey.reward, discardOverflow: discard)
            trip = nil
            activity("收取探险")
        case .cancelTrip(let id):
            guard trip?.id == id else { throw Failure.invalid }
            trip = nil
            latest = "已提前结束探险"
        case .fold:
            guard inventory[.board, default: 0] > 0 else { throw Failure.invalid }
            inventory[.board, default: 0] -= 1
            latest = "小猫把纸球拨到了纸箱旁"
        }
    }
}

/// A cast never changes the profile. Only a landed fish is settled in HomeStore.
struct HomeCast {
    enum Phase { case waiting, nibble, bite, reeling, escaped, landed }
    let start: TimeInterval
    let nibbles: [TimeInterval]
    let biteAt: TimeInterval
    let side: Double = Bool.random() ? 1 : -1
    private let willEscape: Bool
    private static let reelDuration: TimeInterval = 0.68
    private(set) var phase = Phase.waiting
    private(set) var elapsed: TimeInterval = 0
    private var phaseStart: TimeInterval = 0
    var phaseTime: TimeInterval { elapsed - phaseStart }
    var progress: Double { phase == .reeling ? min(1, phaseTime / Self.reelDuration) : 0 }

    init(start: TimeInterval, beginner: Bool, retry: Bool = false, escapeRoll: Int = .random(in: 0..<100)) {
        self.start = start
        // Roll only once. Protect the first catch and an immediate retry after an escape.
        willEscape = !beginner && !retry && escapeRoll < 10
        var delay = Double.random(in: 0.85...1.6)
        var taps = [TimeInterval]()
        for _ in 0..<(beginner ? 1 : Int.random(in: 1...3)) {
            taps.append(delay)
            delay += Double.random(in: 0.82...1.25)
        }
        nibbles = taps
        biteAt = start + delay
    }

    mutating func pull(at now: TimeInterval) {
        advance(to: now)
        guard phase == .bite else { return }
        phase = .reeling
        phaseStart = elapsed
    }

    mutating func advance(to now: TimeInterval) {
        elapsed = max(elapsed, now - start)
        switch phase {
        case .waiting, .nibble:
            if now >= biteAt {
                phase = .bite
            } else if let tap = nibbles.last(where: { $0 <= elapsed }), elapsed - tap < 0.35 {
                phase = .nibble
                phaseStart = tap
            } else {
                phase = .waiting
            }
        case .reeling:
            let duration = willEscape ? 0.22 : Self.reelDuration
            if phaseTime >= duration {
                phase = willEscape ? .escaped : .landed
                phaseStart += duration
            }
        case .bite, .escaped, .landed: break
        }
    }
}
