import AppKit

extension WaterArt {
    func scratchBoard(_ visit: ScratchVisit?, hover: Bool) {
        // A concave corrugated insert with a lacquered rim and two cork feet.
        ellipse(oval(103, 142, 54, 5), 0x251c37, 0.23)
        for x in [64.0, 142.0] {
            A.round(oval(x, 137, 9, 5), 3, A.color(0xb47346), false, A.color(0x703c29))
        }
        c.saveGState()
        if hover { c.setShadow(offset: .zero, blur: 4, color: A.accent.cgColor) }
        let shell = CGMutablePath()
        shell.move(to: point(49, 108))
        shell.addLine(to: point(157, 108))
        shell.addQuadCurve(to: point(151, 133), control: point(158, 129))
        shell.addCurve(to: point(55, 133), control1: point(126, 143), control2: point(80, 143))
        shell.addQuadCurve(to: point(49, 108), control: point(48, 129))
        c.addPath(shell)
        c.setLineWidth(1.6)
        c.setFillColor(A.color(0xdb6851).cgColor)
        c.setStrokeColor(A.color(0x773841).cgColor)
        c.drawPath(using: .fillStroke)
        c.restoreGState()
        line(point(54, 126), point(152, 126), point(103, 151), 0xffae74, 2)
        let pad = CGMutablePath()
        pad.move(to: point(49, 107))
        pad.addQuadCurve(to: point(63, 89), control: point(55, 88))
        pad.addQuadCurve(to: point(143, 89), control: point(103, 100))
        pad.addQuadCurve(to: point(157, 107), control: point(151, 88))
        pad.addQuadCurve(to: point(151, 114), control: point(159, 113))
        pad.addQuadCurve(to: point(55, 114), control: point(103, 132))
        pad.addQuadCurve(to: point(49, 107), control: point(47, 113))
        c.saveGState()
        c.addPath(pad)
        c.clip()
        fill(oval(103, 106, 54, 17), 0xffdfa0, 0xf1ad5e, 1)
        for i in -15...15 {
            let x = CGFloat(i) * 3.6
            let a = point(103 + x * 0.80, 88)
            let b = point(103 + x * 1.06, 124)
            line(a, b, point(103 + x, 109), 0x9b5e32, 1.3, 0.72)
            line(point(a.x + 1, a.y), point(b.x + 1, b.y), point(104 + x, 109), 0xffefba, 1)
        }
        for y in [92.0, 97, 102, 107] {
            line(point(49, y), point(157, y), point(103, y + 16), 0x9b5737, 0.8, 0.35)
        }
        c.restoreGState()
        for (w, ink) in [(5.0, 0x85442e), (2.7, 0xffe4a6)] {
            c.addPath(pad)
            c.setLineWidth(w)
            c.setStrokeColor(A.color(ink).cgColor)
            c.strokePath()
        }
        for sign in [-1.0, 1.0] {
            for i in 0..<3 {
                let x = 103 + sign * (18 + CGFloat(i) * 7)
                let y = 130 - (x - 103) * (x - 103) * 0.0035
                ellipse(oval(x, y, 1.5, 1.2), 0xffdc9d)
            }
        }
        let cream = 0xffedc1
        line(point(94, 131), point(112, 131), point(103, 131), cream, 1.5)
        for x in [101.0, 104, 107] { line(point(x - 1, 128), point(x - 1, 134), point(x + 2, 131), cream, 1.3) }
        for y in [128.0, 134] { line(point(98, 131), point(94, y), point(95, y), cream, 2) }
        ellipse(oval(111, 131, 3.5, 3.7), cream)
        ellipse(oval(112, 130, 0.8, 0.8), 0xb6503e)
        if let visit { scratchCat(visit, scale: 0.49) }
    }
    func scratchCat(_ visit: ScratchVisit, motion: CatRenderer.WalkerPose? = nil, scale: CGFloat) {
        let pos = visit.feet
        if !visit.stepping { ellipse(oval(pos.x, pos.y, 28, 4), 0x673b2a, 0.26) }
        c.saveGState()

        DesktopPetArt.draw(motion ?? visit.pose(t), feet: pos, scale: scale, in: c)
        c.restoreGState()
        guard visit.active && !visit.reduced else { return }
        // Emit a few paper curls only while a paw is drawing back.
        let turn = 2 * visit.cycle
        let u = turn.truncatingRemainder(dividingBy: 1)
        let near = Int(turn) % 2 == 0
        let siamese = CatSettings.shared.customPetID == VectorCatSkin.siamese.rawValue
        let painted = CatSettings.shared.customPetID == XiaoheiVector.petID || siamese
        let pawScale = siamese ? scale * SiameseFurniture.padScale : scale
        let tip = XiaoheiStudio.Stroke(visit.cycle * 2 * .pi, near: near)
        let start: CGFloat = painted ? (tip.extent + 8) * pawScale : 29
        let floor: CGFloat = painted ? (near ? 0 : -4 * pawScale) : (near ? 0 : -3)
        let contact = point(pos.x + visit.facing * start, pos.y + floor)
        let pull = painted ? (tip.extent - tip.x) * pawScale : 15 * ease(u)
        for dy in [-1.8, 0.7, 3.2] {
            let y = contact.y + dy
            let x = contact.x + visit.facing * 3
            let end = point(x - visit.facing * pull, y + 1)
            line(point(x, y), end, point(x - visit.facing * 0.4 * pull, y + 1.5), 0x8e492c, 1.25, sin(.pi * u) * 0.85)
        }
        for i in 0..<3 {
            let k = CGFloat(i)
            let x = contact.x + visit.facing * (2 - pull * 0.46 + u * (5 + k * 4))
            let y = contact.y - (7 + k * 4) * 4 * u * (1 - u) + 2 * u
            line(point(x, y), point(x + 3, y - 1), point(x + 1, y - 3), 0x985533, 2.5, 1 - u)
            line(point(x, y), point(x + 3, y - 1), point(x + 1, y - 3), 0xffef9b, 1.3, 1 - u)
        }
    }
}
