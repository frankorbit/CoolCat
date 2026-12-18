import Foundation
import CoreGraphics
struct PetSpec: Codable, Equatable {}
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { fputs("FAIL: \(message)\n", stderr); exit(1) }
}
func wait(_ label: String, seconds: Double = 12, until condition: () -> Bool) {
    let end = Date().addingTimeInterval(seconds)
    while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    if !condition() { print("DEBUG:", a.status, b.status, "guestClosed", closed, "hostClosed", incomingClosed, "aFriends", a.friends.count, "bFriends", b.friends.count) }
    check(condition(), label)
}
let clockSample = Date(timeIntervalSince1970: 3600)
func delay(_ header: String?, _ body: String) -> Int {
    Int(CloudVisitClient.cooldown(header, text: body, now: clockSample).timeIntervalSince(clockSample))
}
check(delay("17", "busy")==17 && delay(nil, "busy")==60, "edge retry delay")
check(delay("Thu, 01 Jan 1970 01:00:45 GMT", "busy")==45, "HTTP date retry delay")
check(delay(nil, "error code: 1027")==82800 && delay("5", "<title>Error 1027</title>")==82800,
      "Workers quota waits for UTC midnight")
check(delay("33", "error code: 10270")==33, "unrelated status")
let base = URL(string: CommandLine.arguments[1])!
let a = CloudVisitClient(baseURL: base, persists: false)
let b = CloudVisitClient(baseURL: base, persists: false)
// 邀请码来自本次临时服务端。手动连接已有测试服务时仍可只传 URL。
if CommandLine.arguments.count > 2 {
    let invite = try String(contentsOfFile: CommandLine.arguments[2], encoding: .utf8)
    let signup = CloudVisitClient(baseURL: base, persists: false)
    func register(_ code: String, username: String = " Cool_Cat ") -> CloudVisitClient.RegistrationResult {
        var outcome: CloudVisitClient.RegistrationResult?
        signup.register(username: username, nickname: " 小聚新朋友 ", password: " local-test-password ", invitation: code) {
            outcome = $0
        }
        wait("signup") { outcome != nil }
        check(!signup.busy, "signup releases busy state")
        return outcome!
    }
    check(register(invite, username: "a!") == .rejected && !signup.loggedIn, "invalid account")
    check(register("invalid") == .rejected && signup.status.contains("邀请码"), "invalid invitation")
    check(register(invite, username: "alice") == .rejected && !signup.loggedIn, "duplicate account")
    check(register(" " + invite + " ") == .signedIn, signup.status)
    wait("new account sync") { signup.connected }
    check(signup.loggedIn && signup.user?.username == "cool_cat" && signup.user?.nickname == "小聚新朋友",
          "registration normalizes name and logs in")
    check(signup.visibility == .private && signup.friends.isEmpty, "new account defaults to private")
    signup.logout()
    print("PASS: native registration, validation, duplicate account, automatic login and sync")
}
for (client, name) in [(a, "alice"), (b, "bobby")] {
    client.configure(enabled: true, peerID: "device-" + name, name: name, door: .open)
    var done = false, ok = false
    check(client.rankedUnavailableReason == "请到「设置 → 公网社交」登录小聚账号", "ranked signed out")
    client.login(username: name, password: "local-test-password") {
        ok = $0; done = true
        check(client.rankedUnavailableReason == "暂未连上小聚，正在自动重试…", "ranked awaiting first poll")
    }
    wait("login \(name)") { done }
    check(ok, client.status)
}
wait("connected") { a.connected && b.connected }
check(a.rankedUnavailableReason == "已连接小聚，服务器暂未返回正式赛数据", "connected without battle")
print("PASS: Swift ranked menu distinguishes signed out, connecting and missing battle")
if let friend = a.friends.first {
    a.updateFriend(friend, action: "remove")
    wait("reset fixtures") { a.friends.isEmpty && b.friends.isEmpty }
}
check(a.visibility == .private && a.directory.isEmpty, "private by default")
a.setVisibility(.public); b.setVisibility(.public)
wait("public discovery") { a.visibility == .public && b.visibility == .public && a.directory.count == 1 && b.directory.count == 1 && !a.busy && !b.busy }
b.setVisibility(.private)
wait("private user hidden") { a.directory.isEmpty && b.directory.isEmpty && b.visibility == .private && !b.busy }
b.setVisibility(.public)
wait("public restored") { a.directory.count == 1 && !b.busy }
print("PASS: account visibility sync, public directory, immediate private exclusion")
var requested = false
a.requestFriend("bobby") { requested = $0 }
wait("request") { requested && !b.friends.isEmpty }
check(!a.friends.contains(where: { $0.online }), "pending friends hidden")
b.updateFriend(b.friends[0], action: "accept")
wait("accepted online") { a.friends.contains(where: { $0.online }) && b.friends.contains(where: { $0.online }) }
var host: VisitLink?
var guest: VisitLink?
var received: [String] = []
var closed = false
b.onIncoming = { link in
    host = link
    link.onMessage = { message in
        switch message {
        case .knock(let profile, _, let letter, _, let image):
            check(profile.name == "阿橘", "profile survives relay")
            check(letter == "下午一起喝咖啡吗？", "Chinese letter survives relay")
            check(image?.count == 400000, "large attachment survives relay")
            received.append("knock")
            link.send(.welcome)
        case .enter:
            received.append("enter")
            link.send(.read)
            link.send(.happened(event: "fed"))
            link.send(.bye(reply: "好呀！"), thenClose: true)
        default: break
        }
    }
    link.start()
}
guest = a.connect(to: a.friends[0].id)
guest!.onMessage = { message in
    switch message {
    case .welcome: received.append("welcome"); guest!.send(.enter)
    case .read: received.append("read")
    case .happened: received.append("happened")
    case .bye(let reply): check(reply == "好呀！", "final payload before close"); received.append("bye"); guest!.close()
    default: break
    }
}
guest!.onClose = { closed = true }
let profile = CatProfile(name: "阿橘", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none")
guest!.send(.knock(profile: profile, version: VisitService.protocolVersion, letter: "下午一起喝咖啡吗？", image: String(repeating: "a", count: 400000)))
wait("bidirectional visit", seconds: 20) { closed }
check(received == ["knock", "welcome", "enter", "read", "happened", "bye"], "message ordering: \(received)")
print("PASS: two Swift clients, friend approval, 400 KB attachment, bidirectional visit, final reply before close")
// 约架：两边都自报认得八角笼；战书能开新连接，duel 回完即关
check(a.friends[0].arena == true && b.friends[0].arena == true, "arena capability synced")
check(a.friends[0].power == MyCombatPower.shared.value, "power synced: \(String(describing: a.friends[0].power))")
var challenged = false, dueled = false
closed = false
b.onIncoming = { link in
    host = link
    link.onMessage = { message in
        guard case .challenge(let card, let from, _) = message else { return }
        check(card.name == "阿橘" && from == "device-alice", "challenge card survives relay")
        challenged = true
        link.send(.duel(profile: card, seed: 4242, challengerWins: false, injuries: ["scratch"]), thenClose: true)
    }
    link.start()
}
guest = a.connect(to: a.friends[0].id)
guest!.onMessage = { message in
    guard case let .duel(_, seed, challengerWins, injuries, _, _) = message else { return }
    check(seed == 4242 && !challengerWins && injuries == ["scratch"], "duel survives relay")
    dueled = true
}
guest!.onClose = { closed = true }
guest!.send(.challenge(profile: profile, from: "device-alice"))
wait("challenge relay", seconds: 20) { challenged && dueled && closed }
print("PASS: arena challenge opens a relay link, duel reply closes it")
// 机械飞爪：grab 开新连接，被抓的一方回 grabbed，之后抓的一方当主人家（fought / bye）
check(a.friends[0].claw == true && b.friends[0].claw == true, "claw capability synced")
var grabbed = false, foughtAfterGrab = false
closed = false
b.onIncoming = { link in
    host = link
    link.onMessage = { message in
        switch message {
        case let .grab(card, from):
            check(card.name == "阿橘" && from == "device-alice", "grab card survives relay")
            link.send(.grabbed(profile: card, version: VisitService.protocolVersion))
        case let .fought(won, injuries):
            check(!won && injuries == ["bump"], "fight result after grab survives relay")
            foughtAfterGrab = true
        default: break
        }
    }
    link.onClose = { closed = true }
    link.start()
}
guest = a.connect(to: a.friends[0].id)
guest!.onMessage = { message in
    guard case let .grabbed(card, version) = message else { return }
    check(card.name == "阿橘" && version == VisitService.protocolVersion, "grabbed survives relay")
    grabbed = true
    guest!.send(.fought(won: false, injuries: ["bump"]))
    guest!.send(.bye(reply: nil), thenClose: true)
}
guest!.send(.grab(profile: profile, from: "device-alice"))
wait("claw relay", seconds: 20) { grabbed && foughtAfterGrab && closed }
print("PASS: claw grab opens a relay link, grabbed hands the cat over, fight and bye follow")
// Revoke an active visit; both ends must close without delivering further messages.
var incomingClosed = false
b.onIncoming = { link in
    host = link; link.onMessage = { _ in link.send(.welcome) }
    link.onClose = { incomingClosed = true }; link.start()
}
closed = false; var welcomed = false
guest = a.connect(to: a.friends[0].id)
guest!.onClose = { closed = true }
guest!.onMessage = { if case .welcome = $0 { welcomed = true } }
guest!.send(.knock(profile: profile))
wait("second visit") { welcomed }
b.updateFriend(b.friends[0], action: "remove")
wait("revocation closes both clients") { closed && incomingClosed && a.friends.isEmpty }
print("PASS: removing friendship immediately terminates both transports")
a.logout(); b.logout()
RunLoop.main.run(until: Date().addingTimeInterval(0.3))
