import CoreGraphics
import Foundation

// MARK: - Injuries

/// 打输了会落下的伤（可以叠好几种）。原始值走网络（打架结果、串门名片），只加不改
enum FightInjury: String, CaseIterable, Hashable {
    /// 头上肿了个大包
    case bump
    /// 脸肿了，贴着创可贴
    case swollenFace
    /// 熊猫眼
    case blackEye
    /// 耳朵破了，缠着纱布
    case tornEar
    /// 身上挂彩：几道抓痕 + 一大块创可贴
    case bodyWound
    /// 腿瘸了：前腿缠绷带，走路一瘸一拐，站着拄小拐杖
    case limp
    /// 脑袋缠一圈纱布
    case headBandage

    /// 气泡里怎么说
    var phrase: String {
        switch self {
        case .bump: return "头上肿了个大包"
        case .swollenFace: return "脸肿了"
        case .blackEye: return "成了熊猫眼"
        case .tornEar: return "耳朵破了"
        case .bodyWound: return "身上挂了彩"
        case .limp: return "腿瘸了"
        case .headBandage: return "脑袋缠上了纱布"
        }
    }

    /// 几处伤连成一句：「头上肿了个大包、腿瘸了」
    static func describe(_ injuries: [FightInjury]) -> String {
        injuries.map(\.phrase).joined(separator: "、")
    }
}

/// 一只猫身上的伤：哪些、什么时候好（一起好，绷带一起拆）
struct InjuryState: Equatable {
    private(set) var injuries: Set<FightInjury> = []
    private(set) var healAt: Date?
    /// 伤多久好
    static let healTime: TimeInterval = 15 * 60

    /// 又添了伤：伤叠上去，从现在起重新算多久好
    mutating func add(_ new: [FightInjury], at date: Date) {
        guard !new.isEmpty else { return }
        injuries.formUnion(new)
        healAt = date.addingTimeInterval(Self.healTime)
    }

    /// 现在身上还有哪些伤（到点了就没了）
    func current(at date: Date) -> Set<FightInjury> {
        guard let healAt, date < healAt else { return [] }
        return injuries
    }

    /// 到点了把伤清掉；刚刚好的这一下返回 true（冒个「伤好了」）
    mutating func healIfDue(at date: Date) -> Bool {
        guard let healAt, date >= healAt else { return false }
        injuries = []
        self.healAt = nil
        return true
    }
}

/// 自家猫身上的伤：在家打输了、去同事家打输了都记在这儿，串门名片里也带上。只在内存里，退出就好了
final class MyInjuries {
    static let shared = MyInjuries()
    var state = InjuryState()

    private init() {}
}

// MARK: - Fight

/// 一场架：自家猫和哪只客人猫、在哪、谁赢、输的落下哪些伤。按时间分三幕：对峙 → 扭打 → 结果
struct VisitFight {
    enum Phase: Int, Comparable {
        case faceOff, brawl, aftermath, over

        static func < (lhs: Phase, rhs: Phase) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let visitorID: UUID
    let start: CFTimeInterval
    /// 自家猫赢了
    let hostWins: Bool
    /// 输的那只落下的伤
    let injuries: [FightInjury]
    /// 开打时两只猫脚底在哪（打的时候都定在原地）
    let hostFeet: CGPoint
    let guestFeet: CGPoint
    /// 已经演到哪一幕（每一幕开头的事只做一次）
    var reached: Phase = .faceOff

    static let faceOffTime: CFTimeInterval = 1.6
    static let brawlTime: CFTimeInterval = 3.0
    static let aftermathTime: CFTimeInterval = 2.6
    /// 两只猫一起玩、凑得多近才可能打起来（侧身小猫画布单位）
    static let range: CGFloat = 170
    /// 也不能挨得太近：对峙时两只猫叠在一起看不清
    static let minGap: CGFloat = 70
    /// 每只客人猫每次来串门，凑近时打起来的机会
    static let chance = 0.15
    /// 菜单里点了「打一架」，自家猫多久还没冲到客人跟前就算了
    static let requestTimeout: CFTimeInterval = 25
    /// 飞爪抓来的猫在人家地盘上：自家猫赢的机会
    static let clawHostEdge = 0.7

    func phase(at now: CFTimeInterval) -> Phase {
        let elapsed = now - start
        if elapsed < Self.faceOffTime { return .faceOff }
        if elapsed < Self.faceOffTime + Self.brawlTime { return .brawl }
        if elapsed < Self.faceOffTime + Self.brawlTime + Self.aftermathTime { return .aftermath }
        return .over
    }

    /// 自家猫冲着客人那边
    var hostFacing: CGFloat { guestFeet.x >= hostFeet.x ? 1 : -1 }
    var guestFacing: CGFloat { -hostFacing }

    /// 扭打的那团烟尘在两只猫中间
    func cloudCenter(lift: CGFloat) -> CGPoint {
        CGPoint(x: (hostFeet.x + guestFeet.x) / 2, y: (hostFeet.y + guestFeet.y) / 2 + lift)
    }

    /// 输的那只落下一两处伤
    /// - Parameter roll: 0..<1 的随机数（测试里传固定的）
    static func pickInjuries(roll: () -> Double) -> [FightInjury] {
        var pool = FightInjury.allCases
        let count = roll() < 0.55 ? 1 : 2
        var picked: [FightInjury] = []
        for _ in 0..<count where !pool.isEmpty {
            let index = min(pool.count - 1, Int(roll() * Double(pool.count)))
            picked.append(pool.remove(at: index))
        }
        return picked
    }
}

// MARK: - 王之霸气

/// 技能由宠物所在的主人家统一裁决，避免两端各算一次。
struct RoyalPresence {
    enum Actor: Hashable { case host, visitor(UUID) }
    struct Cast {
        let actor: Actor
        let startedAt: TimeInterval
        func progress(at now: TimeInterval) -> CGFloat {
            CGFloat(min(1, max(0, (now - startedAt) / RoyalPresence.duration)))
        }
    }
    static let duration: TimeInterval = 1.8
    static let cooldown: TimeInterval = 12
    static let frightDuration: TimeInterval = 8
    static let roarEvent = "royalRoar"
    static let frightEvent = "royalFright"
    private(set) var cast: Cast?
    private var lastCast: [Actor: TimeInterval] = [:]
    private(set) var hostFrightenedUntil: TimeInterval = 0

    func active(at now: TimeInterval) -> Cast? {
        cast.flatMap { now >= $0.startedAt && now < $0.startedAt + Self.duration ? $0 : nil }
    }
    func ready(_ actor: Actor, at now: TimeInterval) -> Bool {
        active(at: now) == nil && now - (lastCast[actor] ?? -.infinity) >= Self.cooldown
    }
    mutating func start(_ actor: Actor, at now: TimeInterval, frightenHost: Bool) -> Bool {
        guard now.isFinite, ready(actor, at: now) else { return false }
        cast = Cast(actor: actor, startedAt: now)
        lastCast[actor] = now
        if frightenHost { hostFrightenedUntil = now + Self.frightDuration }
        return true
    }
    mutating func forgetVisitor(_ id: UUID) {
        lastCast.removeValue(forKey: .visitor(id))
        if cast?.actor == .visitor(id) { cast = nil }
    }
}
