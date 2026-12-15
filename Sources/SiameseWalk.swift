import CoreGraphics
import Foundation

/// A slow four-beat walk. Foot offsets and route distance share screen units.
/// The 1536 x 1024 illustration is measured from the front contact at y = 905.
struct SiameseWalk {
    static let artUnits: CGFloat = 6.6
    static let strideLength: CGFloat = 76
    static let period: CGFloat = 1.08
    let cycles: Int

    var distance: CGFloat { CGFloat(cycles) * Self.strideLength }
    private var ramp: CGFloat { 0.7 }
    private var start: CGFloat { 0.32 }
    private var end: CGFloat { start + CGFloat(cycles) + ramp }
    var arrival: CGFloat { 0.52 + end * Self.period }

    // Integrate speed over a raised-cosine ramp. A stance always refers to
    // the same world coordinate, even in the first and last half steps.
    private func travel(_ u: CGFloat) -> CGFloat {
        guard cycles > 0 else { return 0 }
        func launch(_ x: CGFloat) -> CGFloat {
            let t = max(0, x) / ramp
            return 0.5 * ramp * (t - sin(t * .pi) / .pi)
        }
        if u < start + ramp { return Self.strideLength * launch(u - start) }
        if u > end - ramp { return distance - Self.strideLength * launch(end - u) }
        return Self.strideLength * (u - start - ramp * 0.5)
    }

    // Stagger the feet just enough to read both sides in three-quarter view.
    // Keep the rear footfall close to the path vacated by its front paw.
    enum Contact {
        static let front = CGPoint(x: 526, y: 905)
        static let farFront = CGPoint(x: 468, y: 892)
        static let rear = CGPoint(x: 964, y: 881)
        static let farRear = CGPoint(x: 1022, y: 867)
    }

    struct Foot {
        let offset, lift, flex: CGFloat
    }

    struct Pose {
        let distance, weight, phase: CGFloat
        let front, rear, farFront, farRear: Foot
        let glance, turn, blink: CGFloat
    }

    func pose(at time: CGFloat) -> Pose {
        let u = (time - 0.52) / Self.period
        let x = travel(u)
        func ease(_ t: CGFloat) -> CGFloat {
            let v = min(1, max(0, t))
            return v * v * (3 - 2 * v)
        }
        func foot(_ delay: CGFloat, fore: Bool) -> Foot {
            let cycle = floor(u - delay) + delay
            let swing: CGFloat = fore ? 0.395 : 0.365
            let f = min(1, (u - cycle) / swing)
            let mid = cycle + (1 + swing) * 0.5
            let from = travel(mid - 1)
            let to = travel(mid)
            let reach = min(1, (to - from) / (0.70 * Self.strideLength))
            // Transfer the paw just ahead of the chest, then slow down
            // over the landing spot. The pads meet the floor at rest.
            let arc = 4 * f * (1 - f)
            let advance = f + 0.048 * arc * arc
            let lift = arc * arc * (1.30 - 0.60 * f)
            let fold = ease(f / 0.48) * ease((1 - f) / 0.52)
            return Foot(
                offset: x - (from + (to - from) * ease(advance)),
                lift: reach * lift * (fore ? 7.1 : 5.1),
                flex: reach * fold)
        }
        // Blend out the shoulder roll as forward velocity dies away.
        let weight = cycles == 0 ? 0 : ease((u - start + 0.16) / (ramp + 0.16)) * ease((end + 0.16 - u) / (ramp + 0.16))
        let phase = 2 * CGFloat.pi * u
        let glance = ease(time / 0.25) * (1 - ease((time - arrival + 0.13) / 0.22))
        let turn = ease((time - arrival - 0.21) / 0.55) * (1 - ease((time - arrival - 1.28) / 0.73))
        let beat = (time - arrival - 0.22) / 3.7
        let blinkTime = (beat - beat.rounded()) * 3.7
        let blink = ease((blinkTime + 0.12) / 0.11) * (1 - ease((blinkTime - 0.02) / 0.17))
        // Hind, then fore on each side, with the other pair half a cycle later.
        let hindLead: CGFloat = 0.20
        return Pose(
            distance: x, weight: weight, phase: phase,
            front: foot(0, fore: true), rear: foot(-hindLead, fore: false),
            farFront: foot(0.50, fore: true), farRear: foot(0.50 - hindLead, fore: false),
            glance: glance, turn: turn, blink: blink)
    }
}
