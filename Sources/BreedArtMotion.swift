import AppKit

extension BreedArt {
    static let unit: CGFloat = 1.88

    func headPosition(_ gait: CatRig.Gait) -> CGPoint {
        let offset = (eyeLine.x - center) * Self.unit
        let height = 425 + (eyeLine.y - ground) * Self.unit
        return CGPoint(x: gait.head.x + (offset - 110) * gait.profile, y: gait.head.y + height - 172)
    }

    func walkerHead(
        in ctx: CGContext, face: CatRig.Expression, pose: CatRenderer.WalkerPose,
        color: NSColor?
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let scale = CatRig.headAspect
        if pose.pose == .sit {
            let unit = 1 / CatRenderer.walkerArtScale
            ctx.scaleBy(x: unit / scale.width, y: unit / scale.height)
            seated.head(in: ctx, face: face, color: color)
            return
        }
        let unit = Self.unit * CatRig.Gait.scale
        ctx.scaleBy(x: unit / scale.width, y: unit / scale.height)
        let front = 1 - min(1, abs(pose.turnScale ?? 1))
        portrait(in: ctx, expression: face, eye: color, front: front)
    }

    private func portrait(
        in ctx: CGContext, expression: CatRig.Expression, eye: NSColor?,
        front: CGFloat
    ) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if expression.yaw < 0 { ctx.scaleBy(x: -1, y: 1) }
        let eyes = guide.eyes
        let tilt = atan2(eyes[1] - eyes[3], eyes[2] - eyes[0])
        let glance = abs(expression.yaw) - 0.64
        ctx.rotate(by: tilt * front * 0.96 + expression.pitch * 0.07 + glance * 0.14)
        ctx.translateBy(x: -eyeLine.x - 6 * front, y: -eyeLine.y + expression.pitch * 4)
        draw(in: ctx, clip: headMask)
        for index in 0 ..< 2 {
            let eyePoint = CGPoint(x: eyes[index * 2], y: eyes[index * 2 + 1])
            ctx.saveGState()
            ctx.translateBy(x: eyePoint.x, y: eyePoint.y)
            ctx.rotate(by: atan2(eyes[3] - eyes[1], eyes[2] - eyes[0]))
            let radius = eyeSize * (index == 0 ? 1 : 0.88)
            if expression.closure > 0.42 || expression.smiling {
                let color = lidColors[index]
                BreedSeat.coverEye(in: ctx, radius: radius * 1.17, color: color)
                ctx.setStrokeColor((HexColor.luminance(color) < 0.13 ? NSColor.lightGray : .black).cgColor)
                ctx.setLineWidth(1.7)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: -radius * 0.85, y: 0))
                ctx.addQuadCurve(to: CGPoint(x: radius * 0.85, y: 0),
                                 control: CGPoint(x: 0, y: expression.smiling ? -7 : 6))
                ctx.strokePath()
            } else if let eye {
                ctx.setBlendMode(.color)
                ctx.setFillColor(eye.cgColor)
                ctx.fillEllipse(in: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2))
            }
            ctx.restoreGState()
        }
    }

    func tail(in ctx: CGContext, gait: CatRig.Gait) {
        let base = CGPoint(x: guide.tail[2], y: guide.tail[3])
        let sway = sin(gait.pose.time * 3) * 0.065 + sin(gait.pose.phase) * 0.024
        let offset = (base.x - center + 4) * Self.unit
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: 245 + offset * gait.profile + 18 * gait.lean,
                        y: 425 + (base.y - ground) * Self.unit + gait.compression)
        // 尾根随骨盆转到身后，尾尖下落，避免从耳间穿出。
        let settle = gait.ease(0.15, 0.82)
        ctx.translateBy(x: -gait.lean * settle * 32, y: settle * 104)
        let sweep = gait.profile - 0.34 * gait.lean
        guard abs(sweep) > 0.001 else { return }
        ctx.scaleBy(x: Self.unit * sweep, y: Self.unit * (1 - settle * 0.48))
        ctx.rotate(by: sway - gait.running * 0.47 - gait.jump.sweep * gait.profile * 0.41)
        ctx.translateBy(x: -base.x, y: -base.y)
        if let rest = gait.rest, rest.fold > 0 {
            // 竖尾向下旋转时，不能把邻近耳朵一并带出来。
            ctx.addRect(box)
            ctx.addPath(headMask)
            ctx.clip(using: .evenOdd)
        }
        draw(in: ctx, clip: tailMask)
    }

    private func bodyTransform(_ gait: CatRig.Gait) -> CGAffineTransform {
        let bounce = cos(gait.pose.phase * 2) * gait.walking * 1.6
        return CGAffineTransform(translationX: 245 + gait.torsoOffset, y: 425 + gait.compression + bounce)
            .scaledBy(x: gait.breadth * Self.unit, y: Self.unit)
            .translatedBy(x: -center, y: -ground)
    }

    /// 只把关节处的毛色延续到大腿，脚掌和腿的轮廓始终由步态解算。
    func join(in ctx: CGContext, gait: CatRig.Gait, front: Bool) {
        let side = (1 - gait.ease(0.12, 0.64)) * (1 - (gait.rest?.fold ?? 0))
        guard side > 0 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.concatenate(bodyTransform(gait))
        let leg = guide.legs
        let top = front ? leg[7] : leg[1]
        let fade = min(top + 17, ground - 16)
        let colors = [NSColor.black.cgColor, NSColor.clear.cgColor]
        guard let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                    locations: [0, 1]) else { return }
        ctx.setAlpha(side)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.clip(to: CGRect(x: box.minX, y: top - 18, width: box.width, height: 39))
        draw(in: ctx, clip: CGPath(rect: box, transform: nil))
        ctx.setBlendMode(.destinationIn)
        ctx.drawLinearGradient(ramp, start: CGPoint(x: center, y: top - 2), end: CGPoint(x: center, y: fade),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.endTransparencyLayer()
    }

    func torso(in ctx: CGContext, gait: CatRig.Gait, rig: CatRig) -> CGPath {
        var transform = bodyTransform(gait)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.concatenate(transform)
        let turn = gait.ease(0.07, 0.93)
        let head = headPosition(gait).applying(transform.inverted())
        let back = gait.rest.flatMap { rest in
            restingBack(rest, root: rest.tailRoot.applying(transform.inverted()),
                        eyes: gait.anchor(for: rig).applying(transform.inverted()), breed: rig.breed)
        }
        if let back {
            ctx.addPath(back.mask)
            ctx.clip()
            rig.paint(back.fill, in: ctx, color: rumpColor.withAlphaComponent(back.weight))
        }
        let body = contour(turn: turn, width: rig.build, head: head)
        let base = rig.breed.bib ? rig.light : rig.fur
        rig.paint(body, in: ctx, color: base, border: 1.25 * turn)
        if turn > 0 {
            ctx.saveGState()
            ctx.addPath(body)
            ctx.clip()
            rig.coat(in: ctx, bounds: body.boundingBoxOfPath, side: false)
            ctx.restoreGState()
        }
        drawFlank(in: ctx, gait: gait, body: body, spread: back?.weight ?? 0)
        if let back {
            rig.stroke(back.line, in: ctx, width: 2.7, color: rig.ink.withAlphaComponent(back.weight))
        }
        return body.copy(using: &transform) ?? body
    }

    private func drawFlank(in ctx: CGContext, gait: CatRig.Gait, body: CGPath, spread: CGFloat) {
        let turn = gait.ease(0.07, 0.93)
        let flank = 1 - gait.ease(0.20, 0.68)
        guard flank > 0 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // 花纹不能越过躯干边缘，也不能把另一侧的尾根带到胸前。
        let margin = 1 - gait.ease(0.09, 0.43)
        let boxCenter = body.boundingBoxOfPath.midY
        var edge = CGAffineTransform(translationX: center, y: boxCenter)
            .scaledBy(x: 1 + 0.65 * margin, y: 1 + 2.8 * margin)
            .translatedBy(x: -center, y: -boxCenter)
        ctx.addPath(body.copy(using: &edge) ?? body)
        ctx.clip()
        ctx.setAlpha(flank)
        ctx.addPath(flankMask)
        ctx.clip()
        ctx.addRect(box)
        ctx.addPath(headMask)
        ctx.clip(using: .evenOdd)
        // 只扩展毛色，不改变身体尺寸。贴图上的旧头部也要跟随贴图一同排除。
        ctx.translateBy(x: center, y: ground)
        ctx.scaleBy(x: 1 - turn * 0.26 + 0.05 * spread, y: 1 + 0.036 * spread)
        ctx.translateBy(x: -center, y: -ground)
        if spread > 0 {
            ctx.addRect(box)
            ctx.addPath(headMask)
            ctx.clip(using: .evenOdd)
        }
        draw(in: ctx, clip: CGPath(rect: box, transform: nil))
    }

    private struct RestingBack {
        let line: CGPath
        let fill: CGPath
        let mask: CGPath
        let weight: CGFloat
    }

    /// 尾根、背峰和肩胛构成同一条外缘。肩线收在头部后面，原画花纹与底色共用这个轮廓。
    private func restingBack(_ rest: CatRig.Rest, root: CGPoint, eyes: CGPoint, breed: CatBreed) -> RestingBack? {
        guard rest.fold > 0 else { return nil }
        let wrap = min(1, rest.tuck * 3)
        let weight = min(1, max(0, (rest.tuck - 0.27) / 0.20))
        let inset = 40 * (1 - rest.fold) * (1 - wrap)
        let left = root.x - 30 * (1 - wrap)
        let right = guide.legs[6] + 12 - 36 * rest.tuck + inset
        let rise: CGFloat = switch breed {
        case .orange, .exotic, .blueWhite: 8
        case .persian, .ragdoll, .cream: -3
        case .silverTabby, .maine, .russian, .black: 2
        default: 5
        }
        let top = guide.tail[guide.tail.count - 1] - rise - inset
        let crest = center - (center - root.x) * 0.24
        let span = crest - left
        let height = root.y - top
        let line = CGMutablePath()
        line.begin(left, root.y)
        let round: CGFloat = breed.largeEars || breed == .russian || breed.dark ? 0.46 : 0.58
        line.addCurve(to: CGPoint(x: crest, y: top),
                      control1: CGPoint(x: left, y: root.y - height * round),
                      control2: CGPoint(x: left + span * (1 - round), y: top))
        // 下巴还没贴到爪背前，脖子需要随头部一起抬高。
        let lift = max(0, top + 12 - eyes.y)
        line.addCurve(to: CGPoint(x: right, y: root.y),
                      control1: CGPoint(x: crest + (right - crest) * 0.36, y: top),
                      control2: CGPoint(x: right, y: top + height * 0.56 - lift * 2.15))
        let fill = CGMutablePath()
        fill.addPath(line)
        fill.edge(center, root.y + 17)
        fill.edge(left + 6, root.y + 9)
        fill.closeSubpath()
        let mask = CGMutablePath()
        mask.addPath(line)
        mask.edge(right, ground)
        mask.edge(left + 56, ground)
        mask.edge(left + 23, root.y + 16)
        mask.arcTo(left + 4, root.y + 11, left, root.y)
        mask.closeSubpath()
        return RestingBack(line: line, fill: fill, mask: mask, weight: weight)
    }

    private var flankMask: CGPath {
        let leg = guide.legs
        let tail = guide.tail
        let mask = CGMutablePath()
        mask.begin(leg[0] - 3, leg[1] + 1)
        mask.arcTo(leg[0] + 5, leg[8] - 3, leg[2], leg[3])
        mask.arcTo(center, leg[8] + 1, leg[4], leg[5])
        mask.arcTo(leg[6] - 14, leg[8], leg[6] + 6, leg[7])
        mask.edge(leg[6] + 22, leg[7] - 15)
        mask.edge(leg[6] + 22, guide.jaw[1] - 3)
        mask.edge(guide.jaw[0], guide.jaw[1] - 3)
        mask.edge(tail[tail.count - 2], tail[tail.count - 1] - 14)
        for index in Swift.stride(from: tail.count - 2, through: 0, by: -2) {
            mask.edge(tail[index], tail[index + 1])
        }
        mask.edge(leg[0] - 10, tail[1] + 8)
        mask.closeSubpath()
        return mask
    }

    private func contour(turn: CGFloat, width: CGFloat, head: CGPoint) -> CGPath {
        let leg = guide.legs
        let tail = guide.tail
        func blend(_ side: CGFloat, _ front: CGFloat) -> CGFloat {
            side + (front - side) * turn
        }
        let half = 76 * width
        let left = blend(leg[0] + 3, center - half)
        let right = max(head.x - 4, blend(leg[6] - 7, center + half))
        let bottom = blend(leg[8] - 2, min(leg[8], ground - 36))
        let top = blend(tail[tail.count - 1] + 7, eyeLine.y + 12)
        let chest = min(right - 4, max(center - 5, head.x - 8))
        let neck = blend(eyeLine.y + 21, head.y + 10)
        let hip = blend(leg[1], top + (bottom - top) * 0.62)
        let body = CGMutablePath()
        body.begin(left, hip)
        body.addCurve(to: CGPoint(x: blend(center - 17, center), y: top),
                      control1: CGPoint(x: left + 3, y: top + 8), control2: CGPoint(x: left + 22, y: top))
        body.addCurve(to: CGPoint(x: chest, y: neck),
                      control1: CGPoint(x: blend(center + 12, center), y: top + 6 * (1 - turn)),
                      control2: CGPoint(x: chest - 17 * (1 - turn), y: top + 9 * (1 - turn)))
        body.addCurve(to: CGPoint(x: right, y: hip),
                      control1: CGPoint(x: right + blend(19, -26), y: neck - 3),
                      control2: CGPoint(x: right + blend(10, -1), y: hip - 21))
        body.addCurve(to: CGPoint(x: center, y: bottom),
                      control1: CGPoint(x: right - 2, y: bottom - 3), control2: CGPoint(x: right - 35, y: bottom + 1))
        body.addCurve(to: CGPoint(x: left, y: hip),
                      control1: CGPoint(x: left + 26, y: bottom), control2: CGPoint(x: left, y: bottom - 4))
        body.closeSubpath()
        return body
    }
}

