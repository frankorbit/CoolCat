import AppKit
import QuartzCore

func runRoyalPresenceTests() {
    _ = NSApplication.shared
    CatSettings.shared.persistChanges = false
    let json = """
    {"id":"big-tiger","name":"大老虎","style":"tabby","main":"#ED942D","secondary":"#FFF1D8","accent":"#39271F","eye":"#D8B34B","foreheadMark":"wang","shape":{"earStyle":"round","headSize":1.1,"headWidth":1.22,"bodyWidth":1.38,"limbWidth":1.3,"tailWidth":1.4,"fluffy":true}}
    """
    let tiger = try! JSONDecoder().decode(PetSpec.self, from: Data(json.utf8))
    let cat = try! JSONDecoder().decode(PetSpec.self, from: Data(json.replacingOccurrences(of: "big-tiger", with: "ordinary-tabby").utf8))
    var checks = 0
    func check(_ value: @autoclosure () -> Bool, _ message: String) {
        precondition(value(), message); checks += 1
    }
    func home(_ spec: PetSpec) {
        CatSettings.shared.coatTheme = spec.style.baseCoat
        PetLibrary.shared.previewOverride = spec
    }
    func profile(_ spec: PetSpec) -> CatProfile {
        CatProfile(name: spec.name, breed: spec.name, coat: spec.style.baseCoat.rawValue,
                   eye: "warmAmber", petID: spec.id, accessory: "none", petSpec: spec)
    }
    var packets: [VisitMessage] = []
    func link() -> VisitLink {
        VisitLink(relay: { data, _ in
            if let data, let m = try? JSONDecoder().decode(VisitMessage.self, from: data) { packets.append(m) }
        })
    }
    func visitor(_ spec: PetSpec, version: Int = 7) -> VisitCompanion.Visitor {
        var roam = RoamDirector(random: { 0.5 }); roam.goOutNow()
        return VisitCompanion.Visitor(link: link(), profile: profile(spec), edge: .left,
                                      arrived: 100, window: RoamWindow(), roam: roam, letter: nil, version: version)
    }
    let now = CACurrentMediaTime()
    check(tiger.hasRoyalPresence && !cat.hasRoyalPresence, "Ability must be exclusive to big-tiger")
    var oldTiger = tiger; oldTiger.foreheadMark = nil
    check(!oldTiger.hasRoyalPresence, "Legacy unmarked pet must not acquire skill")
    check(try! JSONDecoder().decode(PetSpec.self, from: JSONEncoder().encode(tiger)) == tiger, "Card round-trip")
    home(tiger)
    let atHome = VisitCompanion()
    atHome.visitors = [visitor(cat), visitor(cat)]
    atHome.visitors[0].leash = VisitorLeash(stake: .zero, surfaceID: 0, until: now + 600, unit: 1)
    atHome.visitors[1].queued = .feed
    atHome.fight = VisitFight(visitorID: atHome.visitors[0].id, start: now, hostWins: false,
                             injuries: [.bump], hostFeet: .zero, guestFeet: .zero)
    check(atHome.activateRoyalPresence(.host, now: now), "Home tiger should activate")
    check(atHome.visitors.allSatisfy { $0.leaving && $0.leash == nil && $0.queued == nil }, "Visitors flee; no leash/queue deadlock")
    check(atHome.fight == nil && atHome.fightRequest == nil, "Roar cancels ordinary fight before injuries")
    check(!atHome.hostIsFrightened(at: now), "Caster is never frightened by itself")
    check(atHome.visitors.allSatisfy { $0.injuries.isEmpty } && MyInjuries.shared.state.injuries.isEmpty, "No injuries")
    check(packets.contains(.happened(event: RoyalPresence.frightEvent)), "Fright synced through existing transport")
    check(!packets.contains(where: { if case .fought = $0 { return true }; return false }), "Never report a fight result for intimidation")
    check(!atHome.activateRoyalPresence(.host, now: now + 1), "No overlapping cast")
    check(atHome.royalPresence.active(at: now + 2) == nil, "Visual effect must expire")
    home(cat)
    packets = []
    let away = VisitCompanion()
    away.visitors = [visitor(tiger), visitor(cat)]
    let tigerID = away.visitors[0].id
    away.visitors[0].queued = .bully
    away.visitors[0].leash = VisitorLeash(stake: .zero, surfaceID: 0, until: now + 600, unit: 1)
    away.updateRoyalPresence(now: now)
    check(away.royalPresence.active(at: now)?.actor == .visitor(tigerID), "Provoked visitor tiger automatically roars")
    check(!away.visitors[0].leaving && away.visitors[0].queued == nil && away.visitors[0].leash == nil, "Tiger remains and breaks free")
    check(away.visitors[1].leaving, "Other visitor flees")
    check(away.hostIsFrightened(at: now) && !away.hostIsFrightened(at: now + 8), "Host retreat lasts exactly 8 seconds")
    check(!away.updatePlaydate(now: now, canPlay: true, autoPlay: true, userBusy: false), "Frightened host cannot immediately return to play")
    check(packets.contains(.happened(event: RoyalPresence.roarEvent)), "Tiger owner sees roar notification")
    check(!away.canUseRoyalPresence(.visitor(tigerID), now: now + 3), "Cooldown applies after animation")
    check(away.canUseRoyalPresence(.visitor(tigerID), now: now + 12), "Cooldown eventually releases")
    check(!away.canUseRoyalPresence(.host, now: now + 12), "Ordinary cat with wang marking cannot use skill")
    away.busyReason = { .meeting }
    check(!away.activateRoyalPresence(.visitor(tigerID), now: now + 12), "Meeting disables effects")
    away.busyReason = nil
    away.visitors[0].leaving = true
    away.updateRoyalPresence(now: now + 0.1)
    check(away.royalPresence.active(at: now + 0.1) == nil, "Disconnect/recall releases caster pose")
    home(tiger)
    let legacy = VisitCompanion(); legacy.visitors = [visitor(cat, version: 1)]
    packets = []
    check(legacy.activateRoyalPresence(.host, now: now), "Legacy visitor still leaves normally")
    check(packets.isEmpty && legacy.visitors[0].leaving, "No unsupported event sent to v1")
    let remote = VisitCompanion()
    remote.trip = VisitCompanion.Trip(state: .away, link: link(), hostName: "测试家", hostID: "test", since: now)
    remote.trip?.leashedUntil = now + 600
    check(remote.guestRoyalEvent(RoyalPresence.frightEvent, now: now), "Guest receives frightened result")
    check(remote.trip?.frightenedByRoyalPresence == true && remote.leashedLeft == nil, "Guest unlocks recall and records return reason")
    let eventCount = remote.trip!.eventCount
    _ = remote.guestRoyalEvent(RoyalPresence.frightEvent, now: now + 1)
    check(remote.trip!.eventCount == eventCount, "Duplicate fright does not replay")
    check(!remote.guestRoyalEvent("unknown", now: now), "Unknown messages retain existing handling")
    var wire = VisitMessage.happened(event: RoyalPresence.frightEvent).encodedLine()!
    check(VisitMessage.drain(&wire) == [.happened(event: RoyalPresence.frightEvent)], "LAN framing round-trip")
    var model = RoyalPresence()
    check(!model.start(.host, at: .nan, frightenHost: false), "Reject invalid time")
    check(model.start(.host, at: now, frightenHost: false), "Model starts")
    check(!model.start(.visitor(UUID()), at: now + 0.2, frightenHost: true), "No two casters simultaneously")

    // 实际 RoamDirector 退场：必须走到家，而不是只设置 leaving 标记。
    var roamer = RoamDirector(random: { 0.5 })
    var world = RoamWorld(floor: RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40), windowTops: [],
                          seat: CGPoint(x: 1250, y: 120), homeRect: CGRect(x: 1170, y: 58, width: 242, height: 180),
                          keyIdle: 1000, userActive: false, mustStayHome: false, scale: 1.25)
    roamer.goOutNow()
    for _ in 0..<240 { _ = roamer.update(dt: 1 / 60, world: world) }
    check(!roamer.isHome, "Retreat test begins out on floor")
    world.mustStayHome = true; world.wanderAllowed = false
    for _ in 0..<3600 { _ = roamer.update(dt: 1 / 60, world: world); if roamer.isHome { break } }
    check(roamer.isHome, "Frightened host physically returns to its seat")

    // 真正的打架入口：两种主客身份都应改为威慑，而非结算伤害。
    for homeTiger in [true, false] {
        home(homeTiger ? tiger : cat)
        let scene = VisitCompanion()
        var guest = visitor(homeTiger ? cat : tiger)
        var groundWorld = world; groundWorld.mustStayHome = false; groundWorld.wanderAllowed = true
        for _ in 0..<240 { _ = guest.roam.update(dt: 1 / 60, world: groundWorld) }
        scene.visitors = [guest]
        scene.fightRequest = (guest.id, now)
        let hostCat = VisitHostCat(cat: (CGPoint(x: guest.roam.pos.x + 125, y: guest.roam.pos.y), guest.roam.surfaceID ?? 0), playmate: nil)
        scene.updateFight(host: groundWorld, home: hostCat, now: now)
        check(scene.fight == nil && scene.royalPresence.active(at: now) != nil, "Fight trigger must select tiger roar in both roles")
    }
    print("PASS: \(checks) royal presence integration checks")

    if let idx = CommandLine.arguments.firstIndex(of: "--render-royal-test"), idx + 1 < CommandLine.arguments.count {
        home(tiger)
        let out = CommandLine.arguments[idx + 1]
        try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for frame in 0..<24 {
            let progress = CGFloat(frame) / 23
            let ctx = CGContext(data: nil, width: 1200, height: 640, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.translateBy(x: 0, y: 640); ctx.scaleBy(x: 2, y: -2)
            ctx.setFillColor(NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.68, alpha: 1).cgColor)
            ctx.fill(CGRect(x: 0, y: 0, width: 600, height: 320))
            let physics = CatPhysics(); physics.royalRoarProgress = progress
            CatRenderer.draw(in: ctx, physics: physics, showPermissionPill: false)
            ctx.saveGState(); ctx.translateBy(x: 355, y: 100)
            let view = RoamView(frame: CGRect(x: 0, y: 0, width: 190, height: 190))
            view.pose = CatRenderer.WalkerPose(pose: .stalk, phase: progress, facing: 1, air: 0, time: progress, blink: false)
            view.effects = [.hackles, .anger(progress), .royalAura(progress)]
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            CatRenderer.drawWalker(in: ctx, pose: view.pose)
            view.drawEffects(in: ctx, front: true)
            NSGraphicsContext.restoreGraphicsState(); ctx.restoreGState()
            let image = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
            try! image.write(to: URL(fileURLWithPath: out + String(format: "/frame-%02d.png", frame)))
        }
    }
}
if CommandLine.arguments.contains("--royal-presence-tests") {
    runRoyalPresenceTests()
    exit(0)
}
