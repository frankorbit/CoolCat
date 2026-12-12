import AppKit

/// 爬墙时从侧面看向上方。鼻梁、单眼和耳根跟随头骨，不受桌面光标的方向影响。
struct ClimbProfile {
    let rig: CatRig?
    let palette: CatRenderer.WalkerPalette
    private var breed: CatBreed? {
        rig?.breed
    }

    private var ink: NSColor {
        palette.outline
    }

    private var coat: NSColor {
        palette.body
    }

    private var light: NSColor {
        rig?.light ?? palette.belly ?? coat
    }

    private var point: NSColor {
        breed?.isPoint == true ? palette.ears : coat
    }

    private var snout: CGFloat {
        breed?.flatFace == true ? 27 : 34
    }

    func draw(in ctx: CGContext, blink: Bool) {
        let scale: CGFloat = breed?.largeEars == true || breed == .siamese ? 0.86 : 1
        let round: CGFloat = [.blue, .blueWhite, .gold, .silver, .persian, .fold, .exotic].contains(breed) ? 1.12 : 1
        ctx.scaleBy(x: scale, y: scale * round)
        ctx.setStrokeColor(ink.cgColor)
        ctx.setLineWidth(1.12)
        ear(in: ctx, far: true)
        let head = CGMutablePath()
        head.begin(-29, 1)
        head.addCurve(to: CGPoint(x: 25, y: -6), control1: CGPoint(x: -30, y: -33),
                      control2: CGPoint(x: 19, y: -34))
        head.arcTo(25, -2, snout, 1)
        head.arcTo(snout + 2, 9, snout - 4, 10)
        head.arcTo(snout - 6, 17, 18, 17)
        if breed?.tuft == true {
            head.arcTo(10, 23, 3, 29)
            head.edge(4, 24)
            head.arcTo(-8, 31, -19, 27)
            head.edge(-14, 24)
            head.arcTo(-28, 21, -34, 12)
            head.edge(-29, 13)
            head.arcTo(-33, 5, -29, 1)
        } else {
            head.addCurve(to: CGPoint(x: -29, y: 1), control1: CGPoint(x: -1, y: 30),
                          control2: CGPoint(x: -29, y: 26))
        }
        head.closeSubpath()
        ctx.setFillColor(coat.cgColor)
        ctx.addPath(head)
        ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(head)
        ctx.clip()
        markings(in: ctx)
        rig?.furLight(in: ctx, center: CGPoint(x: -2, y: -11), radius: 38)
        rig?.glow(ctx, ink.withAlphaComponent(0.20), at: CGPoint(x: -6, y: 30), size: CGSize(width: 35, height: 21))
        ctx.restoreGState()
        ctx.addPath(head)
        ctx.strokePath()
        ear(in: ctx, far: false)
        muzzle(in: ctx)
        eye(in: ctx, blink: blink)
    }

