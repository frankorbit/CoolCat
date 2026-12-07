import Foundation
import Network

// MARK: - Visit Link

/// 和一位同事之间的一条连接：一行一条 JSON 消息。回调都在主线程
final class VisitLink {
    let connection: NWConnection
    var onMessage: ((VisitMessage) -> Void)?
    /// 断了（对方关了 App、网络断了、我们自己关的）：只回调一次
    var onClose: (() -> Void)?
    /// 连上过：去串门时没连上就断了，说明对方的电脑连不进去（防火墙、网络挡住了）
    private(set) var didConnect = false
    private var buffer = Data()
    private var closed = false

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                DispatchQueue.main.async { self?.didConnect = true }
            // 连不上（对方拒绝、没路可走）：Network 会停在 waiting 等网络变了再重试，串门不等
            case .waiting:
                DispatchQueue.main.async { self?.close() }
            case .failed, .cancelled:
                DispatchQueue.main.async { self?.finish() }
            default:
                break
            }
        }
        connection.start(queue: .main)
        receive()
    }

    func send(_ message: VisitMessage) {
        guard !closed, let data = message.encodedLine() else { return }
        connection.send(content: data, completion: .contentProcessed { _ in })
    }

    /// 发完最后一条再关（比如 bye、recall）
    func send(_ message: VisitMessage, thenClose: Bool) {
        guard !closed, let data = message.encodedLine() else { return }
        connection.send(content: data, completion: .contentProcessed { [weak self] _ in
            guard thenClose else { return }
            DispatchQueue.main.async { self?.close() }
        })
    }

    func close() {
        guard !closed else { return }
        connection.cancel()
        finish()
    }

    private func finish() {
        guard !closed else { return }
        closed = true
        onMessage = nil
        let handler = onClose
        onClose = nil
        handler?()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1,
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
        let endpoint: NWEndpoint
        /// 对方的串门协议版本（第 1 版的登记里没写，当 1）
        var version: Int = 1
        /// 对方的门：开着直接去；关门要先敲门（对方够新才等得了敲门）；不合群不能去
        var door: VisitDoorMode = .open
        /// 登记里写着 claw=1：认得机械飞爪，抓的是本尊；没写的（旧版本）只能抓个分身
        var clawAware = false
        /// 登记里写着 arena=1：认得约架（八角笼）
        var arenaAware = false
        /// 登记里写着 ring=1：认得围观八角笼（收得了 ringside），约架时能开准备时间
        var ringAware = false
        /// 登记里写着的战斗力（pw=；旧版本没写，nil）
        var power: Int?

        var canKnock: Bool { door == .closed && version >= VisitService.knockSince }
        var canVisit: Bool { door == .open || canKnock }

        /// 收得了信
        var acceptsLetters: Bool { version >= VisitService.lettersSince }
        /// 带话能附图
        var acceptsLetterImages: Bool { version >= VisitService.letterImagesSince }
        /// 接得了战书：只认登记里的 arena=1。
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
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var advertisedName = ""
    private var advertisedDoor = VisitDoorMode.open
    /// 门变了以后补登记的定时（再变一次就重排）
    private var reannounceWork: [DispatchWorkItem] = []

    var isRunning: Bool { listener != nil }

    func start(name: String, door: VisitDoorMode) {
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

    /// 连到一位同事（去串门）
    func connect(to peer: Peer) -> VisitLink {
        let link = VisitLink(connection: NWConnection(to: peer.endpoint, using: .tcp))
        link.start()
        return link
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
        guard found != peers else { return }
        peers = found
        onPeersChanged?(peers)
    }
}
