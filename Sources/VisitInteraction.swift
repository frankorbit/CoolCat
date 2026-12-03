import CoreGraphics
import Foundation

// MARK: - Events

/// 主人家对客人猫做的事（右键客人猫的菜单）。原始值走网络，只加不改
enum VisitEvent: String, CaseIterable {
    /// 揍一拳：眼冒金星，缓过来就哭着跑回家
    case hit
    /// 揪尾巴：炸毛跳起来，甩一甩接着玩
    case bully
    /// 喂小鱼干：坐下吃完，多待一会儿
    case feed
    /// 拴起来：原地挣扎，最多 10 分钟
    case leash
    /// 绳子松开了（主人家解开、到点了、开会了）
    case unleash

    /// 演一段的动作（拴 / 解开不算，它们是持续状态）
    var isReaction: Bool { self == .hit || self == .bully || self == .feed }

    /// 主人家这边菜单上的字
    var menuTitle: String {
        switch self {
        case .hit: return "👊 揍一拳"
        case .bully: return "😈 揪尾巴"
        case .feed: return "🐟 喂小鱼干"
        case .leash: return "🪢 拴起来（最多 10 分钟）"
        case .unleash: return "🪢 解开绳子"
        }
    }

    /// 客人那边：猫回到家时的提示（最后遇到的是什么）
    static func homecoming(after event: VisitEvent, host: String) -> String {
        switch event {
        case .hit: return "😿 挨了一拳，哭着从「\(host)」家跑回来了"
        case .bully: return "😾 被「\(host)」揪了尾巴，气鼓鼓地回来了"
        case .feed: return "😋 在「\(host)」家吃了小鱼干，心满意足地回来了"
        case .leash, .unleash: return "🪢 被「\(host)」拴了一会儿，终于跑回来了"
        }
    }

    /// 客人那边（猫的主人）收到的提示
    func guestNotice(host: String) -> String {
        switch self {
        case .hit: return "👊 你家猫在「\(host)」家挨了一拳 😿"
        case .bully: return "😈 「\(host)」揪了你家猫的尾巴"
        case .feed: return "🐟 「\(host)」喂了你家猫一条小鱼干"
        case .leash: return "🪢 你家猫被「\(host)」拴起来了！最多 10 分钟"
        case .unleash: return "🪢 「\(host)」家的绳子松开了"
        }
    }
}

// MARK: - Reaction

/// 客人猫正在演的一段反应（挨揍、炸毛、吃鱼）。演的时候漫游暂停，画面由这里接管
struct VisitorReaction {
    let event: VisitEvent
    let start: CFTimeInterval

    static func duration(of event: VisitEvent) -> CFTimeInterval {
        switch event {
        case .hit: return 1.8
        case .bully: return 1.4
        case .feed: return 3.6
        case .leash, .unleash: return 0
        }
    }

    func progress(at now: CFTimeInterval) -> CGFloat {
        let total = Self.duration(of: event)
        guard total > 0 else { return 1 }
        return CGFloat(min(1, max(0, (now - start) / total)))
    }

    func isDone(at now: CFTimeInterval) -> Bool { now - start >= Self.duration(of: event) }

    /// 吃一条小鱼干多待多久、最多多待多久（两边都照这个算，主人家留得住、客人那边也不会提前把猫叫回去）
    static let feedStay: CFTimeInterval = 30
    static let feedStayCap: CFTimeInterval = 60

    /// 已经多待了 already，再吃一条还能多待多久
    static func extraStay(after already: CFTimeInterval) -> CFTimeInterval {
        min(feedStay, max(0, feedStayCap - already))
    }
}

// MARK: - Leash

