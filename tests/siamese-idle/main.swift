import CoreGraphics
import Foundation
import ImageIO

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let fps = 60
let count = Int(SiameseIdle.duration) * fps

func frame(
    _ time: CGFloat, _ width: Int, _ height: Int, clear: Bool = false, typing: Bool = false,
    pet: SiamesePetting.Pose = .init(), nuzzle: Bool = false, yawn: Bool = false, stretch: Bool = false, looking: Bool = false, kneading: Bool = false, licking: Bool = false, demo: SiameseIdleMotion? = nil
) -> CGImage {
    let ctx = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let rect = CGRect(x: 0, y: 0, width: width, height: height)
    if !clear {
        ctx.setFillColor(red: 0.827, green: 0.896, blue: 0.866, alpha: 1)
        ctx.fill(rect)
    }
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 1, y: -1)
    let pose = typing ? SiameseTyping.demo(at: time).pose(at: time) : .init()
    SiameseIdle.draw(
        in: ctx, bounds: rect, time: time, typing: pose, pet: pet,
        nuzzle: nuzzle ? SiameseNuzzle().pose(at: time) : .init(),
        yawn: yawn ? SiameseYawn().pose(at: time) : .init(),
        stretch: stretch ? SiameseStretch().pose(at: time) : .init(),
        lookAround: looking ? SiameseLookAround().pose(at: time) : .init(),
        knead: kneading ? SiameseKnead().pose(at: time) : .init(),
        lick: licking ? SiameseLickPaw().pose(at: time) : .init(),
        motion: demo?.pose(at: time) ?? .init()
    )
    return ctx.makeImage()!
}
func write(_ image: CGImage, _ file: String) {
    let url = directory.appendingPathComponent(file + ".png")
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    precondition(CGImageDestinationFinalize(dest))
}
// Fold the wrist across the elbow in both directions. Sample a solid core
// across the projected limb, including the coincident and nested cap cases.
for (r, s, bend) in [(70.0, 46.0, -0.44), (64, 46, 0.32), (37, 29, 0), (24, 37, 0)] {
    for d in [0.0, 4, abs(r - s), abs(r - s) + 0.1, 45, 100, 192] {
        for angle in stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 8) {
            let dx = cos(angle), dy = sin(angle)
            let span = LimbSpan(.zero, r, CGPoint(x: d * dx, y: d * dy), s, bend: bend)
            for t in [0.0, 0.25, 0.5, 0.75, 1] {
                let radius = (r + (s - r) * t) * 0.52
                for offset in [-radius, 0, radius] {
                    let point = CGPoint(x: d * t * dx - offset * dy, y: d * t * dy + offset * dx)
                    precondition(span.path.contains(point), "Collapsed limb at distance \(d), angle \(angle)")
                }
            }
        }
    }
}
print("Verified elbow and wrist thickness through lift, overlap and extension")

