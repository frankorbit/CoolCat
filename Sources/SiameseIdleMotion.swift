import CoreGraphics

/// Poses 10–12 share the head projection and the idle clock. Interrupting
/// freezes the action, then eases each joint back to its resting position.
struct SiameseIdleMotion {
    enum Action: CaseIterable { case lookAtTail, slowBlink, patMouse }

    let action: Action
    init(_ action: Action) { self.action = action }

    struct Pose: Equatable {
        var look = SiameseLookAround.Pose()
        var rise: CGFloat = 0
        var hook: CGFloat = 0
        var dip: CGFloat = 0
        var twitch: CGFloat = 0

        var affection: CGFloat = 0
        var heart: CGFloat = 0
        var reach: CGFloat = 0
        var lift: CGFloat = 0
        var press: CGFloat = 0

        var paw: CGPoint {
            let arc = 4 * reach * (1 - reach)
            return CGPoint(x: 410 - 271 * reach - 18 * arc, y: 988 + 19 * reach - 115 * lift - 51 * arc + 12 * press)
        }
        var elbow: CGPoint {
            CGPoint(x: 333 - 45 * reach, y: 939 - 39 * reach - 22 * lift + 13 * press)
        }

        // Start the bend near the base and let it travel out to the tip.
        // Unwind through the upright pose on the way back, even on keypress.
        var tip: CGPoint {
            CGPoint(x: 1112 - 157 * hook + 89 * dip - 10 * twitch,
                    y: 239 + 185 * hook + 148 * dip + 21 * twitch)
        }
    }

    private var stopped: CGFloat?
    mutating func interrupt(at time: CGFloat) {
        if stopped == nil { stopped = time }
    }

    func pose(at time: CGFloat) -> Pose {
        let t = min(time, stopped ?? time)
        guard t > 0.18, time < 7.6 else { return Pose() }
        func smooth(_ a: CGFloat, _ b: CGFloat, _ v: CGFloat) -> CGFloat {
            let u = min(1, max(0, (v - a) / (b - a)))
            return u * u * (3 - 2 * u)
        }
        let elapsed = time - t
        let release = 1 - smooth(0, 0.38, elapsed)
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            smooth(a, b, t) * (1 - smooth(c, d, t))
        }
        switch action {
        case .slowBlink:
            let trust = beat(0.32, 1.15, 5.52, 6.84) * release
            let closed = beat(1.41, 2.54, 3.38, 4.86) * release
            let soften = beat(1.10, 2.39, 4.25, 5.77) * release
            let look = SiameseLookAround.Pose(
                attention: trust, roll: -0.14 * trust + 0.24 * soften,
                leftEar: -0.19 * soften, rightEar: 0.09 * soften,
                gazeY: 12 * trust, blink: closed)
            let u = min(1, max(0, (t - 3.25) / 2.23))
            let heart = u < 1 ? u + (1 - u) * (1 - release) : 0
            return Pose(look: look, affection: soften, heart: u > 0 && release > 0 ? heart : 0)
        case .patMouse:
            let focus = beat(0.29, 0.69, 5.11, 6.67) * release
            let turn = beat(0.51, 1.38, 4.91, 6.13) * release
            let press = (beat(2.06, 2.23, 2.30, 2.56) + beat(3.20, 3.35, 3.46, 3.75)) * release
            let lift = beat(0.96, 1.57, 1.91, 2.20) + 0.88 * beat(2.34, 2.83, 3.04, 3.34)
                + beat(3.54, 4.04, 4.43, 5.24)
            let reach = beat(1.04, 2.04, 4.01, 5.17)
            let home = 1 - smooth(0.03, 0.56, elapsed)
            let look = SiameseLookAround.Pose(
                attention: focus, yaw: -0.48 * turn, pitch: 0.70 * turn + 0.24 * press,
                roll: -0.05 * turn + 0.08 * lift * release,
                shoulder: -0.72 * turn, leftEar: -0.09 * press, rightEar: 0.13 * lift * release,
                gazeX: -18 * focus, gazeY: 31 * focus - 7 * lift * release)
            return Pose(look: look, reach: reach * home, lift: lift * home, press: press)
        case .lookAtTail:
            break
        }
        let hook = beat(1.03, 2.67, 5.14, 6.46) * release
        let rise = beat(0.18, 1.29, 6.15, 7.48) * (1 - smooth(0.23, 0.72, elapsed))
        guard rise > 0 else { return Pose() }
        let dip = beat(3.86, 4.84, 5.08, 5.92) * release
        let twitch = (beat(2.74, 3.02, 3.03, 3.31) - 0.52 * beat(3.17, 3.44, 3.45, 3.84)) * release

        let alert = beat(0.53, 0.96, 5.88, 6.97) * release
        let glance = beat(0.46, 0.68, 5.84, 6.27) * release
        let turn = beat(0.83, 1.89, 5.75, 6.89) * release
        let lean = beat(1.52, 2.83, 3.85, 4.71) * release
        let nod = beat(4.07, 4.99, 5.32, 6.18) * release
        let focus = beat(1.13, 2.55, 5.14, 6.12) * release
        let eyes = beat(3.92, 4.85, 5.12, 5.90) * release
        let look = SiameseLookAround.Pose(
            attention: alert, yaw: 0.82 * turn + 0.16 * lean - 0.13 * nod,
            pitch: -0.68 * turn + 0.49 * lean + 1.29 * nod,
            roll: -0.24 * alert - 0.27 * turn + 0.13 * lean + 0.47 * nod,
            shoulder: beat(1.08, 2.49, 5.37, 6.72) * release,
            leftEar: -0.12 * turn - 0.17 * beat(3.04, 3.17, 3.18, 3.54) * release,
            rightEar: -0.25 * beat(0.32, 0.48, 0.53, 0.94) * release - 0.12 * nod,
            gazeX: 32 * glance - 6 * focus - 5 * eyes,
            gazeY: -9 * glance + 20 * focus + 20 * eyes + 3 * twitch,
            blink: beat(5.91, 6.09, 6.18, 6.40) * release)
        return Pose(look: look, rise: rise, hook: hook, dip: dip, twitch: twitch)
    }
}
