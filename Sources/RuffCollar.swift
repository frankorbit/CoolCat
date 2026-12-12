import AppKit

extension CatRig {
    /// 长毛猫的外轮廓包含披肩毛。用原画双眼间距定颈宽，下巴位置按各自的口鼻和毛领校准。
    var ruffCollar: RuffCollar? {
        guard let seat = art?.seated, breed.tuft else { return nil }
        let eyeSpan = seat.span * seat.unit
        switch breed {
        case .persian: return RuffCollar(depth: 2.13 * eyeSpan, scale: eyeSpan / 18)
        case .maine: return RuffCollar(depth: 2.40 * eyeSpan, scale: eyeSpan / 17)
        case .ragdoll: return RuffCollar(depth: 2.46 * eyeSpan, scale: eyeSpan / 17)
        case .cream: return RuffCollar(depth: 1.96 * eyeSpan, scale: eyeSpan / 20)
        default: return nil
        }
    }
}

struct RuffCollar {
    let depth: CGFloat
    let scale: CGFloat

    func draw(in ctx: CGContext, center: CGPoint, tilt: CGFloat, accessory: CatAccessory, swing: CGFloat) {
        guard accessory == .bell || accessory == .scarf else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: tilt)
        ctx.translateBy(x: 0, y: depth)
        ctx.scaleBy(x: scale, y: scale)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2,
                      color: CatRenderer.rgb(0x502436).withAlphaComponent(0.22).cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { ctx.endTransparencyLayer() }
        let scarf = accessory == .scarf
        band(in: ctx, scarf: scarf)
        if scarf {
            knot(in: ctx, swing: swing)
        } else {
            CatRenderer.drawBell(in: ctx, hang: CGPoint(x: 0, y: 1.7), swing: swing)
        }
    }

    /// 毛尖盖住上沿，项圈比针织围巾更细，埋入毛中也更深。
    private func clipFur(in ctx: CGContext, scarf: Bool) {
        let opening = CGMutablePath()
        if !scarf {
            ctx.scaleBy(x: 0.78, y: 1)
            ctx.translateBy(x: 0, y: 3)
        }
        opening.begin(-36, -9)
        opening.arcTo(-30, -6, -24, -6)
        opening.edge(-27, -9)
        opening.arcTo(-24, -8, -16, -7)
        opening.edge(-19, -9)
        opening.arcTo(-9, -4, -2, -5)
        opening.arcTo(8, -4, 20, -9)
        opening.edge(17, -6)
        opening.arcTo(23, -6, 30, -10)
        opening.edge(27, -6)
        opening.arcTo(34, -7, 37, -10)
        opening.arcTo(35, -6, 28, -3)
        opening.edge(31, -3)
        opening.arcTo(25, 3, 16, 7)
        opening.edge(-16, 7)
        opening.arcTo(-26, 2, -32, -4)
        opening.edge(-28, -3)
        opening.arcTo(-34, -5, -36, -9)
        opening.closeSubpath()
        ctx.addPath(opening)
        ctx.clip()
        if !scarf { ctx.translateBy(x: 0, y: -3) }
    }

    private func band(in ctx: CGContext, scarf: Bool) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        clipFur(in: ctx, scarf: scarf)
        let arc = CGMutablePath()
        arc.begin(-40, -15)
        arc.arcTo(0, 15, 40, -15)
        func stroke(_ color: Int, _ width: CGFloat) {
            ctx.setStrokeColor(CatRenderer.rgb(color).cgColor)
            ctx.setLineWidth(width)
            ctx.addPath(arc)
            ctx.strokePath()
        }
        stroke(0x882F36, scarf ? 12 : 5)
        stroke(scarf ? 0xD64542 : 0xCB4054, scarf ? 10 : 3.5)
        ctx.translateBy(x: 0, y: -1)
        stroke(scarf ? 0xE9554C : 0xE96370, scarf ? 6 : 1)
        // 两侧进入绒毛阴影，保留中央的织纹和高光。
        let dark = CatRenderer.rgb(0x57202F, 0.55).cgColor
        let clear = CatRenderer.rgb(0x57202F, 0).cgColor
        let colors = [dark, clear, clear, dark] as CFArray
        let shade = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors,
            locations: [0, 0.29, 0.71, 1]
        )
        if let shade {
            ctx.addPath(arc.copy(strokingWithWidth: scarf ? 10 : 4, lineCap: .round, lineJoin: .round, miterLimit: 1))
            ctx.clip()
            ctx.drawLinearGradient(shade, start: CGPoint(x: -36, y: 0), end: CGPoint(x: 36, y: 0), options: [])
        }
        guard scarf else { return }
        ctx.setStrokeColor(CatRenderer.rgb(0x8B242B, 0.28).cgColor)
        ctx.setLineWidth(0.8)
        for column in stride(from: -30, through: 30, by: 5) {
            let pos = CGFloat(column)
            let row = 1 - 15 * pos * pos / 1600
            ctx.move(to: CGPoint(x: pos * 0.93, y: row - 5))
            ctx.addLine(to: CGPoint(x: pos * 1.07, y: row + 5))
        }
        ctx.strokePath()
    }

    private func knot(in ctx: CGContext, swing: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: 16, y: -1)
        ctx.rotate(by: -0.45 + min(0.24, max(-0.24, swing)))
        ctx.setStrokeColor(CatRenderer.rgb(0xA73137).cgColor)
        ctx.setLineWidth(1.3)
        for fiber in stride(from: -5, through: 5, by: 2) {
            let pos = CGFloat(fiber)
            ctx.move(to: CGPoint(x: pos, y: 22))
            ctx.addLine(to: CGPoint(x: pos - 0.6, y: 26 - abs(pos) / 6))
        }
        ctx.strokePath()
        let tail = CGMutablePath()
        tail.begin(-4, 1)
        tail.arcTo(-3, 13, -6, 22)
        tail.arcTo(0, 25, 7, 23)
        tail.arcTo(8, 12, 3, 1)
        tail.closeSubpath()
        ctx.setStrokeColor(CatRenderer.rgb(0x9C3436).cgColor)
        ctx.setLineWidth(1)
        ctx.setFillColor(CatRenderer.rgb(0xDA4844).cgColor)
        ctx.addPath(tail)
        ctx.drawPath(using: .fillStroke)
        ctx.saveGState()
        ctx.addPath(tail)
        ctx.clip()
        ctx.setStrokeColor(CatRenderer.rgb(0xFFE8D2).cgColor)
        ctx.setLineWidth(2)
        for row: CGFloat in [14, 18] {
            ctx.move(to: CGPoint(x: -7, y: row))
            ctx.addQuadCurve(to: CGPoint(x: 8, y: row + 1), control: CGPoint(x: 1, y: row + 2))
        }
        ctx.strokePath()
        ctx.restoreGState()
        drawFold(in: ctx)
    }

    private func drawFold(in ctx: CGContext) {
        let fold = CGMutablePath()
        fold.begin(-6, -5)
        fold.arcTo(1, -10, 7, -5)
        fold.arcTo(9, 0, 5, 6)
        fold.arcTo(0, 9, -7, 5)
        fold.arcTo(-9, 2, -6, -5)
        fold.closeSubpath()
        ctx.setFillColor(CatRenderer.rgb(0xEF6255).cgColor)
        ctx.addPath(fold)
        ctx.drawPath(using: .fillStroke)
        ctx.setStrokeColor(CatRenderer.rgb(0xB33136).cgColor)
        ctx.setLineWidth(1.5)
        ctx.move(to: CGPoint(x: -6, y: 4))
        ctx.addQuadCurve(to: CGPoint(x: 6, y: 3), control: CGPoint(x: 2, y: 9))
        ctx.strokePath()
        ctx.setStrokeColor(CatRenderer.rgb(0xFFAE89).cgColor)
        ctx.move(to: CGPoint(x: -4, y: -4))
        ctx.addQuadCurve(to: CGPoint(x: 2, y: -5), control: CGPoint(x: -2, y: -6))
        ctx.strokePath()
    }
}
