import CoreGraphics
import Foundation

/// Running silhouette. The back, belly, upper legs and neck share the
/// same anchors. Paint their outside edges before filling the overlaps.
struct SiameseRunArt: SiameseInk {
    let g: CGContext
    let time: CGFloat
    let p: SiameseRun.Pose
    struct JumpDetail {
        let pitch: CGFloat
        let curl: CGPoint
        let shadow: CGFloat
    }
    let jump: JumpDetail?
    var bodyRotation: CGFloat = 0
    var response = SiameseResponse()

    // Light the continuous coat after filling overlaps, before adding the ruff.
    func volume(body: CGPath, neck: CGPath, front: CGPath, rear: CGPath) {
        let light = SiameseLight(g, rotation: bodyRotation)
        let s = p.shoulder
        let h = p.hip
        let w = p.waist
        let axis = atan2(h.y - s.y, h.x - s.x)
        // Use one clip so the light never draws a circular seam across the socket.
        let coat = CGMutablePath()
        for part in [body, neck, front, rear] { coat.addPath(part) }
        inside(coat) {
            light.blendCoat(s.x, s.y - 8, 104)
            light.blendCoat(h.x, h.y - 9, 113)
            light.shadow(w.x - 54 * sin(axis), w.y + 54 * cos(axis), 96, 60, 0.22)
            light.shadow(h.x - 57, h.y + 33, 41, 59, 0.29)
            light.shadow(s.x + 42, s.y + 42, 35, 62, 0.18)
            light.round(h.x + 4, h.y + 4, 78, 83, 1.06)
            light.round(s.x + 5, s.y + 8, 65, 78, 0.93)
            if p.limp {
                // Keep the shoulder shadow continuous across the torso.
                light.limb(p.front.root, p.front.joint, radius: 32, power: 0.55)
            }
            light.shadow(p.head.x + 17, p.head.y + 11, 112, 61, 0.5)
        }
        // When a leg folds against the flank the coat blend can reach
        // the dark paw. Re-establish the seal point within that leg only.
        for (leg, shape) in [(p.front, front), (p.rear, rear)] {
            let d = leg.toe
            let distance = hypot(d.x - leg.root.x, d.y - leg.root.y)
            let weight = min(1, max(0, (136 - distance) / 64))
            if weight > 0 {
                inside(shape) {
                    light.shadow(d.x, d.y, 53, 47, 0.87 * weight)
                    light.round(d.x - 3, d.y, 20, 15, 0.59 * weight)
                }
            }
        }
    }
    private let ink = 0x974b35
    private let dark = 0x51261d

