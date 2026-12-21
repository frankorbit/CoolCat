import Foundation
import Network

// tests/windows-core/visit-companion：替换 Sources/VisitNetwork.swift 的假网络（和真的一样的公开接口，不连网）。
// VisitLink 发出去的消息、关连接都打印出来；对方发来的消息、对方断线由测试调 deliver / remoteClose 模拟。
// send(_:thenClose:) 和真的一样不马上关：测试调 flushLinks() 时才关（相当于消息循环转了一圈、发完了）。

/// 打印一条消息（和 main.cpp 的 describe 一字不差）
func describe(_ message: VisitMessage) -> String {
    func opt(_ value: String?) -> String { value ?? "nil" }
    switch message {
    case let .knock(profile, version, letter, style, image):
        return "knock name=\(profile.displayName) v=\(version.map { "\($0)" } ?? "nil") letter=\(opt(letter))"
            + " style=\(opt(style)) image=\(image.map { "\($0.utf8.count)" } ?? "nil")"
    case .welcome: return "welcome"
    case .answering: return "answering"
    case .busy(let reason): return "busy reason=\(opt(reason))"
    case .enter: return "enter"
    case .recall: return "recall"
    case .read: return "read"
    case let .happened(event, seconds):
        return "happened event=\(event) seconds=\(seconds.map { String(format: "%.1f", $0) } ?? "nil")"
    case let .fought(won, injuries):
        return "fought won=\(won ? "1" : "0") injuries=\(injuries.map { $0.joined(separator: ",") } ?? "nil")"
    case .bye(let reply): return "bye reply=\(opt(reply))"
    case let .grab(_, from): return "grab from=\(opt(from))"
    case let .grabbed(profile, version):
        return "grabbed name=\(profile.displayName) v=\(version.map { "\($0)" } ?? "nil")"
    case let .challenge(profile, from, ring):
        return "challenge name=\(profile.displayName) from=\(opt(from)) ring=\(ring.map { $0 ? "1" : "0" } ?? "nil")"
    case let .duel(profile, seed, challengerWins, _, prep, _):
        return "duel name=\(profile.displayName) seed=\(seed) challengerWins=\(challengerWins ? "1" : "0")"
            + " prep=\(prep.map { String(format: "%.1f", $0) } ?? "nil")"
    case let .ringside(challenger, challenged, chance, prep, _):
        return "ringside challenger=\(challenger.displayName) challenged=\(challenged.displayName)"
            + " chance=\(String(format: "%.1f", chance)) prep=\(String(format: "%.1f", prep))"
    case let .ringResult(seed, challengerWins, _):
        return "ringResult seed=\(seed) challengerWins=\(challengerWins ? "1" : "0")"
    }
}

/// 所有连接（flushLinks 要找 thenClose 的那些）
var allLinks: [VisitLink] = []

func flushLinks() {
    for link in allLinks where link.pendingClose && !link.closed {
        link.close()
    }
}

final class FakeConnection {
    let label: String
    init(label: String) { self.label = label }
    func cancel() { print("cancel \(label)") }
}

final class VisitLink {
    let label: String
    let connection: FakeConnection
    var onMessage: ((VisitMessage) -> Void)?
    var onClose: (() -> Void)?
    private(set) var closed = false
    private(set) var pendingClose = false
    /// 假连接都算连上过（两边一样）
    let didConnect = true
    let usesRelay = false

    init(label: String) {
        self.label = label
        connection = FakeConnection(label: label)
        allLinks.append(self)
    }

    // This suite runs only simulated local links. Public relays have their own isolated PHP tests.
    convenience init(relay: @escaping (Data?, Bool) -> Void) {
        preconditionFailure("Unexpected public connection in a local-only test")
    }
    func receiveRelay(_ data: Data, closing: Bool = false) {
        preconditionFailure("Unexpected public message in a local-only test")
    }
    func endRelay() { close() }

    func start() {}

    func send(_ message: VisitMessage) {
        send(message, thenClose: false)
    }

    func send(_ message: VisitMessage, thenClose: Bool) {
        guard !closed else { return }
        print("send \(label) \(describe(message))\(thenClose ? " +close" : "")")
        if thenClose { pendingClose = true }
    }

    func close() {
        guard !closed else { return }
        print("close \(label)")
        finish()
    }

    func deliver(_ message: VisitMessage) {
        guard !closed else { return }
        onMessage?(message)
    }

    func remoteClose() {
        guard !closed else { return }
        print("remote-close \(label)")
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
}

final class VisitNetwork {
    let cloud = CloudVisitClient(baseURL:URL(string:"http://127.0.0.1")!,persists:false)
    struct Peer: Equatable {
        let id: String
        var name: String
        let endpoint: NWEndpoint
        var version: Int = 1
        var door: VisitDoorMode = .open
        var clawAware = false
        var arenaAware = false
        var ringAware = false
        var power: Int?
        var stamina: Int?
        var cloudUserID: Int?

        var acceptsChallenges: Bool { arenaAware }
        var canKnock: Bool { door == .closed && version >= VisitService.knockSince }
        var canVisit: Bool { door == .open || canKnock }
        var acceptsLetters: Bool { version >= VisitService.lettersSince }
        var acceptsLetterImages: Bool { version >= VisitService.letterImagesSince }
    }

    var onPeersChanged: (([Peer]) -> Void)?
    var onIncoming: ((VisitLink) -> Void)?
    var onStatusChanged: ((String?) -> Void)?
    var peers: [Peer] = []
    var problem: String?
    let myID = "TEST"
    var isRunning = false
    private var connections = 0

    func start(name: String, door: VisitDoorMode) { print("net start \(name) \(door.rawValue)") }
    func stop() { print("net stop") }
    func refreshAdvertisement() { print("net refresh") }
    func updateAdvertisement(name: String, door: VisitDoorMode) {}

    func connect(to peer: Peer) -> VisitLink {
        connections += 1
        return VisitLink(label: "to\(connections)-\(peer.name)")
    }
}
