import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// 让 VisitProtocol.swift 脱离 AppKit 单独编译的最小桩
struct PetSpec: Codable, Equatable {}

var failures = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        failures += 1
    }
}

func close(_ a: CGPoint, _ b: CGPoint, _ eps: CGFloat = 0.5) -> Bool { hypot(a.x - b.x, a.y - b.y) < eps }

func world(visitExit: RoamEdge? = nil, userActive: Bool = false) -> RoamWorld {
    var w = RoamWorld(floor: RoamSurface(id: 0, minX: 0, maxX: 1440, y: 40), windowTops: [],
                      seat: CGPoint(x: 1290, y: 120), homeRect: CGRect(x: 1170, y: 58, width: 242, height: 180),
                      keyIdle: 1000, userActive: userActive, mustStayHome: false, scale: 1.25)
    w.visitExit = visitExit
    return w
}

// MARK: ClawRig

let target = CGPoint(x: 400, y: 300)
let snatch = ClawRig(mission: .snatch, start: 10, top: 900, target: target, offscreen: 200)
check(close(snatch.frame(at: 10).tip, CGPoint(x: 400, y: 1100)), "snatch starts above the screen top")
check(!snatch.frame(at: 10).holding, "snatch starts empty")
check(close(snatch.frame(at: 10 + ClawRig.descend).tip, target), "snatch reaches the cat")
check(!snatch.frame(at: 10 + ClawRig.descend + 0.05).holding, "claw is still closing")
check(snatch.frame(at: 10 + ClawRig.descend + ClawRig.grip).holding, "claw holds the cat after gripping")
check(snatch.frame(at: 10 + ClawRig.descend + ClawRig.grip).open < 0.01, "claw is closed while holding")
let end = snatch.frame(at: 10 + snatch.duration)
check(end.done && end.holding && close(end.tip, snatch.outside), "snatch ends off screen holding the cat")
var lastY = CGFloat.infinity
for step in 0...20 {
    let y = snatch.frame(at: 10 + ClawRig.descend * Double(step) / 20).tip.y
    check(y <= lastY + 0.001, "snatch descends monotonically")
    lastY = y
}

let deliver = ClawRig(mission: .deliver, start: 0, top: 900, target: target, offscreen: 200)
check(deliver.frame(at: 0).holding, "deliver starts holding the catch")
check(deliver.frame(at: ClawRig.deliverDescend - 0.01).holding, "deliver holds until the drop spot")
check(!deliver.frame(at: ClawRig.deliverDescend + ClawRig.release).holding, "deliver lets go")
check(deliver.frame(at: deliver.duration).done, "deliver finishes")
check(!deliver.isDone(at: deliver.duration - 0.01) && deliver.isDone(at: deliver.duration), "deliver isDone boundary")

for mission in [ClawRig.Mission.launch, .miss] {
    let rig = ClawRig(mission: mission, start: 0, top: 900, target: target, offscreen: 200)
    check(close(rig.frame(at: rig.duration).tip, rig.outside), "\(mission) flies back out")
    check((0...40).allSatisfy { !rig.frame(at: rig.duration * Double($0) / 40).holding }, "\(mission) never holds")
}

let unit: CGFloat = 1.5
for facing: CGFloat in [-1, 1] {
    let feet = CGPoint(x: 700, y: 42)
    let grip = ClawRig.grip(forFeet: feet, facing: facing, unit: unit)
    check(grip.y > feet.y, "grip is above the feet")
    check(close(ClawRig.feet(hangingFrom: grip, facing: facing, unit: unit), feet), "grip and feet are inverse")
}

// MARK: RoamDirector

