import CoreGraphics
import Foundation

// MARK: - Cat Profile

/// 一只猫的「名片」：串门时发给同事，同事那边照着它画出一模一样的猫，头上顶着名字。
/// 毛色、瞳色、装扮都用设置里的原始值（两边是同一个 App，认得出来）
struct CatProfile: Codable, Equatable {
    /// 你给它取的名字（空 = 没取）
    var name: String
    /// 品种名（没取名字时顶在头上的就是它）
    var breed: String
    /// CatCoatTheme.rawValue
    var coat: String
    /// EyeColorTheme.rawValue
    var eye: String
    /// PetSpec.id（大橘、狸花这些）；经典 4 只为 nil
    var petID: String?
    /// CatAccessory.rawValue
    var accessory: String
    /// 只影响友谊赛结果展示，不能用于账号识别或正式赛结算。
    var accountCombat: Bool?
    var siameseSanta: Bool?
    /// PetSpec 猫的完整外观规格（内置与本地自定义猫串门时都携带，对方没有对应版本或 JSON 也能画出来）
    var petSpec: PetSpec? = nil
    /// 身上还没好的伤（FightInjury 原始值，第 4 版起）：打输了的猫去串门，对方那边也看得到它鼻青脸肿
    var injuries: [String]?
    /// 战斗力 1…100（第 8 版起；旧版本没写，当 10）
    var power: Int?
    /// 体力 0…100（第 8 版起；旧版本没写，当满的）
    var stamina: Int?

    /// 名字最长几个字：顶在头上的小牌子放得下
    static let maxNameLength = 12

    /// 顶在头上的名字：取了就用名字，没取就用品种名。都是局域网里别人发来的，一样清理、截断
    var displayName: String {
        let trimmed = Self.cleanName(name)
        guard trimmed.isEmpty else { return trimmed }
        let kind = Self.cleanName(breed)
        return kind.isEmpty ? "同事的猫" : kind
    }

    init(name: String, breed: String, coat: String, eye: String, petID: String?, accessory: String,
         petSpec: PetSpec? = nil, injuries: [String]? = nil, power: Int? = nil,
         stamina: Int? = nil) {
        self.name = name
        self.breed = breed
        self.coat = coat
        self.eye = eye
        self.petID = petID
        self.accessory = accessory
        self.petSpec = petSpec
        self.injuries = injuries
        self.power = power
        self.stamina = stamina
    }

    private enum CodingKeys: String, CodingKey {
        case name, breed, coat, eye, petID, accessory, petSpec, injuries, power, stamina, siameseSanta, accountCombat
    }

    /// 名片是别的版本的 CoolCat 发来的：缺了的字段用默认值，多出来的字段不管。
    /// 以后给名片加字段，新旧版本之间照样串得了门（只加不删，新字段都要能缺省）
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
        breed = try values.decodeIfPresent(String.self, forKey: .breed) ?? ""
        coat = try values.decodeIfPresent(String.self, forKey: .coat) ?? ""
        eye = try values.decodeIfPresent(String.self, forKey: .eye) ?? ""
        petID = try values.decodeIfPresent(String.self, forKey: .petID)
        accountCombat = try? values.decodeIfPresent(Bool.self, forKey: .accountCombat)
        siameseSanta = try? values.decodeIfPresent(Bool.self, forKey: .siameseSanta)
        accessory = try values.decodeIfPresent(String.self, forKey: .accessory) ?? ""
        petSpec = try values.decodeIfPresent(PetSpec.self, forKey: .petSpec)
        // 局域网里别人发来的：最多认几条，认不出的伤由用的地方丢掉
        injuries = try values.decodeIfPresent([String].self, forKey: .injuries).map { Array($0.prefix(8)) }
        // 解不开（比如写成了小数、字符串）就当没写，不连累整张名片
        power = (try? values.decodeIfPresent(Int.self, forKey: .power)).flatMap { $0 }.map(CombatPower.clamp)
        stamina = (try? values.decodeIfPresent(Int.self, forKey: .stamina)).flatMap { $0 }.map(Stamina.clamp)
    }

    /// 去掉换行、制表符这些控制字符和首尾空白，太长的截断
    static func cleanName(_ raw: String) -> String {
        let oneLine = String(raw.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        })
        return String(oneLine.trimmingCharacters(in: .whitespaces).prefix(maxNameLength))
    }
}

