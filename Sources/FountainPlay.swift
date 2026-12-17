import AppKit

struct FountainState: Codable, Equatable {
    var origin: P?
    var due: Date
    init(now: Date) { due = now.addingTimeInterval(15) }
    mutating func drink(at date: Date) { due = date.addingTimeInterval(.random(in: 120...180)) }
}

/// Share the same phase between the tongue, head dip and expanding water rings.
struct Drinking {
    let facing: CGFloat
    let reduced: Bool
    private let laps = Int.random(in: 4...6)
    private let period = Double.random(in: 0.26...0.31)
    private(set) var age = 0.0
    private var first: Double { 0.46 }
    private var pause: Double { first + Double(laps) * period }
    private var second: Double { pause + 0.53 }
    private var end: Double { second + 4 * period }
    var satisfied: Bool { age >= end + 0.32 }
    var done: Bool { age >= end + 1.46 }
    var secondRound: Bool { age >= second }
    private var roundTime: Double? {
        if (first..<pause).contains(age) { return age - first }
        if (second..<end).contains(age) { return age - second }
        return nil
    }
    var phase: CGFloat? {
        guard !reduced, let roundTime else { return nil }
        return (roundTime / period).truncatingRemainder(dividingBy: 1)
    }
    var tongue: CGFloat {
        guard let phase else { return 0 }
        return pow(max(0, sin(phase * .pi)), 2)
    }
    var dip: CGFloat {
        if reduced { return satisfied ? 0 : 0.9 }
        let lower = ease(age / first) * (1 - ease((age - end) / 0.32))
        let swallow = ease((age - pause) / 0.24) * (1 - ease((age - second + 0.24) / 0.24))
        return lower * (0.36 + 0.29 * tongue - 0.29 * swallow)
    }
    var joy: CGFloat { reduced ? 0.55 : ease((age - end - 0.32) / 1.14) }
    mutating func advance(_ dt: Double) { age += dt }
    func pose(_ time: CGFloat) -> CatRenderer.WalkerPose {
        // Hold the shoulders still during a run of laps. Only the tongue
        // cycles at lap speed. Lift the chin for the swallow between runs.
        let lower: CGFloat = reduced ? (satisfied ? 0 : 1) : ease(age / first) * (1 - ease((age - end) / 0.42))
        let pauseLift: CGFloat = reduced ? 0 : ease((age - pause) / 0.21) * (1 - ease((age - second + 0.23) / 0.23))
        let gulp: CGFloat = reduced ? 0 : ease((age - end - 0.06) / 0.28) * (1 - ease((age - end - 0.37) / 0.32))
        let rest: CGFloat = reduced ? 0 : ease((age - end - 0.26) / 0.34) * (1 - ease((age - end - 1.07) / 0.36))
        let beat = CatRenderer.WalkerPose.ContactBeat(lean: lower * (1 - pauseLift * 0.24),
            dip: lower * (1 - pauseLift * 0.67), swallow: pauseLift + gulp,
            blink: max(pauseLift, rest), rest: rest)
        return CatRenderer.WalkerPose(
            pose: satisfied ? .sit : .crouch, contact: .drinking, beat: beat, phase: 0, facing: facing, air: 0, time: time,
            blink: satisfied || (roundTime != nil && secondRound) || (age > pause && age < second - 0.22),
            lap: tongue, crouchProgress: dip)
    }
}
