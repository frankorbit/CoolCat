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
    let g = canvas(1152, 900)
    let bounds = CGRect(x: 0, y: 0, width: 1152, height: 900)
    g.setFillColor(red: 0.857, green: 0.956, blue: 0.899, alpha: 1)
    g.fill(bounds)
    SiamesePeek(at: t).draw(in: g, bounds: bounds)
    let file = directory.appendingPathComponent(String(format: "%04d.png", i))
    let dst = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dst))
}

let bounds = CGRect(x: 0, y: 0, width: 360, height: 320)
func verify(_ p: SiamesePeek, at t: CGFloat) {
    let g = canvas(360, 320)
    p.draw(in: g, bounds: bounds)
    let buf = g.data!.assumingMemoryBound(to: UInt8.self)
    let transform = p.transform(in: bounds)
    func solid(_ pt: CGPoint) -> Bool {
        let q = pt.applying(transform)
        guard bounds.contains(q) else { return false }
        return buf[4 * (Int(q.y) * 360 + Int(q.x)) + 3] >= 246
    }
    for i in 0..<(360 * 320) where buf[i * 4 + 3] > 230 {
        let x = i % 360
        let y = i / 360
        // The rim may touch its own boundary. Ears and whiskers must
        // never be clipped at either end of the opening.
        if p.edge == .bottom {
            precondition(x > 0 && x < 359 && y > 0, "Bottom crop at \(t)")
        } else {
            precondition(y > 0 && y < 319, "Side crop at \(t)")
        }
    }
    if p.reveal > 0.93 {
        precondition(solid(p.head))
        for x in [-p.pawSpacing, p.pawSpacing] {
            for y in stride(from: -43, through: 5, by: 2) {
                precondition(solid(CGPoint(x: x, y: CGFloat(y))), "Broken grip at \(t)")
            }
        }
    }
}

let keys: [CGFloat] = [1.05, 2.23, 5.2, 8.43]
let poses = keys.map { SiamesePeek(at: $0) }
precondition(poses[0].edge == .bottom && poses[0].head.y > -60 && poses[1].head.y < -125)
precondition(poses[2].edge == .left && poses[3].edge == .right && poses[3].wink == 1 && poses[3].blink == 0)
let waiting = SiamesePeek(at: 90)
precondition(waiting.edge == .bottom && waiting.reveal == 1 && waiting.pawA == 1 && waiting.pawB == 1)
var last = SiamesePeek(at: 0)
for i in 1...2400 {
    let time = CGFloat(i) / 240
    let p = SiamesePeek(at: time)
    if last.edge != p.edge || i == 2400 {
        precondition(last.rim < 0.003 && p.rim < 0.003 && p.reveal == 0)
    } else {
        precondition(hypot(last.head.x - p.head.x, last.head.y - p.head.y) < 7)
    }
    if i % 4 == 0 { verify(p, at: time) }
    last = p
}
for pose in poses.dropFirst() {
    var input = SiamesePeek.Interaction()
    let center = pose.head.applying(pose.transform(in: bounds))
    let cursor = CGPoint(x: center.x + 113, y: center.y - 36)
    for i in 0...20 { input.update(at: CGFloat(i) / 60, pose: pose, cursor: cursor, bounds: bounds) }
    precondition(input.tracking.x > 0.7 && input.tracking.y < 0)
    var peak: CGFloat = 0
    for i in 21...150 {
        input.update(at: CGFloat(i) / 60, pose: pose, cursor: center, bounds: bounds)
        peak = max(peak, input.shy)
        if i > 110 { precondition(input.shy == 0) }
    }
    precondition(peak > 0.99)
}
print("Peek: 2400 motion samples, 600 renders, 3 edges, eye tracking, wink and duck passed")
if CommandLine.arguments.contains("--frames") {
    for i in 0..<600 { draw(CGFloat(i) / 60, i) }
} else if CommandLine.arguments.contains("--slow") {
    for i in 0..<900 { draw(CGFloat(i) / 90, i) }
} else {
    for (i, t) in keys.enumerated() { draw(t, i) }
}
