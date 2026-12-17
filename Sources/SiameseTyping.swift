import CoreGraphics
import Foundation

/// Pose 02. Keep just the current motion per paw, in the drawing's 1254-unit space.
struct SiameseTyping {
    struct Paw {
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        var lift: CGFloat = 0
        var pressure: CGFloat = 0
        var reach: CGFloat = 0
        var glow: CGFloat = 0
        var target = CGPoint.zero
    }

    struct Pose {
        var left = Paw()
        var right = Paw()
        var attention: CGFloat = 0
        var eyes: CGFloat = 0
        var impact: CGFloat { max(left.pressure, right.pressure) }
    }

    static func keyPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let u = x / 15
        let v = y / 5
        return CGPoint(x: 244 + 720 * u + v * (26 + 78 * u), y: 1021 - 34 * u + v * (146 - 17 * u))
    }

    private static func ease(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat {
        let u = max(0, min(1, (t - a) / (b - a)))
        return u * u * (3 - 2 * u)
    }

    private struct Strike {
        let time: CGFloat
        let from: Paw
        let target: CGPoint
        let left: Bool

        func sample(_ now: CGFloat) -> Paw {
            let t = now - time
            guard t >= 0, t < 0.40 else { return Paw() }
            // An interrupted reach starts at the current wrist position.
            let up = ease(t, 0, 0.057)
            let down = ease(t, 0.057, 0.115)
            let travel = ease(t, 0, 0.106)
            let back = ease(t, 0.156, 0.365)
            let load = ease(t, 0.092, 0.122) * (1 - ease(t, 0.152, 0.197))
            let bounce = ease(t, 0.158, 0.233) * (1 - ease(t, 0.233, 0.365))
            let lift = from.lift * (1 - up) + up - down + 0.47 * bounce
            let wristX = left ? min(495, max(343, target.x)) : min(887, max(629, target.x))
            let offset = (wristX - (left ? 410 : 618)) * (1 - back)
            let depth = target.y - (left ? 1036 : 1010) + 8
            let raised = -77 * (up - down + 0.47 * bounce)
            let dx = from.dx * (1 - travel) + travel * offset
            let dy = from.dy * (1 - up) + raised + depth * down * (1 - back) + 7 * load
            return Paw(
                dx: dx, dy: dy, lift: lift, pressure: from.pressure * (1 - up) + load,
                reach: (from.reach * (1 - up) + up) * (1 - back),
                glow: ease(t, 0.089, 0.118) * (1 - ease(t, 0.20, 0.40)), target: target)
        }
    }

    private var left: Strike?
    private var right: Strike?
    private var last: CGFloat = -10
    private var startFocus: CGFloat = 0
    private var startEyes: CGFloat = 0

    mutating func press(_ key: PhysicalKey, at time: CGFloat) {
        let near = key.prefersLeftPaw
        let old = near ? left : right
        // Group simultaneous modifiers and very fast repeats into one readable tap.
        if let old, time - old.time < 0.095 { return }
        let current = pose(at: time)
        startFocus = current.attention
        startEyes = current.eyes
        last = time
        // Keep the actual key for lighting even if the wrist cannot reach the edge.
        let cap = KeyboardLayout.lookup[key.visualKey]
        let center = cap?.normalizedCenter ?? CGPoint(x: 0.5, y: 0.5)
        let target = Self.keyPoint((1 - center.x) * 15, (1 - center.y) * 5)
        let hit = Strike(time: time, from: near ? current.left : current.right, target: target, left: near)
        if near { left = hit } else { right = hit }
    }

    func pose(at time: CGFloat) -> Pose {
        let age = time - last
        guard age >= 0, age < 1.12 else { return Pose() }
        let focus = startFocus + (1 - startFocus) * Self.ease(age, 0.035, 0.32)
        let eyes = startEyes + (1 - startEyes) * Self.ease(age, 0, 0.105)
        return Pose(
            left: left?.sample(time) ?? Paw(), right: right?.sample(time) ?? Paw(),
            attention: focus * (1 - Self.ease(age, 0.53, 1.12)),
            eyes: eyes * (1 - Self.ease(age, 0.38, 0.92)))
    }

    // Preserve the contact phase of the most recent tap when a cub has
    // to put its paw down first. Taps after the return use normal timing.
    func returningPaw(at time: CGFloat, available: CGFloat) -> Paw {
        guard let left, time >= available else { return Paw() }
        if left.time >= available { return left.sample(time) }
        return left.sample(left.time + (time - available) * 1.35)
    }

    // Synthetic input for the preview only. No events are sent to the OS or counters.
    private static let rhythm: [(CGFloat, PhysicalKey)] = [
        (0.46, .j), (0.83, .f), (1.12, .k), (1.34, .d), (1.52, .l), (1.69, .s), (1.94, .space),
        (2.56, .i), (2.75, .r), (2.89, .n), (3.04, .f), (3.21, .o), (3.34, .e), (3.53, .j),
        (3.76, .space), (4.37, .s), (4.57, .d), (4.83, .k), (5.08, .j), (5.47, .enter),
    ]
    static func demo(at time: CGFloat) -> Self {
        guard let end = rhythm.last?.0, time < end + 1.12 else { return Self() }
        var result = Self()
        for (when, key) in rhythm where when <= time { result.press(key, at: when) }
        return result
    }
}
