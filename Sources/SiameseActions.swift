import CoreGraphics
import Foundation

/// The two preview speeds, movie export and individual replays use one clock.
enum SiameseAction: Int, CaseIterable {
    case stalk = 18
    case wiggle, climb, sign, sleep, pawSnow, snow, tap, kick
    case flip, wave, hops, arch, butterfly

    var title: String {
        switch self {
        case .stalk: return "悄悄潜行"
        case .wiggle: return "扭屁股蓄力"
        case .climb: return "攀爬窗框"
        case .sign: return "举起爱心牌"
        case .sleep: return "蜷缩睡觉"
        case .pawSnow: return "抬爪甩雪"
        case .snow: return "全身抖雪"
        case .tap: return "伸爪拨线轴"
        case .kick: return "踢飞文件"
        case .flip: return "后空翻"
        case .wave: return "挥手打招呼"
        case .hops: return "连续跳跃"
        case .arch: return "弓背"
        case .butterfly: return "扑蝴蝶"
        }
    }
    var duration: CGFloat {
        switch self {
        case .stalk, .climb, .butterfly: return 4
        case .sleep: return 5
        case .flip, .hops: return 2.5
        default: return 3
        }
    }
    static let duration = allCases.reduce(CGFloat.zero) { $0 + $1.duration }

    static func replay(at elapsed: CGFloat, only action: Self? = nil) -> SiameseActionFrame {
        if let action { return action.frame(at: min(elapsed, action.duration)) }
        var t = elapsed
        for item in allCases {
            if t < item.duration { return item.frame(at: t) }
            t -= item.duration
        }
        return butterfly.frame(at: butterfly.duration)
    }

    func frame(at t: CGFloat) -> SiameseActionFrame {
        var f = SiameseActionFrame(action: self, time: t)
        switch self {
        case .stalk: f.creep()
        case .wiggle: f.wiggle()
        case .climb: f.climb()
        case .sign, .wave: f.sitting()
        case .sleep: f.sleep()
        case .pawSnow, .snow: f.shake()
        case .tap: f.tap()
        case .kick: f.kick()
        case .flip, .hops, .butterfly: f.leap()
        case .arch: f.arch()
        }
        return f
    }
}

