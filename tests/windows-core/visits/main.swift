import AppKit

// tests/windows-core/visits 的 Swift 那一半：串门互动的纯逻辑（VisitInteraction / VisitTripLog / VisitNotebook / BrawlFX）
// 跑一组固定的调用，逐行打印结果；C++ 那一半（main.cpp）跑一模一样的调用，run.sh 逐行比。
// 和全部 Sources 一起编（除了 app 入口 main.swift）。

func f(_ value: CGFloat) -> String { String(format: "%.4f", Double(value)) }
func d(_ value: Double) -> String { String(format: "%.4f", value) }
func opt(_ value: CGFloat?) -> String { value.map(f) ?? "nil" }
func opt(_ value: Double?) -> String { value.map(d) ?? "nil" }
func opt(_ value: Int?) -> String { value.map { "\($0)" } ?? "nil" }
func opt(_ value: String?) -> String { value ?? "nil" }
func flag(_ value: Bool) -> String { value ? "1" : "0" }

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

func runVisitsLogic() {
// MARK: - VisitEvent

print("# VisitEvent")
for event in VisitEvent.allCases {
    print(event.rawValue, flag(event.isReaction), event.menuTitle, "|", event.guestNotice(host: "小王"), "|",
          VisitEvent.homecoming(after: event, host: "小王"), "|", d(VisitorReaction.duration(of: event)))
}
print("fromRaw", VisitEvent(rawValue: "feed")?.rawValue ?? "nil", VisitEvent(rawValue: "nope")?.rawValue ?? "nil")

// MARK: - VisitorReaction

print("# VisitorReaction")
for event in VisitEvent.allCases {
    let reaction = VisitorReaction(event: event, start: 10)
    for now in [9.0, 10.0, 10.5, 11.4, 11.8, 13.6, 20.0] {
        print(event.rawValue, d(now), f(reaction.progress(at: now)), flag(reaction.isDone(at: now)))
    }
}
for already in [0.0, 10, 30, 45, 60, 90] {
    print("extraStay", d(already), d(VisitorReaction.extraStay(after: already)))
}

// MARK: - VisitorLeash

print("# VisitorLeash")
var leash = VisitorLeash(stake: CGPoint(x: 500, y: 40), surfaceID: 7, until: 610, unit: 1.25)
print("room", f(leash.room), d(leash.remaining(at: 100)), d(leash.remaining(at: 700)))
var time: CGFloat = -1
while time <= 9 {
    let s = leash.struggle(at: time)
    print("struggle", f(time), f(s.offset), f(s.facing), flag(s.pulling))
    time += 0.25
}
let floor = RoamSurface(id: 0, minX: 0, maxX: 1440, y: 0)
let followCases: [[RoamSurface]] = [
    [RoamSurface(id: 7, minX: 400, maxX: 900, y: 300)],
    [RoamSurface(id: 7, minX: 480, maxX: 560, y: 300)],
    [RoamSurface(id: 7, minX: 510, maxX: 900, y: 300)],
    [RoamSurface(id: 3, minX: 400, maxX: 900, y: 300)],
    []
]
for surfaces in followCases {
    var copy = leash
    copy.follow(surfaces: surfaces, floor: floor)
    print("follow", copy.surfaceID, f(copy.stake.x), f(copy.stake.y))
}
leash.stake = CGPoint(x: 20, y: 0)
leash.follow(surfaces: [], floor: floor)
print("follow-edge", leash.surfaceID, f(leash.stake.x), f(leash.stake.y))
for seconds in [0.0, 0.2, 1, 59.01, 60, 572.3, 600] {
    print("countdown", d(seconds), VisitorLeash.countdown(seconds))
}

// MARK: - VisitorLook

print("# VisitorLook")
func describe(_ look: VisitorLook?) -> String {
    guard let look else { return "nil" }
    let effects = look.effects.map { effect -> String in
        switch effect {
        case .stars(let p): return "stars(\(f(p)))"
        case .anger(let p): return "anger(\(f(p)))"
        case .leash(let offset, let taut): return "leash(\(f(offset)),\(flag(taut)))"
        case .hackles: return "hackles"
        case .tear: return "tear"
        case .victory: return "victory"
        }
    }.joined(separator: ",")
    return "\(look.pose) \(f(look.facing)) \(f(look.offset.x)) \(f(look.offset.y)) \(f(look.phase)) \(f(look.air)) " +
        "\(f(look.shake)) \(f(look.crouch)) \(opt(look.feedAge)) [\(effects)] \(flag(look.hidden))"
}
let tied = VisitorLeash(stake: .zero, surfaceID: 0, until: 600, unit: 1)
for event in [VisitEvent.hit, .bully, .feed, .leash, .unleash] {
    for moment in [0.0, 0.3, 0.5, 0.56, 1.0, 1.4, 2.0, 3.6] {
        for leashed in [false, true] {
            let look = VisitorLook.make(reaction: VisitorReaction(event: event, start: 0), leash: leashed ? tied : nil,
                                        facing: 1, now: moment, time: 0.7)
            print("react", event.rawValue, d(moment), flag(leashed), describe(look))
        }
    }
}
for t in stride(from: 0.0, through: 8.0, by: 0.35) {
    print("leashed", f(CGFloat(t)), describe(VisitorLook.make(reaction: nil, leash: tied, facing: -1, now: 0,
                                                              time: CGFloat(t))))
}
print("none", describe(VisitorLook.make(reaction: nil, leash: nil, facing: 1, now: 0, time: 0)))

// MARK: - VisitMemory

print("# VisitMemory")
var memory = VisitMemory()
memory.record(.hit, host: "alice", name: "阿橘", at: at(0))
memory.record(.feed, host: "bob", name: "煤球", at: at(10))
memory.record(.feed, host: "bob", at: at(20))
memory.record(.bully, host: "carol", at: at(30))
memory.record(.unleash, host: "dave", name: "大黄", at: at(40))
memory.record(.feed, host: "erin", name: "蓝胖", at: at(50))
for _ in 0..<6 { memory.record(.feed, host: "frank", name: "雪球", at: at(60)) }
memory.record(.leash, host: "erin", at: at(70))
let hosts = ["alice", "bob", "carol", "dave", "erin", "frank", "gina"]
for seconds in [0.0, 100, 1800, 3599, 3600, 3640, 3700, 4000] {
    let date = at(seconds)
    print("weights", d(seconds), hosts.map { "\($0)=\(d(memory.weight(for: $0, at: date)))/\(flag(memory.isHolding(grudgeAgainst: $0, at: date)))" }.joined(separator: " "))
    print("badges", hosts.map { "[\(memory.badge(for: $0, at: date))]" }.joined())
    for roll in [0.0, 0.05, 0.2, 0.37, 0.5, 0.66, 0.8, 0.95, 0.999] {
        print("pick", d(roll), opt(memory.pick(from: hosts, at: date, roll: roll)))
    }
    for friend in memory.friends(at: date) {
        print("friend", friend.host, friend.name, opt(friend.grudgeMinutes), friend.fish, d(friend.urge))
    }
    for entry in memory.entries(at: date) { print("entry", entry) }
}
print("pick-empty", opt(VisitMemory().pick(from: [], at: t0, roll: 0.5)))

// MARK: - VisitTripLog

print("# VisitTripLog")
func dumpLog(_ log: VisitTripLog, _ tag: String) {
    print(tag, flag(log.isEmpty), flag(log.gotHurt), log.hits, log.bullies, log.fish, log.leashedAt.map { d($0.timeIntervalSince(t0)) } ?? "nil",
          d(log.leashSpan), opt(log.leashHeld), flag(log.brokeFree), log.fightWon.map(flag) ?? "nil",
          log.injuries.map(\.rawValue).joined(separator: ","))
    for line in log.lines { print("  line", line) }
}
var tripLog = VisitTripLog()
dumpLog(tripLog, "empty")
tripLog.record(.feed, seconds: nil, at: at(0))
dumpLog(tripLog, "fish1")
tripLog.record(.feed, seconds: nil, at: at(1))
tripLog.record(.hit, seconds: nil, at: at(2))
dumpLog(tripLog, "fish2-hit")
tripLog.record(.hit, seconds: nil, at: at(3))
tripLog.record(.bully, seconds: nil, at: at(4))
tripLog.record(.leash, seconds: 42, at: at(5))
dumpLog(tripLog, "leash42")
tripLog.record(.unleash, seconds: nil, at: at(20))
dumpLog(tripLog, "unleash")
tripLog.record(.unleash, seconds: nil, at: at(200))
dumpLog(tripLog, "unleash-again")
for span in [nil, 0.4, 59.6, 61, 125, 600] as [Double?] {
    var leashLog = VisitTripLog()
    leashLog.record(.leash, seconds: span, at: at(0))
    dumpLog(leashLog, "span")
    var broken = leashLog
    broken.breakFree(at: at(150))
    dumpLog(broken, "broke")
    var finished = leashLog
    finished.finish(at: at(700))
    dumpLog(finished, "finished")
}
var fight = VisitTripLog()
fight.recordFight(won: false, injuries: [.bump, .limp])
dumpLog(fight, "lost")
fight.recordFight(won: false, injuries: [])
dumpLog(fight, "lost-clean")
fight.recordFight(won: true, injuries: [.blackEye])
fight.record(.bully, seconds: nil, at: at(1))
fight.record(.bully, seconds: nil, at: at(2))
dumpLog(fight, "won")
var nothing = VisitTripLog()
nothing.breakFree(at: at(1))
nothing.finish(at: at(2))
dumpLog(nothing, "nothing")
let record = VisitTripRecord(date: at(0), host: "阿橘", lines: fight.lines, gotHurt: fight.gotHurt)
print("summary", record.summary)

// MARK: - VisitNotebook

print("# VisitNotebook")
func visitCat(_ name: String, breed: String = "", coat: CatCoatTheme = .orangeWhite) -> CatProfile {
    CatProfile(name: name, breed: breed, coat: coat.rawValue, eye: EyeColorTheme.warmAmber.rawValue, petID: nil,
               accessory: CatAccessory.none.rawValue)
}
func dumpBook(_ book: VisitNotebook, _ tag: String) {
    print(tag, book.guests.count, book.fightsWon, book.fightsLost)
    for guest in book.recentGuests {
        print("  guest", guest.name, guest.profile.coat, guest.visits, guest.hits, guest.bullies, guest.fish, guest.leashes,
              guest.beaten, guest.beatUs, d(guest.lastSeen.timeIntervalSince(t0)), guest.notes.joined(separator: "/"),
              opt(guest.stamp))
    }
}
var book = VisitNotebook()
book.guestArrived(visitCat("阿橘"), at: at(0))
book.guestArrived(visitCat("阿橘", coat: .siamese), at: at(5))
book.guestArrived(visitCat("", breed: "美短"), at: at(6))
book.guestArrived(visitCat(""), at: at(7))
book.did(.hit, toGuest: "阿橘")
book.did(.hit, toGuest: "阿橘")
book.did(.bully, toGuest: "美短")
book.did(.feed, toGuest: "同事的猫")
book.did(.feed, toGuest: "同事的猫")
book.did(.leash, toGuest: "阿橘")
book.did(.unleash, toGuest: "阿橘")
book.did(.hit, toGuest: "没来过")
book.fought(won: true, guest: "阿橘")
book.fought(won: false, guest: "美短")
book.fought(won: false, guest: "美短")
book.fought(won: true, guest: nil)
book.fought(won: false, guest: "没来过")
dumpBook(book, "book")
print("look", book.look(of: "阿橘")?.coat ?? "nil", book.look(of: "nobody")?.coat ?? "nil")
for index in 0..<12 { book.guestArrived(visitCat("客人\(index)"), at: at(100 + Double(index))) }
dumpBook(book, "evicted")
for count in [-3, 0, 1, 4, 5, 6, 12, 23] {
    let groups = TallyMarks.groups(count)
    print("tally", count, groups.full, groups.strokes)
}

// MARK: - BrawlFX

print("# BrawlFX")
for (seed, duration) in [(UInt64(1), CGFloat(3.0)), (42, 3.0), (7, 2.2), (123_456_789, 4.5)] {
    let brawl = BrawlFX(seed: seed, duration: duration)
    print("brawl", seed, f(duration), brawl.hits.count, brawl.pokes.count)
    for hit in brawl.hits { print("  hit", f(hit.time), f(hit.angle), hit.label, flag(hit.heavy)) }
    for poke in brawl.pokes { print("  poke", f(poke.start), f(poke.angle), poke.fighter) }
    for t in stride(from: 0.0, through: Double(duration), by: 0.13) {
        let time = CGFloat(t)
        let last = brawl.sinceLastHit(time)
        print("  t", f(time), f(brawl.motionTime(time)), flag(brawl.isFrozen(time)), last.map { f($0.since) } ?? "nil",
              last.map { f($0.hit.time) } ?? "nil")
    }
}
for values in [[0], [1, 2], [3, 4, 5], [-1, 7, 9], [100, 2000, 3]] {
    let hash: CGFloat
    switch values.count {
    case 1: hash = SplitMix.hash(values[0])
    case 2: hash = SplitMix.hash(values[0], values[1])
    default: hash = SplitMix.hash(values[0], values[1], values[2])
    }
    print("hash", values.map(String.init).joined(separator: ","), f(hash))
}

// MARK: - 品种名

print("# breedName")
for coat in CatCoatTheme.allCases { print("breed", coat.breedName) }
}

runVisitsLogic()
