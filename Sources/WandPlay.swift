import AppKit

/// Screen-space rod and pendulum. Moving the grip displaces the anchor, not the bob.
struct FeatherWand {
    static let length: CGFloat = 72
    private(set) var frame: R
    private(set) var grip: P
    private(set) var angle: CGFloat = 0
    private var angularSpeed: CGFloat = 0
    private var lastGrip: P
    var tip: P { point(grip.x - 80, grip.y + 94) }
    var bell: P { point(tip.x + Self.length * sin(angle), tip.y - Self.length * cos(angle)) }
    var lure: P { point(bell.x + 18 * sin(angle), bell.y - 18 * cos(angle)) }
    var floor: CGFloat { frame.minY + 23 }
    init(grip: P, frame: R) {
        self.frame = frame
        self.grip = grip
        lastGrip = grip
        move(grip, on: frame)
        lastGrip = self.grip
    }
    mutating func move(_ p: P, on screen: R) {
        frame = screen
        grip = point(
            max(screen.minX + 103, min(p.x, screen.maxX - 17)), max(screen.minY + 27, min(p.y, screen.maxY - 111)))
    }
    mutating func flick(_ direction: CGFloat) { angularSpeed = 5.8 * direction }
    mutating func step(_ dt: Double, reduced: Bool) {
        if reduced {
            angle = 0
            angularSpeed = 0
            lastGrip = grip
            return
        }
        let shift = (grip.x - lastGrip.x) * cos(angle) + (grip.y - lastGrip.y) * sin(angle)
        angle -= shift / Self.length
        lastGrip = grip
        angularSpeed -= 83 * sin(angle) * dt
        angularSpeed *= exp(-4.2 * dt)
        angle += angularSpeed * dt
        // Keep the whole tassel reachable at the display edge.
        let lower = asin(max(-0.99, min(0, (frame.minX + 20 - tip.x) / 100)))
        if angle < lower || angle > 1.04 {
            angle = max(lower, min(angle, 1.04))
            angularSpeed *= -0.26
        }
        if abs(angle) < 0.001 && abs(angularSpeed) < 0.01 {
            angle = 0
            angularSpeed = 0
        }
    }
}

struct WandPursuit {
    var upgraded = false
    enum Stage { case track, gather, leap, land, tap, done }
    private(set) var stage = Stage.track
    // Lead with the running direction when making space for a jump.
    private var moving: CGFloat = 1
    private var aim: CGFloat = 1
    var facing: CGFloat { stage == .track && speed > 85 ? moving : aim }
    private(set) var position: P
    private(set) var elapsed = 0.0
    private(set) var hits = 0
    private(set) var misses = 0
    private(set) var speed: CGFloat = 0
    private var stride: CGFloat = 0
    private var origin = P.zero
    private var landingX: CGFloat = 0
    private var apex: CGFloat = 0
    private var span = 1.0
    private var cooldown = 0.0
    private var touched = false
    var air: CGFloat { stage == .leap ? min(1, elapsed / span) : 0 }
    var height: CGFloat { 4 * apex * air * (1 - air) }
    var airborne: Bool { stage == .leap }
    init(from: P) { position = from }
    private mutating func enter(_ next: Stage) {
        stage = next
        elapsed = 0
    }
    private mutating func finishAttempt() {
        if !touched { misses += 1 }
        cooldown = .random(in: 0.48...0.92)
    }
    private func clamped(_ x: CGFloat, _ frame: R) -> CGFloat {
        min(frame.maxX - 46, max(frame.minX + 46, x))
    }
    private mutating func touch(_ wand: inout FeatherWand, at paw: P) {
        guard !touched, hypot(paw.x - wand.lure.x, paw.y - wand.lure.y) < (airborne ? 16 : 24) else { return }
        touched = true
        hits += 1
        wand.flick(facing)
    }
    mutating func step(_ dt: Double, wand: inout FeatherWand, interested: Bool, reduced: Bool) {
        guard stage != .done else { return }
        let dx = wand.lure.x - position.x
        let dy = wand.lure.y - wand.floor
        elapsed += dt
        cooldown -= dt
        switch stage {
        case .track:
            guard interested else {
                enter(.done)
                return
            }
            if abs(dx) > 10 { aim = dx < 0 ? -1 : 1 }
            if wand.lure.x < wand.frame.minX + 64 { aim = -1 }
            if wand.lure.x > wand.frame.maxX - 64 { aim = 1 }
            let jump = dy > (upgraded ? 25 : 43)
            let target = clamped(wand.lure.x - aim * (jump ? 66 : 34), wand.frame)
            let x = target - position.x
            let y = wand.floor - position.y
            if abs(x) > 1 { moving = x > 0 ? 1 : -1 }
            let distance = hypot(x, y)
            speed = min(max(470, distance * 1.9), 1080, speed + 2200 * dt, sqrt(distance * 3900))
            let travel = reduced ? distance : min(distance, speed * dt)
            if distance > 0.01 {
                position.x += x * travel / distance
                position.y += y * travel / distance
                stride += travel * 2 * .pi / 94
            }
            if distance - travel < 10 && cooldown <= 0 && !reduced {
                speed = 0
                touched = false
                enter(jump ? .gather : .tap)
            }
        case .gather:
            if !interested || abs(dx) > 161 || dx * facing < -10 || dy < 25 {
                enter(.track)
            } else if elapsed >= 0.18 {
                // Choose the trajectory once. A quick flick can make the cat miss.
                origin = position
                apex = max(24, min(274, dy - 18))
                span = max(0.36, sqrt(8 * apex / 1920))
                let reach = min(133, max(-133, 2 * (dx - facing * 35)))
                landingX = clamped(position.x + reach, wand.frame)
                enter(.leap)
            }
        case .leap:
            position = point(origin.x + (landingX - origin.x) * air, origin.y + height)
            if (0.30...0.72).contains(air) {
                touch(&wand, at: point(position.x + facing * 35, position.y + 17))
            }
            if air >= 1 {
                finishAttempt()
                enter(.land)
            }
        case .land:
            if elapsed >= 0.19 { enter(.track) }
        case .tap:
            if (0.14...0.26).contains(elapsed) {
                touch(&wand, at: point(position.x + facing * 29, position.y + 9))
            }
            if elapsed >= 0.42 {
                finishAttempt()
                enter(.track)
            }
        case .done: break
        }
    }
    func pose(_ time: CGFloat, reduced: Bool) -> CatRenderer.WalkerPose {
        let kind: RoamPose
        switch stage {
        case .track: kind = speed > 190 ? .run : (speed > 30 ? .walk : .crouch)
        case .gather: kind = .crouch
        case .leap: kind = .air
        case .land: kind = .land
        case .tap: kind = .knockTap
        case .done: kind = .sit
        }
        return CatRenderer.WalkerPose(
            pose: reduced ? .sit : kind, phase: stride, facing: facing, air: air, time: time, blink: false,
            hunting: true, tap: min(1, elapsed / 0.42), pounceReach: sin(.pi * air), crouchProgress: stage == .gather ? ease(elapsed / 0.18) : nil,
            landProgress: stage == .land ? ease(elapsed / 0.19) : nil)
    }
}
