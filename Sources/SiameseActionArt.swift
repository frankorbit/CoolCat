import CoreGraphics
import Foundation

extension SiameseActionFrame {
    static let stage = CGSize(width: 900, height: 760)
    var transform: CGAffineTransform {
        let pivot: CGFloat = 287
        return CGAffineTransform(translationX: offset, y: 470 - size * (470 - pivot) - height)
            .rotated(by: rotation).scaledBy(x: size, y: size).translatedBy(x: 0, y: -pivot)
    }
    /// The desktop supplies its own window edge, sign, file and cursor.
    func drawLive(in g: CGContext, response: SiameseResponse = .init()) {
        g.saveGState()
        defer { g.restoreGState() }
        g.setLineCap(.round)
        g.setLineJoin(.round)
        let art = SiameseActionArt(g: g, f: self, skin: response.skin)
        g.saveGState()
        g.concatenate(transform)
        if supportWeight > 0 {
            var joined = pose
            joined.walkCurl = supportWeight
            joined.siameseGait = true
            joined.supportWeight = supportWeight
            let detail = SiameseRunArt.JumpDetail(pitch: pitch, curl: tail2, shadow: supportWeight)
            let shared = SiameseRunArt(g: g, time: supportClock, p: joined, jump: detail, response: response)
            // Align the two vector styles on identical bones, switching
            // only the lighting and silhouette while the cat is at rest.
            let v = min(1, supportWeight * 2)
            g.mixSiameseInk(v, first: {
                art.cat(showSign: false, response: response)
            }, second: { shared.draw() })
        } else {
            art.cat(showSign: false, response: response)
        }
        g.restoreGState()
        if action == .butterfly {
            g.setAlpha(1 - supportWeight)
            g.beginTransparencyLayer(auxiliaryInfo: nil)
            art.butterfly()
            g.endTransparencyLayer()
        }
    }

    func draw(in g: CGContext, bounds: CGRect) {
        let unit = min(bounds.width / Self.stage.width, bounds.height / Self.stage.height)
        g.saveGState()
        defer { g.restoreGState() }
        g.clip(to: bounds)
        g.translateBy(x: bounds.midX, y: bounds.maxY - 560 * unit)
        g.scaleBy(x: unit, y: unit)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        SiameseActionArt(g: g, f: self).draw()
    }
}

private struct SiameseActionArt: SiameseInk {
    let g: CGContext
    let f: SiameseActionFrame
    var skin: VectorCatSkin = .siamese

    func draw() {
        if f.action == .climb {
            box(-142, -177, 52, 708, 9, [0xeac79d, 0xfff8e2, 0xc59467])
            stroke(path(-103, -166).line(-103, 521), 0xffefcf, 6)
            g.saveGState()
            g.clip(to: CGRect(x: -142, y: -177, width: 52, height: 708))
            for foot in [f.front, f.farFront, f.rear, f.farRear] {
                let pad = foot.toe.applying(f.transform)
                SiameseLight(g).shadow(pad.x + 5, pad.y + 10, 37, 21, max(0, (-pad.x - 66) / 55))
            }
            g.restoreGState()
            for i in 0...9 {
                let y = CGFloat(i) * 75 - 150
                stroke(path(-137, y).line(-117, y), 0xc79b72, 2)
            }
        } else {
            if f.action == .tap {
                box(-303, 469, 654, 29, 9, [0xfff4ca, 0xeab777, 0x9e5430])
                box(-266, 498, 48, 55, 7, [0xae704c, 0xffd69f])
            }
            let z = min(1, f.height / 235)
            let center = (f.shoulder.x + f.hip.x) / 2
            let contact = min(1, max(0, (f.waist.y - 265) / 95))
            let light = SiameseLight(g)
            light.shadow(f.offset + center, 469, 255 - 67 * z, 12 + 7 * z, 0.25 - 0.16 * z)
            light.shadow(f.offset + center, 468, 174, 9, 0.26 * contact)
            light.shadow(f.offset + f.hip.x, 468, 88, 10, max(0, (f.hip.y - 340) / 180))
            for foot in [f.front, f.farFront, f.rear, f.farRear] {
                let d = foot.toe.applying(f.transform)
                let weight = min(1, max(0, (d.y - 409) / 44))
                light.shadow(d.x - 3, max(465, d.y + 14), 39, 7, 0.48 * weight)
            }
        }
        g.saveGState()
        g.concatenate(f.transform)
        cat()
        g.restoreGState()
        switch f.action {
        case .stalk: cursor()
        case .tap: spool()
        case .kick: paper()
        case .butterfly: butterfly()
        default: break
        }
    }

