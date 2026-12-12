import AppKit

extension CatRig {
    static var usesDesk: Bool {
        PetLibrary.shared.renderedSpec(for: CatSettings.shared.coatTheme)?.usesBreedRig == true
    }

    static let deskBounds = CGRect(x: 76, y: 212, width: 183, height: 44)

    /// 键帽与爪子的物理目标共用这个投影。空格仍在靠猫的一侧。
    static func keyPoint(column: CGFloat, row: CGFloat) -> CGPoint {
        CGPoint(x: CatPhysics.seatAnchor.x + (column - 0.5) * (119 + 13 * row), y: 223 + row * 20)
    }

    private struct KeyColors {
        let cap: NSColor
        let base: NSColor
        let accent: NSColor
        let label: NSColor
        let edge: NSColor

        let legends: Bool
        let glow: NSColor

        init(_ settings: CatSettings) {
            legends = settings.showKeyLegends
            glow = settings.eyeTheme.glowColor
            let theme = settings.keyboardTheme
            switch theme {
            case .classicMilk:
                cap = CatRenderer.rgb(0xFFF6E7)
                base = CatRenderer.rgb(0xE8D1BA)
                accent = CatRenderer.rgb(0xE99048)
                edge = CatRenderer.rgb(0x946F55)
            case .midnightHacker:
                cap = CatRenderer.rgb(0x373344)
                base = CatRenderer.rgb(0x1D1B25)
                accent = CatRenderer.rgb(0xBAE234)
                edge = CatRenderer.rgb(0x12101B)
            case .retroCream:
                cap = CatRenderer.rgb(0xEEDBBB)
                base = CatRenderer.rgb(0xB78B6D)
                accent = CatRenderer.rgb(0xDB5B2F)
                edge = CatRenderer.rgb(0x664733)
            }
            label = theme == .midnightHacker ? .white : CatRenderer.rgb(0x49343B)
        }
    }

    func drawKeyboard(in ctx: CGContext, physics: CatPhysics, settings: CatSettings) {
        let colors = KeyColors(settings)
        ctx.saveGState()
        ctx.setLineJoin(.round)
        ctx.setFillColor(ink.withAlphaComponent(0.14).cgColor)
        ctx.fillEllipse(in: CGRect(x: 109, y: 247, width: 150, height: 8))
        let front = CGPath(roundedRect: CGRect(x: 114, y: 239, width: 140, height: 13),
                           cornerWidth: 3, cornerHeight: 3, transform: nil)
        paint(front, in: ctx, color: colors.base, border: 1.05)
        let deck = CatRenderer.roundedQuadPath(tl: CGPoint(x: 123, y: 221), tr: CGPoint(x: 245, y: 221),
                                               br: CGPoint(x: 255, y: 246), bl: CGPoint(x: 113, y: 246), radius: 3)
        paint(deck, in: ctx, color: colors.cap, border: 1.05)
        for cap in KeyboardLayout.keycaps.reversed() {
            let light = physics.keyGlow[cap.key] ?? 0
            drawKey(in: ctx, cap: cap, colors: colors, light: light)
        }
        for (key, level) in physics.keyGlow where level > 0.05 {
            CatRenderer.drawRadialGlow(in: ctx, center: KeyboardLayout.canvasPoint(for: key),
                                       radius: 12, color: colors.glow.withAlphaComponent(0.38 * level))
        }
        ctx.restoreGState()
    }

    private func drawKey(in ctx: CGContext, cap: VisualKeycap, colors: KeyColors, light: CGFloat) {
        let left = 1 - cap.xUnits - cap.widthUnits + 0.002
        let right = 1 - cap.xUnits - 0.002
        let row = 1 - CGFloat(cap.row + 1) / 5 + light * 0.045
        let path = CatRenderer.roundedQuadPath(tl: Self.keyPoint(column: left, row: row),
                                               tr: Self.keyPoint(column: right, row: row),
                                               br: Self.keyPoint(column: right, row: row + 0.185),
                                               bl: Self.keyPoint(column: left, row: row + 0.185), radius: 0.9)
        let capColor = cap.isAmberAccent ? colors.accent : colors.cap
        ctx.saveGState()
        ctx.translateBy(x: 0, y: 0.94)
        paint(path, in: ctx, color: colors.edge)
        ctx.restoreGState()
        paint(path, in: ctx, color: light > 0 ? HexColor.mix(capColor, colors.glow, light * 0.7) : capColor)
        stroke(path, in: ctx, width: 0.33, color: colors.edge)
        guard colors.legends else { return }
        let label = CatRenderer.keycapLegend(cap.key) as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 4, weight: .medium),
                                                         .foregroundColor: colors.label.withAlphaComponent(0.6)]
        let size = label.size(withAttributes: attributes)
        let center = path.boundingBoxOfPath
        ctx.saveGState()
        ctx.translateBy(x: center.midX, y: center.midY)
        ctx.scaleBy(x: -1, y: -0.76)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        label.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2), withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }
}

extension KeyboardLayout {
    /// 将按键映射到当前猫的键盘，逻辑层的键位表无需依赖绘制资源。
    static func canvasPoint(u column: CGFloat, v row: CGFloat) -> CGPoint {
        if CatRig.usesDesk { return CatRig.keyPoint(column: 1 - column, row: 1 - row) }
        return screenQuadPoint(su: 1 - column, sv: 1 - row)
    }

    static func canvasPoint(for key: PhysicalKey) -> CGPoint {
        let center = lookup[key.visualKey]?.normalizedCenter ?? CGPoint(x: 0.5, y: 0.5)
        return canvasPoint(u: center.x, v: center.y)
    }
}
