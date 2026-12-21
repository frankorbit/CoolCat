import AppKit
import SwiftUI
import simd
import ArcadeArt

_ = NSApplication.shared
let args = CommandLine.arguments
let dir = URL(fileURLWithPath:args[1])
let mode = args.count > 2 ? args[2] : "test"
func read(_ key: String, _ viewer: Int) throws -> ArenaMatch {
    let bytes = try Data(contentsOf:dir.appendingPathComponent(key+".json"))
    let ticket = try JSONDecoder().decode(BattleTicket.self, from:bytes)
    return RankedArena.resolve(ticket,me:viewer)!
}
func local(_ seed: Int, _ second: Bool = false) -> ArenaMatch {
    let m = try! read("ko",second ? 2:1)
    var local = ArenaMatch(script:ArenaScript(seed:seed,challengerWins:seed%2 == 0,prep:10),
        mySide:m.mySide,myName:m.myName,opponent:m.opponent,myPower:m.myPower,
        theirPower:m.theirPower,localCard:m.localCard)
    if !second { local.localCard?.petID = "luo-xiaohei" }
    local.playback = ArenaPlayback(host:local)
    return local
}
func validate(_ m: ArenaMatch) -> Set<String> {
    let plan = DuelTimeline(m)!
    let script = m.script
    precondition(plan.mirrored == (m.mySide == .challenged))
    for cue in plan.cues {
        for key in cue.keys {
            precondition(abs(cue.frame(at:key.time)-key.frame)<0.001)
        }
        for t in [cue.start,cue.end] {
            let a = plan.pose(at:t-0.000001), b = plan.pose(at:t+0.000001)
            for i in [0,1,2,3,4,5,7,8,11,12,13,14,15,16,17,18,23,30] {
                precondition(simd_length(a[i]-b[i]) < 0.01,"jump at \(t) joint \(i)")
            }
        }
    }
    for e in script.report?.events ?? [] {
        let hit = Double(e.contactMs)/1000
        let c = plan.cue(at:hit)!
        precondition(c.side == ((e.miss ? e.target : e.actor)==0 ? .challenger:.challenged))
        precondition(c.move == .dodge ? e.miss : !e.miss)
        for p in e.parts {
            let t = Double(p.ms)/1000
            let target: ArenaScript.Side = e.target == 0 ? .challenger:.challenged
            precondition(script.health(of:target,at:t-0.0001)-script.health(of:target,at:t) == Double(p.damage))
            precondition(c.take.contacts.contains(c.frame(at:t)))
        }
    }
    for s in plan.sounds {
        precondition(Bundle.main.url(forResource:String(s.file),withExtension:"wav",subdirectory:"Duel") != nil)
    }
    return Set(plan.cues.compactMap(\.title))
}
let gpu = DuelRenderer.acquire()
precondition(gpu != nil && ArenaRise.shared != nil,"Missing Metal or arena resources")
let view = ArenaView(frame:CGRect(origin:.zero,size:ArenaArt.canvas))
func draw(_ m: ArenaMatch, _ raw: Double) -> CGContext {
    view.update(m,time:raw,unit:1)
    let g = CGContext(data:nil,width:1200,height:674,bitsPerComponent:8,bytesPerRow:4800,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.setFillColor(CatRenderer.rgb(0x0c0c20).cgColor)
    g.fill(CGRect(x:0,y:0,width:1200,height:674))
    g.translateBy(x:0,y:840)
    g.scaleBy(x:2,y:-2)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext:g,flipped:true)
    if m.script.openingTime(raw) >= 9.92 { precondition(view.duel?.picture != nil) }
    view.draw(view.bounds)
    for child in view.subviews where !child.isHidden {
        precondition(!(child is RoamView))
        child.draw(child.bounds)
    }
    return g
}
if mode == "movie" {
    let match = try read("showcase",1)
    let script = match.script
    let track = DuelTimeline(match)!
    let shift = ArenaScript.openingEnd-ArenaScript.faceOffEnd
    var audio = "\(script.fightEnd+shift) \(script.verdictEnd+shift) \(script.playbackDuration)\n"
    for sound in track.sounds { audio += "\(sound.at+shift) \(sound.file) \(sound.volume)\n" }
    try audio.write(to:dir.appendingPathComponent("cues.txt"),atomically:true,encoding:.utf8)
    for i in 0..<Int(ceil(script.playbackDuration*60)) {
        autoreleasepool {
            let g = draw(match,Double(i)/60)
            FileHandle.standardOutput.write(Data(bytes:g.data!,count:4800*674))
        }
    }
} else {
    for count in [0,4] {
        let week = 1797782400 // Monday, UTC+8
        let medals = (1...4).prefix(count).map { i in
            BattleState.Medal(weekStart:week-604800*i,wins:17-i,losses:i)
        }
        let panel = NSHostingView(rootView:ArenaMedalView(week:week,rank:count,medals:medals))
        panel.frame = NSRect(origin:.zero,size:ArcadeCardPanel.size)
        let host = NSWindow(contentRect:panel.frame,styleMask:.borderless,backing:.buffered,defer:false)
        host.contentView = panel
        panel.layoutSubtreeIfNeeded()
        RunLoop.main.run(until:Date(timeIntervalSinceNow:0.1))
        let bitmap = panel.bitmapImageRepForCachingDisplay(in:panel.bounds)!
        panel.cacheDisplay(in:panel.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("medals-\(count).png"))
    }
    precondition(DuelTimeline(ArenaPreview.siameseMatch()) == nil)
    let ranked = try read("showcase",1)
    let scored = DuelTimeline(ranked)!
    // Use the generated report's actual contacts instead of fixed old-rule timestamps.
    let events = ranked.script.report!.events
    for e in events {
        let chain = scored.chain(at:Double(e.contactMs)/1000)
        if e.miss { precondition(chain == 0) }
        else if e.actionId == "claws" { precondition(chain == 3) }
        else if e.actionId == "counter" { precondition(chain == 1) }
    }
    var crossChecked = false
    let panel = ArenaWindow()
    let screen = NSScreen.main!
    panel.show(ranked,time:12,on:screen,unit:1.25,onScreen:false)
    precondition(panel.frame.width <= 691)
    let reduced = panel.frame.width
    panel.show(ranked,time:18,on:screen,unit:3,onScreen:false)
    precondition(panel.frame.width <= 1 + screen.visibleFrame.width*0.54)
    panel.show(ArenaPreview.siameseMatch(),time:12,on:screen,unit:1.25,onScreen:false)
    precondition(panel.frame.width == 750)
    print("PASS window widths",reduced,panel.frame.width)
    for cue in scored.cues {
        guard let name = cue.title else { continue }
        let index = Int(riseTitle(name,0.1,0.1,1,1).index)
        let interval = DuelLettering.interval(cue.hit-cue.start,count:name.count)
        precondition(interval*Double(name.count-1)+0.055 < cue.hit-cue.start)
        for n in 0..<name.count {
            let age = n == name.count-1 ? cue.hit-cue.start : interval*(Double(n)+0.87)
            let g = draw(ranked,cue.start+age+ArenaScript.openingEnd-ArenaScript.faceOffEnd)
            let tile = g.makeImage()!.cropping(to:CGRect(x:430,y:510,width:340,height:117))!
            ShowcaseArt.write(tile,to:dir.path+"/title-\(index)-\(n).png")
        }
    }
    print("PASS title contact deadlines")
    let attacker = ranked.opponent
    var swapped = ArenaMatch(script:ranked.script,mySide:.challenger,myName:attacker.displayName,
        opponent:ranked.localCard!,myPower:ranked.theirPower,theirPower:ranked.myPower,leftCat:attacker)
    precondition(DuelTimeline(swapped)?.mirrored == true)
    precondition(draw(swapped,12.55).makeImage() != nil)
    // Late spectator entry, seek backwards and return to the same instant.
    let a = draw(ranked,16.59).makeImage()!.dataProvider!.data! as Data
    _ = draw(ranked,4.5)
    let b = draw(ranked,16.59).makeImage()!.dataProvider!.data! as Data
    precondition(a == b)
    var skills = Set<String>()
    var count = 0
    for name in ["showcase","ko","points","decider","side0","side1","lan"] {
        for me in [1,2,99] {
            let match = name == "lan" ? local(52,me==2) : try read(name,me)
            skills.formUnion(validate(match))
            let script = match.script
            let shift = script.playbackDuration-script.awardEnd-0.8
            let plan = DuelTimeline(match)!
            for cue in plan.cues where cue.take.contacts == [165,184] {
                precondition(plan.cue(at:cue.hit)?.take.contacts == [165,184])
                crossChecked = true
            }
            for i in 0..<Int(script.playbackDuration*60) {
                let raw = Double(i)/60
                if script.openingTime(raw) < 9.92 { continue }
                let rig = plan.pose(at:script.playbackTime(raw))
                precondition(rig.count == 41 && rig.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.w.isFinite })
                count += 1
            }
            let frames = script.strikes.map { $0.time+shift } + [10.55,script.verdictEnd+shift+1.1]
            for (j,raw) in frames.enumerated() {
                autoreleasepool {
                    let g = draw(match,raw+0.001)
                    if name == "showcase" || name == "lan" && me == 1 {
                        ShowcaseArt.write(g.makeImage(),to:dir.path+String(format:"/%@-%d-%02d.png",name,me,j))
                    }
                }
            }
            print(name,me,script.strikes.count,script.report?.endReason ?? "LAN",match.iWon)
        }
    }
    precondition(skills.count == 10 && crossChecked)
    for i in 1...48 { _ = validate(local(i,i%2 == 1)) }
    let other = ArenaPreview.siameseMatch()
    view.update(other,time:13,unit:1)
    precondition(view.duel == nil)
    print("PASS reversed cards, late join, backward seek, chain resets, normal renderer restored")
    print("PASS 21 playback checks, 48 additional seeds,",count,"pose samples",skills.sorted())
}
