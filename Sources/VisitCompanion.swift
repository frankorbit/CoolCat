import AppKit
import QuartzCore

// MARK: - Coop Context

/// 每帧从主猫同步给客人猫的环境与互动状态（陪番茄、举牌、踢文件、听歌、圣诞帽、撸猫）
struct VisitCoopContext {
    var focusSpot: RoamSignTarget? = nil
    var signTarget: RoamSignTarget? = nil
    var signLines: [String] = []
    var isFocusSign = false
    var santaHat = false
    var musicBeat: CGFloat? = nil
    var musicNotes = false
    var headphones = false
    var petEnabled = true
    var canKickOnHomeScreen = false
    var fileKick: FileKickCompanion? = nil
    var surfaces: [RoamSurface] = []
    var floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 0)
    var screenBounds: CGRect? = nil
}

// MARK: - Visit Companion

/// 串门的 App 这一侧，两头都管。小猫自己决定去谁家，主人家不用点同意（「敲门 / 来吧」是两台电脑自动完成的）：
/// - 出门：敲同事的门 → 对方回来吧 → 自家猫走出屏幕边 → 告诉对方「出门了」→ 等对方说「它走了」→ 自家猫从那条边走回来
/// - 来客：有人敲门 → 回来吧（只有在开会、或者屏幕上已经挤了好几只客人时才婉拒）→ 对方出门了 →
///   屏幕边跳进来一只照着名片画的猫，头上顶着名字，先跑去跟自家猫打招呼，溜达一会儿，从屏幕边跳出去 → 告诉对方「它走了」。
///   几位同事的猫可以同时来；自家猫出门在外时也照样接待
///
/// 任何一步断了、超时了，都当作结束：自家猫回家、客人猫走掉
final class VisitCompanion {
    /// 正在家里的一只客人猫（方便菜单与回话弹窗读取）
    struct ActiveVisitorInfo: Equatable {
        let id: UUID
        let name: String
        let note: String?
        let hasReplied: Bool
    }

    let network: VisitNetwork
    /// 提示气泡
    var onNotice: ((String) -> Void)?
    /// 贴出 / 换了串门小纸条（标题 + 内容）：外面收掉正冒着的气泡，别叠在一起
    var onTripNote: ((String) -> Void)?
    /// 同事列表、网络状态变了（刷新菜单、设置）
    var onPeersChanged: (() -> Void)?
    /// 客人猫被点「回话」
    var onRequestReply: ((ActiveVisitorInfo) -> Void)?
    /// 客人猫落地：触发积雪扬尘
    var onVisitorLanded: ((CGPoint, Int?) -> Void)?
    /// 客人猫把小东西推下桌 / 掉下来：交给桌面物理接着落
    var onVisitorReleasedTrinket: ((Int, CGPoint, CGFloat) -> Void)?
    /// 客人猫离开：释放它占住的踢飞文件与积雪步态
    var onVisitorGone: ((String) -> Void)?
    /// 正在给这只客人猫写回话：暂停它的离开倒计时，免得写一半走掉
    var replyingToVisitorID: UUID?
    /// 现在不方便接待客人的原因（开会：可能在共享屏幕；小猫藏起来了：客人猫根本画不出来）；nil = 方便
    var busyReason: (() -> VisitBusyReason?)?

    /// 出门：敲门中、往屏幕边走、在同事那边
    /// （以下几项只给 VisitCompanion 和 VisitCompanionFrame 两个文件用）
    enum TripState {
        case knocking
        case going
        case away
        /// 被对方的机械飞爪揪住、正往屏幕顶外拎（拎出去了就是 away）
        case snatched
    }

    struct Trip {
        var state: TripState
        let link: VisitLink
        let hostName: String
        /// 对方这次启动的编号：记仇记恩按它记（名字可能重，比如两位同事都养了没取名的暹罗）
        let hostID: String
        var since: CFTimeInterval
        /// 带话：带着的那句话与展示样式
        var letter: String?
        var noteStyle: VisitNoteStyle? = nil
        /// 对方看到信了
        var letterRead = false
        /// 对方关着门，主人在决定开不开（敲门多等一会儿）
        var answering = false
        /// 在对方家被拴住了：拴到什么时候（这之前叫不回来）
        var leashedUntil: CFTimeInterval?
        /// 在对方家最后遇到了什么（回家时的提示用）
        var lastEvent: VisitEvent?
        /// 在对方家打了一架：赢了没有（回家时的提示用；一趟只认一次）
        var fightResult: Bool?
        /// 吃鱼多待了多久（和主人家一样封顶，超时跟着往后挪）
        var extraStay: CFTimeInterval = 0
        /// 收到过几条 happened、上一条什么时候：防止被刷屏
        var eventCount = 0
        var lastEventAt: CFTimeInterval = 0
        /// 绳子已经松开过了（到点时两边差着网络延迟，不能只看还剩没剩时间）
        var unleashed = false
        /// 这趟遇到的事（攒成小纸条）
        var log = VisitTripLog()
        /// 这趟不是自己去的：被对方的机械飞爪抓过去的
        var grabbed = false

        func isLeashed(at now: CFTimeInterval) -> Bool { leashedUntil.map { now < $0 } ?? false }
    }

    var trip: Trip? {
        // 一趟结束（回来了、断了、叫回来了）：整理成小报告
        didSet { if trip == nil, let oldValue { tripFinished(oldValue) } }
    }
    /// 这趟串门遇到的事攒成的小纸条：吃了亏贴在空座位上，回家后跟着猫
    var tripNote: VisitTripNote?
    /// 最近几趟串门遇到的事（菜单小本本里看）
    var tripHistory: [VisitTripRecord] = []
    /// 小本本：来过的客人（长什么样、遭遇了什么）、打架战绩
    var notebook = VisitNotebook()
    /// 自家猫往哪条屏幕边走出去（给漫游世界的 visitExit）；nil = 不串门 / 回来了
    var exitEdge: RoamEdge?
    var isOut: Bool { trip != nil }

