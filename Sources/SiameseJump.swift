import CoreGraphics
import Foundation

/// One jump onto a shelf. Same art coordinates and resting stance as SiameseRun.
/// Screen Y increases downward. Travel and rise are positive toward the target.
struct SiameseJump {
    static let takeoff: CGFloat = 0.90
    static let touchdown: CGFloat = 1.44
    static let height: CGFloat = 225
    static let distance: CGFloat = 650
    static let stage = CGSize(width: 1420, height: 890)
    static let start = CGPoint(x: 1040, y: 825)

    let time: CGFloat
    let travel, rise: CGFloat
    let pose: SiameseRun.Pose
    let detail: SiameseRunArt.JumpDetail

    // Nonuniform cubic Hermite keys. Zero tangent at reversals and on
    // plateaux keeps the paws from dipping below a stationary surface.
    private struct Curve {
        let t: CGFloat
        static let times: [CGFloat] = [
            0.25, 0.66, 0.78, takeoff, 1.04, 1.20, 1.34, touchdown, 1.52, 1.62, 1.72, 2.04,
        ]
        func value(_ v: [CGFloat]) -> CGFloat {
            let keys = Self.times
            guard t > keys[0] else { return v[0] }
            guard let j = keys.firstIndex(where: { $0 > t }) else { return v[v.count - 1] }
            func slope(_ i: Int) -> CGFloat {
                guard i > 0 && i < v.count - 1 else { return 0 }
                let a = (v[i] - v[i - 1]) / (keys[i] - keys[i - 1])
                let b = (v[i + 1] - v[i]) / (keys[i + 1] - keys[i])
                return a * b <= 0 ? 0 : 2 * a * b / (a + b)
            }
            let i = j - 1
            let dt = keys[j] - keys[i]
            let u = (t - keys[i]) / dt
            let blend = u * u * (3 - 2 * u)
            return v[i] + (v[j] - v[i]) * blend + dt * u * (1 - u) * ((1 - u) * slope(i) - u * slope(j))
        }
        func point(_ keys: [(CGFloat, CGFloat)]) -> CGPoint {
            CGPoint(x: value(keys.map { $0.0 }), y: value(keys.map { $0.1 }))
        }
    }

