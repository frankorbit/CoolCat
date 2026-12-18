import AppKit

/// Positions are local to the fabric, so both portals and the cat move together.
struct TunnelTrip {
    var upgraded = false
    enum Stage { case sniff, enter, peek, exit, lookBack, done }
    static let center: CGFloat = 200
    static let approach: CGFloat = 150
    static let floor: CGFloat = 152
    static let port: CGFloat = 86
    let direction: CGFloat
    let reduced: Bool
    private let linger = Double.random(in: 1.68...2.36)
    private let dash = Double.random(in: 0.84...1.08)
    private(set) var age = 0.0
    private(set) var hurrying = false
    private var peekStart: Double { 1.84 }
    private var exitStart: Double { peekStart + linger + (upgraded && !reduced ? 1.1 : 0) }
    private var clear: Double { exitStart + dash }
    var stage: Stage {
        if age < 0.52 { return .sniff }
        if age < peekStart { return .enter }
        if age < exitStart { return .peek }
        if age < clear { return .exit }
        if age < clear + 0.68 { return .lookBack }
        return .done
    }
    mutating func hurry() { hurrying = true }
    mutating func step(_ dt: Double) { age += dt * (hurrying ? 5 : 1) }
    private var rise: CGFloat {
        if reduced { return 1 }
        let hide = upgraded ? ease((abs(age - (peekStart + exitStart) / 2) - 0.14) / 0.36) : 1
        return hide * min(ease((age - peekStart - 0.08) / 0.37), ease((exitStart - age - 0.08) / 0.35))
    }
    private var offset: CGFloat {
        switch stage {
        case .sniff: return -Self.approach
        case .enter: return reduced ? -Self.approach : -Self.approach * (1 - ease((age - 0.52) / 1.32))
        case .peek: return 0
        case .exit: return reduced ? Self.approach : Self.approach * ease((age - exitStart) / dash)
        case .lookBack, .done: return Self.approach
        }
    }
    var feet: P {
        let x = Self.center + direction * offset
        if stage == .peek { return point(x, 193 - 45 * rise) }
        let inside = 1 - ease((abs(offset) - 84) / 53)
        return point(x, Self.floor - inside * 14)
    }
    var inWindow: Bool { stage == .peek && rise > 0.95 }
    var pulse: CGFloat {
        guard !reduced else { return 0 }
        return sin(age * 11) * 1.5 * (1 - ease((abs(offset) - 10) / 125))
    }
    func pose(_ time: CGFloat) -> CatRenderer.WalkerPose {
        var pose = CatRenderer.WalkerPose(pose: .sit, phase: 0, facing: direction, air: 0, time: time, blink: false)
        switch stage {
        case .sniff:
            pose.pose = .crouch
            pose.crouchProgress = reduced ? 1 : ease(age / 0.45)
        case .enter, .exit:
            if !reduced {
                pose.pose = stage == .enter ? .stalk : .run
                pose.phase = (offset + Self.approach) * 2 * .pi / (stage == .enter ? 54 : 91)
            }
        case .peek:
            if upgraded && !reduced && age > (peekStart + exitStart) / 2 { pose.facing = -direction }
            pose.blink = !reduced && (0.86...1.02).contains(age - peekStart)
        case .lookBack, .done:
            pose.facing = -direction
            pose.blink = !reduced && (0.34...0.48).contains(age - clear)
        }
        return pose
    }
}
