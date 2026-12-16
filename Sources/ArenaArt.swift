import AppKit
import CoreGraphics

// MARK: - Arena Art

/// 八角笼的画法（y 朝下）：笼子分前后两层画（猫夹在中间），血条、回合牌、结果牌画在最上面。
/// 尺寸都按 unit（和桌面上的侧身小猫同一个比例）算，整块画布 600×420 个 unit
enum ArenaArt {
    static let canvas = CGSize(width: 600, height: 420)

    /// 笼子摆在哪：地面中心、地面半宽 / 半深、笼壁高
    struct Layout {
        var unit: CGFloat
        var center: CGPoint
        var halfWidth: CGFloat { 250 * unit }
        var halfDepth: CGFloat { 50 * unit }
        var fenceHeight: CGFloat { fenceUnits * unit }
        var fenceUnits: CGFloat = 150

        init(unit: CGFloat, size: CGSize) {
            self.unit = unit
            center = CGPoint(x: size.width / 2, y: size.height - 72 * unit)
        }

        /// 八个角（地面上），从右边开始顺时针
        var corners: [CGPoint] {
            (0..<8).map { index in
                let angle = (CGFloat(index) + 0.5) / 8 * 2 * .pi
                return CGPoint(x: center.x + cos(angle) * halfWidth * 1.04, y: center.y + sin(angle) * halfDepth * 1.04)
            }
        }

        /// 剧本里的 x、lift 换成画布上的脚底位置
        func feet(x: CGFloat, lift: CGFloat) -> CGPoint {
            CGPoint(x: center.x + x * halfWidth, y: center.y - lift * halfWidth)
        }
    }

    /// 血条上显示的一只猫
    struct Plate {
        var name: String
        var power: Int
        var health: Double
        /// 掉血时白色残影拖在后面
        var trailing: Double
        var red: Bool
        var rage: Int? = nil
    }

