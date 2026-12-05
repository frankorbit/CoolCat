import AppKit
import QuartzCore

/// Each room is owned by its host. A guest has one link to that host; the host fans
/// out a bounded, ordered snapshot to every member over the existing LAN/cloud link.
final class VisitChat {
    struct Guest {
        let link: VisitLink
        let member: VisitChatMember
        var lastSeen: TimeInterval
        var lastSent: TimeInterval = -.infinity
        var acceptedIDs: [UUID] = []
    }
    var onNotice: ((String) -> Void)?
    var onChange: (() -> Void)?
    var profile: () -> CatProfile = { .mine }
    var clock: () -> TimeInterval = { CACurrentMediaTime() }
    var rendersUI = true
    private(set) var snapshot: VisitChatSnapshot?
    private(set) var guests: [ObjectIdentifier: Guest] = [:]
    private(set) var outgoing: VisitLink?
    private var outgoingName = ""
    private var roomID = UUID()
    private var hostID = UUID()
    private var hostProfile: CatProfile?
    private var entries: [VisitChatEntry] = []
    private var lastReceived: TimeInterval = 0
    private var started: TimeInterval = 0
    private var answering = false
    private var welcomed = false
    private var lastPing: TimeInterval = 0
    private var lastLocalSend: TimeInterval = -.infinity
    private var pending: [UUID: (time: TimeInterval, completion: (String?) -> Void)] = [:]
    private var panel: VisitChatWindow?
    var isActive: Bool { snapshot != nil }
    var isBusy: Bool { isActive || outgoing != nil }
    var isGuest: Bool { outgoing != nil }
    var guestCount: Int { guests.count }

    func host() {
        guard outgoing == nil else { panel?.orderFrontRegardless(); return }
        if hostProfile == nil {
            roomID = UUID(); hostID = UUID(); hostProfile = profile(); entries = []
        }
        publish()
    }

    func join(_ peer: VisitNetwork.Peer, network: VisitNetwork) {
        guard !isBusy, peer.version >= VisitService.chatSince, peer.canVisit else { return }
        beginJoining(network.connect(to: peer), hostName: peer.name)
    }

