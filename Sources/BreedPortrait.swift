import AppKit

extension CGMutablePath {
    func begin(_ posX: CGFloat, _ posY: CGFloat) {
        move(to: CGPoint(x: posX, y: posY))
    }

    func edge(_ posX: CGFloat, _ posY: CGFloat) {
        addLine(to: CGPoint(x: posX, y: posY))
    }

    func arcTo(_ ctrlX: CGFloat, _ ctrlY: CGFloat, _ posX: CGFloat, _ posY: CGFloat) {
        addQuadCurve(to: CGPoint(x: posX, y: posY), control: CGPoint(x: ctrlX, y: ctrlY))
    }
}

extension CatRig {
    private func earPoint(_ side: CGFloat, _ face: Expression) -> CGPoint {
        let size = CGFloat(spec.shape.earSize)
        let height: CGFloat = breed == .maine ? 56 : 20 + 23 * size
        let spread = breed.largeEars ? (breed == .sphynx ? 56 : 61) : (size > 1.2 ? 43 : 36)
        return CGPoint(x: side * (CGFloat(spread) + face.fold * 5) - 3 * face.yaw,
                       y: -height + face.fold * 16 + side * (face.twitch + face.yaw * 2))
    }

    func headPath(_ face: Expression) -> CGPath {
        guard breed != .blue else { return Self.silhouette(face) }
        let path = CGMutablePath()
        let right = earPoint(1, face), left = earPoint(-1, face)
        let wedge = spec.shape.headShape == .wedge
        let root: CGFloat = breed.largeEars ? 17 : 14
        let earBase: CGFloat = breed.largeEars ? 43 : 40
        path.begin(-root, -29)
        path.arcTo(0, -33, root, -29)
        if spec.shape.wavyCoat {
            path.arcTo(right.x + 4, right.y - 15, right.x, right.y + 6)
            path.arcTo(right.x - 1, right.y + 30, earBase, -13)
        } else if breed == .fold {
            path.arcTo(43, -31, 44, -10)
        } else {
            path.arcTo(right.x - 3, right.y - 5, right.x, right.y)
            path.arcTo(right.x + 7, right.y + 6, earBase, -13)
        }
        if breed.tuft {
            outlineTufts(path)
        } else if wedge {
            let edge: CGFloat = breed.largeEars ? 44 : 48
            path.arcTo(edge + 6, 3, edge - 5, 13)
            path.arcTo(12, 36, 0, 35)
            path.arcTo(-12, 36, 5 - edge, 13)
            path.arcTo(-edge - 6, 3, -earBase, -13)
        } else {
            let width: CGFloat = breed.flatFace ? 54 : 50
            path.arcTo(width, -3, width, 8)
            path.arcTo(width, 36, 0, 37)
            path.arcTo(-width, 36, -width, 8)
            path.arcTo(-width, -3, breed == .fold ? -44 : -40, breed == .fold ? -10 : -13)
        }
        if spec.shape.wavyCoat {
            path.arcTo(left.x + 1, left.y + 30, left.x, left.y + 6)
            path.arcTo(left.x - 4, left.y - 15, -root, -29)
        } else if breed == .fold {
            path.arcTo(-43, -31, -root, -29)
        } else {
            path.arcTo(left.x - 7, left.y + 6, left.x, left.y)
            path.arcTo(left.x + 3, left.y - 5, -root, -29)
        }
        path.closeSubpath()
        return path
    }

    private func outlineTufts(_ path: CGMutablePath) {
        path.arcTo(44, 1, 53, 3)
        path.arcTo(50, 6, 46, 6)
        path.arcTo(49, 12, 56, 13)
        path.arcTo(51, 18, 45, 17)
        path.arcTo(48, 26, 50, 27)
        path.arcTo(41, 25, 35, 29)
        path.arcTo(0, 46, -35, 29)
        path.arcTo(-41, 25, -50, 27)
        path.arcTo(-48, 26, -45, 17)
        path.arcTo(-51, 18, -56, 13)
        path.arcTo(-49, 12, -46, 6)
        path.arcTo(-50, 6, -53, 3)
        path.arcTo(-44, 1, -40, -13)
    }