    /// 正在同事家门口敲门（还没进门：自家猫其实还在家，菜单里别显示成已经出去了）
    struct KnockingStatus {
        let hostName: String
        let hasLetter: Bool
        /// 对方关着门、主人在决定开不开
        let answering: Bool
    }

    var knocking: KnockingStatus? {
        guard let trip, trip.state == .knocking else { return nil }
        return KnockingStatus(hostName: trip.hostName, hasLetter: trip.letter != nil, answering: trip.answering)
    }
    /// 自家猫正叼着信往外走（画信封）
    var isCarryingLetter: Bool { trip?.letter != nil && trip?.state != .away }
    /// 自家猫刚带着回话走回屏幕、还没拆开信封（嘴里叼信封）
    var isCarryingHomeReply: Bool { homeReply.map { $0.age < 0.05 } ?? false }

    /// 来客：已经回了来吧、还没进门（等对方的猫走出它那边的屏幕）
    struct PendingGuest {
        let link: VisitLink
        let profile: CatProfile
        let since: CFTimeInterval
        let letter: String?
        let noteStyle: VisitNoteStyle?
        /// 带话附的图（已校验过的字节）
        var imageData: Data?
        /// 对方的协议版本（敲门时说的）
        let version: Int
    }

    var pendingGuests: [ObjectIdentifier: PendingGuest] = [:]

    /// 关着门时有猫在敲门：等主人点开门 / 不开（同一时间只应一扇门）
    struct KnockRequest {
        let guest: PendingGuest
        let bubble: VisitBubbleWindow
        var age: CFTimeInterval = 0
    }

    var knockRequest: KnockRequest?
    /// 上次登记的门（nil = 串门关着）
    private var appliedDoor: VisitDoorMode?

    /// 正在家里的一只客人猫（每只一个窗口）
    struct Visitor {
        let id = UUID()
        /// 演示（不走网络）时是 nil
        let link: VisitLink?
        let profile: CatProfile
        let edge: RoamEdge
        /// 什么时候进门的（喂了小鱼干往后挪：多待一会儿）
        var arrived: CFTimeInterval
        /// 吃鱼已经多待了多久（封顶，免得喂个没完）
        var extraStay: CFTimeInterval = 0
        let window: RoamWindow
        var roam: RoamDirector
        var greetSpot: RoamSignTarget?
        var leaving = false
        /// 水平速度（屏幕点/秒）：自家猫看它跑得快就去追
        var speed: CGFloat = 0
        /// 带话来的：那句话与展示样式；送出已读回执后 readAckSent = true
        var letter: String?
        var noteStyle: VisitNoteStyle = .envelope
        /// 带话附的图：解码好的（显示用）和原始字节（存储用）
        var letterImage: NSImage?
        var letterImageData: Data?
        var readAckSent = false
        var noteOverlay: VisitNoteOverlay? = nil
        var urgentOverlay: VisitUrgentOverlay? = nil
        var overlayClosed = false
        /// 主人写的回话（非空时会一直举着直到离开带回去）
        var reply: String? = nil
        var bubble: VisitBubbleWindow? = nil
        var bubbleRevealed = false
        var onScreenAge: CFTimeInterval = 0
        var bubbleDismissed = false
        var bubbleAge: CFTimeInterval = 0
        /// 爪子上沾的雪 0...1，踩雪累加上去、抖爪子甩掉
        var pawSnow: CGFloat = 0
        var snowShakeSpawned = false
        /// 悬停撸客猫：开心剩余时间、上一帧光标与抚摸累计距离
        var petHappyTimer: CGFloat = 0
        var lastPetCursor: CGPoint? = nil
        var petStrokeAccum: CGFloat = 0
        /// 对方的协议版本：够新才告诉它被揍了、才能拴（演示猫当最新）
        var version = VisitService.protocolVersion
        /// 正在演的反应；猫在半空时点的先排着，落地再演
        var reaction: VisitorReaction?
        var queued: VisitEvent?
        /// 拴着
        var leash: VisitorLeash?
        /// 身上的伤：来的时候就带着的（名片上写着），加上在这儿打输了落下的
        var injuries: Set<FightInjury> = []
        /// 被机械飞爪抓来的（落地就开打，打完放它回去）
        var clawed = false
    }

    struct HomeReply {
        let hostName: String
        let text: String
        let bubble: VisitBubbleWindow
        var age: CFTimeInterval = 0
    }

