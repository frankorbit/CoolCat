import AppKit

/// All distances below are arena units. Mirroring is applied once, before drawing
/// the fighter and its trails, but never to labels or the score.
struct SiameseArenaArt {
    let g: CGContext
    let m: SiameseArena.Moment
    let layout: ArenaArt.Layout
    let facing: CGFloat
    var tabbyEyes: NSColor? = nil
    var dress: SiameseDress? = nil
    private var unit: CGFloat { layout.unit }
    private let ice = 0x52dcff
    private let gold = 0xffb54c

    private func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
        CatRenderer.rgb(hex, max(0, min(1, alpha))).cgColor
    }
    private func local(_ draw: () -> Void) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: layout.center.x, y: layout.center.y)
        g.scaleBy(x: facing * unit, y: unit)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        draw()
    }
    private func gradient(_ colors: [CGColor]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil)!
    }
    private func glow(_ p: CGPoint, _ radius: CGFloat, _ tint: Int, _ amount: CGFloat) {
        guard amount > 0.005, radius > 0 else { return }
        let light = gradient([rgb(tint, amount), rgb(tint, amount * 0.3), rgb(tint, 0)])
        g.drawRadialGradient(light, startCenter: p, startRadius: 0, endCenter: p, endRadius: radius, options: [])
    }
    private func stroke(_ p: CGPath, _ width: CGFloat, _ tint: Int, _ alpha: CGFloat) {
        g.addPath(p)
        g.setLineWidth(width)
        g.setStrokeColor(rgb(tint, alpha))
        g.strokePath()
    }
    private func fill(_ path: CGPath, _ color: Int, _ alpha: CGFloat = 1) {
        g.addPath(path)
        g.setFillColor(rgb(color, alpha))
        g.fillPath()
    }
    private func ellipse(_ p: CGPoint, _ w: CGFloat, _ h: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: p.x - w, y: p.y - h, width: 2 * w, height: 2 * h), transform: nil)
    }

    static func lights(in g: CGContext, layout: ArenaArt.Layout, night t: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: layout.center.x, y: layout.center.y)
        g.scaleBy(x: layout.unit, y: layout.unit)
        func rgb(_ n: Int, _ a: CGFloat) -> CGColor { CatRenderer.rgb(n, a).cgColor }
        func gradient(_ c: [CGColor]) -> CGGradient {
            CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: c as CFArray, locations: nil)!
        }
        let area = CGRect(x: -300, y: -348, width: 600, height: 420)
        let night = gradient([
            rgb(0x050e2d, 0.94 * t), rgb(0x132553, 0.92 * t), rgb(0x2752aa, 0.86 * t), rgb(0x060929, 0.9 * t),
        ])
        g.saveGState()
        g.addPath(CGPath(roundedRect: area, cornerWidth: 22, cornerHeight: 22, transform: nil))
        g.clip()
        let sky = gradient([rgb(0x677ea9, 0.99), rgb(0xc4d7ee, 0.99), rgb(0x9eb2d0, 0.99), rgb(0x42567c, 0.99)])
        g.drawLinearGradient(sky, start: CGPoint(x: 0, y: -348), end: CGPoint(x: 0, y: 72), options: [])
        g.drawLinearGradient(night, start: CGPoint(x: 0, y: -348), end: CGPoint(x: 0, y: 72), options: [])
        for x: CGFloat in [-207, 0, 207] {
            let cone = CGMutablePath()
            cone.move(to: .init(x: x - 8, y: -284))
            cone.addLine(to: .init(x: x + 8, y: -284))
            cone.addLine(to: .init(x: x * 0.66 + 92, y: 21))
            cone.addLine(to: .init(x: x * 0.66 - 92, y: 21))
            g.saveGState()
            g.addPath(cone)
            g.clip()
            g.drawLinearGradient(
                gradient([rgb(0xe3efff, 0.47), rgb(0x98c9ff, 0)]),
                start: CGPoint(x: 0, y: -284), end: CGPoint(x: 0, y: 14), options: [])
            g.restoreGState()
            let lamp = CGPoint(x: x, y: -284)
            g.drawRadialGradient(
                gradient([rgb(0xffffff, 0.8), rgb(0xc4dfff, 0)]),
                startCenter: lamp, startRadius: 0, endCenter: lamp, endRadius: 40, options: [])
            g.setFillColor(rgb(0xf5faff, 1))
            g.fillEllipse(in: .init(x: x - 10, y: -286, width: 20, height: 4))
        }
        g.restoreGState()
    }

    static func stage(in g: CGContext, layout: ArenaArt.Layout, night: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: layout.center.x, y: layout.center.y)
        g.scaleBy(x: layout.unit, y: layout.unit)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        func color(_ hex: Int, _ a: CGFloat = 1) -> CGColor { CatRenderer.rgb(hex, a).cgColor }
        func gradient(_ c: [CGColor]) -> CGGradient {
            CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: c as CFArray, locations: nil)!
        }
        func wash(_ colors: [CGColor], _ start: CGFloat, _ end: CGFloat) {
            g.drawLinearGradient(
                gradient(colors), start: .init(x: 0, y: start), end: .init(x: 0, y: end),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        func line(_ p: [CGPoint], _ w: CGFloat, _ c: CGColor) {
            g.addLines(between: p)
            g.setLineWidth(w)
            g.setStrokeColor(c)
            g.strokePath()
        }
        let box = CGRect(x: -300, y: -348, width: 600, height: 420)
        g.addPath(CGPath(roundedRect: box, cornerWidth: 21, cornerHeight: 21, transform: nil))
        g.clip()
        wash([color(0x43577e), color(0xb4c9e6), color(0x96aed1), color(0x3b4d73)], -348, -50)
        wash([color(0x050c28, night), color(0x2a407e, night), color(0x0c1c47, night)], -348, -50)
        for x: CGFloat in [-218, -70, 94, 223] {
            let lamp = CGPoint(x: x, y: -344)
            g.drawRadialGradient(
                gradient([color(0xfff2de, 0.95), color(0xbcd8ff, 0.24), color(0xa4bdff, 0)]), startCenter: lamp,
                startRadius: 0, endCenter: lamp, endRadius: 85, options: [])
            for i in 0..<8 {
                let r = CGFloat(i) * 6 + 55
                g.saveGState()
                g.addLines(between: [
                    lamp.shifted(-12, 0), lamp.shifted(12, 0), .init(x: x * 0.78 + r, y: -85),
                    .init(x: x * 0.78 - r, y: -85),
                ])
                g.clip()
                wash([color(0xffffff, 0.064), color(0xb9deff, 0)], -345, -85)
                g.restoreGState()
            }
            g.setFillColor(color(0xfffaf3))
            g.fillEllipse(in: .init(x: x - 16, y: -347, width: 32, height: 6))
        }
        let top: [CGPoint] = [
            .init(x: -300, y: -238), .init(x: -104, y: -273), .init(x: 104, y: -273), .init(x: 300, y: -238),
        ]
        let foot = top.map { CGPoint(x: $0.x, y: abs($0.x) > 120 ? -35 : -64) }
        g.saveGState()
        g.addLines(between: top + foot.reversed())
        g.closePath()
        g.clip()
        for i in -46...46 {
            let x = CGFloat(i) * 16
            for dx: CGFloat in [-300, 300] {
                g.move(to: .init(x: x, y: -300))
                g.addLine(to: .init(x: x + dx, y: 0))
            }
        }
        g.setStrokeColor(color(0x14254b, 0.16 + night * 0.12))
        g.setLineWidth(1.25)
        g.strokePath()
        let lower = foot.map { $0.shifted(0, -66) }
        line(lower.map { $0.shifted(0, 38) }, 74, color(0x121e42, 0.57))
        line(lower, 4, color(0xc1dcff, 0.35))
        g.restoreGState()
        for pts in [top, top.map { $0.shifted(0, 82) }, foot] {
            line(pts, 6, color(0x192844, 0.81))
            line(pts.map { $0.shifted(0, -2.7) }, 1.4, color(0xc5dcff, 0.72))
        }
        g.saveGState()
        g.addLines(between: foot + [CGPoint(x: 300, y: 75), CGPoint(x: -300, y: 75)])
        g.clip()
        wash([color(0x223457), color(0x576f9b), color(0x293853)], -65, 60)
        wash([color(0x0d1740, night), color(0x243575, night)], -65, 60)
        g.saveGState()
        g.scaleBy(x: 1, y: 0.19)
        for x: CGFloat in [-154, 110] {
            let p = CGPoint(x: x, y: -37)
            g.drawRadialGradient(
                gradient([color(0xb8dcff, 0.31), color(0x93bbff, 0)]), startCenter: p, startRadius: 0, endCenter: p,
                endRadius: 182, options: [])
        }
        g.restoreGState()
        g.setStrokeColor(color(0xaccaff, 0.29))
        g.setLineWidth(5)
        g.strokeEllipse(in: .init(x: -265, y: -44, width: 530, height: 85))
        for i in 0..<130 {
            let p = CGPoint(x: SplitMix.hash(i, 44) * 600 - 300, y: SplitMix.hash(i, 68) * 105 - 61)
            line([p, p.shifted(8 + SplitMix.hash(i, 23) * 52, 0)], 0.65, color(0xc3d9ff, 0.12))
        }
        g.restoreGState()
        for i in top.indices {
            let dx: CGFloat = i == 0 ? 9 : (i == 3 ? -9 : 0)
            let a = top[i].shifted(dx, 0)
            let b = foot[i].shifted(dx, 0)
            line([a, b], 13, color(0x152441))
            line([a.shifted(-3, 0), b.shifted(-3, 0)], 2, color(0x7b9ac5, 0.56))
            if dx != 0 {
                let box = CGRect(x: a.x - 15, y: -175, width: 30, height: 93)
                g.saveGState()
                g.addPath(CGPath(roundedRect: box, cornerWidth: 7, cornerHeight: 7, transform: nil))
                g.clip()
                let cols = dx > 0 ? [0x862241, 0xff5b63, 0xa41d3c] : [0x1237aa, 0x359aff, 0x1038c2]
                g.drawLinearGradient(
                    gradient(cols.map { color($0) }), start: .init(x: box.minX, y: 0), end: .init(x: box.maxX, y: 0),
                    options: [])
                g.restoreGState()
            }
        }
        let rail: [CGPoint] = [
            .init(x: -300, y: 22), .init(x: -177, y: 49), .init(x: 177, y: 49), .init(x: 300, y: 22),
        ]
        g.addLines(between: rail + [CGPoint(x: 300, y: 75), CGPoint(x: -300, y: 75)])
        g.clip()
        wash([color(0x354e7e), color(0x182644)], 35, 72)
        for i in -23...23 {
            let p = CGPoint(x: CGFloat(i) * 15, y: 20)
            for dx: CGFloat in [-55, 55] { line([p, p.shifted(dx, 55)], 1.3, color(0x081632, 0.86)) }
        }
        line(rail, 14, color(0x121d39))
        line(rail, 2.2, color(0xabc9f4))
        for p in rail.dropFirst().dropLast() { line([p, p.shifted(0, 35)], 16, color(0x0e1935)) }
    }

    private func star(_ p: CGPoint, _ size: CGFloat, _ intensity: CGFloat, _ tint: Int) {
        guard intensity > 0.02 else { return }
        let s = CGMutablePath()
        s.move(to: p.shifted(0, -size))
        for v in [p.shifted(size * 0.78, 0), p.shifted(0, size), p.shifted(-size * 0.78, 0), p.shifted(0, -size)] {
            s.addQuadCurve(to: v, control: p)
        }
        glow(p, size * 1.9, tint, 0.64 * intensity)
        stroke(s, max(0.45, size * 0.09), tint, intensity)
        g.addPath(s)
        g.setFillColor(rgb(0xfffdf3, intensity))
        g.fillPath()
    }

    // A tapered ribbon along a cubic. Compute width in the curve's normal,
    // so an almost vertical slash has the same edge as a horizontal one.
    private func ribbon(
        _ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ width: CGFloat, _ alpha: CGFloat, tint: Int? = nil
    ) {
        guard alpha > 0.01 else { return }
        var left = [CGPoint]()
        var right = [CGPoint]()
        for i in 0...32 {
            let t = CGFloat(i) / 32
            let s = 1 - t
            func point(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                a * s * s * s + 3 * b * s * s * t + 3 * c * s * t * t + d * t * t * t
            }
            let p = CGPoint(x: point(a.x, b.x, c.x, d.x), y: point(a.y, b.y, c.y, d.y))
            let dx = (b.x - a.x) * s * s + 2 * (c.x - b.x) * s * t + (d.x - c.x) * t * t
            let dy = (b.y - a.y) * s * s + 2 * (c.y - b.y) * s * t + (d.y - c.y) * t * t
            let w = 0.5 * width * sin(t * .pi) / max(0.001, hypot(dx, dy))
            left.append(p.shifted(-w * dy, w * dx))
            right.append(p.shifted(w * dy, -w * dx))
        }
        let path = CGMutablePath()
        path.addLines(between: left + right.reversed())
        path.closeSubpath()
        g.saveGState()
        let color = tint ?? ice
        g.setShadow(offset: .zero, blur: unit * 12, color: rgb(color, alpha))
        stroke(path, width * 0.69, color, 0.22 * alpha)
        stroke(path, width * 0.25, color, 0.8 * alpha)
        fill(path, 0xfaffff, alpha)
        g.restoreGState()
    }

    private func echo(_ pose: SiameseArena.Moment.Pose, _ alpha: CGFloat) {
        guard alpha > 0.02 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: pose.x, y: pose.y)
        g.scaleBy(x: -pose.scale, y: pose.scale)
        g.translateBy(x: 0, y: -470)
        let area = CGRect(x: -540, y: -230, width: 1080, height: 980)
        g.clip(to: area)
        g.setAlpha(alpha)
        g.setShadow(offset: .zero, blur: 9 * unit, color: rgb(ice, 1))
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        g.setShadow(offset: .zero, blur: 1 * unit, color: rgb(0xffffff, 1))
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        pose.rig.drawLive(in: g)
        g.setBlendMode(.sourceAtop)
        g.setFillColor(rgb(0x479fff, 0.5))
        g.fill(area)
        g.endTransparencyLayer()
        g.endTransparencyLayer()
    }

    func behind() {
        local {
            let p = m.pose
            if m.move == .dodge {
                let a = m.bump(-0.77, -0.28, 0.24, 0.82)
                var f = SiameseActionFrame(action: .stalk, time: CGFloat(m.time))
                f.creep()
                f.offset = 0
                f.front = .init(-102, 395, -178, 443, -217, 455)
                f.farFront = .init(-46, 397, -98, 433, -136, 451)
                f.rear = .init(110, 358, 202, 407, 237, 455)
                f.tail(1, .init(x: 220, y: 354), .init(x: 338, y: 253), .init(x: 296, y: 173))
                echo(.init(rig: f, x: -100, y: 0, scale: 0.34), 0.63 * a)
                let end = p.point(p.rig.hip)
                ribbon(.init(x: -256, y: -4), .init(x: -280, y: -134), end.shifted(150, 67), end, 5, a)
                ribbon(.init(x: -229, y: -18), .init(x: -276, y: -112), end.shifted(178, 32), end, 1.4, a)
            }
            if m.move == .moon {
                for i in 0..<4 {
                    let start = p.point(p.rig.hip).shifted(29, CGFloat(i) * 29 - 41)
                    ribbon(
                        start.shifted(-220, 7), start.shifted(-166, -12), start.shifted(-42, -7), start, 2.4,
                        m.bump(-0.64, -0.2, 0.12, 0.57))
                }
            }
            if m.move == .finale { starNight(p) }
            let shadow = max(0, 1 + p.y / 190)
            fill(ellipse(.init(x: p.x, y: -3), 42 + 61 * m.focus, 8), 0x0d0d28, shadow * 0.36)
        }
    }

    private func starNight(_ p: SiameseArena.Moment.Pose) {
        let a = m.night
        for i in 0..<104 {
            let s = SplitMix.hash(i, 72)
            let x = SplitMix.hash(i, 34) * 550 - 275
            let y = SplitMix.hash(i, 95) * 318 - 275 - 28 * m.age * s
            let flicker = 0.56 + 0.43 * sin(CGFloat(m.time) * 6 + CGFloat(i))
            star(.init(x: x, y: y), 1 + 9 * pow(s, 4), a * flicker, i % 4 == 0 ? ice : gold)
        }
        // Sample the outbound and diving frames only after the real cat passes.
        let arc = m.bump(-0.82, -0.29, 0.15, 0.51)
        let drift = max(0, m.age) * 23
        ribbon(
            .init(x: -222, y: -39), .init(x: -245, y: -230), .init(x: 119, y: -341), .init(x: 108, y: -149), 2.3, arc)
        ribbon(
            .init(x: -200, y: -89), .init(x: -186, y: -224), .init(x: 206, y: -306), .init(x: 67, y: -82), 3.5,
            arc * 0.66)
        for (i, phase) in [0.59, 0.34].enumerated() {
            var echoPose = SiameseArena.Moment(cue: m.cue, time: m.cue.hit - Double(m.wind) * phase).pose
            echoPose.scale = 0.228
            echoPose.x += (i == 0 ? 8 : 69) + drift
            echoPose.y -= (i == 0 ? 55 : 75) + drift
            let start = -CGFloat(phase)
            echo(echoPose, 0.91 * m.bump(start, start + 0.2, 0.17, 0.5))
        }
        guard m.age >= 0 else { return }
        let feet = p.point(p.rig.farFront.toe)
        let center = CGPoint(x: (p.paw.x + feet.x) * 0.5, y: -1)
        let pulse = 1 - m.ease(0.26, 0.99, m.age)
        glow(center, 96, 0x358aff, pulse * 0.68)
        for i in 0..<4 {
            let t = m.age - CGFloat(i) * 0.055
            guard t > 0 else { continue }
            let r = (242 - CGFloat(i) * 41) * (1 - exp(-12 * t))
            let x = center.x * (1 - r / 244)
            let path = ellipse(.init(x: x, y: -3), r, r * 0.181)
            let power = (1 - m.ease(0.19, 0.73, t)) * a
            g.saveGState()
            g.setShadow(offset: .zero, blur: 14 * unit, color: rgb(0x228aff, power))
            stroke(path, 13, 0x156dff, 0.46 * power)
            stroke(path, 5, 0x52d3ff, 0.57 * power)
            stroke(path, 1.6, 0xffffff, power)
            g.restoreGState()
            for j in 0..<9 {
                let angle = CGFloat(j) * 0.698 + CGFloat(i) * 2.3 + t * 1.8
                let pos = CGPoint(x: x + r * cos(angle), y: -3 + 0.181 * r * sin(angle))
                star(pos, 3 + 8 * SplitMix.hash(j, i), power, j % 3 == 0 ? gold : ice)
            }
        }
        for i in 0..<43 {
            let t = m.age * 1.52 - SplitMix.hash(i, 14) * 0.21
            guard t > 0 && t < 1 else { continue }
            let dx = (48 + 185 * SplitMix.hash(i, 21)) * t * (i % 2 == 1 ? 1 : -1)
            let dy = -sin(t * .pi) * SplitMix.hash(i, 8) * 108
            star(center.shifted(dx, dy), 2 + 6 * SplitMix.hash(i, 37), 1 - t, i % 2 == 0 ? gold : ice)
        }
    }

    func defender() {
        if let tabbyEyes { local { tabby(eyes: tabbyEyes) } }
    }
    func fighter() {
        defender()
        local {
            let p = m.pose
            g.saveGState()
            g.translateBy(x: p.x, y: p.y)
            g.scaleBy(x: -p.scale, y: p.scale)
            g.translateBy(x: 0, y: -470)
            g.setShadow(offset: .zero, blur: 3 * unit, color: rgb(0xffebc6, 0.84 * m.focus))
            g.beginTransparencyLayer(auxiliaryInfo: nil)
            var response = SiameseResponse()
            dress?.side(&response)
            p.rig.drawLive(in: g, response: response)
            g.endTransparencyLayer()
            g.restoreGState()
            switch m.move {
            case .dodge:
                let a = m.bump(-0.25, 0, 0.12, 0.52)
                ribbon(
                    .init(x: 80, y: -2), .init(x: 11, y: 5), .init(x: -12, y: -15), .init(x: 26, y: -65), 5, a,
                    tint: 0xffda9a)
            case .claws:
                let paw = p.point(p.rig.farFront.toe)
                for i in 0..<3 {
                    let t = m.u - CGFloat(i) * 0.093
                    let a = m.ease(-0.52, -0.18, t) * (1 - m.ease(0.095, 0.44, t))
                    let start = paw.shifted(-34, CGFloat(i) * 21 + 5)
                    let end = paw.shifted(54 + 13 * m.ease(-0.28, 0.18, t) - CGFloat(i) * 6, CGFloat(i) * 24 + 2)
                    ribbon(start, start.shifted(41, -12), end.shifted(6, -53), end, 7.6, a)
                    ribbon(
                        start.shifted(16, 4), start.shifted(58, -21), end.shifted(6, -25), end.shifted(-24, 13), 1.5, a)
                }
                star(paw, 5, m.bump(-0.32, -0.1, 0.19, 0.4), ice)
                if m.age >= 0 { impact(m.contact, 23) }
                sparks(p.point(p.rig.rear.toe), -1, m.bump(-0.5, -0.19, 0.08, 0.48))
            case .moon:
                let a = m.bump(-0.32, -0.065, 0.14, 0.42)
                let tip = p.point(p.rig.farFront.toe)
                let c = tip.shifted(22 + 15 * m.ease(-0.42, 0.32, m.u), 9)
                ribbon(c.shifted(-83, -121), c.shifted(44, -118), c.shifted(63, 89), c.shifted(-172, 91), 19, a)
                ribbon(c.shifted(-26, -90), c.shifted(14, -58), c.shifted(42, 65), c.shifted(-140, 81), 3, a)
                for i in 0..<17 {
                    let angle = CGFloat(i) * 0.147 + 0.53 - m.age
                    let r = 63 + 42 * SplitMix.hash(i, 72)
                    let pos = c.shifted(cos(angle) * r - 99, sin(angle) * r - 8)
                    star(pos, 1 + 8 * SplitMix.hash(i, 11), a, i % 3 == 0 ? ice : gold)
                }
                if m.age >= 0 { star(m.contact, 13, a, gold) }
            case .counter:
                let a = m.bump(-0.32, -0.01, 0.12, 0.42)
                let start = p.point(p.rig.farFront.toe)
                let end = m.age > 0 ? m.contact : p.paw.shifted(9, 5)
                ribbon(start.shifted(-36, -4), start.shifted(65, 9), end.shifted(34, 97), end, 6.5, a)
                ribbon(start.shifted(30, -1), start.shifted(75, 4), end.shifted(18, 72), end.shifted(-3, 25), 2, a)
                if m.age >= 0 { impact(m.contact, 36) }
            case .finale:
                if m.age >= 0 {
                    let a = 1 - m.ease(0.13, 0.48, m.age)
                    sparks(p.paw, -1, a)
                    sparks(p.point(p.rig.farFront.toe), 1, a)
                }
            }
        }
    }

    private func impact(_ p: CGPoint, _ r: CGFloat) {
        let a = 1 - m.ease(0.055, 0.215, m.age)
        let size = r * (0.92 + 0.12 * sin(m.age * 27))
        glow(p, size * 1.24, gold, a * 0.96)
        g.saveGState()
        g.translateBy(x: p.x, y: p.y)
        g.rotate(by: 0.65 + m.age)
        g.scaleBy(x: 1.5, y: 0.84)
        star(.zero, size * 0.59, a, gold)
        g.restoreGState()
        g.saveGState()
        g.translateBy(x: p.x, y: p.y)
        g.scaleBy(x: 1.18, y: 1.24)
        star(.zero, size, a, 0xffc225)
        g.restoreGState()
        for i in 0..<5 {
            let t = CGFloat(i) * 2.4 + 1
            star(p.shifted(cos(t) * size * 1.12, sin(t) * size), size * 0.14, a, gold)
        }
    }
    private func sparks(_ p: CGPoint, _ side: CGFloat, _ a: CGFloat) {
        guard a > 0 else { return }
        let origin = p.shifted(6 * side, 5)
        glow(origin, 36, gold, a)
        for (x, y) in [(76, 4), (43, 18), (68, 50), (16, 25), (9, 12)] {
            let dx = CGFloat(x) * side
            let dy = -CGFloat(y)
            ribbon(
                origin, origin.shifted(dx * 0.15, 0), origin.shifted(dx * 0.35, dy * 0.38), origin.shifted(dx, dy), 4,
                a, tint: gold)
        }
        star(origin, 13, a, gold)
    }

    private func standardCaption(icon: CGImage? = nil) {
        let ultimate = m.move == .finale
        let title = (ultimate ? "终极技 · " : "") + (m.cue.clip?.title ?? m.move.rawValue)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let font = NSFont.systemFont(ofSize: 16 * unit, weight: .heavy)
        let text = NSAttributedString(
            string: title,
            attributes: [
                .font: font, .foregroundColor: NSColor.white,
                .paragraphStyle: style,
            ])
        let size = text.size()
        let w = min(size.width, 184 * unit) + 35 * unit
        let box = CGRect(x: layout.center.x - facing * 164 * unit - w / 2, y: 76 * unit, width: w, height: 30 * unit)
        let pill = CGPath(roundedRect: box, cornerWidth: 15 * unit, cornerHeight: 15 * unit, transform: nil)
        g.saveGState()
        defer { g.restoreGState() }
        g.setAlpha(m.visible)
        g.setFillColor(rgb(0x0b1a38, 0.94))
        g.addPath(pill)
        g.fillPath()
        stroke(pill, 1.1 * unit, ultimate ? gold : ice, 0.94)
        if let icon {
            g.saveGState()
            g.translateBy(x: box.minX + 12 * unit, y: box.midY)
            g.scaleBy(x: unit, y: -unit)
            g.draw(icon, in: CGRect(x: -8, y: -8, width: 16, height: 16))
            g.restoreGState()
        } else {
            star(CGPoint(x: box.minX + 12 * unit, y: box.midY), 5 * unit, 1, ultimate ? gold : ice)
        }
        text.draw(
            in: CGRect(
                x: box.minX + 20.5 * unit, y: box.midY - size.height / 2,
                width: w - 34 * unit, height: size.height + unit))
    }

    func caption(icon: CGImage? = nil) {
        guard m.cue.closeUp else {
            standardCaption(icon: icon)
            return
        }
        let title = (m.move == .finale ? "终极技 · " : "") + (m.cue.clip?.title ?? m.move.rawValue)
        let font = NSFont.systemFont(ofSize: 25 * unit, weight: .heavy)
        let text = NSAttributedString(
            string: title, attributes: [.font: font, .foregroundColor: CatRenderer.rgb(0xfff8e6)])
        let size = text.size()
        let badge: CGFloat = icon == nil ? 0 : 30 * unit
        let w = min(540 * unit, size.width + 42 * unit + badge)
        let box = CGRect(x: layout.center.x - 287 * unit, y: 12 * unit, width: w, height: 49 * unit)
        let pill = CGPath(roundedRect: box, cornerWidth: 21 * unit, cornerHeight: 21 * unit, transform: nil)
        g.saveGState()
        defer { g.restoreGState() }
        g.setAlpha(m.visible)
        fill(pill, 0x0c1432, 0.94)
        stroke(pill, 1.4 * unit, 0xe4efff, 0.7)
        if let icon {
            g.saveGState()
            g.translateBy(x: box.minX + 29 * unit, y: box.midY)
            g.scaleBy(x: unit, y: -unit)
            g.draw(icon, in: CGRect(x: -12, y: -12, width: 24, height: 24))
            g.restoreGState()
        }
        text.draw(
            in: CGRect(
                x: box.minX + 21 * unit + badge, y: box.midY - size.height / 2, width: w - 41 * unit - badge,
                height: size.height + unit))
    }
}