/// Only immutable identities and timings cross the wire. Never send remote URLs,
/// animation bytes or a pre-bet list of moves that could reveal the winner.
struct ArenaSkillPlan: Codable, Equatable {
    struct Resource: Codable, Equatable {
        let pet: String
        let revision: Int
        let sha256: String
    }
    struct Cast: Codable, Equatable {
        let challenger: Bool
        let id: String
        let hitMS: Int
        let damageWeight: Int
    }
    let resources: [Resource]
    let casts: [Cast]
}

// MARK: - Messages

/// 串门时两边来回发的消息。客人（guest）是出门的那只猫的主人，主人家（host）是被串门的那台电脑：
///
///     客人 → knock（我想来串门，这是我的名片、我说的是第几版协议；带话时附上 letter，还可以附一张图 image）
///     主人家 → welcome（来吧）/ busy（不方便：开会、客人太多、猫藏起来了……reason 里写着）
///     主人家关着门 → answering（主人在决定开不开，客人多等一会儿）→ 主人点开门才 welcome，不开 / 没应就 busy
///     客人的猫走出自家屏幕 → enter（我出门了）→ 主人家屏幕边跳进来一只猫
///     客人家有急事 → recall（快回来）→ 主人家的客人猫跑出屏幕
///     带话：主人看到气泡了 → read（主人家发给客人：拆开带话啦）
///     主人家揍 / 揪尾巴 / 喂鱼 / 拴住 / 解开了客人猫 → happened（告诉客人：你家猫在这边遇到了什么）
///     两只猫打了一架 → fought（告诉客人：你家猫打赢了 / 打输了落下哪些伤，伤跟着猫回家）
///     客人猫离开主人家屏幕 → bye（它走了，可选带上主人家回话 reply）→ 客人家的猫从屏幕边走回来
///
/// 机械飞爪（反过来：主人家主动连过去，把对方的猫抓过来）：
///
///     抓的一方 → grab（我的名片、我这次启动的编号）
///     被抓的一方 → busy（抓不了：开会、猫不在家、不合群……）/ 飞爪把猫拎出屏幕顶后 grabbed（被抓猫的名片、协议版本）
///     之后这条连接上两边的角色对调：抓的一方当主人家，被抓的一方当客人（fought / happened / bye / recall 照旧）
///     只发给 Bonjour 登记里写着 claw=1 的同事；旧版本没写，抓来的是照着记下的样子画的分身，对方那边不受影响
///
/// 兼容规则：只加不删。新加的关联值一律可选（旧版本发来的消息里没有它，解出来是 nil；旧版本收到多出来的字段直接忽略），
/// 新加的消息类型旧版本解不开会丢掉，所以新流程要在对方的版本号够了时才用
enum VisitMessage: Codable, Equatable {
    /// letter：带话时附上的一句话（第 2 版起）；style：展示样式（信封 / 全屏 / 加急，第 3 版起可选）；
    /// image：带话附的一张图，JPEG 的 base64（第 7 版起，只发给第 7 版以上的主人家：旧版本单行收不了这么长）
    case knock(profile: CatProfile, version: Int? = nil, letter: String? = nil, style: String? = nil,
               image: String? = nil)
    case welcome
    /// 主人家关着门，在问主人开不开（第 5 版起，只发给第 5 版以上的客人）：客人别按没开门算，等 welcome / busy
    case answering
    /// reason：VisitBusyReason 的原始值；不认识的原因当作「不方便」
    case busy(reason: String? = nil)
    case enter
    case recall
    /// 主人看到 / 拆开带话了（第 2 版起）
    case read
    /// 主人家对客人猫做了什么（第 3 版起，只发给第 3 版以上的客人）：event 是 VisitEvent 的原始值，
    /// seconds 是拴多久（只有拴起来时有）。不认识的 event 直接忽略
    case happened(event: String, seconds: Double? = nil)
    /// 两只猫打了一架（第 4 版起，主人家只发给第 4 版以上的客人）：客人猫赢没赢、输了落下哪些伤（FightInjury 原始值）
    case fought(won: Bool, injuries: [String]? = nil)
    case bye(reply: String? = nil)
    /// 机械飞爪来抓猫（只发给登记里写着 claw=1 的同事）：from 是抓的一方这次启动的编号
    case grab(profile: CatProfile, from: String? = nil)
    /// 被抓的猫已经拎出屏幕：带上它的名片和协议版本，之后按客人走
    case grabbed(profile: CatProfile, version: Int? = nil)
    /// 下战书（第 8 版起，只发给认得约架的同事）：发起方的名片（带战斗力）、这次启动的编号；
    /// ring：发起方认得围观（登记里写着 ring=1 的版本才带 true），对方可以开 30 秒准备时间让同事押注
    case challenge(profile: CatProfile, from: String? = nil, ring: Bool? = nil)
    /// 被挑战方点了应战：它的名片（带战斗力）、这一场的种子、谁赢、输的那只落下哪些伤（FightInjury 原始值）。
    /// 结果由被挑战方掷，两边照同一个种子演同一场；不应战回 busy。
    /// prep：亮相后定格倒数几秒（发起方没带 ring 时不写，旧版本照旧马上开打）
    case duel(profile: CatProfile, seed: Int, challengerWins: Bool, injuries: [String]? = nil, prep: Double? = nil,
              skills: ArenaSkillPlan? = nil)
    /// 八角笼开打了，请局域网里的同事围观（被挑战方应战后发给登记里写着 ring=1 的同事，不发给两个当事人）：
    /// 两边的名片、发起方的胜率、准备时间。结果先不说：准备时间倒数完才在同一条连接上发 ringResult，发完就关
    case ringside(challenger: CatProfile, challenged: CatProfile, chance: Double, prep: Double,
                  resources: [ArenaSkillPlan.Resource]? = nil)
    /// 押注截止，揭晓这一场：种子、谁赢（围观的照它演后半场、结算押注）。没等到这条连接就断了 = 这场没打成，押的退回去
    case ringResult(seed: Int, challengerWins: Bool, skills: ArenaSkillPlan? = nil)

