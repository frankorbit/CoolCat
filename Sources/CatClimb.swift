import AppKit

/// 窗框为局部零点，面向右墙绘制。支撑爪抵消窗口上移，松爪后才向上够。
struct ClimbPose {
    let phase: CGFloat
    let shoulder: CGPoint
    let hip: CGPoint
    let head: CGPoint
    let compact: CGFloat

    init(phase: CGFloat, rig: CatRig?) {
        self.phase = phase
        compact = (rig?.shortDrop ?? 0) / 15
        let pull = sin(2 * phase - 0.6)
        let reach = cos(2 * phase - 0.4)
        let chest = (rig?.build ?? 1) * 12
        shoulder = CGPoint(x: -19 - chest + 2 * compact + 2 * pull, y: -12 - 3 * reach)
        hip = CGPoint(x: -31 - chest + 5 * compact + 4 * reach, y: 32 + 4 * pull)
        head = CGPoint(x: shoulder.x - 17 + sin(phase) * 1.5, y: -48 - 2 * reach + 5 * compact)
    }

    func paw(front: Bool, near: Bool) -> CGPoint {
        let cycle = phase / (2 * .pi) + (near ? 0 : 0.5) + (front ? 0 : 0.28)
        let time = cycle - floor(cycle)
        let contact: CGFloat = 0.62
        let swing = max(0, (time - contact) / (1 - contact))
        let advance = swing * swing * (3 - 2 * swing)
        let lift = pow(sin(.pi * swing), 2)
        let height = front ? -58 + 8 * compact : 45 - 5 * compact
        let travel = (time - contact / 2 - advance) * RoamDirector.climbStride
        return CGPoint(x: (near ? 3 : 1) - lift * (front ? 8 : 9), y: height + travel)
    }
}

extension CatRenderer {
    static func drawClimb(in ctx: CGContext, pose: WalkerPose, palette: WalkerPalette) {
        let rig = CatRig(pet, eye: walkerLook.eye)
        let frame = ClimbPose(phase: pose.phase, rig: rig)
        let anchor = climbAnchor(wallOnRight: pose.facing > 0)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: anchor.x, y: anchor.y)
        ctx.scaleBy(x: pose.facing > 0 ? 1 : -1, y: 1)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let painter = ClimbingCat(frame: frame, rig: rig, palette: palette)
        painter.body(in: ctx, pose: pose)
        let head = frame.head
        let tilt = -0.90 + 0.04 * sin(pose.phase * 2 - 0.4)
        drawWalkerNeckAccessory(in: ctx, back: CGPoint(x: head.x - 19, y: head.y + 17),
                                front: CGPoint(x: head.x + 30, y: head.y + 19),
                                control: CGPoint(x: head.x + 2, y: head.y + 38), bellT: 0.76,
                                tailEnd: CGPoint(x: head.x - 24, y: head.y + 50),
                                tailControl: CGPoint(x: head.x - 30, y: head.y + 34),
                                pose: pose, rBlend: 0, mBlend: 0.5)
        ctx.translateBy(x: head.x, y: head.y)
        ctx.rotate(by: tilt)
        ClimbProfile(rig: rig, palette: palette).draw(in: ctx, blink: pose.blink)
    }
}

private struct ClimbingCat {
    let frame: ClimbPose
    let rig: CatRig?
    let palette: CatRenderer.WalkerPalette

    func body(in ctx: CGContext, pose: CatRenderer.WalkerPose) {
        let gait = CatRig.Gait(pose: pose, profile: 1, moving: 0, running: 0, bob: 0, flight: 0)
        tail(in: ctx, gait: gait)
        limb(in: ctx, front: false, near: false)
        limb(in: ctx, front: true, near: false)
        torso(in: ctx)
        limb(in: ctx, front: false, near: true)
        limb(in: ctx, front: true, near: true)
    }

