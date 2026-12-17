import AppKit

struct LitterState: Codable {
    var origin: P?
    var due: Date
    init(now: Date) { due = now.addingTimeInterval(25) }
    mutating func covered(at now: Date) { due = now.addingTimeInterval(.random(in: 180...300)) }
}

/// The tray, sand and cat share one local coordinate system while being dragged.
struct LitterVisit {
    enum Stage { case enter, settle, squat, turn, bury, inspect, leave, done }
    static let center: CGFloat = 144
    static let approach: CGFloat = 96
    static let floor: CGFloat = 163
    let facing: CGFloat
    let reduced: Bool
    private let squatTime = Double.random(in: 1.7...2.3)
    private let strokes = Int.random(in: 6...9)
    private let beat = Double.random(in: 0.25...0.33)
    private(set) var age = 0.0
    private(set) var hurrying = false
    private var turn: Double { 1.02 + squatTime }
    private var dig: Double { turn + 0.68 }
    private var inspect: Double { dig + Double(strokes) * beat }
    private var leave: Double { inspect + 0.72 }
    var stage: Stage {
        if age < 0.53 { return .enter }
        if age < 1.02 { return .settle }
        if age < turn { return .squat }
        if age < dig { return .turn }
        if age < inspect { return .bury }
        if age < leave { return .inspect }
        if age < leave + 0.54 { return .leave }
        return .done
    }
    var covered: Bool { age >= inspect }
    var jumping: Bool { !reduced && (stage == .enter || stage == .leave) }
    var clump: Bool { age >= turn && !covered }
    var rake: CGFloat { max(0, min(Double(strokes), (age - dig) / beat)) }
    var progress: CGFloat { rake.truncatingRemainder(dividingBy: 1) }
    var coverage: CGFloat {
        if covered { return 1 }
        if reduced { return 0 }
        return (rake.rounded(.down) + ease((progress - 0.12) / 0.78)) / Double(strokes)
    }
    var patchX: CGFloat { Self.center - facing * 11 }
    private var spin: CGFloat { ease((age - turn) / 0.68) }
    var feet: P {
        let u = reduced ? 1 : min(ease(age / 0.53), 1 - ease((age - leave) / 0.54))
        let landing = 2 + spin * 10
        let x = Self.center + facing * (u * landing - (1 - u) * Self.approach)
        let y = Self.floor - 41 * u - 4 * 36 * u * (1 - u)
        return point(x, y)
    }
    mutating func hurry() { hurrying = true }
    mutating func step(_ dt: Double) { age += dt * (hurrying ? 4.0 : 1) }
    func pose(_ time: CGFloat) -> CatRenderer.WalkerPose {
        var pose = CatRenderer.WalkerPose(pose: .stand, phase: 0, facing: facing, air: 0, time: time, blink: false)
        switch stage {
        case .enter, .leave, .done:
            pose.facing = stage == .enter ? facing : -facing
            if jumping {
                pose.pose = .air
                pose.air = stage == .enter ? age / 0.53 : min(1, (age - leave) / 0.54)
            }
        case .settle, .squat:
            pose.pose = .crouch
            pose.contact = .squatting
            pose.squat = reduced ? 1 : ease((age - 0.53) / 0.49) * ease((turn - age) / 0.24)
            pose.crouchProgress = pose.squat
            pose.blink = reduced || (age > 1.38 && age < turn - 0.28)
        case .turn:
            pose.pose = .walk
            pose.phase = spin * 2 * .pi
            pose.facing = spin < 0.5 ? facing : -facing
            pose.turnScale = reduced ? pose.facing : facing * (1 - 2 * spin)
            if reduced { pose.pose = .stand }
        case .bury, .inspect:
            pose.pose = .crouch
            pose.facing = -facing
            pose.contact = .burying
            pose.phase = reduced ? 0.9 : rake * .pi
            pose.scratchStretch = reduced ? 0.62 : 0.85 * ease((age - dig) / 0.18) * (1 - ease((age - inspect) / 0.3))
            pose.crouchProgress = pose.scratchStretch
            pose.blink = age > inspect + 0.18 && age < inspect + 0.43
        }
        return pose
    }
}
