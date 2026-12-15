import CoreGraphics
import Foundation

/// Pose 03. A stroke is motion across the moving face, never a stationary hover.
struct SiamesePetting {
    struct Pose {
        var lift: CGFloat = 0
        var eyes: CGFloat = 0
        var lean: CGFloat = 0
        var ears: CGFloat = 0
        var heart: CGFloat = 0
    }

    private var previous: CGPoint?
    private var lastFrame: CGFloat = -1
    private var lastMotion: CGFloat = -10
    private var lastStroke: CGFloat = -10
    private var lastHeart: CGFloat = -10
    private var distance: CGFloat = 0
    private var strength: CGFloat = 0
    private var aim: CGFloat = 0
    private var pose = Pose()

    // Points are in the 1254-unit artboard. Sampling in the preview requires no input permission.
    @discardableResult
    mutating func sample(_ point: CGPoint?, at now: CGFloat) -> Bool {
        let dt = max(0, min(0.08, now - lastFrame))
        if now - lastFrame > 0.15 || point == nil {
            previous = nil
            distance = 0
        }
        if now - lastMotion > 0.36 { distance = 0 }
        lastFrame = now
        var moved = false
        if let point, let old = previous {
            let d = hypot(point.x - old.x, point.y - old.y)
            if d > 0.5 && d < 230 {
                lastMotion = now
                distance += d
                if distance >= 23 {
                    moved = true
                    lastStroke = now
                    strength = min(1, 0.63 + distance / 360)
                    aim = max(-1, min(1, (point.x - 500) / 170))
                    if distance >= 155 && now - lastHeart > 1.6 {
                        lastHeart = now
                        distance = 26
                    }
                }
            } else if d >= 230 {
                distance = 0
            }
        }
        previous = point
        let age = now - lastStroke

        if age > 0.42 { strength = 0 }
        func approach(_ value: CGFloat, _ goal: CGFloat, _ speed: CGFloat) -> CGFloat {
            value + (goal - value) * (1 - exp(-speed * dt))
        }
        pose.lift = approach(pose.lift, strength, strength > 0 ? 7 : 4.6)
        pose.lean = approach(pose.lean, aim * strength, strength > 0 ? 8 : 4.6)
        pose.eyes = approach(pose.eyes, min(1, strength * 1.55), strength > 0 ? 17 : 6.8)
        pose.ears = approach(pose.ears, strength, strength > 0 ? 11 : 5.6)
        let ageHeart = now - lastHeart
        pose.heart = ageHeart > 0 && ageHeart < 1.36 ? ageHeart / 1.36 : 0
        if age > 2 { pose = Pose() }
        return moved
    }

    var current: Pose { pose }

    // Replays the same gesture as a series of cursor samples, without moving the system pointer.
    static func demoPoint(at t: CGFloat) -> CGPoint? {
        guard (0.42...2.42).contains(t) || (3.15...5.18).contains(t) else { return nil }
        let phase = (t - 0.42) * 4.7
        return CGPoint(x: 477 - 167 * cos(phase), y: 386 - 46 * sin(phase))
    }
}
