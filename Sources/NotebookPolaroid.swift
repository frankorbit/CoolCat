import AppKit

// MARK: - Stamps & Photos

extension NotebookArt {
    /// 一个斜着盖的圆章
    static func drawStamp(_ text: String, center: CGPoint, color: NSColor, angle: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        ctx.setStrokeColor(color.withAlphaComponent(0.8).cgColor)
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: CGRect(x: -22, y: -22, width: 44, height: 44))
        ctx.setLineWidth(0.8)
        ctx.strokeEllipse(in: CGRect(x: -18, y: -18, width: 36, height: 36))
        let pen = NotebookPen(ctx: ctx)
        // 四个字的章（手下败将）排成两行
        let rows = text.count > 2 ? [String(text.prefix(2)), String(text.dropFirst(2))] : [text]
        let font = hand(rows.count > 1 ? 11 : 13, bold: true)
        let lineHeight = pen.measure(text, font: font).height - 1
        for (index, row) in rows.enumerated() {
            let size = pen.measure(row, font: font)
            let top = -lineHeight * CGFloat(rows.count) / 2 + CGFloat(index) * lineHeight
            pen.write(row, at: CGPoint(x: -size.width / 2, y: top), font: font, color: color.withAlphaComponent(0.85))
        }
        ctx.restoreGState()
    }

    /// 圆框里的猫头像（只露上半身）；不知道长什么样就画个问号
    static func drawPortrait(_ look: CatProfile?, center: CGPoint, in ctx: CGContext) {
        let frame = CGRect(x: center.x - 22, y: center.y - 22, width: 44, height: 44)
        ctx.saveGState()
        ctx.setFillColor(CatRenderer.rgb(0xF3E6D3).cgColor)
        ctx.fillEllipse(in: frame)
        if let look {
            ctx.addEllipse(in: frame)
            ctx.clip()
            let pose = CatRenderer.WalkerPose(pose: .sit, phase: 0, facing: 1, air: 0, time: 0.4, blink: false)
            drawCat(pose, profile: look, feet: CGPoint(x: center.x - 4, y: center.y + 40), scale: 0.42, in: ctx)
        } else {
            let pen = NotebookPen(ctx: ctx)
            let font = hand(22, bold: true)
            let size = pen.measure("?", font: font)
            pen.write("?", at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2), font: font,
                      color: Ink.faint)
        }
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setStrokeColor(CatRenderer.rgb(0xD9C4A8).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: frame)
        ctx.restoreGState()
    }

    /// 一张歪歪贴着的拍立得：客人的照片、名字、在我家遭遇了什么，可能还盖个章
    static func drawPolaroid(_ guest: VisitGuestEntry, at origin: CGPoint, tilt: CGFloat, pen: NotebookPen) {
        let ctx = pen.ctx
        let card = CGRect(x: 0, y: 0, width: Polaroid.width, height: Polaroid.height)
        ctx.saveGState()
        ctx.translateBy(x: origin.x + card.midX, y: origin.y + card.midY)
        ctx.rotate(by: tilt)
        ctx.translateBy(x: -card.midX, y: -card.midY)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: NSColor(white: 0, alpha: 0.22).cgColor)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fill(card)
        ctx.restoreGState()
        let photo = CGRect(x: 7, y: 7, width: Polaroid.width - 14, height: Polaroid.photoHeight)
        ctx.saveGState()
        ctx.clip(to: photo)
        ScenePaint.fillPhoto(photo, in: ctx)
        let pose = CatRenderer.WalkerPose(pose: .sit, phase: 0, facing: 1, air: 0, time: 0.4, blink: false)
        drawCat(pose, profile: guest.profile, feet: CGPoint(x: photo.midX - 2, y: photo.maxY - 3), scale: 0.4,
                in: ctx)
        ctx.restoreGState()
        let nameFont = hand(14, bold: true)
        let nameSize = pen.measure(guest.name, font: nameFont)
        pen.write(guest.name, at: CGPoint(x: max(4, card.midX - nameSize.width / 2), y: photo.maxY + 4),
                  font: nameFont, color: Ink.main, width: card.width - 8)
        pen.write(guest.notes.prefix(3).joined(separator: "\n"), at: CGPoint(x: 8, y: photo.maxY + 22),
                  font: hand(9.5), color: Ink.soft, width: card.width - 12)
        if let stamp = guest.stamp {
            drawStamp(stamp, center: CGPoint(x: photo.maxX - 14, y: photo.minY + 16),
                      color: stamp == "饭友" ? Ink.green : Ink.red, angle: -0.3, in: ctx)
        }
        ctx.restoreGState()
        // 一小截胶带把照片粘在本子上
        drawTape(at: CGPoint(x: origin.x + card.midX, y: origin.y + 1), angle: tilt * 3, length: 44, in: ctx)
    }
}

extension NotebookArt {
    /// 一张还空着的相框：虚线、问号、「等你来玩」
    static func drawEmptyPolaroid(at origin: CGPoint, tilt: CGFloat, pen: NotebookPen) {
        let ctx = pen.ctx
        let card = CGRect(x: 0, y: 0, width: Polaroid.width, height: Polaroid.height - 22)
        ctx.saveGState()
        ctx.translateBy(x: origin.x + card.midX, y: origin.y + card.midY)
        ctx.rotate(by: tilt)
        ctx.translateBy(x: -card.midX, y: -card.midY)
        ctx.setStrokeColor(Ink.faint.cgColor)
        ctx.setLineWidth(1.4)
        ctx.setLineDash(phase: 0, lengths: [5, 4])
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 4, cornerHeight: 4, transform: nil))
        ctx.strokePath()
        let font = hand(28, bold: true)
        let size = pen.measure("?", font: font)
        pen.write("?", at: CGPoint(x: card.midX - size.width / 2, y: 22), font: font, color: Ink.faint)
        let caption = "等你来玩"
        let captionSize = pen.measure(caption, font: hand(12))
        pen.write(caption, at: CGPoint(x: card.midX - captionSize.width / 2, y: card.maxY - 26), font: hand(12),
                  color: Ink.faint)
        ctx.restoreGState()
    }
}

/// 照片的底色：上面是墙、下面是地板
enum ScenePaint {
    static func fillPhoto(_ rect: CGRect, in ctx: CGContext) {
        ctx.setFillColor(CatRenderer.rgb(0xDCEBF5).cgColor)
        ctx.fill(rect)
        ctx.setFillColor(CatRenderer.rgb(0xE9D7BC).cgColor)
        ctx.fill(CGRect(x: rect.minX, y: rect.maxY - 14, width: rect.width, height: 14))
    }
}