    /// Sweep a tapered torso through a lifted or bent spine. The end
    /// caps rotate with the back, even when the cat is hanging vertically.
    func torso() -> CGPath {
        let a = f.shoulder
        let b = f.waist
        let c = f.hip
        let length = hypot(c.y - a.y, c.x - a.x)
        let dx = (c.x - a.x) / length
        let dy = (c.y - a.y) / length
        let axis = atan2(dy, dx)
        // Use the bend of the spine to round the shoulders and pelvis.
        // A fixed horizontal tangent pinches the ribs on an arched back.
        let bend = ((b.y - (a.y + c.y) / 2) * dx - (b.x - (a.x + c.x) / 2) * dy)
        let turn = atan2(2.5 * bend, length)
        let first = axis + turn
        let last = axis - turn
        let width = 51 + 27 * f.curl + min(9, abs(bend) * 0.21)
        let belly = width + 13 * f.curl
        func side(_ v: CGPoint, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
            v.shifted(x * dx - y * dy, x * dy + y * dx)
        }
        func cap(_ p: CGPoint, _ angle: CGFloat, _ along: CGFloat, _ across: CGFloat) -> CGPoint {
            p.shifted(along * cos(angle) - across * sin(angle), along * sin(angle) + across * cos(angle))
        }
        let k = length * 0.17
        let outer = k + max(0, -bend) * 0.57
        let inner = max(19, k + min(0, bend) * 0.19)
        let shape = CGMutablePath()
        shape.move(to: cap(a, first, 0, -59))
        shape.addCurve(to: side(b, 0, -width), control1: cap(a, first, outer, -59), control2: side(b, -outer, -width))
        shape.addCurve(to: cap(c, last, 0, -67), control1: side(b, outer, -width), control2: cap(c, last, -outer, -67))
        shape.addArc(center: c, radius: 67, startAngle: last - .pi / 2, endAngle: last + .pi / 2, clockwise: false)
        shape.addCurve(to: side(b, 0, belly), control1: cap(c, last, -inner, 67), control2: side(b, inner, belly))
        shape.addCurve(to: cap(a, first, 0, 59), control1: side(b, -inner, belly), control2: cap(a, first, inner, 59))
        shape.addArc(center: a, radius: 59, startAngle: first + .pi / 2, endAngle: first + 1.5 * .pi, clockwise: false)
        shape.closeSubpath()
        return shape
    }

    // Round a bent silhouette by sweeping the coat across each hinge.
    // The bones keep their measured lengths. Only the skin rounds the corner.
    private func flexed(_ leg: SiameseRun.Leg, fore: Bool) -> CGPath {
        let outline = CGMutablePath()
        var center = leg.root
        var radius: CGFloat = fore ? 46 : 54
        func span(_ end: CGPoint, _ r: CGFloat) {
            outline.addPath(LimbSpan(center, radius, end, r).path)
            center = end
            radius = r
        }
        func bend(_ pivot: CGPoint, _ end: CGPoint, _ r: CGFloat, _ width: CGFloat) {
            let from = pivot.shifted((center.x - pivot.x) * 0.45, (center.y - pivot.y) * 0.45)
            let to = pivot.shifted((end.x - pivot.x) * 0.33, (end.y - pivot.y) * 0.33)
            let a = 0.45 * radius + 0.55 * r
            let b = 0.33 * width + 0.67 * r
            span(from, a)
            for step in 1...6 {
                let t = CGFloat(step) / 6
                let v = (1 - t) * (1 - t)
                let u = t * t
                let p = pivot.shifted(
                    v * (from.x - pivot.x) + u * (to.x - pivot.x), v * (from.y - pivot.y) + u * (to.y - pivot.y))
                span(p, v * a + 2 * t * (1 - t) * r + u * b)
            }
        }
        bend(leg.joint, leg.wrist, fore ? 27 : 33, 19)
        bend(leg.wrist, leg.toe, 18, 16)
        span(leg.toe, 16)
        return outline
    }

