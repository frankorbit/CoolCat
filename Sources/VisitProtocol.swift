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
    /// 自定义猫的完整外观规格（本地自定义猫串门时携带，对方没有对应 JSON 也能画出来）
    var petSpec: PetSpec? = nil

    /// 名字最长几个字：顶在头上的小牌子放得下
    static let maxNameLength = 12

    /// 顶在头上的名字：取了就用名字，没取就用品种名。都是局域网里别人发来的，一样清理、截断
    var displayName: String {
        let trimmed = Self.cleanName(name)
        guard trimmed.isEmpty else { return trimmed }
        let kind = Self.cleanName(breed)
        return kind.isEmpty ? "同事的猫" : kind
    }

    init(name: String, breed: String, coat: String, eye: String, petID: String?, accessory: String, petSpec: PetSpec? = nil) {
        self.name = name
        self.breed = breed
        self.coat = coat
        self.eye = eye
        self.petID = petID
        self.accessory = accessory
        self.petSpec = petSpec
    }

    private enum CodingKeys: String, CodingKey {
        case name, breed, coat, eye, petID, accessory, petSpec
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
        accessory = try values.decodeIfPresent(String.self, forKey: .accessory) ?? ""
        petSpec = try values.decodeIfPresent(PetSpec.self, forKey: .petSpec)
    }

    /// 去掉换行、制表符这些控制字符和首尾空白，太长的截断
    static func cleanName(_ raw: String) -> String {
        let oneLine = String(raw.unicodeScalars.map { scalar in
            CharacterSet.controlCharacters.contains(scalar) ? " " : Character(scalar)
        })
        return String(oneLine.trimmingCharacters(in: .whitespaces).prefix(maxNameLength))
    }
}

// MARK: - Messages

/// 串门时两边来回发的消息。客人（guest）是出门的那只猫的主人，主人家（host）是被串门的那台电脑：
///
///     客人 → knock（我想来串门，这是我的名片、我说的是第几版协议；送信时还带着一封信）
///     主人家 → welcome（来吧）/ busy（不方便：开会、客人太多、猫藏起来了……reason 里写着）
///     客人的猫走出自家屏幕 → enter（我出门了）→ 主人家屏幕边跳进来一只猫
///     客人家有急事 → recall（快回来）→ 主人家的客人猫跑出屏幕
///     送信：主人看到信了 → read（主人家发给客人：信看到了）
///     主人家揍 / 揪尾巴 / 喂鱼 / 拴住 / 解开了客人猫 → happened（告诉客人：你家猫在这边遇到了什么）
///     客人猫离开主人家屏幕 → bye（它走了）→ 客人家的猫从屏幕边走回来
///
/// 兼容规则：只加不删。新加的关联值一律可选（旧版本发来的消息里没有它，解出来是 nil；旧版本收到多出来的字段直接忽略），
/// 新加的消息类型旧版本解不开会丢掉，所以新流程要在对方的版本号够了时才用
enum VisitMessage: Codable, Equatable {
    /// letter：送信时带的那句话（第 2 版起）；第 1 版的主人家收到会当普通串门，所以只给第 2 版以上的同事送信
    case knock(profile: CatProfile, version: Int? = nil, letter: String? = nil)
    case welcome
    /// reason：VisitBusyReason 的原始值；不认识的原因当作「不方便」
    case busy(reason: String? = nil)
    case enter
    case recall
    /// 主人看到信了（第 2 版起，只发给送信的客人）
    case read
    /// 主人家对客人猫做了什么（第 3 版起，只发给第 3 版以上的客人）：event 是 VisitEvent 的原始值，
    /// seconds 是拴多久（只有拴起来时有）。不认识的 event 直接忽略
    case happened(event: String, seconds: Double? = nil)
    case bye(reply: String? = nil)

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
        // 一直没有换行、又特别长：不是我们的消息，清掉免得越攒越多
        if buffer.count > 64 * 1024 { buffer.removeAll() }
        return messages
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

    /// 客人这边冒的气泡
    func notice(host: String) -> String {
        switch self {
        case .meeting: return "「\(host)」那边正在开会，下次再去"
        case .full: return "「\(host)」家客人太多了，下次再去"
        case .hidden: return "「\(host)」的猫藏起来了，下次再去"
        case .off: return "「\(host)」关了串门"
        }
    }

    static func notice(_ raw: String?, host: String) -> String {
        raw.flatMap(Self.init(rawValue:))?.notice(host: host) ?? "「\(host)」那边现在不方便，下次再去"
    }
}

// MARK: - Bonjour

