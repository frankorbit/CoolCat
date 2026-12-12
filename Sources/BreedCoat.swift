import AppKit

extension CatRig {
    var build: CGFloat {
        min(1.12, max(0.64, CGFloat(spec.shape.bodyWidth) / 1.24))
    }

    var limb: CGFloat {
        min(1.05, max(0.64, CGFloat(spec.shape.limbWidth) / 1.42))
    }

    var shortDrop: CGFloat {
        art?.guide.drop ?? (breed == .cream ? 15 : (breed == .exotic ? 6 : 0))
    }

    /// 花纹在局部坐标中绘制，随骨点移动。
    func coat(in ctx: CGContext, bounds: CGRect, side: Bool) {
        guard breed != .blue else { return }
        ctx.saveGState()
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.scaleBy(x: bounds.width / 100, y: bounds.height / 80)
        defer { ctx.restoreGState() }
        if breed == .tortie { mottles(in: ctx) }
        if breed == .calico {
            oval(ctx, marking, CGRect(x: -47, y: -19, width: 27, height: 40))
            oval(ctx, marking, CGRect(x: 11, y: -48, width: 35, height: 31))
        }
        drawTabbyPattern(in: ctx)
        if breed.bib || breed.striped || breed == .gold || breed == .silver || breed == .russian || breed.isPoint {
            if side {
                oval(ctx, light.withAlphaComponent(0.92), CGRect(x: -44, y: 16, width: 103, height: 48))
            } else {
                glow(ctx, light, at: CGPoint(x: 0, y: 0), size: CGSize(width: 49, height: 56))
                if breed.bib || breed == .silverTabby {
                    let patch = CGMutablePath()
                    patch.begin(-39, -39); patch.edge(39, -39)
                    patch.arcTo(33, -8, 9, 8); patch.edge(0, 15); patch.edge(-9, 8)
                    patch.arcTo(-33, -8, -39, -39)
                    paint(patch, in: ctx, color: light)
                }
            }
        }
        glow(
            ctx,
            NSColor.white.withAlphaComponent(0.2),
            at: CGPoint(x: -20, y: -12),
            size: CGSize(width: 38, height: 34)
        )
    }

    private func drawTabbyPattern(in ctx: CGContext) {
        if breed == .bengal {
            for row in 0 ..< 5 {
                for column in 0 ..< 7 {
                    let spotX = CGFloat(column) * 16 - 48 + CGFloat(row % 2) * 8
                    let spotY = CGFloat(row) * 14 - 29 + sin(spotX) * 2
                    let spot = CGRect(x: spotX - 5, y: spotY - 4, width: 10, height: 8)
                    oval(ctx, marking, spot)
                    oval(ctx, CatRenderer.rgb(0xAF5823), spot.insetBy(dx: 2.4, dy: 1.8))
                }
            }
        } else if breed.striped {
            for sign: CGFloat in [-1, 1] {
                withSide(sign, in: ctx) {
                    for index in 0 ... 3 {
                        let base = CGFloat(index) * 14 - 20
                        let stripe = CGMutablePath()
                        stripe.begin(54, base); stripe.arcTo(34, base + 12, 15, base + 4)
                        stripe.arcTo(30, base + 5, 54, base - 10)
                        paint(stripe, in: ctx, color: marking.withAlphaComponent(0.76))
                    }
                }
            }
        }
    }