extension CGPoint {
    fileprivate func mix(_ target: CGPoint, _ t: CGFloat) -> CGPoint {
        CGPoint(x: x + (target.x - x) * t, y: y + (target.y - y) * t)
    }
    func shifted(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { CGPoint(x: x + dx, y: y + dy) }
}

/// A chain is expressed in world points so an anchored toe does not
/// inherit motion from the spine. The root is resolved after posing.
struct SiameseChain {
    var joint, wrist, toe: CGPoint
    init(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ a: CGFloat, _ b: CGFloat) {
        joint = CGPoint(x: x, y: y)
        wrist = CGPoint(x: u, y: v)
        toe = CGPoint(x: a, y: b)
    }
    mutating func toward(_ target: Self, _ t: CGFloat) {
        joint = joint.mix(target.joint, t)
        wrist = wrist.mix(target.wrist, t)
        toe = toe.mix(target.toe, t)
    }
    func leg(_ root: CGPoint) -> SiameseRun.Leg {
        .init(root: root, joint: joint, wrist: wrist, toe: toe, planted: toe.y >= 451)
    }
}

struct SiameseActionFrame {
    let action: SiameseAction
    let time: CGFloat
    var head = CGPoint(x: -140, y: 202)
    var shoulder = CGPoint(x: -79, y: 264)
    var waist = CGPoint(x: 0, y: 271)
    var hip = CGPoint(x: 96, y: 255)
    var tail1 = CGPoint(x: 230, y: 309)
    var tail2 = CGPoint(x: 224, y: -5)
    var tip = CGPoint(x: 310, y: 117)
    var front = SiameseChain(-55, 346, -54, 443, -80, 455)
    var farFront = SiameseChain(-119, 350, -122, 439, -148, 451)
    var rear = SiameseChain(72, 317, 139, 378, 112, 455)
    var farRear = SiameseChain(29, 328, 62, 386, 5, 451)
    var pitch: CGFloat = 0
    var blink: CGFloat = 0
    var glance: CGFloat = 0.5
    var height: CGFloat = 0
    var rotation: CGFloat = 0
    var offset: CGFloat = 0
    var size: CGFloat = 1
    var curl: CGFloat = 0
    var beans: CGFloat = 0
    var prop = CGPoint.zero
    var propAngle: CGFloat = 0
    var power: CGFloat = 0
    var supportWeight: CGFloat = 0
    var supportClock: CGFloat = 0
    var points: [CGPoint] {
        [head, shoulder, waist, hip, tip] + [front, farFront, rear, farRear].flatMap { [$0.joint, $0.wrist, $0.toe] }
    }
    var pose: SiameseRun.Pose {
        .init(
            distance: 0, phase: 0, running: glance, blink: blink,
            head: head, shoulder: shoulder, waist: waist, hip: hip, tailBend: tail1, tailTip: tip,
            front: front.leg(shoulder.shifted(8, 7)), farFront: farFront.leg(shoulder.shifted(-29, 8)),
            rear: rear.leg(hip.shifted(6, 10)), farRear: farRear.leg(hip.shifted(-12, 18)))
    }
    func ease(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
        let u = min(1, max(0, (time - start) / (end - start)))
        return u * u * (3 - 2 * u)
    }
    func hold(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
        ease(a, b) * (1 - ease(c, d))
    }
    mutating func spine(
        _ amount: CGFloat, _ face: CGPoint, _ chest: CGPoint, _ middle: CGPoint, _ rump: CGPoint, _ angle: CGFloat
    ) {
        head = head.mix(face, amount)
        shoulder = shoulder.mix(chest, amount)
        waist = waist.mix(middle, amount)
        hip = hip.mix(rump, amount)
        pitch += (angle - pitch) * amount
    }
    mutating func tail(_ amount: CGFloat, _ bend: CGPoint, _ hook: CGPoint, _ end: CGPoint) {
        tail1 = tail1.mix(bend, amount)
        tail2 = tail2.mix(hook, amount)
        tip = tip.mix(end, amount)
    }

    // Transform the walk contacts from the 6.6-unit study into the
    // 3.3-unit action rig. Toe anchors sit 15 units above the sole.
    static var walkSupport: Self {
        var f = Self(action: .flip, time: 0)
        func chain(_ joint: CGPoint, _ contact: CGPoint) -> SiameseChain {
            let x = (contact.x - 752) / 2, y = 455 + (contact.y - 905) / 2
            return SiameseChain(joint.x, joint.y, x + 19, y - 13, x, y)
        }
        f.head = CGPoint(x: -177.5, y: 204.5)
        f.shoulder = CGPoint(x: -104, y: 260)
        f.hip = CGPoint(x: 89, y: 260)
        f.front = chain(CGPoint(x: -90, y: 342), SiameseWalk.Contact.front)
        f.farFront = chain(CGPoint(x: -122, y: 340), SiameseWalk.Contact.farFront)
        f.rear = chain(CGPoint(x: 71, y: 323), SiameseWalk.Contact.rear)
        f.farRear = chain(CGPoint(x: 97, y: 320), SiameseWalk.Contact.farRear)
        f.tail1 = CGPoint(x: 207, y: 280)
        f.tail2 = CGPoint(x: 171, y: -66)
        f.tip = CGPoint(x: 295, y: 94)
        return f
    }

    mutating func gather(at distanceToCut: CGFloat) {
        let u = max(0, min(1, (0.29 - distanceToCut) / 0.24))
        guard u > 0 else { return }
        let t = u * u * (3 - 2 * u)
        let f = Self.walkSupport
        spine(t, f.head, f.shoulder, f.waist, f.hip, 0)
        tail(t, f.tail1, f.tail2, f.tip)
        front.toward(f.front,t)
        farFront.toward(f.farFront,t)
        rear.toward(f.rear,t)
        farRear.toward(f.farRear,t)
        offset *= 1 - t
        height *= 1 - t
    }

