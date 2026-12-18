import AppKit

extension WaterArt {
    private func foliage(_ p: P, _ length: CGFloat, _ angle: CGFloat, _ tint: Int) {
        guard length > 0.4 else { return }
        c.saveGState()
        c.translateBy(x: p.x, y: p.y)
        c.rotate(by: angle)
        c.scaleBy(x: length / 32, y: length / 32)
        c.move(to: .zero)
        c.addCurve(to: point(0, -32), control1: point(-14, -6), control2: point(-9, -23))
        c.addCurve(to: .zero, control1: point(12, -20), control2: point(10, -7))
        c.setStrokeColor(A.color(0x295944).cgColor)
        c.setFillColor(A.color(tint).cgColor)
        c.setLineWidth(1.35)
        c.drawPath(using: .fillStroke)
        line(point(0, -1), point(0, -28), point(3, -16), 0xd6ef80, 1.25, 0.85)
        for j in 0..<3 {
            let y = CGFloat(-7 - j * 5)
            line(point(1, y), point(-5, y - 5), point(-2, y - 2), 0xd6ef80, 0.75, 0.62)
        }
        c.restoreGState()
    }
    private func bloom(_ p: P, _ size: CGFloat, _ open: CGFloat, _ pink: Bool) {
        if size <= 0.02 { return }
        c.saveGState()
        c.translateBy(x: p.x, y: p.y)
        c.scaleBy(x: size, y: size)
        ellipse(oval(0, 2, 7, 9), 0x4a9248)
        let edge = pink ? 0x972851 : 0xb9602a
        for layer in 0...1 {
            for i in 0..<8 {
                c.saveGState()
                c.rotate(
                    by: (CGFloat(i) + CGFloat(layer) * 0.5) * (.pi / 4) * open + (CGFloat(i) - 3.5) * 0.09 * (1 - open))
                let radius = 8 + open * (layer == 0 ? 17 : 10)
                let rect = oval(0, -radius * 0.60, 4.2 + open * (layer == 0 ? 3.5 : 1.0), radius * 0.56)
                ellipse(rect, pink ? (layer == 0 ? 0xf85b80 : 0xff93a6) : (layer == 0 ? 0xffb73d : 0xffe787))
                ring(rect, edge, 0.84, 1)
                line(point(0, -4), point(-1, -radius), point(-3, -radius * 0.63), 0xfff4cb, 1.3, 0.74)
                c.restoreGState()
            }
        }
        if open > 0.1 {
            let r = 8.5 * open
            ellipse(oval(0, 0, r, r), 0xad5426)
            ellipse(oval(0, -0.8, r * 0.86, r * 0.84), 0xffb329)
            for i in 0..<8 {
                let a = CGFloat(i) * 0.785
                ellipse(oval(sin(a) * 5 * open, cos(a) * 5 * open - 1, 1.35 * open, 1.35 * open), 0xffef88)
            }
        }
        c.restoreGState()
    }
    func planter(_ growth: CGFloat, moist: Bool, highlight: Bool) {
        let x: CGFloat = 92
        ellipse(oval(x, 232, 43, 5), 0x38223e, 0.25)
        c.saveGState()
        if highlight { c.setShadow(offset: .zero, blur: 5, color: A.accent.cgColor) }
        A.round(R(x: 57, y: 222, width: 70, height: 11), 5, A.color(0xbc5538), false, A.color(0x793726))
        A.round(R(x: 55, y: 220, width: 74, height: 6), 3, A.color(0xffb276), false, A.color(0x89422f))
        c.move(to: point(55, 182))
        c.addLine(to: point(129, 182))
        c.addQuadCurve(to: point(119, 222), control: point(124, 220))
        c.addQuadCurve(to: point(65, 222), control: point(92, 229))
        c.addQuadCurve(to: point(55, 182), control: point(60, 220))
        c.setFillColor(A.color(0xffdaab).cgColor)
        c.setStrokeColor(A.color(0x743929).cgColor)
        c.setLineWidth(1.7)
        c.drawPath(using: .fillStroke)
        c.restoreGState()
        line(point(64, 193), point(69, 216), point(66, 208), 0xfff6db, 3, 0.94)
        line(point(62, 211), point(122, 211), point(92, 225), 0xd67c55, 1.4)
        A.symbol("pawprint.fill", oval(x, 205, 9, 9), A.color(0xbc6240))
        for dx: CGFloat in [-18, 18] { ellipse(oval(x + dx, 207, 2, 2), 0xd67c55) }
        A.round(R(x: 51, y: 179, width: 82, height: 13), 5, A.color(0xe58351), false, A.color(0x763923))
        ellipse(oval(x, 180, 41, 7.4), 0xffb276)
        ring(oval(x, 180, 41, 7.4), 0x8e482a, 1.4)
        ellipse(oval(x, 180, 36, 5.5), moist ? 0x513325 : 0x98653e)
        for i in 0..<9 {
            ellipse(oval(63 + CGFloat(i) * 7, 181 + cos(CGFloat(i) * 5) * 1.9, 1.5, 0.9), 0xffd191, 0.63)
        }
        let sway = sin(t * 1.55)
        let stalk = point(92 + sway * 2.3, 164 - 83 * ease(growth / 0.82))
        let base = point(x, 180)
        let opened = ease((growth - 0.71) / 0.29)
        func stem(_ start: P, _ end: P, _ bend: CGFloat) {
            let mid = point(start.x + bend, (start.y + end.y) / 2)
            line(start, end, mid, 0x265f45, 4.4)
            line(start, end, mid, 0x8cbc53, 2.0)
        }
        stem(base, stalk, 4)
        for j in 0..<3 {
            let v = CGFloat(j)
            let k = ease((growth - 0.21 * v) / 0.24)
            let l: CGFloat = j == 0 ? 20 + 13 * k : (34 - 3 * v) * k
            let y: CGFloat = 175 - v * 23 * k
            foliage(point(93, y), l, -1.01 - v * 0.09 + 0.07 * sway, j == 1 ? 0x72b958 : 0x45935d)
            foliage(point(94, y - 3), l * 1.06, 0.94 + 0.04 * sway, j == 1 ? 0x38835c : 0x86bf51)
        }
        for i: CGFloat in [-1, 1] {
            let k = ease((growth - (i < 0 ? 0.31 : 0.38)) / 0.38)
            if k > 0 {
                let tip = point(93 + (i * 33 + sway * 2) * k, 171 - (i < 0 ? 52 : 65) * k)
                stem(point(93, 173), tip, i * 19 * k)
                foliage(point(tip.x - i * 6 * k, tip.y + 16 * k), 19 * k, 1.1 * i, 0x70b952)
                bloom(tip, 0.64 * k * ease((growth - 0.53) / 0.2), ease((growth - 0.75) / 0.22), false)
            }
        }
        bloom(stalk, ease((growth - 0.41) / 0.31), opened, true)
    }