    static func draw(
        in g: CGContext, feet: CGPoint, scale: CGFloat, facing: CGFloat,
        time: CGFloat, pose: SiameseRun.Pose, jump: JumpDetail? = nil, response: SiameseResponse = .init()
    ) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: feet.x, y: feet.y)
        let k = scale / SiameseRun.units
        g.scaleBy(x: facing < 0 ? k : -k, y: k)
        g.translateBy(x: 0, y: -470)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        Self(g: g, time: time, p: pose, jump: jump, response: response).draw()
    }

    private func draw() {
        let legs = [p.front, p.farFront, p.rear, p.farRear]
        let float = min(1, (455 - legs.map { $0.toe.y }.max()!) / 95)
        let shadow = jump?.shadow ?? 1
        glow(jump == nil ? 0 : -54, 467, jump == nil ? 265 - 60 * float : 203, 11, 0x522539, (0.18 - 0.09 * float) * shadow)
        for leg in legs {
            glow(leg.toe.x, leg.toe.y > 451 ? 469 : 463, 57, 6, 0x4a2631, 0.29 * shadow * max(0, (leg.toe.y - 414) / 41))
        }
        tail()
        let back = limb(p.farRear, fore: false)
        let other = limb(p.farFront, fore: true, far: true)
        drawLeg(back, p.farRear, fore: false, far: true)
        drawLeg(other, p.farFront, fore: true, far: true)
        let front = limb(p.front, fore: true)
        let rear = limb(p.rear, fore: false)
        let body = trunk()
        let neck = LimbSpan(p.head, 52, p.shoulder, 60, bend: -0.08).path
        for edge in [body, neck, front, rear] { stroke(edge, ink, 2.9) }
        let s = p.shoulder
        let h = p.hip
        let w = p.waist
        let bodyColor = [0xffecbf, 0xf7bd8d, 0xffdab1, 0xc6836c]
        shade(body, bodyColor, w.x, w.y - 59, w.x, w.y + 62)
        inside(body) {
            stroke(body, 0xffe69e, 8, 0.78)
            glow(s.x, s.y, 124, 99, 0xffeac7, 0.87)
            glow(h.x, h.y, 111, 85, 0xffd6ac, 0.76)
            let belly = path(s.x, s.y + 68)
                .c(s.x + 82, s.y + 32, w.x, w.y + 60, h.x + 24, h.y - 17)
                .l(h.x + 64, h.y + 100).l(s.x, s.y + 126)
            fill(belly, 0xa45249, 0.28)
        }
        shade(neck, [0xb06e5f, 0xffdda9, 0xffedc9], p.head.x, p.head.y, s.x, s.y + 48)
        drawLeg(rear, p.rear, fore: false, far: false)
        drawLeg(front, p.front, fore: true, far: false)
        // A soft saddle of coat colour passes across each inside edge
        // where the shoulder and thigh turn into the flank.
        inside(body) {
            glow(h.x - 32, h.y + 1, 85, 68, 0xffdbaf, 0.98)
            glow(s.x + 15, s.y, 57, 46, 0xffdaaf, 0.78)
        }
        volume(body: body, neck: neck, front: front, rear: rear)
        if p.limp {
            inside(front) {
                let leg = p.front
                let tip = leg.toe
                let weight = max(0, min(1, (146 - (tip.y - leg.root.y)) / 60))
                let light = SiameseLight(g)
                light.shadow(leg.wrist.x, leg.wrist.y, 46, 46, 0.39 * weight)
                light.shadow(tip.x, tip.y, 33, 32, 0.24 * weight)
                light.limb(leg.joint, leg.wrist, radius: 22, power: 0.65 * weight)
            }
        }
        if jump != nil {
            // Let the folded forearm pass in front of the breast.
            g.saveGState()
            g.translateBy(x: s.x - 48, y: s.y - 34)
            g.scaleBy(x: 0.84, y: 0.78)
            g.translateBy(x: 48 - s.x, y: 34 - s.y)
            ruff()
            g.restoreGState()
        } else if p.limp {
            let fold = max(0, min(1, (127 - (p.front.wrist.y - s.y)) / 72))
            g.saveGState()
            g.translateBy(x: s.x, y: s.y - 16 * fold)
            g.scaleBy(x: 1, y: 1 - 0.18 * fold)
            g.translateBy(x: -s.x, y: -s.y)
            ruff()
            g.restoreGState()
        } else {
            ruff()
        }
        // Seat the wrap above the paw, even at maximum foreshortening.
        var cuff = p.front.wrist
        if p.limp {
            let dx = p.front.joint.x - cuff.x, dy = p.front.joint.y - cuff.y
            let amount = min(0.23, 12 / max(1, hypot(dx, dy)))
            cuff.x += dx * amount
            cuff.y += dy * amount
        }
        response.coat(g, hip: p.hip, feet: legs.map { $0.toe }, unit: 1,
                      wrist: cuff, joint: p.front.joint)
        head()
    }

    private func trunk() -> CGPath {
        let a = p.shoulder
        let b = p.waist
        let c = p.hip
        let arc = (c.x - a.x) * 0.21
        let slope = (c.y - a.y) * 0.127
        return path(a.x - 55, a.y - 13)
            .q(a.x - 32, a.y - 81, a.x + 9, a.y - 65)
            .c(a.x + arc, a.y - 65, b.x - arc * 0.65, b.y - 46 - slope, b.x, b.y - 46)
            .c(b.x + arc * 0.65, b.y - 46 + slope, c.x - arc, c.y - 68, c.x, c.y - 68)
            .q(c.x + 50, c.y - 67, c.x + 68, c.y - 6)
            .l(c.x + 57, c.y - 18)
            .q(c.x + 77, c.y + 22, c.x + 37, c.y + 49)
            .q(c.x + 15, c.y + 68, c.x - 12, c.y + 56)
            .c(c.x - arc, c.y + 42, b.x + arc, b.y + 39, b.x, b.y + 44)
            .c(b.x - arc, b.y + 48, a.x + arc, a.y + 71, a.x - 11, a.y + 57)
            .q(a.x - 56, a.y + 38, a.x - 55, a.y - 13)
    }

    // Carry a single outside contour from the shoulder around the flexing
    // elbow. The wrist cross section rotates with the lower arm.
    private func tenderArm(_ leg: SiameseRun.Leg) -> CGPath {
        let a = leg.root, b = leg.joint, c = leg.wrist
        let dx = c.x - b.x, dy = c.y - b.y
        let length = max(1, hypot(dx, dy))
        let nx = dy / length, ny = -dx / length
        let x = b.x + 24 * nx, y = b.y + 24 * ny
        let arm = path(a.x + 42, a.y - 16)
            .c(a.x + 47, a.y + 24, x - dx * 0.37, y - dy * 0.37, x, y)
            .c(x + dx * 0.32, y + dy * 0.32, c.x + 18 * nx - dx * 0.28,
               c.y + 18 * ny - dy * 0.28, c.x + 17 * nx, c.y + 17 * ny)
        let normal = atan2(ny, nx)
        arm.addArc(center: c, radius: 17, startAngle: normal, endAngle: normal + .pi, clockwise: false)
        let fold = max(0, min(1, (120 - (c.y - a.y)) / 56))
        arm.c(c.x - 19 * nx - dx * 0.26, c.y - 19 * ny - dy * 0.26,
              b.x - 39 - 18 * fold, b.y - 12 - 21 * fold, a.x - 52, a.y + 2)
            .q(a.x - 18, a.y - 62, a.x + 42, a.y - 16)
        arm.closeSubpath()
        return arm
    }

    func limb(_ leg: SiameseRun.Leg, fore: Bool, far: Bool = false) -> CGPath {
        let result = CGMutablePath()
        let r: CGFloat = fore ? 48 : 55
        let elbow: CGFloat = jump == nil ? (fore ? 28 : 36) : (fore ? 24 : 31)
        let wrist: CGFloat = fore ? 17 : 19
        let pad: CGFloat = 15
        // Adjacent round spans share a solid cap. A folded wrist retains
        // its full width when the projected bones overlap.
        if p.limp && fore && !far {
            result.addPath(tenderArm(leg))
        } else {
            result.addPath(LimbSpan(leg.root, r, leg.joint, elbow, bend: fore ? 0.05 : -0.08).path)
            result.addPath(LimbSpan(leg.joint, elbow, leg.wrist, wrist, bend: fore ? 0.13 : -0.16).path)
        }
        result.addPath(LimbSpan(leg.wrist, wrist, leg.toe, pad, bend: fore ? -0.15 : 0.14).path)
        let extensionX: CGFloat = -3 - 8 * flatness(leg, fore: fore, range: 40)
        let padEnd = point(leg.toe.x + extensionX, leg.toe.y + 1.7)
        result.addPath(LimbSpan(leg.toe, pad, padEnd, 12.8).path)
        return result
    }

    private func flatness(_ leg: SiameseRun.Leg, fore: Bool, range: CGFloat = 41) -> CGFloat {
        let contact = max(0, min(1, (leg.toe.y - 410) / range))
        if jump == nil { return contact }
        // The rear feet roll onto the tips of the toes at launch.
        return fore ? contact : contact * min(1, max(0, (leg.wrist.x - leg.toe.x + 8) / 45))
    }

    func drawLeg(_ shape: CGPath, _ leg: SiameseRun.Leg, fore: Bool, far: Bool) {
        let a = leg.root
        let b = leg.joint
        let c = leg.wrist
        let d = leg.toe
        if far { stroke(shape, 0x843f2e, 2.9) }
        var palette =
            far ? [0xc08263, 0xe1a278, 0xc98761, 0x905137, 0x633226] : [0xffe2bc, 0xffd4ab, 0xe9a77e, 0xa55f40, 0x663226]
        if jump != nil, !far {
            palette = [0xffe2bc, 0xffd4ab, 0xffcc9f, 0xe69d72, 0xab6343, 0x733927]
        }
        if p.limp && fore && !far {
            let length = hypot(d.x - b.x, d.y - b.y)
            let ramp = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                colors: [0x61302a, 0x824332, 0xc78260, 0xf1bd90, 0xffd9ac].map { color($0) } as CFArray,
                locations: [0, 0.26, 0.56, 0.84, 1])!
            inside(shape) {
                g.drawRadialGradient(ramp, startCenter: d, startRadius: 12, endCenter: d,
                                     endRadius: max(109, length + 34), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        } else if jump != nil {
            // When a leg folds, shade along the lower limb instead of
            // squashing the whole coat gradient between hip and toes.
            let fold = max(0, min(1, (148 - (d.y - a.y)) / 86))
            shade(shape, palette, a.x + fold * (b.x - a.x), a.y + fold * (b.y - a.y), d.x, d.y)
        } else {
            shade(shape, palette, a.x, a.y, d.x, d.y)
        }
        inside(shape) {
            if far {
                glow(a.x, a.y, 120, 97, 0x641d24, 0.46)
            } else {
                glow(a.x - 16, a.y - 12, 74, 79, 0xffebcb, 0.65)
                // Follow the upper bone even when it points up or backwards.
                SiameseLight(g, rotation: bodyRotation).limb(a, b, radius: fore ? 37 : 46, power: 0.62)
            }
            let light = SiameseLight(g, rotation: bodyRotation)
            if far { fill(shape, 0x401b2c, 0.115) }
            light.limb(b, c, radius: fore ? 22 : 26, power: far ? 0.55 : 0.91)
            light.shadow(d.x, d.y, 55, 54, far ? 0.53 : 0.46)
            light.round(d.x, d.y, 21, 16, far ? 0.42 : 0.6)
            let flat = flatness(leg, fore: fore)
            let angle = atan2((d.y - c.y) * (1 - flat), (d.x - c.x) * (1 - flat) - 30 * flat)
            g.translateBy(x: d.x - 9 * flat, y: d.y)
            g.rotate(by: angle)
            for shift: CGFloat in [-4, 4] {
                stroke(path(14, shift).q(8, shift - 4, 2, shift + 1), 0x3b1613, 1.45, 0.95)
            }
            stroke(path(4, 13).q(12, 11, 13, 6), 0xffbe68, 1.9, 0.88)
        }
    }

    private func tail() {
        let h = p.hip
        let t = p.tailTip
        let root = point(h.x + 14, h.y - 19)
        let base = path(root.x, root.y)
        if let jump {
            let b = p.tailBend
            base.c(b.x, b.y, jump.curl.x, jump.curl.y, t.x, t.y)
        } else {
            let stretch = p.running * max(0, sin(p.phase * 2 * .pi))
            let arch = 49 - stretch * 36
            let dx = (t.x - root.x) * 0.22
            let midX = (root.x + t.x) * 0.40 + 0.2 * p.tailBend.x
            let midY = (root.y + t.y) * 0.40 + 0.2 * p.tailBend.y + 6
            let slope = min(77, max(13, (root.y - t.y) * 0.48))
            base.c(root.x + dx, root.y + arch, midX - dx * 0.46, midY + slope, midX, midY)
                .c(midX + dx * 0.46, midY - slope, t.x - 8, t.y - 69, t.x, t.y)
        }
        let tail = base.copy(strokingWithWidth: 36, lineCap: .round, lineJoin: .round, miterLimit: 2)
        shade(tail, [0x995340, 0x633325, 0x804331, 0x502219], t.x, t.y - 46, h.x, h.y)
        inside(tail) {
            g.translateBy(x: 0, y: -16)
            stroke(base, 0xffc670, 3.7, 0.89)
        }
        stroke(tail, 0x6b2a21, 1.45)
    }

    func ruff() {
        let x = p.head.x
        let y = p.head.y
        let a = p.shoulder
        let mane = path(x - 39, y - 7)
            .c(x - 12, y + 23, a.x - 97, a.y - 34, a.x - 99, a.y + 8)
            .l(a.x - 84, a.y - 5)
            .q(a.x - 92, a.y + 16, a.x - 66, a.y + 37)
            .l(a.x - 72, a.y + 16)
            .q(a.x - 68, a.y + 49, a.x - 36, a.y + 55)
            .l(a.x - 44, a.y + 39)
            .q(a.x - 33, a.y + 51, a.x - 10, a.y + 46)
            .c(a.x - 46, a.y + 21, a.x + 12, a.y - 23, x + 68, y - 6)
            .l(x + 39, y - 31)
        shade(mane, [0xad675c, 0xffdbaf, 0xffeccb, 0xf3b384], x, y, a.x - 42, a.y + 54)
        inside(mane) {
            fill(
                path(a.x - 40, a.y + 47).q(a.x - 58, a.y + 18, a.x - 41, a.y - 10)
                    .q(a.x - 46, a.y + 16, a.x - 19, a.y + 56), 0xb66250, 0.26)
        }
        stroke(mane, 0xc37151, 1.25)
    }

    func head() {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: p.head.x, y: p.head.y)
        g.rotate(by: jump?.pitch ?? (-0.032 * p.running + 0.036 * p.running * sin(2 * .pi * p.phase)))
        g.scaleBy(x: 0.50, y: 0.50)
        g.translateBy(x: -397, y: -374)
        response.face(g, time: time, glance: p.running, turn: 0, blink: p.blink, sweep: p.running)
    }
}

extension CGMutablePath {
    @discardableResult fileprivate func l(_ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        addLine(to: CGPoint(x: x, y: y))
        return self
    }
    @discardableResult fileprivate func q(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: a, y: b))
        return self
    }
    @discardableResult fileprivate func c(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat, _ e: CGFloat, _ x: CGFloat, _ y: CGFloat)
        -> CGMutablePath
    {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: d, y: e))
        return self
    }
}