    mutating func creep() {
        let down = ease(0.45, 1.43)
        let step = ease(0.78, 3.68)
        let bob = sin(step * 4 * .pi)
        let dx = 156 * step
        offset = 91 - dx
        prop = CGPoint(x: -327 - 37 * ease(3.2, 3.62), y: 433 + 9 * sin(6 * time) * ease(3.2, 3.62))
        glance = 1
        spine(
            down, .init(x: -167, y: 383 + 4 * bob), .init(x: -89, y: 362 + 8 * bob),
            .init(x: 7, y: 348), .init(x: 103, y: 330 - 7 * bob), -0.125)
        head.y += 51 * hold(0.07, 0.4, 0.53, 1.42)
        tail(down, .init(x: 169, y: 417), .init(x: 338, y: 479), .init(x: 310, y: 380 + 14 * sin(time * 6)))
        // Move only the free pad. The other three stay fixed in world space.
        func foot(_ chain: SiameseChain, _ start: CGFloat, _ end: CGFloat, _ reach: CGFloat, _ lift: CGFloat) -> CGPoint {
            let u = ease(start, end)
            return chain.toe.shifted(dx - reach * u, -lift * sin(u * .pi))
        }
        let a = foot(farFront, 0.15, 1.23, 174, 58)
        let b = foot(rear, 1.13, 1.95, 143, 29)
        let c = foot(front, 1.85, 2.86, 236, 35)
        let d = foot(farRear, 2.72, 3.51, 165, 24)
        farFront.toward(.init(-133, 393, a.x + 28, a.y - 12, a.x, a.y), down)
        farFront.toe = a
        farFront.wrist = a.shifted(25 - 25 * sin(ease(0.15, 1.23) * .pi), -12 - 24 * sin(ease(0.15, 1.23) * .pi))
        front.toward(.init(-44 - 77 * ease(2, 2.8), 402 - 17 * bob, c.x + 28, c.y - 10, c.x, c.y), down)
        front.toe = c
        front.wrist = c.shifted(26, -12 - 11 * sin(.pi * ease(1.85, 2.86)))
        rear.toward(.init(75, 364, 155, 411, b.x, b.y), down)
        farRear.toward(.init(38, 355, 88, 407, d.x, d.y), down)
        rear.toe = b
        farRear.toe = d
        // The hock travels with its own planted toe as the trunk passes over it.
        rear.wrist.x += (b.x - 112) * 0.62
        farRear.wrist.x += (d.x - 5) * 0.74
        farRear.joint.x += (d.x - 5) * 0.30
        rear.joint.x += (b.x - 112) * 0.25
    }

    mutating func wiggle() {
        let u = ease(0.12, 0.81)
        let shake = hold(0.66, 1.08, 2.32, 2.81)
        let swing = sin(17 * time) * shake
        let bounce = 9 * shake * cos(34 * time)
        spine(
            u, .init(x: -149, y: 403 + bounce * 0.28), .init(x: -61, y: 393),
            .init(x: 19 + 4 * swing, y: 349 + bounce * 0.47),
            .init(x: 108 + 10 * swing, y: 282 + bounce), -0.07)
        front.toward(.init(-9, 430, -55, 446, -80, 455), u)
        farFront.toward(.init(-79, 415, -121, 442, -148, 451), u)
        rear.toward(.init(79 + 9 * swing, 341, 154 + 10 * swing, 382, 112, 455), u)
        farRear.toward(.init(44 + 12 * swing, 337, 66, 389, 5, 451), u)
        tail(
            u, .init(x: 225 + 27 * swing, y: 253), .init(x: 189 + 38 * swing, y: 5),
            .init(x: 303 + 47 * sin(17 * time - 1) * shake, y: 105 + bounce))
        glance = 1
    }

