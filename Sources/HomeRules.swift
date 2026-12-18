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
        return served != nil && !meals.eaten.contains(id) && (0..<tankCapacity).contains(meals.tankSlot ?? 0)
    }
    // Optional to decode v1 without replacing the player's inventory or ledger.
    struct ActivityEvent: Codable, Equatable {
        let id: String
        let kind: String
    }
    enum Treat: String, Codable, CaseIterable {
        case paper, bubbles, bouquet
        var material: Material { self == .paper ? .board : self == .bubbles ? .feed : .grass }
        var cost: Int { self == .paper ? 3 : self == .bubbles ? 4 : 6 }
        var name: String { self == .paper ? "彩色纸球" : self == .bubbles ? "鱼缸泡泡" : "蝴蝶花束" }
    }
    struct Keepsake: Codable, Equatable {
        let id, name: String
        let date: Date
        var framed = false
    }
    struct LocalOrder: Codable, Equatable {
        let id: String
        let item: String
        var treat: Treat? { Treat(rawValue:item) }
        var kind: String { treat == nil ? "print" : "use" }
        var price: Int { treat?.cost ?? 12 }
    }
    struct Economy: Codable, Equatable {
        var order: LocalOrder?
        var photos: [Keepsake]?
        var bubblesUntil: Date?
        var paperReady: Bool?
        var bouquetReady: Bool?
        var earned = 0, stamps = 0
        var counts: [String:Int] = [:]
        var items: Set<String> = []
        var wish: String?
        var account: Int?
        var styles: [String:String]?
        var mutedLights: Bool?
        var windowStyles: Set<Furniture>?
        var legacyDesktop: Bool?
        var legacyWindow: Set<Furniture>?
        var pending: [ActivityEvent] = []
    }
    static let goods: [(key:String, name:String, cost:Int)] = [
        ("yarn","毛线球",24), ("garden","花盆",48), ("scratch","猫抓板",72),
        ("fountain","饮水机",96), ("litter","猫砂盆",120), ("wand","逗猫棒",144),
        ("tunnel","猫隧道",168), ("tree","猫爬架",216), ("shelf","奖杯架",60)
    ]
    struct Upgrade {
        let base, name, detail: String
        let cost: Int
        var key: String { "up." + base }
        init(_ base: String,_ name: String,_ cost: Int,_ detail: String) {
            self.base=base; self.name=name; self.cost=cost; self.detail=detail
        }
    }
    static let upgrades = [
        Upgrade("tank","全景鱼缸",120,"灯光 · 展示位从 3 个增至 5 个"),
        Upgrade("box","双层纸堡",60,"纸箱 · 城堡瞭望台"),
        Upgrade("bed","暖绒猫窝",60,"猫窝 · 翻身入睡"),
        Upgrade("dish","双拼餐盘",60,"猫碗 · 餐后舔爪"),
        Upgrade("yarn","彩虹毛线球",60,"毛线球 · 彩色拖尾与抱球"),
        Upgrade("garden","双株花盆",90,"花盆 · 双株与稀有蝶来访"),
        Upgrade("scratch","立式猫抓板",60,"猫抓板 · 伸懒腰"),
        Upgrade("fountain","循环喷泉",90,"饮水机 · 水光与双水柱"),
        Upgrade("litter","小屋猫砂盆",60,"猫砂盆 · 瓦顶小屋"),
        Upgrade("wand","羽毛逗猫棒",90,"逗猫棒 · 腾空扑击"),
        Upgrade("tunnel","弯道隧道",90,"猫隧道 · 躲猫猫"),
        Upgrade("tree","云端爬架",120,"猫爬架 · 高处观景台")
    ]
    static let themes: [(key:String,name:String,cost:Int)] = [
        ("theme.cream","奶油午后",360),("theme.forest","森林小屋",480),("theme.night","星夜观赛",600)
    ]
    static var catalog: [(key:String,name:String,cost:Int)] {
        goods + themes + upgrades.map { ($0.key,$0.name,$0.cost) }
    }
    func ownsBase(_ key: String) -> Bool {
        ["tank","box","bed","dish"].contains(key) || wallet.items.contains(key)
    }
    func upgraded(_ key: String) -> Bool { ownsBase(key) && wallet.items.contains("up." + key) }
    var tankCapacity: Int { upgraded("tank") ? 5 : 3 }
    func style(_ key: String) -> String? {
        guard let theme = wallet.styles?[key], wallet.items.contains(theme) else { return nil }
        return theme
    }
    private(set) var economy: Economy?
    var wallet: Economy { economy ?? Economy() }
    var photos: [Keepsake] { wallet.photos ?? [] }
    func availableMaterial(_ material: Material) -> Int {
        inventory[material,default:0] - (wallet.order?.treat?.material == material ? 1 : 0)
    }
    var wishText: String? {
        guard let item = Self.catalog.first(where: { $0.key == wallet.wish }) else { return nil }
        return balance >= item.cost ? item.name + "已攒够" : item.name + "还差 \(item.cost - balance) 币"
    }
    mutating func migrate(desktop: Bool, account: Int?) {
        guard economy == nil else { return }
        var progress = Economy()
        progress.account = account
        progress.earned = min(24, [0,12,20,26,30][rewarded])
        if account == nil {
            progress.legacyDesktop = desktop
            progress.legacyWindow = owned
        }
        if desktop { progress.items = Set(Self.goods.dropLast().map(\.key)) }
        economy = progress
    }
    // Legacy furniture is a local entitlement. It never changes the server balance.
    mutating func inheritFurniture(from guest: Self) {
        if guest.wallet.legacyDesktop == true { economy?.items.formUnion(Self.goods.dropLast().map(\.key)) }
        let inherited = guest.wallet.legacyWindow ?? []
        owned.formUnion(inherited)
        placed.formUnion(guest.placed.intersection(inherited))
    }
    mutating func reconcile(balance: Int, earned: Int, stamps: Int, items: [String], ack: String?) {
        guard wallet.account != nil else { return }
        self.balance = balance
        economy?.earned = earned
        economy?.stamps = stamps
        economy?.items.formUnion(items)
        if let wish = wallet.wish, wallet.items.contains(wish) { economy?.wish = nil }
        if items.contains("cushion") && owned.insert(.cushion).inserted { placed.insert(.cushion) }
        if items.contains("boxTunnel") && owned.insert(.tunnel).inserted { placed.insert(.tunnel) }
        if let ack { economy?.pending.removeAll { $0.id == ack } }
    }
    enum CatchChoice { case keep, release, feed }
    enum Action {
        case open, care, play, tend
        case purchase(String), wish(String?)
        case capture(String), discardPhoto(String), localOrder(String), finishOrder(String,Bool), trigger(Treat)
        case style(String?,base:String?), muteLights(Bool), windowStyle(Furniture,Bool)
        case reel(Zone, speciesRoll: Int, tailRoll: Int)
        case stockPond(Zone, speciesRoll: Int, tailRoll: Int)
        case resolve(UUID, CatchChoice)
        case display(UUID, replacing: UUID?)
        case remove(UUID)
        case makeFeed(UUID)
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
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year! * 100 + parts.month!) * 100 + parts.day!
    }
    var species: Set<Int> { Set(fish.map(\.species)) }
    var spareCatch: Fish? {
        let counts = Dictionary(grouping:fish,by:\.species)
        return fish.last { available($0.id) && !tank.contains($0.id) && (counts[$0.species]?.count ?? 0)>1 }
    }
    var residents: [Fish] { tank.compactMap { id in fish.first { $0.id == id } } }

    private mutating func post(_ label: String, _ amount: Int) {
        balance += amount
        ledger.append(Entry(day: day, label: label, delta: amount, balance: balance))
        if ledger.count > 100 { ledger.removeFirst() }
    }

    private mutating func activity(_ kind: String, _ label: String) {
        let amounts = ["care":[6], "catch":[6,2], "mouse":[4], "caught":[2],
                       "play":[4], "tend":[4], "trip":[4], "open":[12]]
        let i = wallet.counts[kind,default:0]
        guard let steps = amounts[kind], steps.indices.contains(i) else { return }
        economy?.counts[kind] = i + 1
        if wallet.account != nil {
            // The server chooses the amount. Never mint spendable cloud coins locally.
            let id = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            economy?.pending.append(ActivityEvent(id: id, kind: kind))
            return
        }
        if kind == "open" { post(label, 12); return }
        let previous = wallet.earned
        let amount = min(24 - previous, steps[i])
        guard amount > 0 else { return }
        post(label, amount)
        economy?.earned += amount
        if previous < 10 && wallet.earned >= 10 {
            economy?.stamps += 1
            if wallet.stamps == 5 {
                economy?.stamps = 0
                post("集齐五枚爪印", 20)
            }
        }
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
        next.migrate(desktop: false, account: nil)
        let key = Self.dayKey(now)
        if key > day {
            next.day = key
            next.rewarded = 0
            next.economy?.counts = [:]
            next.economy?.earned = 0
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
            if opened { activity("care", "照顾小猫") }
            return
        case .open:
            guard !opened else { return }
            opened = true
            activity("open", "初次打开小家")
            if cared { activity("care", "照顾小猫") }
            latest = "纸箱里有一根鱼竿，去试试看吧"
            return
        default: guard opened else { throw Failure.invalid }
        }
        switch action {
        case .open, .care: break
        case .play: activity("play", "陪猫玩耍")
        case .tend: activity("tend", "照料小家")
        case .capture(let label):
            guard photos.count < 100 else { throw Failure.full }
            let key = UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"")
            let updated = [Keepsake(id:key,name:label,date:now)] + photos
            economy?.photos = updated
            latest = "已拍下" + label
        case .discardPhoto(let key):
            guard wallet.order?.item != key, photos.contains(where: { $0.id == key && !$0.framed }) else { throw Failure.invalid }
            economy?.photos?.removeAll { $0.id == key }
            latest = "已移除照片"
        case .localOrder(let item):
            guard wallet.order == nil else { throw Failure.invalid }
            let order = LocalOrder(id:UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:""),item:item)
            if let treat = order.treat {
                guard availableMaterial(treat.material)>0 else { throw Failure.invalid }
                if treat == .bouquet && (!ownsBase("garden") || wallet.bouquetReady == true) { throw Failure.invalid }
                if treat == .paper && wallet.paperReady == true { throw Failure.invalid }
            } else {
                guard photos.contains(where: { $0.id == item && !$0.framed }) else { throw Failure.invalid }
            }
            guard balance >= order.price else { throw Failure.balance }
            economy?.order = order
            latest = "等待小聚确认"
            if wallet.account == nil { try execute(.finishOrder(order.id,true),now:now) }
        case .finishOrder(let id,let paid):
            guard let order = wallet.order, order.id == id else { return }
            economy?.order = nil
            guard paid else { latest = "购买未完成，材料已保留"; return }
            if wallet.account == nil { post(order.treat?.name ?? "冲印照片",-order.price) }
            if let treat = order.treat {
                guard inventory[treat.material,default:0]>0 else { throw Failure.invalid }
                inventory[treat.material,default:0] -= 1
                switch treat {
                case .paper: economy?.paperReady = true; latest = "桌面小猫空闲时会追彩球"
                case .bouquet: economy?.bouquetReady = true; latest = "摆出花盆，等待彩蝶来访"
                case .bubbles:
                    let end = max(wallet.bubblesUntil ?? now,now).addingTimeInterval(1800)
                    economy?.bubblesUntil = end
                    latest = "鱼缸泡泡时长增加 30 分钟"
                }
            } else {
                guard let i = photos.firstIndex(where: { $0.id == order.item }) else { throw Failure.invalid }
                economy?.photos?[i].framed = true
                latest = "已冲印，可反复展示"
            }
        case .trigger(let effect):
            switch effect {
            case .paper: guard wallet.paperReady == true else { throw Failure.invalid }; economy?.paperReady = false
            case .bouquet: guard wallet.bouquetReady == true else { throw Failure.invalid }; economy?.bouquetReady = false
            case .bubbles: throw Failure.invalid
            }
        case .windowStyle(let part,let enabled):
            guard owned.contains(part), ownsBase(part == .cushion ? "bed" : "tunnel") else { throw Failure.invalid }
            var pieces = wallet.windowStyles ?? []
            if enabled { pieces.insert(part) } else { pieces.remove(part) }
            economy?.windowStyles = pieces
            latest = enabled ? "已应用窗口外观" : "已恢复桌面外观"
        case .style(let theme,let base):
            if let theme {
                guard Self.themes.contains(where: { $0.key == theme }), wallet.items.contains(theme) else { throw Failure.invalid }
            }
            if let base {
                guard Self.upgrades.contains(where: { $0.base == base }), ownsBase(base) else { throw Failure.invalid }
            }
            var styles = wallet.styles ?? [:]
            for part in Self.upgrades where base == nil || base == part.base { styles[part.base] = theme }
            economy?.styles = styles
            latest = theme == nil ? "已恢复原色" : "已应用主题"
        case .muteLights(let muted):
            economy?.mutedLights = muted
            latest = muted ? "已关闭赛果灯" : "已开启赛果灯"
        case .wish(let key):
            if let key {
                guard Self.catalog.contains(where: { $0.key == key }), !wallet.items.contains(key) else { throw Failure.invalid }
                if let part = Self.upgrades.first(where: { $0.key == key }), !ownsBase(part.base) { throw Failure.invalid }
            }
            economy?.wish = key
        case .purchase(let key):
            guard wallet.account == nil, let item = Self.catalog.first(where: { $0.key == key }) else { throw Failure.invalid }
            guard !wallet.items.contains(key) else { return }
            if let part = Self.upgrades.first(where: { $0.key == key }), !ownsBase(part.base) { throw Failure.invalid }
            guard balance >= item.cost else { throw Failure.balance }
            post(item.name, -item.cost)
            economy?.items.insert(key)
            if wallet.wish == key { economy?.wish = nil }
            latest = item.name + " 已解锁"
        case .stockPond(let zone, let roll, let tail):
            // Desktop catches go straight into the aquarium. Save the catch, collection
            // and tank together so a failed write never leaves a half-settled fish.
            try execute(.reel(zone, speciesRoll: roll, tailRoll: tail), now: now)
            if let duplicate = pending { try execute(.resolve(duplicate.id, .keep), now: now) }
            guard let newest = fish.last else { throw Failure.invalid }
            if tank.count == tankCapacity, let oldest = tank.first {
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
            activity("catch", "钓到" + catchFish.name)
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
            if let slot = meals?.tankSlot, tank.count < tankCapacity { tank.insert(id, at: min(slot, tank.count)) }
            meals?.dish = nil
            meals?.tankSlot = nil
            latest = "已从猫碗收回"
        case .eat(let id):
            guard meals?.dish == id, let due = meals?.hungryAt, now >= due else { throw Failure.invalid }
            meals?.eaten.insert(id)
            meals?.dish = nil
            meals?.tankSlot = nil
            meals?.hungryAt = now.addingTimeInterval(120)
            activity("care", "猫碗喂鱼")
            latest = "吃饱啦"
        case .display(let id, let previous):
            guard available(id) else { throw Failure.invalid }
            guard let item = fish.first(where: { $0.id == id }), !tank.contains(id) else { throw Failure.invalid }
            if let old = previous {
                guard let slot = tank.firstIndex(of: old) else { throw Failure.invalid }
                tank[slot] = id
            } else {
                guard tank.count < tankCapacity else { throw Failure.invalid }
                tank.append(id)
            }
            latest = item.name + " 住进了鱼缸"
        case .makeFeed(let id):
            guard let spare = spareCatch, spare.id == id else { throw Failure.invalid }
            latest = spare.name
            try add(.feed,discardOverflow:false)
            fish.removeAll { $0.id == id }
        case .remove(let id):
            guard tank.contains(id) else { throw Failure.invalid }
            tank.removeAll { $0 == id }
            latest = "鱼已收回收藏"
        case .buy(let piece):
            guard !owned.contains(piece) else { return }
            guard wallet.account == nil else { throw Failure.invalid }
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
            activity("mouse", "完成捕鼠")
            if caught { activity("caught", "捉到了小老鼠") }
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
            activity("trip", "收取探险")
        case .cancelTrip(let id):
            guard trip?.id == id else { throw Failure.invalid }
            trip = nil
            latest = "已提前结束探险"
        case .fold:
            guard availableMaterial(.board) > 0 else { throw Failure.invalid }
            inventory[.board, default: 0] -= 1
            activity("play", "折纸球")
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
