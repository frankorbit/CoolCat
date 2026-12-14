import AppKit
import CoreGraphics

// MARK: - Bubble Content

enum VisitBubbleStyle: Equatable {
    /// 自动翻盖拆开的信封 + 向上探出的信纸气泡
    case openedLetter
    /// 客人猫叼着回信准备离开时的封口小信封卡片
    case sealedSending
}

struct VisitBubbleContent: Equatable {
    var header: String?
    var text: String
    var showReplyButton: Bool
    var showDismissButton: Bool
    var style: VisitBubbleStyle = .openedLetter
    /// 药丸按钮上的字（回话、开门……）
    var replyTitle = "回话"
    /// 带话附的图（画在信纸正文下面，点了放大看）
    var image: NSImage?
    var isTripReport = false
    var isChallenge = false
}

// MARK: - Bubble Window

/// 串门时跟在猫头顶上方的带话 / 回话信封气泡：不抢焦点，按钮首次点击即生效
final class VisitBubbleWindow: NSPanel {
    private let bubbleView = VisitBubbleView()
    private var currentContent: VisitBubbleContent?
    private var currentSize: CGSize = .zero
    private var lastOrigin: CGPoint?
    private var lastAlpha: CGFloat = -1

    var onReply: (() -> Void)? {
        get { bubbleView.onReply }
        set { bubbleView.onReply = newValue }
    }

    var onDismiss: (() -> Void)? {
        get { bubbleView.onDismiss }
        set { bubbleView.onDismiss = newValue }
    }

    /// 点了信纸上的图
    var onImageClick: (() -> Void)? {
        get { bubbleView.onImageClick }
        set { bubbleView.onImageClick = newValue }
    }