    /// Intersect the two bone circles on a fixed side of the reach line.
    /// Elbows flex down and away from the rail, stifles fold up toward it.
    private func reach(
        from root: CGPoint, via wrist: CGPoint, to pad: CGPoint,
        upper: CGFloat, lower: CGFloat, fore: Bool
    ) -> SiameseChain {
        let dx = wrist.x - root.x
        let dy = wrist.y - root.y
        let d = max(0.001, hypot(dx, dy))
        let projection = (d * d + upper * upper - lower * lower) / (2 * d)
        let bend = sqrt(max(0, upper * upper - projection * projection)) * (fore ? 1 : -1)
        let joint = root.shifted((projection * dx + bend * dy) / d, (projection * dy - bend * dx) / d)
        return .init(joint.x, joint.y, wrist.x, wrist.y, pad.x, pad.y)
    }

    mutating func climb() {
        // The lower paw reaches past the planted paw. Weight travels up
        // after the grip, then the opposite hind paw tucks underneath.
        size = 0.83
        let stride: CGFloat = 79
        let beat: CGFloat = 0.86
        let phase = (time - 0.21) / beat
        let rhythm = hold(0.04, 0.48, 3.54, 3.98)
        let roll = sin(.pi * phase) * rhythm
        let pull = sin(.pi * (phase - 0.46)) * rhythm
        let push = sin(.pi * (phase - 0.76)) * rhythm
        var rise: CGFloat = 0
        for i in 0..<4 {
            let t = 0.21 + CGFloat(i) * beat
            rise += stride * 0.5 * ease(t + 0.19, t + 0.99)
        }
        height = rise * size
        let chest = CGPoint(x: 14 + 8 * pull, y: 242 - 7 * roll)
        let pelvis = CGPoint(x: 56 - 12 * push, y: 400 + 7 * pull)
        shoulder = chest
        hip = pelvis
        waist = chest.mix(pelvis, 0.51).shifted(5 + 5 * roll, -3)
        head = chest.shifted(-6 - 4 * roll, -83 + 4 * pull)
        pitch = 0.42 + 0.062 * roll + 0.09 * hold(3.25, 3.64, 3.72, 4)
        blink = hold(1.78, 1.85, 1.89, 1.99)
        glance = 0.75 + 0.21 * roll
        func grip(_ delay: CGFloat, _ base: CGFloat, fore: Bool, far: Bool = false) -> (CGPoint, CGPoint) {
            let start = 0.21 + delay
            let step = ease(start, start + 0.61) + ease(start + 2 * beat, start + 2 * beat + 0.61)
            let free = abs(sin(.pi * step))
            let pad = CGPoint(x: (far ? -136 : -116) + (far ? 58 : 34) * free, y: base - stride * step + rise)
            let angle: CGFloat = fore ? 0.56 + 0.5 * free : 0.45 + 0.34 * free
            let length: CGFloat = fore ? 30 : 55
            return (pad, pad.shifted(length * cos(angle), length * sin(angle)))
        }
        let (a, aw) = grip(0, 224, fore: true)
        let (b, bw) = grip(beat, 184.5, fore: true, far: true)
        let (c, cw) = grip(beat + 0.16, 381, fore: false)
        let (d, dw) = grip(0.16, 420.5, fore: false, far: true)
        front = reach(from: chest.shifted(8, 7), via: aw, to: a, upper: 69, lower: 90, fore: true)
        farFront = reach(from: chest.shifted(-29, 8), via: bw, to: b, upper: 67, lower: 84, fore: true)
        rear = reach(from: pelvis.shifted(6, 10), via: cw, to: c, upper: 79, lower: 83, fore: false)
        farRear = reach(from: pelvis.shifted(-12, 18), via: dw, to: d, upper: 80, lower: 86, fore: false)
        let lag = sin(.pi * (phase - 0.92))
        tail(
            1, pelvis.shifted(67, 111), .init(x: 231 + 15 * lag, y: 565 - 5 * push),
            .init(x: 249 + 18 * lag, y: 482 + 20 * cos(.pi * phase)))
    }

