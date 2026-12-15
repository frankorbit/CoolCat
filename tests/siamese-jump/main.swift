import CoreGraphics
import Foundation
import ImageIO

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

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
    let width = follow ? 800 : 1420
    let height = follow ? 560 : 890
    let g = canvas(width, height)
    let frame = SiameseJump(at: t)
    g.setFillColor(red: 0.857, green: 0.956, blue: 0.899, alpha: 1)
    g.fill(CGRect(x: 0, y: 0, width: width, height: height))
    if follow {
        let origin = CGPoint(x: 400, y: 512)
        SiameseRunArt.draw(
            in: g, feet: origin, scale: SiameseRun.units, facing: -1, time: t,
            pose: frame.pose, jump: frame.detail)
    } else {
        frame.draw(in: g, bounds: CGRect(x: 0, y: 0, width: width, height: height), facing: -1)
    }
    let file = directory.appendingPathComponent(String(format: "%04d.png", i))
    let dst = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dst))
}

func legs(_ pose: SiameseRun.Pose) -> [SiameseRun.Leg] {
    [pose.front, pose.farFront, pose.rear, pose.farRear]
}

// Check the real drawing on a transparent background in both directions.
// Exclude shadows and erode the silhouette by two pixels before checking
// each joint for a solid connection back to the chest.
func verify(_ jump: SiameseJump, _ facing: CGFloat) {
    let pose = jump.pose
    let t = jump.time
    let width = 580
    let height = 364
    let g = canvas(width, height)
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    let unit = min(bounds.width / SiameseJump.stage.width, bounds.height / SiameseJump.stage.height)
    let x = SiameseJump.start.x - jump.travel - SiameseJump.stage.width / 2
    let y = SiameseJump.start.y - jump.rise - SiameseJump.stage.height / 2
    let anchor = CGPoint(x: bounds.midX - facing * x * unit, y: bounds.midY + y * unit)
    SiameseRunArt.draw(
        in: g, feet: anchor, scale: unit * SiameseRun.units, facing: facing,
        time: t, pose: pose, jump: jump.detail)
    let bytes = g.data!.assumingMemoryBound(to: UInt8.self)
    let count = width * height
    func pixel(_ p: CGPoint) -> Int {
        let col = Int(anchor.x - facing * p.x * unit)
        let row = Int(anchor.y + (p.y - 470) * unit)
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

let keys: [CGFloat] = [0.66, SiameseJump.takeoff, 1.32, 1.47]
let poses = keys.map { SiameseJump(at: $0).pose }
precondition(legs(poses[0]).allSatisfy(\.planted) && poses[0].shoulder.y > 365)
precondition(poses[1].rear.planted && !poses[1].front.planted && poses[1].head.y < 180)
precondition(legs(poses[2]).allSatisfy { !$0.planted } && poses[2].front.toe.x < -200)
precondition(poses[3].front.planted && poses[3].farFront.planted && !poses[3].rear.planted)
var previous = SiameseJump(at: 0)
for i in 1...600 {
    let t = CGFloat(i) / 240
    let jump = SiameseJump(at: t)
    precondition(jump.travel >= previous.travel && jump.travel <= SiameseJump.distance)
    for (a, b) in zip(legs(previous.pose), legs(jump.pose)) {
        let dx = b.toe.x - a.toe.x - (jump.travel - previous.travel)
        let dy = b.toe.y - a.toe.y - (jump.rise - previous.rise)
        if a.planted && b.planted {
            precondition(hypot(dx, dy) < 1e-6, "Slip at \(t)")
        }
        precondition(hypot(dx, dy) < 18, "Discontinuity at \(t)")
        let toeX = b.toe.x - jump.travel + SiameseJump.distance
        let floor: CGFloat = toeX < 161 ? SiameseJump.height : 0
        precondition(b.toe.y - jump.rise + floor <= 455.01, "Crossed surface at \(t)")
    }
    if i % 4 == 0 {
        verify(jump, -1)
        verify(jump, 1)
    }
    previous = jump
}
precondition(previous.travel == SiameseJump.distance && previous.rise == SiameseJump.height)
precondition(legs(previous.pose).allSatisfy(\.planted))
print("Jump: 600 motion samples, 300 mirrored renders, contact, continuity, clearance and joints passed")
if CommandLine.arguments.contains("--frames") {
    for i in 0..<162 { draw(CGFloat(i) / 60, i, follow: false) }
} else if CommandLine.arguments.contains("--slow") {
    for i in 0..<360 { draw(0.2 + CGFloat(i) / 180, i, follow: false) }
} else {
    for (i, t) in keys.enumerated() { draw(t, i, follow: true) }
}
