import AppKit

/// AppKit uses flipped point coordinates here. PNG source rectangles use bottom-left origins.
struct PaperLetter {
    private struct Row {
        let label: NSAttributedString
        let rect: CGRect
        let icon: NSImage?
        let iconRect: CGRect
    }
    private let sheet: NSImage
    private let closed: NSImage
    private let open: NSImage
    private let flap: NSImage
    private let insert: NSImage
    private let cardWidth: CGFloat = 268
    private let left: CGFloat = 12
    private let top: CGFloat = 67
    private var rows = [Row]()
    private var rule: CGFloat?
    private var bottom: CGFloat = 0
    private(set) var image: CGRect?
    private(set) var reply: CGRect?
    private(set) var dismiss: CGRect?
    var size: CGSize { CGSize(width: cardWidth + 28, height: bottom + 21) }

    init?(_ content: VisitBubbleContent, imageSize: CGSize?, replyWidth: CGFloat) {
        guard let sheet = PaperArt.asset("card"), let closed = PaperArt.asset("closed"),
              let open = PaperArt.asset("open"), let flap = PaperArt.asset("flap"),
              let insert = PaperArt.asset("insert") else { return nil }
        self.sheet = sheet
        self.closed = closed
        self.open = open
        self.flap = flap
        self.insert = insert

        let red = NSColor(srgbRed: 0.83, green: 0.25, blue: 0.17, alpha: 1)
        let ink = NSColor(srgbRed: 0.25, green: 0.17, blue: 0.11, alpha: 1)
        let secondary = NSColor(srgbRed: 0.56, green: 0.38, blue: 0.23, alpha: 1)
        if content.showDismissButton {
            dismiss = CGRect(x: left + cardWidth - 26, y: top + 6, width: 18, height: 18)
        }
        var y = top + 16
        let x = left + 17
        let end = left + cardWidth - 16
        // A title may wrap. Never truncate a host name or let it draw under the close button.
        if let title = content.header, !title.isEmpty {
            let item = Self.split(title)
            let tx = x + (item.icon == nil ? 0 : 28)
            let text = content.isChallenge
                ? PaperArt.attributed(string: item.text, attributes: [.font: NSFont.systemFont(ofSize: 15.5, weight: .heavy), .foregroundColor: red])
                : Self.label(item.text, 15.5, .heavy, red)
            let width = (dismiss.map { $0.minX - 4 } ?? end) - tx
            let rect = Self.measure(text, x: tx, y: y, width: width)
            rows.append(Row(label: text, rect: rect, icon: item.icon,
                            iconRect: CGRect(x: x, y: y, width: 23, height: 21)))
            rule = rect.maxY + 8
            y = rect.maxY + 17
        }
        if content.isTripReport {
            for (index, line) in content.text.components(separatedBy: "\n").enumerated() {
                if index > 0 { y += 12 }
                let item = Self.split(line)
                let tx = x + (item.icon == nil ? 0 : 48)
                let hint = "（菜单栏上有倒计时）"
                let hasHint = item.text.hasSuffix(hint)
                let main = hasHint ? String(item.text.dropLast(hint.count)) : item.text
                let label = Self.label(main, 13.2, .bold, ink)
                let rect = Self.measure(label, x: tx, y: y, width: end - tx)
                y = rect.maxY
                if hasHint {
                    let small = Self.label(String(hint.dropFirst().dropLast()), 11, .medium, secondary)
                    let sub = Self.measure(small, x: tx, y: y + 1, width: end - tx)
                    rows.append(Row(label: small, rect: sub, icon: nil, iconRect: .zero))
                    y = sub.maxY
                }
                let side: CGFloat = max(21, y - rect.minY)
                let iconRect = CGRect(x: x, y: (y + rect.minY - side)/2, width: 40, height: side)
                rows.append(Row(label: label, rect: rect, icon: item.icon, iconRect: iconRect))
                y = max(y, iconRect.maxY)
            }
        } else {
            // User messages keep their own emoji, punctuation and line breaks.
            let label = content.isChallenge || content.text == VisitLetter.imageOnlyText
                ? PaperArt.attributed(string: content.text, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: ink])
                : Self.label(content.text, 13, .medium, ink)
            let width = (rule == nil ? dismiss.map { $0.minX - 4 } : nil) ?? end
            let rect = Self.measure(label, x: x, y: y, width: width - x)
            rows.append(Row(label: label, rect: rect, icon: nil, iconRect: .zero))
            y = rect.maxY
        }
        if let imageSize {
            image = CGRect(x: left + (cardWidth - imageSize.width)/2, y: y + 8,
                           width: imageSize.width, height: imageSize.height)
            y += 8 + imageSize.height
        }
        if content.showReplyButton {
            reply = CGRect(x: end - replyWidth, y: y + 8, width: replyWidth, height: 20)
            y += 28
        }
        bottom = max(top + 90, y + 23)
    }

    private static func split(_ string: String) -> (icon: NSImage?, text: String) {
        guard let first = string.first, let icon = PaperArt.icon(first) else { return (nil, string) }
        return (icon, String(string.dropFirst().drop(while: { $0 == " " })))
    }

    private static func label(_ string: String, _ size: CGFloat, _ weight: NSFont.Weight,
                              _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color
        ])
    }

    private static let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
    private static func measure(_ text: NSAttributedString, x: CGFloat, y: CGFloat, width: CGFloat) -> CGRect {
        let box = text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: options)
        return CGRect(x: x, y: y, width: width, height: ceil(box.height))
    }

    private func stationery(_ ctx: CGContext, peek: CGFloat) {
        // Keep the cat, paws and airmail trim at their original proportions. Only the blank centre stretches.
        let scale = cardWidth / 1267
        let width = 1295 * scale
        func band(_ a: CGFloat, _ b: CGFloat, _ y: CGFloat, _ h: CGFloat) {
            let src = CGRect(x: 122, y: 1024 - b, width: 1295, height: b - a)
            sheet.draw(in: CGRect(x: left, y: y, width: width, height: h), from: src,
                       operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 10,
                      color: NSColor(calibratedWhite: 0.09, alpha: 0.28).cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        if peek > 0 {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: 0, y: 0, width: size.width, height: top))
            band(0, 294, top - 294 * scale * peek, 294 * scale)
            ctx.restoreGState()
        }
        let upper = 124 * scale
        let lower = 105 * scale
        band(294, 418, top, upper)
        band(418, 842, top + upper - 0.25, bottom - lower - top - upper + 0.5)
        band(842, 1000, bottom - lower, 158 * scale)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
        if let rule {
            ctx.saveGState()
            ctx.setLineCap(.round)
            ctx.setLineDash(phase: 0, lengths: [2.7, 3.1])
            ctx.setStrokeColor(NSColor(srgbRed: 0.82, green: 0.60, blue: 0.39, alpha: 1).cgColor)
            ctx.move(to: CGPoint(x: left + 16, y: rule))
            ctx.addLine(to: CGPoint(x: left + cardWidth - 16, y: rule))
            ctx.strokePath()
            ctx.restoreGState()
        }
        for row in rows {
            if let icon = row.icon { PaperArt.draw(icon, in: row.iconRect) }
            row.label.draw(with: row.rect, options: Self.options)
        }
    }

    func draw(in ctx: CGContext, progress t: CGFloat, controls: () -> Void) {
        func phase(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let v = min(1, max(0, (t - start) / (end - start)))
            return v * v * (3 - 2 * v)
        }
        if t >= 1 {
            stationery(ctx, peek: 1)
            controls()
            return
        }
        let mid = size.width/2
        let turn = phase(0.11, 0.43)
        let rise = phase(0.34, 0.61)
        let release = phase(0.52, 0.82)
        let spread = phase(0.63, 0.88)
        let flip = cos(phase(0.55, 0.72) * .pi)
        let fade = phase(0.64, 0.82)
        let peek = phase(0.73, 0.97)
        let wave = sin(phase(0.79, 1) * .pi)
        let base = bottom - 6
        let w = min(172, (base - 9) * 0.92)
        let h = w * 0.61
        let hinge = base - h
        let rect = CGRect(x: -w/2, y: 0, width: w, height: h)
        func sprite(_ image: NSImage, _ target: CGRect, _ alpha: CGFloat = 1) {
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
        }

        if fade < 1 {
            ctx.saveGState()
            ctx.translateBy(x: mid, y: hinge + h/2 + 22 * release)
            ctx.rotate(by: 0.089 * (1 - phase(0, 0.24)) + release * 0.12)
            let squeeze = 1 - release * 0.39 + 0.025 * sin(phase(0, 0.16) * .pi)
            ctx.scaleBy(x: squeeze, y: squeeze)
            ctx.translateBy(x: 0, y: -h/2)
            ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 9,
                          color: NSColor(calibratedWhite: 0.08, alpha: 0.3).cgColor)
            ctx.setAlpha(1 - fade)
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
            if turn == 0 {
                sprite(closed, rect)
            } else {
                let projected = cos(turn * .pi)
                // The first 225 rows are the lid lining. The front V is an opaque mask over the moving insert.
                func pocket() {
                    open.draw(in: rect, from: CGRect(x: 0, y: 0, width: 517, height: 315),
                              operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
                if projected < 0 {
                    let lift = -projected * w * 225/517
                    open.draw(in: CGRect(x: -w/2, y: -lift, width: w, height: lift + 0.5),
                              from: CGRect(x: 0, y: 315, width: 517, height: 225),
                              operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
                pocket()
                ctx.saveGState()
                ctx.clip(to: CGRect(x: -w/2, y: -2*h, width: w, height: 2.94*h))
                ctx.translateBy(x: 0, y: h * (0.49 - 0.72 * rise))
                ctx.rotate(by: -0.055)
                if flip > 0 {
                    ctx.scaleBy(x: 1, y: flip)
                    sprite(insert, CGRect(x: -0.397*w, y: -w*0.26, width: w*0.794, height: w*0.52))
                }
                ctx.restoreGState()
                ctx.saveGState()
                ctx.move(to: CGPoint(x: -w/2, y: 0))
                for (x,y): (CGFloat, CGFloat) in [(-0.10,0.43), (0,0.35), (0.10,0.43), (0.5,0), (0.5,1), (-0.5,1)] {
                    ctx.addLine(to: CGPoint(x: x*w, y: y*h))
                }
                ctx.closePath()
                ctx.clip()
                pocket()
                ctx.restoreGState()
                if projected > 0 {
                    sprite(flap, CGRect(x: -w/2, y: 0, width: w, height: w * 0.456 * projected))
                }
            }
            ctx.endTransparencyLayer()
            ctx.restoreGState()
            if turn < 0.5, let stars = PaperArt.icon("✨") {
                sprite(stars, CGRect(x: mid+w/2-19, y: hinge-13, width: 22, height: 22), 1-2*turn)
            }
        }
        if flip < 0 {
            ctx.saveGState()
            let startScale = min(0.5, w*0.51/(bottom-top))
            let scale = startScale + (1-startScale)*spread + 0.012*wave
            let center = (top + bottom)/2
            ctx.translateBy(x: mid, y: (hinge - h*0.1)*(1-spread) + center*spread - 2*wave)
            ctx.rotate(by: -0.055*(1-spread))
            ctx.scaleBy(x: scale, y: -flip * scale)
            ctx.translateBy(x: -mid, y: -center)
            stationery(ctx, peek: peek)
            controls()
            ctx.restoreGState()
        }
    }
}
