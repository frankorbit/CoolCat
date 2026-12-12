import AppKit

extension CatRenderer {
    static func drawBritishHead(
        in ctx: CGContext, blue: CatRig, pose: WalkerPose, palette: WalkerPalette,
        expression: CatRig.Expression
    ) {
        var face = expression
        let yaw = face.yaw
        face.pitch = pose.feedAge == nil ? 0 : 0.32
        let sleeping = pose.pose == .curl && (pose.asleep || pose.curl > 0.35)
        face.closure = pose.blink || pose.pose == .land || sleeping ? 1 : 0
        if pose.pose != .peek {
            face.pupils = CGVector(dx: pose.gaze.pupils.dx * 3 + yaw * 0.38, dy: pose.gaze.pupils.dy * 3)
        }
        face.dilation = pose.hunting || pose.pose == .stalk || pose.pose == .wiggle ? 1.25 : 1
        if let art = blue.art {
            art.walkerHead(in: ctx, face: face, pose: pose, color: blue.customEye)
            if !needsWalkerDecor(pose) { return }
        }
        let radius = walkerHeadRadius()
        let scale = radius / 46
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        let lobes = injuryLobes(rad: 46, faceX: yaw * 13, injuries: pose.injuries)
        let skull = blue.art != nil ? blue.headPath(face) : blue.drawHead(in: ctx, face: face, lobes: lobes)
        if !pose.injuries.isEmpty {
            ctx.saveGState()
            ctx.addPath(skull)
            for lobe in lobes {
                ctx.addPath(lobe)
            }
            ctx.clip()
            drawInjuryTints(in: ctx, rad: 46, faceX: yaw * 13, injuries: pose.injuries)
            ctx.restoreGState()
        }
        if blue.art == nil { blue.drawFeatures(in: ctx, face: face) }
        ctx.restoreGState()
        guard needsWalkerDecor(pose) else { return }
        let eyes = [CGFloat(-1), 1].map { side in
            let center = CGPoint(x: (11.2 * yaw + side * 17.6) * scale,
                                 y: (face.pitch * 9 + (face.gait ? 4.6 : 0)) * scale)
            return EyeShape(center: center, radiusX: 9.5 * scale, radiusY: 9.5 * scale)
        }
        var transform = CGAffineTransform(scaleX: scale, y: scale)
        let head = ([skull] + lobes).compactMap { $0.copy(using: &transform) }
        let ear = CGPath(ellipseIn: CGRect(x: yaw >= 0 ? 11 : -31, y: -28, width: 20, height: 16), transform: nil)
        if pose.injuries.contains(.blackEye) {
            let bruise = eyes[yaw >= 0 ? 1 : 0]
            drawBruise(around: bruise, clip: head, in: ctx)
            drawSwollenLid(over: bruise, fur: blue.fur, outline: blue.ink, in: ctx)
        }
        let layout = WalkerHeadLayout(radius: radius, yaw: yaw, earPin: face.fold, eyes: eyes,
                                      faceX: yaw * 13 * scale, shape: head, farEar: ear)
        drawWalkerDecor(in: ctx, pose: pose, pal: palette, layout: layout)
    }
}

extension CatRig {
    /// 此时已裁剪到躯干，阴影随步态伸缩。
    func drawWalkerShadows(in ctx: CGContext, profile: CGFloat, bodyHeight: CGFloat, torsoHalf: CGFloat) {
        ctx.setFillColor(ink.withAlphaComponent(0.28).cgColor)
        ctx.fillEllipse(in: CGRect(x: 15 * profile - 34, y: -bodyHeight - 39, width: 78, height: 57))
        let belly = CGMutablePath()
        let extent = torsoHalf * 1.3
        belly.move(to: CGPoint(x: -extent, y: 4))
        belly.addQuadCurve(to: CGPoint(x: extent, y: 4), control: CGPoint(x: 0, y: bodyHeight * 1.32))
        belly.addLine(to: CGPoint(x: extent, y: bodyHeight * 1.2))
        belly.addLine(to: CGPoint(x: -extent, y: bodyHeight * 1.2))
        ctx.addPath(belly)
        ctx.fillPath()
    }
}