    init(at time: CGFloat, limp: Bool = false) {
        self.time = time
        let c = Curve(t: time)
        let air = Self.touchdown - Self.takeoff
        let dt = time - Self.takeoff
        let u = min(1, max(0, dt / air))
        // Accelerate through extension, coast while unsupported, then
        // brake through the shoulder and finish over the rear pads.
        let push: CGFloat = 0.14
        let brake: CGFloat = 0.18
        let speed = Self.distance / (air + (push + brake) / 2)
        let x: CGFloat
        if dt < 0 {
            let d = max(0, dt + push)
            x = speed * d * d / (2 * push)
        } else if dt < air {
            x = speed * (push / 2 + dt)
        } else {
            let d = max(0, air + brake - dt)
            x = Self.distance - speed * d * d / (2 * brake)
        }
        travel = x
        rise = Self.height * u + 820 * u * (1 - u)
        // Match the ballistic vertical velocity at the two contacts.
        // The paws stay anchored while the spine finishes extending or
        // yields under the front feet. Fade the correction over 80 ms.
        let before = time < Self.takeoff
        let seconds = max(0, before ? -dt : dt - air)
        let weight = max(0, 1 - seconds / 0.08)
        let velocity = (820 + (before ? Self.height : -Self.height)) / air
        let correction = seconds * weight * weight * velocity
        func spine(_ keys: [(CGFloat, CGFloat)]) -> CGPoint {
            var point = c.point(keys)
            point.y += correction
            return point
        }
        let head = spine([
            (-137, 205), (-139, 336), (-137, 274), (-108, 158), (-113, 163), (-132, 201),
            (-157, 228), (-153, 249), (-134, 298), (-135, 280), (-133, 262), (-137, 205),
        ])
        let shoulder = spine([
            (-79, 264), (-63, 381), (-83, 329), (-72, 220), (-71, 228), (-85, 257),
            (-96, 284), (-95, 299), (-74, 342), (-72, 347), (-77, 327), (-79, 264),
        ])
        let waist = spine([
            (0, 273), (6, 368), (-9, 345), (-24, 249), (7, 260), (1, 263),
            (-3, 261), (-9, 270), (6, 302), (5, 336), (2, 336), (0, 273),
        ])
        let hip = spine([
            (91, 255), (95, 357), (74, 350), (13, 284), (88, 275), (97, 243),
            (89, 218), (75, 212), (83, 246), (90, 314), (86, 339), (91, 255),
        ])
        // First and second control points of a continuous tail sweep.
        let bend = c.point([
            (215, 311), (203, 473), (205, 451), (158, 417), (192, 307), (231, 317),
            (231, 284), (222, 263), (229, 268), (230, 320), (229, 339), (215, 311),
        ])
        var tip = c.point([
            (302, 121), (279, 316), (284, 367), (277, 383), (340, 312), (348, 251),
            (345, 218), (331, 115), (313, 76), (321, 117), (310, 156), (302, 121),
        ])
        let idle = max(0, time - 2.04)
        tip.x += 11 * (cos(idle * 2.8) - 1)
        tip.y += 9 * (1 - cos(idle * 3.1))
        let curl = c.point([
            (218, 4), (349, 441), (342, 450), (262, 468), (305, 376), (302, 171),
            (324, 134), (264, -9), (230, -36), (263, -6), (278, 20), (218, 4),
        ])

        // Interpolate airborne offsets, then pin a planted pad to the
        // ground or sill in world space, independent of body compression.
        func arm(_ far: Bool) -> SiameseRun.Leg {
            let rest: CGFloat = far ? -148 : -78
            let floor: CGFloat = far ? 451 : 455
            let joint =
                far
                ? c.point([
                    (-128, 347), (-90, 416), (-108, 384), (-152, 230), (-158, 246), (-197, 277),
                    (-199, 326), (-178, 366), (-111, 392), (-107, 393), (-119, 382), (-128, 347),
                ])
                : c.point([
                    (-58, 347), (-22, 399), (-44, 374), (-74, 267), (-90, 282), (-134, 318),
                    (-141, 356), (-103, 370), (-46, 392), (-48, 405), (-56, 388), (-58, 347),
                ])
            var toe =
                far
                ? c.point([
                    (-148, 451), (-148, 451), (-175, 410), (-184, 270), (-200, 276), (-276, 326),
                    (-282, 398), (-232, 451), (-171, 451), (-148, 451), (-148, 451), (-148, 451),
                ])
                : c.point([
                    (-78, 455), (-78, 455), (-112, 430), (-129, 308), (-141, 320), (-219, 369),
                    (-223, 423), (-162, 455), (-101, 455), (-78, 455), (-78, 455), (-78, 455),
                ])
            if time >= Self.touchdown {
                toe = CGPoint(x: rest + x - Self.distance, y: floor)
            }
            // Meet the floor with the sound paw first. Keep the injured
            // wrist curled through compression and follow-through.
            let protect = limp && !far
            let compression = max(0, 1 - abs(time - Self.touchdown - 0.075) / 0.27)
            let lift: CGFloat = protect ? 34 - 17 * sin(.pi * u) + 14 * compression * compression : 0
            toe.y -= lift
            toe.x += 0.36 * lift
            let offset = c.point([
                (25, -12), (30, -7), (24, -20), (-9, -35), (4, -30), (27, -16),
                (26, -16), (27, -10), (31, -6), (29, -8), (28, -9), (25, -12),
            ])
            return SiameseRun.Leg(
                root: CGPoint(x: shoulder.x + (far ? -31 : 9), y: shoulder.y + 8),
                joint: CGPoint(x: joint.x + 0.19 * lift, y: joint.y - 0.45 * lift),
                wrist: CGPoint(x: toe.x + offset.x, y: toe.y + offset.y),
                toe: toe, planted: !protect && (time <= 0.66 || time >= Self.touchdown))
        }
        func leg(_ far: Bool) -> SiameseRun.Leg {
            let knee =
                far
                ? c.point([
                    (25, 328), (5, 408), (11, 394), (6, 337), (118, 310), (61, 296),
                    (43, 271), (60, 266), (60, 302), (16, 377), (14, 397), (25, 328),
                ])
                : c.point([
                    (53, 328), (68, 397), (35, 391), (49, 333), (139, 310), (88, 288),
                    (73, 266), (74, 268), (84, 298), (49, 377), (52, 396), (53, 328),
                ])
            let ankle =
                far
                ? c.point([
                    (59, 388), (65, 438), (59, 428), (42, 397), (158, 340), (131, 320),
                    (99, 294), (115, 282), (110, 339), (60, 417), (64, 431), (59, 388),
                ])
                : c.point([
                    (91, 388), (121, 440), (99, 425), (80, 399), (192, 340), (180, 322),
                    (145, 296), (160, 302), (156, 337), (99, 419), (108, 437), (91, 388),
                ])
            var toe =
                far
                ? c.point([
                    (-4, 451), (-4, 451), (-3, 451), (61, 451), (161, 402), (79, 379),
                    (23, 358), (49, 372), (39, 421), (-4, 451), (-4, 451), (-4, 451),
                ])
                : c.point([
                    (45, 455), (45, 455), (46, 455), (110, 455), (211, 403), (134, 391),
                    (72, 370), (108, 392), (96, 431), (45, 455), (45, 455), (45, 455),
                ])
            if time <= Self.takeoff { toe.x = (far ? -4 : 45) + x }
            return SiameseRun.Leg(
                root: CGPoint(x: hip.x + (far ? -8 : 5), y: hip.y + (far ? 24 : 10)),
                joint: knee, wrist: ankle, toe: toe, planted: time <= Self.takeoff || time >= 1.62)
        }
        let pitch = c.value([0, 0.19, 0.27, 0.29, 0.21, 0.07, -0.06, -0.12, -0.08, -0.02, 0.03, 0])
        let focus = c.value([0, 1, 1, 1, 1, 1, 1, 1, 0.9, 0.9, 0.7, 0])
        let shadow: CGFloat = (time <= Self.takeoff || time >= Self.touchdown) ? 1 : 0
        let blink = max(0, c.value([0, 0, 0, 0, 0, 0, 0, 0, 0.22, 0, 0, 0]), 1 - pow((time - 2.18) / 0.096, 2))
        detail = .init(pitch: pitch, curl: curl, shadow: shadow)
        pose = .init(
            distance: x / SiameseRun.units, phase: u, running: focus, blink: blink,
            head: head, shoulder: shoulder, waist: waist, hip: hip, tailBend: bend, tailTip: tip,
            front: arm(false), farFront: arm(true), rear: leg(false), farRear: leg(true))
    }
}