    func drawEars(in ctx: CGContext, face: Expression) {
        for side: CGFloat in [-1, 1] {
            withSide(side, in: ctx) {
                let ear = CGMutablePath()
                if breed == .fold {
                    ear.begin(16, -30)
                    ear.arcTo(36, -33, 46, -15)
                    ear.arcTo(44, -7, 39, -6)
                    ear.arcTo(27, -10, 16, -30)
                    paint(ear, in: ctx, color: shade, border: 1.3)
                    let crease = CGMutablePath()
                    crease.begin(23, -25); crease.arcTo(39, -20, 41, -9)
                    stroke(crease, in: ctx, width: 1.5, color: marking)
                    return
                }
                let tip = earPoint(side, face)
                let end = side * tip.x
                ear.begin(10, -28); ear.edge(end + 4, tip.y - 10); ear.edge(end + 13, -13); ear.edge(41, -8)
                ear.arcTo(28, -26, 10, -28)
                if breed.isPoint || breed == .ragdoll || (breed == .calico && side > 0) {
                    paint(ear, in: ctx, color: breed == .calico ? marking : spec.mainColor)
                }
                let pink = CGMutablePath()
                pink.begin(21, -25)
                pink.arcTo(end - 7, tip.y + 5, end - 1, tip.y + 5)
                pink.arcTo(end + 4, tip.y + 8, breed.largeEars ? 40 : 36, -15)
                pink.arcTo(31, -24, 21, -25)
                let inside = HexColor.mix(CatRenderer.rgb(0xF39B92), ink, breed.dark || breed.isPoint ? 0.64 : 0.17)
                paint(pink, in: ctx, color: inside)
                let down = CGMutablePath()
                down.begin(21, -25); down.arcTo(30, -24, 37, -15); down.edge(35, -21)
                down.arcTo(33, -20, 30, -23); down.edge(32, -24)
                paint(down, in: ctx, color: HexColor.mix(fur, .white, 0.26))
                if breed == .maine {
                    let tuft = CGMutablePath()
                    tuft.begin(end, tip.y); tuft.edge(34, -44); tuft.edge(40, -34); tuft.edge(end + 2, tip.y)
                    paint(tuft, in: ctx, color: ink)
                }
            }
        }
    }

    func drawPortrait(in ctx: CGContext, face: Expression) {
        let pearl = NSColor.white.withAlphaComponent(breed.dark ? 0.16 : 0.36)
        glow(ctx, pearl, at: CGPoint(x: -14, y: -21), size: CGSize(width: 55, height: 36))
        ctx.saveGState()
        ctx.translateBy(x: face.yaw * 12, y: face.pitch * 6)
        if breed.isPoint {
            glow(ctx, spec.mainColor, at: CGPoint(x: 0, y: 7), size: CGSize(width: 49, height: 34))
            glow(ctx, spec.mainColor, at: CGPoint(x: 0, y: 11), size: CGSize(width: 41, height: 28))
            for sign: CGFloat in [-1, 1] {
                glow(
                    ctx,
                    spec.mainColor.withAlphaComponent(0.89),
                    at: CGPoint(x: sign * 20, y: 1),
                    size: CGSize(width: 21, height: 19)
                )
            }
        }
        if breed == .calico {
            let patch = CGMutablePath()
            patch.begin(2, -36); patch.edge(68, -32); patch.edge(66, 25); patch.edge(22, 20)
            patch.arcTo(2, 10, 2, -36)
            paint(patch, in: ctx, color: marking)
        }
        if breed == .tortie {
            let blaze = CGMutablePath()
            blaze.begin(-5, -35); blaze.edge(23, -36); blaze.edge(12, -19); blaze.edge(16, -21)
            blaze.arcTo(9, -17, 7, -2); blaze.edge(5, -5); blaze.edge(1, 8); blaze.edge(-3, -7); blaze.edge(-6, -5)
            paint(blaze, in: ctx, color: light)
            mottles(in: ctx)
        }
        if breed.striped, breed != .orangeWhite { forehead(in: ctx) }
        if breed.bib {
            let bib = CGMutablePath()
            let peak: CGFloat = breed == .tuxedo ? -5 : (breed == .ragdoll ? -25 : -19)
            bib.begin(0, peak)
            bib.arcTo(11, 19, 65, 13)
            bib.edge(66, 47); bib.edge(-66, 47); bib.edge(-65, 13)
            bib.arcTo(-11, 19, 0, peak)
            paint(bib, in: ctx, color: light)
        }
        if breed == .sphynx {
            for row in 0 ..< 3 {
                let band = CGMutablePath()
                let top = CGFloat(row) * 4 - 22
                band.begin(-15, top); band.arcTo(-7, top - 3, 0, top); band.arcTo(7, top + 3, 15, top)
                stroke(band, in: ctx, width: 1.15, color: marking.withAlphaComponent(0.45))
            }
        }
        drawCheeks(in: ctx)
        ctx.restoreGState()
    }