    var visitors: [Visitor] = []
    /// 自家猫从同事那儿带回来的回话气泡（不管回家坐下还是还在漫游都继续展示一会儿）
    var homeReply: HomeReply?
    /// 最近收到的带话与回话记录
    var mailbox = VisitMailbox()
    /// 自家猫记仇记恩（在谁家挨过揍、吃过鱼）
    var memory = VisitMemory()
    /// 正在打的那一架（主人家这边：自家猫和一只客人猫）
    var fight: VisitFight?
    /// 菜单里点了「打一架」：自家猫冲哪只客人猫去、什么时候点的
    var fightRequest: (id: UUID, since: CFTimeInterval)?
    /// 这几只客人猫这次来已经掷过「打不打」了（每次来只掷一次）
    var fightRolled: Set<UUID> = []
    /// 扭打时两只猫中间那团烟尘
    var fightCloud: FightCloudWindow?
    /// 调试用（`--fight-demo win|lose`）：定下谁赢
    var forcedFightOutcome: Bool?
    /// 客人来了，自家猫什么时候去陪它玩、什么时候回座位
    var playdate = PlaydateClock()
    /// 当前这一轮陪玩锁定配对的单只客人猫（多客在场时 1 对 1 互动，其余客猫自由漫游）
    var playdatePartnerID: UUID?
    /// 连进来的连接：自己存着，断了才放手（只靠回调里的弱引用，函数一返回连接就被释放，消息全收不到）
    var incoming: [ObjectIdentifier: VisitLink] = [:]
    /// 连进来还没敲门的连接是什么时候连上的：太久不敲门就关掉
    var awaitingKnock: [ObjectIdentifier: CFTimeInterval] = [:]
    /// 机械飞爪（抓的一方）：正在进行的那一趟、去抓本尊的连接、正在演的飞爪动作、画飞爪的窗口
    var clawGrab: ClawGrabPlan?
    var clawLink: VisitLink?
    var clawRig: ClawRig?
    var clawWindow: ClawWindow?
    /// 机械飞爪（被抓的一方）：揪自家猫的那只飞爪（AppDelegate 每帧推着它、把自家猫挂在爪子上）
    var snatchRig: ClawRig?
    var snatchWindow: ClawWindow?
    /// 被飞爪抓之外还有什么事让自家猫走不开（agent 等你、番茄钟、踢文件……）：nil = 抓得走
    var snatchBlocker: (() -> VisitBusyReason?)?
    /// 记住同事的猫长什么样：飞爪抓旧版本同事时照着画分身
    var lookbook = VisitLookbook.load()
    /// 约架（八角笼）：我下的战书（等对方回）、别人下给我的战书（等我点）、正在演的那一场、和谁刚打过（冷却）
    var arenaChallenge: ArenaChallenge?
    var arenaInvite: ArenaInvite?
    var arenaBout: ArenaBout?
    var arenaCooldowns: [String: Date] = [:]
    /// 正在围观的一场（别人的八角笼）：押了多少、窗口
    var ringside: RingsideWatch?
    /// 请同事围观的连接（发完结果才关，关之前留着引用）
    var ringsideCalls: [ObjectIdentifier: VisitLink] = [:]
    /// 超时检查用自己的定时器：小猫藏起来时每帧的循环停了，超时照样要算
    private var ticker: Timer?
    var hasVisitors: Bool { !visitors.isEmpty }
    var visitorCount: Int { visitors.count }
    var activeVisitors: [ActiveVisitorInfo] {
        visitors.compactMap {
            guard !$0.leaving, !$0.roam.isHome else { return nil }
            return ActiveVisitorInfo(id: $0.id, name: $0.profile.displayName,
                                     note: $0.letter, hasReplied: $0.reply != nil)
        }
    }

    init(network: VisitNetwork = VisitNetwork()) {
        self.network = network
        network.onPeersChanged = { [weak self] _ in self?.onPeersChanged?() }
        network.onStatusChanged = { [weak self] _ in self?.onPeersChanged?() }
        network.onIncoming = { [weak self] link in self?.accept(link) }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick(now: CACurrentMediaTime()) }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    deinit {
        ticker?.invalidate()
    }

    var peers: [VisitNetwork.Peer] { network.peers }

    /// 设置里开关「串门」、改了名字或换了门的模式
    func setEnabled(_ enabled: Bool, name: String, door: VisitDoorMode) {
        let previous = appliedDoor
        appliedDoor = enabled ? door : nil
        if enabled {
            network.start(name: name, door: door)
            // 门刚关上才请走客人：关着门敲门放进来的客人，之后改名字这些不会被请走
            if door.isShut && door != previous {
                dismissGuests()
            }
            // 门口还有猫在敲门：门开了就请进来，不合群就不开
            if knockRequest != nil && door != .closed {
                answerKnock(open: door == .open, reason: .closed)
            }
            // 不合群：在外面的叫回来（被拴着就不挣，对方松绳后会送它回家）
            if door.staysHome {
                cancelClaw()
                cancelArenaRequests()
                recall()
            }
        } else {
            answerKnock(open: false, reason: .off)
            cancelClaw()
            cancelArenaRequests()
            recall(force: true)
            dismissGuests()
            incoming.values.forEach { $0.close() }
            incoming.removeAll()
            network.stop()
        }
    }
}

// MARK: - Going Out

extension VisitCompanion {

    /// 去这位同事家串门（菜单里点的，或者溜达时自己想去）；可选带一句话
    /// - Returns: 出发了没有（已经在外面串门、不合群时不出发）
    @discardableResult
    func visit(_ peer: VisitNetwork.Peer, letter: String? = nil, style: VisitNoteStyle? = nil,
               image: NSImage? = nil) -> Bool {
        // 飞爪还在外面抓猫：自家猫得在家等着开打
        // 在八角笼里打、战书还在路上（对方随时应战）：也不出门
        guard trip == nil, clawGrab == nil, arenaBout == nil, arenaChallenge == nil,
              !CatSettings.shared.visitDoorMode.staysHome else { return false }
        // 只发了图没写字：替它写一句，后面「有没有带话」都按有字来走
        let imageCode = peer.acceptsLetterImages ? image.flatMap(VisitLetterImage.encode) : nil
        let written = letter.flatMap(VisitLetter.cleanNonEmpty) ?? (imageCode != nil ? VisitLetter.imageOnlyText : nil)
        let text = peer.acceptsLetters ? written : nil
        let sendStyle = text != nil ? (style ?? .envelope) : nil
        let link = network.connect(to: peer)
        trip = Trip(state: .knocking, link: link, hostName: peer.name, hostID: peer.id, since: CACurrentMediaTime(),
                    letter: text, noteStyle: sendStyle)
        link.onMessage = { [weak self] message in self?.handleAsGuest(message) }
        link.onClose = { [weak self, weak link] in
            self?.tripEnded(notice: link?.didConnect == false ? Self.unreachableNotice(host: peer.name) : nil)
        }
        link.send(.knock(profile: .mine, version: VisitService.protocolVersion, letter: text,
                         style: sendStyle?.rawValue, image: text != nil ? imageCode : nil))
        return true
    }