    /// Rotate about the shoulder, elbow and carpus independently. The paw
    /// trails the forearm on reversal and rolls open just before the greeting.
    private mutating func wavePaw() {
        let brace = hold(0.04, 0.46, 2.54, 2.99)
        let raise = hold(0.27, 0.94, 2.28, 2.84)
        let lift = hold(0.16, 0.79, 2.41, 2.97)
        let beat = hold(0.77, 1.02, 2.11, 2.42)
        let phase = (time - 0.92) * 10.0
        let sweep = beat * sin(phase)
        let follow = beat * sin(phase - 0.51)
        let tipBeat = beat * sin(phase - 0.96)
        let tuck = sin(.pi * lift)
        shoulder = shoulder.shifted(11 * raise - 4 * sweep, -4 * raise + 2 * follow)
        waist = waist.shifted(6 * brace, -3 * raise)
        head = head.shifted(13 * brace - 3 * follow, -5 * raise + 2 * tipBeat)
        pitch = 0.08 - 0.14 * raise + 0.05 * follow
        front.joint.x += 6 * brace
        let root = shoulder.shifted(-29, 8)
        let upper = 0.244 + 1.16 * raise + 0.069 * sweep
        let lower = 0.132 + 2.22 * lift + 0.22 * follow + 0.28 * tuck
        let palm = 1.38 + 1.26 * hold(0.38, 0.87, 2.33, 2.78) + 0.31 * tipBeat - 0.28 * tuck
        let elbow = root.shifted(-79 * sin(upper), 79 * cos(upper))
        let wrist = elbow.shifted(-104 * sin(lower), 104 * cos(lower))
        let pad = wrist.shifted(-35 * sin(palm), 35 * cos(palm))
        farFront = .init(elbow.x, elbow.y, wrist.x, wrist.y, pad.x, pad.y)
        beans = hold(0.51, 0.96, 2.28, 2.69)
        blink = hold(1.38, 1.49, 1.56, 1.70)
        tail2.x += 12 * tipBeat
        tip.y += 9 * follow
    }

    mutating func sitting() {
        let up = hold(0.23, 0.94, 2.35, 2.94)
        let wave = sin(12 * time) * hold(0.83, 1.05, 2.15, 2.49)
        spine(
            1, .init(x: -67, y: 180 + 5 * sin(3 * time)), .init(x: -35, y: 257), .init(x: 21, y: 321), .init(x: 84, y: 389),
            0.09 + 0.052 * wave)
        front = .init(-17, 344, -29, 442, -58, 455)
        farFront = .init(-83, 341, -96, 439, -122, 451)
        rear = .init(50, 409, 116, 446, 38, 455)
        farRear = .init(5, 409, 63, 436, -6, 451)
        tail(1, .init(x: 214, y: 496), .init(x: 357, y: 289), .init(x: 250, y: 306 + 10 * sin(4 * time)))
        if action == .wave {
            wavePaw()
        } else {
            prop = .init(x: -44, y: 406 - 116 * up + 3 * sin(time * 5))
            front = .init(21, prop.y + 41, prop.x + 95, prop.y + 24, prop.x + 87, prop.y)
            farFront = .init(-139, prop.y + 36, prop.x - 100, prop.y + 18, prop.x - 87, prop.y)
            pitch = 0.13 * up
            blink = hold(1.8, 1.92, 2, 2.1)
        }
    }

    mutating func sleep() {
        let u = hold(0.1, 1.14, 3.92, 4.92)
        let rest = hold(0.72, 1.59, 3.65, 4.41)
        let breath = sin(4 * time)
        let h = 4 * rest * breath
        spine(
            u, .init(x: -128, y: 407 + h), .init(x: -47, y: 369 + h),
            .init(x: 28, y: 356 + h), .init(x: 96, y: 367 + h), -0.17)
        front.toward(.init(-57, 412, -78, 443, -109, 455), u)
        farFront.toward(.init(-121, 418, -133, 438, -160, 451), u)
        rear.toward(.init(64, 393, 125, 436, 45, 455), u)
        farRear.toward(.init(18, 374, 52, 420, -2, 451), u)
        curl = rest
        tail(u, .init(x: 234, y: 420), .init(x: 217, y: 459), .init(x: 266, y: 426))
        tail(rest, .init(x: 241, y: 462), .init(x: 86, y: 455), .init(x: -75, y: 445 + h))
        blink = hold(0.54, 1.15, 3.83, 4.48)
        pitch += 0.14 * hold(4.3, 4.7, 4.7, 5)
    }