extension CatRenderer {
    static func drawBritishStride(
        in ctx: CGContext, blue: CatRig, gait: CatRig.Gait,
        palette: WalkerPalette, headYaw: CGFloat
    ) {
        let pose = gait.pose
        let scale = CatRig.Gait.scale
        let pitch = gait.jump.pitch * gait.profile
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if pitch != 0 {
            // 绕胸腹中心俯仰，头和围巾跟着肩膀移动，脚底仍以窗口轨迹为准。
            let pivot = CGPoint(x: walkerFeet.x, y: walkerFeet.y - 145 * scale)
            ctx.translateBy(x: pivot.x, y: pivot.y)
            ctx.rotate(by: pitch)
            ctx.translateBy(x: -pivot.x, y: -pivot.y)
        }
        ctx.saveGState()
        gait.place(in: ctx)
        blue.drawStride(in: ctx, gait: gait)
        ctx.restoreGState()

        let dance = pose.pose == .stand ? pose.musicBeat ?? 0 : 0
        var head = gait.headCenter(for: blue)
        head.y -= abs(sin(dance)) * 2
        let tuck = gait.rest?.tuck ?? 0
        if blue.art == nil { blue.mane(in: ctx, at: head, profile: gait.profile) }
        let back = CGPoint(x: head.x - 27 - 7 * gait.profile, y: head.y + 20 - 8 * tuck)
        let front = CGPoint(x: head.x + 18, y: head.y + 24)
        drawWalkerNeckAccessory(in: ctx, back: back, front: front,
                                control: CGPoint(x: head.x, y: head.y + 49 - 22 * tuck),
                                bellT: 0.68, tailEnd: CGPoint(
                                    x: back.x - 12 * gait.profile,
                                    y: back.y + 22 - 6 * tuck
                                ),
                                tailControl: CGPoint(x: back.x, y: back.y + 12),
                                pose: pose, rBlend: gait.running, mBlend: gait.moving)
        ctx.saveGState()
        if gait.rest != nil { clipRestingRuff(in: ctx, head: head) }
        ctx.translateBy(x: head.x, y: head.y)
        let petTilt = pose.petting > 0.05 ? sin(pose.time * 7) * 0.08 : 0
        let tilt = (blue.art == nil ? blue.tilt : 0) * gait.profile + pose.gaze.tilt
        ctx.rotate(by: tilt + tuck * 0.21 + sin(dance) * 0.13 + petTilt - pitch * 0.58)
        ctx.scaleBy(x: CatRig.headAspect.width, y: CatRig.headAspect.height)
        var expression = CatRig.Expression()
        expression.gait = true
        let look = (headYaw + gait.lean * 0.45) * (blue.breed == .blue ? 1 : 0.86)
        expression.yaw = min(1.19, max(-1.19, look * (0.66 + 0.53 * pose.gaze.yaw))) * (1 - tuck)
        expression.smiling = pose.petting > 0.1
        expression.fold = gait.running * 0.22 + gait.jump.sweep * 0.12
        drawBritishHead(in: ctx, blue: blue, pose: pose, palette: palette, expression: expression)
        ctx.restoreGState()
        if let rest = gait.rest {
            gait.place(in: ctx)
            blue.napTail(in: ctx, rest: rest, time: pose.time)
        }
    }
}

