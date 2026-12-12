import AppKit

extension CatRig {
    /// 以肩背为支点改变胸深，脚底与步幅仍由步态解算器决定。
    var chestDepth: CGFloat {
        switch breed {
        case .cream: 0.87
        case .siamese, .russian, .sphynx: 0.66
        case .devon, .caramel, .smoke: 0.73
        case .bengal, .dragonLi, .white: 0.78
        case .persian, .orange, .exotic: 1.07
        case .blue, .blueWhite, .maine: 1
        default: 0.91
        }
    }

    var backDrop: CGFloat {
        switch breed {
        case .cream: 49
        case .exotic: 16
        case .persian, .fold: 9
        case .russian, .siamese: -6
        default: 0
        }
    }

    func backY(_ ordinate: CGFloat) -> CGFloat {
        guard breed != .blue else { return ordinate }
        return 220 + (ordinate - 220) * chestDepth + backDrop
    }

    func shoulder(_ gait: Gait, front: Bool, near: Bool, foot: Step) -> (CGPoint, CGPoint) {
        if let art { return art.shoulder(gait, front: front, near: near, foot: foot) }
        var (back, tip) = gait.legRoot(front: front, near: near, foot: foot)
        guard breed != .blue else { return (back, tip) }
        let span = tip.x - back.x
        let trim = (1 - limb) * span * 0.39
        // 臀部外缘与背线在同一点相切，不能随腿宽向内缩。
        let anchored = !front && near
        back.x += trim * (anchored ? 1 - gait.sideView : 1)
        tip.x -= trim
        if anchored {
            back.x -= 0.75 * gait.sideView
        }
        back.y = backY(back.y - gait.compression) + gait.compression
        tip.y = backY(tip.y - gait.compression) + gait.compression
        return (back, tip)
    }

    var tilt: CGFloat {
        switch breed {
        case .blue: -0.065
        case .gold, .silver, .cream, .orange, .fold: -0.18
        case .russian, .siamese, .bengal, .dragonLi: -0.095
        default: -0.135
        }
    }

    func mane(in ctx: CGContext, at head: CGPoint, profile: CGFloat) {
        guard breed.tuft else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: head.x, y: head.y)
        ctx.scaleBy(x: 0.65, y: breed == .cream ? 0.54 : 0.68)
        ctx.rotate(by: 0.14 * profile)
        let locks = CGMutablePath()
        locks.begin(-48, 11)
        locks.arcTo(-45, 24, -64, 41)
        locks.arcTo(-55, 41, -48, 37)
        locks.arcTo(-53, 51, -48, 64)
        locks.edge(-39, 54)
        locks.arcTo(-39, 71, -21, 80)
        locks.edge(-22, 70)
        locks.arcTo(-8, 85, -3, 90)
        locks.arcTo(-1, 80, 14, 73)
        locks.edge(13, 82)
        locks.arcTo(35, 69, 35, 52)
        locks.edge(43, 62)
        locks.arcTo(50, 49, 45, 35)
        locks.edge(55, 41)
        locks.arcTo(55, 21, 41, 8)
        paint(locks, in: ctx, color: light, border: 1.5)
        for sign: CGFloat in [-1, 1] {
            withSide(sign, in: ctx) {
                let tuft = CGMutablePath()
                tuft.begin(6, 68)
                tuft.arcTo(23, 55, 27, 38)
                tuft.arcTo(29, 55, 6, 68)
                paint(tuft, in: ctx, color: ink.withAlphaComponent(0.12))
            }
        }
    }

    func movingLegCoat(in ctx: CGContext, gait: Gait, step: Step, front: Bool, near: Bool) {
        guard breed != .blue else { return }
        let shadow = front ? (near ? 0 : 1 - gait.forelegLight) : (near ? gait.hindShadow : 1)
        let (back, tip) = shoulder(gait, front: front, near: near, foot: step)
        let top = CGPoint(x: (back.x + tip.x) / 2, y: (back.y + tip.y) / 2)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: top.x, y: top.y)
        let delta = CGPoint(x: step.center.x - top.x, y: step.center.y - top.y)
        let length = max(30, hypot(delta.x, delta.y))
        ctx.rotate(by: -atan2(delta.x, delta.y))
        ctx.scaleBy(x: limb, y: length / 100)
        if breed.isPoint {
            let colors = [tailTint.withAlphaComponent(0).cgColor, tailTint.cgColor]
            let space = CGColorSpaceCreateDeviceRGB()
            if let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(ramp, start: CGPoint(x: 0, y: 12), end: CGPoint(x: 0, y: 83),
                                       options: .drawsAfterEndLocation)
            }
        } else if breed.bib || breed == .silverTabby {
            let start: CGFloat = switch breed {
            case .tuxedo: 73
            case .blueWhite, .smoke: front ? 45 : 50
            case .silverTabby: 76
            default: -67
            }
            let sock = CGMutablePath()
            sock.begin(-120, start + 10)
            sock.arcTo(0, start - 18, 120, start + 10)
            sock.edge(120, 175); sock.edge(-120, 175)
            paint(sock, in: ctx, color: light)
        }
        limbPattern(in: ctx)
        ctx.setFillColor(ink.withAlphaComponent(shadow * 0.24).cgColor)
        ctx.fill(CGRect(x: -220, y: -120, width: 440, height: 340))
    }

    private func limbPattern(in ctx: CGContext) {
        if breed == .tortie || breed == .bengal {
            ctx.saveGState()
            ctx.translateBy(x: -7, y: 43)
            ctx.scaleBy(x: 2.2, y: 1.16)
            if breed == .tortie { mottles(in: ctx) } else { rosettes(in: ctx) }
            ctx.restoreGState()
        } else if breed.striped && !breed.bib && breed != .cream {
            for row in 0 ..< 2 {
                let band = CGMutablePath()
                let top = CGFloat(17 + row * 24)
                band.begin(-57, top - 12)
                band.arcTo(-29, top + 8, 19, top)
                band.arcTo(-27, top + 26, -57, top + 4)
                paint(band, in: ctx, color: marking.withAlphaComponent(0.68))
            }
        } else if spec.shape.wavyCoat || breed == .sphynx {
            let wrinkle = CGMutablePath()
            wrinkle.begin(-29, 16); wrinkle.arcTo(-10, 34, 7, 21)
            stroke(wrinkle, in: ctx, width: 2.1, color: marking.withAlphaComponent(0.42))
        }
    }
}

