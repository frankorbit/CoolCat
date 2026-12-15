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
let keys: [CGFloat] = [2.59, 1.26, 1.8, 1.5, 2.6, 1.24, 1.36, 1.38, 1.12, 1.075, 1.23, 1.73, 1.5, 1.98]
func draw(_ action: SiameseAction, _ t: CGFloat, _ i: Int) {
    let g = canvas(900, 760)
    let bounds = CGRect(x: 0, y: 0, width: 900, height: 760)
    g.setFillColor(red: 0.857, green: 0.956, blue: 0.899, alpha: 1)
    g.fill(bounds)
    action.frame(at: t).draw(in: g, bounds: bounds)
    let file = directory.appendingPathComponent(String(format: "%04d.png", i))
    let dst = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dst))
}
let width = 360
let height = 304
let scale = CGFloat(width) / SiameseActionFrame.stage.width
let bounds = CGRect(x: 0, y: 0, width: width, height: height)
let g = canvas(width, height)
let bytes = g.data!.assumingMemoryBound(to: UInt8.self)
func check(_ f: SiameseActionFrame) {
    g.clear(bounds)
    f.draw(in: g, bounds: bounds)
    let tag = "\(f.action) @ \(f.time)"
    func solid(_ n: Int) -> Bool { bytes[n * 4 + 3] >= 235 }
    func index(_ p: CGPoint) -> Int {
        let d = p.applying(f.transform)
        let x = Int(CGFloat(width) / 2 + d.x * scale)
        let y = Int(CGFloat(height) + (d.y - 560) * scale)
        precondition((1..<width - 1).contains(x) && (1..<height - 1).contains(y), tag)
        return y * width + x
    }
    // A continuous opaque path must lead from the chest to every joint.
    var visited = [Bool](repeating: false, count: width * height)
    var queue = [index(f.shoulder)]
    visited[queue[0]] = true
    var i = 0
    while i < queue.count {
        let n = queue[i]
        i += 1
        if n < width || n >= width * (height - 1) || n % width == 0 || n % width == width - 1 {
            precondition(f.action == .tap || f.action == .kick, "Clipped silhouette: " + tag)
            continue
        }
        for j in [n - 1, n + 1, n - width, n + width] where !visited[j] && solid(j) {
            visited[j] = true
            queue.append(j)
        }
    }
    for p in f.points { precondition(visited[index(p)] && solid(index(p)), "Disconnected joint: " + tag) }
    if f.action == .climb || f.action == .wave {
        // A connected outline alone can hide a paper-thin or hollow elbow.
        let pose = f.pose
        let limbs = f.action == .wave ? [pose.farFront] : [pose.front, pose.farFront, pose.rear, pose.farRear]
        for leg in limbs {
            let joints = [leg.root, leg.joint, leg.wrist, leg.toe]
            for (a, b) in zip(joints, joints.dropFirst()) {
                for k in 0...8 {
                    let t = CGFloat(k) / 8
                    let p = a.shifted((b.x - a.x) * t, (b.y - a.y) * t)
                    for d in [
                        CGPoint.zero, CGPoint(x: -5, y: 0), CGPoint(x: 5, y: 0), CGPoint(x: 0, y: -5), CGPoint(x: 0, y: 5),
                    ] {
                        precondition(solid(index(p.shifted(d.x, d.y))), "Thin joint: " + tag)
                    }
                }
            }
        }
    }
    if f.action == .butterfly { precondition(abs(f.prop.x) < 408 && f.prop.y > -158, tag) }
}
func checkContacts() {
    func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
    let tap = SiameseAction.tap.frame(at: 1.01)
    precondition(distance(tap.farFront.toe, tap.prop) < 42)
    let kick = SiameseAction.kick.frame(at: 1.05)
    precondition(distance(kick.rear.toe, kick.prop) < 40)
    let hunt = SiameseAction.butterfly.frame(at: 1.98)
    precondition(distance(hunt.farFront.toe.applying(hunt.transform), hunt.prop) < 50)
    for j in 0..<240 {
        let t = CGFloat(j) / 60
        let climb = SiameseAction.climb.frame(at: t)
        let paws = [climb.front, climb.farFront, climb.rear, climb.farRear].map { $0.toe.applying(climb.transform) }
        var locked = [Bool]()
        for (index, paw) in paws.enumerated() {
            let x: CGFloat = index.isMultiple(of: 2) ? -116 : -136
            let base: CGFloat = [224.0, 184.5, 381, 420.5][index]
            let y = (paw.y - 470) / 0.83 + 470
            let contact = abs(paw.x - x * 0.83) < 0.001
            locked.append(contact)
            if contact {
                precondition((0...2).contains { abs(y - (base - 79 * CGFloat($0))) < 0.01 })
            }
        }
        precondition((locked[0] || locked[1]) && (locked[2] || locked[3]))
        let stalk = SiameseAction.stalk.frame(at: t)
        let next = SiameseAction.stalk.frame(at: t + 1 / 60)
        let planted = zip(
            [stalk.front, stalk.farFront, stalk.rear, stalk.farRear],
            [next.front, next.farFront, next.rear, next.farRear]
        ).filter {
            distance($0.toe.applying(stalk.transform), $1.toe.applying(next.transform)) < 0.001
        }
        precondition(planted.count >= 2)
    }
    let flip = SiameseAction.flip.frame(at: 1.075)
    precondition(abs(flip.rotation - .pi) < 0.001 && flip.height > 220)
    precondition(SiameseAction.hops.frame(at: 1.28).height == 0)
    precondition(SiameseAction.hops.frame(at: 1.7).height > SiameseAction.hops.frame(at: 0.85).height)
}
checkContacts()
var offset: CGFloat = 0
var count = 0
for (i, a) in SiameseAction.allCases.enumerated() {
    precondition(SiameseAction.replay(at: offset).action == a)
    precondition(SiameseAction.replay(at: keys[i], only: a).action == a)
    draw(a, keys[i], i)
    let fps: CGFloat = a == .wave || a == .climb ? 60 : 24
    for j in 0...Int(a.duration * fps) {
        let f = a.frame(at: CGFloat(j) / fps)
        check(f)
        count += 1
    }
    offset += a.duration
}
print("Tested", count, "frames across", offset, "seconds")
if CommandLine.arguments.contains("--frames") {
    for j in 0..<Int(offset * 60) {
        let f = SiameseAction.replay(at: CGFloat(j) / 60)
        autoreleasepool { draw(f.action, f.time, 1000 + j) }
    }
}