    func legMarkings(in ctx: CGContext, length: CGFloat, offset: CGFloat) {
        guard breed != .blue else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if breed.striped || breed == .tortie || spec.shape.wavyCoat || breed == .sphynx {
            for index in 0 ..< 3 {
                let pos = length * CGFloat(index + 1) / 4
                if breed == .bengal || breed == .tortie {
                    let color = breed == .bengal ? marking : light
                    oval(ctx, color, CGRect(x: CGFloat(index % 2) * 13 - 11, y: pos - 6, width: 9, height: 8))
                    oval(ctx, color, CGRect(x: 10, y: pos + 2, width: 6, height: 5))
                } else {
                    let band = CGMutablePath()
                    band.begin(-20, pos - 3); band.arcTo(-6, pos - 8, 3, pos - 1)
                    band.arcTo(11, pos + 2, 21, pos - 7)
                    let width: CGFloat = breed.striped ? 5 : 2
                    stroke(
                        band,
                        in: ctx,
                        width: width,
                        color: marking.withAlphaComponent(breed.striped ? 0.76 : 0.31)
                    )
                }
            }
        }
        if breed.bib || breed == .silverTabby || breed.isPoint {
            let top = (spec.whiteLegs == true && breed != .blueWhite && breed != .tuxedo && breed != .smoke) ? -4 :
                length - 12
            let sock = CGMutablePath()
            sock.begin(-40 - abs(offset), top + 5); sock.arcTo(-8, top - 10, 43 + abs(offset), top + 5)
            sock.edge(44 + abs(offset), length + 20); sock.edge(-44 - abs(offset), length + 20)
            paint(sock, in: ctx, color: pawTint)
        }
        glow(
            ctx,
            .white.withAlphaComponent(0.2),
            at: CGPoint(x: 0, y: length - 6),
            size: CGSize(width: 16, height: 12)
        )
    }

    func ruff(in ctx: CGContext) {
        guard breed.tuft else { return }
        let ruff = CGMutablePath()
        ruff.begin(-40, -76); ruff.arcTo(-52, -64, -56, -50); ruff.edge(-43, -54)
        ruff.arcTo(-45, -42, -41, -36); ruff.edge(-33, -44)
        ruff.arcTo(-29, -36, -18, -31); ruff.edge(-19, -38)
        ruff.arcTo(-9, -34, 0, -24); ruff.arcTo(9, -34, 19, -38)
        ruff.edge(18, -31); ruff.arcTo(29, -36, 33, -44); ruff.edge(41, -36)
        ruff.arcTo(45, -42, 43, -54); ruff.edge(56, -50); ruff.arcTo(52, -64, 40, -76)
        ruff.arcTo(0, -48, -40, -76)
        ruff.closeSubpath()
        paint(ruff, in: ctx, color: light, border: 0.9)
        for sign: CGFloat in [-1, 1] {
            withSide(sign, in: ctx) {
                let shadow = CGMutablePath()
                shadow.begin(3, -36); shadow.arcTo(19, -46, 29, -61)
                shadow.arcTo(27, -43, 3, -36)
                paint(shadow, in: ctx, color: ink.withAlphaComponent(0.09))
            }
        }
    }

    func curledTail(in ctx: CGContext, sway: CGFloat) {
        let tail = CGMutablePath()
        let reach = min(68, 92 / build - 24)
        let tip = CGPoint(x: reach + sway * 2, y: -48 + sway)
        tail.begin(35, -10)
        tail.addCurve(to: tip, control1: CGPoint(x: reach + 18, y: -8), control2: CGPoint(x: reach + 22, y: -40))
        let width = CGFloat(spec.shape.tailWidth) * 12
        let shape: CGPath
        if breed.tuft {
            let plume = CGMutablePath()
            plume.begin(34, -3)
            plume.arcTo(reach + 13, 8, reach + 21, -29)
            plume.edge(reach + 17, -26)
            plume.arcTo(reach + 24, -48, tip.x + 6, -59)
            plume.edge(tip.x + 7, -54)
            plume.arcTo(tip.x - 8, -65, tip.x - 15, -46)
            plume.edge(tip.x - 10, -49)
            plume.arcTo(tip.x + 3, -24, 34, -13)
            plume.closeSubpath()
            shape = plume
        } else {
            shape = tail.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
        }
        paint(shape, in: ctx, color: tailTint, border: 1.1)
        ctx.saveGState()
        ctx.addPath(shape); ctx.clip()
        if breed.striped || breed == .calico || breed == .tortie {
            let color = breed == .tortie ? light : marking
            for index in 0 ... 3 {
                let band = CGMutablePath()
                let factor = CGFloat(index)
                band.begin(reach - 14, -45 + factor * 7); band.edge(reach + 26, -53 + factor * 14)
                stroke(band, in: ctx, width: 6, color: color)
            }
        }
        glow(ctx, NSColor.white.withAlphaComponent(0.28), at: tip, size: CGSize(width: 10, height: 12))
        ctx.restoreGState()
    }
}
