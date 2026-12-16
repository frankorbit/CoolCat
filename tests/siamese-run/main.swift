import CoreGraphics
import Foundation
import ImageIO

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let run = SiameseRun(cycles: 3)

func canvas(_ w: Int, _ h: Int) -> CGContext {
    let g = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
    g.translateBy(x: 0, y: CGFloat(h))
    g.scaleBy(x: 1, y: -1)
    return g
}
func draw(_ t: CGFloat, _ i: Int, follow: Bool) {
    let width = follow ? 1248 : 1824
    let height = follow ? 792 : 528
    let g = canvas(width, height)
    g.setFillColor(red: 0.857, green: 0.956, blue: 0.899, alpha: 1)
    g.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let pose = run.pose(at: t)
    let scale: CGFloat = follow ? 4.95 : 2.05
    let x = CGFloat(width) / 2 + (follow ? 0 : scale * (run.distance / 2 - pose.distance))
    SiameseRunArt.draw(in: g, feet: CGPoint(x: x, y: follow ? 718 : 396), scale: scale, facing: -1, time: t, pose: pose)
    let file = directory.appendingPathComponent(String(format: "%04d.png", i))
    let dst = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dst))
}
func legs(_ pose: SiameseRun.Pose) -> [SiameseRun.Leg] {
    [pose.front, pose.farFront, pose.rear, pose.farRear]
}

// Match the preview's 360 x 320 panel. Check every joint on a connected
// opaque silhouette after excluding shadows and two pixels of edge coverage.
func verify(_ pose: SiameseRun.Pose, _ t: CGFloat, _ facing: CGFloat) {
    let width = 360
    let height = 320
    let g = canvas(width, height)
    let unit: CGFloat = 0.91 * 360 / 244
    let y = 320 - 12 * unit
    SiameseRunArt.draw(in: g, feet: CGPoint(x: 180, y: y), scale: unit, facing: facing, time: t, pose: pose)
    let bytes = g.data!.assumingMemoryBound(to: UInt8.self)
    let count = width * height
    func pixel(_ p: CGPoint) -> Int {
        let col = Int(180 - facing * p.x * unit / SiameseRun.units)
        let row = Int(y + (p.y - 470) * unit / SiameseRun.units)
        return row * width + col
    }
    var solid = [Bool](repeating: false, count: count)
    for i in 0..<count where bytes[4 * i + 3] >= 250 {
        precondition(i % width > 2 && i % width < width - 3 && i > 3 * width && i < count - 3 * width, "Cropped at \(t)")
        solid[i] =
            bytes[4 * (i - 2) + 3] >= 250 && bytes[4 * (i + 2) + 3] >= 250 && bytes[4 * (i - 2 * width) + 3] >= 250
            && bytes[4 * (i + 2 * width) + 3] >= 250
    }
    var joined = [Bool](repeating: false, count: count)
    var stack = [pixel(pose.shoulder)]
    while let i = stack.popLast() {
        if !solid[i] { continue }
        solid[i] = false
        joined[i] = true
        stack.append(i - 1)
        stack.append(i + 1)
        stack.append(i - width)
        stack.append(i + width)
    }
    for point in [pose.head, pose.hip, pose.waist, pose.tailTip]
        + legs(pose).flatMap({ [$0.root, $0.joint, $0.wrist, $0.toe] })
    {
        precondition(joined[pixel(point)], "Disconnected at \(t) \(point) \(facing)")
    }
}

// Exercise the sore limb without gauze or the other legs masking a gap.
// Check the projected thickness on either side of each bone through the fold.
let artContext = canvas(40, 40)
var previous = run.pose(at: SiameseRun.launch + SiameseRun.period, limp: true)
var loaded = 0
for i in 1...240 {
    let t = SiameseRun.launch + (1 + CGFloat(i) / 240) * SiameseRun.period
    let hurt = run.pose(at: t, limp: true)
    let leg = hurt.front
    if leg.planted {
        loaded += 1
        precondition(leg.toe == run.pose(at: t).front.toe, "Moved the planted paw")
    }
    let old = previous.front
    precondition(hypot(leg.wrist.x - old.wrist.x, leg.wrist.y - old.wrist.y) < 12, "Wrist jumped at \(t)")
    precondition(hypot(leg.wrist.x - leg.joint.x, leg.wrist.y - leg.joint.y) > 35, "Wrist folded into elbow")
    let art = SiameseRunArt(g: artContext, time: t, p: hurt, jump: nil)
    let shape = art.limb(leg, fore: true)
    for (a, b) in [(leg.root, leg.joint), (leg.joint, leg.wrist), (leg.wrist, leg.toe)] {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        for j in 0...10 {
            let u = CGFloat(j) / 10
            for side: CGFloat in [-11, 0, 11] {
                let q = CGPoint(x: a.x + u * dx - dy * side / length, y: a.y + u * dy + dx * side / length)
                precondition(shape.contains(q), "Sore foreleg pinched at \(t), \(q)")
            }
        }
    }
    if i % 2 == 0 {
        verify(hurt, t, -1)
        verify(hurt, t, 1)
    }
    previous = hurt
}
precondition(loaded > 0 && loaded < 48)
print("Limp: stable contacts, continuous foreleg width, both directions, 240 samples")

for count in 0...3 {
    let route = SiameseRun(cycles: count)
    var last = route.pose(at: 0)
    for i in 1...Int(240 * (route.arrival + 1)) {
        let t = CGFloat(i) / 240
        let p = route.pose(at: t)
        precondition(p.distance >= last.distance - 1e-8 && p.distance <= route.distance + 1e-8)
        precondition(abs(route.distance(at: t) - p.distance) < 1e-8)
        for (a, b) in zip(legs(last), legs(p)) {
            if a.planted && b.planted {
                let drift = b.toe.x - a.toe.x - (p.distance - last.distance) * SiameseRun.units
                precondition(abs(drift) < 1e-6 && abs(b.toe.y - a.toe.y) < 1e-6, "Slipping at \(t)")
            }
            precondition(b.toe.y <= 455.001 && b.wrist.y < 459, "Ground penetration at \(t) \(b)")
            precondition(hypot(a.toe.x - b.toe.x, a.toe.y - b.toe.y) < 24, "Jump at \(t)")
        }
        if i % 4 == 0 {
            verify(p, t, -1)
            verify(p, t, 1)
        }
        last = p
    }
    precondition(last.distance == route.distance && legs(last).allSatisfy(\.planted))
}
let keys = (0..<4).map { SiameseRun.launch + (1.25 + CGFloat($0) / 4) * SiameseRun.period }
let poses = keys.map { run.pose(at: $0) }
precondition(poses[0].rear.planted && !poses[0].front.planted)
precondition(legs(poses[1]).allSatisfy { !$0.planted } && poses[1].front.toe.x < -240 && poses[1].rear.toe.x > 310)
precondition(poses[2].front.planted && poses[2].farFront.planted && !poses[2].rear.planted)
precondition(poses[3].rear.planted && poses[3].farRear.planted && poses[3].waist.y < poses[3].shoulder.y)
print("Run: four poses, continuity, contacts, connected joints, clipping and stops verified in both directions")
if CommandLine.arguments.contains("--frames") {
    for i in 0..<234 { draw(CGFloat(i) / 60, i, follow: false) }
} else if CommandLine.arguments.contains("--slow") {
    for i in 0..<462 { draw(0.36 + CGFloat(i) / 180, i, follow: true) }
} else {
    for (i, t) in keys.enumerated() { draw(t, i, follow: true) }
}
