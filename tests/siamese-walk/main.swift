import CoreGraphics
import Foundation
import ImageIO

let path = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
let walk = SiameseWalk(cycles: 3)

func canvas(_ width: Int, _ height: Int) -> CGContext {
    let g = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
    g.translateBy(x: 0, y: CGFloat(height))
    g.scaleBy(x: 1, y: -1)
    return g
}

func draw(_ t: CGFloat, _ index: Int, wide: Bool) {
    let width = wide ? 1500 : 1536
    let height = wide ? 600 : 1024
    let g = canvas(width, height)
    g.setFillColor(red: 0.857, green: 0.938, blue: 0.873, alpha: 1)
    g.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let p = walk.pose(at: t)
    let x = wide ? 750 + 3 * (walk.distance / 2 - p.distance) : 752
    SiameseWalkArt.draw(
        in: g, feet: CGPoint(x: x, y: wide ? 508 : 905), scale: wide ? 3 : SiameseWalk.artUnits,
        facing: -1, time: t, pose: p)
    let file = path.appendingPathComponent(String(format: "%04d.png", index))
    let dest = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dest))
}

// Walk a connected, fully opaque interior from the ribcage to each paw.
// Erode by three pixels first: neither shadows nor a hairline bridge can
// stand in for a continuous wrist. Bent limbs need not follow straight rays.
func verifySilhouette(_ p: SiameseWalk.Pose, _ t: CGFloat, _ facing: CGFloat) {
    let width = 384
    let height = 320
    let g = canvas(width, height)
    let unit: CGFloat = 1.60
    var anchors: [CGPoint] = []
    var response = SiameseResponse()
    if p.limp {
        // Inspect bare fur so the gauze itself cannot hide a detached wrist.
        response.bodyDetail = { _, _, wrist, axis, _ in
            let dx = wrist.x - axis.x, dy = wrist.y - axis.y
            let length = hypot(dx, dy)
            precondition(length > 1)
            for offset: CGFloat in [-15, 0, 15] {
                anchors.append(CGPoint(x: wrist.x - offset * dy / length, y: wrist.y + offset * dx / length))
            }
        }
    }
    SiameseWalkArt.draw(in: g, feet: CGPoint(x: 192, y: 300), scale: unit, facing: facing,
                        time: t, pose: p, response: response)
    let bytes = g.data!.assumingMemoryBound(to: UInt8.self)
    func pixel(_ x: CGFloat, _ y: CGFloat) -> Int {
        let col = Int(192 - facing * (x - 752) * unit / SiameseWalk.artUnits)
        let row = Int(300 + (y - 905) * unit / SiameseWalk.artUnits)
        return row * width + col
    }
    var solid = [Bool](repeating: false, count: width * height)
    for i in (3 * width)..<((height - 3) * width) where bytes[4 * i + 3] >= 250 {
        solid[i] =
            bytes[4 * (i - 3) + 3] >= 250 && bytes[4 * (i + 3) + 3] >= 250
            && bytes[4 * (i - 3 * width) + 3] >= 250 && bytes[4 * (i + 3 * width) + 3] >= 250
    }
    var connected = [Bool](repeating: false, count: width * height)
    var queue = [pixel(646, 495)]
    while let i = queue.popLast() {
        if !solid[i] { continue }
        solid[i] = false
        connected[i] = true
        queue.append(i - 1)
        queue.append(i + 1)
        queue.append(i - width)
        queue.append(i + width)
    }
    if p.limp {
        precondition(anchors.count == 3 && anchors.allSatisfy { connected[pixel($0.x, $0.y)] },
                     "Wrapped wrist lost solid connection to chest at \(t), facing \(facing)")
    }
    typealias Contact = SiameseWalk.Contact
    for (home, foot) in [
        (Contact.front, p.front), (Contact.farFront, p.farFront),
        (Contact.rear, p.rear), (Contact.farRear, p.farRear),
    ] {
        let tip = pixel(home.x + foot.offset * SiameseWalk.artUnits, home.y - foot.lift * SiameseWalk.artUnits - 24)
        precondition(connected[tip], "Disconnected paw at \(home), time \(t), facing \(facing)")
    }
}