    /// 小聚仅允许这三种消息发起新的公网连接。围观消息仍只在局域网内发送。
    var opensLink: Bool {
        switch self {
        case .knock, .challenge, .grab: return true
        default: return false
        }
    }

    /// 一行消息最长多少字节：要装得下带图的敲门消息（VisitLetterImage.maxEncodedLength 加上名片）
    static let maxLineLength = 512 * 1024

    /// 一条消息一行 JSON（以换行分隔，TCP 上按行拆）
    func encodedLine() -> Data? {
        guard var data = try? JSONEncoder().encode(self) else { return nil }
        data.append(0x0A)
        return data
    }

    /// 从收到的字节流里拆出完整的几行消息，剩下没收完的留在 buffer 里；解不开的行直接丢掉
    static func drain(_ buffer: inout Data) -> [VisitMessage] {
        var messages: [VisitMessage] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let message = try? JSONDecoder().decode(VisitMessage.self, from: Data(line)) {
                messages.append(message)
            }
        }
        // 一直没有换行、又特别长：不是我们的消息，清掉免得越攒越多（带图的敲门消息最长几百 KB）
        if buffer.count > maxLineLength { buffer.removeAll() }
        return messages
    }
}

/// 串门的门：开门迎客；关门谢绝来访（自家猫照常出门）；不合群（不接客，自家猫也不出门）
enum VisitDoorMode: String, CaseIterable {
    case open
    case closed
    case antisocial

    /// 关着门：同事的猫不会自己进来（关门要先敲门，不合群敲了也不开）
    var isShut: Bool { self != .open }
    /// 自家猫也不出门
    var staysHome: Bool { self == .antisocial }

    var icon: String {
        switch self {
        case .open: return "🏠"
        case .closed: return "🚪"
        case .antisocial: return "🙈"
        }
    }

