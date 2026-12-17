import CoreGraphics
import Foundation

/// The shoulder and thigh overlap the torso. Stroke their outside
/// silhouette first, then paint a continuous coat across the seams.
struct SiameseSitArt: SiameseInk {
    let g: CGContext
    let p: SiameseSit
    var response = SiameseResponse()
    private var skin: VectorCatSkin { response.skin }
    private let ink = 0x964633

    func draw() {
        let h = p.hip
        let s = p.shoulder
        let f = p.fold
        glow(404 - 57 * p.lower, 477, 301 - 64 * p.lower, 13, 0x45201e, 0.24)
        for pad in [p.front, p.farFront, p.rear.paw, p.farRear.paw] {
            glow(pad.x, 478, 47, 6, 0x4b2320, 0.34 * max(0, (pad.y - 430) / 35))
        }
        glow(p.tail[3].x, 478, 136, 8, 0x622c20, max(0, (p.tail[3].y - 412) / 240))
        tail(front: false)
        hind(p.farRear, far: true, shape: hindShape(p.farRear, far: true))
        fore(p.farFront, far: true, shape: foreShape(p.farFront, far: true))

        let back = path(p.head.x - 21, p.head.y - 27)
            .q(s.x + 19, s.y - 101, s.x + 48 - 13 * f, s.y - 66)
            .c(s.x + 92 - 17 * f, s.y - 23 + 57 * f, h.x - 41 + 15 * f, h.y - 93 - 18 * f, h.x + 10, h.y - 70 - 16 * f)
            .c(h.x + 84, h.y - 51 + f, h.x + 97, h.y + 48, h.x + 43, h.y + 69)
            .q(h.x + 6, h.y + 84, h.x - 51, h.y + 46 + 16 * f)
            .c(h.x - 80 - 8 * f, h.y + 28 + 26 * f, s.x + 46 - 36 * f, s.y + 76 + 66 * f, s.x - 4, s.y + 54 + 33 * f)
            .q(s.x - 77, s.y + 34, p.head.x - 21, p.head.y - 27)
        let arm = foreShape(p.front, far: false)
        let thigh = hindShape(p.rear, far: false)
        for part in [back, arm, thigh] { stroke(part, ink, 3.0) }
        shade(back, skin.ramp(.coat, [0xffedc5, 0xf6b88e, 0xffdab1, 0xc17b61]), s.x + 95, s.y - 65, s.x + 42, f * 105 + s.y + 74)
        inside(back) {
            g.saveGState()
            g.clip(to: CGRect(x: 0, y: 0, width: 768, height: h.y + 26))
            stroke(back, 0xffedb1, 6, 0.82)
            g.restoreGState()
            glow(h.x, h.y - 8, 121, 94, 0xffdcad, 0.94)
            glow(s.x, s.y, 132, 108, 0xffe8c1, 0.88)
            fill(
                path(s.x, s.y + 57).q(h.x - 71, h.y + 28, h.x + 7, h.y - 25)
                    .l(h.x + 48, h.y + 121).l(s.x, s.y + 183), 0xac5441, 0.22)
        }
        hind(p.rear, far: false, shape: thigh)
        fore(p.front, far: false, shape: arm)
        inside(back) {
            glow(s.x + 31, s.y - 15, 64, 62, 0xffd7ac, 0.76)
            glow(h.x - 11, h.y - 20, 86, 60, 0xffdab1, 0.46)
        }
        inside(back) {
            if skin == .tiger {
                glow(h.x, h.y - 12, 121, 115, 0xff9222, 0.95)
                glow(s.x + 15, s.y - 7, 103, 99, 0xffa230, 0.95)
            }
            skin.flank(in: g, shoulder: s, hip: h, depth: 80)
            let light = SiameseLight(g)
            light.round(h.x, h.y, 84, 87, 0.99)
            light.round(s.x, s.y + 20, 66, 85, 0.77)
            light.shadow(p.head.x + 9, p.head.y + 13, 119, 59, 0.48)
        }
        ruff()
        if p.wrapping { tail(front: true) }
        response.coat(g, hip: h, feet: [p.front, p.farFront, p.rear.paw, p.farRear.paw], unit: 1,
                      wrist: CGPoint(x: p.front.x + 9, y: p.front.y - 30), joint: s)
        g.saveGState()
        g.translateBy(x: p.head.x, y: p.head.y)
        g.rotate(by: 0.175 * p.tilt - 0.025 * p.lower)
        g.scaleBy(x: 0.50, y: 0.50)
        g.translateBy(x: -397, y: -374)
        response.face(g, time: p.time, glance: 0.65 - 0.92 * p.tilt, turn: p.tilt, blink: p.blink, sweep: 0)
        g.restoreGState()
    }

