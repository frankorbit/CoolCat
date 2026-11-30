import AppKit
import CoreGraphics

// MARK: - Fight Art

/// 打架的样子：扭打成一团的烟尘、对峙时炸毛和闪电、打输了身上的伤和绷带。
/// 伤画在侧身小猫的画布坐标里（190×190，y 朝下，脚底在 (95, 180)），站姿朝右时的位置，朝左时左右翻
enum FightArt {
    /// 站着时身上几个部位在哪（朝右）
    private enum Spot {
        static let nearEye = CGPoint(x: 135, y: 103)
        static let body = CGPoint(x: 86, y: 138)
        static let frontLeg = CGPoint(x: 113, y: 166)
    }

    static let gauze = NSColor(calibratedRed: 0.98, green: 0.97, blue: 0.94, alpha: 1)
    static let gauzeLine = NSColor(calibratedRed: 0.78, green: 0.75, blue: 0.70, alpha: 1)
    private static let plaster = NSColor(calibratedRed: 0.93, green: 0.78, blue: 0.62, alpha: 1)
    private static let plasterPad = NSColor(calibratedRed: 0.98, green: 0.90, blue: 0.80, alpha: 1)

    /// 在画布坐标里画（朝左时整体左右翻：伤跟着猫走）
    private static func inCanvas(facing: CGFloat, ctx: CGContext, _ body: () -> Void) {
        ctx.saveGState()
        if facing < 0 {
            ctx.translateBy(x: 190, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        body()
        ctx.restoreGState()
    }

    // MARK: Injuries

    /// 画身上的伤（抓痕、站着时拄的拐杖）。脑袋上的伤由 WalkerPose.injuries 画进头里。ctx 已经在侧身小猫的画布坐标里
    static func drawBodyInjuries(_ injuries: Set<FightInjury>, pose: RoamPose, facing: CGFloat, in ctx: CGContext) {
        // 位置是照站着、走着的身子量的：别的姿势（坐、蜷、爬）不画
        guard [.stand, .walk, .run].contains(pose) else { return }
        inCanvas(facing: facing, ctx: ctx) {
            if injuries.contains(.bodyWound) { drawBodyWound(in: ctx) }
            if injuries.contains(.limp) && pose == .stand { drawCrutch(in: ctx) }
        }
    }

    /// 身上三道抓痕，斜贴一大块创可贴
    private static func drawBodyWound(in ctx: CGContext) {
        ctx.setStrokeColor(NSColor(calibratedRed: 0.85, green: 0.22, blue: 0.25, alpha: 0.85).cgColor)
        ctx.setLineWidth(1.6)
        ctx.setLineCap(.round)
        for index in 0..<3 {
            let offset = CGFloat(index) * 5
            ctx.move(to: CGPoint(x: Spot.body.x - 14 + offset, y: Spot.body.y - 10))
            ctx.addLine(to: CGPoint(x: Spot.body.x - 4 + offset, y: Spot.body.y + 6))
        }
        ctx.strokePath()
        drawPlaster(center: CGPoint(x: Spot.body.x + 8, y: Spot.body.y - 4), length: 30, width: 11, angle: -0.35,
                    in: ctx)
    }

    /// 站着时拄一根小拐杖（伤腿的绷带画在腿上，跟着腿走）
    private static func drawCrutch(in ctx: CGContext) {
        let leg = Spot.frontLeg
        // 小拐杖：从地上斜撑到胸口
        let wood = NSColor(calibratedRed: 0.62, green: 0.43, blue: 0.26, alpha: 1)
        ctx.setStrokeColor(wood.cgColor)
        ctx.setLineCap(.round)
        ctx.setLineWidth(4.5)
        ctx.move(to: CGPoint(x: leg.x + 18, y: 180))
        ctx.addLine(to: CGPoint(x: leg.x + 10, y: 136))
        ctx.strokePath()
        ctx.setLineWidth(6)
        ctx.move(to: CGPoint(x: leg.x + 3, y: 134))
        ctx.addLine(to: CGPoint(x: leg.x + 17, y: 137))
        ctx.strokePath()
        ctx.setLineWidth(2.5)
        ctx.move(to: CGPoint(x: leg.x + 12, y: 158))
        ctx.addLine(to: CGPoint(x: leg.x + 19, y: 159))
        ctx.strokePath()
    }

    /// 一条创可贴：浅褐色带子，中间一块浅色纱布垫，两头一排小透气孔
    static func drawPlaster(center: CGPoint, length: CGFloat, width: CGFloat, angle: CGFloat,
                            in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: angle)
        let strip = CGRect(x: -length / 2, y: -width / 2, width: length, height: width)
        ctx.addPath(CGPath(roundedRect: strip, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        ctx.setFillColor(plaster.cgColor)
        ctx.fillPath()
        ctx.setFillColor(plasterPad.cgColor)
        ctx.fill(CGRect(x: -length * 0.18, y: -width / 2 + 1, width: length * 0.36, height: width - 2))
        ctx.setFillColor(NSColor(calibratedRed: 0.75, green: 0.58, blue: 0.42, alpha: 1).cgColor)
        for side in [-1, 1] as [CGFloat] {
            for dot in 0..<2 {
                let dotX = side * (length * 0.3 + CGFloat(dot) * 3)
                ctx.fillEllipse(in: CGRect(x: dotX - 0.6, y: -0.6, width: 1.2, height: 1.2))
            }
        }
        ctx.addPath(CGPath(roundedRect: strip, cornerWidth: width / 2, cornerHeight: width / 2, transform: nil))
        ctx.setStrokeColor(NSColor(calibratedRed: 0.70, green: 0.53, blue: 0.38, alpha: 1).cgColor)
        ctx.setLineWidth(0.8)
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 打输了：眼角挂一滴泪
    static func drawTear(facing: CGFloat, in ctx: CGContext) {
        inCanvas(facing: facing, ctx: ctx) {
            let drop = CGMutablePath()
            let top = CGPoint(x: Spot.nearEye.x + 4, y: Spot.nearEye.y + 9)
            drop.move(to: top)
            drop.addQuadCurve(to: CGPoint(x: top.x, y: top.y + 11), control: CGPoint(x: top.x + 7, y: top.y + 9))
            drop.addQuadCurve(to: top, control: CGPoint(x: top.x - 7, y: top.y + 9))
            ctx.addPath(drop)
            ctx.setFillColor(NSColor(calibratedRed: 0.55, green: 0.80, blue: 1, alpha: 0.9).cgColor)
            ctx.fillPath()
        }
    }

    /// 对峙：背上的毛一根根竖起来
    static func drawHackles(facing: CGFloat, in ctx: CGContext) {
        inCanvas(facing: facing, ctx: ctx) {
            ctx.setStrokeColor(NSColor(calibratedWhite: 0.25, alpha: 0.55).cgColor)
            ctx.setLineWidth(1.6)
            ctx.setLineCap(.round)
            for index in 0..<6 {
                let baseX = 58 + CGFloat(index) * 8
                let baseY: CGFloat = 122 - sin(CGFloat(index) / 5 * .pi) * 6
                ctx.move(to: CGPoint(x: baseX, y: baseY))
                ctx.addLine(to: CGPoint(x: baseX - 2, y: baseY - 9 - CGFloat(index % 2) * 3))
            }
            ctx.strokePath()
        }
    }

}
