import Foundation
import CoreGraphics
struct PetSpec: Codable, Equatable {}
func check(_ value: @autoclosure () -> Bool, _ label: String) { if !value() { fputs("FAIL: \(label)\n", stderr); exit(1) } }
@main struct Interop {
    static func main() {
        let a = CloudVisitClient(baseURL: URL(string: CommandLine.arguments[1])!, persists: false)
        func wait(_ label: String, _ condition: () -> Bool) {
            let end = Date().addingTimeInterval(25)
            while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            if !condition() { print(a.status) }; check(condition(), label)
        }
        a.configure(enabled: true, peerID: "device-swift-alice", name: "阿橘", door: .open)
        var logged = false
        a.login(username: "alice", password: "local-test-password") { logged = $0 }
        wait("Swift login") { logged && a.connected }
        a.setVisibility(.public)
        wait("cross-platform directory") { a.directory.count == 1 && !a.busy }
        var requested = false
        a.requestFriend("bobby") { requested = $0 }
        wait("cross-platform friend approval") { requested && a.friends.first?.online == true }
        var retained: [VisitLink] = []
        var incomingCount = 0, guestClosed = false, hostClosed = false, remove = false
        a.onIncoming = { link in
            retained.append(link); incomingCount += 1
            let first = incomingCount == 1
            link.onMessage = { message in
                switch message {
                case .knock(let profile, _, let letter, _, let image):
                    check(profile.name == "小白", "C++ name decodes in Swift")
                    if first {
                        check(letter == "Windows 来串门" && image?.count == 400000, "C++ letter and large attachment")
                        link.send(.answering)
                    }
                    link.send(.welcome)
                    if !first { remove = true }
                case .enter:
                    link.send(.read); link.send(.happened(event: "fed")); link.send(.fought(won: true, injuries: ["scratch"]))
                    link.send(.bye(reply: "好呀！"), thenClose: true)
                default: break
                }
            }
            if !first { link.onClose = { hostClosed = true } }
            link.start()
        }
        let guest = a.connect(to: a.friends[0].id)
        var received: [String] = []
        guest.onMessage = { message in
            switch message {
            case .answering: received.append("answering")
            case .welcome: received.append("welcome"); guest.send(.enter)
            case .read: received.append("read")
            case .happened(let event, _): check(event == "fed", "C++ action"); received.append("happened")
            case .fought(let won, let injuries): check(won && injuries == ["scratch"], "C++ fight"); received.append("fought")
            case .bye(let reply): check(reply == "好呀！", "C++ final reply"); received.append("bye")
            default: break
            }
        }
        guest.onClose = { guestClosed = true }
        guest.send(.knock(profile: CatProfile(name: "阿橘", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none"), version: 7, letter: "下午一起喝咖啡吗？", image: String(repeating: "a", count: 400000)))
        wait("C++ host final reply") { guestClosed }
        check(received == ["answering", "welcome", "read", "happened", "fought", "bye"], "C++ message ordering")
        wait("C++ second visit ready for revocation") { remove && !a.busy }
        // Let the welcome leave the Swift client's serial outbox before severing the link.
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        a.updateFriend(a.friends[0], action: "remove")
        wait("Swift host closes on friendship removal") { hostClosed && a.friends.isEmpty }
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        a.logout()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        print("PASS: Swift client decoded C++ messages, cross-platform discovery/approval, visit return and revocation")
    }
}
