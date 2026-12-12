import AppKit

let atlasRowHeight = 193

/// 在原始步态帧下方单独留出一行，避免品种名碰到脚下的阴影。
func drawAtlasEntry(in canvas: CGContext, pose: CatRenderer.WalkerPose, name: String, column: Int, row: Int) {
    let origin = CGPoint(x: column * 190, y: row * atlasRowHeight)
    canvas.saveGState()
    canvas.translateBy(x: origin.x, y: origin.y - 22)
    CatRenderer.drawWalker(in: canvas, pose: pose)
    canvas.restoreGState()

    let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    let width = (name as NSString).size(withAttributes: [.font: font]).width
    let label = CGPoint(x: origin.x + 95 - width / 2, y: origin.y + 161)
    ShowcaseArt.text(name, at: label, size: font.pointSize, weight: .semibold,
                     color: CatRenderer.rgb(0x39423F), in: canvas)
}

/// 对照舞步输入的归一化曲线，避免把目标位移误标成弹簧响应的实测值。
func beatChart(english: Bool) -> CGContext {
    guard let canvas = ShowcaseArt.makeContext(width: 1100, height: 400) else {
        fatalError("无法创建节拍画布")
    }
    let ink = CatRenderer.rgb(0x222D41)
    let muted = CatRenderer.rgb(0x596881)
    let accent = CatRenderer.rgb(0xC34C25)
    canvas.setFillColor(CatRenderer.rgb(0xF8F9FB).cgColor)
    canvas.fill(CGRect(x: 0, y: 0, width: 1100, height: 400))
    ShowcaseArt.text(english ? "Head nods at 120 BPM" : "跟着节拍点头  ·  120 BPM",
                     at: CGPoint(x: 40, y: 28), size: 26, weight: .bold, color: ink, in: canvas)
    let caption = english ? "Target motion before spring smoothing. Each beat is half a second apart."
        : "相邻两拍间隔半秒。曲线表示弹簧平滑前的目标动作幅度。"
    ShowcaseArt.text(caption, at: CGPoint(x: 40, y: 70), size: 16, weight: .regular, color: muted, in: canvas)
    for index in 0 ... 3 {
        let axis = CGFloat(64 + index * 324)
        canvas.setStrokeColor(CatRenderer.rgb(0xCDD4DE).cgColor)
        canvas.setLineWidth(1)
        canvas.move(to: CGPoint(x: axis, y: 122))
        canvas.addLine(to: CGPoint(x: axis, y: 344))
        canvas.strokePath()
        let label = english ? "Beat \(index + 1)" : "第 \(index + 1) 拍"
        ShowcaseArt.text(label, at: CGPoint(x: axis - 24, y: 355), size: 15,
                         weight: .medium, color: muted, in: canvas)
    }
    func plot(_ name: String, color: NSColor, legend: CGFloat, value: (CGFloat) -> CGFloat) {
        canvas.setLineCap(.round)
        canvas.setLineJoin(.round)
        canvas.setStrokeColor(color.cgColor)
        canvas.setLineWidth(4)
        canvas.move(to: CGPoint(x: legend, y: 53))
        canvas.addLine(to: CGPoint(x: legend + 27, y: 53))
        canvas.strokePath()
        ShowcaseArt.text(name, at: CGPoint(x: legend + 39, y: 41), size: 17,
                         weight: .semibold, color: color, in: canvas)
        canvas.move(to: CGPoint(x: 64, y: 330 - 200 * value(0)))
        for sample in 1 ... 1944 {
            let phase = CGFloat(sample % 648) / 648
            canvas.addLine(to: CGPoint(x: 64 + CGFloat(sample) / 2, y: 330 - 200 * value(phase)))
        }
        canvas.strokePath()
    }
    plot(english ? "Sine wave" : "正弦摇摆", color: muted, legend: 714) { (1 + cos($0 * 2 * .pi)) / 2 }
    plot(english ? "Beat accent" : "卡点动作", color: accent, legend: 886) { BeatShape.hit($0) }
    return canvas
}
