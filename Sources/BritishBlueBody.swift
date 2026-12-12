import AppKit

// MARK: - 键盘前的坐姿

extension CatRig {
    func drawDeskHead(in ctx: CGContext, center: CGPoint, physics: CatPhysics) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: physics.headTilt.value)
        let face = Expression(physics)
        if let art {
            art.seated.head(in: ctx, face: face, color: customEye)
            ctx.restoreGState()
            return
        }
        ctx.scaleBy(x: deskHeadScale.width, y: deskHeadScale.height)
        drawHead(in: ctx, face: face)
        drawFeatures(in: ctx, face: face)
        ctx.restoreGState()
    }

    /// 直接用静止骨架绘制，避免裁掉尾尖、引入键盘或改动当前选项。
    func thumbnail() -> CGImage? {
        let size = 360
        guard let ctx = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        let physics = CatPhysics()
        let seat = CatPhysics.seatAnchor
        var center = Self.center(physics, seatX: seat.x, breath: 0)
        center.y += shortDrop
        // 长耳预留顶部空间，所有缩略图共用同一条脚底线。
        let scale: CGFloat
        let axis: CGFloat
        if let front = art?.seated {
            let width = front.bounds.width * front.unit
            let height = front.bounds.height * front.unit
            scale = min(338 / width, 332 / height)
            axis = 180 + (front.eyes.x - front.bounds.midX) * front.unit * scale
        } else {
            scale = min(2, 340 / (158 - shortDrop))
            axis = breed == .blue ? 168 : 158
        }
        ctx.translateBy(x: axis - seat.x * scale, y: 14 + (seat.y + 11) * scale)
        ctx.scaleBy(x: scale, y: -scale)
        if let art {
            art.seated.body(in: ctx, feet: CGPoint(x: seat.x, y: seat.y + 11), center: center)
            drawDeskHead(in: ctx, center: center, physics: physics)
            return ctx.makeImage()
        }
        _ = drawBody(in: ctx, seat: seat, center: center, physics: physics)
        drawDeskHead(in: ctx, center: center, physics: physics)
        drawForelegs(in: ctx, physics: nil, seat: seat)
        return ctx.makeImage()
    }

    private func drawVectorBody(in ctx: CGContext, transform: CGAffineTransform, center: CGPoint, sway: CGFloat) {
        ctx.saveGState()
        ctx.concatenate(transform)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let body = seatedOutline()
        paint(body, in: ctx, color: fur, border: 1.15)
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        coat(in: ctx, bounds: CGRect(x: -56, y: -89, width: 112, height: 90), side: false)
        chestShadow(in: ctx, center: center, transform: transform)
        ctx.restoreGState()
        drawHaunches(in: ctx)
        if breed == .blue { drawTail(in: ctx, sway: sway) } else { curledTail(in: ctx, sway: sway) }
        ctx.restoreGState()
    }

    /// 漫游坐下时没有键盘物理状态，只保留尾巴轻摆。
    func drawBody(
        in ctx: CGContext, seat: CGPoint, center: CGPoint, physics: CatPhysics?, restTime: CGFloat = 0
    ) -> CatRenderer.NeckSilhouette {
        let squash = physics?.bodySquash.value ?? 1
        let tilt = physics?.bodyTilt.value ?? 0
        let sway = physics.map { sin($0.tailPhase) * min(2, $0.tailAmplitude) } ?? sin(restTime * 2)
        let base = CGPoint(x: seat.x, y: seat.y + 11)
        let transform = CGAffineTransform(translationX: base.x, y: base.y)
            .rotated(by: tilt)
            .scaledBy(x: 0.95 * build * (1 + (1 - squash) * 0.45), y: (1.16 - shortDrop / 90) * squash)
        if let art {
            art.seated.typing(in: ctx, feet: base, center: center, tilt: physics?.headTilt.value ?? 0, rig: self)
        } else {
            drawVectorBody(in: ctx, transform: transform, center: center, sway: sway)
        }
        func point(_ horizontal: CGFloat, _ vertical: CGFloat) -> CGPoint {
            CGPoint(x: horizontal, y: vertical).applying(transform)
        }
        return CatRenderer.NeckSilhouette(
            leftCurve: (point(-29, -90), point(-41, -83), point(-47, -71), point(-48, -60)),
            rightCurve: (point(29, -90), point(41, -83), point(47, -71), point(48, -60)),
            isWedge: false
        )
    }

    /// 漫游坐下时收回前爪，尾巴绕在身后侧。脚底仍对齐漫游落点。
    func drawRestingBody(in ctx: CGContext, feet: CGPoint, center: CGPoint, time: CGFloat, tilt: CGFloat) {
        let unit = CatRenderer.walkerArtScale
        ctx.saveGState()
        ctx.translateBy(x: feet.x, y: feet.y)
        if let art {
            ctx.scaleBy(x: 1 / unit, y: 1 / unit)
            art.seated.body(
                in: ctx,
                feet: .zero,
                center: CGPoint(x: (center.x - feet.x) * unit, y: (center.y - feet.y) * unit),
                tilt: tilt
            )
            ctx.restoreGState()
            return
        }
        ctx.scaleBy(x: -1 / unit, y: 1 / unit)
        let seat = CGPoint(x: 0, y: -11)
        let chin = CGPoint(x: (feet.x - center.x) * unit, y: (center.y - feet.y) * unit)
        _ = drawBody(in: ctx, seat: seat, center: chin, physics: nil, restTime: time)
        drawForelegs(in: ctx, physics: nil, seat: seat)
        ctx.restoreGState()
    }

    private func seatedOutline() -> CGPath {
        if art != nil { return sittingContour() }
        let body = CGMutablePath()
        body.move(to: CGPoint(x: -29, y: -90))
        body.addCurve(
            to: CGPoint(x: -48, y: -60),
            control1: CGPoint(x: -41, y: -83),
            control2: CGPoint(x: -47, y: -71)
        )
        body.addCurve(
            to: CGPoint(x: -41, y: -3),
            control1: CGPoint(x: -68, y: -43),
            control2: CGPoint(x: -59, y: -10)
        )
        body.addQuadCurve(to: CGPoint(x: 41, y: -3), control: CGPoint(x: 0, y: 1))
        body.addCurve(to: CGPoint(x: 48, y: -60), control1: CGPoint(x: 59, y: -10), control2: CGPoint(x: 68, y: -43))
        body.addCurve(to: CGPoint(x: 29, y: -90), control1: CGPoint(x: 47, y: -71), control2: CGPoint(x: 41, y: -83))
        body.closeSubpath()
        return body
    }

    private func chestShadow(in ctx: CGContext, center: CGPoint, transform: CGAffineTransform) {
        let chest = CGMutablePath()
        chest.move(to: CGPoint(x: -24, y: -42))
        chest.addQuadCurve(to: CGPoint(x: 24, y: -42), control: CGPoint(x: 0, y: -26))
        chest.addLine(to: CGPoint(x: 20, y: -1))
        chest.addLine(to: CGPoint(x: -20, y: -1))
        paint(chest, in: ctx, color: breed == .blue ? shade.withAlphaComponent(0.68) : ink.withAlphaComponent(0.09))
        let chin = CGPoint(x: center.x, y: center.y + 10).applying(transform.inverted())
        ctx.setFillColor((breed == .blue ? shade : ink.withAlphaComponent(0.13)).cgColor)
        ctx.fillEllipse(in: CGRect(x: chin.x - 51, y: chin.y - 38, width: 102, height: 76))
    }

    private func drawHaunches(in ctx: CGContext) {
        for side: CGFloat in [-1, 1] {
            withSide(side, in: ctx) {
                let haunch = CGMutablePath()
                haunch.move(to: CGPoint(x: 44, y: -46))
                haunch.addCurve(to: CGPoint(x: 55, y: -19), control1: CGPoint(x: 33, y: -26),
                                control2: CGPoint(x: 32, y: -1))
                haunch.addQuadCurve(to: CGPoint(x: 23, y: -3), control: CGPoint(x: 49, y: 0))
                paint(haunch, in: ctx, color: shade)
                let foot = CGMutablePath()
                foot.move(to: CGPoint(x: 20, y: -1))
                foot.addCurve(to: CGPoint(x: 43, y: -3), control1: CGPoint(x: 33, y: -1),
                              control2: CGPoint(x: 41, y: 1))
                foot.addCurve(to: CGPoint(x: 22, y: -11), control1: CGPoint(x: 47, y: -14),
                              control2: CGPoint(x: 31, y: -19))
                paint(foot, in: ctx, color: pawTint, border: 0.85)
                toes(in: ctx, center: CGPoint(x: 33, y: -2))
            }
        }
    }

    private func drawTail(in ctx: CGContext, sway: CGFloat) {
        let tail = CGMutablePath()
        tail.move(to: CGPoint(x: 56, y: -40))
        tail.addCurve(to: CGPoint(x: 42 + sway * 3, y: 0), control1: CGPoint(x: 79, y: -33),
                      control2: CGPoint(x: 74, y: 0))
        tail.addCurve(to: CGPoint(x: 22 + sway * 3, y: -12), control1: CGPoint(x: 30 + sway * 3, y: 0),
                      control2: CGPoint(x: 22 + sway * 3, y: -4))
        tail.addCurve(to: CGPoint(x: 56, y: -40), control1: CGPoint(x: 23 + sway * 3, y: -34 - sway * 4),
                      control2: CGPoint(x: 58, y: -20 + sway * 2))
        paint(tail, in: ctx, color: fur, border: 1.05)
        ctx.saveGState()
        ctx.addPath(tail)
        ctx.clip()
        furLight(in: ctx, center: CGPoint(x: 54, y: -32), radius: 38)
        let bottom = CGMutablePath()
        bottom.move(to: CGPoint(x: 20, y: -18))
        bottom.addCurve(to: CGPoint(x: 71, y: -28), control1: CGPoint(x: 26, y: -1), control2: CGPoint(x: 66, y: -1))
        bottom.addLine(to: CGPoint(x: 76, y: 2))
        bottom.addLine(to: CGPoint(x: 20, y: 2))
        paint(bottom, in: ctx, color: shade)
        ctx.restoreGState()
    }

    private func toes(in ctx: CGContext, center: CGPoint) {
        for side: CGFloat in [-1, 1] {
            let crease = CGMutablePath()
            crease.move(to: CGPoint(x: center.x + side * 5.8, y: center.y))
            crease.addQuadCurve(to: CGPoint(x: center.x + side * 5.1, y: center.y - 9.5),
                                control: CGPoint(x: center.x + side * 7, y: center.y - 3.2))
            stroke(crease, in: ctx, width: 0.65)
        }
    }

    func drawForelegs(in ctx: CGContext, physics: CatPhysics?, seat: CGPoint) {
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for side: CGFloat in [-1, 1] {
            let end: CGPoint
            if let physics {
                let target = side < 0 ? physics.leftPaw.point : physics.rightPaw.point
                end = Self.pawContact(target: target, side: side, physics: physics)
            } else {
                end = CGPoint(x: seat.x + side * 15 * limb, y: seat.y + 11 - 8.5 * limb)
            }
            let shoulder = CGPoint(x: seat.x + side * 23 * build + (physics?.bodyTilt.value ?? 0) * 42,
                                   y: seat.y + shortDrop * 0.65 - 45 * (physics?.bodySquash.value ?? 1))
            drawForeleg(in: ctx, shoulder: shoulder, end: end, side: side)
        }
        if breed.tuft, art == nil {
            ctx.translateBy(x: seat.x, y: seat.y + 11)
            ctx.rotate(by: physics?.bodyTilt.value ?? 0)
            ctx.scaleBy(x: build * 0.94, y: (1.16 - shortDrop / 90) * (physics?.bodySquash.value ?? 1))
            ruff(in: ctx)
        }
        ctx.restoreGState()
    }

    /// 相邻键由两爪内侧的趾尖按住，手腕保持间距。离开桌面后交还给原来的动作。
    static func pawContact(target: CGPoint, side: CGFloat, physics: CatPhysics) -> CGPoint {
        let left = physics.leftPaw.point
        let right = physics.rightPaw.point
        let onDesk = min(1, max(0, (min(left.y, right.y) - 202) / 14))
        let spread = min(14, max(0, (36 - (right.x - left.x)) * 0.5))
        let drop = min(1, max(0, (target.y - 218) / 6)) * min(1, max(0, (target.x - 99) / 17))
        return CGPoint(x: target.x + side * spread * onDesk, y: target.y - 6.5 * drop)
    }

    /// 让肩头的毛色从胸口自然过渡到前腿，爪尖保持实色。
    private func blendShoulder(in ctx: CGContext, length: CGFloat) {
        let colors = [NSColor.clear.cgColor, NSColor.white.cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                        locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.setBlendMode(.destinationIn)
        ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: -3),
                               end: CGPoint(x: 0, y: min(16, length * 0.3)),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    private func drawForeleg(in ctx: CGContext, shoulder: CGPoint, end: CGPoint, side: CGFloat) {
        // 腕部沿肩爪连线旋转，抬到嘴旁或伸向鼠标时仍是一条闭合轮廓。
        ctx.saveGState()
        ctx.translateBy(x: shoulder.x, y: shoulder.y)
        let delta = CGPoint(x: end.x - shoulder.x, y: end.y - shoulder.y)
        let angle = -atan2(delta.x, delta.y)
        // 站稳时爪底平放，伸到远端时才随手臂旋转。
        let rotation = angle * min(1, abs(angle) * 0.65)
        let wristPoint = delta.applying(CGAffineTransform(rotationAngle: -rotation))
        ctx.rotate(by: rotation)
        // 爪子与站姿同宽，反算腕点以免缩放改变键帽落点。
        let scale: CGFloat = 0.82 * limb
        ctx.scaleBy(x: side * scale, y: scale)
        let length = wristPoint.y / scale
        let offset = wristPoint.x * side / scale
        ctx.translateBy(x: offset, y: 0)
        let leg = CGMutablePath()
        leg.move(to: CGPoint(x: -17 - offset, y: 3))
        leg.addCurve(to: CGPoint(x: -14, y: length - 7), control1: CGPoint(x: -9 - offset, y: 5),
                     control2: CGPoint(x: -14 - offset * 0.15, y: length * 0.58))
        leg.addCurve(to: CGPoint(x: -7, y: length + 9), control1: CGPoint(x: -20, y: length - 1),
                     control2: CGPoint(x: -18, y: length + 10))
        leg.addCurve(to: CGPoint(x: 7, y: length + 9), control1: CGPoint(x: -4, y: length + 11),
                     control2: CGPoint(x: 5, y: length + 11))
        leg.addCurve(to: CGPoint(x: 15, y: length - 5), control1: CGPoint(x: 16, y: length + 10),
                     control2: CGPoint(x: 19, y: length + 3))
        leg.addCurve(to: CGPoint(x: 21 - offset, y: -3), control1: CGPoint(x: 22, y: length * 0.64),
                     control2: CGPoint(x: 24 - offset, y: length * 0.35))
        if breed != .blue {
            ctx.beginTransparencyLayer(in: leg.boundingBox.insetBy(dx: -2, dy: -2), auxiliaryInfo: nil)
        }
        paint(leg, in: ctx, color: fur)
        ctx.saveGState()
        ctx.addPath(leg)
        ctx.clip()
        legMarkings(in: ctx, length: length, offset: offset)
        furLight(in: ctx, center: CGPoint(x: -3, y: length - 15), radius: 31)
        let bottom = CGRect(x: -19, y: length + 6, width: 38, height: 9)
        ctx.setFillColor(shade.withAlphaComponent(0.58).cgColor)
        ctx.fillEllipse(in: bottom)
        ctx.restoreGState()
        stroke(leg, in: ctx, width: 1)
        if breed != .blue {
            blendShoulder(in: ctx, length: length)
            ctx.endTransparencyLayer()
        }
        toes(in: ctx, center: CGPoint(x: 0, y: length + 9))
        let wrist = CGMutablePath()
        wrist.move(to: CGPoint(x: -10, y: length - 8))
        wrist.addQuadCurve(to: CGPoint(x: 9, y: length - 8), control: CGPoint(x: 0, y: length - 13))
        stroke(wrist, in: ctx, width: 0.65, color: shade)
        ctx.restoreGState()
    }
}

extension CatRig {
    /// 坐下时肩带收窄、后腿向外摊开。短腿猫降低胸口，长毛猫的侧腹延伸到脚面。
    func sittingContour() -> CGPath {
        let body = CGMutablePath()
        let lean = max(0, 1 - chestDepth)
        let fluff: CGFloat = breed.tuft ? 6 : 0
        let neck = 32 - lean * 38 + fluff
        let shoulder = 48 - lean * 46 + fluff
        let hip = 58 + fluff - lean * 10
        let height: CGFloat = breed == .cream ? 46 : 61
        body.begin(-neck, -91)
        body.arcTo(-shoulder, -78, -shoulder, -height)
        body.addCurve(to: CGPoint(x: -41, y: -3), control1: CGPoint(x: -hip - 9, y: -46),
                      control2: CGPoint(x: -hip, y: -10))
        body.arcTo(0, 1, 41, -3)
        body.addCurve(to: CGPoint(x: shoulder, y: -height), control1: CGPoint(x: hip, y: -10),
                      control2: CGPoint(x: hip + 9, y: -46))
        body.arcTo(shoulder, -78, neck, -91)
        body.closeSubpath()
        return body
    }
}
