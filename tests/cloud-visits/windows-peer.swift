import Foundation
import CoreGraphics
struct PetSpec: Codable, Equatable {
    var id = "custom-apricot", name = "杏子", style = "bicolor"
    var main = "#FC8712", secondary = "#FFFAE7", accent = "#AB5910", eye = "#AF5711"
}
func check(_ value: @autoclosure () -> Bool, _ label: String) { if !value() { fputs("FAIL: \(label)\n", stderr); exit(1) } }
@main struct Interop {
    static func main() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let stats = AccountCombat(defaults: defaults)
        let a = CloudVisitClient(baseURL: URL(string: CommandLine.arguments[1])!, persists: false, combat: stats)
        func wait(_ label: String, _ condition: () -> Bool) {
            let end = Date().addingTimeInterval(25)
            while !condition() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            if !condition() { print(a.status) }; check(condition(), label)
        }
        a.battleCard = { (CatProfile(name:"阿橘",breed:"大橘",coat:"orange",eye:"amber",petID:"custom-apricot",accessory:"bow",petSpec:PetSpec(),injuries:["scratch"]),false) }
        a.configure(enabled: true, peerID: "device-swift-alice", name: "阿橘", door: .open)
        var logged = false
        a.login(username: "alice", password: "local-test-password") { logged = $0 }
        wait("Swift login") { logged && a.connected }
        check(a.rankedUnavailableReason == nil, "ranked ready after V2 poll")
        check(stats.ready && stats.power == 10 && stats.stamina == 90, "Swift restores same C++ account")
        stats.recordMeal()
        wait("Swift feed ack") { stats.pending.isEmpty }
        check(stats.stamina == 100 && stats.fedToday == 1, "Swift feed once after device change")
        print("PASS: Windows lost response, Mac account restore and feed")
        check(stats.recordPunch(relayed:false) && !stats.recordPunch(relayed:false), "Swift first punch warning only")
        stats.recordDirectLetter("妈妈的 USB 接口，我操作一下！")
        stats.recordDirectLetter("傻 · 逼")
        check(stats.pending.map(\.kind) == ["punch","punch","abuse"], "LAN words and punches")
        stats.spend(.challenged, won: false)
        wait("Swift duel stamina ack") { stats.pending.isEmpty }
        check(stats.power == 10 && stats.stamina == 70, "Swift server duel cost only")
        check(a.battle?.conductPenalty == 24 && a.battle?.conductNotice != nil, "Swift penalty visible")
        a.setVisibility(.public)
        wait("cross-platform directory") { a.directory.count == 1 && !a.busy }
        var requested = false
        a.requestFriend("bobby") { requested = $0 }
        wait("cross-platform friend approval") { requested && a.friends.first?.online == true }
        check(a.friends[0].stamina == 90, "Swift sees C++ account stamina")
        check(a.friends[0].ranked == true, "C++ ranked capability")
        var invitation: BattleTicket?
        a.battleCommand(["op":"challenge","peer":a.friends[0].id]) { result in
            invitation = try? JSONDecoder().decode(BattleResponse.self,from:result.get()).match
        }
        wait("server invitation") { invitation != nil }
        check(invitation!.odds < 5000, "higher penalty reduces public odds")
        wait("C++ accepted") { a.battle?.last == invitation?.id }
        var ticket: BattleTicket?
        a.battleCommand(["op":"read","id":invitation!.id]) { result in
            ticket = try? JSONDecoder().decode(BattleResponse.self,from:result.get()).match
        }
        wait("official report") { ticket?.report != nil }
        check(ticket!.fighters[1].style == -1 && (0...3).contains(ticket!.fighters[0].style), "private random styles")
        check(ticket!.fighters.map(\.stamina) == [70, 90], "ranked uses both synced stamina values")
        check(stats.stamina == (ticket!.report!.winner == 0 ? 50 : 40), "ranked charged once")
        let cards = ticket!.fighters.map(\.card)
        check(cards[0].petSpec?.id == "custom-apricot" && cards[0].accessory == "bow", "Swift outfit snapshot")
        check(cards[1].petID == "siamese-v2" && cards[1].siameseSanta == true, "C++ Santa appearance")
        let script = ArenaScript(report:ticket!.report!)!
        var fingerprint = "official " + ticket!.id
        for e in ticket!.report!.events {
            for part in e.parts {
                let t = script.playbackTime(Double(part.ms)/1000 + 7.1 + 1e-8)
                let hp = [script.health(of:.challenger,at:t),script.health(of:.challenged,at:t)].map { Int($0) }
                fingerprint += " \(part.ms)-\(hp[0])-\(hp[1])"
                if part.ms == e.contactMs { check(hp == e.hp, "Swift server HP at contact") }
            }
        }
        print(fingerprint + " end-\(Int((script.playbackDuration*1000).rounded()))")
        wait("Windows garage is online") { (a.breaker?["friends"] as? [[String:Any]])?.first?["id"] as? Int == a.friends[0].id }
        let car = try! JSONSerialization.jsonObject(with: Data(#"{"hull":"courier","kit":[{"k":"tire","x":-72,"y":36,"a":0},{"k":"tire","x":64,"y":36,"a":0},{"k":"saw","x":89,"y":20,"a":0},{"k":"axe","x":57,"y":-28,"a":-7},{"k":"pin","x":49,"y":3,"a":0}]}"#.utf8))
        var sentRace = false
        a.battleCommand(["op":"breaker","action":"invite","peer":a.friends[0].id,"car":car]) { result in
            sentRace = (try? result.get()) != nil
        }
        wait("Windows accepts garage invitation") {
            let m = (a.breaker?["matches"] as? [[String:Any]])?.first
            return sentRace && m?["phase"] as? String == "carOpen" && m?["mine"] as? Int == 0
        }
        check(a.battle?.matches.allSatisfy { $0.phase != "carOpen" } == true, "car not in octagon")
        print("PASS: Swift and Windows share a Breaker room after the octagon")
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
        check(a.friends[0].arena == true && a.friends[0].power == 10, "C++ arena capability synced to Swift")
        var dueled = false, arenaClosed = false
        let arena = a.connect(to: a.friends[0].id)
        arena.onMessage = { message in
            guard case let .duel(card, seed, challengerWins, injuries, _, _) = message else { return }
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
