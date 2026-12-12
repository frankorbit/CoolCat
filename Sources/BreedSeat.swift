import AppKit

/// 正面原画使用独立的眼位和下颌线，动作仍由头部和躯干各自的锚点驱动。
struct BreedSeat {
    private let texture: CGImage
    let bounds: CGRect
    private let jaw: CGPath
    let eyes: CGPoint
    let span: CGFloat
    let lids: [NSColor]
    let unit: CGFloat

    init?(_ values: [CGFloat], atlas: CGImage, drop: CGFloat, point: Bool) {
        guard values.count == 10, values[3] > values[5], values[5] > values[1] else { return nil }
        let box = CGRect(x: values[0], y: values[1], width: values[2] - values[0], height: values[3] - values[1])
        guard let crop = atlas.cropping(to: box) else { return nil }
        texture = crop
        bounds = box
        let axis = values[4]
        eyes = CGPoint(x: axis, y: values[5])
        span = values[6]
        unit = (CatPhysics.seatAnchor.y + 11 - CatRig.eyeLine - drop) / (box.maxY - eyes.y)
        let pixels = NSBitmapImageRep(cgImage: crop)
        let row = Int(values[5] - box.minY - (point ? 1 : 15))
        let offset = point ? 3 : values[6]
        lids = [axis - offset, axis + offset].map {
            pixels.colorAt(x: Int($0 - box.minX), y: row)?.usingColorSpace(.sRGB) ?? .gray
        }
        let width = values[7]
        let cheek = values[8]
        let chin = values[9]
        let deep = chin - cheek > 35
        let line = CGMutablePath()
        line.begin(box.minX, box.minY)
        line.edge(box.minX, cheek)
        line.edge(axis - width, cheek)
        line.addCurve(to: CGPoint(x: axis, y: chin),
                      control1: CGPoint(x: axis - width * 0.83, y: chin - 7),
                      control2: CGPoint(x: axis - width * 0.44, y: chin - (deep ? 19 : 0)))
        line.addCurve(to: CGPoint(x: axis + width, y: cheek),
                      control1: CGPoint(x: axis + width * 0.44, y: chin - (deep ? 19 : 0)),
                      control2: CGPoint(x: axis + width * 0.83, y: chin - 7))
        line.edge(box.maxX, cheek)
        line.edge(box.maxX, box.minY)
        line.closeSubpath()
        jaw = line
    }