extension CatRig {
    func drawStride(in ctx: CGContext, gait: Gait) {
        ctx.saveGState()
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        drawTrailingTail(in: ctx, gait: gait)
        // 近前腿和远后腿始终处于最前和最后。朝向镜头时，胸口先挡住近胯，再露出远肩。

        drawLeg(in: ctx, gait: gait, front: false, near: false)
        let chest = gait.chestExposure
        // 折腿后跗关节藏在腹部后面，避免从尾根上方穿出。
        let hip = art == nil ? gait.hipOcclusion : max(gait.hipOcclusion, gait.rest?.fold ?? 0)
        if hip == 1 { drawLeg(in: ctx, gait: gait, front: false, near: true) }
        if chest == 0 { drawLeg(in: ctx, gait: gait, front: true, near: false) }
        let torso = drawTorso(in: ctx, gait: gait)
        if hip < 1 {
            ctx.saveGState()
            if hip > 0 {
                // 沿同一条腹线从爪向胯露出后腿。起点包含躯干描边的外半宽。
                let rise = 62 * (1 - hip) - 1.3
                var lift = CGAffineTransform(translationX: 0, y: -rise)
                ctx.addRect(ctx.boundingBoxOfClipPath)
                ctx.addPath(torso.copy(using: &lift) ?? torso)
                ctx.clip(using: .evenOdd)
            }
            drawLeg(in: ctx, gait: gait, front: false, near: true)
            ctx.restoreGState()
        }
        if chest > 0 {
            let shoulder = drawLeg(in: ctx, gait: gait, front: true, near: false)
            if chest < 1 { coverShoulder(in: ctx, gait: gait, leg: shoulder) }
        }
        drawLeg(in: ctx, gait: gait, front: true, near: true)
        // 长毛尾盖住后腿，尾尖收在颈毛后面。
        drawFoldedPlume(in: ctx, gait: gait)
        ctx.restoreGState()
    }

    /// 胸口仅遮住与远肩相交的部分。
    private func coverShoulder(in ctx: CGContext, gait: Gait, leg: CGPath) {
        let edge = 352 - 146 * gait.chestExposure
        let clip = CGMutablePath()
        clip.move(to: CGPoint(x: edge - 22, y: 240))
        clip.addCurve(to: CGPoint(x: edge - 48, y: 391),
                      control1: CGPoint(x: edge + 8, y: 302),
                      control2: CGPoint(x: edge + 16, y: 351))
        clip.addLine(to: CGPoint(x: edge - 200, y: 391))
        clip.addLine(to: CGPoint(x: edge - 200, y: 240))
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        let torso = drawTorso(in: ctx, gait: gait)
        ctx.addPath(leg)
        ctx.clip()
        ctx.addPath(torso)
        ctx.clip()
        stroke(clip, in: ctx, width: 3.6)
        ctx.restoreGState()
    }

    private func drawTorso(in ctx: CGContext, gait: Gait) -> CGPath {
        if let art { return art.torso(in: ctx, gait: gait, rig: self) }
        ctx.saveGState()
        let origin = 245 * (1 - gait.breadth) + gait.torsoOffset
        var transform = CGAffineTransform(translationX: origin, y: gait.compression + backY(0))
            .scaledBy(x: gait.breadth, y: chestDepth)
        ctx.concatenate(transform)
        let ripple = 3.4 * cos(gait.pose.phase * 2 - 0.25) * gait.walking
        let back = 202 - gait.running * sin(gait.pose.phase) * 7 + ripple
        let body = CGMutablePath()
        func point(_ sideX: CGFloat, _ sideY: CGFloat, _ frontX: CGFloat, _ frontY: CGFloat) -> CGPoint {
            CGPoint(x: frontX + (sideX - frontX) * gait.sideView, y: frontY + (sideY - frontY) * gait.sideView)
        }
        let rump = point(87, 300, 87, 287)
        body.move(to: rump)
        body.addCurve(to: point(187, back, 167, 185), control1: point(91, 238, 87, 221),
                      control2: point(120, back, 110, 185))
        body.addCurve(to: point(294, 198, 323, 185), control1: point(239, back, 220, 185),
                      control2: point(242, 228, 270, 185))
        body.addCurve(to: point(408, 235, 403, 287), control1: point(370, 144, 380, 185),
                      control2: point(414, 184, 403, 221))
        body.addCurve(to: point(229, 360, 245, 367), control1: point(400, 313, 403, 347),
                      control2: point(319, 362, 324, 367))
        body.addCurve(to: rump, control1: point(166, 361, 166, 367), control2: point(85, 335, 87, 347))
        paint(body, in: ctx, color: fur, border: 2.6)
        ctx.addPath(body)
        ctx.clip()
        flank(in: ctx, bounds: CGRect(x: 87, y: 195, width: 320, height: 165), profile: gait.profile)
        furLight(in: ctx, center: CGPoint(x: 241, y: 257), radius: 172)
        let belly = CGMutablePath()
        // 转正时将阴影起点移出臀线，避免露出阴影的尖角。
        let shift = 30 * gait.ease(0.10, 0.35)
        belly.move(to: point(116 - shift, 301 - shift * 0.4, 87, 321))
        belly.addCurve(to: point(410, 273, 403, 321), control1: point(146, 354, 148, 352),
                       control2: point(311, 369, 342, 352))
        belly.addLine(to: CGPoint(x: 410, y: 390))
        belly.addLine(to: CGPoint(x: 90, y: 390))
        paint(belly, in: ctx, color: breed == .blue ? shade.withAlphaComponent(0.76) : ink.withAlphaComponent(0.14))
        let headX = 245 + (gait.head.x - 245 - gait.torsoOffset) / gait.breadth
        ctx.setFillColor((breed == .blue ? shade.withAlphaComponent(0.76) : ink.withAlphaComponent(0.14)).cgColor)
        ctx.fillEllipse(in: CGRect(x: headX - 120, y: gait.head.y - gait.compression - 81, width: 241, height: 190))
        ctx.restoreGState()
        return body.copy(using: &transform) ?? body
    }

