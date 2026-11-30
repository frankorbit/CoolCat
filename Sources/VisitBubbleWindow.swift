import AppKit
import CoreGraphics

// MARK: - Bubble Content

struct VisitBubbleContent: Equatable {
    var header: String?
    var text: String
    var showReplyButton: Bool
    var showDismissButton: Bool
}

// MARK: - Bubble Window

/// 串门时跟在猫头顶上方的带话 / 回话气泡：不抢焦点，按钮首次点击即生效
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
    enum HoveredButton { case none, reply, dismiss }

    static let shadowMargin: CGFloat = 6
    private static let maxTextWidth: CGFloat = 204
    private static let padX: CGFloat = 11
    private static let padY: CGFloat = 8
    private static let tailHeight: CGFloat = 7
    private static let tailHalfWidth: CGFloat = 6
    private static let cornerRadius: CGFloat = 11
    private static let dismissSize: CGFloat = 16
    private static let replyHeight: CGFloat = 20

    var onReply: (() -> Void)?
    var onDismiss: (() -> Void)?
    private(set) var isHovered = false
    private var hoveredButton: HoveredButton = .none

    private var content = VisitBubbleContent(header: nil, text: "", showReplyButton: false, showDismissButton: false)
    private var headerAttr: NSAttributedString?
    private var textAttr = NSAttributedString(string: "")
    private var headerRect: CGRect = .zero
    private var textRect: CGRect = .zero
    private var cardRect: CGRect = .zero
    private var replyRect: CGRect?
    private var dismissRect: CGRect?
    private var tailX: CGFloat = 60
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func updateTailX(_ x: CGFloat) {
        guard abs(x - tailX) > 0.5 else { return }
        tailX = x
        needsDisplay = true
    }

    func configure(content: VisitBubbleContent) -> CGSize {
        resetHover()
        self.content = content
        let m = Self.shadowMargin

        let headerFont = NSFont.systemFont(ofSize: 10, weight: .semibold)
        let headerColor = NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.35, alpha: 1)
        let bodyFont = NSFont.systemFont(ofSize: 12, weight: .medium)
        let bodyColor = NSColor(calibratedWhite: 0.97, alpha: 1)

        if let header = content.header, !header.isEmpty {
            headerAttr = NSAttributedString(string: header, attributes: [.font: headerFont, .foregroundColor: headerColor])
        } else {
            headerAttr = nil
        }
        textAttr = NSAttributedString(string: content.text, attributes: [.font: bodyFont, .foregroundColor: bodyColor])

        let dismissReserve: CGFloat = content.showDismissButton ? Self.dismissSize + 6 : 0
        let headerSize = headerAttr?.size() ?? .zero
        let textBounds = textAttr.boundingRect(
            with: CGSize(width: Self.maxTextWidth, height: 140),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let textW = ceil(textBounds.width)
        let textH = ceil(textBounds.height)

        let replyWidth: CGFloat = content.showReplyButton ? 44 : 0
        let firstLineW = headerAttr != nil ? headerSize.width + dismissReserve : textW + dismissReserve
        let bodyMinW = max(firstLineW, textW, replyWidth)
        let cardW = max(116, Self.padX * 2 + bodyMinW)

        var innerY = m + Self.padY
        if headerAttr != nil {
            headerRect = CGRect(x: m + Self.padX, y: innerY, width: headerSize.width, height: ceil(headerSize.height))
            innerY = headerRect.maxY + 3
        } else {
            headerRect = .zero
        }

        textRect = CGRect(x: m + Self.padX, y: innerY, width: textW, height: textH)
        innerY = textRect.maxY

        if content.showReplyButton {
            innerY += 6
            replyRect = CGRect(x: m + cardW - Self.padX - replyWidth, y: innerY, width: replyWidth, height: Self.replyHeight)
            innerY += Self.replyHeight
        } else {
            replyRect = nil
        }

        let cardH = (innerY + Self.padY) - m
        cardRect = CGRect(x: m, y: m, width: cardW, height: cardH)

        if content.showDismissButton {
            dismissRect = CGRect(
                x: cardRect.maxX - 7 - Self.dismissSize,
                y: cardRect.minY + 6,
                width: Self.dismissSize,
                height: Self.dismissSize
            )
        } else {
            dismissRect = nil
        }

        let totalSize = CGSize(width: cardW + m * 2, height: cardH + Self.tailHeight + m * 2)
        tailX = totalSize.width / 2
        needsDisplay = true
        return totalSize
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
        let pt = convert(event.locationInWindow, from: nil)
        if let dismissRect, dismissRect.insetBy(dx: -3, dy: -3).contains(pt) {
            onDismiss?()
        } else if let replyRect, replyRect.insetBy(dx: -3, dy: -3).contains(pt) {
            onReply?()
        }
    }

    private func updateHoverButton(at pt: CGPoint) {
        let next: HoveredButton
        if let dismissRect, dismissRect.insetBy(dx: -3, dy: -3).contains(pt) {
            next = .dismiss
        } else if let replyRect, replyRect.insetBy(dx: -3, dy: -3).contains(pt) {
            next = .reply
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
        guard let ctx = NSGraphicsContext.current?.cgContext, cardRect.width > 0 else { return }
        ctx.clear(bounds)

        let path = bubblePath()
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: NSColor(calibratedWhite: 0, alpha: 0.30).cgColor)
        ctx.setFillColor(NSColor(calibratedWhite: 0.11, alpha: 0.90).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.24).cgColor)
        ctx.setLineWidth(1)
        ctx.addPath(path)
        ctx.strokePath()
        ctx.restoreGState()

        if let headerAttr {
            headerAttr.draw(in: headerRect)
        }
        textAttr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

        if let replyRect {
            let hovered = hoveredButton == .reply
            let pill = CGPath(roundedRect: replyRect, cornerWidth: replyRect.height / 2, cornerHeight: replyRect.height / 2, transform: nil)
            ctx.saveGState()
            ctx.addPath(pill)
            ctx.setFillColor(NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.35, alpha: hovered ? 0.34 : 0.20).cgColor)
            ctx.fillPath()
            ctx.addPath(pill)
            ctx.setStrokeColor(NSColor(calibratedRed: 1.0, green: 0.82, blue: 0.35, alpha: hovered ? 0.78 : 0.48).cgColor)
            ctx.setLineWidth(0.9)
            ctx.strokePath()
            ctx.restoreGState()

            let label = NSAttributedString(
                string: "回话",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 10.5, weight: .semibold),
                    .foregroundColor: NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.50, alpha: 1)
                ]
            )
            let ls = label.size()
            label.draw(at: CGPoint(x: replyRect.midX - ls.width / 2, y: replyRect.midY - ls.height / 2))
        }

        if let dismissRect {
            let hovered = hoveredButton == .dismiss
            let circle = CGPath(ellipseIn: dismissRect, transform: nil)
            ctx.saveGState()
            ctx.addPath(circle)
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: hovered ? 0.24 : 0.10).cgColor)
            ctx.fillPath()
            ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: hovered ? 0.92 : 0.62).cgColor)
            ctx.setLineWidth(1.3)
            ctx.setLineCap(.round)
            let inset: CGFloat = 4.8
            ctx.move(to: CGPoint(x: dismissRect.minX + inset, y: dismissRect.minY + inset))
            ctx.addLine(to: CGPoint(x: dismissRect.maxX - inset, y: dismissRect.maxY - inset))
            ctx.move(to: CGPoint(x: dismissRect.maxX - inset, y: dismissRect.minY + inset))
            ctx.addLine(to: CGPoint(x: dismissRect.minX + inset, y: dismissRect.maxY - inset))
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    private func bubblePath() -> CGPath {
        let r = Self.cornerRadius
        let x0 = cardRect.minX
        let x1 = cardRect.maxX
        let y0 = cardRect.minY
        let y1 = cardRect.maxY
        let tx = min(max(tailX, x0 + r + Self.tailHalfWidth + 2), x1 - r - Self.tailHalfWidth - 2)
        let tipY = y1 + Self.tailHeight

        let p = CGMutablePath()
        p.move(to: CGPoint(x: x0 + r, y: y0))
        p.addLine(to: CGPoint(x: x1 - r, y: y0))
        p.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x1, y: y0 + r), radius: r)
        p.addLine(to: CGPoint(x: x1, y: y1 - r))
        p.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x1 - r, y: y1), radius: r)
        p.addLine(to: CGPoint(x: tx + Self.tailHalfWidth, y: y1))
        p.addLine(to: CGPoint(x: tx, y: tipY))
        p.addLine(to: CGPoint(x: tx - Self.tailHalfWidth, y: y1))
        p.addLine(to: CGPoint(x: x0 + r, y: y1))
        p.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x0, y: y1 - r), radius: r)
        p.addLine(to: CGPoint(x: x0, y: y0 + r))
        p.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x0 + r, y: y0), radius: r)
        p.closeSubpath()
        return p
    }
}