extension BreedArt {
    /// 用各自的肩、髋、肘、跗关节位置替换侧视基准，转正时保留原有的换步次序。
    func shoulder(_ gait: CatRig.Gait, front: Bool, near: Bool, foot: CatRig.Step) -> (CGPoint, CGPoint) {
        let root = gait.legRoot(front: front, near: near, foot: foot)
        let leg = guide.legs
        let index = front ? 4 : 0
        let blend = gait.sideView
        let inner = front ? 1 : -1
        let shift: CGFloat = near ? 0 : CGFloat(inner) * -6
        let rise: CGFloat = (near ? (front ? 5 : 0) : 14) + 9 * (gait.rest?.fold ?? 0)
        func project(_ origin: CGPoint, _ slot: Int) -> CGPoint {
            let inset: CGFloat = switch slot {
            case 0: 13 * (gait.rest?.fold ?? 0)
            case 4: 2
            case 6: -8
            default: 0
            }
            let posX = 245 + gait.torsoOffset + (leg[slot] + inset + shift - center) * Self.unit * gait.breadth
            let posY = 425 + (leg[slot + 1] - ground - rise) * Self.unit + gait.compression
            return CGPoint(x: origin.x + (posX - origin.x) * blend, y: origin.y + (posY - origin.y) * blend)
        }
        return (project(root.0, index), project(root.1, index + 2))
    }

