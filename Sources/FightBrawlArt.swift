import AppKit
import CoreGraphics

// MARK: - Brawl Drawing

/// 打架的动画画法：对峙时两猫之间噼啪的闪电、扭打那团会动的烟尘（BrawlFX 排的节奏）、打完尘埃落定。
/// 配图坐标 y 朝下
extension FightArt {
    /// 两只猫的颜色（毛、爪子、眼睛）：伸出烟尘的爪子和尾巴、烟里的眼睛用
    struct Fighter {
        var fur: NSColor
        var dark: NSColor
        var eye: NSColor
    }

    /// 烟尘摆在哪、多大、谁和谁
    struct BrawlStage {
        var center: CGPoint
        var radius: CGFloat
        var fighters: (Fighter, Fighter)
    }

    static let cloudFill = NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.91, alpha: 1)
    static let cloudShade = NSColor(calibratedRed: 0.89, green: 0.85, blue: 0.79, alpha: 1)
    static let cloudInk = NSColor(calibratedRed: 0.50, green: 0.44, blue: 0.38, alpha: 1)
    static let ink = NSColor(calibratedWhite: 0.18, alpha: 1)

    // MARK: Brawl

    /// 扭打这一帧
    static func drawBrawl(_ brawl: BrawlFX, time: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        let motion = brawl.motionTime(time)
        let poof = max(0, (time - (brawl.duration - BrawlFX.poofTime)) / BrawlFX.poofTime)
        // 被打的那一下：烟尘往挨打的反方向一滚、一扁一鼓
        var center = stage.center
        var squash: CGFloat = 0
        if let last = brawl.sinceLastHit(time) {
            let decay = exp(-last.since * 9)
            squash = decay * cos(last.since * 30)
            center.x -= cos(last.hit.angle) * stage.radius * 0.12 * decay
            center.y -= sin(last.hit.angle) * stage.radius * 0.08 * decay
        }
        center.x += sin(motion * 4.2) * stage.radius * 0.07
        center.y -= abs(sin(motion * 6.5)) * stage.radius * 0.06
        var rolled = stage
        rolled.center = center
        drawDust(brawl, time: time, stage: stage, in: ctx)
        if poof < 1 { drawSpinLines(motion: motion, stage: rolled, alpha: 1 - poof, in: ctx) }
        if poof < 1 {
            ctx.saveGState()
            ctx.setAlpha(1 - poof)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            drawPokes(brawl, motion: motion, stage: rolled, in: ctx)
            drawCloud(motion: motion, squash: squash, swell: poof, stage: rolled, in: ctx)
            drawEyes(brawl, time: time, motion: motion, stage: rolled, in: ctx)
            drawClaws(brawl, time: time, stage: rolled, in: ctx)
            ctx.endTransparencyLayer()
            ctx.restoreGState()
        }
        drawBursts(brawl, time: time, stage: rolled, in: ctx)
        drawDebris(brawl, time: time, stage: rolled, in: ctx)
        if poof > 0 { drawPoofStars(progress: poof, stage: rolled, in: ctx) }
    }

    /// 烟尘外面几道打转的动作线：一团东西在翻滚
    private static func drawSpinLines(motion: CGFloat, stage: BrawlStage, alpha: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.setStrokeColor(cloudInk.withAlphaComponent(0.55 * alpha).cgColor)
        ctx.setLineWidth(stage.radius * 0.035)
        ctx.setLineCap(.round)
        for index in 0..<4 {
            let start = motion * 7 + CGFloat(index) * .pi / 2
            ctx.saveGState()
            ctx.translateBy(x: stage.center.x, y: stage.center.y)
            ctx.scaleBy(x: 1, y: 0.72)
            ctx.addArc(center: .zero, radius: stage.radius * 1.32, startAngle: start, endAngle: start + 0.55,
                       clockwise: false)
            ctx.strokePath()
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    /// 一团鼓鼓的烟：一圈圆疙瘩，边缘每秒「沸腾」12 次（像一张张手绘的），描深色边，里面几道打转的线
    private static func drawCloud(motion: CGFloat, squash: CGFloat, swell: CGFloat, stage: BrawlStage,
                                  in ctx: CGContext) {
        let radius = stage.radius * (1 + swell * 0.3)
        let boil = Int(motion * 12)
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(x: -radius * 0.82, y: -radius * 0.6, width: radius * 1.64, height: radius * 1.2))
        let puffs = 12
        for index in 0..<puffs {
            let angle = CGFloat(index) / CGFloat(puffs) * 2 * .pi + motion * 0.9
            let size = radius * (0.30 + 0.09 * SplitMix.hash(index, boil, 3))
            let spot = CGPoint(x: cos(angle) * radius * 0.8, y: sin(angle) * radius * 0.58)
            path.addEllipse(in: CGRect(x: spot.x - size, y: spot.y - size, width: size * 2, height: size * 2))
        }
        ctx.saveGState()
        ctx.translateBy(x: stage.center.x, y: stage.center.y)
        ctx.scaleBy(x: 1 + 0.16 * squash, y: 1 - 0.13 * squash)
        ctx.addPath(path)
        ctx.setLineWidth(radius * 0.075)
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(cloudInk.cgColor)
        ctx.strokePath()
        ctx.addPath(path)
        ctx.setFillColor(cloudFill.cgColor)
        ctx.fillPath()
        // 下半边一层阴影，烟尘看着有体积
        ctx.addPath(path)
        ctx.clip()
        ctx.setFillColor(cloudShade.cgColor)
        ctx.fillEllipse(in: CGRect(x: -radius * 1.1, y: radius * 0.18, width: radius * 2.2, height: radius * 1.1))
        ctx.setStrokeColor(cloudShade.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(radius * 0.035)
        ctx.setLineCap(.round)
        for index in 0..<3 {
            let swirl = radius * (0.22 + CGFloat(index) * 0.12)
            let start = motion * 5 + CGFloat(index) * 2.1
            ctx.addArc(center: CGPoint(x: CGFloat(index - 1) * radius * 0.28, y: radius * 0.05), radius: swirl,
                       startAngle: start, endAngle: start + 1.6, clockwise: false)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// 爪子、尾巴从烟里一伸一缩（先画，烟尘盖住根部）
    private static func drawPokes(_ brawl: BrawlFX, motion: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        let radius = stage.radius
        for poke in brawl.pokes {
            let age = motion - poke.start
            guard age >= 0, age < 0.26 else { continue }
            // 0.06 秒猛地伸出去，停一下，再缩回去
            let reach = age < 0.06 ? age / 0.06 : (age < 0.16 ? 1 : max(0, 1 - (age - 0.16) / 0.1))
            let fighter = poke.fighter == 0 ? stage.fighters.0 : stage.fighters.1
            let base = CGPoint(x: stage.center.x + cos(poke.angle) * radius * 0.55,
                               y: stage.center.y + sin(poke.angle) * radius * 0.4)
            let length = radius * (0.25 + 0.85 * reach)
            let tip = CGPoint(x: base.x + cos(poke.angle) * length, y: base.y + sin(poke.angle) * length * 0.85)
            drawLimb(from: base, to: tip, fighter: fighter, scale: radius / 92, in: ctx)
        }
        // 两条尾巴在烟上甩来甩去
        for (index, fighter) in [stage.fighters.0, stage.fighters.1].enumerated() {
            let side: CGFloat = index == 0 ? -1 : 1
            let whip = sin(motion * 9 + CGFloat(index) * 2) * 0.5
            let start = CGPoint(x: stage.center.x + side * radius * 0.45, y: stage.center.y - radius * 0.35)
            let end = CGPoint(x: stage.center.x + side * radius * (0.75 + whip * 0.3), y: stage.center.y - radius * 1.2)
            let control = CGPoint(x: stage.center.x + side * radius * (1.1 - whip * 0.4),
                                  y: stage.center.y - radius * 0.7)
            drawTail(TailCurve(start: start, control: control, end: end), fighter: fighter, scale: radius / 92,
                     in: ctx)
        }
    }

    /// 烟里两双生气的眼睛，跟着烟打转；挨打那一下挤成「> <」
    private static func drawEyes(_ brawl: BrawlFX, time: CGFloat, motion: CGFloat, stage: BrawlStage,
                                 in ctx: CGContext) {
        let squeezed = brawl.isFrozen(time)
        for (index, fighter) in [stage.fighters.0, stage.fighters.1].enumerated() {
            let angle = motion * 2.6 + CGFloat(index) * .pi
            let center = CGPoint(x: stage.center.x + cos(angle) * stage.radius * 0.3,
                                 y: stage.center.y + sin(angle) * stage.radius * 0.18 - stage.radius * 0.05)
            drawAngryEyes(at: center, color: fighter.eye, squeezed: squeezed, scale: stage.radius / 92, in: ctx)
        }
    }

    /// 重击：三道爪痕一道接一道划过烟尘，白热，慢慢冷却成橙红再淡掉
    private static func drawClaws(_ brawl: BrawlFX, time: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        let radius = stage.radius
        for hit in brawl.hits where hit.heavy {
            let age = time - hit.time
            guard age >= 0, age < 0.4 else { continue }
            let tilt = hit.angle.truncatingRemainder(dividingBy: 0.8) - 0.4
            for mark in 0..<3 {
                let markAge = age - CGFloat(mark) * 0.04
                guard markAge > 0 else { continue }
                let draw = min(1, markAge / 0.06)
                let heat = max(0, 1 - markAge / 0.36)
                let color = heat > 0.6 ? NSColor(calibratedRed: 1, green: 0.98, blue: 0.85, alpha: 1)
                    : (heat > 0.3 ? NSColor(calibratedRed: 1, green: 0.62, blue: 0.22, alpha: 1)
                        : NSColor(calibratedRed: 0.85, green: 0.25, blue: 0.2, alpha: 1))
                let offset = CGFloat(mark - 1) * radius * 0.22
                let start = CGPoint(x: stage.center.x - radius * 0.55 + offset, y: stage.center.y - radius * 0.5)
                let end = CGPoint(x: stage.center.x + radius * 0.35 + offset, y: stage.center.y + radius * 0.45)
                let along = CGPoint(x: start.x + (end.x - start.x) * draw, y: start.y + (end.y - start.y) * draw)
                ctx.saveGState()
                ctx.translateBy(x: stage.center.x, y: stage.center.y)
                ctx.rotate(by: tilt)
                ctx.translateBy(x: -stage.center.x, y: -stage.center.y)
                ctx.setStrokeColor(color.withAlphaComponent(min(1, heat * 2)).cgColor)
                ctx.setLineWidth(radius * 0.06 * (0.4 + heat * 0.6))
                ctx.setLineCap(.round)
                ctx.move(to: start)
                ctx.addQuadCurve(to: along, control: CGPoint(x: (start.x + along.x) / 2 + radius * 0.12,
                                                              y: (start.y + along.y) / 2 - radius * 0.08))
                ctx.strokePath()
                ctx.restoreGState()
            }
        }
    }

    /// 「啪！」：爆炸星冲过头再抖两下，边缘一跳一跳，往外甩动作线，最后猛地缩没
    private static func drawBursts(_ brawl: BrawlFX, time: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        for (index, hit) in brawl.hits.enumerated() {
            let age = time - hit.time
            guard age >= 0, age < BrawlFX.burstLife else { continue }
            let size: CGFloat
            if age < 0.05 {
                size = 0.25 + 0.95 * (1 - pow(1 - age / 0.05, 3))
            } else if age < 0.3 {
                size = 1 + 0.18 * exp(-(age - 0.05) * 18) * cos((age - 0.05) * 40)
            } else {
                let shrink = (age - 0.3) / (BrawlFX.burstLife - 0.3)
                size = max(0, 1 - shrink * shrink * (2.7 * shrink - 1.7))
            }
            let radius = stage.radius * (hit.heavy ? 0.56 : 0.4) * size
            let center = CGPoint(x: stage.center.x + cos(hit.angle) * stage.radius * 0.95,
                                 y: stage.center.y + sin(hit.angle) * stage.radius * 0.72)
            drawActionLines(around: center, age: age, radius: stage.radius * 0.34, seed: index, in: ctx)
            guard radius > 1 else { continue }
            drawBurstStar(center: center, radius: radius, boil: Int(time * 12) + index * 7, seed: index, in: ctx)
            let font = NSFont.systemFont(ofSize: radius * 0.6, weight: .black)
            let box = NSAttributedString(string: hit.label, attributes: [.font: font]).size()
            ShowcaseArt.text(hit.label, at: CGPoint(x: center.x - box.width / 2, y: center.y - box.height / 2),
                             size: radius * 0.6, weight: .black,
                             color: NSColor(calibratedRed: 0.55, green: 0.12, blue: 0.05, alpha: 1), in: ctx)
        }
    }

    /// 锯齿爆炸星：描黑边、黄身子、橙色芯，刺的长短每秒变 12 次
    private static func drawBurstStar(center: CGPoint, radius: CGFloat, boil: Int, seed: Int, in ctx: CGContext) {
        let spikes = 11
        let path = CGMutablePath()
        for index in 0..<(spikes * 2) {
            let angle = CGFloat(index) / CGFloat(spikes * 2) * 2 * .pi - .pi / 2
            let jitter = 1 + (SplitMix.hash(seed, index, boil) - 0.5) * 0.16
            let length = (index.isMultiple(of: 2) ? radius : radius * 0.58) * jitter
            let point = CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length * 0.85)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setLineWidth(max(1.5, radius * 0.09))
        ctx.setLineJoin(.round)
        ctx.setStrokeColor(ink.cgColor)
        ctx.strokePath()
        ctx.addPath(path)
        ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.85, blue: 0.28, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.setFillColor(NSColor(calibratedRed: 1, green: 0.55, blue: 0.18, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - radius * 0.42, y: center.y - radius * 0.36, width: radius * 0.84,
                                   height: radius * 0.72))
        ctx.restoreGState()
    }

    /// 命中处往外甩的动作线：从中心飞出去、越飞越细
    private static func drawActionLines(around center: CGPoint, age: CGFloat, radius: CGFloat, seed: Int,
                                        in ctx: CGContext) {
        guard age < 0.28 else { return }
        let travel = age / 0.28
        ctx.setLineCap(.round)
        ctx.setStrokeColor(ink.withAlphaComponent(0.8 * (1 - travel)).cgColor)
        ctx.setLineWidth(max(1, radius * 0.06 * (1 - travel)))
        for index in 0..<8 {
            let angle = (CGFloat(index) + SplitMix.hash(seed, index, 9)) / 8 * 2 * .pi
            let inner = radius * (0.9 + travel * 1.2)
            let outer = inner + radius * 0.5 * (1 - travel * 0.5)
            ctx.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
            ctx.addLine(to: CGPoint(x: center.x + cos(angle) * outer, y: center.y + sin(angle) * outer))
        }
        ctx.strokePath()
    }

    /// 火星和毛：每下命中往外喷，带重力落下、转着圈、慢慢淡掉
    private static func drawDebris(_ brawl: BrawlFX, time: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        let scale = stage.radius / 92
        let gravity = 900 * scale
        for (index, hit) in brawl.hits.enumerated() {
            let age = time - hit.time
            guard age >= 0, age < 0.9 else { continue }
            let origin = CGPoint(x: stage.center.x + cos(hit.angle) * stage.radius * 0.9,
                                 y: stage.center.y + sin(hit.angle) * stage.radius * 0.7)
            for piece in 0..<12 {
                let spread = hit.angle + (SplitMix.hash(index, piece, 1) - 0.5) * 2.2
                let speed = (220 + 260 * SplitMix.hash(index, piece, 2)) * scale
                let life: CGFloat = piece < 6 ? 0.4 : 0.85
                guard age < life else { continue }
                let point = CGPoint(x: origin.x + cos(spread) * speed * age,
                                    y: origin.y + sin(spread) * speed * age * 0.8 - 120 * scale * age
                                        + 0.5 * gravity * age * age)
                let fade = 1 - age / life
                if piece < 6 {
                    // 火星：拖一小截尾巴的亮点
                    ctx.setStrokeColor(NSColor(calibratedRed: 1, green: 0.8, blue: 0.3, alpha: fade).cgColor)
                    ctx.setLineWidth(4.5 * scale)
                    ctx.setLineCap(.round)
                    ctx.move(to: point)
                    ctx.addLine(to: CGPoint(x: point.x - cos(spread) * 16 * scale,
                                            y: point.y - sin(spread) * 13 * scale))
                    ctx.strokePath()
                } else {
                    let color = piece.isMultiple(of: 2) ? stage.fighters.0.fur : stage.fighters.1.fur
                    drawTuft(at: point, angle: age * 9 + CGFloat(piece), color: color.withAlphaComponent(fade),
                             scale: scale, in: ctx)
                }
            }
        }
    }

    /// 地上扬起的小尘团：从烟尘底下往两边滚开、变大、淡掉
    private static func drawDust(_ brawl: BrawlFX, time: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        let ground = stage.center.y + stage.radius * 0.95
        let period: CGFloat = 0.22
        let count = Int(time / period) + 1
        for index in max(0, count - 4)..<count {
            let age = time - CGFloat(index) * period
            guard age >= 0, age < 0.7 else { continue }
            let side: CGFloat = index.isMultiple(of: 2) ? -1 : 1
            let travel = age / 0.7
            let size = stage.radius * (0.14 + 0.2 * travel)
            let spot = CGPoint(x: stage.center.x + side * stage.radius * (0.6 + travel * 0.9),
                               y: ground - size * 0.6 - travel * stage.radius * 0.12)
            ctx.setFillColor(cloudShade.withAlphaComponent(0.85 * (1 - travel)).cgColor)
            ctx.fillEllipse(in: CGRect(x: spot.x - size, y: spot.y - size * 0.8, width: size * 2, height: size * 1.6))
        }
    }

    /// 最后「噗」地散开：一圈小星星往外蹦
    private static func drawPoofStars(progress: CGFloat, stage: BrawlStage, in ctx: CGContext) {
        let fade = 1 - progress
        guard fade > 0 else { return }
        ctx.saveGState()
        ctx.setAlpha(fade)
        for index in 0..<10 {
            let angle = CGFloat(index) / 10 * 2 * .pi + 0.3
            let reach = stage.radius * (0.5 + progress * 1.1)
            drawStar(at: CGPoint(x: stage.center.x + cos(angle) * reach, y: stage.center.y + sin(angle) * reach * 0.7),
                     radius: stage.radius * (0.07 + 0.03 * SplitMix.hash(index, 4)), in: ctx)
        }
        ctx.restoreGState()
    }
}