    private func foreShape(_ toe: CGPoint, far: Bool) -> CGPath {
        let x = p.shoulder.x - (far ? 51 : 0)
        let y = p.shoulder.y
        let a = toe.x
        let b = toe.y
        return path(x - 31, y - 42)
            .c(x - 44, y + 11, x - 15, y + 46, x - 22, 359)
            .q(a + 4, 416, a - 8, b - 14)
            .c(a - 30, b - 15, a - 35, b + 13, a - 17, b + 14)
            .q(a + 1, b + 16, a + 17, b + 13)
            .c(a + 29, b + 11, x + 6, 390, x + 34, 333)
            .q(x + 43, 320, x + 42, 306)
            .l(x + 47, 312)
            .c(x + 56, y + 19, x + 41, y - 28, x + 14, y - 44)
            .q(x - 6, y - 52, x - 31, y - 42)
    }

    private func fore(_ toe: CGPoint, far: Bool, shape: CGPath) {
        let a = toe.x
        let b = toe.y
        if far { stroke(shape, 0x803c2e, 3) }
        let colors = far ? [0xd68c68, 0xba7652, 0x884a31, 0x55271d] : [0xffe8c0, 0xffcc9f, 0xc57b55, 0x8b4a32, 0x613124]
        shade(shape, skin.ramp(far ? .farLeg : .coat, colors), a - 8, 244, a + 18, b + 10)
        inside(shape) {
            if !far {
                let s = p.shoulder
                glow(s.x - 6, s.y, 78, 79, 0xffe9c9, 0.8)
                fill(
                    path(s.x + 14, s.y - 38).q(s.x + 61, s.y + 10, s.x + 11, 352)
                        .q(s.x + 37, s.y + 10, s.x + 14, s.y - 38), 0xb0543d, 0.25)
                fill(
                    path(s.x - 23, s.y + 13).q(s.x - 28, 314, s.x - 13, 332)
                        .q(s.x - 34, 315, s.x - 23, s.y + 13), 0x8c392a, 0.48)
            }
            stroke(shape, 0xffd98c, 4, 0.32)
            toes(toe)
        }
    }

    private func hindShape(_ leg: SiameseSit.HindLeg, far: Bool) -> CGPath {
        let h = p.hip
        let r = point(h.x - (far ? 32 : 0), h.y + (far ? 3 : 0))
        let k = leg.knee
        let w = leg.hock
        let d = leg.paw
        let f = p.fold
        return path(r.x - 10, r.y - 49)
            .c(r.x - 53, r.y - 49, k.x - 57, k.y - 24, k.x - 36, k.y + 6)
            .c(k.x - 18, k.y + 34, w.x - 32 - 20 * f, w.y - 19, w.x - 23 - 15 * f, w.y + 2)
            .q((w.x + d.x) / 2 - 17 - 5 * f, (w.y + d.y) / 2 + 3 - 8 * f, d.x - 7, d.y - 14)
            .c(d.x - 31, d.y - 14, d.x - 33, d.y + 14, d.x - 16, d.y + 14)
            .q(d.x, d.y + 15, d.x + 17, d.y + 13)
            .c(d.x + 29 + 40 * f, d.y + 12, w.x + 29, w.y + 23, w.x + 21, w.y - 5)
            .q(w.x + 13, w.y - 26, r.x + 62, r.y + 8)
            .c(r.x + 59, r.y - 24, r.x + 26, r.y - 53, r.x - 10, r.y - 49)
    }

    private func hind(_ leg: SiameseSit.HindLeg, far: Bool, shape: CGPath) {
        let h = p.hip
        let d = leg.paw
        let w = leg.hock
        let k = leg.knee
        if far { stroke(shape, 0x834330, 3) }
        let colors = far ? [0xaa5a3f, 0xe19c75, 0x9b5238, 0x613020] : [0xffe2b9, 0xffcba0, 0xe5a378, 0x9e593c, 0x6e3727]
        shade(shape, skin.ramp(far ? .farLeg : .coat, colors), w.x, h.y - 19, d.x, d.y + 8)
        inside(shape) {
            if !far {
                glow(h.x - 12, h.y - 10, 81, 73, 0xffeccd, 0.9)
                fill(
                    path(k.x - 38, k.y - 28).q(k.x - 18, k.y + 19, w.x + 12, w.y - 8)
                        .q(k.x - 39, k.y + 23, k.x - 38, k.y - 28), 0xba5644, 0.28)
                fill(
                    path(h.x - 12, h.y - 47).q(h.x - 65, h.y - 25, k.x - 43, k.y + 2)
                        .q(h.x - 69, h.y - 32, h.x - 12, h.y - 47), 0xfff2cf, 0.94)
            }
            toes(d)
        }
    }