var roam = RoamDirector()
let w = world()
_ = roam.update(dt: 1 / 60, world: w)
check(roam.isHome, "cat starts at home")
roam.hang(at: CGPoint(x: 1290, y: 300))
check(!roam.isHome && roam.isCarried && roam.pose == .air, "hang lifts the cat off its seat")
for _ in 0..<30 { _ = roam.update(dt: 1 / 60, world: world(userActive: true)) }
check(roam.isCarried && close(roam.pos, CGPoint(x: 1290, y: 300)), "carried cat ignores typing and stays in the claw")
roam.hang(at: CGPoint(x: 1200, y: 500))
check(close(roam.pos, CGPoint(x: 1200, y: 500)), "hang moves the carried cat")
roam.dropFromClaw()
var landed = false
for _ in 0..<240 {
    if roam.update(dt: 1 / 60, world: w).contains(.landed) { landed = true; break }
}
check(landed && abs(roam.pos.y - 40) < 0.5, "dropped cat falls onto the floor")

var victim = RoamDirector()
_ = victim.update(dt: 1 / 60, world: w)
victim.hang(at: CGPoint(x: 1290, y: 1200))
victim.carriedAway(edge: .left)
check(victim.isAwayVisiting && victim.visiting, "lifted cat counts as visiting")
for _ in 0..<60 { _ = victim.update(dt: 1 / 60, world: world(visitExit: .left)) }
check(victim.isAwayVisiting, "lifted cat stays away while the trip lasts")
let back = victim.update(dt: 1 / 60, world: world())
check(back.contains(.backFromVisit), "trip over: the cat walks back")
check(victim.pos.x < 0 && victim.facing > 0, "it walks back in from the left edge")

var visitorRoam = RoamDirector()
visitorRoam.dropFromClaw()
check(visitorRoam.isHome && !visitorRoam.isCarried, "drop without hanging does nothing")

// MARK: Lookbook

var book = VisitLookbook()
let tabby = CatProfile(name: "阿橘", breed: "大橘", coat: "orange", eye: "amber", petID: nil, accessory: "none",
                       injuries: ["blackEye"])
book.remember(tabby, as: "阿橘", at: Date(timeIntervalSince1970: 0))
check(book.look(of: "阿橘")?.injuries == nil, "lookbook forgets injuries")
for i in 0..<30 {
    book.remember(tabby, as: "猫\(i)", at: Date(timeIntervalSince1970: TimeInterval(100 + i)))
}
check(book.looks.count == VisitLookbook.limit, "lookbook keeps at most \(VisitLookbook.limit) looks")
check(book.look(of: "阿橘") == nil && book.look(of: "猫29") != nil, "lookbook forgets the oldest first")
let suite = "coolcat.claw.test.\(UUID().uuidString)"
if let defaults = UserDefaults(suiteName: suite) {
    book.save(to: defaults)
    check(VisitLookbook.load(from: defaults).looks == book.looks, "lookbook round-trips through defaults")
    defaults.removePersistentDomain(forName: suite)
}
let index = VisitLookbook.stableIndex(for: "邪恶金渐层", count: 10)
check(index == VisitLookbook.stableIndex(for: "邪恶金渐层", count: 10) && (0..<10).contains(index),
      "stand-in pick is stable and in range")
check(VisitLookbook.stableIndex(for: "x", count: 0) == 0, "stand-in pick survives an empty library")

// MARK: Protocol

func roundTrip(_ message: VisitMessage) -> VisitMessage? {
    guard var data = message.encodedLine() else { return nil }
    return VisitMessage.drain(&data).first
}
let grab = VisitMessage.grab(profile: tabby, from: "ABCD1234")
check(roundTrip(grab) == grab, "grab round-trips")
let grabbed = VisitMessage.grabbed(profile: tabby, version: VisitService.protocolVersion)
check(roundTrip(grabbed) == grabbed, "grabbed round-trips")
check(VisitBusyReason(rawValue: "away") == .away, "away busy reason decodes")
// 旧版本的解码器只认识它那时的几种消息：新消息解不开会被丢掉，不会被当成别的消息
if let line = grab.encodedLine(), let json = String(data: line, encoding: .utf8) {
    check(json.hasPrefix("{\"grab\""), "grab is keyed by its own case name")
}

// MARK: Art (optional PNG preview: pass an output directory)