extension SiameseJump {
    /// Fixed stage for the review panel and the offscreen render. Only
    /// the cat moves. The edge remains at the same point throughout.
    func draw(in g: CGContext, bounds: CGRect, facing: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        let unit = min(bounds.width / Self.stage.width, bounds.height / Self.stage.height)
        g.translateBy(x: bounds.midX, y: bounds.midY)
        g.scaleBy(x: facing < 0 ? unit : -unit, y: unit)
        g.translateBy(x: -Self.stage.width / 2, y: -Self.stage.height / 2)
        let shelf = CGPoint(x: Self.start.x - Self.distance, y: Self.start.y - Self.height)
        let lip = CGRect(x: shelf.x - 290, y: shelf.y - 1, width: 451, height: 25)
        g.setFillColor(red: 0.69, green: 0.64, blue: 0.52, alpha: 0.82)
        g.addPath(CGPath(roundedRect: lip.offsetBy(dx: 0, dy: 4), cornerWidth: 10, cornerHeight: 10, transform: nil))
        g.fillPath()
        g.setFillColor(red: 1, green: 0.96, blue: 0.83, alpha: 1)
        g.addPath(CGPath(roundedRect: lip, cornerWidth: 10, cornerHeight: 10, transform: nil))
        g.fillPath()
        let feet = CGPoint(x: Self.start.x - travel, y: Self.start.y - rise)
        SiameseRunArt.draw(in: g, feet: feet, scale: SiameseRun.units, facing: -1, time: time, pose: pose, jump: detail)
    }
}
