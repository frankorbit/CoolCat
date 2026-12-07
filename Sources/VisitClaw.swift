import CoreGraphics
import Foundation

// MARK: - Claw Rig

/// 机械飞爪的一趟动作：爪尖这一帧在哪、爪子张开多少、手里有没有猫。纯逻辑，时间由调用方传入。
/// 爪尖 = 拎猫时揪住后颈的那一点；飞爪从屏幕顶外面进出（offscreen 是飞出屏幕顶要再往上飞多远，装得下整只吊着的猫）
struct ClawRig: Equatable {
    enum Mission: Equatable {
        /// 被抓的一方：从屏幕顶飞到猫头上 → 合爪揪住后颈 → 拎着猫飞出屏幕顶
        case snatch
        /// 抓的一方出发：从屏幕顶飞到自家猫头顶上方 → 张合两下 → 嗖地飞出屏幕顶去抓
        case launch
        /// 抓的一方送货：拎着抓来的猫从屏幕顶飞到落点 → 松爪 → 飞回屏幕顶外
        case deliver
        /// 扑空：空爪从屏幕顶降下来一截，摇摇头，飞回去
        case miss
    }

    struct Frame: Equatable {
        var tip: CGPoint
        /// 0 = 合拢，1 = 完全张开
        var open: CGFloat
        /// 爪子里拎着猫
        var holding: Bool
        /// 左右晃（扑空时摇头、拎着猫时荡一荡），弧度
        var sway: CGFloat
        /// 这一趟演完了
        var done: Bool
    }

    let mission: Mission
    let start: CFTimeInterval
    /// 屏幕顶（飞爪从这儿进出）
    let top: CGFloat
    /// 爪尖要到的地方
    let target: CGPoint
    /// 飞出屏幕顶以后爪尖还要再往上多少才算整只（连吊着的猫）看不见
    let offscreen: CGFloat

    /// 屏幕顶外面、正对着目标的那个点
    var outside: CGPoint { CGPoint(x: target.x, y: top + offscreen) }

    var duration: CFTimeInterval {
        switch mission {
        case .snatch: return Self.descend + Self.grip + Self.lift
        case .launch: return 0.6 + 0.55 + 0.4
        case .deliver: return Self.deliverDescend + Self.release + 0.7
        case .miss: return 0.7 + 0.9 + 0.5
        }
    }

    static let descend: CFTimeInterval = 0.9
    static let grip: CFTimeInterval = 0.35
    static let lift: CFTimeInterval = 1.0
    static let deliverDescend: CFTimeInterval = 1.1
    static let release: CFTimeInterval = 0.35

    func isDone(at now: CFTimeInterval) -> Bool { now - start >= duration }

    func frame(at now: CFTimeInterval) -> Frame {
        let t = max(0, now - start)
        switch mission {
        case .snatch: return snatchFrame(t)
        case .launch: return launchFrame(t)
        case .deliver: return deliverFrame(t)
        case .miss: return missFrame(t)
        }
    }

    private func snatchFrame(_ t: CFTimeInterval) -> Frame {
        if t < Self.descend {
            let p = Self.ease(t / Self.descend)
            return Frame(tip: mix(outside, target, p), open: 1, holding: false, sway: 0, done: false)
        }
        if t < Self.descend + Self.grip {
            let p = CGFloat((t - Self.descend) / Self.grip)
            return Frame(tip: target, open: 1 - p, holding: p > 0.5, sway: 0, done: false)
        }
        let p = Self.ease(min(1, (t - Self.descend - Self.grip) / Self.lift))
        let swing = sin(CGFloat(t) * 9) * 0.12 * (1 - p)
        return Frame(tip: mix(target, outside, p), open: 0, holding: true, sway: swing, done: t >= duration)
    }

    private func launchFrame(_ t: CFTimeInterval) -> Frame {
        if t < 0.6 {
            return Frame(tip: mix(outside, target, Self.ease(t / 0.6)), open: 0.3, holding: false, sway: 0,
                         done: false)
        }
        if t < 1.15 {
            // 原地张合两下：瞄准、热身
            let p = (t - 0.6) / 0.55
            let open = 0.5 + 0.5 * sin(CGFloat(p) * .pi * 4 - .pi / 2)
            return Frame(tip: target, open: open, holding: false, sway: 0, done: false)
        }
        let p = Self.ease(min(1, (t - 1.15) / 0.4))
        return Frame(tip: mix(target, outside, p), open: 0.3, holding: false, sway: 0, done: t >= duration)
    }

