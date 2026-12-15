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
func draw(_ t: CGFloat, _ i: Int) {
    let g = canvas(1536, 1100)
    let bounds = CGRect(x: 0, y: 0, width: 1536, height: 1100)
    g.setFillColor(red: 0.857, green: 0.956, blue: 0.899, alpha: 1)
    g.fill(bounds)
    SiameseSit(at: t).draw(in: g, bounds: bounds)
    let file = directory.appendingPathComponent(String(format: "%04d.png", i))
    let dst = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dst))
}

// Verify actual opaque connections at desktop size, with two pixels
// eroded from every edge to exclude shadows or slivers of overlap.
func verify(_ pose: SiameseSit, _ facing: CGFloat) {
    let width = 360
    let height = 320
    let t = pose.time
    let g = canvas(width, height)
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    let unit = min(bounds.width / SiameseSit.stage.width, bounds.height / SiameseSit.stage.height)
    let anchor = CGPoint(
        x: bounds.midX + facing * unit * SiameseSit.stage.width / 2,
        y: bounds.maxY - unit * (SiameseSit.stage.height - SiameseSit.topInset))
    pose.draw(in: g, bounds: bounds, facing: facing)
    let bytes = g.data!.assumingMemoryBound(to: UInt8.self)
    let count = width * height
    func pixel(_ p: CGPoint) -> Int {
        let col = Int(anchor.x - facing * p.x * unit)
        let row = Int(anchor.y + p.y * unit)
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

    let points =
        [
            pose.head, pose.hip, pose.front, pose.farFront, pose.rear.paw, pose.farRear.paw,
            pose.rear.knee, pose.farRear.knee, pose.rear.hock, pose.farRear.hock,
        ] + pose.tail
    for point in points {
        precondition(joined[pixel(point)], "Disconnected at \(t), \(point), \(facing)")
    }
}

var last = SiameseSit(at: 0)
for i in 1...960 {
    let pose = SiameseSit(at: CGFloat(i) / 240)
    precondition(pose.front == last.front && pose.farFront == last.farFront)
    precondition(pose.rear.planted || pose.farRear.planted)
    for (a, b) in [(last.rear, pose.rear), (last.farRear, pose.farRear)] {
        if a.planted && b.planted { precondition(a.paw == b.paw) }
        precondition(b.paw.y <= 465 && hypot(a.paw.x - b.paw.x, a.paw.y - b.paw.y) < 4)
    }
    for (a, b) in zip(last.tail, pose.tail) {
        precondition(hypot(a.x - b.x, a.y - b.y) < 5 && b.y < 465)
    }
    if i % 4 == 0 {
        verify(pose, -1)
        verify(pose, 1)
    }
    last = pose
}
let keys: [CGFloat] = [0.12, 0.94, 1.59, 3.0]
let poses = keys.map { SiameseSit(at: $0) }
precondition(poses[0].hip.y < poses[1].hip.y && poses[1].hip.y < poses[2].hip.y)
precondition(poses[2].tail.last!.x > 610 && poses[3].tail.last!.x < 345 && poses[3].tilt == 1)
print("Sit: 960 motion samples and 480 opaque silhouette checks passed in both directions")
if CommandLine.arguments.contains("--frames") {
    for i in 0..<240 { draw(CGFloat(i) / 60, i) }
} else if CommandLine.arguments.contains("--slow") {
    for i in 0..<540 { draw(CGFloat(i) / 180, i) }
} else {
    for (i, t) in keys.enumerated() { draw(t, i) }
}
