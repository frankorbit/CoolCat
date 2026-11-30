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

    let network = VisitNetwork()
    /// 提示气泡
    var onNotice: ((String) -> Void)?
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
    }

    struct Trip {
        var state: TripState
        let link: VisitLink
        let hostName: String
        /// 对方这次启动的编号：记仇记恩按它记（名字可能重，比如两位同事都养了没取名的暹罗）
        let hostID: String
        var since: CFTimeInterval
        /// 送信：带着的那句话
        var letter: String?
        /// 对方看到信了
        var letterRead = false
        /// 在对方家被拴住了：拴到什么时候（这之前叫不回来）
        var leashedUntil: CFTimeInterval?
        /// 在对方家最后遇到了什么（回家时的提示用）
        var lastEvent: VisitEvent?
        /// 吃鱼多待了多久（和主人家一样封顶，超时跟着往后挪）
        var extraStay: CFTimeInterval = 0
        /// 收到过几条 happened、上一条什么时候：防止被刷屏
        var eventCount = 0
        var lastEventAt: CFTimeInterval = 0
        /// 绳子已经松开过了（到点时两边差着网络延迟，不能只看还剩没剩时间）
        var unleashed = false

        func isLeashed(at now: CFTimeInterval) -> Bool { leashedUntil.map { now < $0 } ?? false }
    }

    var trip: Trip?
    /// 自家猫往哪条屏幕边走出去（给漫游世界的 visitExit）；nil = 不串门 / 回来了
    private(set) var exitEdge: RoamEdge?
    var isOut: Bool { trip != nil }
    /// 自家猫正叼着信往外走（画信封）
    var isCarryingLetter: Bool { trip?.letter != nil && trip?.state != .away }

    /// 来客：已经回了来吧、还没进门（等对方的猫走出它那边的屏幕）
    struct PendingGuest {
        let link: VisitLink
        let profile: CatProfile
        let since: CFTimeInterval
        let letter: String?
        /// 对方的协议版本（敲门时说的）
        let version: Int
    }

    var pendingGuests: [ObjectIdentifier: PendingGuest] = [:]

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
        /// 送信来的：那句话；送完（看到了 / 没人看收进信箱）delivered
        var letter: String?
        var heldSince: CFTimeInterval?
        var delivered = false
        /// 带话占满屏幕时铺开的那张大信纸；点了「知道了」/ 点了「回话」把它收起来
        var noteOverlay: VisitNoteOverlay?
        var noteAcknowledged = false
        var noteOverlayClosed = false
        /// 主人写的回话（非空时会一直举着直到离开带回去）
        var reply: String? = nil
        var bubble: VisitBubbleWindow? = nil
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

        /// 正在送信（还没送完）：不打招呼、不陪玩，直接去举牌
        var isCourier: Bool { letter != nil && !delivered }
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
    /// 收到的信
    var mailbox = VisitMailbox()
    /// 自家猫记仇记恩（在谁家挨过揍、吃过鱼）
    var memory = VisitMemory()
    /// 屏幕上有送信的猫（要算它去哪儿举牌）
    var hasCourier: Bool { visitors.contains { $0.isCourier && !$0.leaving } }
    /// 客人来了，自家猫什么时候去陪它玩、什么时候回座位
    var playdate = PlaydateClock()
    /// 连进来的连接：自己存着，断了才放手（只靠回调里的弱引用，函数一返回连接就被释放，消息全收不到）
    var incoming: [ObjectIdentifier: VisitLink] = [:]
    /// 连进来还没敲门的连接是什么时候连上的：太久不敲门就关掉
    var awaitingKnock: [ObjectIdentifier: CFTimeInterval] = [:]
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

    init() {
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

    /// 设置里开关「串门」、改了名字
    func setEnabled(_ enabled: Bool, name: String) {
        if enabled {
            network.start(name: name)
        } else {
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

    /// 去这位同事家串门（菜单里点的，或者溜达时自己想去）；带着 letter 就是去送信（对方得是第 2 版以上）
    /// - Returns: 出发了没有（已经在外面串门、对方收不了信、信是空的就不去）
    @discardableResult
    func visit(_ peer: VisitNetwork.Peer, letter: String? = nil) -> Bool {
        let text = letter.map(VisitLetter.clean)
        guard trip == nil, text == nil || peer.acceptsLetters, text?.isEmpty != true else { return false }
        let link = network.connect(to: peer)
        trip = Trip(state: .knocking, link: link, hostName: peer.name, hostID: peer.id, since: CACurrentMediaTime(),
                    letter: text)
        link.onMessage = { [weak self] message in self?.handleAsGuest(message) }
        link.onClose = { [weak self] in self?.tripEnded(notice: nil) }
        link.send(.knock(profile: .mine, version: VisitService.protocolVersion, letter: text))
        return true
    }

    /// 自己挑一位同事去串门（溜达时自己想去）：吃过鱼的那家更爱去，挨过揍的那家一小时内不太想去（可能干脆不出门）
    func visitSomeone() {
        guard let id = memory.pick(from: peers.map(\.id), at: Date(), roll: Double.random(in: 0..<1)),
              let peer = peers.first(where: { $0.id == id }) else { return }
        if CatSettings.shared.autoVisitRandomNote && peer.acceptsLetters {
            let candidates = CatSettings.shared.visitNotes.compactMap(VisitLetter.cleanNonEmpty)
            if let note = candidates.randomElement() {
                visit(peer, letter: note)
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

    private func handleAsGuest(_ message: VisitMessage) {
        guard var current = trip else { return }
        switch message {
        case .welcome where current.state == .knocking:
            current.state = .going
            current.since = CACurrentMediaTime()
            trip = current
            exitEdge = Bool.random() ? .left : .right
            onNotice?(current.letter == nil ? "🏠 去「\(current.hostName)」家串门啦" : "✉️ 叼着信去「\(current.hostName)」家啦")
        case .busy(let reason):
            tripEnded(notice: VisitBusyReason.notice(reason, host: current.hostName))
        case .happened(let event, let seconds):
            guestHappened(event, seconds: seconds)
        case .read:
            current.letterRead = true
            trip = current
            onNotice?("✉️ 「\(current.hostName)」看到你的信啦")
        case .bye(let rawReply):
            if let reply = rawReply.flatMap(VisitLetter.cleanNonEmpty) {
                showHomeReply(from: current.hostName, text: reply)
                mailbox.receive(from: "\(current.hostName)（回话）", text: reply, at: Date(), read: true)
                tripEnded(notice: "💬 「\(current.hostName)」托它带回话：\(reply)")
                return
            }
            let notice: String
            if let event = current.lastEvent, current.letter == nil {
                notice = VisitEvent.homecoming(after: event, host: current.hostName)
            } else if current.letter == nil {
                notice = "🏠 从「\(current.hostName)」家串门回来啦"
            } else if current.letterRead {
                notice = "🏠 送完信回来啦"
            } else {
                notice = "✉️ 「\(current.hostName)」好像不在电脑前，信放进他的信箱了"
            }
            tripEnded(notice: notice)
        default:
            break
        }
    }

    /// 这趟串门结束了（对方说走了、断了、超时了）：自家猫从屏幕边走回来
    func tripEnded(notice: String?) {
        guard let current = trip else { return }
        trip = nil
        exitEdge = nil
        current.link.onClose = nil
        current.link.close()
        if let notice { onNotice?(notice) }
    }

    // MARK: Guests

    /// 有同事连进来：存住这条连接，等它敲门（连进来的太多了就不接）
    private func accept(_ link: VisitLink) {
        guard incoming.count < Self.maxIncoming else {
            link.connection.cancel()
            return
        }
        let key = ObjectIdentifier(link)
        incoming[key] = link
        awaitingKnock[key] = CACurrentMediaTime()
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link else { return }
            self.handleAsHost(message, from: link)
        }
        link.onClose = { [weak self, weak link] in
            guard let self else { return }
            self.incoming[key] = nil
            self.awaitingKnock[key] = nil
            self.pendingGuests[key] = nil
            if let link { self.markLeaving(link) }
        }
        link.start()
    }

    private func handleAsHost(_ message: VisitMessage, from link: VisitLink) {
        let key = ObjectIdentifier(link)
        switch message {
        case .knock(let profile, let version, let letter):
            awaitingKnock[key] = nil
            // 不用谁点同意：只有关了串门、小猫藏起来了、在开会（可能在共享屏幕）、屏幕上已经挤满客人时才婉拒
            let crowded = visitors.count + pendingGuests.count >= Self.maxGuests
            let reason: VisitBusyReason? = !CatSettings.shared.visits ? .off
                : (busyReason?() ?? (crowded ? .full : nil))
            if let reason {
                link.send(.busy(reason: reason.rawValue), thenClose: true)
                return
            }
            let text = letter.map(VisitLetter.clean).flatMap { $0.isEmpty ? nil : $0 }
            pendingGuests[key] = PendingGuest(link: link, profile: profile, since: CACurrentMediaTime(), letter: text,
                                              version: version ?? 1)
            link.send(.welcome)
        case .enter:
            guard let pending = pendingGuests.removeValue(forKey: key) else { return }
            admit(pending.profile, link: link, letter: pending.letter, version: pending.version)
        case .recall:
            // 拴着的猫叫不回去（第 3 版的客人自己也不会发）；断了连接照样放它走
            pendingGuests[key] = nil
            markLeaving(link, unlessLeashed: true)
        default:
            break
        }
    }

    /// 客人猫进门：从左边或右边屏幕外跳进来
    private func admit(_ profile: CatProfile, link: VisitLink?, letter: String? = nil,
                       version: Int = VisitService.protocolVersion) {
        var roam = RoamDirector()
        roam.goOutNow()
        let window = RoamWindow()
        window.walkerView.onClick = { [weak self, weak window] event in
            guard let self, let window else { return }
            self.showActions(forVisitorIn: window, event: event)
        }
        visitors.append(Visitor(link: link, profile: profile, edge: Bool.random() ? .left : .right,
                                arrived: CACurrentMediaTime(), window: window, roam: roam, letter: letter,
                                version: version))
        if letter != nil { onNotice?("✉️ 「\(profile.displayName)」的猫叼着信来啦") }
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
        if visitors[index].isCourier, let letter = visitors[index].letter {
            visitors[index].delivered = true
            mailbox.receive(from: visitors[index].profile.displayName, text: letter, at: Date(), read: true)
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
        visitors[index].bubbleDismissed = false
        let content = VisitBubbleContent(header: "收到回话，正在送回去", text: cleaned,
                                         showReplyButton: false, showDismissButton: false)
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
        return bubble
    }

    func requestReply(visitorID: UUID) {
        guard let visitor = visitors.first(where: { $0.id == visitorID && !$0.leaving && $0.reply == nil }) else {
            return
        }
        onRequestReply?(ActiveVisitorInfo(id: visitor.id, name: visitor.profile.displayName,
                                          note: visitor.letter, hasReplied: false))
    }

    private func dismissVisitorBubble(visitorID: UUID) {
        guard let index = visitors.firstIndex(where: { $0.id == visitorID }) else { return }
        visitors[index].bubbleDismissed = true
        visitors[index].bubble?.orderOut(nil)
    }

    private func showHomeReply(from hostName: String, text: String) {
        homeReply?.bubble.orderOut(nil)
        let bubble = VisitBubbleWindow()
        bubble.update(content: VisitBubbleContent(header: "「\(hostName)」回话", text: text,
                                                  showReplyButton: false, showDismissButton: true))
        bubble.onDismiss = { [weak self] in self?.dismissHomeReply() }
        homeReply = HomeReply(hostName: hostName, text: text, bubble: bubble)
    }

    func dismissHomeReply() {
        homeReply?.bubble.orderOut(nil)
        homeReply = nil
    }

    /// 小猫藏起来了：每帧的循环停了，客人猫画不出来也走不动。自家猫叫回来，客人当场送走（告诉对方它走了）
    func sendEveryoneHome() {
        recall(force: true)
        pendingGuests.values.forEach { $0.link.close() }
        pendingGuests.removeAll()
        for gone in visitors {
            // 还举着信没送完：收进信箱（对方那边会说「信放进他的信箱了」），别把信丢了
            if gone.isCourier, let letter = gone.letter {
                mailbox.receive(from: gone.profile.displayName, text: letter, at: Date(), read: false)
            }
            gone.link?.onClose = nil
            gone.link?.send(.bye(reply: gone.reply), thenClose: true)
            gone.bubble?.orderOut(nil)
            gone.noteOverlay?.dismiss()
            gone.window.orderOut(nil)
            onVisitorGone?(gone.id.uuidString)
        }
        visitors.removeAll()
        replyingToVisitorID = nil
        dismissHomeReply()
    }

    /// 关了串门：客人都请回去
    private func dismissGuests() {
        pendingGuests.values.forEach { $0.link.close() }
        pendingGuests.removeAll()
        for index in visitors.indices { visitors[index].leaving = true }
    }

    /// 全屏置顶开关变化时同步更新客人窗口和所有带话气泡
    func applyWindowBehavior() {
        for visitor in visitors {
            visitor.window.applyWindowLevelAndBehavior()
            visitor.bubble?.applyWindowLevelAndBehavior()
            visitor.noteOverlay?.applyWindowLevelAndBehavior()
        }
        homeReply?.bubble.applyWindowLevelAndBehavior()
    }

    /// 给在场且没在离开的客人猫也喂一条小鱼干（不额外扣主猫今天的 6 条上限）
    @discardableResult
    func feedVisitors() -> [String] {
        var fedNames: [String] = []
        for index in visitors.indices {
            let v = visitors[index]
            guard !v.leaving, !v.roam.isHome, !v.isCourier, v.reaction == nil, v.queued == nil else { continue }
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

    /// 演示（`--letter-demo`）：不走网络，假装「阿橘」叼着信来了
    func demoLetter() {
        demoVisitor(letter: "中午一起吃饭吗？楼下新开了家面馆")
    }

    /// 演示（`--visit-demo`、设置里的「客人预览」）：不走网络，假装来了一只叫「阿橘」的大橘
    func demoVisitor(letter: String? = nil) {
        guard visitors.count < Self.maxGuests else { return }
        let pet = PetLibrary.shared.pet(id: "orange-tabby")
        let profile = CatProfile(name: "阿橘", breed: pet?.name ?? "大橘",
                                 coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                                 eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id,
                                 accessory: CatAccessory.scarf.rawValue)
        admit(profile, link: nil, letter: letter)
    }
}

// MARK: - Timing

extension VisitCompanion {
    /// 敲门多久没人应就算了
    static let knockTimeout: CFTimeInterval = 8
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
    /// 举起信几秒之后你一打字才算看到了（你多半正打到一半）
    static let letterGrace: CFTimeInterval = 3
    /// 信最多举多久：没人看就收进信箱
    static let letterMaxHold: CFTimeInterval = 90
    /// 连进来多久还不敲门就关掉（扫描工具、断了没说一声的连接）
    static let knockWait: CFTimeInterval = 10
    /// 最多同时开着几条连进来的连接
    static let maxIncoming = 16
    /// 客人猫气泡停留时间
    static let visitorBubbleDuration: CFTimeInterval = 16
    /// 自家猫带回来回话的气泡停留时间
    static let homeReplyDuration: CFTimeInterval = 12
}