enum VisitService {
    /// 串门协议的版本（敲门时带上，Bonjour 登记里也写着）：
    /// 1 = 串门；2 = 送信（knock 带 letter、主人家回 read）；3 = 互动（主人家发 happened）
    static let protocolVersion = 3
    /// 收得了信的最低版本
    static let lettersSince = 2
    /// 收得了 happened（知道自家猫被揍、被拴）的最低版本：更旧的客人不发，也不能拴（它那边到点会把猫叫回去）
    static let eventsSince = 3
    static let versionKey = "v"
    /// 局域网里互相发现用的 Bonjour 服务类型（Info.plist 的 NSBonjourServices 里也要写）
    static let type = "_coolcat._tcp"
    /// TXT 记录里的键：这只猫顶在头上的名字、这次启动的编号（认出自己，不去串自己的门）
    static let nameKey = "name"
    static let idKey = "id"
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
    /// 送信的猫去哪儿举牌：你最前面那扇窗口顶上（或它正下方的屏幕底边）
    var letterSpot: RoamSignTarget?
    /// 你多久没打字了：举着信的时候你一打字就算看到了
    var keyIdle: Double = 1000
}

enum VisitGreeting {
    /// 进门先去哪儿打招呼：自家猫在座位上就去座位窗口旁边的地上；在外面就去它旁边，站在客人进来的那一侧。
    /// 同一边进来的第二只、第三只往外再让一个身位
    static func spot(host: RoamWorld, hostCat: (pos: CGPoint, surfaceID: Int)?, from edge: RoamEdge,
                     queue: Int) -> RoamSignTarget {
        let unit = host.scale
        let side: CGFloat = edge == .left ? -1 : 1
        let extra = CGFloat(queue) * 85 * unit
        guard let hostCat, let surface = host.surface(id: hostCat.surfaceID) else {
            let floor = host.floor
            // 离座位窗口留出大半个猫身，不压在键盘上
            let gap = 110 * unit + extra
            let spot = side > 0 ? host.homeRect.maxX + gap : host.homeRect.minX - gap
            return RoamSignTarget(surfaceID: floor.id,
                                  x: min(max(spot, floor.minX + 60 * unit), floor.maxX - 60 * unit))
        }
        let spot = hostCat.pos.x + side * (90 * unit + extra)
        return RoamSignTarget(surfaceID: surface.id,
                              x: min(max(spot, surface.minX + 30 * unit), surface.maxX - 30 * unit))
    }
}

// MARK: - Letters

/// 小猫送的信：一句话，举在牌子上给同事看
enum VisitLetter {
    /// 最多几个字：牌子上两行，每行 12 个字
    static let maxLength = 24
    static let lineLength = 12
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

    /// 清理后非空才返回，空白返回 nil
    static func cleanNonEmpty(_ raw: String) -> String? {
        let text = clean(raw)
        return text.isEmpty ? nil : text
    }

    /// 举牌：第一行谁的信，后面两行是信（按字数折行）
    static func signLines(from sender: String, text: String) -> [String] {
        let body = clean(text)
        // 名字最长 12 个字，加上「✉️ 「」的信」第一行会比牌子宽：超过 8 个字截成 7 个字 + …
        let who = sender.count > 8 ? sender.prefix(7) + "…" : Substring(sender)
        var lines = ["✉️ 「\(who)」的信"]
        var rest = Substring(body)
        while !rest.isEmpty && lines.count < 3 {
            lines.append(String(rest.prefix(lineLength)))
            rest = rest.dropFirst(lineLength)
        }
        return lines
    }
}

// MARK: - Mailbox

/// 收到的信：送信的猫举着牌你看到了，或者你不在、没看到（放进信箱，等你回来提醒你）。
/// 只在内存里，CoolCat 退出就清空
struct VisitMailbox {
    struct Letter: Equatable {
        let from: String
        let text: String
        let date: Date
        var read: Bool
    }

    /// 最近的在前面
    private(set) var letters: [Letter] = []
    static let capacity = 10

    var unread: [Letter] { letters.filter { !$0.read } }

    mutating func receive(from sender: String, text: String, at date: Date, read: Bool) {
        letters.insert(Letter(from: sender, text: VisitLetter.clean(text), date: date, read: read), at: 0)
        if letters.count > Self.capacity { letters.removeLast(letters.count - Self.capacity) }
    }

    /// 你回来了：没看到的信冒个气泡（只提醒一次），之后都算看过
    mutating func takeUnreadNotice() -> String? {
        let pending = unread
        guard let latest = pending.first else { return nil }
        for index in letters.indices { letters[index].read = true }
        if pending.count == 1 {
            return "✉️ 你不在的时候「\(latest.from)」送来一封信：\(latest.text)"
        }
        return "✉️ 你不在的时候收到 \(pending.count) 封信，在菜单「🏠 串门 → 收到的信」里看"
    }
}
