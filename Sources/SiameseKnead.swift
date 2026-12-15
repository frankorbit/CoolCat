import CoreGraphics

/// Pose 08. One paw takes the kitten's weight before the other curls up.
/// All contacts are drawing coordinates. No input events are generated.
struct SiameseKnead {
    struct Paw: Equatable {
        var lift: CGFloat = 0
        var pressure: CGFloat = 0
        var reach: CGFloat = 0
        var glow: CGFloat = 0
        var target = CGPoint.zero
        var offset = CGPoint.zero
    }

    struct Pose: Equatable {
        var focus: CGFloat = 0
        var eyes: CGFloat = 0
        var stand: CGFloat = 0
        var rock: CGFloat = 0
        var nod: CGFloat = 0
        var left = Paw()
        var right = Paw()
    }

    private var stopped: CGFloat?

    mutating func interrupt(at time: CGFloat) {
        if stopped == nil { stopped = time }
    }

    func pose(at time: CGFloat) -> Pose {
        let t = min(time, stopped ?? time)
        guard t > 0.18, time < 7.24 else { return Pose() }
        func ease(_ u: CGFloat) -> CGFloat {
            let x = min(1, max(0, u))
            return x * x * (3 - 2 * x)
        }
        let fade = stopped.map { 1 - ease((time - $0) / 0.32) } ?? 1
        guard fade > 0 else { return Pose() }
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            fade * ease((t - a) / (b - a)) * (1 - ease((t - c) / (d - c)))
        }

        // Four cycles, easing into a quicker middle pair then lingering
        // on the last press. The head trails the shoulder by a few frames.
        let u = min(1, max(0, (t - 0.81) / 5.16))
        let phase = 8 * CGFloat.pi * u - 0.52 * sin(2 * .pi * u)
        let stand = beat(0.31, 1.00, 5.83, 6.63)
        let rhythm = beat(0.81, 1.19, 5.59, 5.97)
        let rock = -sin(phase - 0.24) * rhythm
        func paw(_ left: Bool) -> Paw {
            let sign: CGFloat = left ? 1 : -1
            let load = sign * sin(phase)
            let lift = ease(-load) * rhythm
            let pressure = ease((load - 0.06) / 0.89) * rhythm
            let reach = ease((load + 0.35) / 0.75) * beat(0.81, 1.05, 5.73, 5.97)
            let glow = ease((sign * sin(phase - 0.16) + 0.09) / 1.02) * rhythm
            let target = SiameseTyping.keyPoint(left ? 3.25 : 8.25, 2.5)
            let home = CGPoint(x: left ? 410 : 618, y: left ? 988 : 970)
            let dx = (target.x - home.x) * reach - sign * 21 * lift
            let dy = (target.y - home.y - 55) * reach + 7 * pressure - 117 * lift
            return Paw(lift: lift, pressure: pressure, reach: reach, glow: glow,
                       target: rhythm > 0 ? target : .zero, offset: CGPoint(x: dx, y: dy))
        }
        return Pose(
            focus: beat(0.18, 0.76, 6.38, 7.24),
            eyes: 0.54 * beat(0.37, 0.93, 6.34, 7.09) + 0.46 * beat(0.85, 1.18, 5.91, 6.46),
            stand: stand, rock: rock, nod: rhythm * pow(sin(phase - 0.48), 2),
            left: paw(true), right: paw(false))
    }
}