    var menuTitle: String {
        switch self {
        case .open: return "🏠 开门（欢迎串门）"
        case .closed: return "🚪 关门（来客要先敲门）"
        case .antisocial: return "🙈 不合群（不接客，也不出门）"
        }
    }

    var shortTitle: String {
        switch self {
        case .open: return "开门"
        case .closed: return "关门"
        case .antisocial: return "不合群"
        }
    }

    /// 设置里选择器下面的说明
    var detail: String {
        switch self {
        case .open: return "同事的猫可以来串门，自家猫闲着也会自己出门"
        case .closed: return "同事的猫不会自己进门：来了先敲门，你点「开门」才进来；自家猫仍可出门串门"
        case .antisocial: return "不接待同事的猫（敲门也不开），自家猫也哪儿都不去；对方列表里会显示「不合群」"
        }
    }

    /// 切过来时冒的气泡
    var notice: String {
        switch self {
        case .open: return "🏠 开门迎客啦，欢迎同事的猫来串门"
        case .closed: return "🚪 已开启关门模式，同事的猫来了要先敲门"
        case .antisocial: return "🙈 不合群模式：不接待客人，小猫也不出门了"
        }
    }

    /// 同事家是这个状态时，列表里怎么说
    var peerStatus: String {
        switch self {
        case .open: return "开着门"
        case .closed: return "关门了"
        case .antisocial: return "不合群"
        }
    }
}

/// 主人家为什么不方便
enum VisitBusyReason: String {
    /// 在开会（可能在共享屏幕）
    case meeting
    /// 屏幕上客人太多了
    case full
    /// 主人把小猫藏起来了
    case hidden
    /// 主人关了串门
    case off
    /// 主人开启了关门模式（旧版本客人等不了敲门、或主人不合群）
    case closed
    /// 敲了门，主人没给开（第 5 版起）
    case declined
    /// 敲了门，一直没人应（第 5 版起）
    case noAnswer
    /// 门口已经有别的猫在敲门了（第 5 版起）
    case queued
    /// 自家猫不在家（出门串门、正被别的飞爪抓着），飞爪抓了个空
    case away
    /// 太累了（体力见底），接不了战书
    case tired

    /// 客人这边冒的气泡
    func notice(host: String) -> String {
        switch self {
        case .meeting: return "「\(host)」那边正在开会，下次再去"
        case .full: return "「\(host)」家客人太多了，下次再去"
        case .hidden: return "「\(host)」的猫藏起来了，下次再去"
        case .off: return "「\(host)」关了串门"
        case .closed: return "🚪 「\(host)」关门了，下次再去"
        case .declined: return "🚪 「\(host)」没给开门，下次再去"
        case .noAnswer: return "🔔 「\(host)」家没人应门，下次再去"
        case .queued: return "🔔 「\(host)」家门口已经有猫在敲门了，下次再去"
        case .away: return "「\(host)」的猫不在家，下次再去"
        case .tired: return "😮‍💨 「\(host)」的猫累趴了，歇够了再来"
        }
    }

    static func notice(_ raw: String?, host: String) -> String {
        raw.flatMap(Self.init(rawValue:))?.notice(host: host) ?? "「\(host)」那边现在不方便，下次再去"
    }
}

// MARK: - Bonjour

