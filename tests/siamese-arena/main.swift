import AppKit
import ArcadeArt

precondition(ArenaRise.titles.allSatisfy { $0 != nil })
let example = ArenaPreview.siameseMatch()
let hero = example.localCard!
let other = example.opponent
let demo = SiameseArena(example)
precondition(demo.cues.map(\.move) == [.dodge, .claws, .moon, .counter, .finale])

func match(
    _ script: ArenaScript, _ a: CatProfile, _ b: CatProfile,
    side: ArenaScript.Side = .challenger, spectator: Bool = false
) -> ArenaMatch {
    let left = side == .challenger ? a : b
    let right = side == .challenger ? b : a
    return ArenaMatch(
        script: script, mySide: side, myName: left.displayName,
        opponent: right, myPower: (26, 27), theirPower: (23, 22),
        leftCat: spectator ? left : nil, localCard: spectator ? nil : left)
}

var classic = hero
classic.petID = nil
var count = 0
for seed in 0..<128 {
    for win in [false, true] {
        let script = ArenaScript(seed: seed, challengerWins: win, prep: 10)
        precondition(SiameseArena(match(script, classic, other)).cues.isEmpty)
        for (a, b) in [(hero, other), (other, hero), (hero, hero)] {
            let plan = SiameseArena(match(script, a, b))
            precondition(plan.cues == SiameseArena(match(script, a, b, side: .challenged)).cues)
            precondition(plan.cues == SiameseArena(match(script, a, b, spectator: true)).cues)
            precondition(plan.moment(at: script.scriptTime(8)) == nil)
            precondition(plan.cues.first?.move == .dodge)
            let winningCat = win ? a : b
            precondition((plan.cues.last?.move == .finale) == (winningCat.petID == hero.petID))
            var end = 0.0
            for cue in plan.cues {
                precondition(cue.start >= end && cue.start < cue.hit && cue.end > cue.hit)
                precondition((cue.side == .challenger ? a : b).petID == hero.petID)
                if cue.move != .dodge {
                    precondition(
                        script.strikes.contains { !$0.inCloud && $0.attacker == cue.side && $0.time == cue.hit })
                }
                // Sample both sides of impact, including the highest point of the dive.
                let times = (0..<24).map { cue.start + Double($0) * (cue.end - cue.start) / 24 }
                for u in times + [cue.hit, cue.end - 0.001] {
                    let moment = plan.moment(at: u)!
                    precondition(moment.cue == cue && script.cloudTime(at: u) == nil)
                    let pose = moment.pose
                    precondition(
                        pose.rig.points.map(pose.point).allSatisfy { abs($0.x) < 300 && $0.y > -336 && $0.y < 24 },
                        "outside mat: \(cue.move), \(moment.u), \(pose.rig.points.map(pose.point))")
                    if u == cue.hit {
                        if cue.move == .counter {
                            precondition(
                                abs(moment.contact.x - pose.paw.x) < 12 && pose.point(pose.rig.farFront.toe).y > -10)
                        }
                        if cue.move == .finale {
                            precondition(abs(pose.paw.y) < 9 && abs(pose.point(pose.rig.farFront.toe).y) < 9)
                        }
                        if cue.move == .moon { precondition(pose.rig.points.map(pose.point).allSatisfy { $0.y < -25 }) }
                        precondition(plan.moment(at: cue.hit + 0.05)?.contact == moment.contact)
                    }
                }
                end = cue.end
            }
            count += 1
        }
    }
}
print("PASS \(count) bouts with mirrored / spectator timelines, both winners, no overlapping cues, classic isolation")
precondition(ArenaRise.shared != nil, "missing full match stage")
for i in 0..<Int(50*30) {
    let t = Double(i)/30
    let layer = riseStageFrame(t, -1)
    precondition(layer >= riseLive && layer < riseHUD)
    precondition(riseStageFrame(t+4.001,-1) == layer)
}
precondition(riseStageFrame(0,0.8) == 0)
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
// The offscreen preview paints a uniform desktop first. Both margins must
// still match it during the intro, live skills, KO flash and teardown.
for t in [0.3, 1.7, 3.3, 7.6, 12.0, 19.30, 21.4, 24.63] {
    let frame = ArenaPreview.renderFrame(example, time:t)!
    let data = frame.dataProvider!.data!
    let pixels = CFDataGetBytePtr(data)!
    func desktop(_ x:Int, _ y:Int) -> Bool {
        let index = frame.bytesPerRow*y + 4*x
        return (0..<4).allSatisfy { pixels[index+$0] == pixels[$0] }
    }
    for x in [2, frame.width-3] {
        precondition((180..<frame.height).filter { desktop(x,$0) }.count > 600,
                     "opaque arena edge at t=\(t)")
    }
    if t < 1 { precondition(desktop(frame.width/2, frame.height/2)) }
}
print("PASS transparent desktop margins")
for (index, cue) in demo.cues.enumerated() {
    let stamp = (cue.move == .dodge ? 10.43 : cue.hit + ArenaScript.openingEnd - ArenaScript.faceOffEnd) + (cue.move == .finale ? 0.17 : 0.012)
    for (suffix, m) in [
        ("local", example), ("right", match(example.script, hero, other, side: .challenged)),
        ("watch", match(example.script, hero, other, spectator: true)),
    ] {
        let image = ArenaPreview.renderFrame(m, time: stamp, unit: suffix == "watch" ? 0.65 : 1)!
        let file = CommandLine.arguments[1] + "/\(index)-\(suffix).png"
        ShowcaseArt.write(image, to: file)
        precondition(FileManager.default.fileExists(atPath: file))
    }
}
print("PASS 15 keyframes from ArenaView")
if ProcessInfo.processInfo.environment["COOLCAT_ARENA_FRAMES"] == "1" {
    ArenaPreview.renderSiamese(toDirectory: CommandLine.arguments[1])
}

