import Foundation
import Network

// MARK: - Visit Link

/// 和一位同事之间的一条连接：一行一条 JSON 消息。回调都在主线程
final class VisitLink {
    private let connection: NWConnection?
    var onMessage: ((VisitMessage) -> Void)?
    /// 断了（对方关了 App、网络断了、我们自己关的）：只回调一次
    var onClose: (() -> Void)?
    /// 连上过：去串门时没连上就断了，说明对方的电脑连不进去（防火墙、网络挡住了）
    private(set) var didConnect = false
    var usesRelay: Bool { relay != nil || routedLink?.usesRelay == true }
    private var relay: ((Data?, Bool) -> Void)?
    private var buffer = Data()
    private var closed = false
    private var started = false
    private var onReady: (() -> Void)?
    private var routedLink: VisitLink?
    private var fallbackFactory: (() -> VisitLink?)?
    private var fallbackTimer: DispatchWorkItem?
    private var pendingMessages: [(VisitMessage, Bool)] = []

    /// Only retry before TCP becomes ready; never replay a visit already delivered to a host.
    init(primary: VisitLink, fallback: @escaping () -> VisitLink?) {
        connection = nil
        routedLink = primary
        fallbackFactory = fallback
    }

    private func startRoute(_ link: VisitLink) {
        routedLink = link
        link.onReady = { [weak self, weak link] in
            guard let self, let link, !self.closed, self.routedLink === link else { return }
            self.markConnected()
            self.fallbackFactory = nil
            self.fallbackTimer?.cancel(); self.fallbackTimer = nil
            let pending = self.pendingMessages
            self.pendingMessages.removeAll()
            for (message, closing) in pending where !self.closed { link.send(message, thenClose: closing) }
        }
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link, !self.closed, self.routedLink === link else { return }
            self.onMessage?(message)
        }
        link.onClose = { [weak self, weak link] in
            guard let self, let link, !self.closed, self.routedLink === link else { return }
            self.fallbackTimer?.cancel(); self.fallbackTimer = nil
            let fallback = self.fallbackFactory
            self.fallbackFactory = nil
            if !self.didConnect, let next = fallback?() {
                link.onReady = nil; link.onMessage = nil; link.onClose = nil
                self.startRoute(next)
            } else { self.finish() }
        }
        if fallbackFactory != nil {
            let timer = DispatchWorkItem { [weak self, weak link] in
                guard let self, let link, !self.closed, !self.didConnect, self.routedLink === link else { return }
                link.close()
            }
            fallbackTimer = timer
            DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: timer)
        }
        if link.didConnect { link.onReady?() } else { link.start() }
    }

    private func markConnected() {
        guard !closed, !didConnect else { return }
        didConnect = true
        onReady?()
    }

    init(connection: NWConnection) {
        self.connection = connection
    }

    init(relay: @escaping (Data?, Bool) -> Void) {
        connection = nil
        self.relay = relay
    }

    func receiveRelay(_ data: Data, closing: Bool = false) {
        guard !closed, data.count <= 512 * 1024 else { return }
        if closing { relay = nil }
        if let message = try? JSONDecoder().decode(VisitMessage.self, from: data) { onMessage?(message) }
        if closing { finish() }
    }

    func endRelay() { finish() }

    func start() {
        guard !started, !closed else { return }
        started = true
        if let routedLink { startRoute(routedLink); return }
        guard let connection else { markConnected(); return }
        connection.stateUpdateHandler = { [weak self] state in
            // NWConnection is started on .main: handle readiness before writing or retrying.
            guard let self, !self.closed else { return }
            switch state {
            case .ready: self.markConnected()
            case .waiting: self.close()
            case .failed, .cancelled: self.finish()
            default: break
            }
        }
        connection.start(queue: .main)
        receive()
    }

    func send(_ message: VisitMessage) { send(message, thenClose: false) }

    /// 最后一条消息与关闭标记一起转发，避免带话或告别丢失。
    func send(_ message: VisitMessage, thenClose: Bool) {
        guard !closed else { return }
        if let routedLink {
            if didConnect { routedLink.send(message, thenClose: thenClose) }
            else if pendingMessages.count < 8 { pendingMessages.append((message, thenClose)) }
            else { close() }
            return
        }
        guard let data = message.encodedLine() else { return }
        if let relay {
            relay(data, thenClose)
            if thenClose { finish() }
        } else {
            let text: String?
            switch message {
            case .knock(_, _, let letter, _, _): text = letter
            case .bye(let reply): text = reply
            default: text = nil
            }
            let sender = AccountCombat.shared.uid
            connection?.send(content: data, completion: .contentProcessed { [weak self] error in
                if error == nil, let sender, let text {
                    DispatchQueue.main.async {
                        guard AccountCombat.shared.uid == sender else { return }
                        AccountCombat.shared.recordDirectLetter(text)
                    }
                }
                guard thenClose else { return }
                DispatchQueue.main.async { self?.close() }
            })
        }
    }

    func close() {
        guard !closed else { return }
        fallbackFactory = nil
        fallbackTimer?.cancel(); fallbackTimer = nil
        routedLink?.onClose = nil
        routedLink?.close()
        relay?(nil, true)
        connection?.cancel()
        finish()
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        fallbackFactory = nil
        fallbackTimer?.cancel(); fallbackTimer = nil
        pendingMessages.removeAll()
        routedLink?.onReady = nil; routedLink?.onMessage = nil; routedLink?.onClose = nil
        routedLink = nil
        onReady = nil
        relay = nil
        onMessage = nil
        let handler = onClose
        onClose = nil
        handler?()
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1,
                           maximumLength: 16 * 1024) { [weak self] data, _, isComplete, error in
            DispatchQueue.main.async {
                guard let self, !self.closed else { return }
                if let data, !data.isEmpty {
                    self.buffer.append(data)
                    for message in VisitMessage.drain(&self.buffer) { self.onMessage?(message) }
                }
                if isComplete || error != nil {
                    self.finish()
                } else {
                    self.receive()
                }
            }
        }
    }
}

