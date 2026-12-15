import CoreGraphics

/// Pose 05. A sleepy nod, a long inhale and a shorter release.
struct SiameseYawn {
    struct Pose: Equatable {
        var attention: CGFloat = 0
        var nod: CGFloat = 0
        var inhale: CGFloat = 0
        var chin: CGFloat = 0
        var jaw: CGFloat = 0
        var tongue: CGFloat = 0
        var lids: CGFloat = 0
        var ears: CGFloat = 0
        var flick: CGFloat = 0
    }

    private var stopped: CGFloat?

    mutating func interrupt(at time: CGFloat) {
        if stopped == nil { stopped = time }
    }

    func pose(at t: CGFloat) -> Pose {
        guard t > 0.18 && t < 5.88 else { return Pose() }
        func ease(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let u = max(0, min(1, (t - start) / (end - start)))
            return u * u * (3 - 2 * u)
        }
        let fade = stopped.map { 1 - ease($0, $0 + 0.30) } ?? 1
        func beat(_ start: CGFloat, _ peak: CGFloat, _ release: CGFloat, _ end: CGFloat) -> CGFloat {
            fade * ease(start, peak) * (1 - ease(release, end))
        }
        let sleepy = beat(0.44, 1.05, 1.10, 1.64)
        let exhale = beat(3.26, 3.76, 3.82, 4.70)
        let mouth = 0.21 * beat(1.17, 1.68, 3.04, 3.58) + 0.79 * beat(1.53, 2.42, 2.81, 3.39)
        // Open halfway during the exhale, then linger before looking up.
        let waking = 0.47 * beat(1.15, 1.85, 3.46, 4.18) + 0.53 * beat(1.15, 1.85, 4.29, 5.05)
        return Pose(
            attention: beat(0.18, 0.93, 4.75, 5.88),
            nod: sleepy + 1.18 * exhale,
            inhale: beat(0.90, 2.29, 2.73, 3.69) - 0.32 * exhale,
            chin: beat(1.04, 2.30, 2.81, 3.59),
            jaw: mouth,
            tongue: beat(1.85, 2.58, 2.91, 3.33),
            lids: max(0.60 * sleepy, waking),
            ears: beat(1.21, 2.36, 2.96, 3.68),
            flick: beat(3.81, 3.97, 3.99, 4.20) - 0.38 * beat(4.13, 4.28, 4.30, 4.53))
    }
}
