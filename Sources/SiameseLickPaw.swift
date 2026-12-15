import CoreGraphics

/// Pose 09. A pair of short strokes, a glance, then one long stroke.
/// The tongue retracts before the paw moves away, even on interruption.
struct SiameseLickPaw {
    struct Pose: Equatable {
        var focus: CGFloat = 0
        var lift: CGFloat = 0
        var curl: CGFloat = 0
        var eyes: CGFloat = 0
        var bow: CGFloat = 0
        var tongue: CGFloat = 0
        var sweep: CGFloat = 0
        var yield: CGFloat = 0
        var peek: CGFloat = 0
        var settle: CGFloat = 0

        var paw: CGPoint {
            let arc = 4 * lift * (1 - lift)
            return CGPoint(x: 410 - 60 * arc + 10 * curl - 19 * peek + 5 * yield,
                           y: 988 - 261 * lift - 13 * curl + 26 * peek + 7 * yield + 5 * settle)
        }

        // Sweep across the fur, then roll the tip back towards the lip.
        var contact: CGPoint {
            CGPoint(x: paw.x + 3 + 25 * sweep, y: paw.y - 36 - 9 * sweep)
        }
    }

    private var stopped: CGFloat?
    mutating func interrupt(at time: CGFloat) {
        if stopped == nil { stopped = time }
    }

    func pose(at time: CGFloat) -> Pose {
        let t = min(time, stopped ?? time)
        guard t > 0.20, time < 7.35 else { return Pose() }
        func ease(_ v: CGFloat) -> CGFloat {
            let u = min(1, max(0, v))
            return u * u * (3 - 2 * u)
        }
        let elapsed = stopped.map { max(0, time - $0) } ?? 0
        let retract = 1 - ease(elapsed / 0.105)
        let fade = 1 - ease((elapsed - 0.08) / 0.37)
        guard fade > 0 else { return Pose() }
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            ease((t - a) / (b - a)) * (1 - ease((t - c) / (d - c)))
        }
        var bow: CGFloat = 0, tongue: CGFloat = 0, sweep: CGFloat = 0, pressure: CGFloat = 0
        func stroke(_ start: CGFloat, _ duration: CGFloat) {
            let u = (t - start) / duration
            guard u > 0, u < 1 else { return }
            bow = ease(u / 0.39) * (1 - ease((u - 0.52) / 0.48))
            tongue = ease((u - 0.17) / 0.22) * (1 - ease((u - 0.66) / 0.22))
            sweep = ease((u - 0.38) / 0.35)
            pressure = ease((u - 0.36) / 0.19) * (1 - ease((u - 0.65) / 0.24))
        }
        stroke(1.49, 0.84)
        stroke(2.36, 0.76)
        stroke(3.86, 1.13)
        return Pose(
            focus: fade * beat(0.20, 0.81, 5.81, 6.97),
            lift: fade * beat(0.68, 1.48, 5.21, 6.02),
            curl: fade * beat(0.89, 1.49, 5.07, 5.96),
            eyes: fade * (0.32 * beat(0.70, 1.38, 5.07, 5.67)
                + 0.68 * (beat(1.44, 1.74, 2.99, 3.38) + beat(3.78, 4.12, 4.88, 5.25))),
            bow: bow * fade, tongue: tongue * retract, sweep: sweep * retract,
            yield: pressure * fade,
            peek: fade * beat(3.04, 3.48, 3.62, 3.98),
            settle: fade * beat(5.86, 6.04, 6.07, 6.39))
    }
}
