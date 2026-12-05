import AppKit
import Foundation

if CommandLine.arguments.contains("--chat-tests") {
    func check(_ value: @autoclosure () -> Bool, _ label: String) {
        guard value() else { fputs("FAIL: \(label)\n", stderr); exit(1) }
    }
    var time: TimeInterval = 100
    func profile(_ name: String) -> CatProfile {
        CatProfile(name: name, breed: "小猫", coat: "classicBlack", eye: "green", petID: nil, accessory: "none")
    }
    func client(_ name: String) -> VisitChat {
        let c = VisitChat(); c.rendersUI = false; c.clock = { time }; c.profile = { profile(name) }; return c
    }
    let host = client("房主")
    var pairs: [(VisitLink, VisitLink)] = []
    func join(_ guest: VisitChat) -> (VisitLink, VisitLink) {
        var server: VisitLink!, remote: VisitLink!
        server = VisitLink(relay: { data, closing in
            if let data { remote.receiveRelay(data, closing: closing) } else { remote.endRelay() }
        })
        remote = VisitLink(relay: { data, closing in
            if let data { server.receiveRelay(data, closing: closing) } else { server.endRelay() }
        })
        var card = profile("guest")
        server.onMessage = { message in
            switch message {
            case .knock(let p, let version, _, let style, _):
                check(version == VisitService.protocolVersion && style == VisitService.chatStyle, "chat negotiates current capability")
                card = p; server.send(.welcome)
            case .enter: host.admit(server, profile: card)
            default: _ = host.handle(message, from: server)
            }
        }
        server.onClose = { host.remove(server) }
        server.start(); remote.start(); pairs.append((server, remote))
        guest.beginJoining(remote, hostName: "房主")
        return (server, remote)
    }
    host.host()
    let a = client("甲"), b = client("乙")
    let pairA = join(a); _ = join(b)
    check(host.snapshot?.members.count == 3, "three-party room")
    check(a.snapshot?.members == b.snapshot?.members, "identical member roster on guests")
    check(a.snapshot?.youID != b.snapshot?.youID, "host assigns unique authenticated identities")
    var acknowledgement: String? = "not called"
    a.send("中文消息 👋\n第二行") { acknowledgement = $0 }
    check(acknowledgement == nil, "sender receives acknowledgement")
    check(host.snapshot?.entries.last?.text == "中文消息 👋\n第二行", "text and newlines preserved")
    check(host.snapshot?.entries == b.snapshot?.entries, "message fans out to everyone")
    check(b.snapshot?.entries.last?.authorID == a.snapshot?.youID, "speaker is bound to connection")
    let old = host.snapshot
    pairA.1.send(.chatState(b.snapshot!))
    check(host.snapshot == old, "guest cannot replace room or impersonate host")
    time += 1
    let messageID = UUID()
    pairA.1.send(.chatSay(id: messageID, text: "只出现一次"))
    pairA.1.send(.chatSay(id: messageID, text: "只出现一次"))
    check(host.snapshot!.entries.filter { $0.id == messageID }.count == 1, "duplicate id is idempotent")
    let count = host.snapshot!.entries.count
    pairA.1.send(.chatSay(id: UUID(), text: "too fast"))
    check(host.snapshot!.entries.count == count, "rate limit")
    time += 1
    pairA.1.send(.chatSay(id: UUID(), text: String(repeating: "字", count: 501)))
    check(host.snapshot!.entries.count == count, "oversize text rejected")
    pairA.1.send(.chatSay(id: UUID(), text: "   \n "))
    check(host.snapshot!.entries.count == count, "empty text rejected")
    let c = client("丙"), d = client("丁"), extra = client("超员")
    _ = join(c); _ = join(d); _ = join(extra)
    check(host.guestCount == 4 && !extra.isBusy, "room capacity and rejected guest cleanup")
    check(c.snapshot?.entries.contains(where: { $0.id == messageID }) == true, "new arrival receives shared history")
    b.end()
    check(host.guestCount == 3 && a.snapshot?.members.count == 4, "leaving updates every roster")
    check(host.snapshot?.entries.last?.text == "乙回家了", "departure recorded")
    pairA.0.close()
    check(!a.isActive && host.guestCount == 2, "disconnect returns pet and removes it")
    for index in 0..<120 { time += 1; host.send("消息 \(index)") { check($0 == nil, "host send") } }
    check(host.snapshot?.entries.count == VisitChatRules.maxHistory, "bounded history")
    check(d.snapshot?.entries == host.snapshot?.entries, "broadcast remains ordered")
    let encoded = try! JSONEncoder().encode(VisitMessage.chatState(d.snapshot!))
    check(encoded.count < VisitMessage.maxLineLength, "snapshot within transport budget")
    check((try! JSONDecoder().decode(VisitMessage.self, from: encoded)) == .chatState(d.snapshot!), "wire round-trip")
    time += 60; host.tick()
    check(host.guestCount == 0 && !c.isActive && !d.isActive, "heartbeat timeout cleans members")
    host.end(); check(!host.isBusy, "host shutdown clears room")
    let waiting = client("等待确认")
    let silent = VisitLink(relay: { _, _ in }); silent.start()
    waiting.beginJoining(silent, hostName: "静默房主")
    silent.onMessage?(.welcome)
    let hid = UUID(), gid = UUID()
    let initial = VisitChatSnapshot(roomID: UUID(), hostID: hid, youID: gid,
        members: [VisitChatMember(id: hid, profile: profile("主人")), VisitChatMember(id: gid, profile: profile("访客"))], entries: [])
    silent.onMessage?(.chatState(initial))
    var failure: String?
    waiting.send("保留草稿") { failure = $0 }
    time += 9; waiting.tick()
    check(failure?.contains("文字已保留") == true && waiting.isActive, "unacknowledged send reports failure without discarding room")
    silent.onMessage?(.chatState(VisitChatSnapshot(roomID: initial.roomID, hostID: hid, youID: gid, members: [], entries: [])))
    check(!waiting.isBusy, "invalid snapshot closes safely")
    let oldMessage = Data("{\"knock\":{\"profile\":{\"name\":\"旧猫\"},\"version\":7}}".utf8)
    check((try? JSONDecoder().decode(VisitMessage.self, from: oldMessage)) != nil, "legacy knock still decodes")
    check(VisitChatRules.clean("a\u{0000}b") == "ab", "control characters stripped")
    print("PASS: chat protocol, three-party broadcast, identity, history, join/leave, capacity, dedup, rate limits, disconnect, heartbeat, legacy decode")
    exit(0)
}