if let path = ProcessInfo.processInfo.environment["COOLCAT_TEST_REPORTS"] {
    let fixtures = try JSONDecoder().decode([String:BattleTicket].self,from:Data(contentsOf:URL(fileURLWithPath:path)))
    precondition(fixtures.count == 4)
    for (key,ticket) in fixtures {
        let views = [1,2,3].map { RankedArena.resolve(ticket,me:$0)! }
        let script = views[0].script
        let report = ticket.report!
        precondition(views[1].mirror == -1 && views[2].leftCat != nil)
        precondition(views.allSatisfy { $0.script == script })
        let plan = SiameseArena(views[0])
        if key == "skills" { precondition(Set(plan.cues.map(\.move)).count == 5) }
        for v in views { precondition(SiameseArena(v).cues == plan.cues) }
        precondition(script.redistributingDamage(Array(repeating:300,count:script.strikes.count)) == script)
        for event in report.events {
            let t = Double(event.contactMs)/1000
            precondition(script.health(of:.challenger,at:t) == Double(event.hp[0]))
            precondition(script.health(of:.challenged,at:t) == Double(event.hp[1]))
            precondition(script.cloudTime(at:t) == nil)
        }
        precondition(script.phase(at:script.fightEnd) == (report.endReason=="ko" ? .knockout : .result))
        let frames = key == "skills" ? plan.cues.map { ($0.move.rawValue,$0.hit+0.02) } : []
        for (name,t) in frames + [(key,script.verdictEnd+0.8)] {
            let img = ArenaPreview.renderFrame(views[0],time:t + ArenaScript.openingEnd - ArenaScript.faceOffEnd,unit:0.85)!
            ShowcaseArt.write(img,to:CommandLine.arguments[1]+"/official-"+name+".png")
        }
    }
    print("PASS official reports: 5 skills, KO, points, decider, mirrored & spectator views")
}