    private func coat(_ shape: CGPath, _ leg: SiameseRun.Leg, fore: Bool, far: Bool) {
        let a = leg.root
        let b = leg.joint
        let c = leg.wrist
        let d = leg.toe
        let light = SiameseLight(g)
        if far { stroke(shape, 0x783826, 2.8) }
        // A distance from the paw works even when it doubles back on the elbow.
        let ramp = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: skin.ramp(.foldedLeg, [0x442125, 0x653027, 0x9b5238, 0xe4ac7c, 0xffddb0]).map { color($0) } as CFArray,
            locations: [0, 0.21, 0.43, 0.74, 1])!
        inside(shape) {
            g.drawRadialGradient(
                ramp, startCenter: d, startRadius: 4, endCenter: d,
                endRadius: fore ? 157 : 178, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            if far { fill(shape, 0x47202c, f.action == .wave ? 0.09 : 0.22) }
            light.shadow(a.x, a.y + 8, 92, 86, far ? 0.50 : 0.12)
            light.limb(a, b, radius: fore ? 39 : 46, power: 0.57)
            light.limb(b, c, radius: 24, power: 0.91)
            light.round(b.x, b.y, fore ? 32 : 39, fore ? 34 : 38, 0.6)
            light.round(c.x, c.y, 22, 23, 0.55)
            light.round(d.x, d.y, 19, 17, 0.56)
            g.translateBy(x: d.x, y: d.y)
            g.rotate(by: atan2(d.y - c.y, d.x - c.x))
            for shift: CGFloat in [-5, 4] {
                let toe = path(16, shift)
                toe.addQuadCurve(to: point(5, shift + 1), control: point(11, shift - 3))
                stroke(toe, 0x34141a, 1.55, 0.95)
            }
        }
    }

    func cat(showSign: Bool = true, response: SiameseResponse = .init()) {
        let p = f.pose
        let art = SiameseRunArt(
            g: g, time: f.time, p: p, jump: .init(pitch: f.pitch, curl: f.tail2, shadow: 0), bodyRotation: f.rotation, response: response)
        if f.supportWeight > 0 {
            var joined = p
            joined.walkCurl = f.supportWeight
            joined.siameseGait = true
            SiameseRunArt(g: g, time: f.supportClock, p: joined, jump: art.jump, response: response).tail()
        } else {
            tail()
        }
        for (leg, fore) in [(p.farRear, false), (p.farFront, true)] {
            if f.action == .climb || (f.action == .wave && fore) {
                coat(flexed(leg, fore: fore), leg, fore: fore, far: true)
            } else {
                art.drawLeg(art.limb(leg, fore: fore), leg, fore: fore, far: true)
            }
        }
        let body = torso()
        let neck = LimbSpan(f.head, 53, f.shoulder, 59, bend: -0.08).path
        let back = f.action == .climb ? flexed(p.rear, fore: false) : art.limb(p.rear, fore: false)
        let front = f.action == .climb ? flexed(p.front, fore: true) : art.limb(p.front, fore: true)
        for shape in [body, neck, back, front] { stroke(shape, 0x964932, 3.0) }
        let s = f.shoulder
        let h = f.hip
        let w = f.waist
        let dx = 35 * cos(f.rotation) + 65 * sin(f.rotation)
        let dy = 65 * cos(f.rotation) - 35 * sin(f.rotation)
        shade(body, skin.ramp(.coat, [0xffedc5, 0xf4ba8c, 0xe9ad83, 0xb46f60]), w.x - dx, w.y - dy, w.x + dx, w.y + dy)
        inside(body) {
            stroke(body, 0xffe6a2, 7, 0.82)
            glow(h.x, h.y - 6, 106, 92, 0xffd5ae, 0.75)
            glow(s.x, s.y, 90, 94, 0xffe7c3, 0.9)
        }
        shade(neck, skin.ramp(.coat, [0xa95e4e, 0xffddae, 0xffefce]), p.head.x, p.head.y, s.x, s.y + 43)
        if f.action == .climb {
            coat(back, p.rear, fore: false, far: false)
            coat(front, p.front, fore: true, far: false)
        } else {
            art.drawLeg(back, p.rear, fore: false, far: false)
            art.drawLeg(front, p.front, fore: true, far: false)
        }
        art.volume(body: body, neck: neck, front: front, rear: back)
        g.saveGState()
        g.translateBy(x: s.x - 43, y: s.y - 29)
        g.scaleBy(x: 0.83, y: 0.79)
        g.translateBy(x: 43 - s.x, y: 29 - s.y)
        art.ruff()
        g.restoreGState()
        response.coat(g, hip: p.hip, feet: [p.front.toe, p.farFront.toe, p.rear.toe, p.farRear.toe], unit: 1,
                      wrist: p.front.wrist, joint: p.front.joint)
        art.head()
        if f.curl > 0 { tail(wrapped: true) }
        if f.action == .wave { greetingPaw() } else if f.beans > 0.01 { pads() }
        if showSign && f.action == .sign { sign() }
        if f.action == .snow || f.action == .pawSnow { snow() }
    }

