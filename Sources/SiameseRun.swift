import CoreGraphics
import Foundation

/// Gallop, in the coordinates of one panel of the approved four-pose study.
/// X is relative to the travelling centre, positive to the right; floor y=470.
/// Phase 0 = push, 1/4 = flight, 1/2 = landing, 3/4 = gather.
struct SiameseRun {
    static let units: CGFloat = 3.3
    static let strideLength: CGFloat = 210
    static let period: CGFloat = 0.64
    static let launch: CGFloat = 0.62
    private static let ramp: CGFloat = 0.19
    let cycles: Int
    var arrival: CGFloat { Self.launch + CGFloat(cycles) * Self.period }
    var distance: CGFloat { travel(CGFloat(cycles)) / Self.units }

    struct Leg {
        let root, joint, wrist, toe: CGPoint
        let planted: Bool
    }
    struct Pose {
        let distance, phase, running, blink: CGFloat
        let head, shoulder, waist, hip: CGPoint
        let tailBend, tailTip: CGPoint
        let front, farFront, rear, farRear: Leg
        var limp = false
        // How much of the walking tail curl remains after push-off.
        var walkCurl: CGFloat = 0
        var siameseGait = false
        // Blend the shoulder ruff and the foot perspective through a pivot.
        var chestDepth: CGFloat = 0
        var supportWeight: CGFloat = 0
        var seatedTail: [CGPoint] = []
        var fold: CGFloat = 0
        var headTilt: CGFloat = 0
        // Signed world-space projection used only by the tiger locomotion rig.
        var tigerAxis: CGFloat? = nil
    }

    private static func ease(_ t: CGFloat) -> CGFloat {
        let a = max(0, min(1, t))
        return a * a * (3 - 2 * a)
    }
    private func travel(_ u: CGFloat) -> CGFloat {
        let n = CGFloat(cycles)
        let r = Self.ramp
        guard n > 0 else { return 0 }
        func rampDistance(_ t: CGFloat) -> CGFloat {
            let a = max(0, t) / r
            return r * (a - sin(.pi * a) / .pi) / 2
        }
        let x: CGFloat
        if u < r { x = rampDistance(u) } else if u > n - r { x = n - r - rampDistance(n - u) } else { x = u - r / 2 }
        return x * Self.strideLength * Self.units
    }
    func distance(at time: CGFloat) -> CGFloat {
        travel((time - Self.launch) / Self.period) / Self.units
    }

