import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: - Encoding

/// 带话里附的一张图：发出去前缩小、转成 JPEG、base64 塞进敲门消息；收到时先验尺寸再解码
enum VisitLetterImage {
    /// 发送时最长边（点数够在信封气泡和全屏信纸上看清，又不至于让一条消息太大）
    static let sendMaxPixel = 960
    /// 编码后 JPEG 最大字节数：超了就继续缩小、降质量
    static let maxJPEGBytes = 220 * 1024
    /// 收到的 base64 字符串最长多少（JPEG 上限的 4/3 再留点余量）；VisitMessage.drain 的单行上限要比它大
    static let maxEncodedLength = 320 * 1024
    /// 收到的图声明的像素尺寸上限：防止小文件解出超大位图（解压炸弹）
    private static let maxDecodedPixel = 4096
    /// 收到后解码成多大（显示用，原图再大也只解这么大）
    private static let displayMaxPixel = 1280

    /// 把一张图压成可以发出去的 base64；压不进上限返回 nil
    static func encode(_ image: NSImage) -> String? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        // 越来越小、越来越糊，直到塞得进去
        for (maxPixel, quality) in [(sendMaxPixel, 0.78), (sendMaxPixel, 0.6), (720, 0.6), (540, 0.5), (400, 0.45)] {
            guard let scaled = downscaled(cgImage, maxPixel: maxPixel),
                  let data = jpegData(scaled, quality: quality) else { continue }
            if data.count <= maxJPEGBytes { return data.base64EncodedString() }
        }
        return nil
    }

    /// 校验并解码同事发来的图：base64 太长、不是图片、声明的尺寸离谱都丢掉
    /// - Returns: 解码出来的原始字节（存进信箱，之后再看）
    static func validatedData(fromBase64 base64: String) -> Data? {
        guard base64.count <= maxEncodedLength,
              let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
              data.count <= maxJPEGBytes * 2,
              image(from: data) != nil else { return nil }
        return data
    }

    /// 从收到的字节里解出一张显示用的图（只认 JPEG / PNG，像素尺寸先过一遍上限）
    static func image(from data: Data) -> NSImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?,
              type == UTType.jpeg.identifier || type == UTType.png.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= maxDecodedPixel, height <= maxDecodedPixel else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: displayMaxPixel
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: cgImage, size: CGSize(width: cgImage.width, height: cgImage.height))
    }

    /// 在 maxSize 里等比缩放后的大小（不放大）
    static func fittedSize(_ size: CGSize, in maxSize: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let scale = min(1, maxSize.width / size.width, maxSize.height / size.height)
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    private static func downscaled(_ image: CGImage, maxPixel: Int) -> CGImage? {
        let longest = max(image.width, image.height)
        let scale = min(1, CGFloat(maxPixel) / CGFloat(max(1, longest)))
        let width = max(1, Int((CGFloat(image.width) * scale).rounded()))
        let height = max(1, Int((CGFloat(image.height) * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        // JPEG 没有透明：透明的地方垫白底（截图、贴纸常有透明边）
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }

    private static func jpegData(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        let type = UTType.jpeg.identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil) else { return nil }
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}

// MARK: - Viewer

/// 点带话里的图：放大看，可以另存一份
final class VisitImageViewer: NSObject, NSWindowDelegate {
    static let shared = VisitImageViewer()

    private var panel: NSPanel?
    private var image: NSImage?
    private var data: Data?
    private var sender = ""

    /// - Parameter data: 收到的原始字节（存储时原样写出去）
    func show(_ image: NSImage, data: Data?, from sender: String) {
        self.image = image
        self.data = data
        self.sender = sender
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let imageSize = VisitLetterImage.fittedSize(image.size, in: CGSize(width: visible.width * 0.7,
                                                                           height: visible.height * 0.7 - 44))
        let contentSize = CGSize(width: max(280, imageSize.width), height: imageSize.height + 44)

        let hostPanel = panel ?? makePanel()
        hostPanel.title = "「\(sender)」带来的图片"
        hostPanel.contentView = makeContent(size: contentSize, imageSize: imageSize)
        hostPanel.setContentSize(contentSize)
        hostPanel.setFrameOrigin(CGPoint(x: visible.midX - hostPanel.frame.width / 2,
                                         y: visible.midY - hostPanel.frame.height / 2))
        panel = hostPanel
        NSApp.activate(ignoringOtherApps: true)
        hostPanel.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        // 关掉就放手，图片不在内存里多留
        image = nil
        data = nil
        panel?.contentView = nil
    }

    private func makePanel() -> NSPanel {
        let created = NSPanel(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        created.level = .floating
        created.isReleasedWhenClosed = false
        created.hidesOnDeactivate = false
        created.delegate = self
        return created
    }

    private func makeContent(size: CGSize, imageSize: CGSize) -> NSView {
        let content = NSView(frame: CGRect(origin: .zero, size: size))
        let imageView = NSImageView(frame: CGRect(x: (size.width - imageSize.width) / 2, y: 44,
                                                  width: imageSize.width, height: imageSize.height))
        imageView.image = image
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.setAccessibilityLabel("「\(sender)」带来的图片")
        content.addSubview(imageView)

        let save = NSButton(title: "存储…", target: self, action: #selector(saveImage))
        save.bezelStyle = .rounded
        save.sizeToFit()
        save.frame.origin = CGPoint(x: size.width - save.frame.width - 12, y: 8)
        content.addSubview(save)
        return content
    }

    @objc private func saveImage() {
        guard let panel, let bytes = data ?? image.flatMap(Self.pngData) else { return }
        let savePanel = NSSavePanel()
        let isJPEG = data != nil
        savePanel.allowedContentTypes = [isJPEG ? .jpeg : .png]
        savePanel.nameFieldStringValue = "\(sender)的带话图片.\(isJPEG ? "jpg" : "png")"
        savePanel.beginSheetModal(for: panel) { response in
            guard response == .OK, let url = savePanel.url else { return }
            do {
                try bytes.write(to: url)
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = "图片没存上"
                alert.runModal()
            }
        }
    }

    private static func pngData(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
