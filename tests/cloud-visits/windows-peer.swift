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
        var knocks = 0, guestClosed = false, hostClosed = false, remove = false, challenged = false
        var cppGrabbed = false, cppFought = false
        a.onIncoming = { link in
            retained.append(link)
            var revocationVisit = false
            link.onMessage = { message in
                switch message {
                case .knock(let profile, _, let letter, _, let image):
                    check(profile.name == "小白", "C++ name decodes in Swift")
                    knocks += 1
                    if knocks == 1 {
                        check(letter == "Windows 来串门" && image?.count == 400000, "C++ letter and large attachment")
                        link.send(.answering)
                    }
                    link.send(.welcome)
                    if knocks > 1 { remove = true; revocationVisit = true }
                case let .challenge(card, from, _):
                    // C++ 下的战书：应战，回 duel 后关
                    check(card.name == "小白" && from == "device-cpp-bobby", "C++ challenge decodes in Swift")
                    challenged = true
                    let mine = CatProfile(name: "阿橘", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none")
                    link.send(.duel(profile: mine, seed: 77, challengerWins: true, injuries: []), thenClose: true)
                case let .grab(card, from):
                    // C++ 放飞爪来抓：回 grabbed，之后等 C++ 那边（主人家）发 fought / bye
                    check(card.name == "小白" && from == "device-cpp-bobby", "C++ grab decodes in Swift")
                    cppGrabbed = true
                    let mine = CatProfile(name: "阿橘", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none")
                    link.send(.grabbed(profile: mine, version: VisitService.protocolVersion))
                case let .fought(won, injuries):
                    check(!won && injuries == ["bump"], "C++ fight after grab"); cppFought = true
                case .enter:
                    link.send(.read); link.send(.happened(event: "fed")); link.send(.fought(won: true, injuries: ["scratch"]))
                    link.send(.bye(reply: "好呀！"), thenClose: true)
                default: break
                }
            }
            link.onClose = { if revocationVisit { hostClosed = true } }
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
        check(a.friends[0].arena == true && a.friends[0].power == 33, "C++ arena capability synced to Swift")
        var dueled = false, arenaClosed = false
        let arena = a.connect(to: a.friends[0].id)
        arena.onMessage = { message in
            guard case let .duel(card, seed, challengerWins, injuries, _) = message else { return }
            check(card.name == "小白" && seed == 99 && !challengerWins && injuries == ["scratch"], "C++ duel decodes in Swift")
            dueled = true
        }
        arena.onClose = { arenaClosed = true }
        arena.send(.challenge(profile: CatProfile(name: "阿橘", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none"),
                              from: "device-swift-alice"))
        wait("C++ answers Swift challenge") { dueled && arenaClosed }
        wait("C++ challenges Swift") { challenged }
        check(a.friends[0].claw == true, "C++ claw capability synced to Swift")
        var clawGrabbed = false, clawClosed = false
        let claw = a.connect(to: a.friends[0].id)
        claw.onMessage = { message in
            guard case let .grabbed(card, version) = message else { return }
            check(card.name == "小白" && version == 8, "C++ grabbed decodes in Swift")
            clawGrabbed = true
            claw.send(.bye(reply: nil), thenClose: true)
        }
        claw.onClose = { clawClosed = true }
        claw.send(.grab(profile: CatProfile(name: "阿橘", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none"),
                        from: "device-swift-alice"))
        wait("C++ lets Swift grab its cat") { clawGrabbed && clawClosed }
        wait("C++ grabs Swift") { cppGrabbed && cppFought }
        wait("C++ second visit ready for revocation") { remove && !a.busy }
        // Let the welcome leave the Swift client's serial outbox before severing the link.
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        a.updateFriend(a.friends[0], action: "remove")
        wait("Swift host closes on friendship removal") { hostClosed && a.friends.isEmpty }
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        a.logout()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        print("PASS: Swift client decoded C++ messages, cross-platform discovery/approval, visit return, arena challenges, claw grabs and revocation")
    }
}