// Check a full stride between the acceleration and deceleration ramps.
// Each hind paw lands ahead of the forepaw on the same side.
var landings = [Int]()
var last = walk.pose(at: 0.52 + SiameseWalk.period)
for i in 1...480 {
    let p = walk.pose(at: 0.52 + (1 + CGFloat(i) / 480) * SiameseWalk.period)
    let before = [last.rear, last.front, last.farRear, last.farFront]
    let after = [p.rear, p.front, p.farRear, p.farFront]
    for j in after.indices where before[j].lift > 0 && after[j].lift == 0 {
        landings.append(j)
    }
    precondition(max(p.front.lift, p.farFront.lift) < 7.3 && max(p.rear.lift, p.farRear.lift) < 5.3)
    precondition(abs(p.front.flex - last.front.flex) < 0.02)
    last = p
}
precondition(landings == [0, 1, 2, 3], "Lost the four-beat walk")

// Exercise the repeating live walk, including the handoff at phase zero.
var lastHurt = SiameseWalk.stride(phase: 0, limp: true)
var contactFrames = 0
for i in 1...480 {
    let phase = CGFloat(i % 480) / 480
    let p = SiameseWalk.stride(phase: phase, limp: true)
    precondition(p.front.lift == 0 || p.farFront.lift == 0, "Both forepaws airborne at \(phase)")
    if p.front.lift == 0 { contactFrames += 1 }
    for (a, b) in [(lastHurt.front, p.front), (lastHurt.farFront, p.farFront),
                   (lastHurt.rear, p.rear), (lastHurt.farRear, p.farRear)] {
        if a.lift == 0 && b.lift == 0 {
            precondition(abs(b.offset - a.offset - SiameseWalk.strideLength / 480) < 1e-7,
                         "Limp stance slid at \(phase)")
        }
        precondition(abs(a.offset - b.offset) < 1 && abs(a.lift - b.lift) < 0.5)
    }
    if i % 8 == 0 {
        for facing: CGFloat in [-1, 1] { verifySilhouette(p, phase, facing) }
        for ramp in 0...10 {
            let first = SiameseWalk.stride(phase: phase, limp: true, amount: CGFloat(ramp)/10)
            precondition(first.limp && (first.front.lift == 0 || first.farFront.lift == 0))
            if i % 40 == 0 && ramp < 10 {
                for facing: CGFloat in [-1, 1] { verifySilhouette(first, phase, facing) }
            }
        }
    }
    lastHurt = p
}
precondition((192...230).contains(contactFrames), "Expected a shorter loaded phase for the sore leg")
print("Limp: \(contactFrames)/480 frames in stance, grounded handoffs, no slip, both directions")

for count in 0...3 {
    let route = SiameseWalk(cycles: count)
    var previous = route.pose(at: 0)
    for i in 1...Int(240 * (route.arrival + 2.52)) {
        let t = CGFloat(i) / 240
        let p = route.pose(at: t)
        precondition(p.distance >= previous.distance - 1e-8 && p.distance <= route.distance + 1e-8)
        let contacts = [p.front, p.rear, p.farFront, p.farRear].filter { $0.lift < 0.00001 }
        precondition(contacts.count >= 2)
        for (a, b) in [
            (previous.front, p.front), (previous.rear, p.rear),
            (previous.farFront, p.farFront), (previous.farRear, p.farRear),
        ] {
            if a.lift == 0 && b.lift == 0 {
                let step = (p.distance - b.offset) - (previous.distance - a.offset)
                precondition(abs(step) < 1e-7 && b.flex == 0, "Sliding stance at \(t)")
            }
        }
        if count == 3 && i % 4 == 0 {
            verifySilhouette(p, t, -1)
            verifySilhouette(p, t, 1)
        }
        previous = p
    }
    precondition(previous.distance == route.distance)
    for foot in [previous.front, previous.rear, previous.farFront, previous.farRear] {
        precondition(foot.offset == 0 && foot.lift == 0)
    }
}
print(
    "Walk: footfall order, lift, wrist flexion, stance positions, four paw connections and endpoints OK, checked both directions."
)

if CommandLine.arguments.contains("--frames") {
    for i in 0..<450 { draw(CGFloat(i) / 60, i, wide: true) }
} else {
    for (i, phase) in [1.76, 1.0, 1.13, 1.22, 1.32, 1.42, 1.54, 1.60, 1.68, 1.8, 1.9, 1.97, -0.3, 5.2, 6.4].enumerated() {
        draw(0.52 + phase * SiameseWalk.period, i, wide: false)
    }
}
