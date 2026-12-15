import CoreGraphics
import Foundation

/// Pose in edge-local coordinates. The opening is above y=0, the
/// viewer-facing lip below it. Rotate the support, never mirror the eyes.
struct SiamesePeek {
    enum Edge { case bottom, left, right }
    static let stage = CGSize(width: 768, height: 600)
    static let duration: CGFloat = 10
    let edge: Edge
    let head, gaze: CGPoint
    let tilt, turn, twitch, blink, wink, reveal, rim: CGFloat
    let pawA, pawB: CGFloat
    var pawSpacing: CGFloat { edge == .bottom ? 179 : 158 }

    static func ease(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let u = min(1, max(0, (t - a) / (b - a)))
        return u * u * (3 - 2 * u)
    }

    init(at time: CGFloat, tracking: CGPoint = .zero, shy: CGFloat = 0) {
        // After the tour, wait at the bottom with a gentle breathing
        // motion so the user can interact or bring up the replay menu.
        let idle = max(0, time - Self.duration - 2.74)
        let t = max(0, time - idle).truncatingRemainder(dividingBy: Self.duration)
        let bottom = t < 3.8
        let right = t >= 6.8
        edge = bottom ? .bottom : (right ? .right : .left)
        let local = t - (bottom ? 0 : (right ? 6.8 : 3.8))
        let end: CGFloat = bottom ? 3.8 : (right ? 3.2 : 3)
        func ease(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Self.ease(local, a, b) }
        func pulse(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            ease(a, b) * (1 - ease(c, d))
        }
        let hide = ease(end - 0.71, end - 0.20)
        let show = (1 - hide) * (1 - shy)
        let rise = bottom ? 0.80 * ease(0.12, 0.91) + 0.20 * ease(1.25, 1.91) : ease(0.13, 1.04)
        let depth = rise * show
        let direction: CGFloat = right ? -1 : 1
        reveal = depth
        rim = ease(0, 0.17) * (1 - ease(end - 0.17, end))
        let grip = 1 - ease(end - 0.37, end - 0.11)
        pawA = ease(0.06, 0.45) * grip * (1 - 0.86 * shy)
        pawB = ease(0.21, 0.61) * (1 - ease(end - 0.49, end - 0.19)) * (1 - 0.86 * shy)
        let lean = bottom ? ease(1.21, 2.05) : ease(0.63, 1.42)
        let bob = pulse(0.70, 1.03, 1.04, 1.45)
        let focus = pulse(0.84, 1.15, end - 0.94, end - 0.66)
        let look =
            bottom
            ? 0.91 - 1.64 * ease(1.12, 1.45) + 0.62 * ease(2.36, 2.68)
            : direction * (0.86 - 0.78 * ease(1.1, 1.51))
        let x = look + (tracking.x - look * min(1, hypot(tracking.x, tracking.y))) * focus
        let y = -0.28 + 0.22 * lean + tracking.y * focus
        gaze = CGPoint(x: max(-1, min(1, x)), y: max(-1, min(1, y)))
        turn = (bottom ? 0.53 - 1.06 * lean : 0.37 * direction) + 0.20 * gaze.x
        let angle = bottom ? -0.14 + 0.34 * lean : direction * (0.23 + 0.24 * lean)
        tilt = angle + 0.025 * gaze.x + 0.015 * sin((t + idle) * 4) - (bottom ? 0 : direction * .pi / 2)
        let lift: CGFloat = bottom ? 144 : (right ? 182 : 158)
        let shift = bottom ? -17 * lean + 8 * gaze.x : direction * (30 + 15 * lean + 5 * gaze.y)
        head = CGPoint(x: shift, y: 340 - (340 + lift + 6 * bob + 3 * sin((t + idle) * 4.7)) * depth)
        twitch = pulse(0.74, 0.84, 0.87, 1.01) - 0.45 * pulse(1.00, 1.08, 1.10, 1.24)
        let wait = idle.truncatingRemainder(dividingBy: 4.7)
        let idleBlink = Self.ease(wait, 2.1, 2.22) * (1 - Self.ease(wait, 2.27, 2.46))
        blink = bottom ? max(idleBlink, pulse(1.23, 1.33, 1.36, 1.48)) : (right ? 0 : pulse(1.61, 1.72, 1.76, 1.90))
        wink = right ? pulse(1.32, 1.47, 1.88, 2.11) : 0
    }

    var orientation: CGFloat {
        switch edge {
        case .bottom: return 0
        case .left: return .pi / 2
        case .right: return -.pi / 2
        }
    }
    var origin: CGPoint {
        switch edge {
        case .bottom: return CGPoint(x: 384, y: 575)
        case .left: return CGPoint(x: 25, y: 300)
        case .right: return CGPoint(x: 743, y: 300)
        }
    }
    func transform(in bounds: CGRect) -> CGAffineTransform {
        let unit = min(bounds.width / Self.stage.width, bounds.height / Self.stage.height)
        let x =
            edge == .left
            ? bounds.minX
            : edge == .right ? bounds.maxX - Self.stage.width * unit : bounds.midX - Self.stage.width * unit / 2
        let y = edge == .bottom ? bounds.maxY - Self.stage.height * unit : bounds.midY - Self.stage.height * unit / 2
        return CGAffineTransform(translationX: x, y: y).scaledBy(x: unit, y: unit)
            .translatedBy(x: origin.x, y: origin.y).rotated(by: orientation)
    }
    func draw(in g: CGContext, bounds: CGRect) {
        guard rim > 0 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.clip(to: bounds)
        g.concatenate(transform(in: bounds))
        g.setLineCap(.round)
        g.setLineJoin(.round)
        SiamesePeekArt(g: g, p: self).draw()
    }

    /// Real-time reaction is separate from the deterministic replay clock.
    /// A deliberate approach triggers one duck until the pointer moves away.
    struct Interaction {
        private var last: CGFloat = 0
        private var armed = false
        private var entered: CGFloat?
        private var caught: CGFloat?
        private var edge: Edge?
        private(set) var tracking = CGPoint.zero
        private(set) var shy: CGFloat = 0

        mutating func update(at now: CGFloat, pose: SiamesePeek, cursor: CGPoint?, bounds: CGRect) {
            if edge != pose.edge {
                self = Interaction()
                edge = pose.edge
            }
            let dt = min(0.1, max(0, now - last))
            last = now
            var target = CGPoint.zero
            if let cursor, pose.reveal > 0.72 {
                let transform = pose.transform(in: bounds)
                let center = pose.head.applying(transform)
                let unit = hypot(transform.a, transform.b)
                let dx = (cursor.x - center.x) / max(0.001, unit)
                let dy = (cursor.y - center.y) / max(0.001, unit)
                let r = hypot(dx, dy)
                let gain = (1 - SiamesePeek.ease(r, 530, 1050)) / max(105, r)
                target = CGPoint(x: dx * gain, y: dy * gain)
                if r > 193 && caught == nil { armed = true }
                if armed && r < 117 && pose.reveal > 0.94 {
                    if entered == nil { entered = now }
                    if let entered, now - entered > 0.23 {
                        armed = false
                        caught = now
                    }
                } else {
                    entered = nil
                }
            } else {
                entered = nil
            }
            let smooth = 1 - exp(-dt * 13)
            tracking.x += (target.x - tracking.x) * smooth
            tracking.y += (target.y - tracking.y) * smooth
            if let start = caught {
                let t = now - start
                shy = SiamesePeek.ease(t, 0, 0.21) * (1 - SiamesePeek.ease(t, 0.39, 0.91))
                if t >= 0.91 { caught = nil }
            }
        }
    }
}