enum VisitService {
    /// 串门协议的版本（敲门时带上，Bonjour 登记里也写着）：
    /// 1 = 串门；2 = 送信（knock 带 letter、主人家回 read）；3 = 互动（主人家发 happened）；
    /// 4 = 打架（主人家发 fought，名片里带着还没好的伤）；5 = 敲门（关着门时主人家先回 answering，主人点开门才 welcome）；
    /// 6 = 留给局域网小游戏（另一个分支）；7 = 带话附图（knock 带 image）；
    /// 8 = 战斗力（名片带 power）和约架（challenge / duel）
    static let protocolVersion = 8
    /// 收得了信的最低版本
    static let lettersSince = 2
    /// 收得了 happened（知道自家猫被揍、被拴）的最低版本：更旧的客人不发，也不能拴（它那边到点会把猫叫回去）
    static let eventsSince = 3
    /// 收得了 fought（知道自家猫在别人家打了架）的最低版本
    static let fightsSince = 4
    /// 等得了敲门（收到 answering 后多等一会儿）的最低版本：更旧的客人敲关着的门，直接说关门了
    static let knockSince = 5
    /// 收得了带话附图的最低版本：更旧的主人家单行消息上限只有 64 KB，图发过去整条敲门都会丢
    static let letterImagesSince = 7
    /// 接得了战书（challenge）的最低版本
    static let arenaSince = 8
    static let versionKey = "v"
    /// 局域网里互相发现用的 Bonjour 服务类型（Info.plist 的 NSBonjourServices 里也要写）
    static let type = "_coolcat._tcp"
    /// TXT 记录里的键：这只猫顶在头上的名字、这次启动的编号（认出自己，不去串自己的门）
    static let nameKey = "name"
    static let idKey = "id"
    static let closedKey = "closed"
    /// 不合群（同时也写着 closed=1：旧版本只认得关门）
    static let antisocialKey = "antisocial"
    /// 这份登记是什么时候写的（毫秒）：同一只猫报了好几份（多网卡、旧的还没过期）时认最新的；旧版本不写，当 0
    static let revisionKey = "rev"
    /// 认得机械飞爪（收得了 grab）：和协议版本号分开写，免得和别的分支占用的版本号撞上
    static let clawKey = "claw"
    /// 认得约架（收得了 challenge）
    static let arenaKey = "arena"
    /// 认得围观八角笼（收得了 ringside、约架时开得了准备时间）
    static let ringKey = "ring"
    /// 约架的准备时间（押注时间）
    static let ringPrep = 30.0
    /// 现在的战斗力（同事菜单里算胜率用）
    static let powerKey = "pw"
    /// 门的模式变了以后过这么久各再登记一遍：组播会丢包，同事错过了第一次通告就会一直认缓存里的旧门
    static let reannounceDelays: [TimeInterval] = [3, 15]
}

// MARK: - Playdate

/// 客人来了，自家猫什么时候去陪它玩、玩多久、什么时候回座位「接着工作」。纯逻辑，时间由调用方传入：
/// - 客人一进门：放下手头的事去玩（18～26 秒）
/// - 玩着的时候你在打字：至少玩 8 秒，然后回座位
/// - 回座位后过 20～40 秒，客人还在就又惦记着去玩（15～22 秒），如此往复，直到客人走
/// - 不方便玩（开会、agent 等你、番茄钟、踢文件、自家猫出门了）：马上不玩，方便了也要等下一轮
struct PlaydateClock {
    enum Phase: Equatable {
        /// 没有客人
        case idle
        case playing(since: TimeInterval, until: TimeInterval)
        /// 回座位接着工作，到这个时刻又想去玩
        case working(nextPlay: TimeInterval)
    }

    private(set) var phase: Phase = .idle
    /// 至少玩这么久，你在打字也不马上回去
    static let minPlay: TimeInterval = 8
    static let firstPlay: ClosedRange<TimeInterval> = 18...26
    static let laterPlay: ClosedRange<TimeInterval> = 15...22
    static let workBetween: ClosedRange<TimeInterval> = 20...40
    private let random: () -> Double

    init(random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.random = random
    }

    var isPlaying: Bool {
        if case .playing = phase { return true }
        return false
    }

    private func pick(_ range: ClosedRange<TimeInterval>) -> TimeInterval {
        range.lowerBound + random() * (range.upperBound - range.lowerBound)
    }

