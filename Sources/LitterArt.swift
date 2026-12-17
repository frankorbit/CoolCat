import AppKit

extension WaterArt {
    private func litterScoop() {
        c.saveGState()
        c.translateBy(x: 207, y: 57)
        c.rotate(by: 0.32 + .pi)
        A.round(R(x: -4, y: -35, width: 8, height: 48), 4, A.color(0x58c6bc), false, A.color(0x275466))
        ellipse(oval(0, -30, 1.8, 2.6), 0x226375)
        A.round(R(x: -13, y: -5, width: 26, height: 30), 6, A.color(0x81e3cf), false, A.color(0x275466))
        for x in [-7.0, 0, 7] {
            A.round(oval(x, 9, 1.6, 9), 1.5, A.color(0x317888))
        }
        c.restoreGState()
    }
    private func litterBack(_ highlight: Bool) {
        ellipse(oval(144, 163, 73, 5), 0x261a39, 0.23)
        litterScoop()
        c.saveGState()
        if highlight { c.setShadow(offset: .zero, blur: 5, color: A.accent.cgColor) }
        let back = CGMutablePath()
        back.move(to: point(76, 125))
        back.addLine(to: point(80, 87))
        back.addQuadCurve(to: point(93, 76), control: point(81, 76))
        back.addLine(to: point(195, 76))
        back.addQuadCurve(to: point(208, 87), control: point(207, 76))
        back.addLine(to: point(212, 125))
        back.closeSubpath()
        c.addPath(back)
        c.setFillColor(A.color(0x9283c0).cgColor)
        c.setStrokeColor(A.color(0x493566).cgColor)
        c.setLineWidth(2)
        c.drawPath(using: .fillStroke)
        A.round(R(x: 86, y: 82, width: 116, height: 46), 11, A.color(0x66558e))
        line(point(89, 79), point(199, 79), point(144, 78), 0xe7d9ff, 3)
        for x in [93.0, 195] { line(point(x, 92), point(x, 107), point(x - 1, 98), 0x8975b5, 2.5) }
        c.restoreGState()
        for x in [96.0, 192] {
            A.round(oval(x, 159, 10, 4), 3, A.color(0x645893), false, A.color(0x453564))
        }
        let bed = oval(144, 122, 66, 22)
        ellipse(bed, 0xc89863)
        ellipse(oval(144, 124, 65, 21), 0xffdda1)
        c.saveGState()
        c.addEllipse(in: bed)
        c.clip()
        for i in 0..<148 {
            let x = CGFloat((i * 61 + i * i * 3) % 130)
            let y = CGFloat((17 * i + i * i / 19) % 40)
            let color = [0xe6b36f, 0xfff1ca, 0xf3c583, 0xce965c, 0xffefb8][i % 5]
            ellipse(oval(79 + x, 104 + y, i % 3 == 1 ? 1.7 : 1.15, 1), color)
        }
        c.restoreGState()
    }
    private func litterFront() {
        let body = CGMutablePath()
        body.move(to: point(75, 116))
        body.addCurve(to: point(213, 116), control1: point(117, 144), control2: point(171, 144))
        body.addQuadCurve(to: point(207, 153), control: point(211, 149))
        body.addCurve(to: point(81, 153), control1: point(197, 164), control2: point(91, 164))
        body.addQuadCurve(to: point(75, 116), control: point(77, 149))
        body.closeSubpath()
        c.saveGState()
        c.addPath(body)
        c.clip()
        fill(oval(144, 140, 71, 20), 0xe2d1ff, 0xa093df, 1)
        line(point(84, 135), point(95, 154), point(85, 152), 0xe8deff, 3)
        c.restoreGState()
        c.addPath(body)
        c.setStrokeColor(A.color(0x493566).cgColor)
        c.setLineWidth(1.8)
        c.strokePath()
        for (color, width) in [(0x493566, 8.0), (0xf9eefb, 5.2)] {
            c.move(to: point(82, 88))
            c.addQuadCurve(to: point(76, 116), control: point(77, 100))
            c.addCurve(to: point(212, 116), control1: point(117, 144), control2: point(171, 144))
            c.addQuadCurve(to: point(206, 88), control: point(211, 100))
            c.setLineCap(.round)
            c.setLineWidth(width)
            c.setStrokeColor(A.color(color).cgColor)
            c.strokePath()
        }
        A.round(oval(144, 149, 18, 8), 8, A.color(0xfef3d8), false, A.color(0x82619e))
        A.symbol("pawprint.fill", oval(144, 149, 7, 6), A.color(0x9069ba))
        for x in [112.0, 176] {
            A.symbol("sparkle", oval(x, 148, 4, 5), A.color(0xfff4c6))
        }
    }
    private func sand(_ x: CGFloat, _ amount: CGFloat, clump: Bool) {
        if clump {
            ellipse(oval(x, 125, 8, 2), 0x805730, 0.28)
            ellipse(oval(x - 2, 122, 5.7, 4.2), 0x946040)
            ellipse(oval(x + 4, 123, 3.7, 3.1), 0xad7348)
        }
        guard amount > 0 else { return }
        let w = 9 + 11 * amount
        let h = 1 + 11 * amount
        ellipse(oval(x, 126, w, 3), 0xb9814c, 0.54)
        let mound = CGMutablePath()
        mound.move(to: point(x - w, 126))
        mound.addCurve(
            to: point(x + w, 126), control1: point(x - 6, 126 - 1.35 * h), control2: point(x + 3, 126 - 1.35 * h))
        mound.addQuadCurve(to: point(x - w, 126), control: point(x, 130))
        c.addPath(mound)
        c.setFillColor(A.color(0xf6c37a).cgColor)
        c.fillPath()
        for i in 0..<15 {
            let dx = CGFloat(i * 7 % 15 - 7) / 9
            let y = 125 - h * (1 - dx * dx) * CGFloat((i * 3) % 7) / 7
            ellipse(oval(x + dx * w, y, 1.45, 1), i % 2 == 0 ? 0xffedb7 : 0xcf955a)
        }
    }
    private func flyingSand(_ visit: LitterVisit) {
        let u = visit.progress
        for i in 0..<8 {
            let k = CGFloat(i)
            let t = max(0, min(1, (u - 0.05 * k) * 1.55))
            if t <= 0 || t >= 1 { continue }
            let x = visit.patchX + visit.facing * (-15 + sin(k * 5) * 5 + (11 + k * 0.9) * t)
            let y = 122 - (7 + CGFloat(i * 7 % 11)) * 4 * t * (1 - t) + cos(k * 4) * 4
            ellipse(oval(x, y, 1.8, 1.55), 0x98603a)
            ellipse(oval(x, y - 0.3, 1.55, 1.3), i % 2 == 0 ? 0xffda92 : 0xfff2c8)
        }
    }
    func litter(_ box: DesktopLitter, highlight: Bool) {
        litterBack(highlight)
        guard let visit = box.visit else {
            if box.mound > 0 { sand(144 - box.lastSide * 11, box.mound, clump: false) }
            litterFront()
            return
        }
        sand(visit.patchX, visit.coverage, clump: visit.clump)
        if box.rest.keyboard == nil { litterCat(visit, scale: 0.49) }
        else { litterFront() }
    }
    func litterCat(_ visit: LitterVisit, motion: CatRenderer.WalkerPose? = nil, scale: CGFloat) {
        let pos = visit.feet
        if visit.jumping { litterFront() } else { ellipse(oval(pos.x, 123, 26, 4), 0x743818, 0.22) }
        c.saveGState()

        DesktopPetArt.draw(motion ?? visit.pose(t), feet: pos, scale: scale, in: c)
        c.restoreGState()
        if visit.stage == .bury && !visit.reduced { flyingSand(visit) }
        if !visit.jumping { litterFront() }
        if visit.stage == .inspect {
            for i in [-1.0, 1.0] {
                let y = visit.reduced ? 76 : 76 + sin(t * 7 + i) * 3
                A.symbol("sparkle", oval(pos.x + 38 * i, y, 5, 7), A.color(0xffdc62))
            }
        }
    }
}