extension CatRig {
    /// 只有摆动期的前掌向前探。支撑期、原地转身和跳跃仍共用原来的四个落点。
    func strideStep(_ gait: Gait, front: Bool, near: Bool) -> Step {
        let foot = gait.step(front: front, near: near)
        let standing = art?.stride(gait, foot: foot, front: front, near: near) ?? foot
        if let rest = gait.rest { return rest.paw(standing, front: front, near: near) }
        if art != nil { return standing }
        guard front, breed != .blue, foot.flex > 0 else { return foot }
        let reach = foot.flex * foot.flex * gait.strideWeight
        let advance: CGFloat = breed == .cream ? 27 : 58
        return Step(center: CGPoint(x: foot.center.x + reach * advance, y: foot.center.y - reach * 11),
                    roll: foot.roll + reach * 0.41, flex: foot.flex)
    }

    /// 只扩展填色路径，避免肩膀与腿的花色之间出现平直切口。
    func roundedJoint(_ leg: CGPath, gait: Gait, step: Step, front: Bool, near: Bool) -> CGPath {
        guard breed != .blue, near, let fill = leg.mutableCopy() else { return leg }
        let (back, tip) = shoulder(gait, front: front, near: near, foot: step)
        let lift = min(back.y, tip.y) - (art == nil ? 23 : 4) * gait.sideView
        let span = (tip.x - back.x) * 0.15
        fill.addCurve(to: back, control1: CGPoint(x: tip.x - span, y: lift),
                      control2: CGPoint(x: back.x + span, y: lift))
        return fill
    }
}

extension CatRig {
    func legColor(art: BreedArt?, sample: NSColor?) -> NSColor {
        guard let art else { return fur }
        switch breed {
        case .black, .gold, .silver, .white, .russian, .sphynx, .devon, .cream, .persian:
            return HexColor.mix(art.baseColor, sample ?? fur, 0.45)
        case .siamese, .caramel: return art.baseColor
        case .silverTabby, .fold: return CatRenderer.rgb(0xD2CBCE)
        case .blueWhite, .tuxedo, .smoke, .tortie: return art.baseColor
        default: return fur
        }
    }
}

extension CatRig {
    func hockCenter(_ gait: Gait, near: Bool, foot: Step) -> CGPoint {
        let hip: CGFloat = 245 - (near ? 113 : 82) * gait.profile
        let swing = gait.travel > 0 && !near ? gait.ease(0.10, 0.50) : 0
        let bend = (hip - foot.center.x) * (art == nil ? 0.31 : 0.48) * gait.sideView * (1 - swing) - 3 * foot.flex
        let tuck = gait.ease(0.05, 0.39)
        let height = art.map { ($0.ground - $0.guide.legs[1]) * BreedArt.unit } ?? 110
        let length = min(47, max(26, (height - foot.flex * 24) * 0.57))
        return CGPoint(
            x: foot.center.x + bend - (breed == .blue ? 0 : 5 * gait.sideView),
            y: foot.center.y - length + 6 * tuck
        )
    }
}