    private func ear(in ctx: CGContext, far: Bool) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: far ? 2 : -15, y: far ? -19 : -10)
        let size = CGFloat(rig?.spec.shape.earSize ?? 1)
        ctx.scaleBy(x: (far ? 0.65 : 1) * sqrt(size), y: (far ? 0.62 : 1) * size)
        let edge = CGMutablePath()
        edge.begin(-11, 6)
        if breed == .fold {
            edge.arcTo(-19, -13, 9, -9)
            edge.arcTo(15, 6, -8, 2)
        } else {
            let tip: CGFloat = breed == .maine ? -26 : -22
            edge.arcTo(-12, -7, -6, tip + 2)
            edge.arcTo(-4, tip - 3, 0, tip + 1)
            edge.arcTo(10, -10, 12, -3)
            if breed == .maine {
                ctx.move(to: CGPoint(x: -4, y: tip + 3))
                ctx.addLine(to: CGPoint(x: -5, y: tip - 6))
                ctx.addLine(to: CGPoint(x: -1, y: tip + 4))
                ctx.setFillColor(ink.cgColor)
                ctx.fillPath()
            }
        }
        ctx.setFillColor((far ? HexColor.mix(point, ink, 0.23) : point).cgColor)
        ctx.addPath(edge)
        ctx.drawPath(using: .fillStroke)
        guard !far, breed != .fold else { return }
        let shell = CGMutablePath()
        shell.begin(-5, 1)
        shell.arcTo(-6, -9, -3, -18)
        shell.arcTo(4, -13, 8, -5)
        shell.arcTo(3, -6, -5, 1)
        ctx.addPath(shell)
        let color = breed == .blue ? ink : CatRenderer.rgb(0xF39C96)
        ctx.setFillColor(HexColor.mix(point, color, 0.56).cgColor)
        ctx.fillPath()
    }

    private func markings(in ctx: CGContext) {
        guard let rig else { return }
        if rig.breed.isPoint {
            rig.glow(ctx, point, at: CGPoint(x: 26, y: 0), size: CGSize(width: 34, height: 25))
            rig.glow(ctx, point, at: CGPoint(x: 25, y: 1), size: CGSize(width: 28, height: 20))
        } else if rig.breed.bib || rig.breed.tuft || rig.breed.striped || [.gold, .silver].contains(rig.breed) {
            let bib = CGMutablePath()
            bib.begin(-36, rig.breed.tuft ? 8 : 26)
            bib.arcTo(6, 16, 19, 3)
            bib.arcTo(25, 2, 28, rig.breed.bib ? -15 : 0)
            bib.edge(38, -9)
            bib.edge(38, 32)
            bib.edge(-36, 32)
            rig.paint(bib, in: ctx, color: light)
        }
        if rig.breed.striped {
            let streaks = CGMutablePath()
            streaks.begin(0, -27)
            streaks.arcTo(9, -21, 10, -12)
            streaks.arcTo(4, -19, -6, -23)
            streaks.begin(9, -26)
            streaks.arcTo(17, -20, 16, -13)
            streaks.edge(6, -25)
            for line: CGFloat in [0, 6] {
                streaks.begin(-24, line + 3)
                streaks.arcTo(-9, line + 6, 6, line - 1)
                streaks.arcTo(-6, line + 10, -27, line + 9)
            }
            rig.paint(streaks, in: ctx, color: rig.marking.withAlphaComponent(0.82))
        } else if rig.breed == .tortie || rig.breed == .calico {
            let patch = rig.breed == .tortie ? light : rig.marking
            rig.oval(ctx, patch, CGRect(x: -3, y: -26, width: 19, height: 14))
            rig.oval(ctx, patch, CGRect(x: -29, y: 1, width: 18, height: 11))
        }
    }

    private func muzzle(in ctx: CGContext) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: snout, y: 1)
        let nose = CGMutablePath()
        nose.begin(-5, 0)
        nose.arcTo(4, -3, 0, 4)
        nose.arcTo(-3, 4, -5, 0)
        ctx.setFillColor((rig?.noseTint ?? ink).cgColor)
        ctx.addPath(nose)
        ctx.fillPath()
        ctx.move(to: CGPoint(x: -3, y: 9))
        ctx.addQuadCurve(to: CGPoint(x: -12, y: 8), control: CGPoint(x: -9, y: 12))
        ctx.strokePath()
        ctx.setLineWidth(0.7)
        ctx.setStrokeColor((breed?.dark == true ? NSColor.white : ink).withAlphaComponent(0.53).cgColor)
        for offset: CGFloat in [0, 4] {
            ctx.move(to: CGPoint(x: -16, y: 6 + offset))
            ctx.addQuadCurve(to: CGPoint(x: -38, y: 4 + offset * 2), control: CGPoint(x: -26, y: 3 + offset))
        }
        ctx.strokePath()
    }

    private func eye(in ctx: CGContext, blink: Bool) {
        ctx.translateBy(x: snout - 19, y: -5)
        if blink {
            ctx.move(to: CGPoint(x: -7, y: -2))
            ctx.addQuadCurve(to: CGPoint(x: 6, y: -1), control: CGPoint(x: 0, y: 4))
            ctx.strokePath()
            return
        }
        if breed?.almond == true { ctx.scaleBy(x: 1, y: 0.86) }
        let lid = CGMutablePath()
        lid.begin(-8, -3)
        lid.addCurve(to: CGPoint(x: 6, y: -3), control1: CGPoint(x: -4, y: -9), control2: CGPoint(x: 5, y: -9))
        lid.addCurve(to: CGPoint(x: -8, y: -3), control1: CGPoint(x: 10, y: 9), control2: CGPoint(x: -5, y: 10))
        ctx.addPath(lid)
        ctx.setFillColor(palette.eye.cgColor)
        ctx.drawPath(using: .fillStroke)
        ctx.addPath(lid)
        ctx.clip()
        ctx.setFillColor(CatRenderer.rgb(0x271F30).cgColor)
        ctx.fillEllipse(in: CGRect(x: -3.5, y: -7, width: 9.7, height: 11.8))
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: 0, y: -5, width: 3.5, height: 3.5))
    }
}