    /// 以肩胛和骨盆定背弓。只取侧身原画中间的花色，避免把旧腿根画到新轮廓外。
    private func torso(in ctx: CGContext) {
        let hip = frame.hip
        let chest = frame.shoulder
        let depth = 32 * (rig?.chestDepth ?? 1)
        let outline = CGMutablePath()
        outline.begin(chest.x - 18, chest.y - 22)
        outline.addCurve(to: CGPoint(x: hip.x, y: hip.y + 22),
                         control1: CGPoint(x: hip.x - depth - 14, y: chest.y + 6),
                         control2: CGPoint(x: hip.x - depth - 12, y: hip.y + 22))
        outline.addCurve(to: CGPoint(x: chest.x + 12, y: chest.y - 15),
                         control1: CGPoint(x: hip.x + depth * 0.81, y: hip.y + 22),
                         control2: CGPoint(x: chest.x + depth * 0.79, y: chest.y + 5))
        outline.closeSubpath()
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.addPath(outline)
        ctx.setFillColor((rig?.art?.baseColor ?? palette.body).cgColor)
        ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        if let art = rig?.art {
            let legs = art.guide.legs
            let top = art.guide.tail.last ?? legs[1]
            ctx.translateBy(x: (hip.x + chest.x) / 2 - 3, y: (hip.y + chest.y) / 2)
            ctx.rotate(by: atan2(chest.y - hip.y, chest.x - hip.x))
            ctx.scaleBy(x: 140 / (legs[6] - legs[0]), y: (depth * 2 + 36) / (legs[8] - top))
            ctx.translateBy(x: -art.center + 6, y: -(top + legs[8]) / 2)
            ctx.addRect(art.box)
            ctx.addPath(art.headMask)
            ctx.clip(using: .evenOdd)
            art.draw(in: ctx, clip: art.flankMask)
        }
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(outline)
        ctx.clip()
        rig?.glow(ctx, palette.outline.withAlphaComponent(0.26), at: CGPoint(x: frame.head.x, y: frame.head.y + 16),
                  size: CGSize(width: 60, height: 24))
        ctx.restoreGState()
        ctx.setLineWidth(1.1)
        ctx.setStrokeColor(palette.outline.cgColor)
        ctx.addPath(outline)
        ctx.strokePath()
    }

