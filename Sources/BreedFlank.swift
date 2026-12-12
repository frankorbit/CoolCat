import AppKit

extension CatRig {
    /// 躯干占据约 100 × 60 的局部坐标。转身时胸口移向中线，背斑随胯转走。
    func flank(in ctx: CGContext, bounds: CGRect, profile: CGFloat) {
        guard breed != .blue else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        ctx.scaleBy(x: bounds.width / 100, y: bounds.height / 60)
        ctx.saveGState()
        ctx.translateBy(x: (profile - 1) * 44, y: 0)
        backPattern(in: ctx)
        ctx.restoreGState()
        if breed.bib {
            let bib = CGMutablePath()
            let edge: CGFloat = breed == .tuxedo || breed == .smoke ? 24 : 4
            let throat = 38 * profile
            bib.begin(-68, edge + 10)
            bib.arcTo(-35, edge - 6, -15, edge + 3)
            if breed == .ragdoll {
                bib.edge(-7, edge - 2); bib.edge(-9, edge + 2)
            }
            bib.arcTo(9, edge + 6, throat - 12, 0)
            bib.arcTo(throat - 6, -8, throat - 9, -32)
            bib.edge(62, -32); bib.edge(62, 45); bib.edge(-68, 45)
            paint(bib, in: ctx, color: light)
        } else if breed.striped || [.gold, .silver, .russian].contains(breed) {
            glow(ctx, light.withAlphaComponent(0.85), at: CGPoint(x: 24 * profile, y: 25),
                 size: CGSize(width: 66, height: 34))
        }
        if breed == .gold || breed == .silver {
            glow(ctx, marking.withAlphaComponent(0.27), at: CGPoint(x: -18, y: -27),
                 size: CGSize(width: 68, height: 34))
        }
    }

    private func backPattern(in ctx: CGContext) {
        switch breed {
        case .bengal: rosettes(in: ctx)
        case .tortie:
            ctx.scaleBy(x: 1.12, y: 1.05)
            mottles(in: ctx)
        case .silverTabby: marble(in: ctx)
        case .orangeWhite, .calico:
            if breed == .calico {
                oval(ctx, marking, CGRect(x: -46, y: -43, width: 32, height: 41))
                oval(ctx, marking, CGRect(x: 19, y: -34, width: 36, height: 45))
            }
            oval(ctx, light, CGRect(x: -61, y: -5, width: 42, height: 40))
            oval(ctx, light, CGRect(x: -30, y: 0, width: 31, height: 20))
            if breed == .calico { oval(ctx, light, CGRect(x: -14, y: -9, width: 24, height: 27)) }
        case .devon, .smoke, .caramel, .sphynx: waves(in: ctx)
        default:
            if breed.striped { tabbyBack(in: ctx) }
        }
    }

    private func waves(in ctx: CGContext) {
        let bare = breed == .sphynx
        for row in 0 ..< (bare ? 1 : 3) {
            for column in 0 ..< 5 {
                let curl = CGMutablePath()
                let posX = CGFloat(column * 18 - 39 + (row % 2) * 8)
                let posY = CGFloat(row * 12 - 20)
                curl.begin(posX, posY)
                curl.arcTo(posX + 10, posY + 3, posX + 7, posY + (bare ? 28 : 11))
                curl.arcTo(posX + 6, posY + 4, posX, posY)
                paint(curl, in: ctx, color: marking.withAlphaComponent(bare ? 0.33 : 0.43))
            }
        }
    }

    private func tabbyBack(in ctx: CGContext) {
        let alpha: CGFloat = switch breed {
        case .cream: 0.24
        case .exotic: 0.48
        case .fold: 0.70
        default: 0.89
        }
        for index in 0 ..< 7 {
            let posX = CGFloat(index * 14 - 48) + sin(CGFloat(index)) * 3
            let reach = CGFloat(index.isMultiple(of: 2) ? 12 : 1)
            let band = CGMutablePath()
            band.begin(posX - 5, -42)
            band.arcTo(posX - 11, -15, posX + 11, reach)
            band.arcTo(posX - 2, -19, posX + 7, -42)
            paint(band, in: ctx, color: marking.withAlphaComponent(alpha))
        }
    }

    private func marble(in ctx: CGContext) {
        let color = marking.withAlphaComponent(0.98)
        for offset: CGFloat in [-32, 22] {
            let arc = CGMutablePath()
            arc.begin(offset - 13, -34)
            arc.arcTo(offset + 13, -15, offset - 1, 13)
            stroke(arc, in: ctx, width: 6.2, color: color)
        }
        let ring = CGRect(x: -23, y: -24, width: 39, height: 35)
        stroke(CGPath(ellipseIn: ring, transform: nil), in: ctx, width: 6, color: color)
        oval(ctx, color, ring.insetBy(dx: 10, dy: 9))
    }

    func rosettes(in ctx: CGContext) {
        for row in 0 ..< 3 {
            for column in 0 ..< 6 {
                let posX = CGFloat(column * 18 - 49 + (row % 2) * 8)
                let posY = CGFloat(row * 15 - 22) + 2 * sin(posX)
                ctx.saveGState()
                ctx.translateBy(x: posX, y: posY)
                ctx.rotate(by: sin(posX + posY) * 0.48)
                let spot = CGMutablePath()
                spot.begin(-6, -1); spot.arcTo(-6, -7, 2, -5)
                spot.arcTo(9, -3, 6, 2); spot.arcTo(1, 6, -4, 4)
                spot.arcTo(-7, 3, -6, -1)
                paint(spot, in: ctx, color: CatRenderer.rgb(0xA95522))
                stroke(spot, in: ctx, width: 2.2, color: marking)
                ctx.restoreGState()
            }
        }
    }
}