    /// 每帧喂一次：现在要不要去陪客人玩
    /// - Parameters:
    ///   - hasGuest: 屏幕上有客人猫（不算正要走的）
    ///   - canPlay: 现在方便玩
    ///   - userBusy: 你正在打字
    mutating func update(now: TimeInterval, hasGuest: Bool, canPlay: Bool, userBusy: Bool) -> Bool {
        guard hasGuest else {
            phase = .idle
            return false
        }
        switch phase {
        case .idle:
            // 客人刚进门：方便就马上去玩，不方便就等方便了再去
            if canPlay {
                phase = .playing(since: now, until: now + pick(Self.firstPlay))
            } else {
                phase = .working(nextPlay: now)
            }
        case .playing(let since, let until):
            let played = now - since
            if !canPlay || now >= until || (userBusy && played >= Self.minPlay) {
                phase = .working(nextPlay: now + pick(Self.workBetween))
            }
        case .working(let next):
            if canPlay && now >= next {
                phase = .playing(since: now, until: now + pick(Self.laterPlay))
            }
        }
        return isPlaying
    }
}

// MARK: - Greeting

/// 主人家的猫：在哪（在座位上、或者不在客人这块屏幕上时 cat 是 nil），是不是正在陪客人玩（客人们也把它当玩伴）
struct VisitHostCat {
    var cat: (pos: CGPoint, surfaceID: Int)?
    var playmate: RoamPlaymate?
    /// 你多久没打字了：泡泡展开一会儿后你一打字就算看到了
    var keyIdle: Double = 1000
}

enum VisitGreeting {
    /// 打招呼与协作站位的默认中心间距与最小不重叠间距（画布单位，乘 scale）
    static let slotSpacing: CGFloat = 125
    static let minSlotGap: CGFloat = 115

    /// 在指定表面上找一个不与 taken 重叠的安全位置；放不下返回 nil
    fileprivate static func pickOnSurface(_ surface: RoamSurface, margin: CGFloat, candidates: [CGFloat],
                                          taken: [CGFloat], minGap: CGFloat) -> CGFloat? {
        let minX = surface.minX + margin
        let maxX = surface.maxX - margin
        guard maxX >= minX else { return nil }
        for raw in candidates {
            let x = min(max(raw, minX), maxX)
            if taken.allSatisfy({ abs(x - $0) >= minGap }) {
                return x
            }
        }
        return nil
    }

    /// 进门先去哪儿打招呼：自家猫在座位上就去座位窗口旁边的地上；在外面就去它旁边，站在客人进来的那一侧。
    /// 若进门侧靠近屏幕或窗口边缘放不下，自动翻到另一侧或排到地面，避免多猫被 clamp 压在同一点。
    static func spot(host: RoamWorld, hostCat: (pos: CGPoint, surfaceID: Int)?, from edge: RoamEdge,
                     queue: Int, avoiding existing: [RoamSignTarget] = []) -> RoamSignTarget {
        let unit = host.scale
        let side: CGFloat = edge == .left ? -1 : 1
        let spacing = Self.slotSpacing * unit
        let minGap = Self.minSlotGap * unit
        let floor = host.floor

        guard let hostCat, let surface = host.surface(id: hostCat.surfaceID) else {
            let blockLeft = min(host.homeRect.minX, host.seat.x - 40 * unit)
            let blockRight = max(host.homeRect.maxX, host.seat.x + 40 * unit)
            let taken = existing.filter { $0.surfaceID == floor.id }.map(\.x)
            let leftAnchor = blockLeft - 95 * unit
            let rightAnchor = blockRight + 95 * unit
            let startRank = existing.isEmpty ? max(0, queue) : 0
            let maxRank = max(queue, taken.count) + 4
            var candidates: [CGFloat] = []
            // 优先进门那一侧往外排，放不下再翻到主猫另一侧往外排
            for dir in [side, -side] {
                let start = dir > 0 ? rightAnchor : leftAnchor
                for rank in startRank...maxRank {
                    let x = start + dir * CGFloat(rank) * spacing
                    if x >= floor.minX + 60 * unit && x <= floor.maxX - 60 * unit {
                        candidates.append(x)
                    }
                }
            }
            if let x = pickOnSurface(floor, margin: 60 * unit, candidates: candidates, taken: taken, minGap: minGap) {
                return RoamSignTarget(surfaceID: floor.id, x: x)
            }
            // 极端窄屏兜底：挑离主猫和已有客猫最远的地面点
            let fallback = side > 0 ? leftAnchor : rightAnchor
            return RoamSignTarget(surfaceID: floor.id,
                                  x: min(max(fallback, floor.minX + 60 * unit), floor.maxX - 60 * unit))
        }

        let surfaceTaken = [hostCat.pos.x] + existing.filter { $0.surfaceID == surface.id }.map(\.x)
        let startRank = existing.isEmpty ? max(0, queue) + 1 : 1
        let maxRank = max(queue, surfaceTaken.count) + 3
        var surfaceCandidates: [CGFloat] = []
        for dir in [side, -side] {
            for rank in startRank...maxRank {
                let x = hostCat.pos.x + dir * CGFloat(rank) * spacing
                if x >= surface.minX + 30 * unit && x <= surface.maxX - 30 * unit {
                    surfaceCandidates.append(x)
                }
            }
        }
        if let x = pickOnSurface(surface, margin: 30 * unit, candidates: surfaceCandidates,
                                 taken: surfaceTaken, minGap: minGap) {
            return RoamSignTarget(surfaceID: surface.id, x: x)
        }

        // 窗口顶放不下：确定性溢出到主猫正下方的地面两侧
        var floorTaken = existing.filter { $0.surfaceID == floor.id }.map(\.x)
        if surface.id == floor.id { floorTaken.append(hostCat.pos.x) }
        var floorCandidates: [CGFloat] = surface.id == floor.id ? [] : [hostCat.pos.x]
        for rank in 1...(maxRank + 2) {
            for dir in [side, -side] {
                floorCandidates.append(hostCat.pos.x + dir * CGFloat(rank) * spacing)
            }
        }
        if let x = pickOnSurface(floor, margin: 60 * unit, candidates: floorCandidates,
                                 taken: floorTaken, minGap: minGap) {
            return RoamSignTarget(surfaceID: floor.id, x: x)
        }
        return RoamSignTarget(surfaceID: floor.id,
                              x: min(max(hostCat.pos.x, floor.minX + 60 * unit), floor.maxX - 60 * unit))
    }
}

