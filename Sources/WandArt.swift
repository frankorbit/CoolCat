import AppKit

extension WaterArt {
    private func plume(_ angle: CGFloat, _ length: CGFloat, _ width: CGFloat, _ tint: Int, _ edge: Int) {
        c.saveGState()
        c.rotate(by: angle)
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addCurve(
            to: point(-3, length), control1: point(-width * 1.45, length * 0.37), control2: point(-width, length * 0.72)
        )
        path.addCurve(to: .zero, control1: point(width, length * 0.68), control2: point(width * 1.25, length * 0.30))
        c.addPath(path)
        c.setFillColor(A.color(tint).cgColor)
        c.setStrokeColor(A.color(edge).cgColor)
        c.setLineWidth(1.15)
        c.drawPath(using: .fillStroke)
        line(.zero, point(-2, length - 4), point(3, length / 2), 0xfff8de, 1.25)
        for i in 0...2 {
            let y = length * (0.25 + CGFloat(i) * 0.16)
            line(point(1, y + 4), point(width * 0.67, y), point(3, y + 3), 0xfff7e1, 1.1, 0.78)
            line(point(0, y + 3), point(-width * 0.67, y - 1), point(-3, y + 2), edge, 0.9, 0.66)
        }
        c.restoreGState()
    }
    func teaser(_ toy: DesktopWand, highlight: Bool) {
        let model = toy.model
        let grip = WandView.anchor
        let tip = point(grip.x - 80, grip.y - 94)
        let bend = point(grip.x - 43, grip.y - 79)
        let end = point(grip.x + 4, grip.y + 7)
        let join = point(grip.x - 17, grip.y - 29)
        let bell = point(grip.x + model.bell.x - model.grip.x, grip.y + model.grip.y - model.bell.y)
        c.saveGState()
        if highlight && !toy.held { c.setShadow(offset: .zero, blur: 4, color: A.accent.cgColor) }
        line(grip, tip, bend, 0x4c2c58, 6.4)
        line(grip, tip, bend, 0xffbe71, 3.6)
        line(grip, tip, point(bend.x - 1, bend.y), 0xffefb0, 1.5)
        line(end, join, grip, 0x452851, 14)
        line(end, join, grip, 0x9961cc, 10.5)
        for i in 0..<5 {
            let x = grip.x - 3.5 * CGFloat(i)
            let y = grip.y - 6 * CGFloat(i)
            line(point(x - 4.6, y + 1.3), point(x + 4.3, y - 1.6), point(x, y + 2), 0xe1b0fc, 2.2)
        }
        for p in [end, join, tip] {
            let r: CGFloat = p == tip ? 4.5 : 6.4
            ellipse(oval(p.x, p.y, r, r), 0xffb646)
            ring(oval(p.x, p.y, r, r), 0x663654, 1, 1.5)
            ellipse(oval(p.x - 1.6, p.y - 1.7, 2, 1.5), 0xffefba)
        }
        c.restoreGState()
        let middle = point((bell.x + tip.x) / 2 - 2, (bell.y + tip.y) / 2)
        line(tip, bell, middle, 0x512a50, 2.8)
        line(tip, bell, middle, 0xffe5af, 1.15)
        c.saveGState()
        c.translateBy(x: bell.x, y: bell.y)
        c.rotate(by: -model.angle)
        let fluff = toy.rest.pond.reduced ? 0 : 0.07 * sin(t * 8)
        if toy.rest.pond.store.profile.upgraded("wand") {
            plume(0.91 - fluff, 42, 7, 0xffdc57, 0xbb5b1c)
            plume(-0.92 + fluff, 42, 7, 0x9dffac, 0x2b8b68)
        }
        plume(0.59 + fluff, 32, 8, 0x4fcfc7, 0x1f617f)
        plume(-0.53 + fluff, 32, 8, 0xb58af5, 0x683585)
        plume(0.05 - fluff, 39, 8.2, 0xff7391, 0xa63462)
        ellipse(oval(0, 0, 8, 8), 0xffb523)
        ring(oval(0, 0, 8, 8), 0x75374a, 1, 1.4)
        line(point(-7, 1), point(7, 1), point(0, -2), 0x97482c, 1.6)
        ellipse(oval(0, 1, 2, 2), 0x82342b)
        ellipse(oval(-3, -4, 2.3, 1.5), 0xfff3bd)
        c.restoreGState()
        let fade = (toy.rest.pond.now - toy.flash) / 0.34
        if fade >= 0 && fade < 1 {
            for i in 0..<5 {
                let a = 2 * CGFloat.pi * CGFloat(i) / 5 + 0.4
                let r = 18 + 20 * fade
                let size = 6 * (1 - fade)
                let rect = oval(bell.x + cos(a) * r, bell.y + 15 + sin(a) * r, size, size)
                A.symbol("sparkle", rect, A.color(i % 2 == 0 ? 0xffbb20 : 0xff81a9, 1 - fade))
            }
        }
    }
}
