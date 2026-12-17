import AppKit

enum HomeSky {
    static func glow(
        _ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ hex: Int, _ opacity: CGFloat
    ) {
        let colors = [HomeArt.color(hex, opacity).cgColor, HomeArt.color(hex, 0).cgColor]
        guard let ramp = CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil) else {
            return
        }
        let p = CGPoint(x: x, y: y)
        c.drawRadialGradient(
            ramp, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
    }

    static func star(
        _ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: NSColor, points: Int = 4
    ) {
        c.beginPath()
        for i in 0..<(points * 2) {
            let a = CGFloat(i) * .pi / CGFloat(points)
            let size = i % 2 == 0 ? r : r * (points == 4 ? 0.26 : 0.53)
            let p = CGPoint(x: x + sin(a) * size, y: y - cos(a) * size)
            if i == 0 { c.move(to: p) } else { c.addLine(to: p) }
        }
        c.closePath()
        c.setFillColor(color.cgColor)
        c.fillPath()
    }

    static func harbor(_ c: CGContext, time t: CGFloat) {
        HomeArt.town?.draw(
            in: CGRect(x: -12, y: -164, width: 684, height: 392), from: .zero,
            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        for i in 0..<64 {
            let x = CGFloat((i * 223 + 17) % 653)
            let y = CGFloat((i * 157 + 49) % 196)
            let s = (1 + sin(CGFloat(i) * 33.3 + t * 1.7)) / 2
            star(c, x, y, (i % 5 == 0 ? 4 : 1.8) * (0.4 + s), HomeArt.color(0xfff6d7, 0.32 + 0.67 * s))
        }
        let flight = t.truncatingRemainder(dividingBy: 8.5)
        if flight < 1.1 {
            let p = CGPoint(x: 574 - flight * 288, y: 6 + flight * 138)
            let opacity = sin(flight / 1.1 * .pi)
            c.setLineCap(.round)
            for i in 0..<16 {
                let u = CGFloat(i)
                c.move(to: CGPoint(x: p.x + 5 * u, y: p.y - 2.4 * u))
                c.addLine(to: CGPoint(x: p.x + 5 * u + 5, y: p.y - 2.4 * u - 2.4))
                c.setStrokeColor(HomeArt.color(0xffedaf, (1 - u / 16) * opacity).cgColor)
                c.setLineWidth((1 - u / 16) * 2)
                c.strokePath()
            }
            star(c, p.x, p.y, 5 * opacity, HomeArt.cream)
        }
    }
}

/// All positions are in panel points. Spring and chase simulations advance on
/// the panel timer, never as a side effect of an AppKit repaint.
struct RoomPlay {
    private(set) var star = CGPoint(x: 404, y: 191)
    private var velocity = CGVector.zero
    private var lastSample: TimeInterval = 0
    private(set) var dragging = false
    private(set) var catX: CGFloat = 318
    private(set) var facing: CGFloat = 1
    private(set) var stride: CGFloat = 0
    private var speed: CGFloat = 0
    private var chaseUntil: TimeInterval = 0
    private var takeoff: TimeInterval?
    private var launchX: CGFloat = 0
    private var travel: CGFloat = 0
    private var jumpHeight: CGFloat = 0
    private var lastTick: TimeInterval?
    private(set) var age: CGFloat = 0
    enum Visit: CaseIterable { case mouse, butterfly, aquarium }
    private(set) var visit: Visit?
    private var lastVisit: Visit?
    private var nextEvent: CGFloat = .random(in: 3.5...6.0)
    var visitAge: CGFloat { visit == nil ? 0 : age - nextEvent }
    var butterfly: CGPoint {
        let f = min(1, visitAge / 6)
        return CGPoint(x: 201 + 260 * f + sin(visitAge * 3) * 19, y: 155 + sin(f * .pi) * 54 + cos(visitAge * 4) * 11)
    }
    mutating func invite(_ event: Visit) {
        visit = event
        lastVisit = event
        nextEvent = age
    }
    mutating func chaseButterfly(now: TimeInterval) {
        guard visit == .butterfly else { return }
        let p = butterfly
        quiet()
        burst = (p, now)
        let dx = p.x - catX
        facing = dx < 0 ? -1 : 1
        launchX = catX
        travel = max(-70, min(70, p.x - facing * 25 - catX))
        jumpHeight = min(96, 269 - p.y)
        takeoff = now
    }
    mutating func quiet() {
        visit = nil
        nextEvent = age + .random(in: 4...9)
    }
    private(set) var burst: (point: CGPoint, time: TimeInterval)?
    private(set) var jump: CGFloat = 0
    private(set) var pose = RoamPose.sit
    private(set) var progress: CGFloat = 0
    var chasing: Bool { dragging || chaseUntil > (lastTick ?? 0) }