    private static let mat = NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.24, alpha: 1)
    private static let matRing = NSColor(calibratedRed: 0.27, green: 0.30, blue: 0.37, alpha: 1)
    private static let steel = NSColor(calibratedRed: 0.13, green: 0.14, blue: 0.17, alpha: 1)
    private static let mesh = NSColor(calibratedWhite: 0.85, alpha: 0.28)
    private static let red = NSColor(calibratedRed: 0.86, green: 0.18, blue: 0.22, alpha: 1)
    private static let blue = NSColor(calibratedRed: 0.20, green: 0.45, blue: 0.92, alpha: 1)

    // MARK: Cage

    /// 后半圈：聚光灯、地垫、后面几面笼壁
    static func drawBack(_ layout: Layout, in ctx: CGContext) {
        let corners = layout.corners
        drawSpotlights(layout, in: ctx)
        // 地垫
        let floor = CGMutablePath()
        floor.addLines(between: corners)
        floor.closeSubpath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 6 * layout.unit), blur: 18 * layout.unit,
                      color: NSColor(calibratedWhite: 0, alpha: 0.35).cgColor)
        ctx.addPath(floor)
        ctx.setFillColor(mat.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        let ring = CGRect(x: layout.center.x - layout.halfWidth * 0.45, y: layout.center.y - layout.halfDepth * 0.45,
                          width: layout.halfWidth * 0.9, height: layout.halfDepth * 0.9)
        ctx.setStrokeColor(matRing.cgColor)
        ctx.setLineWidth(3 * layout.unit)
        ctx.strokeEllipse(in: ring)
        FightFlourish.drawOutlined("COOLCAT", at: layout.center, size: 20 * layout.unit, fill: matRing,
                                   stroke: mat, angle: 0, in: ctx)
        // 后面的笼壁（中点在地面中线后面或正好在中线上的那几面，左右两侧也算后面）
        for index in 0..<8 where !isFront(index, corners: corners, layout: layout) {
            drawPanel(from: corners[index], to: corners[(index + 1) % 8], layout: layout, alpha: 0.7, in: ctx)
        }
        for corner in corners where corner.y < layout.center.y {
            drawPost(at: corner, layout: layout, pad: nil, in: ctx)
        }
    }

    /// 前半圈：前面几面笼壁和柱子（挡在猫前面，网眼是半透明的）
    static func drawFront(_ layout: Layout, in ctx: CGContext) {
        let corners = layout.corners
        for index in 0..<8 where isFront(index, corners: corners, layout: layout) {
            drawPanel(from: corners[index], to: corners[(index + 1) % 8], layout: layout, alpha: 1, in: ctx)
        }
        for (index, corner) in corners.enumerated() where corner.y >= layout.center.y {
            // 左右两根角柱包红、蓝护垫（发起方红角，被挑战方蓝角）
            let pad: NSColor? = index == 3 ? red : index == 0 ? blue : nil
            drawPost(at: corner, layout: layout, pad: pad, in: ctx)
        }
        // 笼顶一圈横杆
        let rail = CGMutablePath()
        if layout.fenceUnits == 150 {
            rail.addLines(between: corners.map { CGPoint(x: $0.x, y: $0.y - layout.fenceHeight) })
            rail.closeSubpath()
        } else {
            // Draw only the lowered near rail so the other half does not cross either face.
            for i in corners.indices where isFront(i, corners: corners, layout: layout) {
                let next = corners[(i+1) % corners.count]
                rail.move(to: CGPoint(x: corners[i].x, y: corners[i].y - layout.fenceHeight))
                rail.addLine(to: CGPoint(x: next.x, y: next.y - layout.fenceHeight))
            }
        }
        ctx.addPath(rail)
        ctx.setStrokeColor(steel.cgColor)
        ctx.setLineWidth(4 * layout.unit)
        ctx.strokePath()
    }

    /// 第 index 面笼壁（index 和下一个角之间）在不在前面
    private static func isFront(_ index: Int, corners: [CGPoint], layout: Layout) -> Bool {
        (corners[index].y + corners[(index + 1) % 8].y) / 2 > layout.center.y + 1
    }

    /// 一面笼壁：上下两道横杆，中间斜着交叉的铁丝网
    private static func drawPanel(from start: CGPoint, to end: CGPoint, layout: Layout, alpha: CGFloat,
                                  in ctx: CGContext) {
        let height = layout.fenceHeight
        let quad = CGMutablePath()
        quad.addLines(between: [start, end, CGPoint(x: end.x, y: end.y - height),
                                CGPoint(x: start.x, y: start.y - height)])
        quad.closeSubpath()
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.addPath(quad)
        ctx.clip()
        ctx.setStrokeColor(mesh.cgColor)
        ctx.setLineWidth(1 * layout.unit)
        let span = abs(end.x - start.x) + height
        let step = 11 * layout.unit
        let minX = min(start.x, end.x) - height, top = min(start.y, end.y) - height
        var offset: CGFloat = 0
        while offset < span * 2 {
            ctx.move(to: CGPoint(x: minX + offset, y: top))
            ctx.addLine(to: CGPoint(x: minX + offset + height * 1.4, y: top + height * 1.4))
            ctx.move(to: CGPoint(x: minX + offset + height * 1.4, y: top))
            ctx.addLine(to: CGPoint(x: minX + offset, y: top + height * 1.4))
            offset += step
        }
        ctx.strokePath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setAlpha(alpha)
        ctx.setStrokeColor(steel.cgColor)
        ctx.setLineWidth(2.5 * layout.unit)
        ctx.move(to: CGPoint(x: start.x, y: start.y - height * 0.04))
        ctx.addLine(to: CGPoint(x: end.x, y: end.y - height * 0.04))
        ctx.move(to: CGPoint(x: start.x, y: start.y - height * 0.55))
        ctx.addLine(to: CGPoint(x: end.x, y: end.y - height * 0.55))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 一根柱子（顶上一个圆头，护垫包一段）
    private static func drawPost(at base: CGPoint, layout: Layout, pad: NSColor?, in ctx: CGContext) {
        let unit = layout.unit
        ctx.setFillColor(steel.cgColor)
        ctx.fill(CGRect(x: base.x - 3.5 * unit, y: base.y - layout.fenceHeight, width: 7 * unit,
                        height: layout.fenceHeight))
        ctx.fillEllipse(in: CGRect(x: base.x - 6 * unit, y: base.y - layout.fenceHeight - 6 * unit, width: 12 * unit,
                                   height: 12 * unit))
        guard let pad else { return }
        let rect = CGRect(x: base.x - 8 * unit, y: base.y - layout.fenceHeight * 0.8, width: 16 * unit,
                          height: layout.fenceHeight * 0.55)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 5 * unit, cornerHeight: 5 * unit, transform: nil))
        ctx.setFillColor(pad.cgColor)
        ctx.fillPath()
    }

    /// 两束从顶上斜打下来的聚光灯
    private static func drawSpotlights(_ layout: Layout, in ctx: CGContext) {
        for side in [-1, 1] as [CGFloat] {
            let top = CGPoint(x: layout.center.x + side * layout.halfWidth * 1.1,
                              y: layout.center.y - 330 * layout.unit)
            let beam = CGMutablePath()
            beam.move(to: CGPoint(x: top.x - 10 * layout.unit, y: top.y))
            beam.addLine(to: CGPoint(x: top.x + 10 * layout.unit, y: top.y))
            beam.addLine(to: CGPoint(x: layout.center.x - side * layout.halfWidth * 0.1, y: layout.center.y))
            beam.addLine(to: CGPoint(x: layout.center.x + side * layout.halfWidth * 0.5, y: layout.center.y))
            beam.closeSubpath()
            ctx.addPath(beam)
            ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.95, blue: 0.75, alpha: 0.14).cgColor)
            ctx.fillPath()
        }
    }

    // MARK: HUD

    /// 顶上两块血条：左边是你家猫，右边是对手
    static func drawPlates(_ plates: (Plate, Plate), layout: Layout, alpha: CGFloat, in ctx: CGContext) {
        guard alpha > 0 else { return }
        ctx.saveGState()
        ctx.setAlpha(alpha)
        let unit = layout.unit
        let width = 230 * unit, top = 14 * unit
        for (index, plate) in [plates.0, plates.1].enumerated() {
            let left = index == 0 ? 18 * unit : layout.center.x * 2 - 18 * unit - width
            let card = CGRect(x: left, y: top, width: width, height: 46 * unit)
            ctx.addPath(CGPath(roundedRect: card, cornerWidth: 10 * unit, cornerHeight: 10 * unit, transform: nil))
            ctx.setFillColor(NSColor(calibratedWhite: 0.08, alpha: 0.82).cgColor)
            ctx.fillPath()
            ctx.setFillColor((plate.red ? red : blue).cgColor)
            ctx.fill(CGRect(x: index == 0 ? card.minX : card.maxX - 5 * unit, y: card.minY + 8 * unit, width: 5 * unit,
                            height: card.height - 16 * unit))
            let title = "\(plate.name)  ⚔️ \(plate.power)"
            let font = NSFont.systemFont(ofSize: 13 * unit, weight: .heavy)
            let text = PaperArt.attributed(string: title, attributes: [.font: font, .foregroundColor: NSColor.white])
            let textX = index == 0 ? card.minX + 14 * unit : card.maxX - 14 * unit - text.size().width
            text.draw(at: CGPoint(x: textX, y: card.minY + 5 * unit))
            let bar = CGRect(x: card.minX + 12 * unit, y: card.minY + 28 * unit, width: width - 24 * unit,
                             height: 10 * unit)
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.15).cgColor)
            ctx.fill(bar)
            // 掉血从靠中间那头往外掉（左边条从右往左缩，右边条从左往右缩）
            func segment(_ fraction: Double) -> CGRect {
                let length = bar.width * CGFloat(max(0, min(1, fraction / 100)))
                return CGRect(x: index == 0 ? bar.minX : bar.maxX - length, y: bar.minY, width: length,
                              height: bar.height)
            }
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.85).cgColor)
            ctx.fill(segment(plate.trailing))
            ctx.setFillColor(healthColor(plate.health).cgColor)
            ctx.fill(segment(plate.health))
            if let rage = plate.rage {
                let rect = segment(Double(rage))
                ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.77, blue: 0.25, alpha: 1).cgColor)
                ctx.fill(CGRect(x: rect.minX, y: bar.maxY + unit*2, width: rect.width, height: unit*3))
            }
        }
        ctx.restoreGState()
    }

    /// 血多绿、过半黄、见底红
    private static func healthColor(_ health: Double) -> NSColor {
        if health > 55 { return NSColor(calibratedRed: 0.35, green: 0.85, blue: 0.40, alpha: 1) }
        if health > 25 { return NSColor(calibratedRed: 1, green: 0.80, blue: 0.20, alpha: 1) }
        return red
    }

    /// 「第 1 回合」：从左边飞进来，停一下，往右飞走
    static func drawRoundBanner(_ text: String, age: Double, layout: Layout, in ctx: CGContext) {
        let life = 0.9
        guard age >= 0, age < life else { return }
        let slideIn = min(1, age / 0.15), slideOut = max(0, (age - 0.65) / 0.25)
        let bannerX = layout.center.x - (1 - CGFloat(slideIn)) * 260 * layout.unit
            + CGFloat(slideOut) * 260 * layout.unit
        let point = CGPoint(x: bannerX, y: layout.center.y - 205 * layout.unit)
        ctx.saveGState()
        ctx.setAlpha(1 - CGFloat(slideOut))
        let band = CGRect(x: layout.center.x - 300 * layout.unit, y: point.y - 22 * layout.unit,
                          width: 600 * layout.unit, height: 44 * layout.unit)
        ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: 0.45).cgColor)
        ctx.fill(band)
        FightFlourish.drawOutlined(text, at: point, size: 30 * layout.unit, fill: .white, stroke: red, angle: 0,
                                   in: ctx)
        ctx.restoreGState()
    }

    /// 准备时间：血条下面一块倒数牌（大数字 + 一行说明），最后 3 秒数字变红
    static func drawPrep(seconds: Double, caption: String, layout: Layout, in ctx: CGContext) {
        let unit = layout.unit
        let count = max(1, Int(seconds.rounded(.up)))
        // 每跳一个数字放大一下再缩回去
        let beat = CGFloat(seconds - seconds.rounded(.down))
        let pop = 1 + 0.25 * max(0, beat - 0.75) / 0.25
        let card = CGRect(x: layout.center.x - 110 * unit, y: 70 * unit, width: 220 * unit, height: 64 * unit)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 12 * unit, cornerHeight: 12 * unit, transform: nil))
        ctx.setFillColor(NSColor(calibratedWhite: 0.06, alpha: 0.78).cgColor)
        ctx.fillPath()
        let fill = count <= 3 ? red : NSColor(calibratedRed: 1, green: 0.84, blue: 0.22, alpha: 1)
        FightFlourish.drawOutlined("\(count)", at: CGPoint(x: card.midX, y: card.minY + 24 * unit),
                                   size: 30 * unit * pop, fill: fill, stroke: .black, angle: 0, in: ctx)
        let font = NSFont.systemFont(ofSize: 12 * unit, weight: .semibold)
        let text = PaperArt.attributed(string: "⏱ " + caption,
                                      attributes: [.font: font, .foregroundColor: NSColor(calibratedWhite: 0.92,
                                                                                          alpha: 1)])
        text.draw(at: CGPoint(x: card.midX - text.size().width / 2, y: card.minY + 43 * unit))
        ctx.restoreGState()
    }

    /// 结果牌：标题（「你赢了！」「「阿橘」赢了！」）和两边战斗力的涨跌（围观时多一行押注输赢）
    static func drawResult(title: String, good: Bool, lines: [String], age: Double, layout: Layout,
                           in ctx: CGContext) {
        let won = good
        guard age >= 0 else { return }
        let unit = layout.unit
        let drop = FightFlourish.easeOut(CGFloat(age / 0.35))
        let card = CGRect(x: layout.center.x - 160 * unit, y: 70 * unit - (1 - drop) * 90 * unit, width: 320 * unit,
                          height: (62 + CGFloat(lines.count) * 20) * unit)
        ctx.saveGState()
        ctx.setAlpha(drop)
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 14 * unit, cornerHeight: 14 * unit, transform: nil))
        ctx.setFillColor(NSColor(calibratedWhite: 0.06, alpha: 0.88).cgColor)
        ctx.fillPath()
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 14 * unit, cornerHeight: 14 * unit, transform: nil))
        ctx.setStrokeColor((won ? NSColor(calibratedRed: 1, green: 0.8, blue: 0.2, alpha: 1) : red).cgColor)
        ctx.setLineWidth(2.5 * unit)
        ctx.strokePath()
        let titleFill = won ? NSColor(calibratedRed: 1, green: 0.84, blue: 0.22, alpha: 1)
            : NSColor(calibratedWhite: 0.9, alpha: 1)
        FightFlourish.drawOutlined(title, at: CGPoint(x: card.midX, y: card.minY + 28 * unit),
                                   size: 26 * unit, fill: titleFill, stroke: .black, angle: 0, in: ctx)
        let font = NSFont.systemFont(ofSize: 13 * unit, weight: .semibold)
        for (index, line) in lines.enumerated() {
            let text = PaperArt.attributed(string: line, attributes: [.font: font, .foregroundColor: NSColor.white])
            let lineY = card.minY + (52 + CGFloat(index) * 20) * unit
            text.draw(at: CGPoint(x: card.midX - text.size().width / 2, y: lineY))
        }
        ctx.restoreGState()
    }
}
