import AppKit

// One role per process, separate caches. Only the real newline-delimited protocol
// and the temporary PHP catalogue are shared. No matchmaking or player stats.
let args = CommandLine.arguments
let mode = args[1], id = SiamesePet.id
let remote = args[2] == "-" ? nil : URL(string: args[2])!
let output = URL(fileURLWithPath: args[3], isDirectory: true)
let directory = URL(fileURLWithPath: args[4], isDirectory: true)
let bundle = mode == "bundle" ? URL(fileURLWithPath: "Resources/ArenaPacks") : nil
let library = ArenaLibrary(store: VisitPackStore(remote: remote, bundled: bundle, directory: directory, kind: .arena))
let example = ArenaPreview.siameseMatch()
let hero = example.localCard!, other = example.opponent
let script = example.script
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
var received = [VisitPack?]()
let baseRevision = Int(ProcessInfo.processInfo.environment["COOLCAT_TEST_PACK_REVISION"] ?? "2")!
var locked: ArenaPlayback?
library.load(id) {
    received.append($0)
    if mode == "upgrade" && received.count == 1 { locked = ArenaPlayback(host: example, library: library) }
}
let limit = Date().addingTimeInterval(40)
let expected = mode == "upgrade" ? 2 : 1
while received.count < expected && Date() < limit {
    RunLoop.current.run(until: Date().addingTimeInterval(0.02))
}
precondition(received.count == expected, "timeout " + mode)
let playback = ArenaPlayback(host: example, library: library)
let plan = playback.plan
let pack = received.last!
let duel = output.appendingPathComponent("duel.json")
let ring = output.appendingPathComponent("ring.json")
func read(_ file: URL) throws -> ArenaSkillPlan {
    var data = try Data(contentsOf: file)
    let msg = VisitMessage.drain(&data)
    precondition(data.isEmpty && msg.count == 1)
    switch msg[0] {
    case let .duel(card, seed, winner, _, _, skills):
        precondition(card == other && seed == script.seed && winner == script.challengerWins)
        return skills!
    case let .ringResult(seed, winner, skills):
        precondition(seed == script.seed && winner == script.challengerWins)
        return skills!
    default: fatalError()
    }
}
func playback(_ time: Double) -> Double {
    time < ArenaScript.faceOffEnd ? 7.7 : time + ArenaScript.openingEnd - ArenaScript.faceOffEnd
}
func save(_ match: ArenaMatch, _ t: Double, _ name: String, unit: CGFloat = 1) {
    autoreleasepool {
        let image = ArenaPreview.renderFrame(match, time: t, unit: unit)!
        let file = output.appendingPathComponent(name + ".png")
        try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: file)
    }
}

