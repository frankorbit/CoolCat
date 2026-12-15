import CoreGraphics

/// Pose 06. The paws plant in sequence. The hips rise before the chest sinks.
struct SiameseStretch {
    struct Pose: Equatable {
        var focus: CGFloat = 0
        var gather: CGFloat = 0
        var near: CGFloat = 0
        var far: CGFloat = 0
        var hips: CGFloat = 0
        var bow: CGFloat = 0
        var press: CGFloat = 0
        var eyes: CGFloat = 0
        var tail: CGFloat = 0
        var curl: CGFloat = 0
        var sweep: CGFloat = 0
        var settle: CGFloat = 0

        // The lead side takes the weight first. Both shoulders and the
        // base of the neck use the same moving ribcage.
        var shift: CGFloat { 15 * gather - 46 * (near - far) - 21 * bow - 9 * press + 17 * settle }
        var drop: CGFloat { 43 * near + 32 * far + 72 * bow + 12 * press - 10 * gather }

        func leg(leading: Bool) -> Foreleg {
            let amount = leading ? near : far
            let unload = 4 * amount * (1 - amount)
            let blade = shift + (leading ? -13 : 11) * amount
            let shoulder = CGPoint(x: (leading ? 339 : 615) + blade,
                                   y: (leading ? 723 : 650) + drop * (leading ? 0.44 : 0.63) - 12 * unload)
            // Slide along the rear row. The wrists stay planted as the
            // shoulders advance during each press.
            let wrist = CGPoint(x: (leading ? 410 : 618) - (leading ? 156 : 201) * amount,
                                y: (leading ? 988 : 970) + (leading ? -14 : 26) * amount - 9 * unload)
            return Foreleg(shoulder: shoulder, wrist: wrist, amount: amount, leading: leading)
        }
    }

    /// Solve the elbow on the circle where the two fixed-length bones meet.
    /// Positive z points toward the viewer. Projecting after solving lets the
    /// folded forearm lengthen on screen without scaling the fur or the toes.
    struct Foreleg {
        static let restingElbow = Pose().leg(leading: false).elbow
        let shoulder: CGPoint
        let wrist: CGPoint
        let elbow: CGPoint
        let elbowDepth: CGFloat
        let wristDepth: CGFloat

        init(shoulder: CGPoint, wrist: CGPoint, amount: CGFloat, leading: Bool) {
            self.shoulder = shoulder
            self.wrist = wrist
            wristDepth = leading ? 232 + 32 * amount : 245 - 96 * amount
            let upper: Double = leading ? 167 : 204
            let lower: Double = leading ? 221 : 320
            let axis = SIMD3<Double>(Double(wrist.x - shoulder.x), Double(wrist.y - shoulder.y), Double(wristDepth))
            func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
                a.x * b.x + a.y * b.y + a.z * b.z
            }
            let length = sqrt(dot(axis, axis))
            let direction = axis / length
            let amount = Double(amount)
            let pole: SIMD3<Double> = leading
                ? SIMD3(-0.97 + 1.28 * amount, 0.25, -0.96)
                : SIMD3(1, 1 - 1.44 * amount, -0.25 + 0.18 * amount)
            let normal = pole - direction * dot(direction, pole)
            let along = (upper * upper + length * length - lower * lower) / (2 * length)
            let radius = sqrt(max(0, upper * upper - along * along))
            let joint = direction * along + normal * (radius / sqrt(dot(normal, normal)))
            elbow = CGPoint(x: shoulder.x + CGFloat(joint.x), y: shoulder.y + CGFloat(joint.y))
            elbowDepth = CGFloat(joint.z)
        }
    }

    private var stopped: CGFloat?

    mutating func interrupt(at t: CGFloat) {
        if stopped == nil { stopped = t }
    }

    func pose(at t: CGFloat) -> Pose {
        guard t > 0.20 && t < 6.70 else { return Pose() }
        func ease(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
            let v = max(0, min(1, (t - a) / (b - a)))
            return v * v * (3 - 2 * v)
        }
        let fade = stopped.map { 1 - ease($0, $0 + 0.42) } ?? 1
        func beat(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            fade * ease(a, b) * (1 - ease(c, d))
        }
        return Pose(
            focus: beat(0.2, 0.87, 5.44, 6.47),
            gather: beat(0.30, 0.74, 0.78, 1.37),
            near: beat(0.69, 1.91, 4.82, 6.09),
            far: beat(1.12, 2.32, 4.24, 5.52),
            hips: beat(0.58, 2.00, 4.12, 5.76),
            bow: beat(0.95, 2.51, 4.04, 5.61),
            press: beat(2.08, 2.70, 2.86, 3.32) + 0.80 * beat(3.29, 3.77, 3.89, 4.27),
            eyes: 0.53 * beat(0.76, 1.47, 5.24, 6.15) + 0.47 * beat(1.65, 2.32, 4.02, 4.87),
            tail: beat(0.88, 1.63, 4.67, 6.11),
            curl: beat(1.54, 2.56, 4.10, 5.02),
            sweep: beat(2.18, 2.95, 3.02, 3.75) - 0.65 * beat(3.74, 4.52, 4.65, 5.56),
            settle: beat(4.65, 5.42, 5.47, 6.35) - 0.23 * beat(6.08, 6.35, 6.36, 6.70))
    }
}