/// 举牌提醒 / 陪番茄钟时的协作并排站位：按活跃客猫的确定性槽位分配，窄窗口放不下时确定性溢出到地面
enum VisitCoopSpot {
    static func spot(beside target: RoamSignTarget, in world: RoamWorld,
                     slot: Int, spacing: CGFloat = VisitGreeting.slotSpacing,
                     avoiding blocked: [RoamSignTarget] = []) -> RoamSignTarget {
        let unit = world.scale
        let stepGap = spacing * unit
        let minGap = min(stepGap - 10 * unit, VisitGreeting.minSlotGap * unit)
        let surface = world.surface(id: target.surfaceID) ?? world.floor
        let floor = world.floor
        let isFloorTarget = surface.id == floor.id

        var surfaceTaken: [CGFloat] = [target.x] + blocked.filter { $0.surfaceID == surface.id }.map(\.x)
        var floorTaken: [CGFloat] = (isFloorTarget ? [target.x] : [])
            + blocked.filter { $0.surfaceID == floor.id }.map(\.x)

        for s in 0...max(0, slot) {
            let preferredDir: CGFloat = s % 2 == 0 ? 1 : -1
            let maxRing = s + 2
            var surfaceCandidates: [CGFloat] = []
            for ring in 1...maxRing {
                let offset = CGFloat(ring) * stepGap
                for dir in [preferredDir, -preferredDir] {
                    let x = target.x + dir * offset
                    if x >= surface.minX + 30 * unit && x <= surface.maxX - 30 * unit {
                        surfaceCandidates.append(x)
                    }
                }
            }
            if let x = VisitGreeting.pickOnSurface(surface, margin: 30 * unit, candidates: surfaceCandidates,
                                                   taken: surfaceTaken, minGap: minGap) {
                surfaceTaken.append(x)
                if isFloorTarget { floorTaken.append(x) }
                if s == slot {
                    return RoamSignTarget(surfaceID: surface.id, x: x)
                }
                continue
            }

            // 当前窗口顶放不下该槽位：确定性排到目标正下方的地面，不 clamp 回主猫位置
            var floorCandidates: [CGFloat] = isFloorTarget ? [] : [target.x]
            for ring in 1...(maxRing + 2) {
                let offset = CGFloat(ring) * stepGap
                for dir in [preferredDir, -preferredDir] {
                    floorCandidates.append(target.x + dir * offset)
                }
            }
            let x = VisitGreeting.pickOnSurface(floor, margin: 30 * unit, candidates: floorCandidates,
                                                taken: floorTaken, minGap: minGap)
                ?? min(max(target.x + preferredDir * stepGap, floor.minX + 30 * unit), floor.maxX - 30 * unit)
            floorTaken.append(x)
            if s == slot {
                return RoamSignTarget(surfaceID: floor.id, x: x)
            }
        }
        return target
    }
}

