import AppKit

/// One visit in board coordinates. Pausing the clock during a drag keeps the paws planted.
struct ScratchVisit {
    var upgraded = false
    let facing: CGFloat
    let reduced: Bool
    private let first = Int.random(in: 3...5)
    private let last = Int.random(in: 3...5)
    private let period = Double.random(in: 0.39...0.48)
    private(set) var age: Double = 0
    private(set) var leaving = false
    private var start: Double { 0.93 }
    private var pause: Double { start + Double(first) * period }
    private var resume: Double { pause + 0.59 }
    private var finish: Double { resume + Double(last) * period * 0.84 }
    private var off: Double { finish + (upgraded && !reduced && !leaving ? 2.0 : 0.86) }
    var done: Bool { age >= off + 0.43 }
    var active: Bool { (start..<pause).contains(age) || (resume..<finish).contains(age) }
    var second: Bool { age >= resume }
    var stepping: Bool { !reduced && (age < 0.43 || age >= off) }
    var cycle: CGFloat {
        if reduced { return 0.9 }
        if age < pause { return max(0, (age - start) / period) }
        if age < resume { return Double(first) }
        return Double(first) + min(Double(last), (age - resume) / (period * 0.84))
    }
    var stretch: CGFloat {
        if reduced { return 0.76 }
        let bow = ease((age - 0.43) / 0.50) * (1 - ease((age - finish) / 0.48))
        let rest = ease((age - pause) / 0.24) * (1 - ease((age - pause - 0.34) / 0.25))
        return bow * (1 - 0.7 * rest)
    }
    var feet: P {
        let progress = reduced ? 1 : min(1, age / 0.43, max(0, 1 - (age - off) / 0.43))
        return point(103 - facing * (57 - 44 * progress), 140 - 30 * progress - 4 * 21 * progress * (1 - progress))
    }
    mutating func leave() {
        if leaving { return }
        leaving = true
        if age < 0.43 { age = off + 0.43 - age } else if age < finish { age = finish }
    }
    mutating func step(_ dt: Double) {
        age += dt * (leaving ? 2.6 : 1)
    }
    func pose(_ time: CGFloat) -> CatRenderer.WalkerPose {
        if stepping {
            let jumpingOn = age < 0.43
            let u = (jumpingOn ? age : age - off) / 0.43
            return CatRenderer.WalkerPose(
                pose: .air, phase: 0, facing: jumpingOn ? facing : -facing, air: u, time: time, blink: false)
        }
        if upgraded && !leaving && !reduced && age >= finish + 0.48 {
            let reach = sin(.pi * min(1, (age - finish - 0.48) / 1.52))
            return CatRenderer.WalkerPose(pose: .crouch, contact: .scratching, phase: 0, facing: facing,
                air: 0, time: time, blink: true, scratchStretch: reach, crouchProgress: reach)
        }
        let pleased = age >= finish + 0.40 && !leaving
        let contented = second && active && age > resume + 0.3 && age < finish - 0.1
        let blink = reduced ? 0 : ease((age - pause) / 0.12) * (1 - ease((age - pause - 0.28) / 0.19))
        let rest = reduced ? 0 : ease((age - finish) / 0.46) * (1 - ease((age - finish - 0.56) / 0.29))
        let beat = CatRenderer.WalkerPose.ContactBeat(blink: max(blink, rest), rest: rest)
        return CatRenderer.WalkerPose(
            pose: pleased ? .sit : .crouch, contact: .scratching, beat: beat, phase: 2 * .pi * cycle, facing: facing, air: 0,
            time: time, blink: pleased || (!reduced && (contented || (age > pause + 0.09 && age < pause + 0.33))),
            scratchStretch: stretch, crouchProgress: stretch)
    }
}
