import AppKit

extension CatRig {
    /// 尾根沿用步态的胯部投影。收至正面时让中心线和花纹一起进入躯干后面。
    func breedTail(in ctx: CGContext, curl: CGFloat, sway: CGFloat) {
        let width = CGFloat(spec.shape.tailWidth) * (breed == .sphynx ? 24 : 32)
        let tuft = breed.tuft
        let start = CGPoint(x: 0, y: -7)
        let tip = CGPoint(x: (14 + sway) * curl, y: tuft ? -146 : -160)
        let first = CGPoint(x: -95 * curl, y: -26)
        let second = CGPoint(x: (-113 + sway) * curl, y: -172)
        let spine = CGMutablePath()
        spine.move(to: start)
        spine.addCurve(to: tip, control1: first, control2: second)
        let silhouette: CGPath = if tuft {
            plume(curl: curl, sway: sway)
        } else {
            spine.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
        }
        paint(silhouette, in: ctx, color: tailTint, border: 2.5)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.addPath(silhouette)
        ctx.clip()
        if breed.striped || breed == .tortie || breed == .calico {
            drawRings(in: ctx, path: [start, first, second, tip])
        }
        glow(ctx, NSColor.white.withAlphaComponent(0.22), at: tip, size: CGSize(width: 98, height: 75))
        if tuft {
            let shadow = CGMutablePath()
            shadow.begin(-90, -54)
            shadow.arcTo(-39, -48, -41, -116)
            shadow.arcTo(-21, -98, -30, -77)
            shadow.arcTo(-4, -91, 4, -128)
            shadow.edge(62, -94); shadow.edge(10, 4)
            paint(shadow, in: ctx, color: ink.withAlphaComponent(0.19))
        } else {
            ctx.translateBy(x: -width * 0.14, y: -width * 0.18)
            ctx.addRect(ctx.boundingBoxOfClipPath)
            ctx.addPath(silhouette)
            ctx.setFillColor(ink.withAlphaComponent(0.18).cgColor)
            ctx.fillPath(using: .evenOdd)
        }
    }

    private func plume(curl: CGFloat, sway: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let tip = sway * 0.9
        path.begin(7, -2)
        path.arcTo(-81, -8, -96, -65)
        path.edge(-83, -57)
        path.arcTo(-114, -92, -89, -135)
        path.edge(-88, -116)
        path.arcTo(-68, -173, tip - 16, -178)
        path.edge(tip - 31, -184)
        path.arcTo(tip + 28, -195, tip + 37, -148)
        path.edge(tip + 41, -161)
        path.arcTo(tip + 57, -109, tip + 4, -87)
        path.arcTo(-29, -64, 11, -23)
        path.closeSubpath()
        var transform = CGAffineTransform(scaleX: 0.49 + 0.51 * curl, y: breed == .cream ? 0.84 : 1)
        return path.copy(using: &transform) ?? path
    }

    private func drawRings(in ctx: CGContext, path: [CGPoint]) {
        let color = breed == .tortie ? light : marking
        let count = breed.tuft || breed == .calico || breed == .tortie ? 3 : 5
        let alpha: CGFloat = breed == .cream ? 0.17 : (breed == .exotic || breed.tuft ? 0.42 : 0.88)
        for index in 0 ..< count {
            let time = (CGFloat(index) + 0.68) / CGFloat(count)
            let rest = 1 - time
            func coordinate(_ axis: KeyPath<CGPoint, CGFloat>) -> CGFloat {
                let values = path.map { $0[keyPath: axis] }
                let start = rest * rest * (rest * values[0] + 3 * time * values[1])
                let end = time * time * (3 * rest * values[2] + time * values[3])
                return start + end
            }
            let band = CGMutablePath()
            ctx.saveGState()
            ctx.translateBy(x: coordinate(\.x), y: coordinate(\.y))
            ctx.rotate(by: (time - 0.46) * 2.75 * min(1, abs(path[1].x) / 80))
            band.begin(-61, -6); band.arcTo(0, -18, 58, -5)
            band.edge(57, 11); band.arcTo(0, 1, -61, 16)
            paint(band, in: ctx, color: color.withAlphaComponent(alpha))
            ctx.restoreGState()
        }
    }
}
