import CoreGraphics
import Foundation

/// Sit study in design points, feet at y=480. The two back feet take
/// turns coming under the pelvis before it settles onto the hocks.
struct SiameseSit {
    static let stage = CGSize(width: 768, height: 550)
    static let topInset: CGFloat = 20
    let time: CGFloat
    let lower, fold, tilt, blink: CGFloat
    let head, shoulder, hip: CGPoint
    let rear, farRear: HindLeg
    let tail: [CGPoint]
    let wrapping: Bool
    private(set) var front = CGPoint(x: 287, y: 465)
    let farFront = CGPoint(x: 229, y: 461)

    struct HindLeg {
        let knee, hock, paw: CGPoint
        let planted: Bool
    }

    init(at t: CGFloat, limp: Bool = false) {
        if limp {
            front.x += 9
            front.y -= 23 + 7 * cos(min(1, max(0, t)) * .pi)
        }
        time = t
        func ease(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let u = min(1, max(0, (t - start) / (end - start)))
            return u * u * (3 - 2 * u)
        }
        func pulse(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let s = sin(.pi * ease(start, end))
            return s * s
        }
        let down = ease(0.36, 1.35)
        let tuck = ease(0.69, 1.31)
        let lean = pulse(0.17, 0.91)
        let settle = pulse(1.08, 1.62)
        let breath = 2.4 * sin(t * 3.2)
        lower = down
        fold = tuck
        tilt = ease(2.17, 2.77) + 0.10 * pulse(2.54, 2.95)
        blink = max(pulse(1.30, 1.57), pulse(3.54, 3.84))
        let chest = CGPoint(x: 302 - 10 * lean - 5 * down, y: 266 + 8 * lean - 13 * tuck + 10 * settle + breath)
        shoulder = chest
        head = CGPoint(x: chest.x - 48 + 12 * down + 5 * tilt, y: chest.y - 81 + 4 * lean + 5 * tilt)
        let pelvis = CGPoint(x: 486 - 83 * down - 14 * lean, y: 263 + 125 * down + 4 * settle)
        hip = pelvis
        func leg(far: Bool) -> HindLeg {
            let step = far ? ease(0.14, 0.49) : ease(0.51, 1.01)
            let lift = sin(step * .pi)
            let x: CGFloat = far ? 447 - 115 * step : 612 - 240 * step
            let y: CGFloat = (far ? 461 : 465) - (far ? 31 : 46) * lift
            let knee = CGPoint(
                x: pelvis.x - (far ? 54 : 2) - 25 * step + (far ? 38 : -4) * tuck,
                y: pelvis.y + 34 - 18 * tuck - 14 * lift)
            let hock = CGPoint(
                x: (far ? 488 : 583) - (far ? 102 : 157) * step + 7 * lift,
                y: 378 + 63 * down + 15 * tuck - 33 * lift)
            return HindLeg(knee: knee, hock: hock, paw: CGPoint(x: x, y: y), planted: step == 0 || step == 1)
        }
        rear = leg(far: false)
        farRear = leg(far: true)

        // The root follows the haunch. The tip trails the descent, sweeps
        // toward the viewer and only then crosses in front of the feet.
        let a = ease(0.32, 1.22)
        let b = ease(1.47, 2.01)
        let c = ease(1.91, 2.66)
        let flick = 7 * sin(4.1 * t) * (1 - b) + 1.7 * sin(3.2 * t) * c
        let trail = sin(a * .pi)
        let sweep = sin(b * .pi)
        // Unfurl the hook sideways first so the tip never has to
        // reverse over the shaft as the tail drops.
        func knot(
            _ p: (CGFloat, CGFloat), _ q: (CGFloat, CGFloat),
            _ r: (CGFloat, CGFloat), _ s: (CGFloat, CGFloat), _ offset: (CGFloat, CGFloat) = (0, 0)
        ) -> CGPoint {
            func mix(_ p: CGFloat, _ q: CGFloat, _ r: CGFloat, _ s: CGFloat) -> CGFloat {
                p + (q - p) * a + (r - q) * b + (s - r) * c
            }
            return CGPoint(x: mix(p.0, q.0, r.0, s.0) + offset.0 * trail, y: mix(p.1, q.1, r.1, s.1) + offset.1 * trail)
        }
        wrapping = t >= 1.92
        var curve = [
            CGPoint(x: pelvis.x + 18, y: pelvis.y - 26 + 45 * down),
            knot((548, 208), (479, 438), (483, 429), (477, 421), (0, 19)),
            knot((595, 165), (551, 458), (521, 448), (502, 447), (-9, 29)),
            knot((607, 89), (627, 448), (560, 461), (464, 462), (-6, 54)),
            knot((635, 50), (674, 411), (584, 461), (415, 460), (-2, 67)),
            knot((676, 50), (662, 371), (606, 455), (372, 458), (3, 58)),
            knot((692, 82 + flick), (622, 383 + flick), (625, 440), (335, 462 + flick), (48, 19)),
        ]
        curve[4].x -= 10 * sweep
        curve[5].x += 10 * sweep
        curve[5].y += 8 * sweep
        curve[6].x += 43 * sweep
        curve[6].y -= 11 * sweep
        tail = curve
    }

    func draw(in g: CGContext, bounds: CGRect, facing: CGFloat = -1, response: SiameseResponse = .init()) {
        let scale = min(bounds.width / Self.stage.width, bounds.height / Self.stage.height)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: bounds.midX, y: bounds.maxY)
        g.scaleBy(x: facing < 0 ? scale : -scale, y: scale)
        g.translateBy(x: -Self.stage.width / 2, y: -Self.stage.height + Self.topInset)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        var response = response
        response.mirrored = facing >= 0
        SiameseSitArt(g: g, p: self, response: response).draw()
    }
}
