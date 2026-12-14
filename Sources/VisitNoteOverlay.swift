import AppKit

// MARK: - Note Overlay Window

/// 同事的猫带话来了：整块屏幕铺开一张大信纸（设置里「带话占满屏幕」，默认开）。
/// 不抢焦点：你照样能接着打字，打字就算看到了；点任意处 =「知道了」，点「回话」写一句让它带回去
final class VisitNoteOverlay: NSPanel {
    private let noteView = VisitNoteView()

    /// 点了「知道了」或者点了信纸外面
    var onAcknowledge: (() -> Void)? {
        get { noteView.onAcknowledge }
        set { noteView.onAcknowledge = newValue }
    }

    /// 点了「回话」
    var onReply: (() -> Void)? {
        get { noteView.onReply }
        set { noteView.onReply = newValue }
    }

    /// 点了信纸上的图（放大看）
    var onImageClick: (() -> Void)? {
        get { noteView.onImageClick }
        set { noteView.onImageClick = newValue }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(sender: String, text: String, canReply: Bool, image: NSImage? = nil) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        noteView.sender = sender
        noteView.text = text
        noteView.canReply = canReply
        noteView.image = image
        contentView = noteView
        applyWindowLevelAndBehavior()
        setAccessibilityLabel("「\(sender)」给你带话")
    }

    /// 和客人猫同一层（全屏应用上也盖得住）；客人猫随后再提到它上面，坐在信纸前
    func applyWindowLevelAndBehavior() {
        if CatSettings.shared.fullScreenOverlay {
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        } else {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    /// 铺满这块屏幕（连菜单栏一起），淡入
    func present(on screen: NSScreen) {
        setFrame(screen.frame, display: true)
        alphaValue = 0
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            animator().alphaValue = 1
        }
        // VoiceOver 念出来：谁带的话、说了什么
        NSAccessibility.post(element: noteView, notification: .announcementRequested, userInfo: [
            .announcement: noteView.accessibilitySummary,
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    /// 淡出后收起。一开始收就让点击穿透（淡出那一下别吃掉你接着点编辑器的那一下）；
    /// 收尾闭包强引用自己，调用方马上放手也保证最后一定 orderOut，不会留一块盖住屏幕的窗口
    func dismiss() {
        noteView.onAcknowledge = nil
        noteView.onReply = nil
        noteView.onImageClick = nil
        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.25
            animator().alphaValue = 0
        }, completionHandler: {
            self.orderOut(nil)
        })
    }
}

// MARK: - Note View

/// 压暗的背景 + 正中一张米白信纸：谁的信、那句话（大字）、附的图、两个按钮
final class VisitNoteView: NSView {
    var sender = ""
    var text = ""
    var canReply = true
    var image: NSImage?
    var onAcknowledge: (() -> Void)?
    var onReply: (() -> Void)?
    var onImageClick: (() -> Void)?

    private var replyRect: CGRect = .zero
    private var okRect: CGRect = .zero
    private var imageRect: CGRect = .zero

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    // 不抢焦点的窗口里，第一下点击就要生效
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// VoiceOver 念的整段话
    var accessibilitySummary: String { "「\(sender)」给你带话：\(text)" + (image == nil ? "" : "，还附了一张图") }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }
    override func accessibilityLabel() -> String? { accessibilitySummary }

    /// 「回话」「知道了」在 VoiceOver 里是两个能按的按钮（画出来的，不是真 NSButton）
    override func accessibilityChildren() -> [Any]? {
        var buttons: [NoteButtonElement] = []
        if canReply, !replyRect.isEmpty {
            buttons.append(NoteButtonElement(label: "回话", frame: replyRect, in: self) { [weak self] in
                self?.onReply?()
            })
        }
        if !okRect.isEmpty {
            buttons.append(NoteButtonElement(label: "知道了", frame: okRect, in: self) { [weak self] in
                self?.onAcknowledge?()
            })
        }
        return buttons
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if canReply && replyRect.contains(point) {
            onReply?()
        } else if onImageClick != nil && imageRect.contains(point) {
            onImageClick?()
        } else {
            onAcknowledge?()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: 0.42).cgColor)
        ctx.fill(bounds)
        let layout = Self.layout(in: bounds, text: text, image: image)
        drawCard(in: ctx, layout: layout)
    }

    // MARK: Layout

    private struct Layout {
        let card: CGRect
        let headerFont: NSFont
        let bodyFont: NSFont
        let bodyHeight: CGFloat
        /// 图的大小（没附图是 nil）
        let imageSize: CGSize?
    }

    /// 图和上面那句话之间的空
    private static let imageGap: CGFloat = 24

    /// 信纸宽度随屏幕走，字号按字数挑：一句话最多 40 个字，短的写得更大
    private static func layout(in bounds: CGRect, text: String, image: NSImage?) -> Layout {
        let width = min(960, bounds.width * 0.72)
        let count = max(1, text.count)
        let bodySize: CGFloat = count <= 8 ? 76 : (count <= 16 ? 60 : (count <= 26 ? 48 : 38))
        let bodyFont = NSFont.systemFont(ofSize: bodySize, weight: .bold)
        let headerFont = NSFont.systemFont(ofSize: 24, weight: .semibold)
        let bodyHeight = bodyText(text, font: bodyFont).boundingRect(
            with: CGSize(width: width - 120, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        ).height
        // 图最多占屏幕高度的四成，宽度不超过正文
        let imageSize = image.map {
            VisitLetterImage.fittedSize($0.size, in: CGSize(width: width - 120, height: min(440, bounds.height * 0.4)))
        }
        let imageBlock = imageSize.map { $0.height + imageGap } ?? 0
        let height = 64 + 34 + 28 + ceil(bodyHeight) + imageBlock + 40 + 44 + 52
        let card = CGRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2 - bounds.height * 0.06,
                          width: width, height: height)
        return Layout(card: card, headerFont: headerFont, bodyFont: bodyFont, bodyHeight: ceil(bodyHeight),
                      imageSize: imageSize)
    }