    private func deliverFrame(_ t: CFTimeInterval) -> Frame {
        if t < Self.deliverDescend {
            let p = Self.ease(t / Self.deliverDescend)
            let swing = sin(CGFloat(t) * 8) * 0.14 * p
            return Frame(tip: mix(outside, target, p), open: 0, holding: true, sway: swing, done: false)
        }
        if t < Self.deliverDescend + Self.release {
            let p = CGFloat((t - Self.deliverDescend) / Self.release)
            return Frame(tip: target, open: p, holding: p < 0.3, sway: 0, done: false)
        }
        let p = Self.ease(min(1, (t - Self.deliverDescend - Self.release) / 0.7))
        return Frame(tip: mix(target, outside, p), open: 1, holding: false, sway: 0, done: t >= duration)
    }

    private func missFrame(_ t: CFTimeInterval) -> Frame {
        if t < 0.7 {
            return Frame(tip: mix(outside, target, Self.ease(t / 0.7)), open: 1, holding: false, sway: 0,
                         done: false)
        }
        if t < 1.6 {
            // 空着爪子合上、摇头：没抓着
            let p = CGFloat((t - 0.7) / 0.9)
            return Frame(tip: target, open: max(0, 1 - p * 3), holding: false, sway: sin(p * .pi * 6) * 0.3 * (1 - p),
                         done: false)
        }
        let p = Self.ease(min(1, (t - 1.6) / 0.5))
        return Frame(tip: mix(target, outside, p), open: 0, holding: false, sway: 0, done: t >= duration)
    }

    private func mix(_ a: CGPoint, _ b: CGPoint, _ p: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * p, y: a.y + (b.y - a.y) * p)
    }

    private static func ease(_ x: CFTimeInterval) -> CGFloat {
        let c = CGFloat(min(1, max(0, x)))
        return c * c * (3 - 2 * c)
    }

    /// 拎着猫时：揪住的后颈离脚底多远（侧身小猫画布单位）。脚底 = 爪尖往下这么多、往背后挪一点
    static let gripAboveFeet: CGFloat = 92
    static let gripBehind: CGFloat = 6

    /// 爪尖在 tip、猫朝 facing 时，猫脚底在哪（unit = 侧身小猫画布单位对应的屏幕点数）
    static func feet(hangingFrom tip: CGPoint, facing: CGFloat, unit: CGFloat) -> CGPoint {
        CGPoint(x: tip.x + facing * gripBehind * unit, y: tip.y - gripAboveFeet * unit)
    }

    /// 猫脚底在 feet、朝 facing 时，飞爪要揪的后颈在哪
    static func grip(forFeet feet: CGPoint, facing: CGFloat, unit: CGFloat) -> CGPoint {
        CGPoint(x: feet.x - facing * gripBehind * unit, y: feet.y + gripAboveFeet * unit)
    }

    /// 飞出屏幕顶要再往上飞多远：飞爪本身加上吊着的一整只猫
    static func offscreenMargin(unit: CGFloat) -> CGFloat { (gripAboveFeet + 80) * unit }
}

// MARK: - Claw Grab (grabber side)

/// 抓的一方正在进行的一趟飞爪（同一时间只抓一只）
struct ClawGrabPlan: Equatable {
    enum Stage: Equatable {
        /// 飞爪出发（飞出屏幕顶去抓）
        case launching
        /// 飞出去了，等对方那边拎起猫（旧版本 / 连不上的直接抓分身，不用等）
        case fishing
        /// 拎着猫飞回来
        case delivering
        /// 扑空了，空爪飞回来摇摇头
        case missing
    }

    /// 抓来的为什么是分身
    enum StandIn: Equatable {
        /// 对方版本旧，不认得飞爪
        case oldVersion
        /// 连不上对方的电脑（防火墙挡着）
        case unreachable
        /// 演示（`--claw-demo`）
        case demo
    }

    let peerID: String
    let peerName: String
    var stage: Stage
    var since: CFTimeInterval
    /// 抓到的猫（本尊的名片，或分身的样子）
    var prey: CatProfile?
    /// 抓来的是分身（nil = 本尊：对方回了 grabbed，之后这条连接接着当串门连接用）
    var standIn: StandIn?
    /// 对方的协议版本（抓到本尊时对方说的）
    var version = VisitService.protocolVersion
    /// 抓的是公网好友：消息经小聚转发，来回各要一两秒，等对方拎起猫要多等一会儿
    var relayed = false
    /// 扑空了：对方回了 busy（reason 是原始值），或者本尊半路挣脱了（escaped）
    var missed = false
    var missReason: String?
    var escaped = false
    /// 送货时挂在爪子上的那只客人猫
    var visitorID: UUID?

