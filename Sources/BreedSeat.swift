import AppKit

/// 坐姿原画在颈部共用一条接合线，头部刚性转动，肩部随动，脚底保持水平。
struct BreedSeat {
    private let texture: CGImage
    let bounds: CGRect
    let collar: CGRect
    private let joinY: CGFloat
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
        // 长毛猫的下颌控制点延伸到胸前毛尖，颈饰应落在脸颊下方。
        let neckY = values[9] - values[8] > 35 ? values[8] + 5 : values[9] + 2
        joinY = neckY + 4
        guard neckY > eyes.y, joinY < box.maxY,
              let width = Self.neckRange(pixels, axis: Int(axis - box.minX), row: Int(neckY - box.minY))
        else { return nil }
        collar = CGRect(x: (CGFloat(width.lowerBound) + box.minX - axis) * unit,
                        y: (neckY - eyes.y) * unit, width: CGFloat(width.count) * unit, height: 0)
    }

    /// 从胸口向外找连续毛缘，避开旁边翘起的尾巴和零散胡须。只在载入原画时测量。
    private static func neckRange(_ image: NSBitmapImageRep, axis: Int, row: Int) -> Range<Int>? {
        guard (0 ..< image.pixelsHigh).contains(row) else { return nil }
        func edge(_ step: Int) -> Int {
            var column = axis
            while (0 ..< image.pixelsWide).contains(column) {
                guard (image.colorAt(x: column, y: row)?.alphaComponent ?? 0) > 0.5 else { break }
                column += step
            }
            return column
        }
        let start = edge(-1) + 1
        let end = edge(1)
        guard start < end else { return nil }
        return start ..< end
    }

    private func draw(in ctx: CGContext) {
        ctx.interpolationQuality = .high
        ctx.translateBy(x: bounds.minX, y: bounds.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(texture, in: CGRect(origin: .zero, size: bounds.size))
    }

    func body(in ctx: CGContext, feet: CGPoint, center: CGPoint, tilt: CGFloat = 0) {
        let upper = CGAffineTransform(translationX: center.x, y: center.y)
            .rotated(by: tilt).scaledBy(x: unit, y: unit).translatedBy(x: -eyes.x, y: -eyes.y)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let anchor = CGPoint(x: eyes.x, y: bounds.maxY).applying(upper)
        if tilt == 0, abs(anchor.x - feet.x) < 0.001, abs(anchor.y - feet.y) < 0.001 {
            ctx.concatenate(upper)
            draw(in: ctx)
            return
        }
        // 内部拼接边使用相同顶点和整像素覆盖，避免两个半透明边叠在一起透出桌面。
        ctx.setShouldAntialias(false)
        ctx.saveGState()
        ctx.concatenate(upper)
        ctx.clip(to: CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: joinY - bounds.minY))
        draw(in: ctx)
        ctx.restoreGState()

        let height = bounds.maxY - joinY
        let step = bounds.width / 4
        for index in 0 ..< 4 {
            let column = bounds.minX + CGFloat(index) * step
            let left = CGPoint(x: column, y: joinY).applying(upper)
            let right = CGPoint(x: column + step, y: joinY).applying(upper)
            let base = CGPoint(x: feet.x + (column - eyes.x) * unit, y: feet.y)
            let end = CGPoint(x: base.x + step * unit, y: feet.y)
            let tile = CGRect(x: column, y: joinY, width: step, height: height)
            triangle(in: ctx, origin: left, across: right, down: base, source: tile)
            triangle(in: ctx, origin: end, across: base, down: right,
                     source: CGRect(x: tile.maxX, y: tile.maxY, width: -step, height: -height))
        }
    }

    private func triangle(in ctx: CGContext, origin: CGPoint, across: CGPoint, down: CGPoint, source: CGRect) {
        // 右下半片从右下角反向采样，必须保留宽高的符号。
        let width = source.size.width
        let height = source.size.height
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.addLines(between: [origin, across, down])
        ctx.closePath()
        ctx.clip()
        ctx.concatenate(CGAffineTransform(a: (across.x - origin.x) / width, b: (across.y - origin.y) / width,
                                          c: (down.x - origin.x) / height, d: (down.y - origin.y) / height,
                                          tx: origin.x, ty: origin.y))
        ctx.translateBy(x: -source.origin.x, y: -source.origin.y)
        draw(in: ctx)
    }

    /// 原画里收好的两只前爪必须从键盘场景移除，否则伸手时会多出脚趾。
    func typing(in ctx: CGContext, feet: CGPoint, center: CGPoint, tilt: CGFloat, rig: CatRig) {
        let shoulder = 36 * rig.build
        let toe = 28 * rig.limb
        let top = feet.y - 70 + rig.shortDrop
        let panel = CGMutablePath()
        panel.begin(feet.x - toe, feet.y + 2)
        panel.arcTo(feet.x - shoulder - 3, top + 35, feet.x - shoulder, top + 6)
        panel.arcTo(feet.x, top - 9, feet.x + shoulder, top + 6)
        panel.arcTo(feet.x + shoulder + 3, top + 35, feet.x + toe, feet.y + 2)
        panel.closeSubpath()
        body(in: ctx, feet: feet, center: center, tilt: tilt)
        ctx.saveGState()
        ctx.addPath(panel)
        ctx.clip()
        // 奶牛猫胸前的白色毛尖止于前腿上方，保留原画的白斑轮廓。
        let pale = (rig.breed.bib && rig.breed != .tuxedo) || rig.breed == .silverTabby
        let tint = pale ? rig.light : rig.fur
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
        // 头和身体已经一体绘制，此处只叠加表情。
        ctx.translateBy(x: -eyes.x, y: -eyes.y)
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