if ["missing", "invalid", "mismatch"].contains(mode) {
    if mode != "mismatch" { precondition(pack == nil) }
    let wire = try read(duel)
    let fallback = ArenaPlayback(receiving: wire, library: library)
    var match = example
    match.playback = fallback
    precondition(!fallback.resolve(match, time: ArenaScript.introEnd))
    precondition(SiameseArena(match, packs: fallback.packs).cues.isEmpty)
    precondition(match.script.winner == script.winner && match.script.strikes == script.strikes)
    save(match, playback(3.9), "fallback")
} else if ["upgrade", "offline"].contains(mode) {
    precondition(pack?.entry.revision == baseRevision + 1 && pack?.skills.count == 6)
    precondition(plan.casts[1].id == "meteor" && plan.casts[1].damageWeight == 170)
    precondition(pack?.skills[1].sound() != nil)
    let adjusted = plan.healthScript(script)
    precondition(adjusted.strikes != script.strikes && adjusted.winner == script.winner)
    for side: ArenaScript.Side in [.challenger, .challenged] {
        precondition(adjusted.health(of: side, at: 17) == script.health(of: side, at: 17))
    }
    if let locked {
        precondition(locked.plan.casts[1].id == "claws" && locked.packs[id]?.entry.revision == baseRevision)
        precondition(!locked.resolve(example, time: 7))
        var updated = example
        updated.playback = playback
        save(updated, playback(Double(plan.casts[1].hitMS) / 1000), "revision-\(baseRevision + 1)")
    }
} else {
    precondition(pack?.entry.revision == baseRevision)
    precondition(plan.casts.map(\.id) == ["dodge", "claws", "moon", "counter", "finale"])
    var match = example
    if mode == "host" {
        // Challenged side sees the same cat on the right.
        match = ArenaMatch(script: script, mySide: .challenged, myName: other.displayName, opponent: hero,
                           myPower: example.theirPower, theirPower: example.myPower, localCard: other)
        match.playback = ArenaPlayback(host: match, library: library)
        precondition(match.playback!.plan == plan)
        try VisitMessage.duel(profile: other, seed: script.seed, challengerWins: true,
                              skills: plan).encodedLine()!.write(to: duel)
        try VisitMessage.ringResult(seed: script.seed, challengerWins: true, skills: plan).encodedLine()!.write(to: ring)
        let invitation = VisitMessage.ringside(challenger: hero, challenged: other, chance: 0.6, prep: 10,
                                                resources: plan.resources)
        try invitation.encodedLine()!.write(to: output.appendingPathComponent("invite.json"))
        precondition(!String(decoding: invitation.encodedLine()!, as: UTF8.self).contains("skills"))
    } else {
        let wire = try read(mode == "watch" ? ring : duel)
        precondition(wire == plan)
        if mode == "watch" {
            match.localCard = nil
            match.leftCat = hero
        }
        var prelude: ArenaPlayback?
        if mode == "watch" {
            var bytes = try Data(contentsOf: output.appendingPathComponent("invite.json"))
            guard case let .ringside(_, _, _, _, refs)? = VisitMessage.drain(&bytes).first else { fatalError() }
            prelude = ArenaPlayback(receiving: .init(resources: refs!, casts: []), library: library, prelude: true)
            precondition(prelude!.resolve(match, time: 0))
        }
        match.playback = ArenaPlayback(receiving: wire, library: library, previous: prelude)
        precondition(match.playback!.resolve(match, time: 3.4))
        let tampered = ArenaSkillPlan(resources: wire.resources, casts: Array(wire.casts.dropLast()))
        let reject = ArenaPlayback(receiving: tampered, library: library)
        precondition(!reject.resolve(match, time: 0) && reject.packs.isEmpty)
    }
    let timeline = SiameseArena(match, packs: match.playback!.packs)
    precondition(timeline.cues.map(\.hit) == SiameseArena(example).cues.map(\.hit))
    for (i, cue) in timeline.cues.enumerated() {
        precondition(cue.clip?.id == plan.casts[i].id)
        guard let clip = cue.clip, let pack, let rows = clip.anchors else { fatalError("missing landmarks") }
        precondition(rows.count == pack.count(clip.front))
        var dressed = match
        var fighter = hero
        fighter.siameseSanta = true
        fighter.injuries = ["limp", "tornEar", "bodyWound"]
        fighter.accessory = CatAccessory.scarf.rawValue
        if mode == "host" {
            dressed = ArenaMatch(script: script, mySide: match.mySide, myName: match.myName,
                                 opponent: fighter, myPower: match.myPower, theirPower: match.theirPower,
                                 localCard: other, playback: match.playback)
        }
        else if mode == "watch" { dressed.leftCat = fighter }
        else { dressed.localCard = fighter }
        let original = ArenaPreview.renderFrame(match, time: playback(cue.hit))!.dataProvider!.data! as Data
        let frame = ArenaPreview.renderFrame(dressed, time: playback(cue.hit))!.dataProvider!.data! as Data
        precondition(original != frame, "lost gear for \(clip.id) in \(mode)")
        save(dressed, playback(cue.hit), "\(mode)-gear-\(i)")
        let t = cue.hit + (i == 4 ? 0.17 : 0.012)
        save(match, playback(t), "\(mode)-\(i)", unit: mode == "watch" ? 0.65 : 1)
    }
    if mode == "guest" {
        for seed in 0..<128 {
            for winner in [false, true] {
                let timed = ArenaScript(seed: seed, challengerWins: winner, prep: 10)
                for (a,b) in [(hero,other), (other,hero), (hero,hero)] {
                    let one = ArenaMatch(script: timed, mySide: .challenger, myName: a.name, opponent: b,
                                         myPower: (1,1), theirPower: (1,1), localCard: a)
                    let two = ArenaMatch(script: timed, mySide: .challenged, myName: b.name, opponent: a,
                                         myPower: (1,1), theirPower: (1,1), localCard: b)
                    var spectator = one
                    spectator.leftCat = a
                    spectator.localCard = nil
                    let announced = ArenaPlayback(host: two, library: library).plan
                    for view in [one, spectator] {
                        let player = ArenaPlayback(receiving: announced, library: library)
                        precondition(player.resolve(view, time: 3.4))
                        let packed = SiameseArena(view, packs: player.packs)
                        precondition(packed.moment(at: timed.scriptTime(8)) == nil)
                        precondition(packed.cues.map(\.hit) == SiameseArena(view).cues.map(\.hit))
                    }
                }
            }
        }
        print("PASS 768 dynamic bouts with both winners and three perspectives")
    }
    if mode == "guest" && args.contains("--movie") {
        for i in 0..<Int(match.script.playbackDuration * 30) {
            save(match, Double(i) / 30, String(format: "frame-%04d", i))
        }
    }
}
print("PASS", mode, "revision", pack?.entry.revision ?? 0, plan.casts.map(\.id))