    func stride(_ gait: CatRig.Gait, foot: CatRig.Step, front: Bool, near: Bool) -> CatRig.Step {
        let feet = guide.feet
        let influence = gait.sideView
        let swing = foot.flex * foot.flex * gait.strideWeight
        let midpoint = front ? feet[2] + 10 : feet[0] + 34
        let offset = 245 + (midpoint - center) * Self.unit - (front ? 302 : 150)
        let reach = front ? min(93, (feet[3] - feet[2]) * Self.unit - 53) : 0
        let rest: CGFloat = front ? (near ? 327 : 278) : (near ? 168 : 112)
        let stand = (front ? guide.legs[4] + 16 : guide.legs[0] + 21) - center
        let idle = stand * Self.unit + 245 + (near ? 15 : -15) - rest
        let drift = idle + (offset - idle) * gait.strideWeight
        let posX = foot.center.x + (drift + reach * swing) * influence
        // 短腿和长毛猫的腹线比较低，抬爪高度要给腕和跗关节留出空间。
        let clearance = (ground - guide.legs[8]) * Self.unit
        let lower = max(0, 74 - clearance) * 0.52
        let posY = foot.center.y + (lower - (front ? 6 : 0)) * swing
        return CatRig.Step(center: CGPoint(x: posX, y: posY), roll: foot.roll + (front ? 0.32 : 0) * swing,
                           flex: foot.flex)
    }

    func pawScale(front: Bool) -> CGFloat {
        guide.legs[front ? 10 : 9] * Self.unit / 54
    }
}