    private func draw(in ctx: CGContext) {
        ctx.interpolationQuality = .high
        ctx.translateBy(x: bounds.minX, y: bounds.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(texture, in: CGRect(origin: .zero, size: bounds.size))
    }

    func body(in ctx: CGContext, feet: CGPoint, center: CGPoint) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: feet.x, y: feet.y)
        ctx.scaleBy(x: unit, y: (feet.y - center.y) / (bounds.maxY - eyes.y))
        ctx.translateBy(x: -eyes.x, y: -bounds.maxY)
        ctx.addRect(bounds)
        var overlap = CGAffineTransform(translationX: 0, y: -6)
        ctx.addPath(jaw.copy(using: &overlap) ?? jaw)
        ctx.clip(using: .evenOdd)
        draw(in: ctx)
    }

    /// 原画里收好的两只前爪必须从键盘场景移除，否则伸手时会多出脚趾。
    func typing(in ctx: CGContext, feet: CGPoint, center: CGPoint, rig: CatRig) {
        let shoulder = 36 * rig.build
        let toe = 28 * rig.limb
        let top = feet.y - 70 + rig.shortDrop
        let panel = CGMutablePath()
        panel.begin(feet.x - toe, feet.y + 2)
        panel.arcTo(feet.x - shoulder - 3, top + 35, feet.x - shoulder, top + 6)
        panel.arcTo(feet.x, top - 9, feet.x + shoulder, top + 6)
        panel.arcTo(feet.x + shoulder + 3, top + 35, feet.x + toe, feet.y + 2)
        panel.closeSubpath()
        body(in: ctx, feet: feet, center: center)
        ctx.saveGState()
        ctx.addPath(panel)
        ctx.clip()
        let tint = rig.breed.bib || rig.breed == .silverTabby ? rig.light : rig.fur
        let colors = [tint.withAlphaComponent(0).cgColor, tint.cgColor, rig.shade.cgColor]
        let space = CGColorSpaceCreateDeviceRGB()
        if let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 0.37, 1]) {
            ctx.drawLinearGradient(ramp, start: CGPoint(x: feet.x, y: top), end: feet,
                                   options: .drawsAfterEndLocation)
        }
        rig.glow(ctx, rig.shade, at: CGPoint(x: feet.x, y: feet.y), size: CGSize(width: 35, height: 36))
        ctx.restoreGState()
    }

    func head(in ctx: CGContext, face: CatRig.Expression, color: NSColor?) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.scaleBy(x: unit, y: unit)
        ctx.translateBy(x: -eyes.x + 3 * face.yaw, y: -eyes.y + 2 * face.pitch)
        ctx.addPath(jaw)
        ctx.clip()
        ctx.saveGState()
        draw(in: ctx)
        ctx.restoreGState()
        for (index, side) in [CGFloat(-1), 1].enumerated() {
            ctx.saveGState()
            ctx.translateBy(x: eyes.x + span * side, y: eyes.y)
            drawEye(in: ctx, face: face, color: color, lid: lids[index])
            ctx.restoreGState()
        }
        if face.mouth > 0.04 {
            let size = 4 + face.mouth * 6
            ctx.setFillColor(CatRenderer.rgb(0x582A3B).cgColor)
            ctx.fillEllipse(in: CGRect(x: eyes.x - 6, y: eyes.y + 19, width: 12, height: size))
            ctx.setFillColor(CatRenderer.rgb(0xE88488).cgColor)
            ctx.fillEllipse(in: CGRect(x: eyes.x - 4, y: eyes.y + 18 + size / 2, width: 8, height: size / 2))
        }
    }

    static func coverEye(in ctx: CGContext, radius: CGFloat, color: NSColor) {
        let space = CGColorSpaceCreateDeviceRGB()
        let colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
        guard let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) else { return }
        ctx.saveGState()
        ctx.scaleBy(x: 1.14, y: 0.96)
        ctx.drawRadialGradient(ramp, startCenter: .zero, startRadius: radius, endCenter: .zero,
                               endRadius: radius * 1.36, options: .drawsBeforeStartLocation)
        ctx.restoreGState()
    }

    private func drawEye(in ctx: CGContext, face: CatRig.Expression, color: NSColor?, lid: NSColor) {
        let radius = min(11, span * 0.49)
        if face.closure > 0.48 || face.smiling {
            Self.coverEye(in: ctx, radius: 12.5, color: lid)
            ctx.setStrokeColor((HexColor.luminance(lid) < 0.13 ? NSColor.lightGray : .black).cgColor)
            ctx.setLineWidth(1.7)
            ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: -radius, y: 0))
            ctx.addQuadCurve(to: CGPoint(x: radius, y: 0), control: CGPoint(x: 0, y: face.smiling ? -6 : 6))
            ctx.strokePath()
            return
        }
        if let color {
            ctx.setBlendMode(.color)
            ctx.setFillColor(color.cgColor)
            ctx.fillEllipse(in: CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius))
            ctx.setBlendMode(.normal)
        }
        let gaze = face.pupils
        guard abs(gaze.dx) + abs(gaze.dy) > 0.45 || face.dilation > 1.03 else { return }
        let posX = min(3, max(-3, gaze.dx * 2.5))
        let posY = min(3, max(-3, gaze.dy * 2.5))
        let pupil = radius * min(0.94, max(0.60, face.dilation * 0.72))
        ctx.setFillColor(CatRenderer.rgb(0x241C28).cgColor)
        ctx.fillEllipse(in: CGRect(x: posX - pupil, y: posY - pupil, width: pupil * 2, height: pupil * 2))
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: posX - 4, y: posY - 6, width: 3.5, height: 3.5))
    }
}
