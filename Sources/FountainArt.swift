import AppKit

extension WaterArt {
    private func stream(_ sign: CGFloat, reduced: Bool) {
        let phase = reduced ? 0.4 : (t * 1.85 + (sign > 0 ? 0.45 : 0)).truncatingRemainder(dividingBy: 1)
        let start = point(108 + 8 * sign, 94)
        let finish = point(108 + 19 * sign, 122)
        let control = point(108 + 19 * sign, 93)
        line(start, finish, control, 0x237eb0, 5.1)
        line(start, finish, control, 0x6cdeff, 3.5)
        line(start, finish, control, 0xedffff, 1.1)
        let u = phase * phase
        let v = 1 - u
        let x = v * v * start.x + 2 * u * v * control.x + u * u * finish.x
        let y = v * v * start.y + 2 * u * v * control.y + u * u * finish.y
        ellipse(oval(x, y, 1.5, 2.2), 0xffffff, 0.93)
        ring(oval(finish.x, finish.y, 2 + phase * 7, 0.7 + phase * 2.1), 0xf0ffff, 1 - phase, 1.1)
        ellipse(oval(finish.x + sign * (1 + phase * 5), 121 - 5 * sin(.pi * phase), 1.3, 1.5), 0xe7ffff, 1 - phase)
    }
    private func daisy() {
        let stem = R(x: 102, y: 91, width: 12, height: 31)
        A.round(stem, 5, A.color(0x86d1a1), false, A.color(0x337a70))
        line(point(105, 100), point(105, 118), point(105, 108), 0xc9f0a5, 2)
        ellipse(oval(108, 120, 9, 3), 0x538d83)
        c.saveGState()
        c.translateBy(x: 108, y: 90)
        c.scaleBy(x: 1, y: 0.76)
        for _ in 0..<8 {
            c.rotate(by: .pi / 4)
            ellipse(oval(0, -11, 6.1, 10), 0x7e573b)
        }
        for _ in 0..<8 {
            c.rotate(by: .pi / 4)
            ellipse(oval(0, -11, 5.2, 8.7), 0xfff6ce)
            ellipse(oval(-1, -13, 3.6, 5.4), 0xffffff)
        }
        ellipse(oval(0, 0, 9, 9), 0xffb730)
        ring(oval(0, 0, 9, 9), 0xb36a28, 1, 1.2)
        ellipse(oval(-1, -2, 7, 5.5), 0xffdd51)
        ellipse(oval(-3, -4, 2.3, 1.6), 0xfff6c4)
        c.restoreGState()
    }
    func fountain(_ fountain: DesktopFountain, selected: Bool) {
        let reduced = fountain.rest.pond.reduced
        ellipse(oval(108, 153, 46, 5), 0x182d49, 0.25)
        let shell = CGMutablePath()
        shell.move(to: point(65, 122))
        shell.addCurve(to: point(77, 150), control1: point(65, 140), control2: point(69, 148))
        shell.addQuadCurve(to: point(139, 150), control: point(108, 157))
        shell.addCurve(to: point(151, 122), control1: point(147, 148), control2: point(151, 140))
        shell.closeSubpath()
        c.saveGState()
        if selected { c.setShadow(offset: .zero, blur: 5, color: A.accent.cgColor) }
        c.addPath(shell)
        c.setFillColor(A.color(0x207794).cgColor)
        c.setStrokeColor(A.color(0x224969).cgColor)
        c.setLineWidth(2)
        c.drawPath(using: .fillStroke)
        c.restoreGState()
        c.saveGState()
        c.addPath(shell)
        c.clip()
        fill(oval(108, 137, 43, 14), 0xfffee5, 0x90d8db, 1)
        line(point(69, 146), point(147, 146), point(108, 157), 0x3099ac, 5)
        line(point(71, 131), point(77, 144), point(71, 141), 0xffffff, 3, 0.8)
        c.restoreGState()
        c.saveGState()
        c.translateBy(x: 0, y: 3)
        let rim = oval(108, 122, 44, 10)
        ellipse(rim, 0xfff7d9)
        ring(rim, 0x265171, 1, 1.6)
        ellipse(oval(108, 122, 39, 8), 0x1a84b7)
        ellipse(oval(108, 123, 38, 6.6), 0x52d4f4)
        line(point(78, 121), point(97, 117), point(84, 118), 0xceffff, 1.4)
        line(point(120, 128), point(140, 125), point(132, 128), 0xceffff, 1.1)
        for s in [-1.0, 1.0] { stream(s, reduced: reduced) }
        daisy()
        c.restoreGState()
        A.round(oval(108, 142, 14, 5), 5, A.color(0x216788), false, A.color(0xfffeea))
        A.round(oval(108, 142, 12, 3.2), 3, A.color(0x40c9ff))
        line(point(101, 141), point(111, 141), point(106, 140), 0xeaffff, 1.3)
        for s in [-1.0, 1.0] { ellipse(oval(108 + 21 * s, 141, 1.8, 1.8), 0x2d8c97) }
        if let drink = fountain.session {
            if let phase = drink.phase {
                let u = (phase + 0.55).truncatingRemainder(dividingBy: 1)
                let x = 108 - 24 * drink.facing
                ring(oval(x, 127, 2 + 10 * u, 0.5 + 2.6 * u), 0xffffff, 1 - u, 1.3)
                ellipse(oval(x + drink.facing * 9 * u, 127 - 7 * sin(u * .pi), 1.5, 1.6), 0x7eedff, 1 - u)
            }
            if drink.satisfied {
                let x = 108 - 47 * drink.facing
                A.symbol("heart.fill", oval(x, 76 - 16 * drink.joy, 9, 9), A.color(0xff6980, 1 - drink.joy))
            }
        }
    }
}
