import AppKit

extension WaterArt {
    func dish(_ dish: DesktopDish, selected: Bool) {
        let reduced = dish.rest.pond.reduced
        let progress = reduced ? 1 : ease((dish.now - dish.drop) / 0.42)
        ellipse(oval(132, 237, 42, 5), 0x172c3a, 0.24)
        c.saveGState()
        if selected { c.setShadow(offset: .zero, blur: 6, color: A.accent.cgColor) }
        let base = CGMutablePath()
        base.move(to: point(96, 211))
        base.addQuadCurve(to: point(103, 232), control: point(97, 225))
        base.addCurve(to: point(161, 232), control1: point(111, 240), control2: point(153, 240))
        base.addQuadCurve(to: point(168, 211), control: point(167, 225))
        base.closeSubpath()
        c.saveGState()
        c.addPath(base)
        c.clip()
        fill(oval(132, 224, 36, 13), 0x99f2dc, 0x35aaac, 1)
        line(point(102, 220), point(110, 231), point(104, 229), 0xdbffea, 3.5, 0.65)
        c.restoreGState()
        c.addPath(base)
        c.setStrokeColor(A.color(0x244956).cgColor)
        c.setLineWidth(1.7)
        c.strokePath()
        c.restoreGState()
        let rim = oval(132, 211, 37, 10)
        ellipse(rim, 0xfff3d4)
        ring(rim, 0x275565, 1, 1.7)
        ellipse(oval(132, 211, 31, 6.7), 0xa47758)
        ellipse(oval(132, 213, 28, 4.8), 0xe3b889)
        line(point(107, 207), point(129, 203.5), point(113, 204), 0xffffff, 1.6)
        if let fish = dish.fish {
            let eating = dish.rest.phase == .eating && !dish.satisfied
            let meal = dish.meal
            let remaining = eating ? meal.remaining : 1
            let radius = (17 + 7 * progress) * sqrt(remaining)
            let dip: CGFloat = eating ? meal.beat.dip : 0
            let reach = (1 - remaining) * 10 + dip * 5
            let x = 132 + (dish.dropFrom.x - 132) * (1 - progress) - dish.facing * reach
            let arc = (dish.dropFrom.y - 201) * (1 - progress) - 16 * sin(.pi * progress)
            let y = 201 + 5 * (1 - remaining) + arc + dip * 2
            if radius > 0.5 {
                A.sprite(fish.species, oval(x, y, radius, radius), flip: dish.facing < 0, special: fish.special)
            }
            if eating && meal.crumbs > 0 {
                for i in 0...2 {
                    let age = meal.crumbs
                    let px = 132 + dish.facing * (-18 + age * CGFloat(18 + i * 4))
                    ellipse(oval(px, 198 - sin(.pi * age) * 14 + age * 9, 2.1, 1.6), 0xffb658, 1 - age)
                }
            }
        }
        line(point(101, 216), point(163, 216), point(132, 225), 0xfff1cd, 2.8)
        ellipse(oval(132, 229, 5, 3.6), 0xfff5d6)
        for i in [-1.0, 1.0] {
            ellipse(oval(132 + i * 2.1, 224, 1.55, 1.8), 0xfff5d6)
            ellipse(oval(132 + i * 6, 226, 1.35, 1.65), 0xfff5d6)
            ellipse(oval(132 + i * 17, 226, 1.6, 1.6), 0xfff5d6)
        }
        if dish.satisfied {
            let u = reduced ? 0.4 : ease((dish.now - dish.finish) / 1.25)
            let x = 132 - dish.facing * 41
            A.symbol("heart.fill", oval(x, 153 - u * 17, 10, 10), A.color(0xff647d, 1 - u))
        }
    }
}
