import AppKit
import CoreGraphics

// MARK: - Fight Flourish

/// 打架的加料特效（普通打架和八角笼共用），全部只由时间和种子算出来、不存状态：
/// - 对峙：两只猫中间「VS」牌子砸下来、一圈火星；
/// - 扭打：重击时画面一震、冲击波一圈圈荡开，打出去的东西（鱼骨头、毛线球、拖鞋、袜子）打着转飞出去，连击数一下下跳；
/// - 结果：输的那只头顶「K.O.!」大印章盖下来、小鸟和星星绕着脑袋转，赢的那只撒一把彩纸。
/// 坐标 y 朝下
enum FightFlourish {
    static let ink = NSColor(calibratedWhite: 0.16, alpha: 1)
    private static let gold = NSColor(calibratedRed: 1, green: 0.84, blue: 0.22, alpha: 1)
    private static let flame = NSColor(calibratedRed: 1, green: 0.42, blue: 0.16, alpha: 1)
    private static let crimson = NSColor(calibratedRed: 0.86, green: 0.16, blue: 0.20, alpha: 1)

    // MARK: Brawl

    /// 重击那一下整个画面抖多少（返回位移，调用方整体平移）
    static func shake(_ brawl: BrawlFX, time: CGFloat, radius: CGFloat) -> CGPoint {
        guard let last = brawl.hits.last(where: { $0.heavy && $0.time <= time }) else { return .zero }
        let since = time - last.time
        guard since < 0.22 else { return .zero }
        let strength = radius * 0.09 * (1 - since / 0.22)
        let frame = Int(time * 60)
        return CGPoint(x: (SplitMix.hash(frame, 11) - 0.5) * 2 * strength,
                       y: (SplitMix.hash(frame, 12) - 0.5) * 2 * strength)
    }

    /// 扭打这一帧的加料：冲击波、飞出去的东西、连击数（画在烟尘上面）
    static func drawBrawlExtras(_ brawl: BrawlFX, time: CGFloat, center: CGPoint, radius: CGFloat,
                                in ctx: CGContext) {
        for (index, hit) in brawl.hits.enumerated() where hit.time <= time {
            let age = time - hit.time
            let edge = CGPoint(x: center.x + cos(hit.angle) * radius * 0.85,
                               y: center.y + sin(hit.angle) * radius * 0.7)
            if hit.heavy { drawShockwave(at: edge, age: age, radius: radius, in: ctx) }
            // 每隔两下飞出去一样东西
            if index % 3 == 1 { drawProp(Prop.allCases[index / 3 % Prop.allCases.count], from: edge, angle: hit.angle,
                                         age: age, radius: radius, seed: index, in: ctx) }
        }
        let landed = brawl.hits.filter { $0.time <= time }
        guard landed.count >= 3, let last = landed.last else { return }
        drawCombo(landed.count, age: time - last.time,
                  at: CGPoint(x: center.x + radius * 1.25, y: center.y - radius * 0.95), size: radius * 0.34, in: ctx)
    }

    /// 重击：一圈白里透橙的冲击波从命中点荡开
    static func drawShockwave(at point: CGPoint, age: CGFloat, radius: CGFloat, in ctx: CGContext) {
        let life: CGFloat = 0.45
        guard age < life else { return }
        let progress = age / life
        let ringRadius = radius * (0.15 + 0.75 * easeOut(progress))
        ctx.saveGState()
        for (width, color) in [(radius * 0.09, flame.withAlphaComponent(0.35)),
                               (radius * 0.035, NSColor.white.withAlphaComponent(0.95))] {
            ctx.setStrokeColor(color.withAlphaComponent(color.alphaComponent * (1 - progress)).cgColor)
            ctx.setLineWidth(width * (1 - progress * 0.6))
            ctx.strokeEllipse(in: CGRect(x: point.x - ringRadius, y: point.y - ringRadius * 0.62,
                                         width: ringRadius * 2, height: ringRadius * 1.24))
        }
        ctx.restoreGState()
    }

