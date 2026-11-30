import AppKit
import CoreGraphics

// MARK: - Fight Injuries on the Walker Head

/// 打输了脑袋上的伤直接画进侧身小猫的头里：头上的包、肿起来的脸颊是脑袋轮廓的一部分（同色填充、同一条外轮廓线），
/// 熊猫眼的淤青在眼睛下层、眼皮肿得耷拉下来，纱布和创可贴最后叠上去。坐标都是 drawWalkerHead 里的头部局部坐标
/// （头心在原点，rad 是头的半径，faceX 是脸的中线，yaw 是转身朝向 -1...1）
extension CatRenderer {
    /// 一只眼睛：中心和横竖半径（头部局部坐标）
    struct EyeShape {
        let center: CGPoint
        let radiusX: CGFloat
        let radiusY: CGFloat
    }

    /// 画脑袋上的伤要知道的：头多大、脸的中线、转身朝向、有哪些伤
    struct InjuredHead {
        let rad: CGFloat
        let faceX: CGFloat
        let yaw: CGFloat
        let injuries: Set<FightInjury>
    }

    private static let bruiseColor = NSColor(calibratedRed: 0.42, green: 0.24, blue: 0.50, alpha: 1)
    private static let swellRed = NSColor(calibratedRed: 0.95, green: 0.38, blue: 0.40, alpha: 1)

    /// 头上的包：两只耳朵中间、头顶往上鼓
    private static func bumpRect(rad: CGFloat, faceX: CGFloat) -> CGRect {
        CGRect(x: faceX * 0.3 - rad * 0.40, y: -rad * 1.30, width: rad * 0.80, height: rad * 0.70)
    }

    /// 肿起来的脸颊：脸朝的那一侧、嘴边往外鼓出脑袋的轮廓
    private static func cheekRect(rad: CGFloat, faceX: CGFloat) -> CGRect {
        CGRect(x: faceX + rad * 0.58 - rad * 0.42, y: rad * 0.36 - rad * 0.38, width: rad * 0.84, height: rad * 0.74)
    }

    /// 让脑袋轮廓鼓出来的部分：和脑袋一起填色、一起描外轮廓
    static func injuryLobes(rad: CGFloat, faceX: CGFloat, injuries: Set<FightInjury>) -> [CGPath] {
        var lobes: [CGPath] = []
        if injuries.contains(.bump) {
            lobes.append(CGPath(ellipseIn: bumpRect(rad: rad, faceX: faceX), transform: nil))
        }
        if injuries.contains(.swollenFace) {
            lobes.append(CGPath(ellipseIn: cheekRect(rad: rad, faceX: faceX), transform: nil))
        }
        return lobes
    }