// MARK: - Visit Network

/// 在局域网里登记自己（Bonjour `_coolcat._tcp`）、发现同事的小猫、收发串门消息。
/// 只在设置里打开「串门」时才运行；第一次运行 macOS 会弹「本地网络」授权
final class VisitNetwork {
    /// 局域网里找到的一位同事
    struct Peer: Equatable {
        /// 对方这次启动的编号
        let id: String
        /// 对方小猫顶在头上的名字
        var name: String
        let endpoint: NWEndpoint?
        /// 已登录的小聚好友，同一设备局域网直连优先。
        var cloudUserID: Int? = nil
        /// 对方的串门协议版本（第 1 版的登记里没写，当 1）
        var version: Int = 1
        /// 对方的门：开着直接去；关门要先敲门（对方够新才等得了敲门）；不合群不能去
        var door: VisitDoorMode = .open
        /// 登记里写着 claw=1（公网好友看小聚同步里的 claw）：认得机械飞爪，抓的是本尊；没写的（旧版本）只能抓个分身
        var clawAware = false
        /// 登记里写着 arena=1：认得约架（八角笼）
        var arenaAware = false
        /// 只有局域网登记过 ring 的客户端能接收围观邀请。
        var ringAware = false
        /// 登记里写着的战斗力（局域网 pw=、公网同步的 power；旧版本没写，nil）
        var power: Int?
        var stamina: Int?

        var canKnock: Bool { door == .closed && version >= VisitService.knockSince }
        var canVisit: Bool { door == .open || canKnock }

        /// 收得了信
        var acceptsLetters: Bool { version >= VisitService.lettersSince }
        /// 带话能附图
        var acceptsLetterImages: Bool { version >= VisitService.letterImagesSince }
        /// 接得了战书：局域网认登记里的 arena=1，公网好友认小聚同步里的 arena（服务器放行战书、对方也认得才有）。
        /// 协议版本号可能和别的分支撞上，所以不看版本号
        var acceptsChallenges: Bool { arenaAware }
    }

