import AppKit

/// Local coordinates stay attached to the shelves, even when the panel moves.
struct TreeTrip {
    enum Stage { case ready, catchPost, climb, mount, bat, spring, perch, nap, descend, drop, land, done }
    static let floor = point(49, 312)
    static let middle = point(110, 198)
    static let top = point(170, 94)
    static let grip = point(77, 268)
    static let pivot = point(145, 111)
    static let cord: CGFloat = 74
    private(set) var stage = Stage.ready
    private(set) var age: Double = 0
    private(set) var nap = RoamDirector.Nap(hold: 30)
    private(set) var rested = false
    private(set) var leaving = false
    private(set) var wantsNap: Bool
    private var sinceTap: Double = .infinity
    private let contact = 0.55
    private let taps = Int.random(in: 2...4)
    private let period = Double.random(in: 0.91...1.08)
    let raised: Bool
    private var lookout: P { raised ? point(184,55) : Self.top }
    init(sleep: Bool, reduced: Bool, raised: Bool = false) {
        self.raised = raised
        wantsNap = sleep
        if reduced { stage = .bat }
    }
    var done: Bool { stage == .done }
    var playing: Bool { stage == .bat || stage == .perch }
    var asleep: Bool { stage == .nap && nap.asleep }
    mutating func requestSleep() {
        wantsNap = true
        if stage == .perch { enter(.nap) }
    }
    mutating func leave() {
        guard !leaving else { return }
        leaving = true
        switch stage {
        case .ready: enter(.done)
        case .bat: enter(.drop)
        case .perch: enter(.descend)
        case .nap: nap.wakeNow(startled: true)
        default: break
        }
    }
    private mutating func enter(_ next: Stage) {
        stage = next
        age = 0
    }
    private var duration: Double {
        switch stage {
        case .ready: return 0.34
        case .catchPost: return 0.28
        case .climb: return 0.87
        case .mount: return 0.46
        case .bat: return wantsNap ? 0.85 : 0.55 + period * Double(taps)
        case .spring: return 0.62
        case .perch: return wantsNap ? 0.75 : raised ? 4.2 : 2.6
        case .nap, .done: return .infinity
        case .descend: return 0.60
        case .drop: return 0.57
        case .land: return 0.28
        }
    }
    private var next: Stage {
        switch stage {
        case .ready: return .catchPost
        case .catchPost: return .climb
        case .climb: return .mount
        case .mount: return leaving ? .drop : .bat
        case .bat: return leaving ? .drop : .spring
        case .spring: return leaving ? .descend : .perch
        case .perch: return wantsNap && !leaving ? .nap : .descend
        case .nap: return .descend
        case .descend: return .drop
        case .drop: return .land
        case .land, .done: return .done
        }
    }
    mutating func advance(_ dt: Double, reduced: Bool, tired: Bool) {
        var left = dt * (leaving ? 2 : 1)
        while left > 0 && !done {
            if stage == .nap {
                nap.t += left * nap.speed
                if nap.asleep { rested = true }
                if nap.t >= nap.total || (reduced && leaving) {
                    enter(reduced ? .done : .descend)
                }
                return
            }
            if reduced && stage != .bat && stage != .perch {
                enter(stage == .spring && !leaving ? .perch : .done)
                continue
            }
            let step = min(left, max(0, duration - age))
            age += step
            left -= step
            sinceTap += step
            if stage == .bat && !wantsNap && age >= contact {
                let n = min(taps - 1, Int((age - contact) / period))
                sinceTap = age - contact - Double(n) * period
            }
            if age >= duration {
                if stage == .perch && tired { wantsNap = true }
                enter(next)
                if stage == .nap && reduced { nap.t = RoamDirector.Nap.settleTime }
            }
        }
    }
    var swing: CGFloat {
        guard sinceTap.isFinite else { return 0 }
        return 0.72 * sin(sinceTap * 2 * .pi / period) * exp(-sinceTap * 1.95)
    }
    var u: CGFloat { min(1, age / duration) }
    private func jump(_ a: P, _ b: P, _ lift: CGFloat) -> P {
        point(a.x + (b.x - a.x) * u, a.y + (b.y - a.y) * u - 4 * lift * u * (1 - u))
    }
    var feet: P {
        switch stage {
        case .catchPost: return jump(Self.floor, Self.grip, 4)
        case .climb: return point(Self.grip.x, Self.grip.y - 65 * u)
        case .mount: return jump(point(Self.grip.x, Self.grip.y - 65), Self.middle, 13)
        case .bat: return Self.middle
        case .spring: return jump(Self.middle, lookout, raised ? 54 : 49)
        case .perch, .nap: return lookout
        case .descend: return jump(lookout, Self.middle, 21)
        case .drop: return jump(Self.middle, Self.floor, 18)
        default: return Self.floor
        }
    }
    func pose(_ time: CGFloat, reduced: Bool) -> CatRenderer.WalkerPose {
        var p = CatRenderer.WalkerPose(pose: .sit, phase: 0, facing: 1, air: 0, time: time, blink: false)
        switch stage {
        case .ready:
            p.pose = .crouch
            p.crouchProgress = ease(u)
        case .climb:
            p.pose = .climb
            p.phase = 65 * u * 2 * .pi / 23.52
        case .catchPost, .mount:
            p.pose = .climb
            p.phase = stage == .catchPost ? -(1 - u) * .pi : (65 * 2 / 23.52 + u) * .pi
        case .spring, .descend, .drop:
            p.pose = .air
            p.air = u
            p.facing = stage == .descend || stage == .drop ? -1 : 1
        case .bat:
            let phase = (age - (contact - 0.20)).truncatingRemainder(dividingBy: period)
            if reduced {
                p.pose = .sit
            } else if age < 0.2 {
                p.pose = .land
                p.landProgress = age / 0.2
            } else if duration - age < 0.33 {
                p.pose = .crouch
                p.crouchProgress = ease(1 - (duration - age) / 0.33)
            } else if !wantsNap && phase >= 0 && phase < 0.50 {
                p.pose = .knockTap
                p.tap = phase / 0.50
            } else {
                p.pose = .stand
            }
            p.hunting = true
        case .perch:
            p.facing = -1
            if age < 0.21 && !reduced {
                p.pose = .land
                p.landProgress = age / 0.21
                p.facing = 1
            }
            p.blink = age > 0.94 && age < 1.15
            if raised && !reduced && age > 1.05 && age < 3.1 { p.facing = 1 }
        case .nap:
            p.facing = -1
            p.pose = .curl
            p.curl = nap.curl
            p.asleep = nap.asleep
            p.blink = p.asleep
        case .land, .done:
            p.pose = .land
            p.landProgress = u
            p.facing = -1
        }
        return p
    }
}