    init(peerID: String, peerName: String, stage: Stage = .launching, since: CFTimeInterval) {
        self.peerID = peerID
        self.peerName = peerName
        self.stage = stage
        self.since = since
    }

    /// 飞出去以后最多等多久对方拎起猫（对方那边飞爪下降、合爪、拎走要两秒多，加上网络）
    static let fishTimeout: CFTimeInterval = 9
    /// 公网好友：两头各约 1 秒同步，再加对方那边拎猫的两秒多
    static let relayFishTimeout: CFTimeInterval = 16
    /// 这一趟最多等多久对方拎起猫
    var fishPatience: CFTimeInterval { relayed ? Self.relayFishTimeout : Self.fishTimeout }
    /// 飞出去以后这么久还没连上对方的电脑：当作被防火墙挡了
    static let connectTimeout: CFTimeInterval = 3
    /// 飞爪出发的动画演完、至少在屏幕外等多久再回来（分身也装模作样地抓一会儿）
    static let minFishing: CFTimeInterval = 1.2
}

/// 抓的一方这一帧飞爪在哪块屏幕上飞
struct ClawScene {
    /// 侧身小猫画布单位对应的屏幕点数（飞爪跟着猫一起缩放）
    var unit: CGFloat
    /// 屏幕顶（飞爪从这儿进出）
    var top: CGFloat
    /// 出发时爪尖悬在哪（自家猫头顶上方）
    var launchSpot: CGPoint
    /// 送货时在哪松爪（爪尖）
    var dropSpot: CGPoint
    /// 螺旋桨转的时钟
    var time: CGFloat

    var offscreen: CGFloat { ClawRig.offscreenMargin(unit: unit) }
}

// MARK: - Lookbook

/// 记住同事的猫长什么样（来串过门、被飞爪抓来过的）：飞爪抓旧版本同事的猫时照着画分身。
/// 按名字记（对方的编号每次启动都变）；存在 UserDefaults，最多记 24 位，最久没见的先忘
struct VisitLookbook {
    private(set) var looks: [String: Entry]

    struct Entry: Codable, Equatable {
        var profile: CatProfile
        var seen: Date
    }

    static let limit = 24
    static let defaultsKey = "visitLookbook"

    init(looks: [String: Entry] = [:]) {
        self.looks = looks
    }

    mutating func remember(_ profile: CatProfile, as name: String, at date: Date) {
        var card = profile
        // 伤是那一次的，下次画分身不带
        card.injuries = nil
        looks[name] = Entry(profile: card, seen: date)
        while looks.count > Self.limit, let oldest = looks.min(by: { $0.value.seen < $1.value.seen }) {
            looks[oldest.key] = nil
        }
    }

    func look(of name: String) -> CatProfile? { looks[name]?.profile }

    static func load(from defaults: UserDefaults = .standard) -> VisitLookbook {
        guard let data = defaults.data(forKey: defaultsKey),
              let looks = try? JSONDecoder().decode([String: Entry].self, from: data) else {
            return VisitLookbook()
        }
        return VisitLookbook(looks: looks)
    }

    func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(looks) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    /// 稳定的小哈希（不用 hashValue：每次启动都变）：同一个名字每次抓来的分身都长一个样
    static func stableIndex(for name: String, count: Int) -> Int {
        guard count > 0 else { return 0 }
        var hash: UInt32 = 2_166_136_261
        for scalar in name.unicodeScalars {
            hash ^= scalar.value
            hash = hash &* 16_777_619
        }
        return Int(hash % UInt32(count))
    }
}

// MARK: - Claw Art

/// 飞爪的画法（画布单位，y 朝上；和侧身小猫同一套单位，跟着猫一起缩放）
enum ClawArt {
    struct State: Equatable {
        /// 0 = 合拢，1 = 张开
        var open: CGFloat
        /// 绕爪尖左右晃（弧度）
        var sway: CGFloat
        /// 螺旋桨转的时钟
        var time: CGFloat
    }

    static let canvas = CGSize(width: 130, height: 120)
    /// 爪尖（揪后颈的那一点）在画布上的位置
    static let tip = CGPoint(x: 65, y: 34)