    private func toes(_ paw: CGPoint) {
        glow(paw.x - 12, paw.y - 3, 33, 22, 0xbd7652, 0.7)
        if skin == .tiger {
            glow(paw.x, paw.y, 51, 46, 0xfff4de, 1)
            glow(paw.x-10, paw.y+3, 41, 37, 0xfffdf0, 0.99)
        }
        for x in [paw.x - 17, paw.x - 7] {
            stroke(path(x + 6, paw.y - 12).q(x - 6, paw.y - 8, x, paw.y + 13), 0x451b19, 1.55)
            stroke(path(x + 7, paw.y - 11).q(x, paw.y - 9, x, paw.y - 4), 0xffcf87, 1.6)
        }
    }

    private func ruff() {
        let s = p.shoulder
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: s.x, y: s.y)
        let mane = path(-66, -99).q(-66, -71, -92, -46)
            .l(-80, -51).q(-111, -23, -104, 9).l(-93, -7)
            .q(-94, 25, -69, 37).l(-75, 21)
            .q(-65, 48, -36, 52).l(-43, 40)
            .q(-27, 54, -15, 50).c(-49, 24, -4, -9, 18, -47)
            .q(32, -68, -17, -104)
        stroke(mane, 0xc17450, 2.6)
        shade(mane, skin.ramp(skin.bib, [0xac6456, 0xffd7ac, 0xffefcb, 0xffc99a]), -50, -88, -59, 53)
        inside(mane) {
            stroke(mane, 0xffe9ac, 5, 0.67)
            fill(path(-43, 50).q(-72, 21, -45, -20).q(-63, 27, -18, 56), 0xb55746, 0.25)
            fill(path(-86, 24).q(-81, -17, -66, -30).q(-78, 0, -70, 29), 0xfff8d9, 0.74)
        }
    }

    private func tail(front: Bool) {
        let nodes = p.tail
        let start = front && skin != .tiger ? 2 : 0
        let line = path(nodes[start].x, nodes[start].y)
        for i in start..<(nodes.count - 1) {
            let a = nodes[max(0, i - 1)]
            let b = nodes[i]
            let c = nodes[i + 1]
            let d = nodes[min(nodes.count - 1, i + 2)]
            line.c(
                b.x + (c.x - a.x) / 6, b.y + (c.y - a.y) / 6,
                c.x - (d.x - b.x) / 6, c.y - (d.y - b.y) / 6, c.x, c.y)
        }
        let shape = line.copy(strokingWithWidth: 36, lineCap: .round, lineJoin: .round, miterLimit: 2)
        g.saveGState()
        defer { g.restoreGState() }
        if front {
            // Only the distal arc passes in front. Keep its start
            // cap outside the overpaint so the root stays behind the hip.
            g.clip(to: CGRect(x: 260, y: 410, width: 222, height: 98))
        }
        let y = nodes.last!.y
        stroke(line, 0x65281a, 38)
        shade(shape, skin.ramp(.tail, [0xa35d48, 0x814432, 0x6b3729, 0x5f2e22]), nodes[6].x, y - 25, nodes[6].x + 13, y + 57)
        inside(shape) {
            skin.tailRings(g, line: line, radius: 20)
            g.translateBy(x: 0, y: -15)
            stroke(line, 0xffc779, 3.0, 0.80)
        }

    }
}

extension CGMutablePath {
    @discardableResult fileprivate func l(_ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        addLine(to: CGPoint(x: x, y: y))
        return self
    }
    @discardableResult fileprivate func q(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) -> CGMutablePath {
        addQuadCurve(to: CGPoint(x: u, y: v), control: CGPoint(x: x, y: y))
        return self
    }
    @discardableResult fileprivate func c(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ a: CGFloat, _ b: CGFloat)
        -> CGMutablePath
    {
        addCurve(to: CGPoint(x: a, y: b), control1: CGPoint(x: x, y: y), control2: CGPoint(x: u, y: v))
        return self
    }
}