    /// 打出去的东西
    enum Prop: CaseIterable {
        case fishbone, yarn, slipper, sock
    }

    /// 一样东西从烟尘边上打着转飞出去，带重力落下、淡掉
    static func drawProp(_ prop: Prop, from origin: CGPoint, angle: CGFloat, age: CGFloat, radius: CGFloat, seed: Int,
                         in ctx: CGContext) {
        let life: CGFloat = 0.95
        guard age < life else { return }
        let speed = radius * (2.2 + SplitMix.hash(seed, 31))
        let point = CGPoint(x: origin.x + cos(angle) * speed * age,
                            y: origin.y + sin(angle) * speed * age * 0.6 - radius * 1.6 * age
                                + radius * 3.4 * age * age)
        ctx.saveGState()
        ctx.setAlpha(min(1, (life - age) / 0.25))
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: age * (SplitMix.hash(seed, 32) > 0.5 ? 13 : -13))
        let unit = radius * 0.2
        ctx.scaleBy(x: unit / 10, y: unit / 10)
        switch prop {
        case .fishbone: drawFishbone(in: ctx)
        case .yarn: drawYarn(in: ctx)
        case .slipper: drawSlipper(in: ctx)
        case .sock: drawSock(in: ctx)
        }
        ctx.restoreGState()
    }

    /// 连击数：「4 连击！」每多一下就弹一下
    static func drawCombo(_ count: Int, age: CGFloat, at point: CGPoint, size: CGFloat, in ctx: CGContext) {
        let pop = 1 + 0.45 * exp(-age * 12)
        drawOutlined("\(count) 连击！", at: point, size: size * pop, fill: gold, stroke: crimson, angle: -0.12,
                     in: ctx)
    }

    // MARK: Face-off

    /// 对峙：「VS」从天而降砸在两只猫中间，砸下来那一下迸一圈火星
    static func drawVersus(time: CGFloat, at point: CGPoint, size: CGFloat, in ctx: CGContext) {
        let start: CGFloat = 0.2
        guard time > start else { return }
        let age = time - start
        let drop = max(0, 1 - age / 0.16)
        let scale = 1 + drop * 1.6 + 0.12 * exp(-max(0, age - 0.16) * 10) * sin(max(0, age - 0.16) * 40)
        let center = CGPoint(x: point.x, y: point.y - drop * size * 1.2)
        if age > 0.16 && age < 0.6 {
            let burst = (age - 0.16) / 0.44
            for index in 0..<8 {
                let angle = CGFloat(index) / 8 * 2 * .pi + 0.3
                let reach = size * (0.5 + burst * 0.9)
                FightArt.drawStar(at: CGPoint(x: point.x + cos(angle) * reach, y: point.y + sin(angle) * reach * 0.7),
                                  radius: size * 0.12 * (1 - burst), in: ctx)
            }
        }
        drawOutlined("VS", at: center, size: size * scale, fill: gold, stroke: crimson, angle: -0.08, in: ctx)
    }

    // MARK: Knockout & Celebration

    /// 结果：输的那只头顶「K.O.!」盖章、小鸟星星绕头转；赢的那只撒彩纸。time 从分出胜负开始算
    static func drawKnockout(time: CGFloat, loserHead: CGPoint, winnerHead: CGPoint, size: CGFloat,
                             in ctx: CGContext) {
        drawConfetti(time: time, from: winnerHead, size: size, in: ctx)
        drawDizzy(time: time, around: CGPoint(x: loserHead.x, y: loserHead.y - size * 0.15), size: size, in: ctx)
        drawStamp("K.O.!", time: time, at: CGPoint(x: loserHead.x, y: loserHead.y - size * 0.95), size: size * 0.62,
                  in: ctx)
    }

    /// 大印章：从大到小砸下来、带点歪，砸实了抖一下，最后淡掉
    static func drawStamp(_ text: String, time: CGFloat, at point: CGPoint, size: CGFloat, in ctx: CGContext,
                          life: CGFloat = 2.2) {
        guard time >= 0, time < life else { return }
        let slam = min(1, time / 0.14)
        let wobble = time > 0.14 ? 0.06 * exp(-(time - 0.14) * 9) * sin((time - 0.14) * 45) : 0
        let scale = 2.4 - 1.4 * easeOut(slam) + wobble
        ctx.saveGState()
        ctx.setAlpha(min(1, (life - time) / 0.35) * min(1, slam * 2))
        drawOutlined(text, at: point, size: size * scale, fill: crimson, stroke: .white, angle: -0.14, in: ctx)
        ctx.restoreGState()
    }

    /// 被打晕：三颗星星和两只小黄鸟绕着脑袋转
    static func drawDizzy(time: CGFloat, around head: CGPoint, size: CGFloat, in ctx: CGContext) {
        let fadeIn = min(1, time / 0.3)
        ctx.saveGState()
        ctx.setAlpha(fadeIn)
        for index in 0..<5 {
            let angle = time * 4.2 + CGFloat(index) / 5 * 2 * .pi
            let point = CGPoint(x: head.x + cos(angle) * size * 0.55, y: head.y + sin(angle) * size * 0.16)
            // 转到后面去的小一点、淡一点（有点立体感）
            let depth = 0.75 + 0.25 * sin(angle)
            if index.isMultiple(of: 2) {
                FightArt.drawStar(at: point, radius: size * 0.11 * depth, in: ctx)
            } else {
                drawBird(at: point, size: size * 0.16 * depth, flap: time * 18 + CGFloat(index),
                         facing: cos(angle + .pi / 2),
                         in: ctx)
            }
        }
        ctx.restoreGState()
    }

    /// 撒彩纸：从赢家头顶往上一喷，飘着落下来
    static func drawConfetti(time: CGFloat, from origin: CGPoint, size: CGFloat, in ctx: CGContext) {
        let life: CGFloat = 1.8
        guard time < life else { return }
        let colors = [gold, flame, crimson, NSColor(calibratedRed: 0.30, green: 0.70, blue: 1, alpha: 1),
                      NSColor(calibratedRed: 0.45, green: 0.85, blue: 0.45, alpha: 1)]
        ctx.saveGState()
        ctx.setAlpha(min(1, (life - time) / 0.4))
        for index in 0..<16 {
            let spread = (SplitMix.hash(index, 41) - 0.5) * 1.8
            let lift = size * (1.6 + SplitMix.hash(index, 42) * 1.2)
            let pieceX = origin.x + spread * size * 1.3 * min(1, time * 2.2) + sin(time * 6 + CGFloat(index)) * size * 0.08
            let pieceY = origin.y - lift * min(1, time * 3) + size * 1.1 * max(0, time - 0.33) * max(0, time - 0.33) * 2.2
            ctx.saveGState()
            ctx.translateBy(x: pieceX, y: pieceY)
            ctx.rotate(by: time * (4 + CGFloat(index % 5)) + CGFloat(index))
            ctx.setFillColor(colors[index % colors.count].cgColor)
            let flutter = abs(cos(time * 9 + CGFloat(index)))
            ctx.fill(CGRect(x: -size * 0.05, y: -size * 0.03 * flutter, width: size * 0.1,
                            height: size * 0.06 * flutter))
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    // MARK: Strike

    /// 一记命中（八角笼里一拳一拳打的时候）：漫画爆炸星 + 「啪！」，重击再加冲击波
    static func drawImpact(at point: CGPoint, age: CGFloat, size: CGFloat, heavy: Bool, label: String,
                           in ctx: CGContext) {
        let life: CGFloat = 0.42
        guard age >= 0, age < life else { return }
        if heavy { drawShockwave(at: point, age: age, radius: size * 1.6, in: ctx) }
        let grow = age < 0.08 ? age / 0.08 * 1.25 : 1.25 - 0.25 * min(1, (age - 0.08) / 0.1)
        let radius = size * (heavy ? 0.62 : 0.46) * grow * (1 - max(0, age - 0.28) / 0.14 * 0.8)
        let path = CGMutablePath()
        let spikes = 12
        for index in 0..<(spikes * 2) {
            let angle = CGFloat(index) / CGFloat(spikes * 2) * 2 * .pi
            let jag = SplitMix.hash(index, Int(point.x), 51) * 0.25
            let length = index.isMultiple(of: 2) ? radius * (1 - jag) : radius * 0.55
            let spot = CGPoint(x: point.x + cos(angle) * length, y: point.y + sin(angle) * length)
            if index == 0 { path.move(to: spot) } else { path.addLine(to: spot) }
        }
        path.closeSubpath()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setFillColor((heavy ? flame : gold).cgColor)
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(ink.cgColor)
        ctx.setLineWidth(max(1, size * 0.04))
        ctx.strokePath()
        ctx.restoreGState()
        drawOutlined(label, at: point, size: radius * 0.75, fill: .white, stroke: ink, angle: -0.1, in: ctx)
    }

    // MARK: Helpers

    static func easeOut(_ value: CGFloat) -> CGFloat {
        let clamped = min(1, max(0, value))
        return 1 - (1 - clamped) * (1 - clamped)
    }

    /// 描边粗体字（漫画字）：先粗描边、再填色，绕 point 居中、可以歪一点
    static func drawOutlined(_ text: String, at point: CGPoint, size: CGFloat, fill: NSColor, stroke: NSColor,
                             angle: CGFloat, in ctx: CGContext) {
        guard size > 1 else { return }
        let font = NSFont.systemFont(ofSize: size, weight: .black)
        let outline = NSAttributedString(string: text, attributes: [
            .font: font, .strokeColor: stroke, .strokeWidth: 22, .foregroundColor: stroke
        ])
        let body = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: fill])
        let line = CTLineCreateWithAttributedString(body)
        let bounds = CTLineGetBoundsWithOptions(line, .useOpticalBounds)
        ctx.saveGState()
        ctx.translateBy(x: point.x, y: point.y)
        ctx.rotate(by: angle)
        // 视图是 y 朝下的：CoreText 要翻回来画
        ctx.scaleBy(x: 1, y: -1)
        ctx.textMatrix = .identity
        let origin = CGPoint(x: -bounds.width / 2 - bounds.minX, y: -bounds.height / 2 - bounds.minY)
        for attributed in [outline, body] {
            ctx.textPosition = origin
            CTLineDraw(CTLineCreateWithAttributedString(attributed), ctx)
        }
        ctx.restoreGState()
    }

    /// 小黄鸟（晕头转向那种）：圆身子、小三角嘴、一扇一扇的翅膀
    private static func drawBird(at point: CGPoint, size: CGFloat, flap: CGFloat, facing: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: point.x, y: point.y)
        ctx.scaleBy(x: facing >= 0 ? 1 : -1, y: 1)
        ctx.setFillColor(gold.cgColor)
        ctx.fillEllipse(in: CGRect(x: -size * 0.5, y: -size * 0.4, width: size, height: size * 0.8))
        ctx.setFillColor(flame.cgColor)
        ctx.move(to: CGPoint(x: size * 0.45, y: -size * 0.08))
        ctx.addLine(to: CGPoint(x: size * 0.75, y: 0))
        ctx.addLine(to: CGPoint(x: size * 0.45, y: size * 0.1))
        ctx.fillPath()
        ctx.setFillColor(ink.cgColor)
        ctx.fillEllipse(in: CGRect(x: size * 0.15, y: -size * 0.18, width: size * 0.12, height: size * 0.12))
        let wing = sin(flap) * size * 0.35
        ctx.setFillColor(NSColor(calibratedRed: 0.95, green: 0.72, blue: 0.12, alpha: 1).cgColor)
        ctx.move(to: CGPoint(x: -size * 0.25, y: -size * 0.05))
        ctx.addLine(to: CGPoint(x: -size * 0.05, y: -size * 0.05 - wing))
        ctx.addLine(to: CGPoint(x: size * 0.1, y: -size * 0.02))
        ctx.fillPath()
        ctx.restoreGState()
    }

    /// 以下几样东西都画在 20×20 的格子里（中心是原点）
    private static func drawFishbone(in ctx: CGContext) {
        ctx.setLineCap(.round)
        // 先描一道深色边，浅色桌面上也看得见
        for (width, color) in [(3.8, ink), (2.2, NSColor(calibratedWhite: 0.97, alpha: 1))] as [(CGFloat, NSColor)] {
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(width)
            ctx.move(to: CGPoint(x: -8, y: 0))
            ctx.addLine(to: CGPoint(x: 6, y: 0))
            for rib in 0..<3 {
                let ribX = -4 + CGFloat(rib) * 3.5
                ctx.move(to: CGPoint(x: ribX, y: -4))
                ctx.addLine(to: CGPoint(x: ribX + 1.5, y: 4))
            }
            ctx.strokePath()
        }
        ctx.setFillColor(NSColor(calibratedWhite: 0.97, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: 4, y: -3.5, width: 7, height: 7))
        ctx.move(to: CGPoint(x: -8, y: 0))
        ctx.addLine(to: CGPoint(x: -12, y: -4))
        ctx.addLine(to: CGPoint(x: -12, y: 4))
        ctx.fillPath()
        ctx.setFillColor(ink.cgColor)
        ctx.fillEllipse(in: CGRect(x: 7.5, y: -1.5, width: 1.8, height: 1.8))
    }

    private static func drawYarn(in ctx: CGContext) {
        let pink = NSColor(calibratedRed: 0.95, green: 0.45, blue: 0.62, alpha: 1)
        ctx.setFillColor(pink.cgColor)
        ctx.fillEllipse(in: CGRect(x: -7, y: -7, width: 14, height: 14))
        ctx.setStrokeColor(NSColor(calibratedRed: 0.78, green: 0.28, blue: 0.45, alpha: 1).cgColor)
        ctx.setLineWidth(1.1)
        for offset in [-3, 0, 3] as [CGFloat] {
            ctx.addArc(center: CGPoint(x: offset - 6, y: offset), radius: 9, startAngle: -0.6, endAngle: 0.7,
                       clockwise: false)
            ctx.strokePath()
        }
        ctx.setStrokeColor(pink.cgColor)
        ctx.setLineWidth(1.4)
        ctx.move(to: CGPoint(x: 6, y: 4))
        ctx.addCurve(to: CGPoint(x: 14, y: 8), control1: CGPoint(x: 9, y: 9), control2: CGPoint(x: 11, y: 2))
        ctx.strokePath()
    }

    private static func drawSlipper(in ctx: CGContext) {
        ctx.setFillColor(NSColor(calibratedRed: 0.35, green: 0.62, blue: 0.95, alpha: 1).cgColor)
        ctx.addPath(CGPath(roundedRect: CGRect(x: -10, y: -4.5, width: 20, height: 9), cornerWidth: 4.5,
                           cornerHeight: 4.5, transform: nil))
        ctx.fillPath()
        ctx.setFillColor(NSColor(calibratedRed: 0.95, green: 0.95, blue: 1, alpha: 1).cgColor)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 1, y: -6, width: 8, height: 12), cornerWidth: 3, cornerHeight: 3,
                           transform: nil))
        ctx.fillPath()
    }

    private static func drawSock(in ctx: CGContext) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -4, y: -9))
        path.addLine(to: CGPoint(x: 3, y: -9))
        path.addLine(to: CGPoint(x: 3, y: 2))
        path.addQuadCurve(to: CGPoint(x: -1, y: 9), control: CGPoint(x: 10, y: 9))
        path.addLine(to: CGPoint(x: -7, y: 9))
        path.addQuadCurve(to: CGPoint(x: -4, y: 3), control: CGPoint(x: -9, y: 5))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(NSColor(calibratedRed: 0.98, green: 0.96, blue: 0.90, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.setFillColor(crimson.cgColor)
        ctx.fill(CGRect(x: -4, y: -9, width: 7, height: 3))
        ctx.fill(CGRect(x: -4, y: -4, width: 7, height: 1.6))
    }
}