let names = ["凌波微步","影分身","如来神掌","金刚不坏","大威天龙"]
var black = hero
black.petID = "xiaohei-vector"
black.name = "小黑"
black.coat = CatCoatTheme.classicBlack.rawValue
var custom = black
custom.petID = "luo-xiaohei"
let bout = match(example.script, black, other)
let native = SiameseArena(bout, packs: [:])
precondition(native.cues.map(\.title) == names)
precondition(native.cues == SiameseArena(match(example.script, custom, other, side: .challenged)).cues)
precondition(native.cues == SiameseArena(match(example.script, black, other, spectator: true)).cues)
precondition(SiameseArena(bout, packs: [:], nativeEffects: false).cues.isEmpty)
precondition(SiameseArena(match(example.script,black,custom)).cues.allSatisfy(\.xiaohei))
precondition(SiameseArena(match(example.script,hero,black)).cues.first?.xiaohei == false)
let lastHit = native.cues.last!.hit
let apex = (lastHit + ArenaScript.roundsEnd + 0.55) / 2
let defender = native.moment(at: apex)!.opponent(example.script.fighter(.challenged, at: apex))
precondition(defender.lift > 0 && defender.lift <= 0.17, "defender must clear the health bar")
let folder = CommandLine.arguments[1]
for (i,cue) in native.cues.enumerated() {
    for (j,t) in [cue.start + (cue.hit-cue.start)*0.63,cue.hit,cue.hit+(cue.end-cue.hit)*0.22].enumerated() {
        let raw = i == 0 ? 10.43 + (t-cue.hit)*1.02 : t + ArenaScript.openingEnd - ArenaScript.faceOffEnd
        for (tag, view) in [("l",bout),("r",match(example.script,custom,other,side:.challenged)),
                            ("s",match(example.script,black,other,spectator:true))] {
            let image = ArenaPreview.renderFrame(view,time:raw,unit:tag == "s" ? 0.65 : 1)!
            ShowcaseArt.write(image,to:"\(folder)/xh-\(tag)\(i)-\(j).png")
        }
    }
}
if let path = ProcessInfo.processInfo.environment["COOLCAT_TEST_REPORTS"] {
    let raw = try String(contentsOfFile:path).replacingOccurrences(of:"siamese-v2",with:"xiaohei-vector").replacingOccurrences(of:"\"name\":\"暹罗\"",with:"\"name\":\"小黑\"")
    let fixtures = try JSONDecoder().decode([String:BattleTicket].self,from:Data(raw.utf8))
    let ticket = fixtures["skills"]!
    let views = [1,2,3].map { RankedArena.resolve(ticket,me:$0)! }
    let plan = SiameseArena(views[0],packs:[:])
    precondition(Set(plan.cues.map(\.title)) == Set(names))
    for view in views { precondition(SiameseArena(view).cues == plan.cues) }
    for cue in plan.cues {
        let event = ticket.report!.events.first { Double($0.contactMs)/1000 == cue.hit }!
        precondition(cue.parts == event.parts.count && cue.side == .challenger)
        precondition(event.miss == (cue.move == .dodge))
        let label = event.label(skill: cue.title)
        precondition(event.miss ? label == "闪避" : event.parry ? label == "格挡" : label.contains(cue.title))
        let img = ArenaPreview.renderFrame(views[0],time:cue.hit+ArenaScript.openingEnd-ArenaScript.faceOffEnd+0.02)!
        ShowcaseArt.write(img,to:"\(folder)/xh-ranked-\(cue.title).png")
    }
}
print("PASS Xiaohei native skills, both IDs, ranked, mirrored and spectator timelines")
if ProcessInfo.processInfo.environment["XIAOHEI_MOVIE"] == "1" {
    for i in 0..<Int(bout.script.playbackDuration*30) {
        autoreleasepool {
            let img = ArenaPreview.renderFrame(bout,time:Double(i)/30)!
            ShowcaseArt.write(img,to:folder+String(format:"/fight-%04d.png",i))
        }
    }
}

for skin in [VectorCatSkin.calico, .tiger] {
    var card = hero
    card.petID = skin.rawValue
    card.petSpec = PetLibrary.shared.pet(id: card.petID!)
    card.name = card.petSpec!.name
    card.breed = card.petSpec!.name
    card.coat = card.petSpec!.style.baseCoat.rawValue
    card.eye = EyeColorTheme.softAmber.rawValue
    let label = skin == .tiger ? "tiger" : "calico"
    let duel = match(example.script, card, other)
    let plan = SiameseArena(duel, packs: [:])
    precondition(plan.cues == demo.cues)
    for (index, cue) in plan.cues.enumerated() {
        let time = (cue.move == .dodge ? 10.43 : cue.hit + ArenaScript.openingEnd - ArenaScript.faceOffEnd) + (cue.move == .finale ? 0.17 : 0.012)
        let frame = ArenaPreview.renderFrame(duel, time: time, unit: 1)!
        ShowcaseArt.write(frame, to: CommandLine.arguments[1] + "/\(label)-\(index).png")
    }
    if skin == .tiger {
        // The opening is a separate scene. Exercise its actual view, on
        // both sides, rather than validating only the ordinary cue plan.
        for side in [ArenaScript.Side.challenger, .challenged] {
            let mirrored = match(example.script, card, other, side: side, spectator: true)
            let tag = side == .challenger ? "left" : "right"
            let folder = CommandLine.arguments[1]
            let full = ProcessInfo.processInfo.environment["COOLCAT_TIGER_FRAMES"] == "1"
            let end = plan.cues.last!.end + ArenaScript.openingEnd - ArenaScript.faceOffEnd
            let lastFrame = Int(ceil((end - 9.9) * 30))
            let samples = full ? Array(0...lastFrame) : [0, 10, 16, 22, 32]
            for i in samples {
                autoreleasepool {
                    let time = 9.9 + Double(i) / 30
                    let frame = ArenaPreview.renderFrame(mirrored, time: time, unit: 1)!
                    ShowcaseArt.write(frame, to: folder + "/tiger-\(tag)-\(i).png")
                }
            }
        }
    }
    print("PASS: native \(skin.rawValue) arena timing with empty pack dictionary")
}
