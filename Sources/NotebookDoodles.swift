import AppKit

// MARK: - Ink

/// 本子上的几种颜色
enum Ink {
    static let paper = CatRenderer.rgb(0xFFF9EC)
    static let rule = CatRenderer.rgb(0xD7E6F2)
    static let margin = CatRenderer.rgb(0xF4BDB4)
    static let main = CatRenderer.rgb(0x4B3A2C)
    static let soft = CatRenderer.rgb(0x8C7866)
    static let faint = CatRenderer.rgb(0xB3A392)
    static let red = CatRenderer.rgb(0xD9534F)
    static let green = CatRenderer.rgb(0x4E9A5C)
    static let marker = CatRenderer.rgb(0xFFB36B, 0.55)
    static let highlight = CatRenderer.rgb(0xFFE36E, 0.7)
    static let fish = CatRenderer.rgb(0x6FA8DC)
    static let paw = CatRenderer.rgb(0xF29BB0)
}

/// 拍立得照片的大小
enum Polaroid {
    static let width: CGFloat = 92
    static let height: CGFloat = 132
    static let photoHeight: CGFloat = 74
}

// MARK: - Paper

extension NotebookArt {
    /// 两页纸：奶白色、横格线、左边一道红色页边线，带一点阴影
    static func drawPaper(size: CGSize, in ctx: CGContext) {
        let paper = CGRect(x: margin, y: margin, width: pageWidth * 2, height: size.height - margin * 2)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 16, color: NSColor(white: 0, alpha: 0.28).cgColor)
        ctx.addPath(CGPath(roundedRect: paper, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.setFillColor(Ink.paper.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: paper, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.clip()
        // 横格线
        ctx.setStrokeColor(Ink.rule.cgColor)
        ctx.setLineWidth(0.8)
        var lineY = paper.minY + 56
        while lineY < paper.maxY - 8 {
            ctx.move(to: CGPoint(x: paper.minX, y: lineY))
            ctx.addLine(to: CGPoint(x: paper.maxX, y: lineY))
            lineY += 26
        }
        ctx.strokePath()
        // 两页各一道页边线
        ctx.setStrokeColor(Ink.margin.cgColor)
        ctx.setLineWidth(1)
        for pageX in [paper.minX + 18, paper.midX + 22] {
            ctx.move(to: CGPoint(x: pageX, y: paper.minY))
            ctx.addLine(to: CGPoint(x: pageX, y: paper.maxY))
        }
        ctx.strokePath()
        // 中缝的一点阴影：像本子摊开
        let fold = CGRect(x: paper.midX - 18, y: paper.minY, width: 36, height: paper.height)
        let colors = [NSColor(white: 0, alpha: 0).cgColor, NSColor(white: 0, alpha: 0.08).cgColor,
                      NSColor(white: 0, alpha: 0).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                     locations: [0, 0.5, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: fold.minX, y: 0), end: CGPoint(x: fold.maxX, y: 0),
                                   options: [])
        }
        ctx.restoreGState()
    }

    /// 中缝的一排线圈
    static func drawRings(size: CGSize, in ctx: CGContext) {
        let centerX = margin + pageWidth
        var ringY = margin + 26
        ctx.saveGState()
        while ringY < size.height - margin - 16 {
            ctx.setFillColor(CatRenderer.rgb(0x5E5248, 0.75).cgColor)
            ctx.fillEllipse(in: CGRect(x: centerX - 13, y: ringY - 3, width: 6, height: 6))
            ctx.fillEllipse(in: CGRect(x: centerX + 7, y: ringY - 3, width: 6, height: 6))
            ctx.setStrokeColor(CatRenderer.rgb(0x9AA3AD).cgColor)
            ctx.setLineWidth(2.6)
            ctx.addArc(center: CGPoint(x: centerX, y: ringY), radius: 11, startAngle: .pi * 1.08,
                       endAngle: .pi * 1.92, clockwise: false)
            ctx.strokePath()
            ctx.setStrokeColor(NSColor(white: 1, alpha: 0.7).cgColor)
            ctx.setLineWidth(0.9)
            ctx.addArc(center: CGPoint(x: centerX, y: ringY - 0.8), radius: 11, startAngle: .pi * 1.3,
                       endAngle: .pi * 1.6, clockwise: false)
            ctx.strokePath()
            ringY += 24
        }
        ctx.restoreGState()
    }

    /// 一截半透明的和纸胶带
    static func drawTape(at center: CGPoint, angle: CGFloat, length: CGFloat = 84, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        let rect = CGRect(x: -length / 2, y: -length * 0.12, width: length, height: length * 0.24)
        ctx.setFillColor(CatRenderer.rgb(0xF7A8B8, 0.72).cgColor)
        ctx.fill(rect)
        ctx.clip(to: rect)
        ctx.setStrokeColor(NSColor(white: 1, alpha: 0.45).cgColor)
        ctx.setLineWidth(4)
        var stripe = rect.minX - 20
        while stripe < rect.maxX {
            ctx.move(to: CGPoint(x: stripe, y: rect.maxY))
            ctx.addLine(to: CGPoint(x: stripe + 20, y: rect.minY))
            stripe += 11
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func drawClose(in rect: CGRect, hovered: Bool, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor((hovered ? CatRenderer.rgb(0xF2D9C4) : CatRenderer.rgb(0xF6EBDD)).cgColor)
        ctx.fillEllipse(in: rect)
        ctx.setStrokeColor(Ink.soft.cgColor)
        ctx.setLineWidth(1.8)
        ctx.setLineCap(.round)
        let inset = rect.insetBy(dx: 7, dy: 7)
        ctx.move(to: CGPoint(x: inset.minX, y: inset.minY))
        ctx.addLine(to: CGPoint(x: inset.maxX, y: inset.maxY))
        ctx.move(to: CGPoint(x: inset.maxX, y: inset.minY))
        ctx.addLine(to: CGPoint(x: inset.minX, y: inset.maxY))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 荧光笔 / 马克笔划的一道：两头圆、边上不太齐
    static func drawMarker(_ rect: CGRect, color: NSColor, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: rect.minX + 3, y: rect.minY + 1))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY - 1), control: CGPoint(x: rect.midX, y: rect.minY + 2))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 2, y: rect.maxY), control: CGPoint(x: rect.maxX + 3,
                                                                                         y: rect.midY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY + 1), control: CGPoint(x: rect.midX,
                                                                                        y: rect.maxY - 2))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }
}

