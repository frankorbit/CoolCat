import CoreGraphics
import Foundation

/// Mouse events and physics both use screen coordinates, with positive Y pointing up.
struct YarnBall {
    static let radius: CGFloat = 21
    private(set) var bounds: CGRect
    private(set) var center: CGPoint
    private(set) var velocity = CGPoint.zero
    private(set) var angle: CGFloat = 0
    private var recent: [(Double, CGPoint)] = []
    private var offset = CGPoint.zero
    private var origin = CGPoint.zero
    private(set) var dragged = false
    var held: Bool { !recent.isEmpty }
    var height: CGFloat { center.y - bounds.minY }
    var moving: Bool { !parked && !held && (velocity != .zero || height > 0) }

    init(frame: CGRect, x: CGFloat) {
        bounds = frame.insetBy(dx: Self.radius + 2, dy: Self.radius + 2)
        center = CGPoint(x: min(bounds.maxX, max(bounds.minX, x)), y: bounds.minY)
    }
    private var parked = false
    mutating func park(_ p: CGPoint) {
        center = constrain(p)
        velocity = .zero
        recent.removeAll()
        parked = true
    }
    mutating func unpark() { parked = false }
    private func constrain(_ p: CGPoint) -> CGPoint {
        CGPoint(x: min(bounds.maxX, max(bounds.minX, p.x)), y: min(bounds.maxY, max(bounds.minY, p.y)))
    }
    mutating func changeDisplay(_ frame: CGRect) {
        bounds = frame.insetBy(dx: Self.radius + 2, dy: Self.radius + 2)
        center = constrain(center)
    }
    mutating func grab(_ p: CGPoint, at time: Double) {
        parked = false
        origin = p
        offset = CGPoint(x: center.x - p.x, y: center.y - p.y)
        recent = [(time, p)]
        dragged = false
        velocity = .zero
    }
    mutating func drag(_ p: CGPoint, at time: Double) {
        guard held else { return }
        if hypot(p.x - origin.x, p.y - origin.y) > 3 { dragged = true }
        center = constrain(CGPoint(x: p.x + offset.x, y: p.y + offset.y))
        // A pause before mouse-up should release the ball with no stale momentum.
        recent.removeAll { time - $0.0 > 0.105 }
        recent.append((time, p))
    }
    mutating func release(_ p: CGPoint, at time: Double) {
        guard held else { return }
        drag(p, at: time)
        defer { recent.removeAll() }
        guard dragged, let first = recent.first else { return }
        let dt = max(1.0 / 120, time - first.0)
        let vx = (p.x - first.1.x) / dt
        let vy = (p.y - first.1.y) / dt
        let speed = hypot(vx, vy)
        let scale = min(0.96, 1550 / max(1, speed))
        if speed > 50 { velocity = CGPoint(x: vx * scale, y: vy * scale) }
    }
    mutating func bat(direction: CGFloat, power: CGFloat, lift: CGFloat) {
        guard !held else { return }
        velocity = CGPoint(x: direction * power, y: lift)
    }
    mutating func step(_ dt: Double, reduced: Bool) {
        guard moving else { return }
        if reduced {
            center.y = bounds.minY
            velocity = .zero
            return
        }
        let grounded = height <= 0 && velocity.y == 0
        if grounded {
            let drag = (230 + abs(velocity.x) * 0.68) * dt
            velocity.x -= min(abs(velocity.x), drag) * (velocity.x < 0 ? -1 : 1)
        } else {
            velocity.y -= 1960 * dt
            velocity.x *= exp(-0.18 * dt)
        }
        let oldX = center.x
        center.x += velocity.x * dt
        center.y += velocity.y * dt
        if center.x < bounds.minX || center.x > bounds.maxX { velocity.x *= -0.61 }
        if center.y > bounds.maxY { velocity.y *= -0.42 }
        if center.y < bounds.minY {
            velocity.y = abs(velocity.y) > 95 ? -velocity.y * 0.48 : 0
            velocity.x *= 0.86
        }
        center = constrain(center)
        angle = (angle + (center.x - oldX) / Self.radius).truncatingRemainder(dividingBy: 2 * .pi)
    }
}