    private func drawCheeks(in ctx: CGContext) {
        for sign: CGFloat in [-1, 1] {
            let center = CGPoint(x: sign * 7, y: 15)
            if !breed.dark && !breed.isPoint && !breed.bib {
                glow(ctx, light, at: center, size: CGSize(width: 27, height: 18))
            }
            if breed.flatFace || breed == .maine {
                oval(ctx, light.withAlphaComponent(0.74), CGRect(x: center.x - 9, y: 5, width: 18, height: 13))
            }
            if breed == .tuxedo {
                oval(ctx, light, CGRect(x: center.x - 9, y: 7, width: 18, height: 14))
            }
            glow(ctx, CatRenderer.rgb(0xFD8469, breed.dark ? 0.18 : 0.24), at: CGPoint(x: sign * 29, y: 14),
                 size: CGSize(width: 10, height: 5.7))
        }
    }

    private func forehead(in ctx: CGContext) {
        let faint = breed == .cream || breed == .exotic
        let tone = marking.withAlphaComponent(faint ? 0.4 : 0.87)
        for index in -2 ... 2 {
            let offset = CGFloat(index) * 8
            let stripe = CGMutablePath()
            stripe.begin(offset - 4, -32)
            stripe.arcTo(offset + 1, -22, offset * 0.73, -7 - abs(offset) * 0.48)
            stripe.arcTo(offset + 5, -20, offset + 4, -32)
            paint(stripe, in: ctx, color: tone)
        }
        guard !faint, breed != .orangeWhite else { return }
        for side: CGFloat in [-1, 1] {
            withSide(side, in: ctx) {
                for line in 0 ... 1 {
                    let pos = CGFloat(line) * 10
                    let stripe = CGMutablePath()
                    stripe.begin(55, pos - 6); stripe.arcTo(41, pos - 6, 28, pos + 5)
                    stripe.arcTo(36, pos + 2, 55, pos + 3)
                    paint(stripe, in: ctx, color: tone)
                }
            }
        }
    }

    func mottles(in ctx: CGContext) {
        let patches: [(CGPoint, CGFloat)] = [
            (CGPoint(x: -24, y: -24), 11),
            (CGPoint(x: -11, y: -17), 6),
            (CGPoint(x: 4, y: -7), 4),
            (CGPoint(x: 30, y: -10), 10),
            (CGPoint(x: 39, y: 8), 5),
            (CGPoint(x: -31, y: 16), 6),
            (CGPoint(x: -12, y: 24), 4),
            (CGPoint(x: 33, y: 23), 3),
            (CGPoint(x: -7, y: -26), 4),
            (CGPoint(x: -38, y: -5), 4),
            (CGPoint(x: 17, y: -23), 3)
        ]
        for (center, size) in patches {
            let posX = center.x, posY = center.y
            let patch = CGMutablePath()
            patch.begin(posX - size, posY); patch.edge(posX - size * 0.4, posY - size)
            patch.arcTo(posX, posY - size * 0.4, posX + size, posY - size * 0.7)
            patch.arcTo(posX + size * 0.6, posY, posX + size * 1.3, posY + size * 0.4)
            patch.edge(posX + size * 0.9, posY + size * 0.31)
            patch.edge(posX + size * 0.5, posY + size * 0.9); patch.edge(posX, posY + size * 0.45)
            patch.arcTo(posX - size, posY + size, posX - size, posY)
            paint(patch, in: ctx, color: light.withAlphaComponent(0.85))
        }
    }
}
