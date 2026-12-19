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
    private var skin: VectorCatSkin { response.skin }

    // Light the continuous coat after filling overlaps, before adding the ruff.
    func volume(body: CGPath, neck: CGPath, front: CGPath, rear: CGPath) {
        let light = SiameseLight(g, rotation: bodyRotation)
        let s = p.shoulder
        let h = p.hip
        let w = p.waist
        let axis = atan2(h.y - s.y, p.tigerAxis == nil ? h.x - s.x : max(40, abs(h.x - s.x)))
        // Use one clip so the light never draws a circular seam across the socket.
        let coat = CGMutablePath()
        for part in [body, neck, front, rear] { coat.addPath(part) }
        inside(coat) {
            if skin == .tiger {
                glow(s.x, s.y - 8, 125, 112, 0xff9b2d, 0.97)
                glow(h.x, h.y - 9, 124, 110, 0xff9327, 0.99)
                inside(body) {
                    shade(body, skin.ramp(.coat, []), w.x + 60 * sin(axis), w.y - 60 * cos(axis),
                          w.x - 79 * sin(axis), w.y + 79 * cos(axis))
                }
            } else {
                light.blendCoat(s.x, s.y - 8, 104)
                light.blendCoat(h.x, h.y - 9, 113)
            }
            if skin != .siamese {
                if p.tigerAxis != nil {
                    // Blend across the shoulder and haunch before laying
                    // stripes over the moving joint, even in a folded stride.
                    glow(h.x, h.y+51, 76, 57, 0xf48b30, 0.94)
                    glow(s.x, s.y+46, 54, 45, 0xff9d39, 0.89)
                    tigerCoat(body: body, front: front)
                } else {
                    inside(body) { skin.flank(in: g, shoulder: s, hip: h, depth: 69) }
                }
            }
            light.shadow(w.x - 54 * sin(axis), w.y + 54 * cos(axis), 96, 60, 0.22)
            let facing = p.tigerAxis ?? 1
            light.shadow(h.x - 57*facing, h.y + 33, 41, 59, 0.29)
            light.shadow(s.x + 42*facing, s.y + 42, 35, 62, 0.18)
            light.round(h.x + 4, h.y + 4, 78, 83, 1.06)
            light.round(s.x + 5, s.y + 8, 65, 78, 0.93)
            if p.limp {
                // Keep the shoulder shadow continuous across the torso.
                light.limb(p.front.root, p.front.joint, radius: 32, power: 0.55)
            }
            if skin == .siamese {
                // Two planes of fur follow the ribcage, separate from the
                // leg shading. Work in the spine basis even on a vertical wall.
                let reach = hypot(h.x - s.x, h.y - s.y)
                let strength = (1 - p.chestDepth) * min(1, reach / 135) * (1 - 0.56 * p.fold)
                inside(body) {
                    g.translateBy(x: s.x, y: s.y)
                    g.rotate(by: axis)
                    let m = reach * 0.5
                    let top = (w.y-s.y)*cos(axis) - (w.x-s.x)*sin(axis)
                    let flank = path(14, -14)
                        .c(m*0.6, top+14, m*1.1, top+26, reach-19, -27)
                        .q(reach-28, 8, m+13, top+19)
                        .l(m+33, top+16)
                        .q(m-4, top+51, 14, -14)
                    fill(flank, 0xbb6251, 0.17 * strength)
                    fill(path(18,-29).q(m,top+7,reach-22,-42)
                        .q(m+6,top+28,18,-29), 0xfff1ce, 0.46 * strength)
                    fill(path(10,24).q(m,top+55,reach-18,8)
                        .l(reach+28,106).l(-32,100),0x9c4b45,0.13 * strength)
                }
                inside(rear) {
                    let k = p.rear.joint
                    g.translateBy(x: h.x, y: h.y)
                    g.rotate(by: atan2(h.x-k.x, k.y-h.y))
                    fill(path(-4,-50).q(-59,-29,-44,21)
                        .q(-41,-11,-4,-50),0xfff1d3,0.62 * strength)
                    fill(path(-35,-10).q(-41,29,7,58)
                        .q(-29,26,-25,6).l(-31,12).q(-35,6,-35,-10),
                         0xa35247,0.37 * strength)
                }
                inside(front) {
                    let e = p.front.joint
                    g.translateBy(x: s.x, y: s.y)
                    g.rotate(by: atan2(s.x-e.x, e.y-s.y))
                    fill(path(30,-18).q(57,14,23,56).l(27,40)
                        .q(15,56,5,58).q(37,21,30,-18),0xa45143,0.30*strength)
                    fill(path(-24,-12).q(-29,27,6,46).q(-18,15,-13,-16),
                         0xffefd3,0.68 * strength)
                }
            }
            if p.siameseGait {
                // Tie the fur breaks and reflected light to the same moving
                // sockets in both gaits. Foreshorten them through a turn.
                let side = 1 - p.chestDepth
                let elbow = p.front.joint
                light.limb(s, elbow, radius: 36, power: 0.45 * side)
                light.shadow(w.x, w.y + 40, 80, 36, 0.24 * side)
            }
            light.shadow(p.head.x + 17, p.head.y + 11, 112, 61, 0.5)
        }
        // When a leg folds against the flank the coat blend can reach
        // the dark paw. Re-establish the seal point within that leg only.
        for (leg, shape) in [(p.front, front), (p.rear, rear)] {
            let d = leg.toe
            let distance = hypot(d.x - leg.root.x, d.y - leg.root.y)
            let weight = min(1, max(0, (136 - distance) / 64))
            if weight > 0 && p.tigerAxis == nil {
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
        var response = response
        response.mirrored = facing >= 0
        Self(g: g, time: time, p: pose, jump: jump, response: response).draw()
    }

    func draw() {
        let legs = [p.front, p.farFront, p.rear, p.farRear]
        let float = min(1, (455 - legs.map { $0.toe.y }.max()!) / 95)
        let shadow = jump?.shadow ?? 1
        let airWeight = jump == nil ? 0 : 1 - p.supportWeight
        glow(-54 * airWeight, 467, (265 - 60 * float) * (1 - airWeight) + 203 * airWeight, 11, 0x522539, (0.18 - 0.09 * float) * shadow)
        for leg in legs {
            glow(leg.toe.x, leg.toe.y > 451 ? 469 : 463, 57, 6, 0x4a2631, 0.29 * shadow * max(0, (leg.toe.y - 414) / 41))
        }
        tail()
        let back = limb(p.farRear, fore: false, far: true)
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
        shade(body, skin.ramp(.coat, bodyColor), w.x, w.y - 59, w.x, w.y + 62)
        inside(body) {
            stroke(body, 0xffe69e, 8, 0.78)
            glow(s.x, s.y, 124, 99, 0xffeac7, 0.87)
            glow(h.x, h.y, 111, 85, 0xffd6ac, 0.76)
            let belly = path(s.x, s.y + 68)
                .c(s.x + 82, s.y + 32, w.x, w.y + 60, h.x + 24, h.y - 17)
                .l(h.x + 64, h.y + 100).l(s.x, s.y + 126)
            fill(belly, 0xa45249, 0.28)
        }
        shade(neck, skin.ramp(.coat, [0xb06e5f, 0xffdda9, 0xffedc9]), p.head.x, p.head.y, s.x, s.y + 48)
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
            g.scaleBy(x: 1 - 0.16 * airWeight, y: 1 - 0.22 * airWeight)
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
        if p.fold > 0 {
            glow(p.hip.x, 469, 101, 10, 0x54212d, 0.22 * p.fold)
            if p.seatedTail.count == 7 && p.seatedTail[6].x < p.hip.x + 174 { tail(wrapping: true) }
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
        if p.tigerAxis != nil || p.siameseGait {
            // One smooth contour from rump to shoulder. Two capsules left
            // a notch at the waist and exposed their caps during gallop.
            let l = a.x < c.x ? a : c
            let r = a.x < c.x ? c : a
            let width = r.x - l.x
            let side = max(p.fold, min(1, width / 135))
            let mid = (l.y + r.y) * 0.5
            let flex = min(32, max(-36, b.y - mid)) * side
            let left = mid + (l.y - mid) * side
            let right = mid + (r.y - mid) * side
            let top = flex * 1.06 + 7 * side
            let low = flex * 0.72 - 13 * side + 48 * p.fold
            let sit = p.fold
            return path(l.x - 66, left)
                .c(l.x - 66, left-42, l.x-36, left-68, l.x, left-68)
                .c(l.x+width*0.36, left-68+top+42*sit, r.x-width*0.36+23*sit, right-68+top-52*sit,
                   r.x+12*sit, right-68-15*sit)
                .c(r.x+37+35*sit, right-68, r.x+66+13*sit, right-40, r.x+66+11*sit, right)
                .c(r.x+66+11*sit, right+36, r.x+38, right+61+20*sit, r.x, right+61+15*sit)
                .c(r.x-width*0.38, right+61+low, l.x+width*0.38, left+61+low, l.x, left+61)
                .c(l.x-36, left+61, l.x-66, left+38, l.x-66, left)
        }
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
        let r: CGFloat = (fore ? 48 : 55) - p.chestDepth * (fore ? 13 : 22)
        let elbow: CGFloat = jump == nil && !p.siameseGait ? (fore ? 28 : 36) : (fore ? 24 : 31)
        let wrist: CGFloat = p.tigerAxis != nil ? (fore ? 19 : 22) : (fore ? 17 : 19)
        let pad: CGFloat = 15
        // Adjacent round spans share a solid cap. A folded wrist retains
        // its full width when the projected bones overlap.
        if p.limp && fore && !far && p.tigerAxis == nil {
            result.addPath(tenderArm(leg))
        } else {
            result.addPath(LimbSpan(leg.root, r, leg.joint, elbow, bend: fore ? 0.05 : -0.08).path)
            result.addPath(LimbSpan(leg.joint, elbow, leg.wrist, wrist, bend: fore ? 0.13 : -0.16).path)
        }
        result.addPath(LimbSpan(leg.wrist, wrist, leg.toe, pad, bend: fore ? -0.15 : 0.14).path)
        let extensionX: CGFloat = (-3 - 8 * flatness(leg, fore: fore, range: 40)) * (p.tigerAxis ?? (1 - p.chestDepth))
        let padEnd = point(leg.toe.x + extensionX, leg.toe.y + 1.7)
        result.addPath(LimbSpan(leg.toe, pad, padEnd, 12.8).path)
        return result
    }

    private func flatness(_ leg: SiameseRun.Leg, fore: Bool, range: CGFloat = 41) -> CGFloat {
        let contact = max(0, min(1, (leg.toe.y - 410) / range))
        if jump == nil || p.siameseGait { return contact }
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
        if jump != nil, !far, !p.siameseGait {
            palette = [0xffe2bc, 0xffd4ab, 0xffcc9f, 0xe69d72, 0xab6343, 0x733927]
        }
        palette = skin.ramp(far ? .farLeg : .coat, palette)
        if p.limp && fore && !far && p.tigerAxis == nil {
            let length = hypot(d.x - b.x, d.y - b.y)
            let ramp = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                colors: skin.ramp(.foldedLeg, [0x61302a, 0x824332, 0xc78260, 0xf1bd90, 0xffd9ac]).map { color($0) } as CFArray,
                locations: [0, 0.26, 0.56, 0.84, 1])!
            inside(shape) {
                g.drawRadialGradient(ramp, startCenter: d, startRadius: 12, endCenter: d,
                                     endRadius: max(109, length + 34), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        } else if jump != nil && !p.siameseGait {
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
            if p.chestDepth > 0 {
                glow(d.x, d.y-48, 35, 115, fore ? 0xf6b388 : 0x562539, 0.5*p.chestDepth)
            }
            if far { fill(shape, 0x401b2c, skin == .siamese ? 0.24 : 0.115) }
            light.limb(b, c, radius: fore ? 22 : 26, power: far ? 0.55 : 0.91)
            if p.tigerAxis != nil {
                glow(d.x, d.y, 61, 67, 0xfff2cf, 1)
            }
            if skin == .tiger {
                glow(d.x, d.y, 47, 43, 0xfff3da, 1)
                glow(d.x-6, d.y, 35, 34, 0xfffcf4, 0.98)
            }
            light.shadow(d.x, d.y, 55, 54, skin == .tiger ? 0.21 : (far ? 0.53 : 0.46))
            light.round(d.x, d.y, 21, 16, far ? 0.42 : 0.6)
            let flat = flatness(leg, fore: fore)
            if skin == .siamese && flat > 0 {
                // The creases rise from the sole on a planted foot.
                for offset: CGFloat in [-16, -4] {
                    stroke(path(d.x + offset, d.y + 15)
                        .q(d.x + offset + 5, d.y + 6, d.x + offset - 2, d.y - 3),
                           0x351619, 1.5, 0.90 * flat)
                }
                stroke(path(d.x - 21, d.y + 9).q(d.x - 21, d.y - 4, d.x - 9, d.y - 9),
                       0xffce7c, 2, 0.82 * flat)
                g.setAlpha(1 - flat)
            }
            // Rotate a planted paw through the front view instead of
            // changing the sign of a zero-length toe vector.
            let side = p.tigerAxis ?? (1 - p.chestDepth)
            let toward = (1 - side * side) * flat
            let angle = atan2((d.y - c.y) * (1 - flat) + 30 * toward,
                              (d.x - c.x) * (1 - flat) - 30 * flat * side)
            g.translateBy(x: d.x - 9 * flat * side, y: d.y)
            g.rotate(by: angle)
            for shift: CGFloat in [-4, 4] {
                stroke(path(14, shift).q(8, shift - 4, 2, shift + 1), 0x3b1613, 1.45, 0.95)
            }
            stroke(path(4, 13).q(12, 11, 13, 6), 0xffbe68, 1.9, 0.88)
        }
    }

    func tail(wrapping: Bool = false) {
        let h = p.hip
        let t = p.tailTip
        let yaw = p.tigerAxis ?? (1 - p.chestDepth)
        let root = point(h.x + 14 * yaw, h.y - 19)
        // Split the jump curve at half time so landing, sprint and walk
        // all have two cubic spans with a common tangent at the bend.
        let curl = p.walkCurl
        let sway = 1.41 * time
        let hook = 20 * sin(sway - 0.39)
        let rise = 6 * cos(sway - 0.62)
        func blend(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
            point(a.x + (x*yaw-a.x)*curl, a.y + (y-a.y)*curl)
        }
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { point((a.x+b.x)/2,(a.y+b.y)/2) }
        let a, b, center, c, d: CGPoint
        if let jump {
            let m = mid(p.tailBend, jump.curl)
            a = mid(root,p.tailBend)
            d = mid(jump.curl,t)
            b = mid(a,m)
            c = mid(m,d)
            center = mid(b,c)
        } else {
            let stretch = p.running * max(0, sin(p.phase * 2 * .pi))
            let arch = 49 - stretch * 36
            let dx = (t.x - root.x) * 0.22
            let midX = (root.x + t.x) * 0.40 + 0.2 * p.tailBend.x
            let midY = (root.y + t.y) * 0.40 + 0.2 * p.tailBend.y + 6
            let slope = min(77, max(13, (root.y - t.y) * 0.48))
            a = point(root.x + dx, root.y + arch)
            b = point(midX - dx * 0.46, midY + slope)
            center = point(midX,midY)
            c = point(midX + dx * 0.46, midY - slope)
            d = point(t.x - 8 * yaw,t.y - 69)
        }
        let swing = 15 * sin(sway + 0.35)
        var base = path(root.x,root.y)
        base.addCurve(to: blend(center,205+swing,116+rise),
                      control1: blend(a,174,234), control2: blend(b,187+swing,185+rise))
        let tipHeight: CGFloat = p.siameseGait ? 89 : 99
        let hookHeight: CGFloat = p.siameseGait ? 15 : 35
        base.addCurve(to: blend(t,294+hook+9*sin(sway-1.12),tipHeight+rise),
                      control1: blend(c,223+swing,47+rise), control2: blend(d,313+hook,hookHeight+rise))
        if p.seatedTail.count == 7 {
            // Keep the same flowing tail when the hindquarters fold. Its
            // last arc crosses in front only after reaching the floor.
            let nodes = p.seatedTail
            let start = wrapping ? 2 : 0
            base = CGMutablePath()
            base.move(to: nodes[start])
            for i in start..<6 {
                let a = nodes[max(0,i-1)], b = nodes[i], c = nodes[i+1], d = nodes[min(6,i+2)]
                base.c(b.x+(c.x-a.x)/6,b.y+(c.y-a.y)/6,c.x-(d.x-b.x)/6,c.y-(d.y-b.y)/6,c.x,c.y)
            }
        }
        g.saveGState()
        defer { g.restoreGState() }
        if wrapping { g.clip(to: CGRect(x: -124, y: 400, width: 222, height: 98)) }
        let tail = base.copy(strokingWithWidth: 36 - 5*curl, lineCap: .round, lineJoin: .round, miterLimit: 2)
        shade(tail, skin.ramp(.tail, [0x995340, 0x633325, 0x804331, 0x502219]), t.x, t.y - 46, h.x, h.y)
        inside(tail) {
            skin.tailRings(g, line: base, radius: 20)
            g.translateBy(x: 0, y: -16)
            stroke(base, 0xffc670, 3.7, 0.89)
        }
        stroke(tail, 0x6b2a21, 1.45)
    }

    func ruff() {
        if let yaw = p.tigerAxis { tigerRuff(axis: yaw); return }
        if skin == .siamese {
            let side = 1 - p.chestDepth
            let x = p.shoulder.x - 42 * side
            let y = p.shoulder.y
            let a = p.head
            let bib = path(a.x-43,a.y-13)
                .c(a.x-32,a.y+20,x-61,y-37,x-60,y+10)
                .l(x-48,y+2).q(x-55,y+21,x-36,y+37)
                .l(x-39,y+19).q(x-31,y+44,x-12,y+50)
                .l(x-17,y+36).q(x-7,y+49,x,y+61)
                .q(x+11,y+45,x+17,y+32).l(x+15,y+48)
                .q(x+34,y+36,x+38,y+20).l(x+39,y+33)
                .q(x+56,y+17,x+52,y-5)
                .c(x+54,y-22,a.x+49,a.y+12,a.x+58,a.y-12)
            shade(bib, [0xa75a50,0xf4ba8e,0xffeac2,0xffefcf,0xe7a275], a.x,a.y-12,x,y+64)
            inside(bib) {
                fill(path(x-40,y-15).q(x-46,y+21,x-17,y+46)
                    .q(x-34,y+6,x-27,y-15),0xba6047,0.26)
                fill(path(x+41,y-29).q(x+15,y+17,x+19,y+45)
                    .q(x+52,y+19,x+41,y-29),0xc06850,0.26)
                fill(path(x-16,y-9).q(x-22,y+17,x-2,y+38)
                    .q(x+14,y+9,x+29,y-12).q(x+2,y+14,x-16,y-9),0xfff8dc,0.83)
            }
            stroke(bib,0xa85640,1.55,0.9)
            return
        }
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
        shade(mane, skin.ramp(skin.bib, [0xad675c, 0xffdbaf, 0xffeccb, 0xf3b384]), x, y, a.x - 42, a.y + 54)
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
        // At frontal yaw the nose sits at x=370 in a face drawn about
        // x=397 at half scale. Centre it on the projected skull.
        g.translateBy(x: p.head.x + 13.5 * p.chestDepth, y: p.head.y)
        g.rotate(by: p.headTilt)
        g.rotate(by: jump?.pitch ?? (-0.032 * p.running + 0.036 * p.running * sin(2 * .pi * p.phase)))
        // Reverse the roll with the direction of travel, not the entire head.
        if let yaw = p.tigerAxis { g.rotate(by: -0.084 * (1-yaw)) }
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

extension SiameseRunArt {
    /// Belly follows the spine. The two short bars rotate with the upper
    /// foreleg, clipped to its own contour even when the wrist doubles back.
    private func tigerCoat(body: CGPath, front: CGPath) {
        let s = p.shoulder, h = p.hip, w = p.waist
        inside(body) {
            let dx = h.x - s.x
            guard abs(dx) > 1 else { return }
            let weight = min(1, abs(dx) / 72)
            g.setAlpha(weight * weight)
            g.translateBy(x: s.x, y: 0)
            g.scaleBy(x: dx < 0 ? -1 : 1, y: 1)
            VectorCatSkin.tiger.flank(in: g, shoulder: point(0,s.y), hip: point(abs(dx),h.y), depth: 69)
            let belly = path(6,s.y+66)
            let middle = abs(dx) * 0.5
            belly.addCurve(to: point(abs(dx)*0.82,h.y+30), control1: point(middle*0.64,s.y+9),
                           control2: point(middle*1.3,w.y+44))
            belly.addQuadCurve(to: point(abs(dx)*0.60,h.y+82),control: point(abs(dx)*0.61,h.y+38))
            belly.addQuadCurve(to: point(12,s.y+62),control: point(middle,s.y+89))
            // Run the ivory into the rib shadow, not across the leg.
            inside(belly) {
                let y = (s.y+h.y)*0.32 + w.y*0.36
                glow(middle,y+48,middle*1.16,43,0xfff9e0,0.98*weight)
                glow(middle,y+64,middle,40,0xfff0d2,0.96*weight)
            }
        }
        let a = p.front.root, b = p.front.joint
        inside(front) {
            g.translateBy(x: a.x, y: a.y)
            g.rotate(by: atan2(a.x - b.x, b.y - a.y))
            let length = min(95,max(60,hypot(b.x-a.x,b.y-a.y)))
            for (offset,width): (CGFloat,CGFloat) in [(0.71,33),(0.91,27)] {
                let y = length*offset
                let bar = path(-width,y-6)
                bar.addQuadCurve(to: point(width*0.70,y-5), control: point(0,y-17))
                bar.addQuadCurve(to: point(-width,y+3), control: point(0,y-9))
                fill(bar,0x46262c,0.79)
            }
        }
    }

    private func tigerRuff(axis: CGFloat) {
        let s = p.shoulder, head = p.head
        let x = s.x - 42*axis, y = s.y
        let bib = path(head.x-46,head.y-9)
        bib.addCurve(to: point(x-54,y+15), control1: point(head.x-32,head.y+23),control2: point(x-65,y-35))
        bib.l(x-41,y+4).q(x-45,y+23,x-32,y+37).l(x-30,y+22)
            .q(x-26,y+43,x-8,y+51).l(x-11,y+35)
            .q(x-8,y+49,x+5,y+58).q(x+21,y+42,x+24,y+24)
            .l(x+24,y+40).q(x+41,y+26,x+39,y+13)
            .l(x+45,y+26).q(x+56,y+14,x+53,y+2)
        bib.addCurve(to: point(head.x+55,head.y-11),control1: point(x+61,y-24),control2: point(head.x+47,head.y+7))
        shade(bib, [0xb9745b,0xffdfc6,0xfffaef,0xffefd3,0xe8b18d], head.x,head.y-24,x,y+55)
        stroke(bib,0xc37151,1.2,0.64)
    }
}

extension CGContext {
    // Interpolate premultiplied ink in isolation. Two source-over passes
    // would make opaque fur translucent at the midpoint.
    func mixSiameseInk(_ amount: CGFloat, first: () -> Void, second: () -> Void) {
        if amount <= 0 { first(); return }
        if amount >= 1 { second(); return }
        saveGState()
        beginTransparencyLayer(auxiliaryInfo: nil)
        setAlpha(1 - amount)
        beginTransparencyLayer(auxiliaryInfo: nil)
        first()
        endTransparencyLayer()
        setAlpha(amount)
        setBlendMode(.plusLighter)
        beginTransparencyLayer(auxiliaryInfo: nil)
        second()
        endTransparencyLayer()
        endTransparencyLayer()
        restoreGState()
    }
}