/// Contact is checked at paw extension, so re-grabbing the toy can't launch a phantom swipe.
struct YarnChase {
    enum Phase { case tracking, swat, watching, done }
    private(set) var phase = Phase.tracking
    private(set) var position: CGPoint
    private(set) var facing: CGFloat = 1
    private(set) var stride: CGFloat = 0
    private(set) var speed: CGFloat = 0
    private(set) var hits = 0
    private(set) var elapsed = 0.0
    private var duration = 0.0
    private let rounds: Int
    let hug: Bool
    init(from point: CGPoint, rounds: Int = .random(in: 2...4), hug: Bool = false) {
        self.hug = hug
        position = point
        self.rounds = rounds
    }
    mutating func step(_ dt: Double, ball: inout YarnBall, reduced: Bool) {
        guard phase != .done else { return }
        if ball.held {
            if phase != .tracking {
                phase = .tracking
                elapsed = 0
            }
            duration = 0
        }
        duration += dt
        if duration > 18 {
            phase = .done
            return
        }
        let dx = ball.center.x - position.x
        let floor = ball.bounds.minY - YarnBall.radius + 2
        let previous = elapsed
        elapsed += dt
        switch phase {
        case .tracking:
            let edge = ball.bounds
            if abs(dx) > 6 { facing = dx < 0 ? -1 : 1 }
            if ball.center.x < edge.minX + 66 { facing = -1 }
            if ball.center.x > edge.maxX - 66 { facing = 1 }
            let target = ball.center.x - facing * 43
            let x = target - position.x
            let y = floor - position.y
            let distance = hypot(x, y)
            let limit = min(880, max(445, distance * 1.35))
            speed = min(limit, speed + 1750 * dt, sqrt(2 * 1550 * distance))
            let step = reduced ? distance : min(distance, speed * dt)
            if distance > 0 {
                position.x += x * step / distance
                position.y += y * step / distance
                stride += step * 2 * .pi / 100
            }
            if distance - step < 3 && ball.height < 3 && abs(ball.velocity.x) < 44 && !ball.held {
                speed = 0
                phase = .swat
                elapsed = 0
            }
        case .swat:
            if previous < 0.19 && elapsed >= 0.19 {
                let reach = dx * facing
                if !ball.held && (26...56).contains(reach) && ball.height < 9 {
                    hits += 1
                    if !reduced {
                        let last = hits >= rounds
                        if last && hug { ball.bat(direction:-facing,power:28,lift:32) }
                        else { ball.bat(
                            direction: facing, power: last ? 125 : .random(in: 390...530),
                            lift: last ? 80 : .random(in: 165...305)) }
                    }
                }
            }
            if elapsed > 0.43 {
                phase = hits >= rounds || reduced ? .watching : .tracking
                elapsed = 0
            }
        case .watching:
            if hug && !reduced && !ball.held {
                let target = ball.center.x - facing * 19
                position.x += (target-position.x)*min(1,dt*9)
            }
            if elapsed > (hug ? 1.65 : 0.95) { phase = .done }
        case .done: break
        }
    }
    func pose(at time: CGFloat, reduced: Bool) -> CatRenderer.WalkerPose {
        if hug && phase == .watching && !reduced {
            let u = ease(elapsed/0.38)*ease((1.65-elapsed)/0.35)
            return CatRenderer.WalkerPose(pose:.curl,phase:0,facing:facing,air:0,time:time,blink:u>0.8,curl:u*0.78)
        }
        let kind: RoamPose
        switch phase {
        case .tracking: kind = speed > 200 ? .run : (speed > 20 ? .walk : .crouch)
        case .swat: kind = .knockTap
        case .watching, .done: kind = .sit
        }
        return CatRenderer.WalkerPose(
            pose: reduced ? .sit : kind, phase: stride, facing: facing, air: 0, time: time,
            blink: false, hunting: true, tap: min(1, elapsed / 0.43))
    }
}