    mutating func shake() {
        let shake = hold(0.57, 0.88, 1.94, 2.28)
        let sway = shake * sin(24 * time)
        power = shake
        if action == .pawSnow {
            let up = hold(0.18, 0.69, 2.17, 2.78)
            farFront.toward(.init(-152, 326, -220, 278 + 21 * sway, -249, 289 + 32 * sway), up)
            head.y += 18 * up
            pitch = -0.27 * up
            glance = 1
            tip.y += 14 * sin(5 * time)
        } else {
            head.x += 28 * sway
            head.y += 12 * shake * sin(48 * time)
            pitch = 0.34 * sway
            shoulder.x += 18 * shake * sin(24 * time - 0.7)
            waist.y += 13 * shake * sin(24 * time - 1.4)
            hip.x += 17 * shake * sin(24 * time - 2.3)
            tip.x += 43 * shake * sin(24 * time - 3.3)
            tip.y += 26 * sway
            blink = hold(0.33, 0.65, 2.16, 2.56)
        }
    }

    mutating func tap() {
        let u = hold(0.11, 0.82, 2.29, 2.94)
        let reach = hold(0.78, 1.37, 1.64, 2.13)
        spine(
            u, .init(x: -147, y: 341 + 31 * reach), .init(x: -58, y: 350), .init(x: 36, y: 331), .init(x: 110, y: 333), -0.19
        )
        front.toward(.init(-12, 394, -53, 443, -80, 455), u)
        farFront.toward(.init(-144, 396, -172, 418, -195, 429), u)
        farFront.toward(.init(-170, 407, -281, 404, -317, 433), reach)
        rear.toward(.init(75, 368, 153, 426, 112, 455), u)
        farRear.toward(.init(31, 375, 68, 425, 5, 451), u)
        let fall = max(0, time - 1.01)
        prop = .init(x: -267 - 195 * fall, y: 444 + 1050 * pow(max(0, fall - 0.29), 2))
        propAngle = -fall * 7
        glance = 1
    }

    mutating func kick() {
        let u = hold(0.11, 0.69, 1.91, 2.73)
        let hit = hold(0.72, 1.08, 1.26, 1.77)
        // Shift weight onto a tripod before extending the free hind leg.
        let brace = hold(0.02, 0.51, 2.09, 2.87)
        spine(u, .init(x: -178, y: 267), .init(x: -103, y: 289), .init(x: -19, y: 247), .init(x: 69, y: 221), -0.19)
        front.toward(.init(-70, 363, -54, 443, -80, 455), brace)
        farFront.toward(.init(-117, 361, -122, 439, -148, 451), brace)
        rear.toward(.init(52, 252, 132, 313, 108, 380), u)
        rear.toward(.init(128, 262, 205, 203, 283, 182), hit)
        farRear.toward(.init(21, 310, 52, 387, 5, 451), brace)
        tail(u, .init(x: 188, y: 69), .init(x: 12, y: -8), .init(x: -14, y: 98))
        let dt = max(0, time - 1.05)
        prop = .init(x: 299 + 270 * dt, y: 194 - 364 * dt + 445 * dt * dt)
        propAngle = -0.12 + dt * 5
        glance = -0.75
    }

    mutating func arch() {
        let u = hold(0.15, 1.18, 1.9, 2.86)
        spine(u, .init(x: -148, y: 287), .init(x: -85, y: 232), .init(x: 1, y: 184), .init(x: 88, y: 224), -0.34)
        farRear.toward(.init(34, 313, 50, 388, 5, 451), u)
        front.toward(.init(-58, 347, -54, 443, -80, 455), u)
        farFront.toward(.init(-120, 338, -122, 439, -148, 451), u)
        rear.toward(.init(79, 305, 128, 385, 112, 455), u)
        tail(u, .init(x: 217, y: 59), .init(x: 288, y: 112), .init(x: 264, y: 239 + 11 * sin(5 * time)))
        blink = hold(0.63, 1.1, 1.83, 2.4)
    }