    /// 自己挑一位同事去串门（溜达时自己想去）：吃过鱼的那家更爱去，挨过揍的那家一小时内不太想去（可能干脆不出门）；
    /// 关着门的同事不去（敲门只在你点的时候）
    func visitSomeone() {
        let openPeers = peers.filter { $0.door == .open }
        guard let id = memory.pick(from: openPeers.map(\.id), at: Date(), roll: Double.random(in: 0..<1)),
              let peer = openPeers.first(where: { $0.id == id }) else { return }
        if CatSettings.shared.autoVisitRandomNote && peer.acceptsLetters {
            let candidates = CatSettings.shared.visitNotes.compactMap(VisitLetter.cleanNonEmpty)
            if let note = candidates.randomElement() {
                visit(peer, letter: note, style: .envelope)
                return
            }
        }
        visit(peer)
    }

    /// 叫自家猫回来（开会、agent 等你、要踢文件、开番茄钟、关了串门）：告诉对方，让它那边的猫马上走。
    /// 在对方家被拴住了叫不回来（返回 false；你从菜单点的就冒个气泡），force 时直接断开（关了串门、藏起来）
    @discardableResult
    func recall(byUser: Bool = false, force: Bool = false) -> Bool {
        guard let current = trip else { return true }
        let now = CACurrentMediaTime()
        if !force, current.isLeashed(at: now), let until = current.leashedUntil {
            if byUser {
                onNotice?("🪢 被「\(current.hostName)」拴着呢，还有 \(VisitorLeash.countdown(until - now))")
            }
            return false
        }
        trip = nil
        exitEdge = nil
        current.link.onClose = nil
        if current.state == .knocking {
            current.link.close()
        } else {
            current.link.send(.recall, thenClose: true)
        }
        return true
    }

    /// 自家猫走出屏幕边了：告诉对方，对方屏幕上跳进来一只
    func catWentAway() {
        guard var current = trip, current.state == .going else { return }
        current.state = .away
        current.since = CACurrentMediaTime()
        trip = current
        current.link.send(.enter)
    }

    func handleAsGuest(_ message: VisitMessage) {
        guard var current = trip else { return }
        switch message {
        case .welcome where current.state == .knocking:
            current.state = .going
            current.since = CACurrentMediaTime()
            trip = current
            exitEdge = Bool.random() ? .left : .right
            onNotice?(Self.setOffNotice(for: current))
        case .answering where current.state == .knocking && !current.answering:
            current.answering = true
            current.since = CACurrentMediaTime()
            trip = current
            onNotice?(current.letter == nil ? "🔔 在「\(current.hostName)」家门口敲门，等主人开门…"
                : "🔔 叼着带话在「\(current.hostName)」家门口敲门，告诉主人有信，等主人开门…")
        case .busy(let reason):
            tripEnded(notice: VisitBusyReason.notice(reason, host: current.hostName))
        case .fought(let won, let injuries):
            guestFought(won: won, injuries: injuries ?? [])
        case .happened(let event, let seconds):
            guestHappened(event, seconds: seconds)
        case .read:
            if !current.letterRead {
                current.letterRead = true
                trip = current
                onNotice?("💌 「\(current.hostName)」拆开你的带话啦")
            }
        case .bye(let rawReply):
            if let reply = rawReply.flatMap(VisitLetter.cleanNonEmpty) {
                showHomeReply(from: current.hostName, text: reply)
                mailbox.receive(from: "\(current.hostName)（回话）", text: reply, at: Date())
                tripEnded(notice: nil)
                return
            }
            let notice: String
            if let won = current.fightResult {
                notice = fightHomecoming(won: won, host: current.hostName)
            } else if let event = current.lastEvent {
                notice = VisitEvent.homecoming(after: event, host: current.hostName)
            } else if current.grabbed {
                notice = "🏠 从「\(current.hostName)」家逃回来啦（被飞爪抓去的）"
            } else {
                notice = "🏠 从「\(current.hostName)」家串门回来啦"
            }
            tripEnded(notice: notice)
        default:
            break
        }
    }

    /// 对方开门了、自家猫出发时冒的气泡
    private static func setOffNotice(for trip: Trip) -> String {
        if trip.letter == nil { return "🏠 去「\(trip.hostName)」家串门啦" }
        if trip.noteStyle == .urgent { return "🚨 带着加急带话冲去「\(trip.hostName)」家啦" }
        return "💌 叼着带话去「\(trip.hostName)」家啦"
    }

    /// 去串门连不上对方的电脑（被拒、握手一直没回）：对方根本没收到敲门，别说成没开门
    static func unreachableNotice(host: String) -> String {
        "🔌 连不上「\(host)」的电脑，可能被对方防火墙挡住了，下次再去"
    }

    /// 这趟串门结束了（对方说走了、断了、超时了）：自家猫从屏幕边走回来
    func tripEnded(notice: String?) {
        guard let current = trip else { return }
        // 这趟遇到过事：trip 清掉时会整理成小报告跟着猫回来，回家的气泡就不冒了（两个会叠在一起）
        let reported = !current.log.isEmpty
        trip = nil
        exitEdge = nil
        current.link.onClose = nil
        current.link.close()
        if let notice, !reported { onNotice?(notice) }
    }

    // MARK: Guests

    /// 有同事连进来：存住这条连接，等它敲门（连进来的太多了就不接）
    private func accept(_ link: VisitLink) {
        guard incoming.count < Self.maxIncoming else {
            link.close()
            return
        }
        awaitingKnock[ObjectIdentifier(link)] = CACurrentMediaTime()
        adoptAsHost(link)
        link.start()
    }

