import AppKit

/// 宣传图里的 macOS 箭头光标（点击时带一圈绿光）。放在这里而不是 main.swift：
/// scripts/check-skins.sh 会编译除 main.swift 以外的全部源码
func drawMacCursor(in ctx: CGContext, at point: CGPoint, clicking: Bool) {
    ctx.saveGState()
    ctx.translateBy(x: point.x, y: point.y)
    if clicking {
        ctx.setFillColor(NSColor(calibratedRed: 0.79, green: 0.95, blue: 0.25, alpha: 0.45).cgColor)
        ctx.fillEllipse(in: CGRect(x: -11, y: -11, width: 22, height: 22))
    }
    let scale: CGFloat = clicking ? 0.90 : 1.0
    ctx.scaleBy(x: scale, y: scale)

    let arrow = CGMutablePath()
    arrow.move(to: CGPoint(x: 0, y: 0))
    arrow.addLine(to: CGPoint(x: 0, y: 18))
    arrow.addLine(to: CGPoint(x: 4.6, y: 14.2))
    arrow.addLine(to: CGPoint(x: 7.8, y: 20.5))
    arrow.addLine(to: CGPoint(x: 10.6, y: 19.2))
    arrow.addLine(to: CGPoint(x: 7.4, y: 12.8))
    arrow.addLine(to: CGPoint(x: 13.0, y: 12.8))
    arrow.closeSubpath()

    ctx.setFillColor(NSColor(calibratedWhite: 0.08, alpha: 1.0).cgColor)
    ctx.addPath(arrow)
    ctx.fillPath()
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setLineWidth(1.5)
    ctx.setLineJoin(.round)
    ctx.addPath(arrow)
    ctx.strokePath()
    ctx.restoreGState()
}