    func drawRaisedTail(in ctx: CGContext, gait: Gait) {
        if let art { return art.tail(in: ctx, gait: gait) }
        ctx.saveGState()
        let sway = sin(gait.pose.time * 3) * 9 + sin(gait.pose.phase) * 4
        // 尾根跟胯走，尾尖在胸口已经转过去后才扫过背后。
        let delay = gait.profile - 0.38 * gait.lean
        let tailX = 245 - 113 * gait.profile + 28 * gait.lean
        ctx.translateBy(x: tailX, y: backY(260 + 30 * (1 - gait.profile)) + gait.compression)
        let width = min(1, 0.80 + 0.20 * abs(delay))
        ctx.concatenate(CGAffineTransform(a: delay < 0 ? -width : width, b: 0, c: -0.14 * gait.lean,
                                          d: 1 - gait.running * 0.30 + 0.045 * abs(gait.lean), tx: 0, ty: 0))
        ctx.rotate(by: -gait.running * 0.37 - gait.jump.sweep * gait.profile * 0.48)
        let tail = CGMutablePath()
        let curl = min(1, abs(delay))
        if breed != .blue {
            breedTail(in: ctx, curl: curl, sway: sway)
            ctx.restoreGState()
            return
        }
        func point(_ bentX: CGFloat, _ bentY: CGFloat, _ straightX: CGFloat, _ straightY: CGFloat) -> CGPoint {
            CGPoint(x: straightX + curl * (bentX - straightX), y: straightY + curl * (bentY - straightY))
        }
        tail.move(to: point(-13, 0, -33, 0))
        tail.addCurve(to: point(3 + sway, -170, -33, -142), control1: point(-141, -21, -33, -50),
                      control2: point(-89 + sway, -179, -33, -105))
        tail.addCurve(to: point(10 + sway, -111, 33, -142), control1: point(48 + sway, -166, -33, -182),
                      control2: point(53 + sway, -125, 33, -182))
        tail.addCurve(to: point(7, -34, 33, 0), control1: point(-30 + sway, -99, 33, -105),
                      control2: point(-23, -45, 33, -50))
        tail.closeSubpath()
        paint(tail, in: ctx, color: fur, border: 2.5)
        ctx.addPath(tail)
        ctx.clip()
        furLight(in: ctx, center: CGPoint(x: -32, y: -119), radius: 109)
        let inside = CGMutablePath()
        inside.move(to: CGPoint(x: 33 + sway, y: -137))
        inside.addCurve(to: CGPoint(x: -10, y: -35), control1: CGPoint(x: 28 + sway, y: -94),
                        control2: CGPoint(x: -61 + sway, y: -147))
        inside.addLine(to: CGPoint(x: 44, y: -18))
        paint(inside, in: ctx, color: shade.withAlphaComponent(0.54 * curl))
        let shadow = CGMutablePath()
        shadow.move(to: CGPoint(x: -94, y: -85))
        shadow.addQuadCurve(to: CGPoint(x: -8, y: -28), control: CGPoint(x: -69, y: -14))
        shadow.addLine(to: CGPoint(x: 17, y: 11))
        shadow.addLine(to: CGPoint(x: -115, y: 0))
        paint(shadow, in: ctx, color: shade.withAlphaComponent(0.75 * curl))
        ctx.restoreGState()
    }
}