if CommandLine.arguments.count > 1 {
    let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let scale: CGFloat = 3
    for (name, state) in [("open", ClawArt.State(open: 1, sway: 0, time: 0)),
                          ("half", ClawArt.State(open: 0.5, sway: 0, time: 0.3)),
                          ("closed", ClawArt.State(open: 0, sway: 0.15, time: 0.6))] {
        let size = CGSize(width: ClawArt.canvas.width * scale, height: ClawArt.canvas.height * scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
        ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.95, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        ctx.scaleBy(x: scale, y: scale)
        ClawArt.draw(in: ctx, state: state)
        ctx.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: ClawArt.tip.x - 1.5, y: ClawArt.tip.y - 1.5, width: 3, height: 3))
        guard let image = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(dir.appendingPathComponent("claw-\(name).png") as CFURL,
                                                         UTType.png.identifier as CFString, 1, nil) else { continue }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }
}

// 暗号：按住 ⌘⇧ 连按 5 下 O
struct Press {
    var key: PhysicalKey
    var mods: Set<PhysicalKey>
    var at: CFTimeInterval
}
func unlocks(_ presses: [Press]) -> [Bool] {
    var gesture = ClawUnlockGesture()
    return presses.map { gesture.keyDown($0.key, held: $0.mods.union([$0.key]), now: $0.at) }
}
let cmdShift: Set<PhysicalKey> = [.leftCommand, .leftShift]
let fiveOs = (0..<5).map { Press(key: .o, mods: cmdShift, at: CFTimeInterval($0) * 0.3) }
check(unlocks(fiveOs) == [false, false, false, false, true], "⌘⇧ + 5×O unlocks on the fifth press")
check(unlocks(Array(fiveOs.prefix(4))).allSatisfy { !$0 }, "4×O is not enough")
check(!unlocks(fiveOs.map { Press(key: $0.key, mods: [.leftShift], at: $0.at) }).contains(true), "O without ⌘ does not count")
check(!unlocks(fiveOs.map { Press(key: $0.key, mods: [.leftCommand], at: $0.at) }).contains(true), "O without ⇧ does not count")
check(!unlocks(fiveOs.map { Press(key: $0.key, mods: cmdShift.union([.leftOption]), at: $0.at) }).contains(true), "extra ⌥ does not count")
var interrupted = fiveOs
interrupted.insert(Press(key: .p, mods: cmdShift, at: 0.65), at: 3)
check(!unlocks(interrupted).contains(true), "another key in between restarts the count")
var slow = fiveOs
slow[4].at = slow[3].at + 1.5
check(!unlocks(slow).contains(true), "a pause longer than 1 s restarts the count")
var withModifiers = fiveOs
withModifiers.insert(Press(key: .rightShift, mods: cmdShift, at: 0.5), at: 2)
check(unlocks(withModifiers).last == true, "pressing ⌘ / ⇧ again does not break the gesture")
let tenOs = (0..<10).map { Press(key: .o, mods: cmdShift, at: CFTimeInterval($0) * 0.3) }
check(unlocks(tenOs).enumerated().filter { $0.element }.map(\.offset) == [4, 9],
      "the count restarts after each toggle (presses 5 and 10)")

// 公网好友：消息经小聚转发，等对方拎起猫要比局域网多等
var lanPlan = ClawGrabPlan(peerID: "p", peerName: "小王", since: 0)
check(lanPlan.fishPatience == ClawGrabPlan.fishTimeout, "LAN grab waits the normal fishing time")
lanPlan.relayed = true
check(lanPlan.fishPatience == ClawGrabPlan.relayFishTimeout && ClawGrabPlan.relayFishTimeout > ClawGrabPlan.fishTimeout,
      "relayed grab waits longer for the cat")
check(VisitMessage.grab(profile: CatProfile(name: "a", breed: "b", coat: "c", eye: "d", petID: nil, accessory: "none")).opensLink,
      "grab may open a relay link")
check(!VisitMessage.grabbed(profile: CatProfile(name: "a", breed: "b", coat: "c", eye: "d", petID: nil, accessory: "none")).opensLink,
      "grabbed cannot open a relay link")

if failures > 0 {
    fputs("\(failures) claw check(s) failed\n", stderr)
    exit(1)
}
print("PASS: claw rig, carried roam, lookbook, grab protocol and unlock gesture checks passed.")
