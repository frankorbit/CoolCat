import AppKit

extension WaterArt {
    private func star(_ p: P, _ radius: CGFloat, _ ink: Int) {
        let path = CGMutablePath()
        for i in 0..<10 {
            let angle = CGFloat(i) * CGFloat.pi / 5 - 1.48
            let len = radius * (i % 2 == 0 ? 1 : 0.51)
            let q = point(p.x + cos(angle) * len, p.y + sin(angle) * len)
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        c.addPath(path)
        c.setFillColor(A.color(ink).cgColor)
        c.fillPath()
    }
    private func fabric(_ ripple: CGFloat) {
        let shell = CGMutablePath()
        shell.move(to: point(114, 67))
        shell.addCurve(to: point(286, 67), control1: point(164, 68 + ripple), control2: point(236, 68 + ripple))
        shell.addLine(to: point(286, 151))
        shell.addQuadCurve(to: point(114, 151), control: point(200, 159))
        shell.closeSubpath()
        c.saveGState()
        c.addPath(shell)
        c.clip()
        fill(oval(200, 111, 88, 46), 0x759ada, 0x36417e, 1)
        line(point(110, 78), point(290, 78), point(200, 81 + ripple), 0xc8e2ff, 6, 0.38)
        line(point(110, 147), point(290, 147), point(200, 155), 0x27356e, 9, 0.54)
        for side in [-1.0, 1.0] {
            let edge = 200 + side * 49
            let a = point(edge, 64)
            let b = point(edge, 157)
            let bend = point(edge - side * (22 + ripple), 110)
            line(a, b, bend, 0x26366c, 6, 0.73)
            line(a, b, bend, 0x97bbe9, 3)
            line(point(edge + 2, 66), point(edge + 2, 156), bend, 0xe9efff, 0.85, 0.85)
            star(point(200 + side * 29, 86 + ripple), 4.6, 0xffdd85)
            star(point(200 + side * 28, 137), 5.3, 0xffc972)
            for i in 0..<4 {
                let x = 200 + side * (29 + CGFloat(i % 2) * 3)
                ellipse(oval(x, 95 + 10 * CGFloat(i), 1.25, 1.25), 0xb6e3ff)
            }
        }
        for i in -6...6 {
            let x = 200 + CGFloat(i) * 7
            let y = 149 - abs(CGFloat(i)) * 0.25
            line(point(x - 1, y), point(x + 1, y), point(x, y), 0xdae4ff, 1, 0.7)
        }
        c.restoreGState()
        c.addPath(shell)
        c.setStrokeColor(A.color(0x29294d).cgColor)
        c.setLineWidth(2)
        c.strokePath()
    }
    private func portal(_ x: CGFloat, _ hover: Bool) {
        let r = oval(x, 110, 27, 39)
        ellipse(r, 0x25233f)
        ring(r, 0x362743, 1, 11)
        ring(r, hover ? 0xffd473 : 0xff9a73, 1, 7.6)
        ring(oval(x, 110, 25, 37), 0xffdda2, 1, 2.2)
        ring(oval(x, 110, 23, 35), 0xa34e55, 1, 1.6)
        line(point(x - 19, 91), point(x + 14, 83), point(x - 6, 64), 0xffedd1, 1.8)
        line(point(x - 17, 132), point(x + 17, 132), point(x, 153), 0x615080, 4.5)
        for i in -2...2 {
            let k = CGFloat(i) * 0.32
            let xx = x + 28 * sin(k)
            let yy = 110 + 40 * cos(k)
            line(point(xx - 1, yy), point(xx + 1, yy), point(xx, yy), 0xffe4bc, 1.3)
        }
    }
    func tunnel(_ trip: TunnelTrip?, drawCat: Bool = true, highlight: CGFloat?) {
        let pulse = trip?.pulse ?? 0
        ellipse(oval(200, 154, 112, 7), 0x151d41, 0.24)
        fabric(pulse)
        for s in [-1.0, 1.0] {
            portal(200 + s * TunnelTrip.port, highlight == s || highlight == 0)
        }
        let port = oval(200, 107 + pulse, 23, 24)
        ellipse(port, 0x242343)
        ring(port, 0x232752, 1, 9)
        ring(port, 0xffc180, 1, 5.6)
        ring(port, 0xffefbc, 1, 2)
        star(point(200, 76 + pulse), 5.1, 0xffebaa)
        if drawCat, let trip { tunnelCat(trip, scale: 0.49) }
    }
    func tunnelCat(_ trip: TunnelTrip, motion: CatRenderer.WalkerPose? = nil, scale: CGFloat) {
        let port = oval(200, 107 + trip.pulse, 23, 24)
        var feet = trip.feet
        if trip.stage == .peek { feet.y += (scale - 0.49) * 90 }
        c.saveGState()
        if trip.stage == .peek {
            c.addEllipse(in: port.insetBy(dx: 2, dy: 2))
            c.clip()
        } else {
            // Mask the leading edge with the curved inner lip. The near half of the
            // opening is continuous with the desktop so the tail clears it last.
            let side: CGFloat = feet.x < 200 ? -1 : 1
            let x = 200 + side * TunnelTrip.port
            let path = CGMutablePath()
            let outer: CGFloat = side < 0 ? -600 : 1000
            path.move(to: point(outer, -600))
            path.addLine(to: point(x - 12 * side, -600))
            path.addLine(to: point(x - 12 * side, 79))
            path.addCurve(
                to: point(x - 12 * side, 141), control1: point(x - 27 * side, 93), control2: point(x - 27 * side, 127))
            path.addLine(to: point(x - 12 * side, 180))
            path.addLine(to: point(outer, 180))
            path.closeSubpath()
            c.addPath(path)
            c.clip()
            ellipse(oval(feet.x, feet.y + 1, 30, 4), 0x10132f, 0.25)
        }

        DesktopPetArt.draw(motion ?? trip.pose(t), feet: feet, scale: scale, in: c)
        c.restoreGState()
    }
}