    /// 把一条连接交给主人家这一侧收消息（连进来的；或者飞爪抓来本尊后，自己连过去的那条也接着当主人家用）
    func adoptAsHost(_ link: VisitLink) {
        let key = ObjectIdentifier(link)
        incoming[key] = link
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link else { return }
            self.handleAsHost(message, from: link)
        }
        link.onClose = { [weak self, weak link] in
            guard let self else { return }
            self.incoming[key] = nil
            self.awaitingKnock[key] = nil
            self.pendingGuests[key] = nil
            // 敲门的猫等不及先走了：收起问你开不开的气泡
            if let request = self.knockRequest, ObjectIdentifier(request.guest.link) == key {
                request.bubble.orderOut(nil)
                self.knockRequest = nil
            }
            if let link { self.markLeaving(link) }
        }
    }

    private func handleAsHost(_ message: VisitMessage, from link: VisitLink) {
        let key = ObjectIdentifier(link)
        switch message {
        case .knock(let profile, let version, let letter, let rawStyle, let image):
            awaitingKnock[key] = nil
            let cleanedLetter = letter.flatMap(VisitLetter.cleanNonEmpty)
            // 图只跟着带话走；解不开、太大的图直接丢掉，带话照常
            let guest = PendingGuest(link: link, profile: profile, since: CACurrentMediaTime(),
                                     letter: cleanedLetter,
                                     noteStyle: rawStyle.flatMap(VisitNoteStyle.init(rawValue:)),
                                     imageData: cleanedLetter == nil ? nil
                                        : image.flatMap(VisitLetterImage.validatedData(fromBase64:)),
                                     version: version ?? 1)
            if let reason = refusal(for: guest) {
                link.send(.busy(reason: reason.rawValue), thenClose: true)
            } else if CatSettings.shared.visitDoorMode == .closed {
                askToOpen(for: guest)
            } else {
                pendingGuests[key] = guest
                link.send(.welcome)
            }
        case .enter:
            guard let pending = pendingGuests.removeValue(forKey: key) else { return }
            admit(pending.profile, link: link, letter: pending.letter, style: pending.noteStyle,
                  imageData: pending.imageData, version: pending.version)
        case .recall:
            // 拴着的猫叫不回去（第 3 版的客人自己也不会发）；断了连接照样放它走
            pendingGuests[key] = nil
            markLeaving(link, unlessLeashed: true)
        case .grab(let profile, let from):
            awaitingKnock[key] = nil
            beingGrabbed(by: profile, from: from, link: link)
        case let .challenge(profile, from, ring):
            awaitingKnock[key] = nil
            receivedChallenge(from: profile, peerID: from, ring: ring == true, link: link)
        case let .ringside(challenger, challenged, chance, prep, resources):
            awaitingKnock[key] = nil
            receivedRingside(challenger: challenger, challenged: challenged, chance: chance, prep: prep,
                             resources: resources, link: link)
        default:
            break
        }
    }

    /// 为什么不让这位客人进来（nil = 开着门直接请进，或者关着门让它敲门）。不用谁点同意就婉拒的：
    /// 关了串门、不合群、小猫藏起来了、在开会（可能在共享屏幕）、屏幕上已经挤满客人；
    /// 关着门时旧版本客人等不了敲门，直接说关门了；门口已经有猫在敲门，后来的下次再来
    private func refusal(for guest: PendingGuest) -> VisitBusyReason? {
        let door = CatSettings.shared.visitDoorMode
        guard CatSettings.shared.visits else { return .off }
        if door == .antisocial || (door == .closed && guest.version < VisitService.knockSince) { return .closed }
        if let busy = busyReason?() { return busy }
        if door == .closed && knockRequest != nil { return .queued }
        if visitors.count + pendingGuests.count >= Self.maxGuests { return .full }
        return nil
    }

    /// 关着门有猫来敲门：自家猫头顶冒个气泡问你开不开，告诉对方「在应门了」，让它多等一会儿
    private func askToOpen(for guest: PendingGuest) {
        let bubble = VisitBubbleWindow()
        bubble.update(content: Self.knockBubbleContent(for: guest))
        bubble.setOpenProgress(0)
        bubble.onReply = { [weak self] in self?.answerKnock(open: true) }
        bubble.onDismiss = { [weak self] in self?.answerKnock(open: false) }
        knockRequest = KnockRequest(guest: guest, bubble: bubble)
        guest.link.send(.answering)
    }

    /// 敲门气泡：叼着信来的要说清楚有信（加急的标出来、附了图也说），按钮写「开门看信」
    private static func knockBubbleContent(for guest: PendingGuest) -> VisitBubbleContent {
        let name = guest.profile.displayName
        guard guest.letter != nil else {
            return VisitBubbleContent(header: "🔔 「\(name)」在敲门", text: "让它进来吗？", showReplyButton: true,
                                      showDismissButton: true, style: .openedLetter, replyTitle: "开门")
        }
        let urgent = guest.noteStyle == .urgent
        let letter = urgent ? "一封加急带话" : "一封带话"
        let extra = guest.imageData == nil ? "" : "（还附了一张图）"
        return VisitBubbleContent(header: urgent ? "🚨 「\(name)」叼着加急信在敲门" : "💌 「\(name)」叼着信在敲门",
                                  text: "给你带了\(letter)\(extra)，开门就能看", showReplyButton: true,
                                  showDismissButton: true, style: .openedLetter, replyTitle: "开门看信")
    }

    /// 应门：开门就照常请进来（从现在起等它进门）；不开、没人应、门换了就告诉对方为什么
    func answerKnock(open: Bool, reason: VisitBusyReason = .declined) {
        guard let request = knockRequest else { return }
        knockRequest = nil
        request.bubble.orderOut(nil)
        let guest = request.guest
        if open {
            pendingGuests[ObjectIdentifier(guest.link)] = PendingGuest(
                link: guest.link, profile: guest.profile, since: CACurrentMediaTime(), letter: guest.letter,
                noteStyle: guest.noteStyle, imageData: guest.imageData, version: guest.version)
            guest.link.send(.welcome)
        } else {
            guest.link.send(.busy(reason: reason.rawValue), thenClose: true)
        }
    }

    /// 客人猫进门：从左边或右边屏幕外跳进来
    @discardableResult
    func admit(_ profile: CatProfile, link: VisitLink?, letter: String? = nil,
               style: VisitNoteStyle? = nil, imageData: Data? = nil,
               version: Int = VisitService.protocolVersion, recordVisit: Bool = true,
               previewPack: VisitPack? = nil) -> UUID {
        var roam = RoamDirector()
        roam.goOutNow()
        let window = RoamWindow()
        if let previewPack {
            window.walkerView.visitPack = previewPack
        } else if link != nil, let id = profile.petSpec?.id ?? profile.petID {
            // One lookup on admission. A missed or failed pack leaves the original
            // profile path intact. Each visitor window owns its own playback clock.
            VisitPackStore.shared.load(id: id) { [weak window] pack in
                if let pack { window?.walkerView.visitPack = pack }
            }
        }
        window.walkerView.onClick = { [weak self, weak window] event in
            guard let self, let window else { return }
            self.showActions(forVisitorIn: window, event: event)
        }
        let cleanedLetter = letter.flatMap(VisitLetter.cleanNonEmpty)
        let effectiveStyle = style ?? CatSettings.shared.visitNoteDefaultStyle
        var visitor = Visitor(link: link, profile: profile, edge: Bool.random() ? .left : .right,
                              arrived: CACurrentMediaTime(), window: window, roam: roam, letter: cleanedLetter,
                              noteStyle: effectiveStyle, version: version)
        // 名片上写着的伤：来的时候就带着
        visitor.injuries = Set((profile.injuries ?? []).compactMap(FightInjury.init(rawValue:)))
        if cleanedLetter != nil, let imageData, let image = VisitLetterImage.image(from: imageData) {
            visitor.letterImage = image
            visitor.letterImageData = imageData
        }
        if recordVisit {
            notebook.guestArrived(profile, at: Date())
            lookbook.remember(profile, as: profile.displayName, at: Date())
            lookbook.save()
        }
        if let cleanedLetter {
            mailbox.receive(from: profile.displayName, text: cleanedLetter, at: Date(),
                            imageData: visitor.letterImageData)
            if effectiveStyle == .envelope {
                let content = VisitBubbleContent(
                    header: "「\(profile.displayName)」带话",
                    text: cleanedLetter,
                    showReplyButton: true,
                    showDismissButton: true,
                    style: .openedLetter,
                    image: visitor.letterImage
                )
                let bubble = makeVisitorBubble(for: visitor.id, content: content)
                bubble.setOpenProgress(0)
                visitor.bubble = bubble
            }
        }
        visitors.append(visitor)
        return visitor.id
    }

    /// 这位客人家里有事、或者断了：请它回去
    private func markLeaving(_ link: VisitLink, unlessLeashed: Bool = false) {
        for index in visitors.indices where visitors[index].link === link {
            if unlessLeashed && visitors[index].leash != nil { continue }
            visitors[index].leaving = true
        }
    }

    /// 给来串门的客人猫写回话：立即展示「收到回话，正在送回去」并请它离开，走出去后带回给对方
    @discardableResult
    func reply(to visitorID: UUID, text: String) -> Bool {
        guard let cleaned = VisitLetter.cleanNonEmpty(text),
              let index = visitors.firstIndex(where: { $0.id == visitorID && !$0.leaving && $0.reply == nil }) else {
            return false
        }
        if visitors[index].letter != nil && !visitors[index].readAckSent {
            visitors[index].readAckSent = true
            visitors[index].link?.send(.read)
        }
        if visitors[index].leash != nil {
            visitors[index].leash = nil
            if visitors[index].version >= VisitService.eventsSince {
                visitors[index].link?.send(.happened(event: VisitEvent.unleash.rawValue))
            }
        }
        visitors[index].reply = cleaned
        visitors[index].leaving = true
        visitors[index].overlayClosed = true
        visitors[index].noteOverlay?.dismiss()
        visitors[index].noteOverlay = nil
        visitors[index].urgentOverlay?.dismiss()
        visitors[index].urgentOverlay = nil
        visitors[index].bubbleDismissed = false
        let content = VisitBubbleContent(header: "封好回信，正在送回去", text: cleaned,
                                         showReplyButton: false, showDismissButton: false,
                                         style: .sealedSending)
        if let bubble = visitors[index].bubble {
            bubble.update(content: content)
        } else {
            visitors[index].bubble = makeVisitorBubble(for: visitorID, content: content)
        }
        if replyingToVisitorID == visitorID { replyingToVisitorID = nil }
        return true
    }

    private func makeVisitorBubble(for visitorID: UUID, content: VisitBubbleContent) -> VisitBubbleWindow {
        let bubble = VisitBubbleWindow()
        bubble.update(content: content)
        bubble.onReply = { [weak self] in self?.requestReply(visitorID: visitorID) }
        bubble.onDismiss = { [weak self] in self?.dismissVisitorBubble(visitorID: visitorID) }
        bubble.onImageClick = { [weak self] in self?.showLetterImage(visitorID: visitorID) }
        return bubble
    }

    func requestReply(visitorID: UUID) {
        guard let index = visitors.firstIndex(where: { $0.id == visitorID && !$0.leaving && $0.reply == nil }) else {
            return
        }
        if visitors[index].letter != nil && !visitors[index].readAckSent {
            visitors[index].readAckSent = true
            visitors[index].link?.send(.read)
        }
        visitors[index].overlayClosed = true
        visitors[index].noteOverlay?.dismiss()
        visitors[index].noteOverlay = nil
        visitors[index].urgentOverlay?.dismiss()
        visitors[index].urgentOverlay = nil
        let visitor = visitors[index]
        onRequestReply?(ActiveVisitorInfo(id: visitor.id, name: visitor.profile.displayName,
                                          note: visitor.letter, hasReplied: false))
    }

    /// 放大看客人带来的图（点信封里的图、全屏信纸上的图、客人猫菜单里的「看图片」）：也算看到带话了
    func showLetterImage(visitorID: UUID) {
        guard let index = visitors.firstIndex(where: { $0.id == visitorID }),
              let image = visitors[index].letterImage else { return }
        if visitors[index].letter != nil && !visitors[index].readAckSent {
            visitors[index].readAckSent = true
            visitors[index].link?.send(.read)
        }
        VisitImageViewer.shared.show(image, data: visitors[index].letterImageData,
                                     from: visitors[index].profile.displayName)
    }

    private func dismissVisitorBubble(visitorID: UUID) {
        guard let index = visitors.firstIndex(where: { $0.id == visitorID }) else { return }
        if visitors[index].letter != nil && !visitors[index].readAckSent {
            visitors[index].readAckSent = true
            visitors[index].link?.send(.read)
        }
        visitors[index].bubbleDismissed = true
        visitors[index].bubble?.orderOut(nil)
    }

    func dismissNotePresentation(visitorID: UUID) {
        guard let index = visitors.firstIndex(where: { $0.id == visitorID }) else { return }
        if visitors[index].letter != nil && !visitors[index].readAckSent {
            visitors[index].readAckSent = true
            visitors[index].link?.send(.read)
        }
        visitors[index].overlayClosed = true
        visitors[index].bubbleDismissed = true
        visitors[index].noteOverlay?.dismiss()
        visitors[index].noteOverlay = nil
        visitors[index].urgentOverlay?.dismiss()
        visitors[index].urgentOverlay = nil
    }

    func replyFromOverlay(visitorID: UUID) {
        requestReply(visitorID: visitorID)
    }

    private func showHomeReply(from hostName: String, text: String) {
        homeReply?.bubble.orderOut(nil)
        let bubble = VisitBubbleWindow()
        bubble.update(content: VisitBubbleContent(header: "「\(hostName)」回话", text: text,
                                                  showReplyButton: false, showDismissButton: true,
                                                  style: .openedLetter))
        bubble.setOpenProgress(0)
        bubble.onDismiss = { [weak self] in self?.dismissHomeReply() }
        homeReply = HomeReply(hostName: hostName, text: text, bubble: bubble)
    }

    func dismissHomeReply() {
        homeReply?.bubble.orderOut(nil)
        homeReply = nil
    }

    /// 小猫藏起来了：每帧的循环停了，客人猫画不出来也走不动。自家猫叫回来，客人当场送走（告诉对方它走了）
    func sendEveryoneHome() {
        answerKnock(open: false, reason: .hidden)
        cancelClaw()
        // 每帧的循环停了：战书作废，笼子收起来（猫等下次显示时由 updateSnatch 放下来）
        cancelArenaRequests()
        endArena()
        // 每帧的循环要停了：拎到一半的飞爪先收起来（猫等下次显示时由 updateSnatch 放下来）
        snatchWindow?.orderOut(nil)
        recall(force: true)
        pendingGuests.values.forEach { $0.link.close() }
        pendingGuests.removeAll()
        for gone in visitors {
            gone.link?.onClose = nil
            gone.link?.send(.bye(reply: gone.reply), thenClose: true)
            gone.bubble?.orderOut(nil)
            gone.noteOverlay?.dismiss()
            gone.urgentOverlay?.dismiss()
            gone.window.orderOut(nil)
            onVisitorGone?(gone.id.uuidString)
        }
        visitors.removeAll()
        endFight()
        replyingToVisitorID = nil
        playdatePartnerID = nil
        dismissHomeReply()
    }

    /// 关了串门：客人都请回去
    private func dismissGuests() {
        pendingGuests.values.forEach { $0.link.close() }
        pendingGuests.removeAll()
        for index in visitors.indices { visitors[index].leaving = true }
    }

    /// 全屏置顶开关变化时同步更新客人窗口和所有带话气泡 / 遮罩
    func applyWindowBehavior() {
        for visitor in visitors {
            visitor.window.applyWindowLevelAndBehavior()
            visitor.bubble?.applyWindowLevelAndBehavior()
            visitor.noteOverlay?.applyWindowLevelAndBehavior()
            visitor.urgentOverlay?.applyWindowLevelAndBehavior()
        }
        homeReply?.bubble.applyWindowLevelAndBehavior()
        knockRequest?.bubble.applyWindowLevelAndBehavior()
        clawWindow?.applyWindowLevelAndBehavior()
        snatchWindow?.applyWindowLevelAndBehavior()
    }

    /// 给在场且没在离开的客人猫也喂一条小鱼干（不额外扣主猫今天的 6 条上限）
    @discardableResult
    func feedVisitors() -> [String] {
        var fedNames: [String] = []
        for index in visitors.indices {
            let v = visitors[index]
            guard !v.leaving, !v.roam.isHome, v.reaction == nil, v.queued == nil else { continue }
            visitors[index].queued = .feed
            fedNames.append(v.profile.displayName)
        }
        return fedNames
    }

    var placedTrinkets: [(kind: Int, at: CGPoint)] {
        visitors.compactMap { $0.roam.placedTrinket }
    }

    var visitorXs: [CGFloat] {
        visitors.filter { !$0.roam.isHome }.map { $0.roam.pos.x }
    }

    /// 让客人猫也踩雪留脚印、爪子沾雪、抖落雪块
    func trackSnow(into snowpack: inout Snowpack, k: CGFloat) {
        for index in visitors.indices where !visitors[index].roam.isHome {
            let pose = visitors[index].roam.pose
            let walker = Snowpack.Walker(
                pos: visitors[index].roam.pos,
                surfaceID: visitors[index].roam.surfaceID,
                moving: [.walk, .run, .stalk].contains(pose),
                running: pose == .run,
                gaitPhase: visitors[index].roam.gaitPhase,
                facing: visitors[index].roam.facing
            )
            snowpack.track(walker, id: visitors[index].id.uuidString, k: k)
            if walker.moving, let sid = walker.surfaceID, snowpack.snowySurfaces.contains(sid) {
                visitors[index].pawSnow = min(1, visitors[index].pawSnow + 0.015)
            } else if pose != .pawShake && pose != .bodyShake {
                visitors[index].pawSnow = max(0, visitors[index].pawSnow - 0.004)
            }
            if pose == .pawShake || pose == .bodyShake {
                if !visitors[index].snowShakeSpawned && visitors[index].roam.shakeProgress > 0.3 {
                    visitors[index].snowShakeSpawned = true
                    snowpack.shakeOff(pose == .pawShake ? .paw : .body,
                                      at: visitors[index].roam.pos,
                                      facing: visitors[index].roam.facing,
                                      k: k,
                                      pawSnowLevel: visitors[index].pawSnow)
                    visitors[index].pawSnow = pose == .pawShake ? visitors[index].pawSnow * 0.3 : 0
                }
            } else {
                visitors[index].snowShakeSpawned = false
            }
        }
    }

    /// 演示（`--letter-demo`）：不走网络，假装「阿橘」带着一句话来了
    func demoLetter() {
        demoVisitor(letter: "中午一起吃饭吗？楼下新开了家面馆")
    }

    /// 演示指定展示样式的带话客人
    func demoNote(style: VisitNoteStyle) {
        let text: String
        switch style {
        case .envelope: text = "来找你玩啦，下午一起喝咖啡吗？☕"
        case .fullScreen: text = "中午一起吃饭吗？楼下新开了家面馆 🍜"
        case .urgent: text = "紧急！楼下咖啡店买一送一最后五分钟，速来！"
        }
        demoVisitor(letter: text, style: style)
    }

    func demoVisitPack(_ pack: VisitPack) {
        guard visitors.count < Self.maxGuests, let spec = PetLibrary.shared.pet(id: pack.id) else { return }
        let profile = CatProfile(name: "暹罗 · 动态包", breed: spec.name, coat: spec.style.baseCoat.rawValue,
                                 eye: spec.style.baseCoat.signatureEye.rawValue, petID: spec.id,
                                 accessory: CatAccessory.none.rawValue, petSpec: spec)
        admit(profile, link: nil, recordVisit: false, previewPack: pack)
    }

    /// 演示（`--visit-demo`、设置里的「客人预览」）：不走网络，假装来了一只叫「阿橘」的大橘
    func demoVisitor(letter: String? = "来找你玩啦，下午一起喝咖啡吗？☕", style: VisitNoteStyle? = nil) {
        guard visitors.count < Self.maxGuests else { return }
        let pet = PetLibrary.shared.pet(id: "orange-tabby")
        let profile = CatProfile(name: "阿橘", breed: pet?.name ?? "大橘",
                                 coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                                 eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id,
                                 accessory: CatAccessory.scarf.rawValue)
        admit(profile, link: nil, letter: letter.flatMap(VisitLetter.cleanNonEmpty), style: style)
    }
}