    /// 鼓包里透出来的红（在脑袋的裁剪区里画，花纹、嘴套之后）
    static func drawInjuryTints(in ctx: CGContext, rad: CGFloat, faceX: CGFloat, injuries: Set<FightInjury>) {
        if injuries.contains(.bump) {
            let rect = bumpRect(rad: rad, faceX: faceX)
            fillGlow(at: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.3), radius: rect.width * 0.6,
                     color: swellRed.withAlphaComponent(0.9), in: ctx)
        }
        if injuries.contains(.swollenFace) {
            let rect = cheekRect(rad: rad, faceX: faceX)
            fillGlow(at: CGPoint(x: rect.midX + rad * 0.06, y: rect.midY), radius: rect.width * 0.6,
                     color: swellRed.withAlphaComponent(0.7), in: ctx)
        }
    }

    /// 熊猫眼的淤青：眼睛外面一圈青紫，往外慢慢淡掉；画在眼睛下层，不挡眼睛
    static func drawBruise(around eye: EyeShape, clip: [CGPath], in ctx: CGContext) {
        let center = eye.center
        ctx.saveGState()
        clip.forEach { ctx.addPath($0) }
        ctx.clip()
        // 压扁一点：淤青比眼睛略宽、往下多淤一些
        ctx.translateBy(x: center.x, y: center.y + eye.radiusY * 0.18)
        ctx.scaleBy(x: 1.12, y: 1)
        let colors = [bruiseColor.withAlphaComponent(0.85).cgColor, bruiseColor.withAlphaComponent(0.35).cgColor,
                      bruiseColor.withAlphaComponent(0).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                     locations: [0, 0.45, 1]) {
            let size = max(eye.radiusX, eye.radiusY)
            ctx.drawRadialGradient(gradient, startCenter: .zero, startRadius: size * 0.9, endCenter: .zero,
                                   endRadius: size * 1.7, options: [.drawsBeforeStartLocation])
        }
        ctx.restoreGState()
    }

    /// 被打的那只眼睛肿得眯起来：上眼皮（淤青色）盖下来三分之一
    static func drawSwollenLid(over eye: EyeShape, fur: NSColor, outline: NSColor, in ctx: CGContext) {
        let center = eye.center
        let lidColor = HexColor.mix(fur, bruiseColor, 0.55)
        let lid = CGMutablePath()
        let edgeY = center.y - eye.radiusY * 0.22
        lid.move(to: CGPoint(x: center.x - eye.radiusX * 1.15, y: edgeY))
        lid.addQuadCurve(to: CGPoint(x: center.x + eye.radiusX * 1.15, y: edgeY),
                         control: CGPoint(x: center.x, y: edgeY + eye.radiusY * 0.38))
        lid.addLine(to: CGPoint(x: center.x + eye.radiusX * 1.15, y: center.y - eye.radiusY * 1.25))
        lid.addLine(to: CGPoint(x: center.x - eye.radiusX * 1.15, y: center.y - eye.radiusY * 1.25))
        lid.closeSubpath()
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: center.x - eye.radiusX * 1.05, y: center.y - eye.radiusY * 1.05,
                                  width: eye.radiusX * 2.1, height: eye.radiusY * 2.1))
        ctx.clip()
        ctx.setFillColor(lidColor.cgColor)
        ctx.addPath(lid)
        ctx.fillPath()
        ctx.restoreGState()
        ctx.setStrokeColor(outline.withAlphaComponent(0.85).cgColor)
        ctx.setLineWidth(1.2)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: center.x - eye.radiusX * 0.95, y: edgeY + eye.radiusY * 0.02))
        ctx.addQuadCurve(to: CGPoint(x: center.x + eye.radiusX * 0.95, y: edgeY + eye.radiusY * 0.02),
                         control: CGPoint(x: center.x, y: edgeY + eye.radiusY * 0.36))
        ctx.strokePath()
    }

    /// 纱布、创可贴、包上的高光和「一跳一跳疼」的短线：叠在最上层
    static func drawHeadDressings(in ctx: CGContext, for injured: InjuredHead, head: [CGPath], farEar: CGPath,
                                  outline: NSColor) {
        let (rad, faceX, yaw, injuries) = (injured.rad, injured.faceX, injured.yaw, injured.injuries)
        if injuries.contains(.bump) {
            let rect = bumpRect(rad: rad, faceX: faceX)
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.8).cgColor)
            ctx.fillEllipse(in: CGRect(x: rect.minX + rect.width * 0.22, y: rect.minY + rect.height * 0.16,
                                       width: rect.width * 0.26, height: rect.height * 0.18))
            drawThrobs(around: CGPoint(x: rect.midX, y: rect.minY + rect.height * 0.35), radius: rect.width * 0.62,
                       color: outline, in: ctx)
        }
        if injuries.contains(.swollenFace) {
            let rect = cheekRect(rad: rad, faceX: faceX)
            FightArt.drawPlaster(center: CGPoint(x: rect.midX + rad * 0.1, y: rect.midY + rad * 0.02),
                                 length: rad * 0.5, width: rad * 0.17, angle: -0.6 * (yaw >= 0 ? 1 : -1), in: ctx)
        }
        if injuries.contains(.tornEar) {
            drawEarBandage(on: farEar, rad: rad, in: ctx)
        }
        if injuries.contains(.headBandage) {
            drawHeadBand(rad: rad, yaw: yaw, head: head, in: ctx)
        }
    }

    /// 头上缠一圈纱布：贴着脑门绕过去（裁在脑袋里），后脑勺露出一个结
    private static func drawHeadBand(rad: CGFloat, yaw: CGFloat, head: [CGPath], in ctx: CGContext) {
        let band = CGMutablePath()
        band.move(to: CGPoint(x: -rad * 1.3, y: -rad * 0.62))
        band.addQuadCurve(to: CGPoint(x: rad * 1.3, y: -rad * 0.62), control: CGPoint(x: 0, y: -rad * 0.86))
        band.addLine(to: CGPoint(x: rad * 1.3, y: -rad * 0.30))
        band.addQuadCurve(to: CGPoint(x: -rad * 1.3, y: -rad * 0.30), control: CGPoint(x: 0, y: -rad * 0.54))
        band.closeSubpath()
        ctx.saveGState()
        head.forEach { ctx.addPath($0) }
        ctx.clip()
        ctx.setFillColor(FightArt.gauze.cgColor)
        ctx.addPath(band)
        ctx.fillPath()
        // 纱布的纹路：几道斜线
        ctx.addPath(band)
        ctx.clip()
        ctx.setStrokeColor(FightArt.gauzeLine.withAlphaComponent(0.7).cgColor)
        ctx.setLineWidth(0.7)
        var stripeX = -rad * 1.3
        while stripeX < rad * 1.3 {
            ctx.move(to: CGPoint(x: stripeX, y: -rad * 0.3))
            ctx.addLine(to: CGPoint(x: stripeX + rad * 0.25, y: -rad * 0.9))
            stripeX += rad * 0.2
        }
        ctx.strokePath()
        ctx.restoreGState()
        ctx.saveGState()
        head.forEach { ctx.addPath($0) }
        ctx.clip()
        ctx.setStrokeColor(FightArt.gauzeLine.cgColor)
        ctx.setLineWidth(1)
        ctx.addPath(band)
        ctx.strokePath()
        // 渗出来的一点红
        ctx.setFillColor(swellRed.withAlphaComponent(0.7).cgColor)
        ctx.fillEllipse(in: CGRect(x: rad * 0.18 * yaw - rad * 0.09, y: -rad * 0.66, width: rad * 0.18,
                                   height: rad * 0.14))
        ctx.restoreGState()
        drawBandageKnot(rad: rad, yaw: yaw, in: ctx)
    }

    /// 后脑勺的结：两条小尾巴
    private static func drawBandageKnot(rad: CGFloat, yaw: CGFloat, in ctx: CGContext) {
        let knot = CGPoint(x: -rad * 1.0 * (yaw >= 0 ? 1 : -1), y: -rad * 0.48)
        for angle in [-0.6, 0.45] as [CGFloat] {
            ctx.saveGState()
            ctx.translateBy(x: knot.x, y: knot.y)
            ctx.rotate(by: (yaw >= 0 ? .pi : 0) + angle)
            let tail = CGPath(roundedRect: CGRect(x: 0, y: -rad * 0.07, width: rad * 0.42, height: rad * 0.14),
                              cornerWidth: rad * 0.06, cornerHeight: rad * 0.06, transform: nil)
            ctx.setFillColor(FightArt.gauze.cgColor)
            ctx.addPath(tail)
            ctx.fillPath()
            ctx.setStrokeColor(FightArt.gauzeLine.cgColor)
            ctx.setLineWidth(0.9)
            ctx.addPath(tail)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// 耳朵尖缠一圈纱布（裁在耳朵里，跟着耳朵的形状），渗一点红
    private static func drawEarBandage(on ear: CGPath, rad: CGFloat, in ctx: CGContext) {
        let box = ear.boundingBox
        let wrap = CGRect(x: box.minX - 2, y: box.minY + box.height * 0.18, width: box.width + 4,
                          height: box.height * 0.36)
        ctx.saveGState()
        ctx.addPath(ear)
        ctx.clip()
        ctx.setFillColor(FightArt.gauze.cgColor)
        ctx.fill(wrap)
        ctx.setStrokeColor(FightArt.gauzeLine.cgColor)
        ctx.setLineWidth(0.8)
        for step in 1..<4 {
            let lineY = wrap.minY + wrap.height * CGFloat(step) / 4
            ctx.move(to: CGPoint(x: wrap.minX, y: lineY + 1.5))
            ctx.addLine(to: CGPoint(x: wrap.maxX, y: lineY - 1.5))
        }
        ctx.strokePath()
        ctx.setFillColor(swellRed.withAlphaComponent(0.75).cgColor)
        ctx.fillEllipse(in: CGRect(x: wrap.midX - rad * 0.05, y: wrap.midY - rad * 0.06, width: rad * 0.12,
                                   height: rad * 0.1))
        ctx.restoreGState()
    }

    /// 包上冒的「一跳一跳疼」：三道往外放的短弧线
    private static func drawThrobs(around center: CGPoint, radius: CGFloat, color: NSColor, in ctx: CGContext) {
        ctx.setStrokeColor(color.withAlphaComponent(0.9).cgColor)
        ctx.setLineWidth(1.4)
        ctx.setLineCap(.round)
        for angle in [-2.3, -1.57, -0.84] as [CGFloat] {
            let inner = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            let outer = CGPoint(x: center.x + cos(angle) * radius * 1.45, y: center.y + sin(angle) * radius * 1.45)
            ctx.move(to: inner)
            ctx.addLine(to: outer)
        }
        ctx.strokePath()
    }

    /// 一团往外淡掉的颜色
    private static func fillGlow(at center: CGPoint, radius: CGFloat, color: NSColor, in ctx: CGContext) {
        let colors = [color.cgColor, color.withAlphaComponent(0).cgColor] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors,
                                        locations: [0, 1]) else { return }
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius,
                               options: [])
    }

    /// 伤腿缠三圈绷带：裁在腿里、紧挨着爪子往上缠，腿抬起来绷带跟着走
    static func drawLegBandage(on leg: (limb: CGPath, paw: CGPath), outline: NSColor, in ctx: CGContext) {
        let paw = leg.paw.boundingBox
        let wrap = CGRect(x: paw.minX - 4, y: paw.minY - 13, width: paw.width + 8, height: 14)
        ctx.saveGState()
        ctx.addPath(leg.limb)
        ctx.addPath(leg.paw)
        ctx.clip()
        ctx.setFillColor(FightArt.gauze.cgColor)
        ctx.fill(wrap)
        ctx.setStrokeColor(FightArt.gauzeLine.cgColor)
        ctx.setLineWidth(0.9)
        for step in 1..<4 {
            let lineY = wrap.minY + wrap.height * CGFloat(step) / 4
            ctx.move(to: CGPoint(x: wrap.minX, y: lineY + 1.2))
            ctx.addLine(to: CGPoint(x: wrap.maxX, y: lineY - 1.2))
        }
        ctx.strokePath()
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(leg.limb)
        ctx.addPath(leg.paw)
        ctx.clip()
        ctx.setStrokeColor(outline.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(wrap)
        ctx.restoreGState()
    }

    /// 打架烟尘里伸出来的爪子、尾巴用哪只猫的颜色（profile 为 nil = 你自己的猫）
    static func fighterColors(for profile: CatProfile?) -> FightArt.Fighter {
        var colors = FightArt.Fighter(fur: .white, dark: .gray, eye: .black)
        drawing(as: profile) {
            let look = walkerLook
            refreshWalkerPet(coat: look.coat)
            let pal = walkerPalette(coat: look.coat, eyeTheme: look.eye)
            colors = FightArt.Fighter(fur: pal.legs, dark: pal.paws, eye: pal.eye)
        }
        return colors
    }
}