    private static func bodyText(_ text: String, font: NSFont) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: NSColor(calibratedRed: 0.23, green: 0.16, blue: 0.10, alpha: 1),
            .paragraphStyle: style
        ])
    }

    private func drawCard(in ctx: CGContext, layout: Layout) {
        let card = layout.card
        let paper = CGPath(roundedRect: card, cornerWidth: 28, cornerHeight: 28, transform: nil)
        ctx.saveGState()
        let shadow = NSColor(calibratedWhite: 0, alpha: 0.35).cgColor
        ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 40, color: shadow)
        ctx.addPath(paper)
        ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.97, blue: 0.90, alpha: 1).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        // 信纸顶上一颗红心火漆，和叼着的信封一样
        drawCentered("❤️", font: .systemFont(ofSize: 34), top: card.minY + 20)
        let header = "✉️ 「\(sender)」给你带话来啦"
        drawCentered(header, font: layout.headerFont, top: card.minY + 64,
                     color: NSColor(calibratedRed: 0.48, green: 0.38, blue: 0.29, alpha: 1))
        let bodyRect = CGRect(x: card.minX + 60, y: card.minY + 64 + 34 + 28,
                              width: card.width - 120, height: layout.bodyHeight)
        Self.bodyText(text, font: layout.bodyFont).draw(with: bodyRect,
                                                        options: [.usesLineFragmentOrigin, .usesFontLeading])
        if let image, let size = layout.imageSize {
            imageRect = CGRect(x: card.midX - size.width / 2, y: bodyRect.maxY + Self.imageGap,
                               width: size.width, height: size.height)
            drawImage(image, in: ctx, rect: imageRect)
        } else {
            imageRect = .zero
        }
        drawButtons(in: ctx, card: card)
        drawCentered("点任意处或者继续打字，就算看到啦", font: .systemFont(ofSize: 13), top: card.maxY + 18,
                     color: NSColor(calibratedWhite: 1, alpha: 0.85))
    }

    private func drawImage(_ image: NSImage, in ctx: CGContext, rect: CGRect) {
        let clip = CGPath(roundedRect: rect, cornerWidth: 12, cornerHeight: 12, transform: nil)
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        // 翻转坐标里画 NSImage 要 respectFlipped，不然上下颠倒
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        ctx.restoreGState()
        ctx.addPath(clip)
        ctx.setStrokeColor(NSColor(calibratedRed: 0.84, green: 0.77, blue: 0.64, alpha: 1).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
    }

    private func drawButtons(in ctx: CGContext, card: CGRect) {
        let height: CGFloat = 44
        let width: CGFloat = 150
        let gap: CGFloat = 18
        let top = card.maxY - 40 - height
        let total = canReply ? width * 2 + gap : width
        let startX = card.midX - total / 2
        replyRect = canReply ? CGRect(x: startX, y: top, width: width, height: height) : .zero
        okRect = CGRect(x: startX + (canReply ? width + gap : 0), y: top, width: width, height: height)
        if canReply {
            drawPill(replyRect, title: "💬 回话", filled: false, in: ctx)
        }
        drawPill(okRect, title: "知道了", filled: true, in: ctx)
    }

    private func drawPill(_ rect: CGRect, title: String, filled: Bool, in ctx: CGContext) {
        let accent = NSColor(calibratedRed: 0.86, green: 0.36, blue: 0.30, alpha: 1)
        let radius = rect.height / 2
        let pill = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.addPath(pill)
        ctx.setFillColor((filled ? accent : NSColor.white).cgColor)
        ctx.fillPath()
        if !filled {
            ctx.addPath(pill)
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
        }
        let font = NSFont.systemFont(ofSize: 16, weight: .semibold)
        let color = filled ? NSColor.white : accent
        let label = PaperArt.attributed(string: title, attributes: [.font: font, .foregroundColor: color])
        let size = label.size()
        label.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    private func drawCentered(_ string: String, font: NSFont, top: CGFloat, color: NSColor = .black) {
        let label = PaperArt.attributed(string: string, attributes: [.font: font, .foregroundColor: color])
        let size = label.size()
        label.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: top))
    }
}

// MARK: - Accessibility

/// 信纸上画出来的按钮，给 VoiceOver 用：能读、能按
private final class NoteButtonElement: NSAccessibilityElement {
    private let press: () -> Void

    init(label: String, frame: CGRect, in view: NSView, press: @escaping () -> Void) {
        self.press = press
        super.init()
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
        setAccessibilityParent(view)
        setAccessibilityFrame(NSAccessibility.screenRect(fromView: view, rect: frame))
    }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }
}

// MARK: - Preview

/// 调试用（`--render-note-overlay <out.png>`）：不开窗口，把全屏带话画成一张图（按 1440×900 的屏幕）
enum VisitNoteOverlayPreview {
    static func render(to path: String) {
        let view = VisitNoteView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        view.sender = "阿橘"
        view.text = "中午一起吃饭吗？楼下新开了家面馆"
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        // 底下垫一层浅灰当作桌面，看得出压暗的效果
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor(calibratedWhite: 0.85, alpha: 1).setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        do {
            try png.write(to: URL(fileURLWithPath: path))
        } catch {
            print("写不出预览图：\(error.localizedDescription)")
        }
    }
}