    private func tail(in ctx: CGContext, gait: CatRig.Gait) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: frame.hip.x - 12, y: frame.hip.y)
        // 长尾沿窗框外侧多展开一点，给下摆留足画布空间。
        let drop: CGFloat = switch rig?.breed {
        case .maine, .sphynx, .russian, .dragonLi, .devon, .smoke, .caramel: -1.79
        default: -1.99
        }
        ctx.rotate(by: drop + sin(frame.phase - 1.1) * 0.07)
        if let rig {
            ctx.scaleBy(x: 0.34, y: 0.37)
            if let art = rig.art {
                ctx.scaleBy(x: BreedArt.unit, y: BreedArt.unit)
                ctx.translateBy(x: -art.guide.tail[2], y: -art.guide.tail[3])
                ctx.addRect(art.box)
                ctx.addPath(art.headMask)
                ctx.clip(using: .evenOdd)
                art.draw(in: ctx, clip: art.tailMask)
            } else {
                ctx.translateBy(x: -132, y: -260)
                rig.drawRaisedTail(in: ctx, gait: gait)
            }
        } else {
            ctx.move(to: .zero)
            ctx.addCurve(
                to: CGPoint(x: 0, y: -56),
                control1: CGPoint(x: -45, y: 0),
                control2: CGPoint(x: -46, y: -62)
            )
            ctx.setStrokeColor(palette.tail.cgColor)
            ctx.setLineWidth(12)
            ctx.strokePath()
        }
    }

    private func limb(in ctx: CGContext, front: Bool, near: Bool) {
        let paw = frame.paw(front: front, near: near)
        let root = front ? frame.shoulder : frame.hip
        let width = (rig?.limb ?? 1).squareRoot() * (near ? 1.08 : 0.96)
        let leg = CGMutablePath()
        let height = paw.y - root.y
        let reach = paw.x - root.x
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: root.x, y: root.y)
        let toe = CGAffineTransform(translationX: reach, y: height).scaledBy(x: width, y: width)
        func point(_ posX: CGFloat, _ posY: CGFloat) -> CGPoint {
            CGPoint(x: posX, y: posY).applying(toe)
        }
        if front {
            leg.begin(-15, -13)
            leg.addCurve(to: point(-16, 2), control1: CGPoint(x: 4, y: -13), control2: point(-20, 14))
            leg.addCurve(to: point(0, -2), control1: point(-15, -10), control2: point(-1, -12))
            leg.addCurve(to: point(-5, 10), control1: point(0, 6), control2: point(-2, 7))
            leg.addCurve(to: CGPoint(x: -10, y: 10), control1: point(-14, 22),
                         control2: CGPoint(x: reach - 17, y: 15))
        } else {
            let knee = min(24 * width, reach * 0.55)
            let fold = min(0, height * 0.38 - 10)
            leg.begin(-13, -3)
            leg.addCurve(to: CGPoint(x: knee, y: fold),
                         control1: CGPoint(x: -6, y: -23 + fold * 0.5), control2: CGPoint(x: knee + 2, y: fold - 21))
            leg.addCurve(to: point(-14, -6), control1: CGPoint(x: knee - 1, y: fold + 8),
                         control2: point(-24, -3))
            leg.addCurve(to: point(0, -2), control1: point(-10, -13), control2: point(0, -11))
            leg.addCurve(to: point(-11, 9), control1: point(0, 6), control2: point(-2, 10))
            let heel = CGPoint(x: max(4, reach - 33), y: height + 6)
            leg.addCurve(to: heel, control1: point(-20, 8), control2: CGPoint(x: heel.x + 7, y: height + 13))
            leg.addQuadCurve(to: CGPoint(x: -8, y: 16), control: CGPoint(x: 3, y: 20))
        }
        paint(in: ctx, path: leg, front: front, near: near, end: CGPoint(x: reach, y: height))
        ctx.concatenate(toe)
        ctx.setLineWidth(0.85)
        ctx.setStrokeColor(palette.outline.withAlphaComponent(0.6).cgColor)
        for offset: CGFloat in [-2, 3] {
            ctx.move(to: CGPoint(x: -1, y: offset))
            ctx.addQuadCurve(to: CGPoint(x: -5, y: offset - 1), control: CGPoint(x: -2, y: offset - 1))
        }
        ctx.strokePath()
    }

    private func paint(in ctx: CGContext, path: CGPath, front: Bool, near: Bool, end: CGPoint) {
        let sample = front ? rig?.art?.frontColor : rig?.art?.hindColor
        let base = rig?.legColor(art: rig?.art, sample: sample) ?? palette.legs
        let fill = CGMutablePath()
        fill.addPath(path)
        if front {
            fill.arcTo(-20, 4, -15, -13)
        } else {
            fill.arcTo(-20, 12, -13, -3)
        }
        ctx.saveGState()
        ctx.addPath(fill)
        ctx.clip()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setFillColor(base.cgColor)
        ctx.fill(ctx.boundingBoxOfClipPath)
        ctx.saveGState()
        if let rig {
            let length = hypot(end.x, end.y)
            ctx.rotate(by: -atan2(end.x, end.y))
            if rig.breed.isPoint {
                let colors = [base.cgColor, rig.pawTint.cgColor] as CFArray
                if let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
                    ctx.drawLinearGradient(ramp, start: CGPoint(x: 0, y: 14), end: CGPoint(x: 0, y: length - 12),
                                           options: .drawsAfterEndLocation)
                }
            } else if rig.breed != .cream {
                rig.legMarkings(in: ctx, length: length, offset: 0)
            }
            rig.glow(ctx, palette.outline.withAlphaComponent(0.15), at: CGPoint(x: -18, y: 23),
                     size: CGSize(width: 23, height: 52))
        }
        if !near {
            ctx.setFillColor(palette.outline.withAlphaComponent(0.24).cgColor)
            ctx.fill(ctx.boundingBoxOfClipPath)
        }
        ctx.restoreGState()
        if near {
            let colors = [NSColor.clear.cgColor, NSColor.black.cgColor] as CFArray
            if let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
                ctx.setBlendMode(.destinationIn)
                ctx.drawLinearGradient(ramp, start: CGPoint(x: -10, y: 0), end: CGPoint(x: 9, y: 0),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
        }
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        ctx.setStrokeColor(palette.outline.cgColor)
        ctx.setLineWidth(1.1)
        ctx.addPath(path)
        ctx.strokePath()
    }
}