// MARK: - Letters

/// 收到带话时的展示样式（发送方可选，接收方也可设置普通带话默认样式）
enum VisitNoteStyle: String, CaseIterable, Codable, Equatable {
    /// 客人猫头顶自动翻盖拆开的信封气泡
    case envelope
    /// 铺满屏幕的暖色大信纸卡片
    case fullScreen
    /// 加急连弹：陆续弹出大片加急气泡占满屏幕一大截
    case urgent

    var title: String {
        switch self {
        case .envelope: return "💌 信封气泡"
        case .fullScreen: return "📜 全屏大信纸"
        case .urgent: return "🚨 加急连弹"
        }
    }

    var shortTitle: String {
        switch self {
        case .envelope: return "信封气泡"
        case .fullScreen: return "全屏信纸"
        case .urgent: return "加急连弹"
        }
    }
}

/// 串门时带的一句话 / 主人家的回话，在猫头顶拆开信封气泡或全屏 / 加急展示
enum VisitLetter {
    /// 单条带话最长字符数（保证小气泡一眼能看完）
    static let maxLength = 40
    /// 默认快速带话 / 回话短语
    static let defaultPresets: [String] = [
        "来摸鱼啦～",
        "喝口水歇会儿 💧",
        "午饭吃啥？",
        "快起来活动一下！",
        "加油加油 ✨"
    ]

    /// 去掉换行、制表符这些控制字符和首尾空白，太长的截断（自己写的、局域网里别人发来的都这么清理）
    static func clean(_ raw: String) -> String {
        let oneLine = String(raw.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        })
        return String(oneLine.trimmingCharacters(in: .whitespaces).prefix(maxLength))
    }

    /// 只发了一张图、没写字时替它写的那句（收到的人看到的带话）
    static let imageOnlyText = "🖼 给你带了一张图"

    /// 清理后非空才返回，空白返回 nil
    static func cleanNonEmpty(_ raw: String) -> String? {
        let text = clean(raw)
        return text.isEmpty ? nil : text
    }
}

// MARK: - Mailbox

/// 最近收到的带话与回话记录（防错过），只在内存里，CoolCat 退出就清空
struct VisitMailbox {
    struct Letter: Equatable {
        let from: String
        let text: String
        let date: Date
        /// 附的图（已校验过的 JPEG / PNG 字节）
        var imageData: Data?
    }

    /// 最近的在前面
    private(set) var letters: [Letter] = []
    static let capacity = 10
    private var unreadIndices = Set<Int>()
    var unread: Int { unreadIndices.count }
    mutating func markRead() { unreadIndices.removeAll() }
    mutating func markRead(_ letter: Letter) {
        if let index = letters.firstIndex(of:letter) { unreadIndices.remove(index) }
    }
    func isUnread(_ letter: Letter) -> Bool {
        guard let index = letters.firstIndex(of:letter) else { return false }
        return unreadIndices.contains(index)
    }

    mutating func receive(from sender: String, text: String, at date: Date, imageData: Data? = nil) {
        letters.insert(Letter(from: sender, text: VisitLetter.clean(text), date: date, imageData: imageData), at: 0)
        unreadIndices = Set(unreadIndices.map { $0 + 1 }.filter { $0 < Self.capacity })
        unreadIndices.insert(0)
        if letters.count > Self.capacity { letters.removeLast(letters.count - Self.capacity) }
    }
}