    private mutating func shiftWeight(push: CGFloat, settle: CGFloat) {
        shoulder.y -= 18 * push
        head.y -= 18 * push
        hip.y -= 13 * settle
        func lift(_ leg: inout SiameseChain, by amount: CGFloat) {
            leg.toe.y -= amount
            leg.wrist.y -= amount
            leg.joint.y -= amount * 0.52
        }
        lift(&front, by: 37 * push)
        lift(&farFront, by: 28 * push)
        lift(&rear, by: 34 * settle)
        lift(&farRear, by: 26 * settle)
    }

    mutating func leap() {
        let flip = action == .flip
        let hunt = action == .butterfly
        let start: CGFloat = hunt ? 1.51 : 0.58
        let duration: CGFloat = hunt ? 1.0 : flip ? 0.99 : 0.55
        let second = !flip && !hunt && time > 1.28
        let launch: CGFloat = second ? 1.42 : start
        let phase = max(0, min(1, (time - launch) / duration))
        let rise = 4 * phase * (1 - phase)
        let squeeze = hold(start - 0.45, start - 0.13, start - 0.13, start)
        let soak = hold(start + duration, start + duration + 0.14, start + duration + 0.15, start + duration + 0.52)
        let bounce = second ? hold(1.97, 2.11, 2.15, 2.48) : soak
        let crouch = squeeze + (second ? 1 - ease(1.28, 1.42) : 0) + bounce
        spine(crouch, .init(x: -145, y: 318), .init(x: -69, y: 360), .init(x: 12, y: 342), .init(x: 98, y: 333), 0.08)
        front.toward(.init(-23, 405, -54, 443, -80, 455), crouch)
        farFront.toward(.init(-93, 410, -122, 439, -148, 451), crouch)
        rear.toward(.init(60, 397, 160, 424, 112, 455), crouch)
        farRear.toward(.init(34, 394, 85, 419, 5, 451), crouch)
        // The forepaws push away first, then reach for the floor before
        // the hocks take the weight. Keep the support pads fixed while flexing.
        let push = hold(launch - 0.12, launch, launch, launch + 0.13)
        let settle = hold(launch + duration - 0.12, launch + duration, launch + duration, launch + duration + 0.13)
        shiftWeight(push: push, settle: settle)
        let airborne = sin(phase * .pi)
        if flip {
            let tuck = hold(0.58, 0.86, 1.27, 1.57)
            height = rise * 222
            rotation = 2 * .pi * (phase - sin(phase * 2 * .pi) / (2 * .pi))
            spine(tuck, .init(x: -118, y: 277), .init(x: -74, y: 235), .init(x: 6, y: 199), .init(x: 78, y: 244), -0.62)
            front.toward(.init(-64, 322, -9, 340, 5, 308), tuck)
            farFront.toward(.init(-106, 322, -60, 365, -26, 342), tuck)
            rear.toward(.init(42, 302, 89, 342, 48, 369), tuck)
            farRear.toward(.init(5, 308, 44, 368, 0, 390), tuck)
            tail(tuck, .init(x: 280, y: 315), .init(x: 138, y: 490), .init(x: -39, y: 436))
            blink = tuck
        } else if hunt {
            offset = 52 - 137 * phase
            height = rise * 134
            let reach = hold(1.5, 1.95, 2.01, 2.51)
            spine(reach, .init(x: -148, y: 157), .init(x: -99, y: 227), .init(x: 1, y: 283), .init(x: 85, y: 333), 0.41)
            front.toward(.init(-119, 284, -176, 255, -183, 285), reach)
            farFront.toward(.init(-202, 179, -259, 110, -276, 81), reach)
            rear.toward(.init(134, 367, 191, 402, 239, 456), reach)
            farRear.toward(.init(74, 381, 119, 437, 164, 471), reach)
            tail(reach, .init(x: 181, y: 313), .init(x: 244, y: 207), .init(x: 310, y: 290))
            beans = reach
            glance = 1
            pitch += 0.24 * (1 - reach)
            prop = .init(
                x: -273 + 59 * cos(time * 3) - 103 * ease(1.4, 1.98) + 72 * ease(2.32, 3.7),
                y: 49 + 51 * sin(4 * time) - 187 * reach)
        } else {
            height = (second ? 141 : 94) * rise
            spine(airborne, .init(x: -94, y: 152), .init(x: -56, y: 220), .init(x: -4, y: 280), .init(x: 51, y: 345), 0.29)
            front.toward(.init(-47, 290, -105, 264, -109, 300), airborne)
            farFront.toward(.init(-119, 266, -171, 233, -184, 263), airborne)
            rear.toward(.init(52, 376, 76, 419, 72, 464), airborne)
            farRear.toward(.init(-9, 386, 12, 421, 16, 459), airborne)
            tail(airborne, .init(x: 192, y: 346), .init(x: 219, y: 128), .init(x: 243, y: 218))
            blink = bounce
        }
    }
}

extension SiameseActionFrame {
    mutating func joinSupport(_ rest: SiameseRun.Pose, at edge: CGFloat, clock: CGFloat) {
        let u = min(1, max(0, (0.29 - edge) / 0.24))
        guard u > 0 else { return }
        supportClock = clock
        let t = u * u * (3 - 2 * u)
        supportWeight = t
        spine(t, rest.head, rest.shoulder, rest.waist, rest.hip, 0)
        tail(t, rest.tailBend, tail2, rest.tailTip)
        func chain(_ leg: SiameseRun.Leg) -> SiameseChain {
            .init(leg.joint.x, leg.joint.y, leg.wrist.x, leg.wrist.y, leg.toe.x, leg.toe.y)
        }
        front.toward(chain(rest.front), t)
        farFront.toward(chain(rest.farFront), t)
        rear.toward(chain(rest.rear), t)
        farRear.toward(chain(rest.farRear), t)
        glance *= 1 - t
        size += (1 - size) * t
        // At touchdown a completed somersault is 2π, already upright.
        // Only interpolate the residual angle, never unwind the full turn.
        rotation = rotation.remainder(dividingBy: 2 * .pi) * (1 - t)
    }