    mutating func tug(_ point: CGPoint, now: TimeInterval) {
        if visit != nil { quiet() }
        let next = CGPoint(x: min(575, max(85, point.x)), y: min(283, max(66, point.y)))
        let dt = max(0.016, now - lastSample)
        func clamp(_ x: CGFloat) -> CGFloat { min(740, max(-740, x)) }
        velocity =
            dragging
            ? CGVector(dx: clamp((next.x - star.x) / dt), dy: clamp((next.y - star.y) / dt)) : .zero
        star = next
        lastSample = now
        dragging = true
        chaseUntil = now + 2
    }
    mutating func release(now: TimeInterval, reduced: Bool) {
        guard dragging else { return }
        if reduced {
            self = RoomPlay()
            return
        }
        dragging = false
        if now - lastSample > 0.1 { velocity = .zero }
        if abs(star.x - 404) < 16 && abs(velocity.dx) < 60 { velocity.dx = -580 }
        chaseUntil = now + 1.8
        burst = (star, now)
    }
    mutating func advance(now: TimeInterval, reduced: Bool, cushion: Bool, pet: Bool) {
        if reduced {
            if !dragging { self = RoomPlay() }
            return
        }
        let dt = min(0.08, max(0, now - (lastTick ?? now)))
        lastTick = now
        age += dt
        if pet || chasing {
            if visit != nil { quiet() }
        } else if visitAge > 6 {
            quiet()
        } else if visit == nil && age >= nextEvent {
            let choices = Visit.allCases.filter { $0 != lastVisit }
            if let event = choices.randomElement() { invite(event) }
        }
        if !dragging {
            let restX = 404 + sin(age * 1.47) * 9
            let restY = 191 + sin(age * 1.92) * 4
            let steps = max(1, Int(ceil(dt * 120)))
            let h = dt / CGFloat(steps)
            for _ in 0..<steps {
                velocity.dx += ((restX - star.x) * 21 - velocity.dx * 3.7) * h
                velocity.dy += ((restY - star.y) * 53 - velocity.dy * 5.7) * h
                star.x += velocity.dx * h
                star.y += velocity.dy * h
                if star.x < 66 || star.x > 596 {
                    velocity.dx *= -0.48
                    star.x = min(596, max(66, star.x))
                }
                if star.y < 59 || star.y > 288 {
                    velocity.dy *= -0.42
                    star.y = min(288, max(59, star.y))
                }
            }
        }
        let idle: CGFloat
        switch visit {
        case .mouse: idle = 173
        case .butterfly: idle = butterfly.x - 25
        case .aquarium: idle = 492
        case nil: idle = 318
        }
        // Once the first swing passes, aim for the resting point, not the
        // moving tip. Keep the launch direction fixed through the jump.
        let aiming = chasing && !dragging && now - lastSample > 0.38
        let aim: CGFloat = aiming ? 404 : star.x
        let goal = chasing ? min(497, max(160, aim - facing * 40)) : idle
        let error = goal - catX
        if takeoff == nil && !pet {
            let turn = chasing ? aim - catX : error
            if abs(turn) > (chasing ? 19 : 5) { facing = turn > 0 ? 1 : -1 }
            let limit: CGFloat = chasing ? 285 : 81
            let target = max(-limit, min(limit, error * 7))
            speed += max(-920 * dt, min(920 * dt, target - speed))
            if chasing && abs(error) < 33 && abs(aim - catX) < 98 && (167...238).contains(star.y)
                && (dragging ? now - lastSample > 0.13 : now > (burst?.time ?? -10) + 0.76)
            {
                launchX = catX
                travel = min(500, max(160, aim - facing * 24)) - catX
                jumpHeight = max(31, min(92, 269 - star.y))
                takeoff = now
                speed = 0
            }
        } else {
            speed = 0
        }
        catX = max(160, min(500, catX + speed * dt))
        stride += abs(speed) * dt * 0.089
        pose = abs(speed) > 115 ? .run : (abs(speed) > 6 ? .walk : .sit)
        if pose == .sit && !chasing && !pet {
            if cushion && abs(catX - 318) < 4 { pose = .curl }
            if visit == .aquarium { facing = 1 }
            if visit == .mouse {
                facing = -1
                pose = visitAge < 4.0 ? .stalk : .knockTap
                progress = min(1, max(0, visitAge - 4))
            }
        }
        if pet { pose = .sit }
        jump = 0
        guard let launch = takeoff else { return }
        let time = now - launch
        if time < 0.16 {
            pose = .crouch
            progress = time / 0.16
        } else if time < 0.72 {
            pose = .air
            progress = (time - 0.16) / 0.56
            jump = 4 * jumpHeight * progress * (1 - progress)
            catX = launchX + travel * progress
            if chasing && progress > 0.32 && progress < 0.66 && abs(star.x - catX - facing * 40) < 44
                && abs(star.y - (269 - jump)) < 30
                && (burst?.time ?? -10) < launch
            {
                burst = (star, now)
                if !dragging { velocity = CGVector(dx: facing * 500, dy: -332) }
            }
        } else if time < 0.92 {
            catX = launchX + travel
            pose = .land
            progress = (time - 0.72) / 0.2
        } else {
            takeoff = nil
            chaseUntil = dragging ? now + 1 : 0
        }
    }
}