    func beginJoining(_ link: VisitLink, hostName: String) {
        guard !isBusy else { link.close(); return }
        outgoing = link; outgoingName = hostName; started = clock(); lastReceived = clock()
        answering = false; welcomed = false
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link, self.outgoing === link else { return }
            self.receive(message)
        }
        link.onClose = { [weak self, weak link] in
            guard let self, let link, self.outgoing === link else { return }
            self.end(notice: "与「\(hostName)」的唠嗑连接断开了")
        }
        link.send(.knock(profile: profile(), version: VisitService.protocolVersion, style: VisitService.chatStyle))
        onNotice?("去「\(hostName)」家唠嗑，正在敲门…")
        onChange?()
    }

    func admit(_ link: VisitLink, profile: CatProfile) {
        guard outgoing == nil, guestCount < VisitChatRules.maxMembers - 1 else {
            link.send(.busy(reason: VisitBusyReason.full.rawValue), thenClose: true); return
        }
        guard guests[ObjectIdentifier(link)] == nil else { return }
        if hostProfile == nil { host() }
        let member = VisitChatMember(id: UUID(), profile: profile)
        guests[ObjectIdentifier(link)] = Guest(link: link, member: member, lastSeen: clock())
        appendSystem("\(profile.displayName)来串门了", member: member)
        publish()
    }

    /// Returns true only for links admitted to this room, so legacy visit traffic
    /// continues through VisitCompanion unchanged. A link cannot spoof another pet.
    func handle(_ message: VisitMessage, from link: VisitLink) -> Bool {
        let key = ObjectIdentifier(link)
        guard var guest = guests[key] else { return false }
        guest.lastSeen = clock(); guests[key] = guest
        switch message {
        case .chatSay(let id, let raw):
            if guest.acceptedIDs.contains(id) { publish(); return true }
            guard let text = VisitChatRules.clean(raw) else {
                link.send(.chatRejected(id: id, reason: "请写 1～500 个字")); return true
            }
            guard clock() - guest.lastSent >= VisitChatRules.minimumInterval else {
                link.send(.chatRejected(id: id, reason: "说得太快啦，稍等一下再发")); return true
            }
            // IDs must be unique across the room, including system/host entries.
            guard !entries.contains(where: { $0.id == id }) else {
                link.send(.chatRejected(id: id, reason: "消息编号重复，请重新发送")); return true
            }
            guest.lastSent = clock(); guest.acceptedIDs.append(id)
            guest.acceptedIDs = Array(guest.acceptedIDs.suffix(200)); guests[key] = guest
            append(VisitChatEntry(id: id, authorID: guest.member.id, name: guest.member.profile.displayName,
                                  text: text, date: Date()))
            publish()
        case .chatPing: link.send(.chatPing)
        case .recall: remove(link); link.send(.bye(), thenClose: true)
        default: break
        }
        return true
    }

    func remove(_ link: VisitLink) {
        guard let guest = guests.removeValue(forKey: ObjectIdentifier(link)) else { return }
        appendSystem("\(guest.member.profile.displayName)回家了", member: guest.member)
        publish()
    }

    func send(_ raw: String, completion: @escaping (String?) -> Void) {
        guard let current = snapshot, let text = VisitChatRules.clean(raw) else {
            completion("请写 1～500 个字"); return
        }
        guard clock() - lastLocalSend >= VisitChatRules.minimumInterval else {
            completion("说得太快啦，稍等一下再发"); return
        }
        lastLocalSend = clock()
        let id = UUID()
        if let outgoing {
            pending[id] = (clock(), completion)
            outgoing.send(.chatSay(id: id, text: text))
        } else {
            append(VisitChatEntry(id: id, authorID: current.youID, name: profile().displayName,
                                  text: text, date: Date()))
            publish(); completion(nil)
        }
    }

    private func receive(_ message: VisitMessage) {
        lastReceived = clock()
        switch message {
        case .welcome where !welcomed:
            welcomed = true; started = clock(); outgoing?.send(.enter)
        case .answering where !welcomed:
            answering = true; onNotice?("主人正在决定开不开门，稍等一下…")
        case .chatState(let state) where welcomed:
            guard state.isValid, snapshot == nil || snapshot?.roomID == state.roomID,
                  snapshot == nil || snapshot?.youID == state.youID else {
                end(notice: "唠嗑房间数据异常，已回家"); return
            }
            update(state)
            let delivered = Set(state.entries.map(\.id))
            for id in Array(pending.keys) where delivered.contains(id) {
                pending.removeValue(forKey: id)?.completion(nil)
            }
        case .chatRejected(let id, let reason):
            pending.removeValue(forKey: id)?.completion(String(reason.prefix(120)))
        case .busy(let reason): end(notice: VisitBusyReason.notice(reason, host: outgoingName))
        case .bye: end(notice: "这次唠嗑结束了，小猫回家啦")
        case .chatPing: break
        default: break
        }
    }

    func tick() {
        let now = clock()
        if let outgoing {
            if !isActive && now - started > (answering ? 50 : 12) {
                end(notice: "没有连上唠嗑房间，稍后再试"); return
            }
            if isActive && now - lastReceived > 50 {
                end(notice: "唠嗑连接超时，小猫回家了"); return
            }
            if isActive && now - lastPing >= 10 { lastPing = now; outgoing.send(.chatPing) }
        }
        for guest in Array(guests.values) where now - guest.lastSeen > 50 {
            remove(guest.link); guest.link.close()
        }
        for id in Array(pending.keys) where now - (pending[id]?.time ?? now) > 8 {
            pending.removeValue(forKey: id)?.completion("暂未确认送达，文字已保留；请先查看记录再重试")
        }
    }

    func end(notice: String? = nil) {
        let link = outgoing; outgoing = nil
        link?.onClose = nil; link?.onMessage = nil; link?.send(.recall, thenClose: true)
        let old = Array(guests.values); guests.removeAll()
        for guest in old { guest.link.send(.bye(), thenClose: true) }
        let waits = Array(pending.values); pending.removeAll()
        for wait in waits { wait.completion("唠嗑已结束，文字未发送") }
        hostProfile = nil; snapshot = nil; entries = []; lastPing = 0
        panel?.dismiss(); panel = nil
        onChange?(); if let notice { onNotice?(notice) }
    }

    func applyWindowBehavior() { panel?.applyWindowBehavior() }
    func show() { panel?.orderFrontRegardless() }
    private func append(_ entry: VisitChatEntry) {
        entries.append(entry); entries = Array(entries.suffix(VisitChatRules.maxHistory))
    }
    private func appendSystem(_ text: String, member: VisitChatMember) {
        append(VisitChatEntry(id: UUID(), authorID: member.id, name: member.profile.displayName,
                              text: text, date: Date(), system: true))
    }
    private func publish() {
        guard let hostProfile else { return }
        let members = [VisitChatMember(id: hostID, profile: hostProfile)] + guests.values.map(\.member).sorted { $0.id.uuidString < $1.id.uuidString }
        let local = VisitChatSnapshot(roomID: roomID, hostID: hostID, youID: hostID, members: members, entries: entries)
        update(local)
        for guest in Array(guests.values) {
            guest.link.send(.chatState(VisitChatSnapshot(roomID: roomID, hostID: hostID, youID: guest.member.id,
                                                        members: members, entries: entries)))
        }
    }
    private func update(_ state: VisitChatSnapshot) {
        snapshot = state
        if rendersUI {
            if panel == nil {
                let window = VisitChatWindow()
                window.onSend = { [weak self] text, done in
                    guard let self else { done("唠嗑已结束"); return }
                    self.send(text, completion: done)
                }
                window.onLeave = { [weak self] in self?.end() }
                panel = window
            }
            panel?.update(state)
        }
        onChange?()
    }
}