// MARK: - Timing

extension VisitCompanion {
    /// 敲门多久没人应就算了
    static let knockTimeout: CFTimeInterval = 8
    /// 关着门有猫敲门：等主人应门多久，没点就当没人在家
    static let answerWindow: CFTimeInterval = 30
    /// 对方说在应门了：客人这边最多再等多久（比主人家多等一会儿，免得两边同时到点）
    static let answerTimeout: CFTimeInterval = answerWindow + 10
    /// 往屏幕边走多久还没走出去（被什么事拦住了）就算了
    static let goingTimeout: CFTimeInterval = 40
    /// 在同事那边最多待多久（对方一直没说「走了」，比如对方睡眠了）。
    /// 比主人家的 maxStay 多留 90 秒：客人到点时可能正在高处睡觉，醒来、爬下来、跑到屏幕边还要一阵
    static let awayTimeout: CFTimeInterval = maxStay + 90
    /// 客人最多待多久：到点了就请它回去（留够和自家猫玩两三轮的时间）
    static let maxStay: CFTimeInterval = 120
    /// 回了来吧之后，等对方的猫走出它那边的屏幕最多等多久
    static let enterTimeout: CFTimeInterval = 60
    /// 屏幕上最多同时几只客人猫（不是限制串门，是免得十几只挤在一块屏幕上）
    static let maxGuests = 4
    /// 连进来多久还不敲门就关掉（扫描工具、断了没说一声的连接）
    static let knockWait: CFTimeInterval = 10
    /// 最多同时开着几条连进来的连接
    static let maxIncoming = 16
    /// 客人猫气泡停留时间
    static let visitorBubbleDuration: CFTimeInterval = 25
    /// 自家猫带回来回话的气泡停留时间
    static let homeReplyDuration: CFTimeInterval = 20
    /// 信封在头顶合拢停顿一会儿让视线注意到，再开始翻盖拆开
    static let bubbleClosedHold: CFTimeInterval = 0.28
    /// 信封气泡自动翻盖 + 展开信纸动画时长
    static let bubbleOpenDuration: CFTimeInterval = 1.42
    static var bubbleRevealTotal: CFTimeInterval { bubbleClosedHold + bubbleOpenDuration }
    /// 兜底：进屏幕太久还没走到打招呼位置（如被障碍/互动拦住）也自动拆开
    static let bubbleRevealFallback: CFTimeInterval = 2.8
    /// 全屏大信纸 / 加急连弹最久停留时间（超时自动收起）
    static let overlayMaxDuration: CFTimeInterval = 30
}