/// 拴在地上（或窗口顶上）的一根小木桩：客人猫绕着它来回挣扎
struct VisitorLeash {
    /// 木桩在哪（屏幕坐标，脚底那一层）
    var stake: CGPoint
    /// 木桩钉在哪个面上（0 = 屏幕底边）：窗口挪了木桩跟着挪，窗口没了掉到底边
    var surfaceID: Int
    let until: CFTimeInterval
    /// 木桩两边各要留多宽（屏幕点）：绳子长度加半个爪子，挣扎到头脚也还踩在面上
    let room: CGFloat

    /// - Parameter unit: 一个画布单位是多少屏幕点（小猫缩放 × 侧身小猫的放大）
    init(stake: CGPoint, surfaceID: Int, until: CFTimeInterval, unit: CGFloat) {
        self.stake = stake
        self.surfaceID = surfaceID
        self.until = until
        room = (Self.reach + Self.footMargin) * unit
    }

    /// 最多拴多久
    static let maxDuration: CFTimeInterval = 600
    /// 绳子多长（侧身小猫画布单位）：比半个猫身长，走到头时木桩露在身子外面
    static let reach: CGFloat = 62
    /// 挣扎到头时脚离面的边缘至少还留多少（画布单位）
    static let footMargin: CGFloat = 14

    func remaining(at now: CFTimeInterval) -> CFTimeInterval { max(0, until - now) }

    /// 挣扎的一瞬间：离木桩多远（画布单位，正 = 在木桩右边）、朝向、是在走还是在拽
    struct Struggle {
        let offset: CGFloat
        let facing: CGFloat
        let pulling: Bool
    }

    /// 挣扎的样子：沿着绳子来回走，走到头拽一下（停住、身子往外倾）
    func struggle(at time: CGFloat) -> Struggle {
        // 一个来回 4 秒：-1...1 的三角波，头尾各停一下当作拽绳子
        let cycle = (time / 4).truncatingRemainder(dividingBy: 1)
        let wave = cycle < 0.5 ? cycle * 4 - 1 : 3 - cycle * 4
        let clamped = max(-1, min(1, wave * 1.25))
        let pulling = abs(wave * 1.25) >= 1
        // 往右走（前半个来回）朝右；拽的时候脸冲外面使劲
        let facing: CGFloat = pulling ? (clamped > 0 ? 1 : -1) : (cycle < 0.5 ? 1 : -1)
        return Struggle(offset: clamped * Self.reach, facing: facing, pulling: pulling)
    }

    /// 窗口挪了 / 没了：木桩跟着那个面走，往里挪到两边都留够挣扎的地方（别走到半空、走出屏幕）；
    /// 面没了、或者窄得留不够，掉到底边
    mutating func follow(surfaces: [RoamSurface], floor: RoamSurface) {
        if let surface = surfaces.first(where: { $0.id == surfaceID }), surface.contains(x: stake.x),
           surface.width >= room * 2 {
            stake = CGPoint(x: min(max(stake.x, surface.minX + room), surface.maxX - room), y: surface.y)
            return
        }
        surfaceID = floor.id
        stake = CGPoint(x: min(max(stake.x, floor.minX + room), floor.maxX - room), y: floor.y)
    }