    // One full stride per 148 design points. During stance the derivative
    // of each toe's local x w.r.t. distance is exactly +1 (left-facing rig).
    static func prowl(distance: CGFloat, age: CGFloat) -> Self {
        var f = SiameseAction.stalk.frame(at: min(1.55, age))
        f.offset = 0
        let length: CGFloat = 148
        let t = distance / length
        let low = f.ease(0.12, 1.45)
        let rock = sin(2 * .pi * t)
        let dip = low * cos(4 * .pi * t)
        f.shoulder.y += 5 * dip
        f.hip.y -= 4 * dip
        f.head.y += 3 * dip
        f.tip.y += 16 * rock * low
        f.tail2.y -= 12 * rock * low
        func step(_ base: CGFloat, _ delay: CGFloat, _ fore: Bool, _ far: Bool) -> SiameseChain {
            let phase = t - delay - floor(t - delay)
            let swing = min(1, phase / 0.29)
            let reach = swing * swing * (3 - 2 * swing)
            let lift = sin(.pi * swing) * sin(.pi * swing)
            let dx = length * (phase + 0.355 - reach)
            let x = base + dx
            let y: CGFloat = (far ? 451 : 455) - (fore ? 31 : 23) * lift
            if fore {
                return .init(base + 29 + dx * 0.45, 345 + 63 * low - 15 * lift,
                             x + 15, y - 19 - 9 * lift, x, y)
            }
            return .init(77 + dx * 0.26 - (far ? 43 : 0), 321 + 46 * low - 9 * lift,
                         base + 44 + dx * 0.60, 373 + 36 * low - 17 * lift, x, y)
        }
        f.front = step(-113 - 28 * low, 0.12, true, false)
        f.farFront = step(-142 - 28 * low, 0.62, true, true)
        f.rear = step(106 - 30 * low, 0.87, false, false)
        f.farRear = step(135 - 30 * low, 0.37, false, true)
        return f
    }
}
