import AppKit

// MARK: - Combat Badge

extension CatRenderer {
    /// 键盘下面常驻的小条：「⚔️ 17  ⚡ 83 ▮▮▮▯」，体力条够用绿、偏低黄、累趴了红色一闪一闪
    static func drawCombatBadge(in ctx: CGContext, physics: CatPhysics) {
        guard let badge = physics.combatBadge else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 8.5, weight: .bold),
            .foregroundColor: NSColor(calibratedWhite: 0.97, alpha: 1)
        ]
        let power = PaperArt.attributed(string: "⚔️ \(badge.power)", attributes: attrs)
        let stamina = PaperArt.attributed(string: "⚡ \(badge.stamina)", attributes: attrs)
        let tired = Stamina.isTired(badge.stamina)
        let color = tired ? rgb(0xE5484D) : (badge.stamina < 50 ? rgb(0xF2B63D) : rgb(0x4CC46A))
        let layout = CombatBadgeLayout(powerWidth: power.size().width, staminaWidth: stamina.size().width)
        ctx.saveGState()
        if tired { ctx.setAlpha(0.65 + 0.35 * abs(sin(physics.time * 2.5))) }
        let pill = layout.pill
        ctx.setFillColor(NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.13, alpha: 0.85).cgColor)
        let radius = pill.height / 2
        ctx.addPath(CGPath(roundedRect: pill, cornerWidth: radius, cornerHeight: radius, transform: nil))
        ctx.fillPath()
        let bar = layout.bar
        ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.18).cgColor)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()
        let level = max(0.08, CGFloat(Stamina.clamp(badge.stamina)) / CGFloat(Stamina.maximum))
        ctx.setFillColor(color.cgColor)
        ctx.addPath(CGPath(roundedRect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * level, height: bar.height),
                           cornerWidth: 2, cornerHeight: 2, transform: nil))
        ctx.fillPath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        power.draw(at: CGPoint(x: layout.powerX, y: layout.textY))
        stamina.draw(at: CGPoint(x: layout.staminaX, y: layout.textY))
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }
}

/// 战斗力小条的排版：贴在键盘底边下面、居中（键盘底边往右下斜，取中间那段的高度）
struct CombatBadgeLayout {
    static let height: CGFloat = 15
    static let padding: CGFloat = 7
    static let gap: CGFloat = 8
    static let barGap: CGFloat = 4
    static let barSize = CGSize(width: 22, height: 5)
    /// 键盘底边（含机身厚度）中间那一点下面留的空
    static let top: CGFloat = 300
    static let centerX: CGFloat = 194

    let pill: CGRect
    let bar: CGRect
    let powerX: CGFloat
    let staminaX: CGFloat
    let textY: CGFloat

    init(powerWidth: CGFloat, staminaWidth: CGFloat) {
        let width = Self.padding * 2 + powerWidth + Self.gap + staminaWidth + Self.barGap + Self.barSize.width
        pill = CGRect(x: (Self.centerX - width / 2).rounded(), y: Self.top, width: width.rounded(), height: Self.height)
        powerX = pill.minX + Self.padding
        staminaX = powerX + powerWidth + Self.gap
        textY = pill.minY + 1.5
        bar = CGRect(x: staminaX + staminaWidth + Self.barGap, y: pill.midY - Self.barSize.height / 2,
                     width: Self.barSize.width, height: Self.barSize.height)
    }
}