    func watering(_ age: Double) {
        guard age >= 0 && age < 1.65 else { return }
        c.saveGState()
        c.setAlpha(min(ease(age / 0.18), ease((1.65 - age) / 0.28)))
        c.translateBy(x: 150, y: 119)
        c.rotate(by: -0.53 * sin(age / 1.65 * .pi))
        ring(oval(12, 0, 11, 10), 0x245968, 5)
        ring(oval(12, 0, 11, 10), 0x75d5da, 2.6)
        line(point(-9, 5), point(-31, -7), point(-21, 2), 0x23566c, 7)
        line(point(-9, 5), point(-31, -7), point(-21, 2), 0x75d5da, 4.5)
        ellipse(oval(-31, -7, 4, 6), 0xffc467)
        A.round(oval(0, 0, 14, 12), 4, A.color(0x58c4c2), false, A.color(0x22536a))
        A.round(oval(0, -10, 16, 3), 2, A.color(0xa9fff0), false, A.color(0x23677e))
        A.symbol("drop.fill", oval(0, 1, 5, 7), .white)
        c.restoreGState()
        for i in 0..<16 {
            let u = (age - 0.17 - Double(i) * 0.064) / 0.48
            guard u >= 0 && u <= 1 else { continue }
            let x = 119 - (9 + Double(i % 3) * 6) * u
            let y = 128 - 6 * u + 57 * u * u
            ellipse(oval(x, y, 2, 3.5), 0x269ce0)
            ellipse(oval(x - 0.4, y - 0.4, 1.1, 2.2), 0xb1ffff)
        }
    }
    func butterfly(_ flight: ButterflyVisit, reduced: Bool, rare: Bool = false) {
        c.saveGState()
        c.setAlpha(flight.opacity)
        c.translateBy(x: 32, y: 32)
        c.rotate(by: reduced ? 0 : sin(flight.age * 5.2) * 0.32)
        let span = reduced ? 1 : 0.25 + abs(cos(flight.age * 13 * flight.flutter)) * 0.78
        for side: CGFloat in [-1, 1] {
            c.saveGState()
            c.scaleBy(x: span * side, y: 1)
            for upper in [false, true] {
                let r = upper ? oval(10, -7, 10, 8) : oval(7, 5, 7, 7)
                ellipse(r, rare ? (upper ? 0x75e9ee : 0xb383ff) : flight.tint)
                if rare { ellipse(oval(r.midX,r.midY,3,3),0xffd569) }
                ring(r, 0x342e56, 1, 2.4)
                line(point(0, 1), point(r.maxX - 1, r.minY + 3), point(6, 0), 0x342e56, 1)
                for a: CGFloat in [-0.85, 0.05, 0.84] {
                    ellipse(
                        oval(r.midX + cos(a) * (r.width / 2 - 3), r.midY + sin(a) * (r.height / 2 - 3), 1.2, 1.2),
                        0xfff9ca)
                }
            }
            c.restoreGState()
            line(point(0, -4), point(side * 5, -13), point(side, -12), 0x2d2444, 1.1)
        }
        ellipse(oval(0, 1, 2.4, 8), 0x30264b)
        c.restoreGState()
    }
}