    func tail(wrapped: Bool = false) {
        let h = f.hip.shifted(18, -14)
        let line = CGMutablePath()
        if wrapped {
            // Split the cubic at the point it comes around the hip. Drawing
            // the same curve twice with a rectangular clip cuts into the thigh.
            let u = 1 - 0.57 * f.curl
            func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                a.shifted((b.x - a.x) * u, (b.y - a.y) * u)
            }
            let a = mix(h, f.tail1)
            let b = mix(f.tail1, f.tail2)
            let c = mix(f.tail2, f.tip)
            let d = mix(a, b)
            let e = mix(b, c)
            line.move(to: mix(d, e))
            line.addCurve(to: f.tip, control1: e, control2: c)
        } else {
            line.move(to: h)
            line.addCurve(to: f.tip, control1: f.tail1, control2: f.tail2)
        }
        let thickness: CGFloat = 36 + 13 * f.curl
        let shape = line.copy(strokingWithWidth: thickness, lineCap: .round, lineJoin: .round, miterLimit: 2)
        stroke(line, 0x632b20, thickness + 2.8)
        shade(shape, skin.ramp(.tail, [0xa96043, 0x6a3326, 0x814532, 0x52271e]), f.tip.x, f.tip.y - 42, h.x, h.y + 30)
        inside(shape) {
            if skin == .tiger {
                let axis = CGMutablePath()
                axis.move(to: h)
                axis.addCurve(to: f.tip, control1: f.tail1, control2: f.tail2)
                skin.tailRings(g, line: axis, radius: thickness * 0.55)
            }
            let phase = 1.01 - f.rotation
            let radius = thickness / 2
            // Roll the underside into shadow and soften the rim on the lit side.
            g.translateBy(x: radius * cos(phase), y: radius * sin(phase))
            for band: CGFloat in [1.65, 1.2, 0.77] {
                stroke(line, 0x31152a, radius * band, 0.15)
            }
            g.translateBy(x: -1.62 * radius * cos(phase), y: -1.62 * radius * sin(phase))
            stroke(line, 0xffac6b, radius * 0.82, 0.10)
            stroke(line, 0xffb06c, radius * 0.46, 0.14)
            stroke(line, 0xffcf85, 2.6, 0.47)
            SiameseLight(g).shadow(h.x, h.y, 90, 75, 0.53)
        }
    }

    func greetingPaw() {
        let d = f.farFront.toe
        let wrist = f.farFront.wrist
        let open = f.beans
        guard open > 0 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: d.x, y: d.y)
        g.rotate(by: atan2(d.x - wrist.x, wrist.y - d.y))
        // Project the palm from edge-on to face-on. Leave the heel over the
        // wrist throughout the turn and reveal the pads only as they face us.
        g.scaleBy(x: 0.64 + 0.36 * open, y: 0.68 + 0.32 * open)
        g.setAlpha(min(1, 1.5 * open))
        g.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { g.endTransparencyLayer() }
        let heel = oval(0, 4, 26, 23)
        let light = SiameseLight(g)
        shade(heel, skin.ramp(.coat, [0x9f533a, 0x66332a, 0x512425]), -16, -13, 8, 25)
        inside(heel) { light.round(0, 3, 28, 24, 0.61) }
        for i in 0..<4 {
            let outer = i == 0 || i == 3
            let x = (CGFloat(i) - 1.5) * 13.4
            let y: CGFloat = outer ? -11 : -19
            let toe = oval(x, y, 9.9, outer ? 12 : 13)
            shade(toe, skin.ramp(skin.bib, [0x9a4f39, 0x69312a, 0x512521]), x - 4, y - 13, x + 4, y + 10)
            inside(toe) { light.round(x, y, 11, 14, 0.52) }
            if open > 0 {
                let bean = oval(x, y + 1, 5.7 * open, 7.2 * open)
                shade(bean, [0xffcfad, 0xf78e83, 0xc75962], x - 2, y - 6, x + 3, y + 9)
                fill(oval(x - 1.3, y - 2, 2.2 * open, 1.5 * open), 0xffead3, 0.63)
            }
        }
        if open > 0 {
            g.scaleBy(x: open, y: open)
            let pad = path(-14, 9)
            pad.addCurve(to: point(0, -4), control1: point(-14, 2), control2: point(-6, -4))
            pad.addCurve(to: point(14, 9), control1: point(6, -4), control2: point(14, 2))
            pad.addCurve(to: point(0, 15), control1: point(14, 18), control2: point(6, 17))
            pad.addCurve(to: point(-14, 9), control1: point(-6, 17), control2: point(-14, 18))
            shade(pad, [0xffc499, 0xf38a79, 0xbf515a], -3, -3, 5, 18)
            fill(oval(-4, 2, 4, 2), 0xffdbb6, 0.71)
        }
    }

    func pads() {
        let d = f.farFront.toe
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: d.x, y: d.y)
        g.scaleBy(x: f.beans, y: f.beans)
        g.rotate(by: -0.83)
        shade(oval(0, 0, 27, 26), [0xad6543, 0x56271c], 0, -20, 0, 23)
        for i in -1...1 {
            let x = CGFloat(i) * 17
            let y: CGFloat = i == 0 ? -21 : -14
            fill(oval(x, y, 11, 14), 0x753922)
            shade(oval(x, y, 6, 8), [0xffbb9f, 0xe46e72], x, y - 7, x, y + 6)
        }
        fill(oval(0, 6, 13, 10), 0xef8d80)
        fill(oval(0, 1, 8, 8), 0xffab8d)
    }

    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ colors: [Int]) {
        let rect = CGPath(
            roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
        shade(rect, colors, x, y, x, y + h)
        stroke(rect, 0xa96b47, 1.7)
    }
    func sign() {
        let d = f.prop
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: d.x, y: d.y)
        box(-88, -49, 178, 106, 9, [0xdc9a69, 0xac603e])
        box(-89, -53, 178, 106, 9, [0xfffcf1, 0xffe1b5])
        let heart = path(0, 31)
        heart.addCurve(to: point(-1, -16), control1: point(-76, -16), control2: point(-19, -45))
        heart.addCurve(to: point(0, 31), control1: point(24, -48), control2: point(67, -17))
        shade(heart, [0xff9c72, 0xe74e4c], 0, -27, 0, 32)
        for side: CGFloat in [-1, 1] {
            SiameseLight(g).shadow(84 * side, 4, 22, 31, 0.38)
            for i in -1...1 {
                let y = CGFloat(i) * 12
                let toe = oval(side * (i == 0 ? 87 : 89), y, 15, 10)
                shade(toe, skin.ramp(skin.bib, [0xca8352, 0x693020]), 90 * side, y - 9, 91 * side, y + 7)
                stroke(toe, 0x63301f, 1.2)
            }
        }
    }
    func snow() {
        let small = f.action == .pawSnow
        for i in 0..<(small ? 14 : 37) {
            let seed = CGFloat(i)
            let launch = 0.67 + 0.036 * seed
            let time = max(0, f.time - launch)
            if time > 0.68 { continue }
            let source = time > 0 ? f.action.frame(at: launch) : f
            let paw = source.farFront.toe
            let back = i % 2 == 0 ? source.hip.shifted(-20, -68) : source.shoulder.shifted(12, -64)
            let start = small ? paw.shifted(16 * sin(seed * 9), -16) : back.shifted(39 * sin(seed * 11), 3 * cos(seed))
            let speed = 1.7 + 0.6 * sin(seed * 5)
            let x = start.x + (small ? -134 : 243 * cos(seed * 3.7)) * time
            let y = start.y - 112 * speed * time + 498 * time * time
            let a = min(1, (0.68 - time) * 5)
            let r = 6 + 3 * sin(seed * 13)
            fill(oval(x, y + 2, r + 1, r), 0xa7cbdd, 0.84 * a)
            fill(oval(x, y, r, r * 0.88), 0xfffefe, a)
        }
    }
    func cursor() {
        g.translateBy(x: f.prop.x, y: f.prop.y)
        let arrow = path(0, 0).line(2, 31).line(9, 24).line(16, 36).line(22, 32).line(16, 21).line(27, 20)
        arrow.closeSubpath()
        fill(arrow, 0x382e30)
        stroke(arrow, 0xfff8f0, 2.5)
    }
    func spool() {
        g.translateBy(x: f.prop.x, y: f.prop.y)
        g.rotate(by: f.propAngle)
        box(-18, -21, 36, 42, 4, [0xff9b78, 0xc73837])
        for i in -3...3 {
            let y = CGFloat(i) * 5
            stroke(path(-16, y + 1).line(16, y - 2), 0xffdd8e, 1.4, 0.6)
        }
        for y: CGFloat in [-25, 15] { box(-26, y, 52, 10, 4, [0xffdf9a, 0xcc7e45]) }
    }
    func paper() {
        g.translateBy(x: f.prop.x, y: f.prop.y)
        g.rotate(by: f.propAngle)
        let sheet = path(-28, -41).line(11, -41).line(28, -24).line(28, 41).line(-28, 41)
        sheet.closeSubpath()
        shade(sheet, [0xffffff, 0xffeac5], 0, -42, 0, 42)
        stroke(sheet, 0xc68f76, 1.8)
        fill(path(11, -41).line(11, -23).line(28, -24), 0xf1be94)
        for y: CGFloat in [-8, 3, 14] { stroke(path(-16, y).line(14, y), 0xd5ac82, 2.4) }
    }
    func butterfly() {
        g.translateBy(x: f.prop.x, y: f.prop.y)
        g.rotate(by: 0.24 * sin(f.time * 6))
        let flap = 0.31 + 0.69 * abs(sin(f.time * 19))
        for side: CGFloat in [-1, 1] {
            g.saveGState()
            g.scaleBy(x: flap * side, y: 1)
            g.rotate(by: 0.55)
            for wing in [oval(11, -15, 13, 23), oval(20, 7, 12, 12)] {
                shade(wing, [0xf57722, 0xffda4e, 0xe95e18], 0, -33, 21, 21)
                stroke(wing, 0x8d4221, 2.7)
            }
            for i in 0...3 { fill(oval(13 + CGFloat(i) * 3, CGFloat(i) * 5 - 31, 2, 2), 0xfff5c8) }
            g.restoreGState()
        }
        fill(oval(0, 1, 4, 15), 0x692c19)
        for x: CGFloat in [-12, 12] { stroke(path(0, -11).line(x, -24), 0x592416, 1.7) }
    }
}
extension CGMutablePath {
    @discardableResult fileprivate func line(_ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        addLine(to: CGPoint(x: x, y: y))
        return self
    }
}