    // Periodic Catmull-Rom centre lines. The intermediate poses keep the
    // elbows clear of the ribs and let the hocks trail the knees.
    private struct Cycle {
        let phase: CGFloat
        func point(_ keys: [(CGFloat, CGFloat)]) -> CGPoint {
            let n = keys.count
            let t = phase * CGFloat(n)
            let i = Int(t)
            let f = t - CGFloat(i)
            let a = keys[(i + n - 1) % n]
            let b = keys[i % n]
            let c = keys[(i + 1) % n]
            let d = keys[(i + 2) % n]
            func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                let v0 = (c - a) / 2
                let v1 = (d - b) / 2
                return b + f * (v0 + f * (3 * (c - b) - 2 * v0 - v1 + f * (2 * (b - c) + v0 + v1)))
            }
            return CGPoint(x: curve(a.0, b.0, c.0, d.0), y: curve(a.1, b.1, c.1, d.1))
        }
    }

    func pose(at time: CGFloat, limp: Bool = false) -> Pose {
        let n = CGFloat(cycles)
        let u = min(n, max(0, (time - Self.launch) / Self.period))
        let phase = (u + 0.75).truncatingRemainder(dividingBy: 1)
        let cycle = Cycle(phase: phase)
        let distance = travel(u)
        let run = cycles == 0 ? 0 : Self.ease((time - 0.15) / 0.47) * Self.ease((arrival + 0.52 - time) / 0.52)
        let breathing = sin(3 * time) * 3
        func blend(_ x: CGFloat, _ y: CGFloat, _ target: CGPoint) -> CGPoint {
            CGPoint(x: x + (target.x - x) * run, y: y + (target.y - y) * run)
        }
        let head = blend(
            -137, 205 + breathing,
            cycle.point([
                (-143, 181), (-157, 176), (-171, 197), (-176, 216),
                (-160, 219), (-141, 210), (-120, 201), (-124, 196),
            ]))
        let shoulder = blend(
            -79, 264 + breathing,
            cycle.point([
                (-88, 240), (-101, 228), (-116, 258), (-108, 280),
                (-80, 296), (-61, 277), (-53, 264), (-68, 257),
            ]))
        let waist = blend(
            0, 273 + breathing,
            cycle.point([
                (6, 281), (0, 248), (-2, 249), (1, 244),
                (11, 222), (10, 182), (13, 190), (4, 255),
            ]))
        let hip = blend(
            91, 255 + breathing,
            cycle.point([
                (87, 304), (105, 266), (110, 234), (94, 205),
                (84, 192), (79, 191), (72, 203), (78, 274),
            ]))
        // Tail is a counterbalance. The tip settles after the shoulders.
        let tip = blend(
            302 + 16 * sin(time * 2), 121 + 8 * cos(time * 2),
            cycle.point([
                (298, 141), (328, 121), (369, 147), (354, 105),
                (342, 84), (310, 85), (277, 141), (293, 165),
            ]))
        let bend = blend(
            206 + 10 * sin(time * 2 + 0.7), 154,
            cycle.point([
                (203, 215), (237, 190), (255, 162), (236, 139),
                (216, 116), (200, 131), (183, 183), (189, 214),
            ]))

        // Constrain each pad in world space during contact, including the
        // first push and the last decelerating landing. Match the takeoff
        // and touchdown slopes on the airborne parts of the path.
        func paw(fore: Bool, far: Bool) -> (CGPoint, Bool) {
            let enter: CGFloat = fore ? (far ? 0.43 : 0.395) : (far ? 0.70 : 0.725)
            let exit: CGFloat = fore ? (far ? 0.635 : 0.59) : (far ? 0.98 : 1.005)
            let centre: CGFloat = fore ? 0.50 : 0.75
            let base: CGFloat = fore ? (far ? -191 : -107) : (far ? -4 : 45)
            let floorY: CGFloat = far ? 451 : 455
            let local = u + 0.75
            let lap = floor(local - enter)
            let q = local - lap
            func contact(_ lap: CGFloat) -> CGFloat {
                base + distance - travel(lap + centre - 0.75)
            }
            if q <= exit {
                return (CGPoint(x: contact(lap), y: floorY), true)
            }
            // Cubic flight arcs leave and meet the contact line at its
            // actual speed. Each knot is (phase, horizontal position, height).
            let speed = Self.strideLength * Self.units
            let start = (exit, contact(lap) - speed * (q - exit), floorY)
            let finish = (1 + enter, contact(lap + 1) + speed * (1 + enter - q), floorY)
            let knots: [(CGFloat, CGFloat, CGFloat)]
            if fore {
                knots =
                    far
                    ? [
                        start, (0.74, -117, 365), (0.87, -157, 333), (1, -241, 303), (1.17, -301, 276), (1.25, -339, 307),
                        (1.35, -296, 386), finish,
                    ]
                    : [
                        start, (0.73, -63, 366), (0.86, -101, 342), (1, -170, 347), (1.13, -215, 315), (1.245, -264, 357),
                        finish,
                    ]
            } else {
                knots =
                    far
                    ? [
                        start, (1.13, 238, 356), (1.25, 287, 340), (1.38, 236, 303), (1.50, 157, 308), (1.61, 43, 369),
                        finish,
                    ]
                    : [start, (1.14, 302, 336), (1.25, 340, 302), (1.37, 263, 301), (1.50, 88, 320), (1.61, 7, 373), finish]
            }
            let i = knots.indices.dropLast().first { q <= knots[$0 + 1].0 } ?? knots.count - 2
            let a = knots[max(0, i - 1)]
            let b = knots[i]
            let c = knots[i + 1]
            let d = knots[min(knots.count - 1, i + 2)]
            let dt = c.0 - b.0
            let f = (q - b.0) / dt
            func axis(_ v0: CGFloat, _ v1: CGFloat, _ v2: CGFloat, _ v3: CGFloat, _ tangent: CGFloat) -> CGFloat {
                let m0 = (i == 0 ? tangent : (v2 - v0) / (c.0 - a.0)) * dt
                let m1 = (i == knots.count - 2 ? tangent : (v3 - v1) / (d.0 - b.0)) * dt
                return v1 + f * (m0 + f * (3 * (v2 - v1) - 2 * m0 - m1 + f * (2 * (v1 - v2) + m0 + m1)))
            }
            return (CGPoint(x: axis(a.1, b.1, c.1, d.1, speed), y: axis(a.2, b.2, c.2, d.2, 0)), false)
        }
        func arm(_ far: Bool) -> Leg {
            let (goal, contact) = paw(fore: true, far: far)
            let root = CGPoint(x: shoulder.x + (far ? -31 : 9), y: shoulder.y + 8)
            let elbow =
                far
                ? cycle.point([
                    (-160, 280), (-216, 270), (-208, 296), (-175, 337), (-126, 347), (-89, 357), (-104, 301), (-120, 294),
                ])
                : cycle.point([
                    (-96, 298), (-131, 290), (-170, 313), (-104, 355), (-54, 337), (-26, 336), (-22, 296), (-48, 304),
                ])
            let rest: CGFloat = far ? -148 : -78
            var toe = blend(rest, far ? 451 : 455, goal)
            // Unload the near paw early. Its brief contact is still locked
            // to the floor, and the supporting limbs keep their original stride.
            let unload = limp && !far ? Self.ease((abs(phase - 0.49) - 0.035) / 0.12) : 0
            // At full tuck the pad is already airborne. Ease off the extra
            // lift and lower the elbow together so the carpus clears the ruff.
            let tuck = unload * run * Self.ease((137 - (toe.y - root.y)) / 53)
            toe.y -= 24 * unload - 19 * tuck
            toe.x += (root.x - toe.x) * 0.10 * unload - 9 * tuck
            // Express the wrist as a direction around the anchored pad.
            // This avoids an angle flip when a paw passes underneath the elbow.
            let direction =
                far
                ? cycle.point([(13, -28), (27, -18), (31, -5), (28, -14), (28, -8), (13, -29), (-9, -31), (8, -32)])
                : cycle.point([(17, -30), (25, -20), (31, -12), (30, -10), (28, -9), (10, -30), (-16, -28), (-1, -31)])
            let dx = 25 + (direction.x - 25) * run
            let dy = -12 + (direction.y + 12) * run
            let angle = atan2(dy, dx)
            let wrist = CGPoint(x: toe.x + 31 * cos(angle), y: toe.y + 31 * sin(angle))
            var joint = blend(rest + 20, 347, elbow)
            joint.y += tuck * 18
            joint.x -= tuck * 4
            return Leg(
                root: root, joint: joint, wrist: wrist, toe: toe,
                planted: unload == 0 && (contact || run == 0))
        }
        func leg(_ far: Bool) -> Leg {
            let (toe, contact) = paw(fore: false, far: far)
            let knee =
                far
                ? cycle.point([(92, 335), (133, 300), (157, 283), (118, 244), (99, 238), (34, 264), (32, 310), (25, 331)])
                : cycle.point([(110, 335), (160, 304), (179, 253), (133, 255), (72, 249), (35, 260), (32, 309), (54, 342)])
            let ankle =
                far
                ? cycle.point([(139, 383), (193, 336), (218, 314), (212, 258), (179, 230), (113, 302), (57, 379), (83, 382)])
                : cycle.point([
                    (168, 383), (224, 339), (265, 273), (217, 277), (141, 250), (100, 314), (86, 378), (132, 385),
                ])
            let root = CGPoint(x: hip.x + (far ? -8 : 5), y: hip.y + (far ? 24 : 10))
            return Leg(
                root: root, joint: blend(far ? 25 : 53, 328, knee),
                wrist: blend(far ? 59 : 91, 388, ankle), toe: toe, planted: contact)
        }
        let blink = Self.ease((time - arrival - 0.41) / 0.1) * Self.ease((arrival + 0.72 - time) / 0.18)
        return Pose(
            distance: distance / Self.units, phase: phase, running: run, blink: blink,
            head: head, shoulder: shoulder, waist: waist, hip: hip, tailBend: bend, tailTip: tip,
            front: arm(false), farFront: arm(true), rear: leg(false), farRear: leg(true), limp: limp)
    }
}