write(frame(0, 1254, 1254), "idle")
write(frame(0, 720, 640, clear: true), "desktop")
write(frame(2.75, 640, 640), "eyes")
write(frame(3.6, 640, 640), "right")
write(frame(1.38, 640, 640), "left")
func pixels(_ frame: CGImage) -> Data { frame.dataProvider!.data! as Data }
let first = pixels(frame(0, 360, 320, clear: true))
precondition(first == pixels(frame(SiameseIdle.duration, 360, 320, clear: true)), "Loop must close exactly")
precondition(first != pixels(frame(1.15, 360, 320, clear: true)), "Frame is static")
for key in PhysicalKey.allCases {
    var motion = SiameseTyping()
    motion.press(key, at: 0)
    let lifted = motion.pose(at: 0.057)
    let pressed = motion.pose(at: 0.13)
    let active = key.prefersLeftPaw ? pressed.left : pressed.right
    let waiting = key.prefersLeftPaw ? pressed.right : pressed.left
    precondition((key.prefersLeftPaw ? lifted.left : lifted.right).dy < -70)
    precondition(active.pressure == 1 && waiting.reach == 0)
    precondition(active.target.x > 240 && active.target.x < 1080)
    precondition(motion.pose(at: 1.2).attention == 0)
}
// Measure the actual transform received by the dressing, after all of
// the paw transforms. A fixed offset in toe space fails the row changes.
let wristContext = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func checkWrist(_ typing: SiameseTyping.Pose, time: CGFloat) -> CGFloat {
    var marks = 0
    var angle: CGFloat = 0
    var look = SiameseIdle.Interaction()
    look.wristGear = { g, p, turn in
        marks += 1
        let anchor = p.applying(g.ctm)
        let edge = CGPoint(x: p.x + cos(turn), y: p.y + sin(turn)).applying(g.ctm)
        angle = atan2(edge.y - anchor.y, edge.x - anchor.x)
        let x = 410 + typing.left.dx, y = 988 + typing.left.dy
        let distance = hypot(x - anchor.x, y - anchor.y)
        precondition((51...75).contains(distance), "Gauze shifted onto toes or elbow")
        if typing.left.reach > 0.99 {
            let elbow = CGPoint(x: 324 + 0.15 * typing.left.dx, y: 926 - 47 * typing.left.lift)
            let along = atan2(elbow.x - x, y - elbow.y)
            precondition(abs(angle - along) < 0.23, "Gauze not perpendicular to the forearm")
        }
    }
    SiameseIdle.draw(in: wristContext, bounds: CGRect(x: 0, y: 0, width: 1254, height: 1254),
                     time: time, typing: typing, reaction: look)
    precondition(marks == 1)
    return angle
}
for key in PhysicalKey.allCases {
    var input = SiameseTyping()
    input.press(key, at: 0)
    for i in 0...24 {
        let t = CGFloat(i) / 60
        let angle = checkWrist(input.pose(at: t), time: t)
        if !key.prefersLeftPaw || i == 24 { precondition(abs(angle + 0.53) < 0.001) }
    }
}
var fast = SiameseTyping()
for i in 0..<96 {
    let t = CGFloat(i) / 120
    if i % 15 == 0 { fast.press(i % 30 == 0 ? .enter : .k9, at: t) }
    _ = checkWrist(fast.pose(at: t), time: t)
}
print("Verified cuff attachment over \(PhysicalKey.allCases.count) keys, 25 samples each, and 96 interrupted samples")
// Change the chest backing and keyboard independently of the paw. They
// must be completely hidden along the forearm, even halfway through release.
func checkTypingCoverage(_ key: PhysicalKey, wrapped: Bool) {
    var motion = SiameseTyping()
    motion.press(key, at: 0)
    let near = key.prefersLeftPaw
    let size = 48
    for frame in 1...21 {
        let time = CGFloat(frame) / 60
        let pose = motion.pose(at: time)
        let paw = near ? pose.left : pose.right
        let open = min(1, paw.reach * 4.6)
        let home = CGPoint(x: near ? 410 : 618, y: near ? 988 : 970)
        let tip = CGPoint(x: home.x + paw.dx, y: home.y + paw.dy)
        let elbowX = near ? 324 + 0.15 * paw.dx : 691 + 0.12 * paw.dx
        let base = CGPoint(x: home.x + (elbowX - home.x) * open,
                           y: home.y + (926 - 47 * paw.lift - home.y) * open)
        func sample(_ dark: Bool) -> Data {
            let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.translateBy(x: CGFloat(size)/2 - (base.x + tip.x)/2, y: CGFloat(size)/2 - (base.y + tip.y)/2)
            var look = SiameseIdle.Interaction()
            if wrapped { look.wristGear = { _, _, _ in } }
            look.bodyGear = { g, _, _ in
                g.setFillColor(gray: dark ? 0 : 1, alpha: 1)
                g.fill(CGRect(x: 0, y: 600, width: 1254, height: 654))
            }
            SiameseIdle.draw(in: ctx, bounds: CGRect(x: 0, y: 0, width: 1254, height: 1254),
                            time: time, typing: pose, reaction: look, keyboard: dark ? .midnightHacker : .classicMilk)
            return pixels(ctx.makeImage()!)
        }
        precondition(sample(true) == sample(false), "Typing forearm shows background: \(key), frame \(frame), wrapped \(wrapped)")
    }
}
for key in PhysicalKey.allCases {
    checkTypingCoverage(key, wrapped: true)
    checkTypingCoverage(key, wrapped: false)
}
print("Verified solid forearms over opposite backgrounds for \(PhysicalKey.allCases.count * 21 * 2) typing samples")
var repeats = SiameseTyping()
repeats.press(.f, at: 0)
repeats.press(.f, at: 0.04)
precondition(repeats.pose(at: 0.13).right.pressure == 1)
var chord = SiameseTyping()
chord.press(.j, at: 0)
chord.press(.f, at: 0)
let both = chord.pose(at: 0.13)
precondition(both.left.pressure == 1 && both.right.pressure == 1)
chord.press(.l, at: 0.13)
precondition(chord.pose(at: 0.13).left.dx == both.left.dx && chord.pose(at: 0.13).left.dy == both.left.dy)
precondition(pixels(frame(7, 360, 320)) == pixels(frame(7, 360, 320, typing: true)))
precondition(pixels(frame(1, 360, 320)) != pixels(frame(1, 360, 320, typing: true)))
for (i, t) in [0.52, 0.59, 0.69, 0.96, 1.82, 2.07, 3.01, 3.15, 5.60].enumerated() {
    write(frame(t, 720, 720, typing: true), "tap-\(i)")
}
print("Verified \(PhysicalKey.allCases.count) key mappings, chord, fast repeat and idle recovery")
let typing = CommandLine.arguments.contains("--typing")
let petting = CommandLine.arguments.contains("--petting")
var strokes = SiamesePetting()
var poses = [SiamesePetting.Pose]()
for i in 0..<count {
    let t = CGFloat(i) / CGFloat(fps)
    poses.append(strokes.current)
    strokes.sample(SiamesePetting.demoPoint(at: t), at: t)
}
for n in [42, 64, 93, 137, 168, 219, 251, 301, 342] {
    write(frame(CGFloat(n) / 60, 620, 620, pet: poses[n]), "pet-\(n)")
}
precondition(poses[90].eyes > 0.98 && poses[90].lift > 0.8)
precondition(poses[64].lean > 0 && poses[93].lean < 0)
precondition(poses.last!.lift == 0 && poses.last!.heart == 0)
// Check real hit testing on a scaled, flipped desktop canvas at both extremes of the lean.
let hitContext = CGContext(
    data: nil, width: 720, height: 640, bitsPerComponent: 8, bytesPerRow: 2880,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
hitContext.translateBy(x: 0, y: 640)
hitContext.scaleBy(x: 2, y: -2)
func hit(_ x: CGFloat, _ y: CGFloat, _ n: Int) -> CGPoint? {
    SiameseIdle.draw(
        in: hitContext, bounds: CGRect(x: 0, y: 0, width: 360, height: 320),
        time: CGFloat(n) / 60, pet: poses[n], cursor: CGPoint(x: x, y: y))
}
for n in [0, 64, 93, 168, 219, 408] {
    let point = hit(145, 107, n)!
    precondition(abs(point.x - 125 * 1254 / 320) < 0.01)
    precondition(hit(30, 30, n) == nil && hit(145, 220, n) == nil && hit(157, 259, n) == nil)
}
var hover = SiamesePetting()
for i in 0...60 {
    let point = CGPoint(x: 435 + i % 2, y: 398)
    if i < 2 {
        hover.sample(point, at: CGFloat(i) / 60)
    } else {
        hover.sample(CGPoint(x: 436, y: 398), at: CGFloat(i) / 60)
    }
}
precondition(hover.current.lift == 0 && hover.current.heart == 0)
hover.sample(nil, at: 1.01)
precondition(!hover.sample(CGPoint(x: 613, y: 427), at: 1.03))
precondition(hover.sample(CGPoint(x: 577, y: 427), at: 1.05))
let heartCount = zip(poses, poses.dropFirst()).filter { $0.0.heart == 0 && $0.1.heart > 0 }.count
precondition(heartCount >= 2 && heartCount <= 4)
print("Verified face hit region, stationary hover, exit/re-entry, lean, heart cooldown and release")
// Freeze the paw and move the breathing chest behind it. Checking only
// final alpha would miss a transparent arm painted on an opaque torso.
func checkPawCoverage() {
    let pose = SiameseNuzzle().pose(at: 2.1)
    func elbow(at time: CGFloat) -> Data {
        let ctx = CGContext(data: nil, width: 54, height: 46, bitsPerComponent: 8, bytesPerRow: 216,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x: -350, y: -883)
        SiameseIdle.draw(in: ctx, bounds: CGRect(x: 0, y: 0, width: 1254, height: 1254),
                         time: time, nuzzle: pose)
        return pixels(ctx.makeImage()!)
    }
    let first = elbow(at: 0.6)
    precondition(first == elbow(at: 1.9), "Chest shows through the inner elbow")
}
checkPawCoverage()

// Scan the fur below the wrist crease. The old closed elbow outline cut
// through this band on both strokes. Keep the warm shading, but no ink seam.
for time: CGFloat in [1.55, 2.1, 3.2, 4.3] {
    let rgba = pixels(frame(time, 1254, 1254, clear: true, nuzzle: true))
    for y in [930, 940, 950] {
        for x in 345..<415 {
            let i = (y * 1254 + x) * 4
            precondition(rgba[i + 3] == 255, "Hole in raised shoulder")
            precondition(abs(Int(rgba[i]) - Int(rgba[i - 4])) < 45, "Hard outline across the elbow")
        }
    }
}

let nuzzlingMotion = SiameseNuzzle()
let sequence = (0..<count).map { nuzzlingMotion.pose(at: CGFloat($0) / CGFloat(fps)) }
let pairs = zip(sequence, sequence.dropFirst())
precondition(pairs.filter { $0.0.rub == 0 && $0.1.rub > 0 }.count == 2)
precondition(sequence[120].rub > sequence[189].rub && sequence[189].rub > 0.8)
precondition(pairs.allSatisfy { abs($0.0.lift - $0.1.lift) < 0.04 })
precondition(sequence[84].tuck < sequence[84].lift && sequence[120].tuck == 1)
precondition(sequence[105].rub > sequence[105].follow && sequence[139].rub < sequence[139].follow)
for pose in sequence where pose.rub > 0.2 {
    precondition(pose.eyes == 1 && pose.tuck == 1 && pose.lift == 1, "Lost cheek contact during a stroke")
}
precondition(sequence[264].peek == 1 && sequence[264].eyes == 0 && sequence[264].lift == 1)
precondition(sequence[327].lift < 0.01 && sequence[327].settle > 0.9)
precondition(pixels(frame(6.5, 360, 320)) == pixels(frame(6.5, 360, 320, nuzzle: true)))
precondition(pixels(frame(2.1, 360, 320)) != pixels(frame(2.1, 360, 320, nuzzle: true)))
for at: CGFloat in [0.4, 1.13, 2.12, 3.62, 4.56, 5.38] {
    var interrupted = SiameseNuzzle()
    interrupted.interrupt(at: at)
    let before = interrupted.pose(at: at)
    precondition(before.lift == nuzzlingMotion.pose(at: at).lift)
    interrupted.interrupt(at: at + 0.14)
    let after = interrupted.pose(at: at + 0.30)
    precondition(after.lift == 0 && after.tuck == 0 && after.attention == 0 && after.eyes == 0 && after.peek == 0)
}
print("Verified two cheek rubs, wrist timing, interruptions and landing")
let nuzzling = CommandLine.arguments.contains("--nuzzle")
for n in [48, 62, 74, 87, 100, 121, 152, 191, 229, 243, 265, 290, 302, 316, 327, 359] {
    write(frame(CGFloat(n) / 60, 680, 680, nuzzle: true), String(format: "nuzzle-%03d", n))
}
let yawn = SiameseYawn()
let yawns = (0..<count).map { yawn.pose(at: CGFloat($0) / CGFloat(fps)) }
let transitions = zip(yawns, yawns.dropFirst())
precondition(transitions.filter { $0.0.jaw == 0 && $0.1.jaw > 0 }.count == 1)
precondition(transitions.allSatisfy { abs($0.0.jaw - $0.1.jaw) < 0.05 })
precondition(yawns[63].nod > 0.99 && yawns[63].jaw == 0)
precondition(yawns[155].jaw == 1 && yawns[155].chin == 1 && yawns[155].tongue == 1)
precondition(yawns[225].jaw == 0 && yawns[225].nod > 1 && yawns[225].inhale < 0)
precondition(yawns[255].lids > 0.5 && yawns[310].lids == 0)
precondition(pixels(frame(2.6, 360, 320, yawn: true)) != pixels(frame(2.6, 360, 320)))
precondition(pixels(frame(6, 360, 320, yawn: true)) == pixels(frame(6, 360, 320)))
for at: CGFloat in [0.72, 1.63, 2.65, 3.14, 3.87, 4.51] {
    var interrupted = SiameseYawn()
    interrupted.interrupt(at: at)
    precondition(interrupted.pose(at: at) == yawn.pose(at: at))
    interrupted.interrupt(at: at + 0.07)
    precondition(interrupted.pose(at: at + 0.31) == .init())
    var tap = SiameseTyping()
    tap.press(.j, at: at)
    for i in 0...19 {
        let t = at + CGFloat(i) / 60
        let pose = interrupted.pose(at: t)
        let cursor = SiameseIdle.draw(
            in: hitContext, bounds: CGRect(x: 0, y: 0, width: 360, height: 320),
            time: t, typing: tap.pose(at: t), yawn: pose, cursor: CGPoint(x: 135, y: 115))
        precondition(cursor != nil, "Lost head tracking while the yawn settled")
    }
}
print("Verified one yawn, jaw and tongue timing, input interruption and full recovery")
let yawning = CommandLine.arguments.contains("--yawn")
for n in [35, 64, 85, 99, 112, 125, 144, 161, 177, 190, 201, 212, 229, 245, 269, 305] {
    write(frame(CGFloat(n) / 60, 680, 680, yawn: true), String(format: "yawn-%03d", n))
}
let stretch = SiameseStretch()
let reaching = stretch.pose(at: 1.03)
precondition(reaching.near > 0 && reaching.far == 0 && reaching.hips > 0 && reaching.bow > 0)
let returning = stretch.pose(at: 4.65)
precondition(returning.far < returning.near && returning.near == 1)
let anticipate = stretch.pose(at: 1.50)
let recover = stretch.pose(at: 5.19)
for p in [anticipate, recover] {
    precondition(p.near > p.far && p.near < 1 && p.far > 0 && p.hips > 0)
}
for tick in 147...245 {
    let hold = stretch.pose(at: CGFloat(tick) / 60)
    precondition(hold.near == 1 && hold.far == 1, "Wrists slipped during the stretch")
}
let deep = stretch.pose(at: 2.75)
precondition(deep.hips == 1 && deep.bow == 1 && deep.press == 1 && deep.eyes == 1 && deep.curl == 1)
precondition(stretch.pose(at: 3.3).press < 0.01 && stretch.pose(at: 3.8).press == 0.8)
precondition(pixels(frame(2.75, 360, 320, stretch: true)) != pixels(frame(2.75, 360, 320)))
precondition(pixels(frame(7, 360, 320, stretch: true)) == pixels(frame(7, 360, 320)))
for start: CGFloat in [0.6, 1.4, 2.7, 4.6, 5.8] {
    var interrupted = stretch
    interrupted.interrupt(at: start)
    interrupted.interrupt(at: start + 0.1)
    precondition(interrupted.pose(at: start) == stretch.pose(at: start))
    precondition(interrupted.pose(at: start + 0.43) == .init())
}
print("Verified staggered reach, planted wrists, two presses, release and interruption")
// Check the projected motion as well as the two physical lengths.
// The 60 Hz limits are in 1254-unit drawing coordinates.
for leading in [true, false] {
    func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }
    var last = stretch.pose(at: 0).leg(leading: leading)
    for tick in 1..<count {
        let leg = stretch.pose(at: CGFloat(tick) / CGFloat(fps)).leg(leading: leading)
        let upper = hypot(distance(leg.shoulder, leg.elbow), leg.elbowDepth)
        let lower = hypot(distance(leg.elbow, leg.wrist), leg.wristDepth - leg.elbowDepth)
        precondition(abs(upper - (leading ? 167 : 204)) < 0.01 && abs(lower - (leading ? 221 : 320)) < 0.01,
                     "Foreleg changed length in frame \(tick)")
        precondition(distance(leg.shoulder, last.shoulder) < 3 && distance(leg.elbow, last.elbow) < 4
                     && distance(leg.wrist, last.wrist) < 5, "Foreleg jumped in frame \(tick)")
        if (147...245).contains(tick) {
            precondition(leg.wrist == last.wrist, "Wrist shifted under load")
        }
        last = leg
    }
}
let stretching = CommandLine.arguments.contains("--stretch")
for n in [20, 53, 73, 90, 107, 123, 135, 165, 191, 222, 249, 268, 285, 304, 331, 365] {
    write(frame(CGFloat(n) / 60, 680, 680, stretch: true), String(format: "stretch-%03d", n))
}
// The ear reacts before the eyes, then the neck turns. The second
// fixation starts while the skull still faces left.
let scan = SiameseLookAround()
let listen = scan.pose(at: 0.38)
let glance = scan.pose(at: 0.59)
let upLeft = scan.pose(at: 1.9)
let change = scan.pose(at: 2.68)
let upRight = scan.pose(at: 3.7)
let downRight = scan.pose(at: 5)
precondition(listen.leftEar < -0.20 && listen.gazeX == 0 && listen.yaw == 0)
precondition(glance.gazeX < -30 && glance.yaw == 0 && glance.shoulder == 0)
precondition(upLeft.yaw < -0.9 && upLeft.pitch < 0 && upLeft.shoulder < 0)
precondition(change.yaw < 0 && change.gazeX > 0 && scan.pose(at: 2.81).blink == 1)
precondition(upRight.yaw > 0.9 && upRight.gazeX > 0 && upRight.shoulder > 0)
precondition(downRight.yaw > 0 && downRight.pitch > 0 && downRight.gazeY > 0)
precondition(pixels(frame(1.9, 360, 320, looking: true)) != pixels(frame(1.9, 360, 320)))
precondition(pixels(frame(7, 360, 320, looking: true)) == pixels(frame(7, 360, 320)))
for time: CGFloat in [0.4, 1.9, 2.81, 3.7, 5, 5.9] {
    var interrupted = scan
    interrupted.interrupt(at: time)
    interrupted.interrupt(at: time + 0.2)
    let pose = interrupted.pose(at: time)
    precondition(pose == scan.pose(at: time) && interrupted.pose(at: time + 0.33) == .init())
    for y: CGFloat in [115, 252] {
        let contact = SiameseIdle.draw(in: hitContext, bounds: CGRect(x: 0, y: 0, width: 360, height: 320),
                                      time: time, lookAround: pose, cursor: CGPoint(x: 145, y: y))
        precondition((contact != nil) == (y == 115))
    }
}
var previous = scan.pose(at: 0)
for n in 1..<count {
    let pose = scan.pose(at: CGFloat(n) / CGFloat(fps))
    precondition(abs(pose.yaw - previous.yaw) < 0.07 && abs(pose.roll - previous.roll) < 0.03,
                 "Sudden head turn in frame \(n)")
    previous = pose
}
print("Verified ear, gaze, neck and shoulder timing, face contact, interruption and recovery")
let looking = CommandLine.arguments.contains("--look-around")
for n in [15, 31, 52, 79, 119, 148, 164, 175, 192, 213, 240, 270, 304, 324, 346, 385] {
    write(frame(CGFloat(n) / 60, 680, 680, looking: true), String(format: "look-%03d", n))
}
// Both paws touch during weight transfer, then only the loaded paw
// spreads. Check the actual targets rather than just the clock phase.
let knead = SiameseKnead()
var lastKnead = knead.pose(at: 0)
var contacts = [Bool]()
for tick in 1..<count {
    let pose = knead.pose(at: CGFloat(tick) / CGFloat(fps))
    precondition(pose.left.lift == 0 || pose.right.lift == 0)
    precondition(pose.left.pressure == 0 || pose.right.pressure == 0)
    for left in [true, false] {
        let paw = left ? pose.left : pose.right
        let last = left ? lastKnead.left : lastKnead.right
        let movement = hypot(paw.offset.x - last.offset.x, paw.offset.y - last.offset.y)
        precondition(movement < 19, "Jump in kneading wrist at frame \(tick)")
        if paw.pressure > 0.9 {
            if last.pressure <= 0.9 { contacts.append(left) }
            let homeX: CGFloat = left ? 410 : 618
            precondition(paw.lift == 0 && paw.glow > 0.5)
            precondition(abs(homeX + paw.offset.x - paw.target.x) < 0.01)
            let homeY: CGFloat = left ? 988 : 970
            precondition(abs(homeY + paw.offset.y + 55 - 7 * paw.pressure - paw.target.y) < 0.01)
        }
    }
    lastKnead = pose
}
precondition(contacts == Array(repeating: [true, false], count: 4).flatMap { $0 })
precondition(pixels(frame(1.25, 360, 320, kneading: true)) != pixels(frame(1.25, 360, 320)))
precondition(pixels(frame(7.5, 360, 320, kneading: true)) == pixels(frame(7.5, 360, 320)))
for time: CGFloat in [0.57, 1.24, 1.84, 3.05, 4.39, 5.67, 6.33] {
    var interrupted = knead
    interrupted.interrupt(at: time)
    interrupted.interrupt(at: time + 0.1)
    precondition(interrupted.pose(at: time) == knead.pose(at: time))
    precondition(interrupted.pose(at: time + 0.33) == .init())
}
print("Verified four alternating pairs, contact glow, wrist travel, interruptions and release")
let kneading = CommandLine.arguments.contains("--knead")
for n in [18, 45, 60, 72, 83, 91, 101, 114, 130, 149, 183, 257, 334, 361, 386, 417] {
    write(frame(CGFloat(n) / 60, 680, 680, kneading: true), String(format: "knead-%03d", n))
}
let groom = SiameseLickPaw()
var previousGroom = groom.pose(at: 0)
var lickCount = 0
for n in 1...count {
    let pose = groom.pose(at: CGFloat(n) / CGFloat(fps))
    if previousGroom.tongue == 0 && pose.tongue > 0 { lickCount += 1 }
    if pose.tongue > 0 {
        precondition(pose.focus == 1 && pose.lift == 1 && pose.curl == 1)
        precondition(pose.eyes > 0.75 && pose.peek == 0)
    }
    let delta = hypot(pose.paw.x - previousGroom.paw.x, pose.paw.y - previousGroom.paw.y)
    precondition(delta < 14, "Wrist jumped at frame \(n)")
    previousGroom = pose
}
precondition(lickCount == 3 && previousGroom == .init())
let pawGlance = groom.pose(at: 3.5)
precondition(pawGlance.peek == 1 && pawGlance.eyes < 0.5 && pawGlance.tongue == 0)
for time: CGFloat in [0.45, 1.12, 1.91, 2.76, 3.55, 4.48, 5.78, 6.3] {
    var interrupted = groom
    interrupted.interrupt(at: time)
    interrupted.interrupt(at: time + 0.1)
    precondition(interrupted.pose(at: time) == groom.pose(at: time))
    precondition(interrupted.pose(at: time + 0.11).tongue == 0)
    precondition(interrupted.pose(at: time + 0.46) == .init())
}
print("Verified three licks, glance, wrist travel, interruptions and release")
let licking = CommandLine.arguments.contains("--lick-paw")
for n in [25, 54, 67, 83, 96, 112, 124, 134, 165, 181, 212, 265, 303, 328, 349, 383] {
    write(frame(CGFloat(n) / 60, 680, 680, licking: true), String(format: "lick-%03d", n))
}
let tailWatch = SiameseIdleMotion(.lookAtTail)
let trustBlink = SiameseIdleMotion(.slowBlink)
let mousePat = SiameseIdleMotion(.patMouse)
let notice = tailWatch.pose(at: 0.71).look
let inspectTail = tailWatch.pose(at: 3.0)
let followTail = tailWatch.pose(at: 4.96)
precondition(tailWatch.pose(at: 0.3).rise > 0 && notice.gazeX > 25 && notice.yaw == 0)
precondition(inspectTail.look.yaw > 0.9 && inspectTail.hook == 1)
precondition(followTail.tip.y > inspectTail.tip.y + 100 && followTail.look.pitch > 0.5)
precondition(trustBlink.pose(at: 1.0).look.blink == 0 && trustBlink.pose(at: 2.8).look.blink == 1)
precondition(trustBlink.pose(at: 4.1).heart > 0 && trustBlink.pose(at: 4.1).look.blink < 1)
var taps = 0
var lastPat = mousePat.pose(at: 0)
for tick in 1...count {
    let pose = mousePat.pose(at: CGFloat(tick) / CGFloat(fps))
    if pose.press == 1 && lastPat.press < 1 { taps += 1 }
    if pose.press == 1 {
        precondition(pose.reach == 1 && pose.paw.y > 1010 && abs(pose.paw.x - 139) < 1)
    }
    precondition(hypot(pose.paw.x - lastPat.paw.x, pose.paw.y - lastPat.paw.y) < 13)
    lastPat = pose
}
precondition(taps == 2 && mousePat.pose(at: 2.94).paw.y < 920)
for animation in [tailWatch, trustBlink, mousePat] {
    precondition(animation.pose(at: 0) == .init() && animation.pose(at: 7.8) == .init())
    for t: CGFloat in [0.61, 1.44, 2.24, 3.41, 4.26, 5.03, 6.74] {
        var stopped = animation
        stopped.interrupt(at: t)
        stopped.interrupt(at: t + 0.18)
        precondition(stopped.pose(at: t) == animation.pose(at: t))
        precondition(stopped.pose(at: t + 0.74) == .init())
    }
}
print("Verified tail tracking, slow blink, two mouse taps and return to idle")
let actions = ["--look-at-tail": tailWatch, "--slow-blink": trustBlink, "--pat-mouse": mousePat]
let demo = CommandLine.arguments.dropFirst(2).compactMap { actions[$0] }.first
let patting = demo?.action == .patMouse
if demo != nil || typing || petting || nuzzling || yawning || stretching || looking || kneading || licking || CommandLine.arguments.contains("--frames") {
    for n in 0..<count {
        autoreleasepool {
            let time = CGFloat(n) / CGFloat(fps)
            let pet = petting ? poses[n] : .init()
            let small = pixels(frame(time, 360, 320, clear: true, typing: typing, pet: pet, nuzzle: nuzzling, yawn: yawning, stretch: stretching, looking: looking, kneading: kneading, licking: licking, demo: demo))
            for y in 0..<320 {
                for x in [20, 339] { precondition(small[(y * 360 + x) * 4 + 3] == 0, "Clipped at side") }
            }
            for x in 0..<360 {
                for y in [0, 319] { precondition(small[(y * 360 + x) * 4 + 3] == 0, "Clipped vertically") }
            }
            if let demo {
                let pose = demo.pose(at: time)
                func sample(_ point: CGPoint) -> Int {
                    let x = 20 + Int(point.x * 320 / 1254)
                    let y = Int(point.y * 320 / 1254)
                    return 4 * (y * 360 + x)
                }
                if pose.rise == 1 {
                    let tip = sample(pose.tip)
                    precondition(small[tip + 3] == 255 && small[tip + 1] < 140, "Missing tail tip at frame \(n)")
                }
                if patting && pose.reach > 0.12 {
                    for step in 0...24 {
                        let u = CGFloat(step) / 24
                        let x = pose.elbow.x + (pose.paw.x - pose.elbow.x) * u
                        let y = pose.elbow.y + (pose.paw.y - pose.elbow.y) * u
                        let i = sample(CGPoint(x: x, y: y))
                        for dx in -3...3 {
                            precondition(small[i + 4 * dx + 3] == 255, "Gap in mouse paw at frame \(n)")
                        }
                        if u > 0.65 { precondition(small[i + 1] < 140, "Broken wrist at frame \(n)") }
                    }
                    if pose.press == 1 {
                        let contact = sample(CGPoint(x: 125, y: 1041))
                        precondition(small[contact + 1] < 110, "Missed mouse at frame \(n)")
                    }
                }
            }
            if licking && !typing {
                let pose = groom.pose(at: time)
                // An opaque chest can hide a disconnected foreleg. Follow a
                // strip of dark fur all the way from the elbow into the paw.
                let elbow = CGPoint(x: 318, y: 968 - 88 * pose.lift)
                for step in 0...24 where pose.lift >= 0.15 {
                    let u = CGFloat(step) / 24
                    let x = elbow.x + (pose.paw.x - 25 - elbow.x) * u
                    let y = elbow.y + (pose.paw.y + 8 - elbow.y) * u
                    let center = Int(y * 320 / 1254) * 360 + 20 + Int(x * 320 / 1254)
                    // Allow for the thin gold highlight on the knuckles.
                    let fur = (-4...4).filter { dx in
                        let i = (center + dx) * 4
                        return small[i + 3] == 255 && small[i + 1] < 125
                    }
                    precondition(fur.count >= 4, "Missing dark foreleg at frame \(n), step \(step)")
                }
                if pose.tongue == 1 {
                    // Sample just inside the tongue tip at the moving contact point.
                    let x = 20 + Int((pose.contact.x + 2) * 320 / 1254)
                    let y = Int((pose.contact.y - 8) * 320 / 1254)
                    let tip = (y * 360 + x) * 4
                    precondition(small[tip] > 190 && small[tip + 1] < 190 && small[tip + 3] == 255,
                                 "Missing tongue at paw in frame \(n)")
                }
            }
            if kneading && !typing {
                let pose = knead.pose(at: time)
                for left in [true, false] {
                    let paw = left ? pose.left : pose.right
                    let x: CGFloat = left ? 410 : 618
                    let y: CGFloat = left ? 988 : 970
                    let elbowX: CGFloat = left ? 350 : 688
                    for step in 0...16 {
                        let u = CGFloat(step) / 16
                        let sx = Int((elbowX + (x + paw.offset.x - elbowX) * u) * 320 / 1254) + 20
                        let sy = Int((775 + (y + paw.offset.y - 775) * u) * 320 / 1254)
                        for dx in -2...2 {
                            precondition(small[(sy * 360 + sx + dx) * 4 + 3] == 255, "Gap in paw at frame \(n)")
                        }
                    }
                }
                for y in 275..<292 {
                    let row = ((y * 360 + 239) * 4)..<((y * 360 + 252) * 4)
                    precondition(first[row] == small[row], "Keyboard moved during kneading")
                }
            } else if stretching && !typing {
                // The paws slide left. Check the unobstructed keys at the right.
                for y in 267..<287 {
                    let row = ((y * 360 + 244) * 4)..<((y * 360 + 257) * 4)
                    precondition(first[row] == small[row], "Moving keyboard during stretch")
                }
                func alpha(_ x: Int, _ y: Int) -> UInt8 {
                    small[((y * 320 / 1254) * 360 + 20 + x * 320 / 1254) * 4 + 3]
                }
                let pose = stretch.pose(at: time)
                for leading in [true, false] {
                    let leg = pose.leg(leading: leading)
                    for (a, b) in [(leg.shoulder, leg.elbow), (leg.elbow, leg.wrist)] {
                        for sample in 0...20 {
                            let u = CGFloat(sample) / 20
                            let x = Int(a.x + (b.x - a.x) * u)
                            let y = Int(a.y + (b.y - a.y) * u)
                            precondition(alpha(x, y) == 255, "Gap in foreleg at \(x),\(y) in frame \(n)")
                        }
                    }
                }
                if (147...246).contains(n) {
                    // Full extension: the two paws are offset at the left,
                    // with the low shoulder and the planted back foot visible.
                    for (x, y) in [(198, 954), (390, 984), (556, 919), (803, 819), (1008, 952)] {
                        precondition(alpha(x, y) == 255, "Missing limb at \(x),\(y) in frame \(n)")
                    }
                    precondition(alpha(918, 108) == 255, "Tail did not curl over the back")
                }
            } else if !typing {
                // The support paw and keyboard stay grounded during nuzzling and grooming.
                for (x, y) in [(124, 250), (176, 249)] where !(nuzzling || licking || patting) || x == 176 {
                    for k in (y - 3)...(y + 3) {
                        let paw = ((k * 360 + x - 4) * 4)..<((k * 360 + x + 4) * 4)
                        precondition(first[paw] == small[paw], "Moving paw contact")
                    }
                }
                for y in 262..<308 {
                    // The back row at x=102...140 is covered by the resting paw.
                    // The shadow also grazes the adjacent pixel on the first row during lift.
                    let pawEdge = y == 262 ? 101 : 102
                    // The wider paw shadow on landing covers one more pixel at (141, 262).
                    let shadowEnd = licking && y == 262 && groom.pose(at: time).settle > 0 ? 142 : 141
                    let spans = patting && y < 270 ? [150..<242] : (nuzzling || licking) && y < 268 ? [87..<pawEdge, shadowEnd..<242] : [87..<242]
                    for span in spans {
                        let row = ((y * 360 + span.lowerBound) * 4)..<((y * 360 + span.upperBound) * 4)
                        precondition(first[row] == small[row], "Moving keyboard")
                    }
                }
            }
            write(frame(time, 960, 960, typing: typing, pet: pet, nuzzle: nuzzling, yawn: yawning, stretch: stretching, looking: looking, kneading: kneading, licking: licking, demo: demo), String(format: "frame-%03d", n))
        }
    }
    print("Validated \(count) frames in the 360 x 320 desktop canvas and exported 960px previews")
}
