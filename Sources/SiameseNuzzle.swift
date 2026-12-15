import CoreGraphics
import Foundation

/// Pose 04. Bring the cheek to the folded paw, rub twice, peek up, then let go.
struct SiameseNuzzle {
    struct Pose {
        var attention: CGFloat = 0
        var lift: CGFloat = 0
        var tuck: CGFloat = 0
        var eyes: CGFloat = 0
        var rub: CGFloat = 0
        var follow: CGFloat = 0
        var peek: CGFloat = 0
        var settle: CGFloat = 0
    }

    private var stopped: CGFloat?

    mutating func interrupt(at now: CGFloat) {
        if stopped == nil { stopped = now }
    }

    func pose(at t: CGFloat) -> Pose {
        guard t > 0.24, t < 6.28 else { return Pose() }
        func ease(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let u = max(0, min(1, (t - start) / (end - start)))
            return u * u * (3 - 2 * u)
        }
        func beat(_ start: CGFloat, _ peak: CGFloat, _ release: CGFloat, _ end: CGFloat) -> CGFloat {
            ease(start, peak) * (1 - ease(release, end))
        }
        // The soft wrist yields a little after each press of the cheek.
        func strokes(delay: CGFloat) -> CGFloat {
            let first = beat(1.44 + delay, 1.98 + delay, 2.05 + delay, 2.54 + delay)
            let second = beat(2.64 + delay, 3.13 + delay, 3.24 + delay, 3.84 + delay)
            return first + 0.83 * second
        }
        let fade = stopped.map { 1 - ease($0, $0 + 0.29) } ?? 1
        return Pose(
            attention: fade * beat(0.24, 0.73, 5.29, 6.28),
            lift: fade * beat(0.70, 1.41, 4.70, 5.47),
            tuck: fade * beat(0.95, 1.58, 4.46, 5.39),
            eyes: fade * beat(1.09, 1.50, 3.77, 4.30),
            rub: fade * strokes(delay: 0),
            follow: fade * strokes(delay: 0.085),
            peek: fade * beat(3.88, 4.25, 4.94, 5.74),
            settle: fade * (beat(0.43, 0.69, 0.71, 0.95) + beat(5.33, 5.47, 5.50, 5.78))
        )
    }
}