    /// 同事列表变了（主线程）
    var onPeersChanged: (([Peer]) -> Void)?
    /// 有同事连进来了（主线程）：调用方接手这条连接
    var onIncoming: ((VisitLink) -> Void)?
    /// 出问题了（没有本地网络权限、端口开不了……）：设置里显示的原因（主线程）
    var onStatusChanged: ((String?) -> Void)?
    private(set) var peers: [Peer] = []
    /// 现在的问题（nil = 一切正常，在找同事）
    private(set) var problem: String? {
        didSet { if problem != oldValue { onStatusChanged?(problem) } }
    }
    /// 这次启动的编号：认出自己，不去串自己的门
    let myID = String(UUID().uuidString.prefix(8))
    let cloud: CloudVisitClient
    private var localPeers: [Peer] = []
    private var enabled = false
    init(cloud: CloudVisitClient = .shared) {
        self.cloud = cloud
        cloud.onPeersChanged = { [weak self] in self?.publishPeers() }
        cloud.onIncoming = { [weak self] link in
            guard let self, self.enabled, let handler = self.onIncoming else { link.close(); return }
            handler(link)
        }
    }
    private func publishPeers() {
        var all = enabled ? localPeers : []
        if enabled && cloud.connected {
            for friend in cloud.friends where friend.online && friend.status == "accepted" {
                if let index = all.firstIndex(where: { $0.id == friend.peer_id }) {
                    // Preserve both routes for the same device; LAN remains first choice.
                    all[index].cloudUserID = friend.id
                    if let stamina = friend.stamina {
                        all[index].power = friend.power.map(CombatPower.clamp)
                        all[index].stamina = Stamina.clamp(stamina)
                    }
                    continue
                }
                let cleanName = CatProfile.cleanName(friend.name)
                let arena = friend.arena ?? false
                all.append(Peer(id: friend.peer_id, name: cleanName.isEmpty ? friend.nickname : cleanName,
                                endpoint: nil, cloudUserID: friend.id, version: friend.version,
                                door: VisitDoorMode(rawValue: friend.door) ?? .closed,
                                clawAware: friend.claw ?? false, arenaAware: arena,
                                power: arena ? friend.power.map(CombatPower.clamp) : nil,
                                stamina: friend.stamina.map(Stamina.clamp)))
            }
        }
        all.sort { $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name }
        guard all != peers else { return }
        peers = all
        onPeersChanged?(peers)
    }
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var advertisedName = ""
    private var advertisedDoor = VisitDoorMode.open
    /// 门变了以后补登记的定时（再变一次就重排）
    private var reannounceWork: [DispatchWorkItem] = []

    var isRunning: Bool { enabled }

    func start(name: String, door: VisitDoorMode) {
        enabled = true
        cloud.configure(enabled: true, peerID: myID, name: name, door: door)
        guard listener == nil else {
            updateAdvertisement(name: name, door: door)
            return
        }
        advertisedName = name
        advertisedDoor = door
        // 上次的监听坏了、搜索还留着：先关掉，不然两个搜索同时往同事列表里写
        browser?.cancel()
        browser = nil
        do {
            let listener = try NWListener(using: .tcp)
            listener.service = makeService(name: name, door: door)
            listener.newConnectionHandler = { [weak self] connection in
                DispatchQueue.main.async {
                    let link = VisitLink(connection: connection)
                    if let onIncoming = self?.onIncoming {
                        onIncoming(link)
                    } else {
                        connection.cancel()
                    }
                }
            }
            listener.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async { self?.listenerChanged(state) }
            }
            listener.start(queue: .main)
            self.listener = listener
        } catch {
            problem = "开不了监听：\(error.localizedDescription)"
            return
        }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: VisitService.type, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            DispatchQueue.main.async { self?.updatePeers(results) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            DispatchQueue.main.async { self?.browserChanged(state) }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    func stop() {
        enabled = false
        cloud.configure(enabled: false, peerID: myID, name: advertisedName, door: advertisedDoor)
        localPeers = []
        cancelReannounce()
        listener?.cancel()
        listener = nil
        browser?.cancel()
        browser = nil
        peers = []
        problem = nil
        onPeersChanged?(peers)
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .failed(let error):
            // 监听坏了：监听和搜索一起放手，关掉再打开串门（或者改个名字）就会整套重来
            listener?.cancel()
            listener = nil
            browser?.cancel()
            browser = nil
            problem = Self.describe(error)
        case .ready:
            if listener != nil, browser != nil { problem = nil }
        default:
            break
        }
    }

    private func browserChanged(_ state: NWBrowser.State) {
        switch state {
        case .failed(let error), .waiting(let error):
            problem = Self.describe(error)
        case .ready:
            problem = nil
        default:
            break
        }
    }

    /// 没有本地网络权限时 Bonjour 报 kDNSServiceErr_PolicyDenied（-65570）
    private static func describe(_ error: NWError) -> String {
        if case .dns(let code) = error, code == -65_570 {
            return "没有「本地网络」权限：在系统设置 → 隐私与安全性 → 本地网络里允许 CoolCat"
        }
        return "局域网暂时用不了：\(error.localizedDescription)"
    }

    /// 改了名字或门的模式：重新登记一下，同事那边的菜单里马上生效
    func updateAdvertisement(name: String, door: VisitDoorMode) {
        cloud.configure(enabled: enabled, peerID: myID, name: name, door: door)
        guard let listener, name != advertisedName || door != advertisedDoor else { return }
        let doorChanged = door != advertisedDoor
        advertisedName = name
        advertisedDoor = door
        listener.service = makeService(name: name, door: door)
        if doorChanged { scheduleReannounce() }
    }