    /// 鼠标悬停在气泡上时暂停自动消失计时，方便看字和点回话
    var isHovered: Bool { bubbleView.isHovered }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        contentView = bubbleView
        applyWindowLevelAndBehavior()
    }

    func applyWindowLevelAndBehavior() {
        if CatSettings.shared.fullScreenOverlay {
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        } else {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    func update(content: VisitBubbleContent) {
        guard content != currentContent else { return }
        currentContent = content
        let size = bubbleView.configure(content: content)
        if size != currentSize {
            currentSize = size
            setContentSize(size)
        }
    }

    /// 更新信封拆封动画进度（0 = 刚合拢，1 = 完全展开）
    func setOpenProgress(_ progress: CGFloat) {
        bubbleView.updateOpenProgress(progress)
    }

    override func orderOut(_ sender: Any?) {
        bubbleView.resetHover()
        super.orderOut(sender)
    }

    /// 把气泡尾巴尖摆在 screenPoint（猫头 / 名字牌上方），不超出所在屏幕可见区域
    func place(aboveHead screenPoint: CGPoint, in screenBounds: CGRect, alpha: CGFloat) {
        guard alpha > 0.01, currentSize.width > 0, currentSize.height > 0 else {
            if isVisible { orderOut(nil) }
            lastAlpha = 0
            return
        }
        let margin: CGFloat = VisitBubbleView.shadowMargin
        let minX = screenBounds.minX + 8
        let maxX = max(minX, screenBounds.maxX - currentSize.width - 8)
        let minY = screenBounds.minY + 8
        let maxY = max(minY, screenBounds.maxY - currentSize.height - 8)

        let rawX = screenPoint.x - currentSize.width / 2
        let rawY = screenPoint.y - margin
        let origin = CGPoint(
            x: min(max(rawX, minX), maxX).rounded(),
            y: min(max(rawY, minY), maxY).rounded()
        )
        let tailX = min(max(screenPoint.x - origin.x, 22), currentSize.width - 22)
        bubbleView.updateTailX(tailX)

        if lastOrigin != origin {
            lastOrigin = origin
            setFrameOrigin(origin)
        }
        if abs(alpha - lastAlpha) > 0.01 {
            lastAlpha = alpha
            alphaValue = alpha
        }
        if !isVisible {
            orderFrontRegardless()
        }
    }
}

// MARK: - Bubble View

private final class VisitBubbleView: NSView {
    enum HoveredButton { case none, reply, dismiss, image }

    static let shadowMargin: CGFloat = 8
    private static let maxTextWidth: CGFloat = 204
    private static let padX: CGFloat = 11
    private static let padY: CGFloat = 8
    private static let paperInsetX: CGFloat = 5
    private static let flapHeight: CGFloat = 14
    private static let pocketHeight: CGFloat = 21
    private static let tailHeight: CGFloat = 7
    private static let tailHalfWidth: CGFloat = 6
    private static let cornerRadius: CGFloat = 10
    private static let dismissSize: CGFloat = 16
    private static let replyHeight: CGFloat = 20
    private static let sealedIconSize = CGSize(width: 22, height: 15)
    /// 信纸上的图最多多高（宽度跟正文一样最多 maxTextWidth）
    private static let maxImageHeight: CGFloat = 150

    // Warm stationery palette (legible on both light and dark desktops)
    private static let shadowColor = NSColor(calibratedRed: 38/255, green: 26/255, blue: 14/255, alpha: 0.28).cgColor
    private static let paperFill = NSColor(calibratedRed: 1.0, green: 251/255, blue: 242/255, alpha: 1).cgColor
    private static let paperBorder = NSColor(calibratedRed: 215/255, green: 196/255, blue: 163/255, alpha: 1).cgColor
    private static let backFlapFill = NSColor(calibratedRed: 239/255, green: 225/255, blue: 196/255, alpha: 1).cgColor
    private static let pocketFill = NSColor(calibratedRed: 244/255, green: 231/255, blue: 206/255, alpha: 1).cgColor
    private static let sealedFill = NSColor(calibratedRed: 246/255, green: 234/255, blue: 210/255, alpha: 1).cgColor
    private static let envelopeBorder = NSColor(calibratedRed: 199/255, green: 176/255, blue: 138/255, alpha: 1).cgColor
    private static let creaseColor = NSColor(calibratedRed: 204/255, green: 182/255, blue: 145/255, alpha: 0.9).cgColor
    private static let waxHeartColor = NSColor(calibratedRed: 224/255, green: 82/255, blue: 90/255, alpha: 1).cgColor
    private static let headerColor = NSColor(calibratedRed: 196/255, green: 77/255, blue: 66/255, alpha: 1)
    private static let bodyColor = NSColor(calibratedRed: 46/255, green: 38/255, blue: 32/255, alpha: 1)

    var onReply: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onImageClick: (() -> Void)?
    private(set) var isHovered = false
    private var hoveredButton: HoveredButton = .none

    private var content = VisitBubbleContent(header: nil, text: "", showReplyButton: false, showDismissButton: false)
    private var paperLetter: PaperLetter?
    private var reduceMotion = false
    private var openProgress: CGFloat = 1
    private var headerAttr: NSAttributedString?
    private var textAttr = NSAttributedString(string: "")
    private var headerRect: CGRect = .zero
    private var dividerY: CGFloat?
    private var textRect: CGRect = .zero
    private var paperRect: CGRect = .zero
    private var pocketRect: CGRect = .zero
    private var sealedCardRect: CGRect = .zero
    private var sealedIconRect: CGRect = .zero
    private var replyRect: CGRect?
    private var dismissRect: CGRect?
    private var imageRect: CGRect?
    private var tailX: CGFloat = 60
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func updateTailX(_ x: CGFloat) {
        guard paperLetter == nil, abs(x - tailX) > 0.5 else { return }
        tailX = x
        needsDisplay = true
    }

    func updateOpenProgress(_ progress: CGFloat) {
        let clamped = reduceMotion ? 1 : min(max(progress, 0), 1)
        guard clamped != openProgress else { return }
        openProgress = clamped
        if !canInteractWithPaper && hoveredButton != .none {
            hoveredButton = .none
            NSCursor.arrow.set()
        }
        needsDisplay = true
    }

    private var canInteractWithPaper: Bool {
        content.style == .openedLetter && openProgress >= (paperLetter == nil ? 0.85 : 0.94)
    }

    func configure(content: VisitBubbleContent) -> CGSize {
        resetHover()
        self.content = content
        paperLetter = nil
        reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let m = Self.shadowMargin

        let headerFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
        let bodyFont = NSFont.systemFont(ofSize: 12, weight: .medium)

        if let header = content.header, !header.isEmpty {
            headerAttr = NSAttributedString(string: header, attributes: [.font: headerFont, .foregroundColor: Self.headerColor])
        } else {
            headerAttr = nil
        }
        textAttr = NSAttributedString(string: content.text, attributes: [.font: bodyFont, .foregroundColor: Self.bodyColor])

        let headerSize = headerAttr?.size() ?? .zero
        let textBounds = textAttr.boundingRect(
            with: CGSize(width: Self.maxTextWidth, height: 160),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let textW = ceil(textBounds.width)
        let textH = ceil(textBounds.height)
        let imageSize = content.style == .openedLetter
            ? content.image.map { VisitLetterImage.fittedSize($0.size, in: CGSize(width: Self.maxTextWidth,
                                                                                  height: Self.maxImageHeight)) }
            : nil

        switch content.style {
        case .openedLetter:
            openProgress = reduceMotion ? 1 : 0
            sealedCardRect = .zero
            sealedIconRect = .zero

            let dismissReserve: CGFloat = content.showDismissButton ? Self.dismissSize + 6 : 0
            // 药丸跟着字宽走：「回话」两个字 44 点，「开门看信」这种四个字的要更宽
            let replyLabelWidth = ceil(Self.replyLabel(content.replyTitle).size().width)
            let replyWidth: CGFloat = content.showReplyButton ? max(44, replyLabelWidth + 18) : 0
            if let paper = PaperLetter(content, imageSize: imageSize, replyWidth: replyWidth) {
                paperLetter = paper
                dismissRect = paper.dismiss
                replyRect = paper.reply
                imageRect = paper.image
                needsDisplay = true
                return paper.size
            }
            let firstLineW = headerAttr != nil ? headerSize.width + dismissReserve : textW + dismissReserve
            let bodyMinW = max(firstLineW, textW, replyWidth, imageSize?.width ?? 0)
            let paperW = max(124, Self.padX * 2 + bodyMinW)
            let envelopeW = paperW + Self.paperInsetX * 2

            let paperTopY = m + Self.flapHeight
            var innerY = paperTopY + Self.padY
            if headerAttr != nil {
                headerRect = CGRect(x: m + Self.paperInsetX + Self.padX, y: innerY,
                                    width: headerSize.width, height: ceil(headerSize.height))
                dividerY = headerRect.maxY + 3.5
                innerY = headerRect.maxY + 7
            } else {
                headerRect = .zero
                dividerY = nil
            }

            textRect = CGRect(x: m + Self.paperInsetX + Self.padX, y: innerY, width: textW, height: textH)
            innerY = textRect.maxY

            if let imageSize {
                innerY += 6
                // 图在信纸里居中
                imageRect = CGRect(x: m + Self.paperInsetX + (paperW - imageSize.width) / 2, y: innerY,
                                   width: imageSize.width, height: imageSize.height)
                innerY += imageSize.height
            } else {
                imageRect = nil
            }

            if content.showReplyButton {
                innerY += 6
                replyRect = CGRect(x: m + Self.paperInsetX + paperW - Self.padX - replyWidth,
                                   y: innerY, width: replyWidth, height: Self.replyHeight)
                innerY += Self.replyHeight
            } else {
                replyRect = nil
            }

            let paperH = (innerY + Self.padY) - paperTopY
            paperRect = CGRect(x: m + Self.paperInsetX, y: paperTopY, width: paperW, height: paperH)
            pocketRect = CGRect(x: m, y: paperRect.maxY, width: envelopeW, height: Self.pocketHeight)

            if content.showDismissButton {
                dismissRect = CGRect(
                    x: paperRect.maxX - 7 - Self.dismissSize,
                    y: paperRect.minY + 6,
                    width: Self.dismissSize,
                    height: Self.dismissSize
                )
            } else {
                dismissRect = nil
            }

            let totalSize = CGSize(width: envelopeW + m * 2,
                                   height: pocketRect.maxY + Self.tailHeight + m)
            tailX = totalSize.width / 2
            needsDisplay = true
            return totalSize

        case .sealedSending:
            openProgress = 1
            paperRect = .zero
            pocketRect = .zero
            dividerY = nil
            replyRect = nil
            dismissRect = nil
            imageRect = nil

            let iconSpace = Self.sealedIconSize.width + 9
            let contentW = max(headerSize.width, textW)
            let cardW = max(144, Self.padX * 2 + iconSpace + contentW)
            let contentX = m + Self.padX + iconSpace

            var innerY = m + Self.padY
            if headerAttr != nil {
                headerRect = CGRect(x: contentX, y: innerY, width: headerSize.width, height: ceil(headerSize.height))
                innerY = headerRect.maxY + 3
            } else {
                headerRect = .zero
            }
            textRect = CGRect(x: contentX, y: innerY, width: textW, height: textH)
            innerY = textRect.maxY

            let cardH = max(36, (innerY + Self.padY) - m)
            sealedCardRect = CGRect(x: m, y: m, width: cardW, height: cardH)
            sealedIconRect = CGRect(
                x: m + Self.padX,
                y: sealedCardRect.midY - Self.sealedIconSize.height / 2,
                width: Self.sealedIconSize.width,
                height: Self.sealedIconSize.height
            )

            let totalSize = CGSize(width: cardW + m * 2,
                                   height: sealedCardRect.maxY + Self.tailHeight + m)
            tailX = totalSize.width / 2
            needsDisplay = true
            return totalSize
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingAreaRef { removeTrackingArea(existing) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateHoverButton(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        isHovered = true
        updateHoverButton(at: convert(event.locationInWindow, from: nil))
    }

    func resetHover() {
        isHovered = false
        if hoveredButton != .none {
            hoveredButton = .none
            NSCursor.arrow.set()
            needsDisplay = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        resetHover()
    }

    override func mouseDown(with event: NSEvent) {
        updateHoverButton(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        guard canInteractWithPaper else { return }
        let pt = convert(event.locationInWindow, from: nil)
        if let dismissRect, dismissRect.insetBy(dx: -3, dy: -3).contains(pt) {
            onDismiss?()
        } else if let replyRect, replyRect.insetBy(dx: -3, dy: -3).contains(pt) {
            onReply?()
        } else if let imageRect, imageRect.contains(pt) {
            onImageClick?()
        }
    }

    private func updateHoverButton(at pt: CGPoint) {
        let next: HoveredButton
        if canInteractWithPaper, let dismissRect, dismissRect.insetBy(dx: -3, dy: -3).contains(pt) {
            next = .dismiss
        } else if canInteractWithPaper, let replyRect, replyRect.insetBy(dx: -3, dy: -3).contains(pt) {
            next = .reply
        } else if canInteractWithPaper, onImageClick != nil, let imageRect, imageRect.contains(pt) {
            next = .image
        } else {
            next = .none
        }
        if next != hoveredButton {
            hoveredButton = next
            if next == .none {
                NSCursor.arrow.set()
            } else {
                NSCursor.pointingHand.set()
            }
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        switch content.style {
        case .openedLetter:
            if let paperLetter {
                paperLetter.draw(in: ctx, progress: openProgress) {
                    if let imageRect, let image = content.image { drawLetterImage(image, in: ctx, rect: imageRect) }
                    if let replyRect { drawReplyButton(in: ctx, rect: replyRect) }
                    if let dismissRect { drawDismissButton(in: ctx, rect: dismissRect) }
                }
            } else {
                drawOpenedLetter(in: ctx)
            }
        case .sealedSending:
            drawSealedSending(in: ctx)
        }
    }

    // MARK: - Opened Letter Style

    private func drawOpenedLetter(in ctx: CGContext) {
        guard pocketRect.width > 0 else { return }

        let flapRaw = min(1, max(0, openProgress / 0.45))
        let flapT = Self.easeOutCubic(flapRaw)
        let slideRaw = min(1, max(0, (openProgress - 0.20) / 0.80))
        let slideT = Self.easeOutCubic(slideRaw)

        let backTopY = pocketRect.minY - (pocketRect.minY - paperRect.minY) * slideT
        let envelopeBackRect = CGRect(
            x: pocketRect.minX,
            y: backTopY,
            width: pocketRect.width,
            height: pocketRect.maxY - backTopY
        )

        let tipY: CGFloat
        if flapT < 0.5 {
            let downFraction = 1 - flapT * 2
            tipY = backTopY + (Self.pocketHeight * 0.68) * downFraction
        } else {
            let upFraction = (flapT - 0.5) * 2
            tipY = backTopY - Self.flapHeight * upFraction
        }

        // 1. Unified shadow silhouette for the envelope (back + upward flap if open + pocket with pointer tail)
        let shadowPath = CGMutablePath()
        shadowPath.addPath(bottomTailCardPath(in: pocketRect, topRounded: false))
        if slideT > 0.01 {
            shadowPath.addRoundedRect(in: envelopeBackRect, cornerWidth: 4, cornerHeight: 4)
        }
        if flapT >= 0.5 {
            shadowPath.addPath(flapPath(leftX: pocketRect.minX, rightX: pocketRect.maxX, hingeY: backTopY, tipY: tipY))
        }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2.5), blur: 6, color: Self.shadowColor)
        ctx.setFillColor(Self.pocketFill)
        ctx.addPath(shadowPath)
        ctx.fillPath()
        ctx.restoreGState()

        // Envelope back wall + opened top flap (behind the emerging letter paper)
        if slideT > 0.01 {
            let backPath = CGPath(roundedRect: envelopeBackRect, cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.saveGState()
            ctx.setFillColor(Self.backFlapFill)
            ctx.addPath(backPath)
            ctx.fillPath()
            ctx.setStrokeColor(Self.envelopeBorder)
            ctx.setLineWidth(1)
            ctx.addPath(backPath)
            ctx.strokePath()
            ctx.restoreGState()
        }
        if flapT >= 0.5 {
            let openFlap = flapPath(leftX: pocketRect.minX, rightX: pocketRect.maxX, hingeY: backTopY, tipY: tipY)
            ctx.saveGState()
            ctx.setFillColor(Self.backFlapFill)
            ctx.addPath(openFlap)
            ctx.fillPath()
            ctx.setStrokeColor(Self.envelopeBorder)
            ctx.setLineWidth(1)
            ctx.setLineJoin(.round)
            ctx.addPath(openFlap)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 2. Emerging cream letter paper (clipped at pocket mouth so it slides out from inside)
        if slideT > 0.01 {
            let offsetY = paperRect.height * 0.72 * (1 - slideT)
            let paperAlpha = min(1, slideT * 1.8)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: pocketRect.minY + 4))
            ctx.setAlpha(paperAlpha)
            ctx.translateBy(x: 0, y: offsetY)

            let paperDrawRect = CGRect(x: paperRect.minX, y: paperRect.minY,
                                       width: paperRect.width, height: paperRect.height + 6)
            let paperPath = CGPath(roundedRect: paperDrawRect, cornerWidth: 6, cornerHeight: 6, transform: nil)
            ctx.setFillColor(Self.paperFill)
            ctx.addPath(paperPath)
            ctx.fillPath()
            ctx.setStrokeColor(Self.paperBorder)
            ctx.setLineWidth(1)
            ctx.addPath(paperPath)
            ctx.strokePath()

            if let headerAttr {
                headerAttr.draw(in: headerRect)
            }
            if let dividerY {
                ctx.saveGState()
                ctx.setStrokeColor(Self.paperBorder)
                ctx.setAlpha(paperAlpha * 0.55)
                ctx.setLineWidth(0.75)
                ctx.move(to: CGPoint(x: paperRect.minX + Self.padX, y: dividerY))
                ctx.addLine(to: CGPoint(x: paperRect.maxX - Self.padX, y: dividerY))
                ctx.strokePath()
                ctx.restoreGState()
            }
            textAttr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

            if let imageRect, let image = content.image {
                drawLetterImage(image, in: ctx, rect: imageRect)
            }

            if let replyRect {
                drawReplyButton(in: ctx, rect: replyRect)
            }
            if let dismissRect {
                drawDismissButton(in: ctx, rect: dismissRect)
            }
            ctx.restoreGState()
        }

        // 3. Front envelope pocket + bottom tail + V-fold creases + centered red heart seal
        let pocketPath = bottomTailCardPath(in: pocketRect, topRounded: false)
        ctx.saveGState()
        ctx.setFillColor(Self.pocketFill)
        ctx.addPath(pocketPath)
        ctx.fillPath()

        ctx.saveGState()
        ctx.addPath(pocketPath)
        ctx.clip()
        ctx.setStrokeColor(Self.creaseColor)
        ctx.setLineWidth(0.85)
        ctx.move(to: CGPoint(x: pocketRect.minX + 4, y: pocketRect.maxY - 2))
        ctx.addLine(to: CGPoint(x: pocketRect.midX, y: pocketRect.minY + 7))
        ctx.addLine(to: CGPoint(x: pocketRect.maxX - 4, y: pocketRect.maxY - 2))
        ctx.strokePath()
        ctx.restoreGState()

        ctx.setStrokeColor(Self.envelopeBorder)
        ctx.setLineWidth(1)
        ctx.addPath(pocketPath)
        ctx.strokePath()
        ctx.restoreGState()

        let sealY = flapT < 0.5 ? max(pocketRect.minY + 7, tipY) : pocketRect.minY + 9
        if flapT >= 0.5 {
            drawHeartSeal(in: ctx, center: CGPoint(x: pocketRect.midX, y: sealY), scale: 1.0)
        }

        // 4. Closed flap in front of the pocket before it flips open
        if flapT < 0.5 {
            let closedFlap = flapPath(leftX: pocketRect.minX, rightX: pocketRect.maxX, hingeY: backTopY, tipY: tipY)
            ctx.saveGState()
            ctx.setFillColor(Self.backFlapFill)
            ctx.addPath(closedFlap)
            ctx.fillPath()
            ctx.setStrokeColor(Self.envelopeBorder)
            ctx.setLineWidth(1)
            ctx.setLineJoin(.round)
            ctx.addPath(closedFlap)
            ctx.strokePath()
            ctx.restoreGState()
            drawHeartSeal(in: ctx, center: CGPoint(x: pocketRect.midX, y: sealY), scale: 1.0)
        }
    }

    // MARK: - Sealed Sending Style

    private func drawSealedSending(in ctx: CGContext) {
        guard sealedCardRect.width > 0 else { return }
        let path = bottomTailCardPath(in: sealedCardRect, topRounded: true)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2.5), blur: 6, color: Self.shadowColor)
        ctx.setFillColor(Self.sealedFill)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(Self.envelopeBorder)
        ctx.setLineWidth(1)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        if let letter = PaperArt.asset("closed") {
            PaperArt.draw(letter, in: sealedIconRect)
        } else {
            drawMiniSealedEnvelope(in: ctx, rect: sealedIconRect)
        }

        if let headerAttr {
            headerAttr.draw(in: headerRect)
        }
        textAttr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    // MARK: - Controls & Motifs

    private func drawReplyButton(in ctx: CGContext, rect: CGRect) {
        let hovered = hoveredButton == .reply
        let pill = CGPath(roundedRect: rect, cornerWidth: rect.height / 2, cornerHeight: rect.height / 2, transform: nil)
        ctx.saveGState()
        ctx.addPath(pill)
        ctx.setFillColor(NSColor(calibratedRed: 224/255, green: 82/255, blue: 90/255, alpha: hovered ? 0.26 : 0.14).cgColor)
        ctx.fillPath()
        ctx.addPath(pill)
        ctx.setStrokeColor(NSColor(calibratedRed: 224/255, green: 82/255, blue: 90/255, alpha: hovered ? 0.80 : 0.48).cgColor)
        ctx.setLineWidth(0.9)
        ctx.strokePath()
        ctx.restoreGState()

        let label = Self.replyLabel(content.replyTitle)
        let ls = label.size()
        label.draw(at: CGPoint(x: rect.midX - ls.width / 2, y: rect.midY - ls.height / 2))
    }

    /// 信纸上的图：圆角、细边，悬停时边框加深提示能点
    private func drawLetterImage(_ image: NSImage, in ctx: CGContext, rect: CGRect) {
        let clip = CGPath(roundedRect: rect, cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.clip()
        // 视图是翻转坐标：NSImage 按 respectFlipped 画才不会上下颠倒
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.addPath(clip)
        ctx.setStrokeColor(hoveredButton == .image ? Self.envelopeBorder : Self.paperBorder)
        ctx.setLineWidth(hoveredButton == .image ? 1.5 : 1)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func replyLabel(_ title: String) -> NSAttributedString {
        NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor(calibratedRed: 184/255, green: 56/255, blue: 64/255, alpha: 1)
        ])
    }

    private func drawDismissButton(in ctx: CGContext, rect: CGRect) {
        let hovered = hoveredButton == .dismiss
        let circle = CGPath(ellipseIn: rect, transform: nil)
        ctx.saveGState()
        ctx.addPath(circle)
        if paperLetter != nil {
            ctx.setFillColor(NSColor(srgbRed: 0.92, green: 0.67, blue: 0.38, alpha: hovered ? 0.46 : 0.22).cgColor)
            ctx.setStrokeColor(NSColor(srgbRed: 0.75, green: 0.49, blue: 0.28, alpha: 0.45).cgColor)
            ctx.setLineWidth(0.45)
            ctx.drawPath(using: .fillStroke)
            ctx.setStrokeColor(NSColor(srgbRed: 0.55, green: 0.34, blue: 0.20, alpha: 1).cgColor)
        } else {
            ctx.setFillColor(NSColor(calibratedRed: 46/255, green: 38/255, blue: 32/255, alpha: hovered ? 0.18 : 0.08).cgColor)
            ctx.fillPath()
            ctx.setStrokeColor(hovered
                ? NSColor(calibratedRed: 46/255, green: 38/255, blue: 32/255, alpha: 1).cgColor
                : NSColor(calibratedRed: 110/255, green: 94/255, blue: 79/255, alpha: 0.9).cgColor)
        }
        ctx.setLineWidth(paperLetter == nil ? 1.3 : 1.8)
        ctx.setLineCap(.round)
        let inset: CGFloat = 4.8
        ctx.move(to: CGPoint(x: rect.minX + inset, y: rect.minY + inset))
        ctx.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.maxY - inset))
        ctx.move(to: CGPoint(x: rect.maxX - inset, y: rect.minY + inset))
        ctx.addLine(to: CGPoint(x: rect.minX + inset, y: rect.maxY - inset))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawMiniSealedEnvelope(in ctx: CGContext, rect: CGRect) {
        let body = CGPath(roundedRect: rect, cornerWidth: 2, cornerHeight: 2, transform: nil)
        ctx.saveGState()
        ctx.setFillColor(Self.paperFill)
        ctx.addPath(body)
        ctx.fillPath()
        ctx.setStrokeColor(Self.envelopeBorder)
        ctx.setLineWidth(1)
        ctx.addPath(body)
        ctx.strokePath()

        ctx.setStrokeColor(Self.creaseColor)
        ctx.setLineWidth(0.9)
        ctx.move(to: CGPoint(x: rect.minX + 1.2, y: rect.minY + 1.2))
        ctx.addLine(to: CGPoint(x: rect.midX, y: rect.midY + 1.5))
        ctx.addLine(to: CGPoint(x: rect.maxX - 1.2, y: rect.minY + 1.2))
        ctx.strokePath()
        ctx.restoreGState()

        drawHeartSeal(in: ctx, center: CGPoint(x: rect.midX, y: rect.midY + 1), scale: 0.72)
    }

    private func drawHeartSeal(in ctx: CGContext, center: CGPoint, scale: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: scale, y: scale)
        let heart = CGMutablePath()
        heart.move(to: CGPoint(x: 0, y: 3.4))
        heart.addCurve(to: CGPoint(x: -3.8, y: -1.1),
                       control1: CGPoint(x: -2.4, y: 2.1),
                       control2: CGPoint(x: -4.4, y: 0.7))
        heart.addArc(center: CGPoint(x: -1.9, y: -1.7), radius: 1.9, startAngle: .pi, endAngle: 0, clockwise: false)
        heart.addArc(center: CGPoint(x: 1.9, y: -1.7), radius: 1.9, startAngle: .pi, endAngle: 0, clockwise: false)
        heart.addCurve(to: CGPoint(x: 0, y: 3.4),
                       control1: CGPoint(x: 4.4, y: 0.7),
                       control2: CGPoint(x: 2.4, y: 2.1))
        ctx.setFillColor(Self.waxHeartColor)
        ctx.addPath(heart)
        ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: - Paths & Easing

    private func flapPath(leftX: CGFloat, rightX: CGFloat, hingeY: CGFloat, tipY: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: leftX, y: hingeY))
        p.addLine(to: CGPoint(x: (leftX + rightX) / 2, y: tipY))
        p.addLine(to: CGPoint(x: rightX, y: hingeY))
        p.closeSubpath()
        return p
    }

    private func bottomTailCardPath(in rect: CGRect, topRounded: Bool) -> CGPath {
        let r = Self.cornerRadius
        let x0 = rect.minX
        let x1 = rect.maxX
        let y0 = rect.minY
        let y1 = rect.maxY
        let tx = min(max(tailX, x0 + r + Self.tailHalfWidth + 2), x1 - r - Self.tailHalfWidth - 2)
        let tipY = y1 + Self.tailHeight

        let p = CGMutablePath()
        if topRounded {
            p.move(to: CGPoint(x: x0 + r, y: y0))
            p.addLine(to: CGPoint(x: x1 - r, y: y0))
            p.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x1, y: y0 + r), radius: r)
        } else {
            p.move(to: CGPoint(x: x0, y: y0))
            p.addLine(to: CGPoint(x: x1, y: y0))
        }
        p.addLine(to: CGPoint(x: x1, y: y1 - r))
        p.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x1 - r, y: y1), radius: r)
        p.addLine(to: CGPoint(x: tx + Self.tailHalfWidth, y: y1))
        p.addLine(to: CGPoint(x: tx, y: tipY))
        p.addLine(to: CGPoint(x: tx - Self.tailHalfWidth, y: y1))
        p.addLine(to: CGPoint(x: x0 + r, y: y1))
        p.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x0, y: y1 - r), radius: r)
        if topRounded {
            p.addLine(to: CGPoint(x: x0, y: y0 + r))
            p.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x0 + r, y: y0), radius: r)
        } else {
            p.addLine(to: CGPoint(x: x0, y: y0))
        }
        p.closeSubpath()
        return p
    }

    private static func easeOutCubic(_ t: CGFloat) -> CGFloat {
        let u = 1 - min(max(t, 0), 1)
        return 1 - u * u * u
    }
}