    /// 名字牌上的倒计时：「9:32」
    static func countdown(_ seconds: CFTimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Look

/// 客人猫身上的特效（画在猫上面）
enum VisitorEffect: Equatable {
    /// 眼冒金星（进度 0...1）
    case stars(CGFloat)
    /// 气鼓鼓（头上一个怒气符号）
    case anger(CGFloat)
    /// 王之霸气：向外扩散的金色威慑波。
    case royalAura(CGFloat)
    /// 木桩在猫的哪边（画布单位，相对脚底）、绳子拽紧了没有
    case leash(stakeOffset: CGFloat, taut: Bool)
    /// 打架对峙：背毛竖起来
    case hackles
    /// 打输了：眼角挂一滴泪
    case tear
    /// 打赢了：身边冒小星星
    case victory
}

/// 有反应 / 拴着时，客人猫这一帧画成什么样：覆盖漫游给的姿势
struct VisitorLook: Equatable {
    var pose: RoamPose
    var facing: CGFloat
    /// 脚底离基准点多远（画布单位）：横着是挣扎时离木桩的距离，竖着是炸毛跳起来的高度
    var offset: CGPoint = .zero
    var phase: CGFloat = 0
    /// 跳起来的进度 0...1（炸毛时）
    var air: CGFloat = 0
    var shake: CGFloat = 0
    var crouch: CGFloat = 0
    var feedAge: CGFloat? = nil
    var effects: [VisitorEffect] = []
    /// 整只不画（扭打时两只猫都裹在烟尘里）
    var hidden = false

    /// 拴着的时候被揍 / 喂：就在木桩旁边演（木桩露在身子外面）
    static let besideStake: CGFloat = 62

    /// 这一帧怎么画
    /// - Parameters:
    ///   - reaction: 正在演的反应（nil = 没有）
    ///   - leash: 拴着（nil = 没拴）
    ///   - facing: 漫游里本来朝哪边（没拴着时演反应不转身）
    static func make(reaction: VisitorReaction?, leash: VisitorLeash?, facing: CGFloat, now: CFTimeInterval,
                     time: CGFloat) -> VisitorLook? {
        var look: VisitorLook
        if let reaction {
            look = reactionLook(reaction, facing: leash == nil ? facing : -1, now: now)
            if leash != nil {
                look.offset.x = besideStake
                look.effects.append(.leash(stakeOffset: -besideStake, taut: false))
            }
            return look
        }
        guard let leash else { return nil }
        let move = leash.struggle(at: time)
        look = VisitorLook(pose: move.pulling ? .stand : .walk, facing: move.facing,
                           offset: CGPoint(x: move.offset, y: 0), phase: move.pulling ? 0 : time * 9)
        look.effects = [.leash(stakeOffset: -move.offset, taut: move.pulling)]
        return look
    }

    private static func reactionLook(_ reaction: VisitorReaction, facing: CGFloat, now: CFTimeInterval) -> VisitorLook {
        let progress = reaction.progress(at: now)
        switch reaction.event {
        case .hit:
            // 一拳下去压低身子、耳朵往后贴，冒金星
            return VisitorLook(pose: .stalk, facing: facing, effects: [.stars(progress)])
        case .bully:
            // 前 40% 炸毛跳起来，后面落地甩一甩
            if progress < 0.4 {
                let hop = sin(progress / 0.4 * .pi) * 22
                return VisitorLook(pose: .air, facing: facing, offset: CGPoint(x: 0, y: hop), air: progress / 0.4,
                                   effects: [.anger(progress)])
            }
            return VisitorLook(pose: .bodyShake, facing: facing, shake: (progress - 0.4) / 0.6,
                               effects: [.anger(progress)])
        case .feed:
            let age = progress * CGFloat(VisitorReaction.duration(of: .feed))
            return VisitorLook(pose: .sit, facing: facing, feedAge: age)
        case .leash, .unleash:
            return VisitorLook(pose: .sit, facing: facing)
        }
    }
}

// MARK: - Memory

/// 自家猫记仇记恩：在谁家挨揍、被欺负、被拴，一小时内不太爱去；被喂过小鱼干就更爱去（喂一条也就原谅了）。
/// 只在内存里，退出就忘
struct VisitMemory {
    struct Feeling: Equatable {
        /// 记仇到什么时候
        var grudgeUntil: Date?
        /// 吃过几条小鱼干
        var fish = 0
        /// 那位同事的猫叫什么（菜单里的小本本用；按编号记，名字可能会变）
        var name: String?
    }

    /// 按同事的名字记
    private(set) var feelings: [String: Feeling] = [:]
    /// 记仇记多久
    static let grudgeSpan: TimeInterval = 3600
    /// 记仇时还想去的意愿（正常是 1）
    static let grudgeWeight = 0.15
    /// 每条小鱼干多加的意愿、最多算几条
    static let fishWeight = 0.75
    static let fishCap = 4

    mutating func record(_ event: VisitEvent, host: String, name: String? = nil, at date: Date) {
        var feeling = feelings[host] ?? Feeling()
        if let name { feeling.name = name }
        switch event {
        case .hit, .bully, .leash:
            feeling.grudgeUntil = date.addingTimeInterval(Self.grudgeSpan)
        case .feed:
            feeling.fish += 1
            feeling.grudgeUntil = nil
        case .unleash:
            return
        }
        feelings[host] = feeling
    }

    func isHolding(grudgeAgainst host: String, at date: Date) -> Bool {
        feelings[host]?.grudgeUntil.map { $0 > date } ?? false
    }

    /// 想去这家的意愿：1 = 正常
    func weight(for host: String, at date: Date) -> Double {
        let feeling = feelings[host] ?? Feeling()
        let fond = 1 + Double(min(feeling.fish, Self.fishCap)) * Self.fishWeight
        return isHolding(grudgeAgainst: host, at: date) ? Self.grudgeWeight : fond
    }

    /// 自己挑一家去串门：按意愿抽。意愿合起来不到「每家 1」的部分算「不想去，在家待着」（nil）
    /// - Parameter roll: 0..<1 的随机数
    func pick(from hosts: [String], at date: Date, roll: Double) -> String? {
        let weights = hosts.map { weight(for: $0, at: date) }
        let total = weights.reduce(0, +)
        var target = roll * max(total, Double(hosts.count))
        for (host, weight) in zip(hosts, weights) {
            if target < weight { return host }
            target -= weight
        }
        return nil
    }

    /// 小本本里的一位同事：记着仇还要气几分钟、吃过几条鱼、想去这家的劲头
    struct Friend: Equatable {
        let host: String
        let name: String
        /// 还要气几分钟（nil = 没在记仇）
        let grudgeMinutes: Int?
        let fish: Int
        /// 想去这家的劲头（1 = 正常）
        let urge: Double
    }

    /// 记着仇的、吃过鱼的同事（仇消了、也没吃过鱼的不算），记仇的在前、再按名字排
    func friends(at date: Date) -> [Friend] {
        feelings.compactMap { host, feeling -> Friend? in
            let grudge = feeling.grudgeUntil.flatMap { until -> Int? in
                until > date ? max(1, Int((until.timeIntervalSince(date) / 60).rounded(.up))) : nil
            }
            guard grudge != nil || feeling.fish > 0 else { return nil }
            return Friend(host: host, name: feeling.name ?? "某位同事", grudgeMinutes: grudge, fish: feeling.fish,
                          urge: weight(for: host, at: date))
        }
        .sorted { ($0.grudgeMinutes != nil ? 0 : 1, $0.name) < ($1.grudgeMinutes != nil ? 0 : 1, $1.name) }
    }

    /// 小本本里的一行文字（测试、无障碍描述用）
    func entries(at date: Date) -> [String] {
        friends(at: date).map { friend in
            let urge = Int((friend.urge * 100).rounded())
            if let minutes = friend.grudgeMinutes {
                let fish = friend.fish > 0 ? "，吃过的 \(friend.fish) 条鱼也不管用" : ""
                return "😾 记恨「\(friend.name)」：还要气 \(minutes) 分钟\(fish)（想去的劲头 \(urge)%）"
            }
            return "🐟 「\(friend.name)」喂过 \(friend.fish) 条小鱼干，更爱去了（想去的劲头 \(urge)%）"
        }
    }

    /// 菜单里名字后面的小标记：😾 记仇中、🐟×2 吃过鱼
    func badge(for host: String, at date: Date) -> String {
        if isHolding(grudgeAgainst: host, at: date) { return " 😾" }
        let fish = feelings[host]?.fish ?? 0
        return fish > 0 ? " 🐟×\(fish)" : ""
    }
}
