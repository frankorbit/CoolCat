import AppKit

// tests/windows-core 的 Swift 那一半（串门带话的三种窗口）：按 visit-scenarios.txt 把真的
// VisitBubbleWindow 内容视图 / VisitNoteView / VisitUrgentView 离屏 cacheDisplay 成 2 倍 PNG，
// C++ 那边用 VisitBubbleArt / VisitNoteArt / VisitUrgentArt 画同样的场景，两边逐像素比。
// 视图都放进真窗口（不显示）再用 cacheDisplay 画（而不是自己建 CGContext）：这样基础变换带着 2 倍、阴影的偏移和模糊
// 按点算，而且偏移的方向和 app 里一样（窗口外单独的视图画出来阴影是朝上的）。

/// 信纸上附的图：自己画一张（天空渐变 + 太阳 + 草地 + 一行格子），存成 PNG 给两边用
func makeVisitLetterImage(at url: URL) throws -> NSImage {
    let width = 240, height = 160
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw NSError(domain: "golden", code: 3)
    }
    let space = CGColorSpaceCreateDeviceRGB()
    let sky = CGGradient(colorsSpace: space, colors: [
        CGColor(red: 0.35, green: 0.62, blue: 0.92, alpha: 1), CGColor(red: 0.85, green: 0.93, blue: 1, alpha: 1)
    ] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: CGFloat(height)), end: CGPoint(x: 0, y: 40), options: [])
    ctx.setFillColor(CGColor(red: 1, green: 0.82, blue: 0.3, alpha: 1))
    ctx.fillEllipse(in: CGRect(x: 160, y: 96, width: 44, height: 44))
    ctx.setFillColor(CGColor(red: 0.36, green: 0.66, blue: 0.32, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: 44))
    for i in 0..<6 {
        ctx.setFillColor(CGColor(red: 0.85, green: 0.3 + 0.1 * CGFloat(i), blue: 0.35, alpha: 1))
        ctx.fill(CGRect(x: 16 + i * 36, y: 12, width: 24, height: 20))
    }
    guard let image = ctx.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw NSError(domain: "golden", code: 4)
    }
    try png.write(to: url)
    // 和收到的图一样：从 PNG 字节解出来（1 像素 = 1 点）
    guard let decoded = VisitLetterImage.image(from: png) else { throw NSError(domain: "golden", code: 5) }
    return decoded
}

/// 视图离屏画成 2 倍 PNG
func cacheVisitView(_ view: NSView, to url: URL) throws {
    let size = view.bounds.size
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                                     pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                     bitsPerPixel: 0) else { throw NSError(domain: "golden", code: 6) }
    rep.size = size
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let png = rep.representation(using: .png, properties: [:]) else { throw NSError(domain: "golden", code: 7) }
    try png.write(to: url)
}

/// 在视图坐标（y 向下）的 point 处发一个鼠标移动事件
func hoverVisitView(_ view: NSView, at value: String) {
    let parts = value.split(separator: ",").compactMap { Double($0) }
    guard parts.count == 2, let window = view.window else { return }
    let inWindow = view.convert(CGPoint(x: parts[0], y: parts[1]), to: nil)
    guard let event = NSEvent.mouseEvent(with: .mouseMoved, location: inWindow, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                         clickCount: 0, pressure: 0) else { return }
    view.mouseMoved(with: event)
}

func renderVisitScenes(_ path: String, into dir: URL) throws {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let letterImage = try makeVisitLetterImage(at: dir.appendingPathComponent("letter.png"))
    var count = 0
    for (name, pairs) in try scenarios(path) {
        let values = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        let text = (values["text"] ?? "").replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "|", with: "\n")
        let sender = values["sender"] ?? "阿橘"
        let url = dir.appendingPathComponent("\(name).png")
        switch values["kind"] {
        case "bubble":
            let window = VisitBubbleWindow()
            var content = VisitBubbleContent(
                header: values["header"]?.replacingOccurrences(of: "_", with: " "), text: text,
                showReplyButton: values["reply"] == "1", showDismissButton: values["dismiss"] == "1"
            )
            if values["style"] == "sealed" { content.style = .sealedSending }
            if let title = values["replyTitle"] { content.replyTitle = title }
            if values["image"] == "1" {
                content.image = letterImage
                window.onImageClick = {}
            }
            window.update(content: content)
            window.setOpenProgress(CGFloat(Double(values["progress"] ?? "1") ?? 1))
            guard let view = window.contentView else { continue }
            if let hover = values["hover"] { hoverVisitView(view, at: hover) }
            try cacheVisitView(view, to: url)
        case "note":
            // 放进真窗口里画（和 app 一样）：窗口里的翻转视图，阴影的偏移才是往下的
            let overlay = VisitNoteOverlay(sender: sender, text: text, canReply: values["reply"] != "0",
                                           image: values["image"] == "1" ? letterImage : nil)
            overlay.setContentSize(NSSize(width: 1440, height: 900))
            guard let view = overlay.contentView else { continue }
            try cacheVisitView(view, to: url)
        case "urgent":
            let overlay = VisitUrgentOverlay(sender: sender, text: text, canReply: values["reply"] != "0")
            overlay.setContentSize(NSSize(width: 1440, height: 900))
            guard let view = overlay.contentView else { continue }
            overlay.step(age: Double(values["age"] ?? "3") ?? 3)
            if let hover = values["hover"] {
                // 小叉的位置在画的时候才算出来：先画一遍再悬停
                try cacheVisitView(view, to: url)
                hoverVisitView(view, at: hover)
            }
            try cacheVisitView(view, to: url)
        default:
            print("未知的 kind：\(values["kind"] ?? "")")
            exit(2)
        }
        count += 1
    }
    print("Swift 画了 \(count) 个串门带话场景")
}