private extension CatRig {
    @discardableResult
    func drawLeg(in ctx: CGContext, gait: Gait, front: Bool, near: Bool) -> CGPath {
        let step = strideStep(gait, front: front, near: near)
        let foot = step.center
        let depthScale = front ? 1 : 0.78 + gait.sideView * 0.22
        let width = art?.pawScale(front: front) ?? limb.squareRoot()
        let scale = (1 - (art == nil ? 0.12 : 0) * gait.strideWeight) * depthScale * width
        let transform = CGAffineTransform(translationX: foot.x, y: foot.y - 9)
            .rotated(by: step.roll).translatedBy(x: 0, y: 9).scaledBy(x: scale, y: scale)
        let leg = legPath(gait: gait, front: front, near: near, foot: step, transform: transform)
        let shade = front ? (near ? 0 : 1 - gait.forelegLight) : (near ? gait.hindShadow : 1)
        let color = breed == .blue && shade > 0 ? fur
            .blended(withFraction: shade, of: HexColor.mix(fur, ink, 0.30)) : nil
        let fill = roundedJoint(leg, gait: gait, step: step, front: front, near: near)
        let coat = art.map { front ? $0.frontColor : $0.hindColor }
        let legBase = legColor(art: art, sample: coat)
        paint(fill, in: ctx, color: color ?? legBase)
        ctx.saveGState()
        ctx.addPath(fill)
        ctx.clip()
        if shade < 1 { furLight(in: ctx, center: CGPoint(x: 241, y: 257), radius: 172) }
        movingLegCoat(in: ctx, gait: gait, step: step, front: front, near: near)
        if near, let art { art.join(in: ctx, gait: gait, front: front) }
        ctx.concatenate(transform)
        drawSole(in: ctx, snow: gait.pose.pawSnow, turn: 1 - gait.sideView)
        ctx.restoreGState()
        stroke(leg, in: ctx, width: 2.4)
        if near, front, gait.pose.injuries.contains(.limp) {
            var local = transform
            let paw = CGPath(ellipseIn: CGRect(x: -27, y: -28, width: 55, height: 28), transform: &local)
            CatRenderer.drawLegBandage(on: (leg, paw), outline: ink, in: ctx)
        }
        return leg
    }