    /// 战斗力变了：重新登记一下（同事菜单里显示的战斗力、胜率跟着变）
    func refreshAdvertisement() {
        guard let listener else { return }
        listener.service = makeService(name: advertisedName, door: advertisedDoor)
    }

    /// 门变了：过几秒再各登记一遍（只是 rev 变了），每次都会重新组播通告，错过第一次的同事也能改过来
    private func scheduleReannounce() {
        cancelReannounce()
        reannounceWork = VisitService.reannounceDelays.map { delay in
            let work = DispatchWorkItem { [weak self] in
                guard let self, let listener = self.listener else { return }
                listener.service = self.makeService(name: self.advertisedName, door: self.advertisedDoor)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
            return work
        }
    }

    private func cancelReannounce() {
        reannounceWork.forEach { $0.cancel() }
        reannounceWork = []
    }

    /// LAN traffic must stay direct even when a system HTTP/SOCKS proxy is enabled.
    static func localParameters() -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.preferNoProxies = true
        return parameters
    }

    /// Prefer the discovered LAN endpoint. Only an accepted, currently online friend can use the relay fallback.
    func connect(to peer: Peer) -> VisitLink {
        if let endpoint = peer.endpoint {
            let direct = VisitLink(connection: NWConnection(to: endpoint, using: Self.localParameters()))
            let link: VisitLink
            if peer.cloudUserID != nil {
                link = VisitLink(primary: direct, fallback: { [weak self] in
                    guard let self, self.enabled, self.cloud.connected,
                          let friend = self.cloud.friends.first(where: {
                              $0.id == peer.cloudUserID && $0.peer_id == peer.id && $0.status == "accepted" && $0.online
                          }) else { return nil }
                    return self.cloud.connect(to: friend.id)
                })
            } else { link = direct }
            link.start()
            return link
        }
        if let user = peer.cloudUserID { return cloud.connect(to: user) }
        preconditionFailure("Missing visit endpoint")
    }

    private func makeService(name: String, door: VisitDoorMode) -> NWListener.Service {
        var txt = NWTXTRecord()
        txt[VisitService.nameKey] = name
        txt[VisitService.idKey] = myID
        txt[VisitService.versionKey] = String(VisitService.protocolVersion)
        txt[VisitService.closedKey] = door.isShut ? "1" : "0"
        txt[VisitService.antisocialKey] = door == .antisocial ? "1" : "0"
        txt[VisitService.revisionKey] = String(Int64(Date().timeIntervalSince1970 * 1000))
        txt[VisitService.clawKey] = "1"
        txt[VisitService.arenaKey] = "1"
        txt[VisitService.ringKey] = "1"
        txt[VisitService.powerKey] = String(MyCombatPower.shared.value)
        return NWListener.Service(name: "CoolCat-\(myID)", type: VisitService.type, domain: nil, txtRecord: txt)
    }

    private func updatePeers(_ results: Set<NWBrowser.Result>) {
        var found: [Peer] = []
        // 同一台电脑同时连着 Wi-Fi 和网线：每张网卡各报一次，各自的缓存不一定一样新，只留 rev 最大的那份
        var newest: [String: (revision: Int64, result: NWBrowser.Result)] = [:]
        for result in results {
            guard case .bonjour(let txt) = result.metadata, let id = txt[VisitService.idKey], id != myID else {
                continue
            }
            let revision = txt[VisitService.revisionKey].flatMap { Int64($0) } ?? 0
            if let kept = newest[id], kept.revision >= revision { continue }
            newest[id] = (revision, result)
        }
        for (id, entry) in newest {
            guard case .bonjour(let txt) = entry.result.metadata else { continue }
            let result = entry.result
            // 名字是局域网里别人登记的：清理、截断，空了就叫「同事的猫」
            let name = CatProfile.cleanName(txt[VisitService.nameKey] ?? "")
            let version = txt[VisitService.versionKey].flatMap { Int($0) } ?? 1
            let door: VisitDoorMode = txt[VisitService.antisocialKey] == "1" ? .antisocial
                : (txt[VisitService.closedKey] == "1" ? .closed : .open)
            found.append(Peer(id: id, name: name.isEmpty ? "同事的猫" : name, endpoint: result.endpoint,
                              version: version, door: door, clawAware: txt[VisitService.clawKey] == "1",
                              arenaAware: txt[VisitService.arenaKey] == "1",
                              ringAware: txt[VisitService.ringKey] == "1",
                              power: txt[VisitService.powerKey].flatMap { Int($0) }.map(CombatPower.clamp)))
        }
        found.sort { $0.name < $1.name }
        localPeers = found
        publishPeers()
    }
}
