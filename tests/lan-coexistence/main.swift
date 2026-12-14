import Foundation
import Network
import CoreGraphics
struct PetSpec: Codable, Equatable {}
func check(_ ok: @autoclosure () -> Bool, _ label: String) { if !ok() { fputs("FAIL: \(label)\n", stderr); exit(1) } }
func wait(_ label: String, seconds: Double = 15, _ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(seconds)
    while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    check(condition(), label)
}
let base = URL(string: CommandLine.arguments[1])!
let ca = CloudVisitClient(baseURL: base, persists: false)
let cb = CloudVisitClient(baseURL: base, persists: false)
let a = VisitNetwork(cloud: ca), b = VisitNetwork(cloud: cb)
a.start(name: "局域网测试甲", door: .open); b.start(name: "局域网测试乙", door: .open)
defer { a.stop(); b.stop(); ca.logout(); cb.logout() }
var host: VisitLink?
b.onIncoming = { link in
    host = link
    link.onMessage = { message in
        switch message {
        case .knock(let profile, _, let letter, _, _):
            check(profile.name == "联调小猫" && letter == "局域网联调", "LAN profile and letter")
            link.send(.welcome)
        case .enter:
            link.send(.read); link.send(.bye(reply: "局域网收到"), thenClose: true)
        default: break
        }
    }
    link.start()
}
func visit(_ phase: String, override: VisitNetwork.Peer? = nil) {
    wait("Bonjour discovers before \(phase)") { a.peers.contains { $0.id == b.myID } }
    let peer = override ?? a.peers.first { $0.id == b.myID }!
    check(peer.endpoint != nil, "LAN route preserved \(phase)")
    check(a.peers.filter { $0.id == b.myID }.count == 1, "no duplicate peer \(phase)")
    let link = a.connect(to: peer)
    var messages: [String] = [], closed = false
    link.onMessage = { message in
        switch message {
        case .welcome: messages.append("welcome"); link.send(.enter)
        case .read: messages.append("read")
        case .bye(let reply): check(reply == "局域网收到", "LAN final reply"); messages.append("bye")
        default: break
        }
    }
    link.onClose = { closed = true }
    link.send(.knock(profile: CatProfile(name: "联调小猫", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none"), version: 7, letter: "局域网联调"))
    wait("LAN transport completes \(phase)") { closed }
    check(messages == ["welcome", "read", "bye"], "LAN ordering \(phase): \(messages)")
    print("PASS:", phase, override == nil ? "Bonjour + direct TCP + letter/reply" : "refused TCP + relay + letter/reply")
}
visit("未登录公网")
var loginA = false, loginB = false
ca.login(username: "alice", password: "local-test-password") { loginA = $0 }
cb.login(username: "bobby", password: "local-test-password") { loginB = $0 }
wait("test cloud accounts connected") { loginA && loginB && ca.connected && cb.connected }
visit("已登录公网、非好友")
var requested = false
ca.requestFriend("bobby") { requested = $0 }
wait("friend request") { requested && !cb.friends.isEmpty && !cb.busy }
cb.updateFriend(cb.friends[0], action: "accept")
wait("cloud friend connected") { ca.friends.first?.online == true && !cb.busy }
visit("已登录公网、同一同伴也是公网好友")
let dual = a.peers.first { $0.id == b.myID }!
check(dual.cloudUserID == ca.friends[0].id, "both routes retained")
var relayArrivals = 0
cb.onIncoming = { link in relayArrivals += 1; b.onIncoming?(link) }
// Obtain a loopback port, then close its listener to force a real TCP refusal.
let deadListener = try NWListener(using: .tcp)
var deadPort: NWEndpoint.Port?, cancelled = false
deadListener.newConnectionHandler = { $0.cancel() }
deadListener.stateUpdateHandler = { state in
    if case .ready = state { deadPort = deadListener.port }
    if case .cancelled = state { cancelled = true }
}
deadListener.start(queue: .main)
wait("temporary port ready") { deadPort != nil }
deadListener.cancel()
wait("temporary port closed") { cancelled }
let refusedEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: deadPort!)
let refusedPeer = VisitNetwork.Peer(id: b.myID, name: dual.name, endpoint: refusedEndpoint,
    cloudUserID: dual.cloudUserID, version: dual.version, door: dual.door)
visit("TCP 拒绝后经公网回退", override: refusedPeer)
check(relayArrivals == 1, "one relay arrival; no duplicate knock")
// A host that accepted TCP but does not answer must never receive a second visit over cloud.
let stalledListener = try NWListener(using: .tcp)
var stalledPort: NWEndpoint.Port?, stalledConnections: [NWConnection] = []
stalledListener.stateUpdateHandler = { state in if case .ready = state { stalledPort = stalledListener.port } }
stalledListener.newConnectionHandler = { connection in stalledConnections.append(connection); connection.start(queue: .main) }
stalledListener.start(queue: .main)
wait("stalled listener ready") { stalledPort != nil }
let stalledPeer = VisitNetwork.Peer(id: b.myID, name: dual.name,
    endpoint: .hostPort(host: "127.0.0.1", port: stalledPort!), cloudUserID: dual.cloudUserID, version: 7)
let stalledLink = a.connect(to: stalledPeer)
stalledLink.send(.knock(profile: CatProfile(name: "不重复测试", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none")))
wait("TCP actually established") { stalledLink.didConnect }
RunLoop.main.run(until: Date().addingTimeInterval(2.5))
check(relayArrivals == 1, "established TCP never replays through relay")
stalledLink.close(); stalledConnections.forEach { $0.cancel() }; stalledListener.cancel()
// Explicit cancellation before connection completion must not start a relay visit.
let aborted = a.connect(to: refusedPeer)
aborted.send(.knock(profile: CatProfile(name: "取消测试", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none")))
aborted.close()
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
check(relayArrivals == 1, "user cancellation never falls back")
print("PASS: refused LAN falls back once; established TCP and cancelled visits never replay")
ca.setVisibility(.public); cb.setVisibility(.public)
wait("public visibility") { ca.visibility == .public && cb.visibility == .public && !ca.busy && !cb.busy }
visit("公开模式")
ca.setVisibility(.private)
wait("private visibility") { ca.visibility == .private && !ca.busy }
visit("私密仅好友模式")
ca.updateFriend(ca.friends[0], action: "remove")
wait("friend removed") { ca.friends.isEmpty && cb.friends.isEmpty && !ca.busy }
visit("解除公网好友后局域网独立保留")
let stale = a.connect(to: refusedPeer)
var staleClosed = false
stale.onClose = { staleClosed = true }
stale.send(.knock(profile: CatProfile(name: "撤销测试", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none")))
wait("stale friendship cannot use fallback") { staleClosed }
check(!stale.didConnect && relayArrivals == 1, "revoked friends cannot start relay from stale peer")
var plain = refusedPeer; plain.cloudUserID = nil
let nonFriend = a.connect(to: plain)
var plainClosed = false
nonFriend.onClose = { plainClosed = true }
wait("unreachable LAN-only peer closes") { plainClosed }
check(!nonFriend.didConnect && relayArrivals == 1, "LAN-only peers never require or use cloud friendship")
print("PASS: revoked/absent friendships cannot use relay fallback")
ca.logout(); cb.logout()
visit("退出公网后")
print("PASS: macOS LAN/cloud coexistence and fallback regression scenarios")
