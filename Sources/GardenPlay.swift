import AppKit

/// Each drink supports one timed growth interval. Persist its start rather than
/// writing on every frame. Offline time can finish that interval but not the next.
struct FlowerPlant: Codable, Equatable {
    static let interval: TimeInterval = 30
    var origin: P?
    private(set) var drinks = 0
    private(set) var lastWater: Date?
    func remaining(at date: Date) -> Double {
        guard let lastWater else { return 0 }
        return max(0, Self.interval - max(0, date.timeIntervalSince(lastWater)))
    }
    func growth(at date: Date) -> Double {
        guard drinks > 0 else { return 0 }
        return min(1, (Double(drinks) - remaining(at: date) / Self.interval) / 3)
    }
    mutating func water(at date: Date) -> Bool {
        guard remaining(at: date) == 0 else { return false }
        // Watering mature flowers refreshes the soil without closing the blooms.
        drinks = min(4, drinks + 1)
        lastWater = date
        return true
    }
}

struct ButterflyVisit {
    let start: Double
    let from: P
    let root: P
    let facing: CGFloat
    let launch: P
    let run: Double
    let tint: Int
    let flutter: Double
    var takeoff: Double { 1.45 + run + 0.38 }
    var end: Double { takeoff + 2.03 }
    private(set) var age: Double = 0
    var done: Bool { age >= end }
    var airborne: Bool { age >= takeoff && age < takeoff + 0.68 }
    var progress: CGFloat { min(1, max(0, (age - takeoff) / 0.68)) }
    var height: CGFloat { 4 * 81 * progress * (1 - progress) }
    var stride: CGFloat { ease((age - 1.45) / run) }
    var feet: P {
        let landing = point(root.x - facing * 60, root.y)
        if age >= takeoff {
            return point(launch.x + (landing.x - launch.x) * progress, root.y + height)
        }
        return point(from.x + (launch.x - from.x) * stride, from.y + (root.y - from.y) * stride)
    }
    init(start: Double, home: P, root: P, display: R) {
        self.start = start
        self.from = home
        self.root = root
        let left = root.x - display.minX
        let right = display.maxX - root.x
        facing = (home.x <= root.x && left >= 240) || right < 240 ? 1 : -1
        launch = point(root.x - facing * 174, root.y)
        run = min(4, max(0.62, hypot(launch.x - home.x, launch.y - home.y) / 310))
        tint = [0x37b8ed, 0xfb912e, 0xac7cf3].randomElement()!
        flutter = .random(in: 0.85...1.2)
    }
    mutating func advance(to now: Double) { age = max(age, now - start) }
    var butterfly: P {
        // Fly in, take nectar, dip within paw reach, then veer out of the leap.
        let enter = ease(age / 1.65)
        let dip = ease((age - takeoff + 0.60) / 0.91)
        let depart = ease((age - takeoff - 0.30) / 1.67)
        let lift = 32 * sin(.pi * ease((age - takeoff - 0.31) / 0.54))
        let wave = sin(age * 6.4 * flutter)
        let offset = (1 - enter) * 192 + dip * 86 + depart * 112
        let y = 169 + (1 - enter) * 36 + wave * (4 + (1 - enter) * 14) - dip * 53 + depart * 90
        return point(root.x - facing * offset + cos(age * 4 * flutter) * 5, root.y + y + lift)
    }
    var opacity: Double { min(ease(age / 0.26), ease((end - age) / 0.45)) }
    func pose(time: CGFloat, reduced: Bool) -> CatRenderer.WalkerPose {
        if reduced {
            return CatRenderer.WalkerPose(
                pose: airborne ? .knockTap : .sit, phase: 0, facing: facing, air: 0, time: time, blink: false,
                hunting: true, tap: 0.5)
        }
        var kind: RoamPose = .sit
        var direction = facing
        var amount: CGFloat = 0
        if age < 1.45 {
            kind = .crouch
            direction = root.x < from.x ? -1 : 1
            amount = ease(age / 1.45) * 0.7
        } else if age < takeoff - 0.38 {
            kind = run > 0.85 ? .run : .stalk
            direction = launch.x < from.x ? -1 : 1
        } else if age < takeoff {
            kind = .crouch
            amount = ease((age - takeoff + 0.38) / 0.38)
        } else if airborne {
            kind = .air
        } else if age < takeoff + 0.90 {
            kind = .land
            amount = ease((age - takeoff - 0.68) / 0.22)
        } else {
            direction = -facing
        }
        let length = hypot(launch.x - from.x, launch.y - from.y)
        return CatRenderer.WalkerPose(
            pose: kind, phase: stride * length * 2 * .pi / 96, facing: direction, air: progress, time: time,
            blink: false, hunting: true, crouchProgress: amount, landProgress: amount)
    }
}
