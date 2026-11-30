import AppKit
import CoreGraphics

// MARK: - Brawl Parts

/// 打架动画的零件：伸出烟尘的爪子和尾巴、烟里的眼睛、飞出去的毛、对峙的闪电、散场的尘团、小星星
extension FightArt {
    static func drawLimb(from base: CGPoint, to tip: CGPoint, fighter: Fighter, scale: CGFloat,
                         in ctx: CGContext) {
        ctx.setLineCap(.round)
        for (width, color) in [(14 * scale, ink.withAlphaComponent(0.75)), (11 * scale, fighter.fur)] {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.move(to: base)
            ctx.addLine(to: tip)
            ctx.strokePath()
        }
        let paw = CGRect(x: tip.x - 9 * scale, y: tip.y - 8 * scale, width: 18 * scale, height: 16 * scale)
        ctx.setFillColor(fighter.dark.cgColor)
        ctx.fillEllipse(in: paw)
        ctx.setStrokeColor(ink.withAlphaComponent(0.75).cgColor)
        ctx.setLineWidth(1.5 * scale)
        ctx.strokeEllipse(in: paw)
        // 粉色肉垫
        ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.72, blue: 0.76, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: tip.x - 3.5 * scale, y: tip.y - 1 * scale, width: 7 * scale, height: 6 * scale))
        for toe in [-5, 0, 5] as [CGFloat] {
            ctx.fillEllipse(in: CGRect(x: tip.x + (toe - 1.8) * scale, y: tip.y - 6 * scale, width: 3.6 * scale,
                                       height: 3.6 * scale))
        }
    }

    /// 一条尾巴：从哪儿甩到哪儿（二次曲线）
    struct TailCurve {
        let start: CGPoint
        let control: CGPoint
        let end: CGPoint
    }

    static func drawTail(_ curve: TailCurve, fighter: Fighter, scale: CGFloat, in ctx: CGContext) {
        let (start, control, end) = (curve.start, curve.control, curve.end)
        ctx.setLineCap(.round)
        for (width, color) in [(13 * scale, ink.withAlphaComponent(0.75)), (10 * scale, fighter.fur)] {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.move(to: start)
            ctx.addQuadCurve(to: end, control: control)
            ctx.strokePath()
        }
        // 炸毛的尾巴尖
        ctx.setFillColor(fighter.dark.cgColor)
        ctx.fillEllipse(in: CGRect(x: end.x - 7 * scale, y: end.y - 7 * scale, width: 14 * scale, height: 14 * scale))
    }

    static func drawAngryEyes(at center: CGPoint, color: NSColor, squeezed: Bool, scale: CGFloat,
                              in ctx: CGContext) {
        ctx.setLineCap(.round)
        for side in [-1, 1] as [CGFloat] {
            let eyeCenter = CGPoint(x: center.x + side * 11 * scale, y: center.y)
            if squeezed {
                // 「> <」
                ctx.setStrokeColor(ink.cgColor)
                ctx.setLineWidth(2.6 * scale)
                ctx.move(to: CGPoint(x: eyeCenter.x - side * 6 * scale, y: eyeCenter.y - 5 * scale))
                ctx.addLine(to: CGPoint(x: eyeCenter.x + side * 4 * scale, y: eyeCenter.y))
                ctx.addLine(to: CGPoint(x: eyeCenter.x - side * 6 * scale, y: eyeCenter.y + 5 * scale))
                ctx.strokePath()
                continue
            }
            let eye = CGRect(x: eyeCenter.x - 7 * scale, y: eyeCenter.y - 7 * scale, width: 14 * scale,
                             height: 15 * scale)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: eye)
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(1.5 * scale)
            ctx.strokeEllipse(in: eye)
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(x: eye.midX - 4 * scale, y: eye.midY - 3 * scale, width: 8 * scale,
                                       height: 9 * scale))
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillEllipse(in: CGRect(x: eye.midX - 1.5 * scale, y: eye.midY - 1 * scale, width: 3 * scale,
                                       height: 6 * scale))
            // 眉毛往中间压
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(3 * scale)
            ctx.move(to: CGPoint(x: center.x + side * 20 * scale, y: center.y - 12 * scale))
            ctx.addLine(to: CGPoint(x: center.x + side * 5 * scale, y: center.y - 7 * scale))
            ctx.strokePath()
        }
    }

    /// 一撮毛：三根往外撇的小弧线
    static func drawTuft(at point: CGPoint, angle: CGFloat, color: NSColor, scale: CGFloat,
                         in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: angle)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(3.2 * scale)
        ctx.setLineCap(.round)
        for spread in [-0.45, 0, 0.45] as [CGFloat] {
            ctx.move(to: .zero)
            ctx.addQuadCurve(to: CGPoint(x: cos(spread) * 15 * scale, y: sin(spread) * 15 * scale),
                             control: CGPoint(x: cos(spread) * 7 * scale, y: sin(spread) * 7 * scale - 4 * scale))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: Face-off & Aftermath

    /// 对峙：两只猫脑袋之间一道噼啪乱跳的闪电（每秒换 12 次形状、偶尔闪一下灭掉），中间迸几颗火星
    static func drawTension(time: CGFloat, from start: CGPoint, to end: CGPoint, in ctx: CGContext) {
        let frame = Int(time * 12)
        guard SplitMix.hash(frame, 5) > 0.18 else { return }
        var points = [start]
        let segments = 6
        for index in 1..<segments {
            let along = CGFloat(index) / CGFloat(segments)
            let jitter = (SplitMix.hash(frame, index, 2) - 0.5) * 22
            points.append(CGPoint(x: start.x + (end.x - start.x) * along,
                                  y: start.y + (end.y - start.y) * along + jitter))
        }
        points.append(end)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let strokes: [(CGFloat, NSColor)] = [(8, NSColor(calibratedRed: 1, green: 0.6, blue: 0.05, alpha: 0.5)),
                                             (4.5, NSColor(calibratedRed: 1, green: 0.88, blue: 0.3, alpha: 1)),
                                             (1.6, NSColor.white)]
        for (width, color) in strokes {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.addLines(between: points)
            ctx.strokePath()
        }
        let mid = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
        for spark in 0..<3 {
            let angle = SplitMix.hash(frame, spark, 7) * 2 * .pi
            let reach = 8 + 10 * SplitMix.hash(frame, spark, 8)
            drawStar(at: CGPoint(x: mid.x + cos(angle) * reach, y: mid.y + sin(angle) * reach), radius: 3.5, in: ctx)
        }
    }

    /// 打完：烟尘散成几小团往外飘、淡掉
    static func drawSettling(progress: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        guard progress < 1 else { return }
        for index in 0..<7 {
            let angle = CGFloat(index) / 7 * 2 * .pi + 0.4
            let reach = stage.radius * (0.4 + progress * 0.9)
            let size = stage.radius * (0.22 + 0.1 * SplitMix.hash(index, 6)) * (1 - progress * 0.4)
            let spot = CGPoint(x: stage.center.x + cos(angle) * reach,
                               y: stage.center.y + sin(angle) * reach * 0.5 + stage.radius * 0.3)
            ctx.setFillColor(cloudShade.withAlphaComponent(0.8 * (1 - progress)).cgColor)
            ctx.fillEllipse(in: CGRect(x: spot.x - size, y: spot.y - size, width: size * 2, height: size * 2))
        }
    }

    /// 一颗五角小黄星
    static func drawStar(at center: CGPoint, radius: CGFloat, in ctx: CGContext) {
        let path = CGMutablePath()
        for index in 0..<10 {
            let angle = CGFloat(index) / 10 * 2 * .pi - .pi / 2
            let length = index.isMultiple(of: 2) ? radius : radius * 0.45
            let point = CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.86, blue: 0.25, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.85, green: 0.55, blue: 0.1, alpha: 1).cgColor)
        ctx.setLineWidth(max(0.8, radius * 0.15))
        ctx.strokePath()
    }
}
