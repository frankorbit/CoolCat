import CoreGraphics
import Foundation
import ImageIO

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let keys: [CGFloat] = [
    0.6, 0.59, 1.55, 1.67, 2.46, 3.1, 2.9, 1.62, 2.08, 2.82, 2.13, 2.42, 1.82, 1.41, 1.16, 2.95, 1.05, 2.59, 1.26, 1.8, 1.5,
    2.6, 1.24, 1.36, 1.38, 1.12, 1.075, 1.23, 1.73, 1.5, 1.98,
]
func draw(_ i: Int, _ t: CGFloat, _ name: String) {
    let w = 720
    let h = 640
    let g = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    g.translateBy(x: 0, y: CGFloat(h))
    g.scaleBy(x: 1, y: -1)
    let b = CGRect(x: 0, y: 0, width: w, height: h)
    g.setFillColor(red: 0.831, green: 0.91, blue: 0.91, alpha: 1)
    g.fill(b)
    switch i {
    case 1...12:
        var pet = SiamesePetting()
        if i == 3 {
            for k in 0..<Int(t * 60) {
                let u = CGFloat(k) / 60
                pet.sample(SiamesePetting.demoPoint(at: u), at: u)
            }
        }
        SiameseIdle.draw(
            in: g, bounds: b, time: t, typing: i == 2 ? SiameseTyping.demo(at: t).pose(at: t) : .init(), pet: pet.current,
            nuzzle: i == 4 ? SiameseNuzzle().pose(at: t) : .init(), yawn: i == 5 ? SiameseYawn().pose(at: t) : .init(),
            stretch: i == 6 ? SiameseStretch().pose(at: t) : .init(),
            lookAround: i == 7 ? SiameseLookAround().pose(at: t) : .init(),
            knead: i == 8 ? SiameseKnead().pose(at: t) : .init(), lick: i == 9 ? SiameseLickPaw().pose(at: t) : .init(),
            motion: i >= 10 ? SiameseIdleMotion(SiameseIdleMotion.Action.allCases[i - 10]).pose(at: t) : .init())
    case 13:
        SiameseWalkArt.draw(
            in: g, feet: CGPoint(x: 360, y: 578), scale: 720 * 0.91 / 212, facing: -1, time: t,
            pose: SiameseWalk(cycles: 3).pose(at: t))
    case 14:
        SiameseRunArt.draw(
            in: g, feet: CGPoint(x: 360, y: 578), scale: 720 * 0.91 / 244, facing: -1, time: t,
            pose: SiameseRun(cycles: 3).pose(at: t))
    case 15:
        let p = SiameseJump(at: t)
        SiameseRunArt.draw(
            in: g, feet: CGPoint(x: 360, y: 578), scale: 720 * 0.91 / 244, facing: -1, time: t, pose: p.pose, jump: p.detail)
    case 16: SiameseSit(at: t).draw(in: g, bounds: b)
    case 17: SiamesePeek(at: t).draw(in: g, bounds: b)
    default: SiameseAction(rawValue: i)!.frame(at: t).draw(in: g, bounds: b)
    }
    let url = root.appendingPathComponent(name + ".png")
    let dst = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(dst, g.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(dst))
}
for (i, t) in keys.enumerated() { draw(i + 1, t, String(format: "%02d", i + 1)) }
if CommandLine.arguments.contains("--strip") {
    for i in 1...31 {
        let d = SiameseAction(rawValue: i)?.duration ?? (i <= 12 ? 6.8 : [3.1, 2.54, 2.15, 3.9, 9.9][i - 13])
        for j in 0..<12 {
            autoreleasepool { draw(i, d * (CGFloat(j) + 0.5) / 12, String(format: "s%03d", (i - 1) * 12 + j)) }
        }
    }
}

// Projected length changes when the torso curls. Compare like poses, and
// test the anchor that bears weight rather than all four paws indiscriminately.
func length(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
let rest = SiameseAction.kick.frame(at: 0)
let reference = length(rest.shoulder, rest.hip)
var count = 0
var shortest = CGFloat.infinity
var longest: CGFloat = 0
for action in SiameseAction.allCases {
    let start = action.frame(at: 0)
    for n in 0...Int(action.duration * 120) {
        let t = CGFloat(n) / 120
        let f = action.frame(at: t)
        let span = length(f.shoulder, f.waist) + length(f.waist, f.hip)
        let tag = "\(action) at \(t)"
        shortest = min(span, shortest)
        longest = max(span, longest)
        precondition(f.size == start.size && f.points.allSatisfy { $0.x.isFinite && $0.y.isFinite }, tag)
        precondition(span > 0.78 * reference && span < 1.28 * reference, tag)
        switch action {
        case .kick:
            precondition(
                f.front.toe == rest.front.toe && f.farFront.toe == rest.farFront.toe && f.farRear.toe == rest.farRear.toe,
                tag)
            if (0.91...1.32).contains(t) { precondition(f.shoulder.x < rest.shoulder.x && f.rear.toe.y < f.hip.y + 60, tag) }
        case .climb, .wave:
            let pose = f.pose
            let referencePose = start.pose
            let active = action == .wave ? [pose.farFront] : [pose.front, pose.farFront, pose.rear, pose.farRear]
            let referenceLimbs =
                action == .wave
                ? [referencePose.farFront]
                : [referencePose.front, referencePose.farFront, referencePose.rear, referencePose.farRear]
            for (leg, original) in zip(active, referenceLimbs) {
                precondition(abs(length(leg.root, leg.joint) - length(original.root, original.joint)) < 0.01, tag)
                precondition(abs(length(leg.joint, leg.wrist) - length(original.joint, original.wrist)) < 0.01, tag)
                precondition(abs(length(leg.wrist, leg.toe) - length(original.wrist, original.toe)) < 0.01, tag)
            }
            if action == .wave {
                precondition(
                    f.front.toe == start.front.toe && f.rear.toe == start.rear.toe && f.farRear.toe == start.farRear.toe, tag
                )
                precondition(f.farFront.toe.y <= 452, tag)
            }
        case .arch:
            precondition(f.front.toe == rest.front.toe && f.rear.toe == rest.rear.toe, tag)
        case .flip, .hops, .butterfly:
            precondition(f.size == 1, tag)
        default: break
        }
        count += 1
    }
}
for (action, launch, land) in [
    (SiameseAction.hops, 0.58, 1.13), (.hops, 1.42, 1.97), (.flip, 0.58, 1.57), (.butterfly, 1.51, 2.51),
] {
    let a = action.frame(at: CGFloat(launch))
    let b = action.frame(at: CGFloat(land))
    // Contact tolerance is one hundredth of an art unit (0.008 px at 720 px).
    precondition(a.front.toe.y < 435 && abs(a.rear.toe.y - 455) < 0.01)
    precondition(abs(b.front.toe.y - 455) < 0.01 && b.rear.toe.y < 435)
}
print("Checked", count, "poses, projected spine range", shortest, "to", longest)
