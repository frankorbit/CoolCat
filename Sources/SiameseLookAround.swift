import CoreGraphics

/// Pose 07. An ear picks up a sound, the eyes find it and the neck follows.
/// Signed turns are in screen space: positive is right, positive pitch is down.
struct SiameseLookAround {
    struct Pose: Equatable {
        var attention: CGFloat = 0
        var yaw: CGFloat = 0
        var pitch: CGFloat = 0
        var roll: CGFloat = 0
        var shoulder: CGFloat = 0
        var leftEar: CGFloat = 0
        var rightEar: CGFloat = 0
        var gazeX: CGFloat = 0
        var gazeY: CGFloat = 0
        var blink: CGFloat = 0

        // The original drawing's eye line is tilted by 18 degrees.
        // Rotate in that basis so the nose travels farther than the temples.
        func project(_ point: CGPoint, depth: CGFloat) -> CGPoint {
            let dx = point.x - 505, dy = point.y - 465
            let u = 0.95 * dx + 0.312 * dy
            let v = 0.95 * dy - 0.312 * dx
            let surface = max(0, depth - 0.00165 * u * u - 0.00085 * v * v)
            let across = yaw * surface - 0.27 * yaw * yaw * u
            let down = pitch * surface * 0.31 - 0.065 * yaw * yaw * v
            return CGPoint(x: point.x + 0.95 * across - 0.312 * down,
                           y: point.y + 0.312 * across + 0.95 * down)
        }
    }

    private var stopped: CGFloat?

    mutating func interrupt(at t: CGFloat) {
        if stopped == nil { stopped = t }
    }

    func pose(at t: CGFloat) -> Pose {
        guard t > 0.22, t < 6.51 else { return Pose() }
        func ease(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
            let u = min(1, max(0, (t - a) / (b - a)))
            return u * u * (3 - 2 * u)
        }
        let fade = stopped.map { 1 - ease($0, $0 + 0.32) } ?? 1
        guard fade > 0 else { return Pose() }
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            fade * ease(a, b) * (1 - ease(c, d))
        }

        let listen = beat(0.30, 0.64, 5.47, 6.51)
        let left = beat(0.61, 1.32, 2.54, 3.30)
        let right = beat(2.54, 3.30, 4.06, 4.83)
        let down = beat(4.06, 4.83, 5.38, 6.15)
        let high = beat(1.01, 1.78, 2.39, 2.97)
        let flick = beat(1.88, 2.01, 2.03, 2.24)
        let scan = beat(0.44, 0.59, 2.43, 2.68)
        let follow = beat(2.43, 2.68, 3.91, 4.16)
        let lower = beat(3.91, 4.16, 5.19, 5.45)
        return Pose(
            attention: listen,
            yaw: -0.94 * left + 0.92 * right + 0.58 * down,
            pitch: -high - 0.33 * right + 0.76 * down,
            roll: -0.16 * listen - 0.035 * left - 0.40 * right + 0.24 * down,
            shoulder: -beat(0.82, 1.55, 2.69, 3.53) + beat(2.69, 3.53, 4.32, 5.92),
            leftEar: -0.25 * beat(0.22, 0.38, 0.44, 0.76) - 0.14 * flick - 0.12 * right,
            rightEar: -0.19 * high + 0.25 * beat(2.17, 2.33, 2.42, 2.76) - 0.16 * down,
            gazeX: -33 * scan + 11 * left * (1 - ease(2.43, 2.68)) + 33 * follow - 12 * right + 16 * lower,
            gazeY: -12 * scan - 5 * high + 2 * follow + 32 * lower,
            blink: beat(2.71, 2.80, 2.82, 2.98) + beat(5.53, 5.69, 5.75, 6.03))
    }
}