// MARK: - Doodles

extension NotebookArt {
    /// 一条蓝色小鱼（朝右）
    static func drawFish(at center: CGPoint, size: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(Ink.fish.cgColor)
        let body = CGRect(x: center.x - size * 0.5, y: center.y - size * 0.24, width: size * 0.72, height: size * 0.48)
        ctx.fillEllipse(in: body)
        ctx.move(to: CGPoint(x: body.maxX - 2, y: center.y))
        ctx.addLine(to: CGPoint(x: center.x + size * 0.5, y: center.y - size * 0.24))
        ctx.addLine(to: CGPoint(x: center.x + size * 0.5, y: center.y + size * 0.24))
        ctx.closePath()
        ctx.fillPath()
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: body.minX + size * 0.12, y: center.y - size * 0.1, width: size * 0.12,
                                   height: size * 0.12))
        ctx.restoreGState()
    }

    /// 一个粉色爪印
    static func drawPaw(at center: CGPoint, size: CGFloat, alpha: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(Ink.paw.withAlphaComponent(alpha).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - size * 0.42, y: center.y - size * 0.1, width: size * 0.84,
                                   height: size * 0.66))
        let toes: [(CGFloat, CGFloat)] = [(-0.46, -0.3), (-0.16, -0.52), (0.16, -0.52), (0.46, -0.3)]
        for (offsetX, offsetY) in toes {
            let toe = size * 0.28
            ctx.fillEllipse(in: CGRect(x: center.x + offsetX * size - toe / 2, y: center.y + offsetY * size - toe / 2,
                                       width: toe, height: toe))
        }
        ctx.restoreGState()
    }

    static func drawHeart(at center: CGPoint, size: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setFillColor(Ink.paw.cgColor)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: center.x, y: center.y + size * 0.8))
        path.addCurve(to: CGPoint(x: center.x, y: center.y - size * 0.25),
                      control1: CGPoint(x: center.x - size * 1.3, y: center.y),
                      control2: CGPoint(x: center.x - size * 0.5, y: center.y - size * 1.1))
        path.addCurve(to: CGPoint(x: center.x, y: center.y + size * 0.8),
                      control1: CGPoint(x: center.x + size * 0.5, y: center.y - size * 1.1),
                      control2: CGPoint(x: center.x + size * 1.3, y: center.y))
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// 漫画里的生气青筋「💢」：四段红色弯角
    static func drawAngerMark(at center: CGPoint, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(Ink.red.cgColor)
        ctx.setLineWidth(2.2)
        ctx.setLineCap(.round)
        for quarter in 0..<4 {
            let angle = CGFloat(quarter) * .pi / 2 + .pi / 4
            let corner = CGPoint(x: center.x + cos(angle) * 5.5, y: center.y + sin(angle) * 5.5)
            let armA = CGPoint(x: corner.x + cos(angle + 0.9) * 4.5, y: corner.y + sin(angle + 0.9) * 4.5)
            let armB = CGPoint(x: corner.x + cos(angle - 0.9) * 4.5, y: corner.y + sin(angle - 0.9) * 4.5)
            ctx.move(to: armA)
            ctx.addQuadCurve(to: armB, control: CGPoint(x: corner.x - cos(angle) * 2.5, y: corner.y - sin(angle) * 2.5))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 记仇的导火索：还没烧的一截是麻绳，烧过的是灰，烧到的地方冒火星（满长度 = 一小时）
    static func drawFuse(left fraction: CGFloat, from start: CGPoint, length: CGFloat, in ctx: CGContext) {
        let burnX = start.x + length * min(1, max(0, fraction))
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setStrokeColor(Ink.faint.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(1.4)
        ctx.setLineDash(phase: 0, lengths: [2, 3])
        ctx.move(to: CGPoint(x: burnX, y: start.y))
        ctx.addLine(to: CGPoint(x: start.x + length, y: start.y))
        ctx.strokePath()
        ctx.setLineDash(phase: 0, lengths: [])
        ctx.setStrokeColor(CatRenderer.rgb(0xC8955A).cgColor)
        ctx.setLineWidth(3.4)
        ctx.move(to: start)
        ctx.addLine(to: CGPoint(x: burnX, y: start.y))
        ctx.strokePath()
        ctx.setStrokeColor(CatRenderer.rgb(0x9C6B3A).cgColor)
        ctx.setLineWidth(1)
        var twist = start.x + 3
        while twist < burnX - 2 {
            ctx.move(to: CGPoint(x: twist, y: start.y + 1.6))
            ctx.addLine(to: CGPoint(x: twist + 3, y: start.y - 1.6))
            twist += 5
        }
        ctx.strokePath()
        // 火星：橙色小星 + 黄心
        drawSpark(at: CGPoint(x: burnX, y: start.y), in: ctx)
        ctx.restoreGState()
    }

    private static func drawSpark(at center: CGPoint, in ctx: CGContext) {
        let path = CGMutablePath()
        for point in 0..<16 {
            let angle = CGFloat(point) * .pi / 8 - .pi / 2
            let radius: CGFloat = point % 2 == 0 ? 8 : 3.4
            let spot = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            if point == 0 { path.move(to: spot) } else { path.addLine(to: spot) }
        }
        path.closeSubpath()
        ctx.setFillColor(CatRenderer.rgb(0xFF8A3D).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setFillColor(CatRenderer.rgb(0xFFE066).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - 2.6, y: center.y - 2.6, width: 5.2, height: 5.2))
    }

    /// 写「正」字计数：每 5 次一个整字，剩下的按笔顺写几笔（横、竖、短横、左竖、底横）
    static func drawTally(_ count: Int, at origin: CGPoint, color: NSColor, in ctx: CGContext) {
        let groups = TallyMarks.groups(count)
        let box: CGFloat = 18
        ctx.saveGState()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(2)
        ctx.setLineCap(.round)
        let total = groups.full + (groups.strokes > 0 ? 1 : 0)
        for index in 0..<total {
            let left = origin.x + CGFloat(index) * (box + 8)
            let strokes = index < groups.full ? 5 : groups.strokes
            let segments: [(CGPoint, CGPoint)] = [
                (CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0)), (CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1)),
                (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.88, y: 0.5)),
                (CGPoint(x: 0.14, y: 0.42), CGPoint(x: 0.14, y: 1)),
                (CGPoint(x: -0.05, y: 1), CGPoint(x: 1.05, y: 1))
            ]
            for (start, end) in segments.prefix(strokes) {
                ctx.move(to: CGPoint(x: left + start.x * box, y: origin.y + start.y * box))
                ctx.addLine(to: CGPoint(x: left + end.x * box, y: origin.y + end.y * box))
            }
        }
        ctx.strokePath()
        ctx.restoreGState()
    }
}