    private static let steel = CGColor(srgbRed: 0.36, green: 0.39, blue: 0.44, alpha: 1)
    private static let steelDark = CGColor(srgbRed: 0.2, green: 0.22, blue: 0.26, alpha: 1)
    private static let steelLight = CGColor(srgbRed: 0.78, green: 0.81, blue: 0.86, alpha: 1)
    private static let stripe = CGColor(srgbRed: 1, green: 0.55, blue: 0.16, alpha: 1)
    private static let eye = CGColor(srgbRed: 0.35, green: 0.95, blue: 1, alpha: 1)

    static func draw(in ctx: CGContext, state: State) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: tip.x, y: tip.y)
        ctx.rotate(by: state.sway)
        drawBody(in: ctx, time: state.time)
        drawProng(in: ctx, pivot: CGPoint(x: -11, y: 20), side: -1, open: state.open, color: steelDark)
        drawProng(in: ctx, pivot: CGPoint(x: 11, y: 20), side: 1, open: state.open, color: steelDark)
    }

    private static func drawBody(in ctx: CGContext, time: CGFloat) {
        // 桅杆 + 螺旋桨
        ctx.setFillColor(steelDark)
        ctx.fill(CGRect(x: -2.5, y: 50, width: 5, height: 12))
        let spin = cos(time * 42)
        ctx.setFillColor(steelLight.copy(alpha: 0.28) ?? steelLight)
        ctx.fillEllipse(in: CGRect(x: -36, y: 60, width: 72, height: 7))
        ctx.setStrokeColor(steelDark)
        ctx.setLineWidth(3)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: -34 * spin, y: 63.5))
        ctx.addLine(to: CGPoint(x: 34 * spin, y: 63.5))
        ctx.strokePath()
        ctx.setFillColor(stripe)
        ctx.fillEllipse(in: CGRect(x: -4, y: 60, width: 8, height: 7))

        // 机身：圆角铁盒，橙色腰带，两只青色电子眼
        let body = CGPath(roundedRect: CGRect(x: -22, y: 18, width: 44, height: 33), cornerWidth: 11,
                          cornerHeight: 11, transform: nil)
        ctx.addPath(body)
        ctx.setFillColor(steel)
        ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        ctx.setFillColor(steelLight.copy(alpha: 0.35) ?? steelLight)
        ctx.fill(CGRect(x: -22, y: 40, width: 44, height: 11))
        ctx.setFillColor(stripe)
        ctx.fill(CGRect(x: -22, y: 22, width: 44, height: 5))
        ctx.restoreGState()
        ctx.addPath(body)
        ctx.setStrokeColor(steelDark)
        ctx.setLineWidth(2)
        ctx.strokePath()
        for x in [-8.5, 8.5] as [CGFloat] {
            ctx.setFillColor(steelDark)
            ctx.fillEllipse(in: CGRect(x: x - 5, y: 30, width: 10, height: 10))
            ctx.setFillColor(eye)
            ctx.fillEllipse(in: CGRect(x: x - 3.2, y: 31.8, width: 6.4, height: 6.4))
            ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
            ctx.fillEllipse(in: CGRect(x: x - 1.6, y: 35, width: 2.2, height: 2.2))
        }
    }

    /// 一根钢爪：上一节从机身往下（张开时往外撇），下一节往里勾；side 是哪一边（-1 左、1 右）
    private static func drawProng(in ctx: CGContext, pivot: CGPoint, side: CGFloat, open: CGFloat, color: CGColor) {
        let spread = side * (0.22 + 0.75 * open)
        let upper: CGFloat = 17
        let lower: CGFloat = 15
        // 角度从正下方量起，往外为正
        let a1 = -CGFloat.pi / 2 + spread
        let knee = CGPoint(x: pivot.x + cos(a1) * upper, y: pivot.y + sin(a1) * upper)
        let curl = -side * (0.95 - 0.35 * open)
        let a2 = a1 + curl
        let end = CGPoint(x: knee.x + cos(a2) * lower, y: knee.y + sin(a2) * lower)
        ctx.setStrokeColor(color)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.setLineWidth(5)
        ctx.move(to: pivot)
        ctx.addLine(to: knee)
        ctx.addLine(to: end)
        ctx.strokePath()
        ctx.setFillColor(steelDark)
        ctx.fillEllipse(in: CGRect(x: knee.x - 3.5, y: knee.y - 3.5, width: 7, height: 7))
        ctx.setFillColor(steelLight)
        ctx.fillEllipse(in: CGRect(x: knee.x - 1.5, y: knee.y - 1.5, width: 3, height: 3))
    }
}