// Close-up reaction rig for the plain orange-and-white coat. All joints are
// in the same coordinate space as the attacker's paw, even on the right side.
extension SiameseArenaArt {
    fileprivate func tabby(eyes: NSColor) {
        let a = m.focus
        let r = m.recoil
        let lift = m.flight * 250
        let zoom = 0.65 + 0.35 * a
        let idle = m.move == .finale && m.age > 0 ? CGFloat(195) : 105
        func mix(_ p: CGPoint, _ q: CGPoint, _ u: CGFloat) -> CGPoint {
            p.shifted((q.x - p.x) * u, (q.y - p.y) * u)
        }
        func at(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            mix(.init(x: idle + dx, y: dy), .init(x: x, y: y - lift), a)
        }
        var head: CGPoint
        var chest: CGPoint
        var hip: CGPoint
        var near: CGPoint
        var far: CGPoint
        var back: CGPoint
        var other: CGPoint
        var tilt: CGFloat = 0
        switch m.move {
        case .dodge:
            let v = m.swat
            head = at(151 - 39 * v, -119 + 15 * v, -35, -69)
            chest = at(164 - 26 * v, -68, -20, -42)
            hip = at(209, -52, 25, -39)
            near = at(133 - 92 * v, -14 - 22 * v, -14, -9)
            far = at(115, -13, -32, -8)
            back = at(220, -12, 28, -8)
            other = at(184, -12, 9, -9)
            tilt = -0.21 * v
        case .claws:
            head = at(182 + 24 * r, -122 - 6 * r, -35, -69)
            chest = at(164 + 22 * r, -80, -20, -42)
            hip = at(151 + 14 * r, -49, 25, -39)
            near = at(156 + 27 * r, -67 - 22 * r, -14, -9)
            far = at(125 + 12 * r, -92 - 12 * r, -32, -8)
            back = at(136 + 10 * r, -12, 28, -8)
            other = at(99 + 16 * r, -12, 9, -9)
            tilt = 0.28 + 0.21 * r
        case .moon:
            head = at(184 + 22 * r, -124, -35, -69)
            chest = at(184 + 17 * r, -79, -20, -42)
            hip = at(197 + 13 * r, -43, 25, -39)
            near = at(185 + 17 * r, -63 - 14 * r, -14, -9)
            far = at(145 + 20 * r, -76 - 19 * r, -32, -8)
            back = at(209 + 13 * r, -12, 28, -8)
            other = at(153 + 13 * r, -12, 9, -9)
            tilt = 0.17 + 0.26 * r
        case .counter:
            head = at(146 + 26 * r, -152 - 8 * r, -35, -69)
            chest = at(145 + 22 * r, -97, -20, -42)
            hip = at(183 + 11 * r, -51, 25, -39)
            let approach = m.bump(-0.81, -0.08, 0.12, 0.78)
            near = mix(at(130 + 37 * r, -19 - 74 * r, -14, -9), m.contact.shifted(11 + 35 * r, 3 - 13 * r), approach)
            far = at(122 + 20 * r, -43 - 60 * m.swat, -32, -8)
            back = at(209 + 9 * r, -12, 28, -8)
            other = at(149 + 7 * r, -19 - 21 * r, 9, -9)
            tilt = 0.18 + 0.21 * r
        case .finale:
            head = at(151 + 37 * r, -119, -35, -69)
            chest = at(163 + 25 * r, -75, -20, -42)
            hip = at(194 + 7 * r, -43, 25, -39)
            near = at(149 + 41 * r, -17 - 57 * r, -14, -9)
            far = at(121 + 9 * r, -16 - 67 * r, -32, -8)
            back = at(201 - 17 * r, -13 - 6 * r, 28, -8)
            other = at(165 - 31 * r, -12 - 21 * r, 9, -9)
            tilt = 0.36 * r
        }
        let shadow = CGPoint(x: (back.x + other.x) / 2, y: -4)
        fill(ellipse(shadow, 79 * zoom, 7), 0x0a1026, 0.33 - lift * 0.003)
        let tail = CGMutablePath()
        tail.move(to: hip)
        let end = hip.shifted(min(269 - hip.x, 59 * zoom), (-52 + 13 * sin(CGFloat(m.time) * 11)) * zoom)
        tail.addCurve(to: end, control1: hip.shifted(48 * zoom, 24 * zoom), control2: end.shifted(30 * zoom, 40 * zoom))
        stroke(tail, 19 * zoom, 0x733931, 1)
        stroke(tail, 17 * zoom, 0xf4bd80, 1)
        g.saveGState()
        g.setLineDash(phase: 6, lengths: [5 * zoom, 14 * zoom])
        g.setLineCap(.butt)
        stroke(tail, 16 * zoom, 0xc47c49, 0.78)
        g.restoreGState()
        func coat(_ path: CGPath, _ dark: Bool = false) {
            stroke(path, 1.7, 0x793e32, 0.87)
            g.saveGState()
            g.addPath(path)
            g.clip()
            let rect = path.boundingBoxOfPath
            let colors = dark ? [0xe6af71, 0xb36a3e] : [0xffe7b6, 0xf3b577, 0xbf6f41]
            g.drawLinearGradient(
                gradient(colors.map { rgb($0) }), start: .init(x: rect.minX, y: rect.minY),
                end: .init(x: rect.midX, y: rect.maxY), options: [.drawsAfterEndLocation])
            stroke(path, 4, 0xffe7b6, 0.53)
            g.restoreGState()
        }
        func leg(_ root: CGPoint, _ toe: CGPoint, _ rear: Bool, _ dark: Bool, _ pads: Bool) {
            let radius: CGFloat = (rear ? 23 : 16) * zoom
            let limb = LimbSpan(root, radius, toe, 11 * zoom, bend: rear ? 0.23 : 0.12)
            coat(limb.path, dark)
            g.saveGState()
            g.addPath(limb.path)
            g.clip()
            let axis = atan2(toe.y - root.y, toe.x - root.x)
            for t: CGFloat in [0.32, 0.52] {
                let v = mix(root, toe, t)
                let b = v.shifted(sin(axis) * radius, -cos(axis) * radius)
                fill(LimbSpan(b, 4 * zoom, v, 0.15, bend: 0.16).path, 0xb76233, 0.42)
            }
            glow(root, radius * 1.5, 0xffdfb3, 0.65)
            g.restoreGState()
            let paw = ellipse(toe, 13 * zoom, 12 * zoom)
            stroke(paw, 1.4, 0x904d3c, 0.77)
            fill(paw, dark ? 0xede1dd : 0xfff8e9)
            if pads {
                fill(ellipse(toe.shifted(0, 3 * zoom), 5 * zoom, 4.5 * zoom), 0xf3988f)
                for i in -1...1 {
                    fill(
                        ellipse(
                            toe.shifted(CGFloat(i) * 5.6 * zoom, CGFloat(abs(i) * 2 - 6) * zoom), 2.1 * zoom, 2.6 * zoom
                        ), 0xffaaa0)
                }
            } else {
                for x: CGFloat in [-6, 0] {
                    let line = CGMutablePath()
                    let tip = toe.shifted(x * zoom, 11 * zoom)
                    line.move(to: tip)
                    line.addQuadCurve(to: tip.shifted(1, -7 * zoom), control: tip.shifted(-1, -5 * zoom))
                    stroke(line, 1, 0xb68372, 0.6)
                }
            }
        }
        leg(hip.shifted(-10, 0), other, true, true, m.flight > 0.08)
        leg(chest, far, false, true, m.move == .claws || m.flight > 0.06)
        let body = LimbSpan(chest, 31 * zoom, hip, 34 * zoom, bend: 0.14)
        coat(body.path)
        g.saveGState()
        g.addPath(body.path)
        g.clip()
        for i in 0..<4 {
            let p = mix(chest, hip, 0.26 + CGFloat(i) * 0.22)
            let angle = atan2(hip.y - chest.y, hip.x - chest.x)
            let normal = CGPoint(x: sin(angle), y: -cos(angle))
            let base = p.shifted(normal.x * 36 * zoom, normal.y * 36 * zoom)
            fill(
                LimbSpan(base, 6 * zoom, p.shifted(normal.x * 11 * zoom, normal.y * 11 * zoom), 0.35, bend: 0.25).path,
                0xad5b31, 0.53)
        }
        g.restoreGState()
        leg(hip, back, true, false, false)
        let bib = LimbSpan(
            head.shifted(2 * zoom, 19 * zoom), 23 * zoom, hip.shifted(-11 * zoom, 8 * zoom), 21 * zoom, bend: -0.19)
        g.saveGState()
        g.addPath(bib.path)
        g.clip()
        g.drawLinearGradient(
            gradient([rgb(0xb67860), rgb(0xffefdc), rgb(0xfffbee), rgb(0xead0be)]),
            start: head.shifted(0, 17 * zoom), end: hip.shifted(0, 34 * zoom),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        g.restoreGState()
        leg(chest.shifted(6 * zoom, 0), near, false, false, m.move == .counter || m.move == .dodge || m.flight > 0.065)
        g.saveGState()
        g.translateBy(x: head.x, y: head.y)
        if m.move != .dodge {
            let pop = m.bump(-0.04, 0.05, 0.24, 0.66)
            for i in 0..<3 {
                let angle = CGFloat(i) * 0.43 - 1.18
                let point = CGPoint(x: cos(angle) * 69, y: sin(angle) * 69 - 17)
                fill(LimbSpan(point, 4, point.shifted(-18 * cos(angle), -18 * sin(angle)), 0.45).path, gold, pop)
            }
        }
        g.rotate(by: tilt * a)
        g.scaleBy(x: zoom, y: zoom)
        for side: CGFloat in [-1, 1] {
            let ear = CGMutablePath()
            ear.move(to: .init(x: side * 40, y: -6))
            ear.addQuadCurve(to: .init(x: side * 33, y: -58), control: .init(x: side * 44, y: -44))
            ear.addQuadCurve(to: .init(x: side * 7, y: -28), control: .init(x: side * 24, y: -57))
            ear.closeSubpath()
            coat(ear)
            fill(LimbSpan(.init(x: side * 30, y: -48), 0.6, .init(x: side * 27, y: -27), 8).path, 0xee9d81)
        }
        let face = ellipse(.zero, 45, 37)
        coat(face)
        for x: CGFloat in [-13, -2, 9] {
            fill(LimbSpan(.init(x: x, y: -34), 3, .init(x: x - 3, y: -18), 0.4).path, 0xba6437, 0.68)
        }
        for y: CGFloat in [1, 11] {
            fill(LimbSpan(.init(x: 40, y: y - 4), 3, .init(x: 22, y: y + 4), 0.3).path, 0xaf532c, 0.55)
        }
        fill(ellipse(.init(x: -10, y: 18), 31, 18), 0xfff5e7)
        fill(LimbSpan(.init(x: -12, y: -17), 1.8, .init(x: -12, y: 14), 13).path, 0xfff5e7)
        for x: CGFloat in [-27, 4] {
            let eye = CGPoint(x: x, y: -3)
            if m.move == .claws && m.bump(-0.12, 0, 0.52, 0.89) > 0.55 {
                let closed = CGMutablePath()
                closed.move(to: eye.shifted(-9, 3))
                closed.addQuadCurve(to: eye.shifted(9, 3), control: eye.shifted(0, -6))
                stroke(closed, 3, 0x39202a, 1)
            } else {
                let white = ellipse(eye, 12, 14)
                stroke(white, 1.6, 0x633426, 1)
                fill(white, 0xfffbed)
                g.setFillColor(eyes.cgColor)
                g.addPath(ellipse(eye.shifted(-2, 0), 9.6, 13))
                g.fillPath()
                let pupil = eye.shifted(-5, m.move == .dodge ? 2 : -2)
                fill(ellipse(pupil, 5.2, 9), 0x261e25)
                fill(ellipse(pupil.shifted(-2, -4), 2.8, 3.3), 0xffffff)
                if m.move == .dodge {
                    let brow = CGMutablePath()
                    brow.move(to: eye.shifted(-11, x < 0 ? -17 : -8))
                    brow.addLine(to: eye.shifted(11, x < 0 ? -8 : -17))
                    stroke(brow, 2.5, 0x60322c, 1)
                }
            }
        }
        fill(ellipse(.init(x: -12, y: 9), 4, 2.6), 0xb9685f)
        fill(ellipse(.init(x: -12, y: 17), 4.7, 3 + 4 * a), 0x58282b)
        fill(ellipse(.init(x: -12, y: 19 + 2 * a), 3.5, 2.4), 0xf48580)
        for side: CGFloat in [-1, 1] {
            for i in 0...2 {
                let line = CGMutablePath()
                let p = CGPoint(x: side * 22 - 9, y: CGFloat(i) * 4 + 10)
                line.move(to: p)
                line.addQuadCurve(to: p.shifted(side * 28, CGFloat(i) * 6 - 6), control: p.shifted(side * 17, -3))
                stroke(line, 0.85, 0xfff4de, 0.88)
            }
        }
        g.restoreGState()
    }
}