    func legPath(gait: Gait, front: Bool, near: Bool, foot: Step, transform: CGAffineTransform) -> CGPath {
        let (back, tip) = shoulder(gait, front: front, near: near, foot: foot)
        let reach = (foot.center.x - 302) / 62
        let weight = gait.strideWeight
        let leg = CGMutablePath()
        leg.move(to: back)
        func toe(_ horizontal: CGFloat, _ vertical: CGFloat) -> CGPoint {
            CGPoint(x: horizontal, y: vertical).applying(transform)
        }
        let turn = 1 - gait.sideView
        let wrist = toe(-28, -26)
        let stretch = min(1, max(0, foot.roll * 1.7)) * max(gait.running, gait.jump.sweep)
        func extended(_ point: CGPoint, to target: CGPoint) -> CGPoint {
            CGPoint(x: point.x + (target.x - point.x) * stretch, y: point.y + (target.y - point.y) * stretch)
        }
        let hock = hockCenter(gait, near: near, foot: foot)
        let bend = gait.rest?.fold ?? 0
        let tuck = gait.ease(0.05, 0.39)
        if front {
            let elbow = wrist.x - (breed == .blue ? 14 : 11) * (reach * weight * gait.sideView + foot.flex)
            leg.addCurve(to: wrist, control1: CGPoint(x: back.x - 3 * gait.sideView, y: back.y + 34 - 18 * bend),
                         control2: CGPoint(x: elbow, y: wrist.y - 26))
        } else {
            // 近后腿从前腿后方露出时，跗关节跟着臀部走，脚掌仍在原处。
            let curve = near && gait.travel > 0 ? gait.ease(0.30, 0.54) * (1 - gait.ease(0.54, 0.85)) : 0
            let width = art?.pawScale(front: false) ?? limb.squareRoot()
            let heel = extended(CGPoint(x: hock.x - 38 * width + 14 * tuck - 10 * curve, y: hock.y),
                                to: toe(-28, -45))
            let tangent = extended(CGPoint(x: hock.x - 42 * width + 14 * tuck - 17 * curve, y: hock.y - 15),
                                   to: toe(-28, -70))
            leg.addCurve(to: heel, control1: CGPoint(x: back.x - 2, y: back.y + 29), control2: tangent)
            let heelBend = extended(CGPoint(x: hock.x - 36 * width + 14 * tuck - 6 * curve, y: hock.y + 9),
                                    to: toe(-28, -39))
            leg.addCurve(to: wrist, control1: heelBend, control2: toe(-28, -36))
        }
        leg.addCurve(to: toe(-7, 0), control1: toe(-28, -7), control2: toe(-23, 0))
        leg.addCurve(to: toe(30, -13), control1: toe(17, 2), control2: toe(30, -1))
        let ankle = 16 + 10 * turn + 5 * stretch + bend * 4
        leg.addCurve(to: toe(ankle, -31), control1: toe(31, -24), control2: toe(ankle + 4, -27))
        if front {
            leg.addCurve(to: tip, control1: toe(14 + 12 * turn, -56 + bend * 21),
                         control2: CGPoint(x: tip.x - 7 * gait.sideView, y: tip.y + 25 - 14 * bend))
        } else {
            let joint = extended(CGPoint(x: hock.x + 7 + 15 * turn, y: hock.y + 1), to: toe(20, -48))
            let slope = (tip.x - joint.x) / max(32, joint.y - tip.y)
            leg.addCurve(to: joint, control1: toe(ankle - 3, -38),
                         control2: CGPoint(x: joint.x - slope * 5, y: joint.y + 5))
            leg.addCurve(to: tip, control1: CGPoint(x: joint.x + slope * 12, y: joint.y - 12),
                         control2: CGPoint(x: tip.x - 7, y: tip.y + 26))
        }
        return leg
    }

    func drawSole(in ctx: CGContext, snow: CGFloat, turn: CGFloat) {
        let rim = CGMutablePath()
        rim.move(to: CGPoint(x: -32, y: -20))
        rim.addQuadCurve(to: CGPoint(x: 33, y: -20), control: CGPoint(x: 0, y: 8))
        rim.addLine(to: CGPoint(x: 31, y: 6))
        rim.addLine(to: CGPoint(x: -32, y: 6))
        paint(rim, in: ctx, color: breed == .blue ? shade.withAlphaComponent(0.56) : ink.withAlphaComponent(0.17))
        if snow > 0 {
            ctx.setFillColor(NSColor.white.withAlphaComponent(snow * 0.78).cgColor)
            ctx.fillEllipse(in: CGRect(x: -32, y: -29, width: 65, height: 34))
        }
        let creases = CGMutablePath()
        creases.move(to: CGPoint(x: -4 - 5 * turn, y: 0))
        creases.addQuadCurve(to: CGPoint(x: -8, y: -19), control: CGPoint(x: 1 - 9 * turn, y: -11))
        creases.move(to: CGPoint(x: 15 - 6 * turn, y: -2))
        creases.addQuadCurve(to: CGPoint(x: 10, y: -18), control: CGPoint(x: 18 - 10 * turn, y: -12))
        creases.move(to: CGPoint(x: -5 - 6 * turn, y: -32))
        creases.addQuadCurve(to: CGPoint(x: 17 - 6 * turn, y: -34 + 2 * turn),
                             control: CGPoint(x: 5 - 5 * turn, y: -38))
        stroke(creases, in: ctx, width: 1.55, color: ink.withAlphaComponent(0.69))
    }
}
