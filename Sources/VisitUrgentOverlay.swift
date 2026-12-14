import AppKit
import CoreGraphics

// MARK: - Urgent Barrage Overlay Window

/// 加急带话：在屏幕上陆续弹出大片加急气泡占满屏幕一大截，直到点「知道了（全部收起）」/「马上回话」或超时自动散去
final class VisitUrgentOverlay: NSPanel {
    private let urgentView = VisitUrgentView()

    var onAcknowledge: (() -> Void)? {
        get { urgentView.onAcknowledge }
        set { urgentView.onAcknowledge = newValue }
    }

    var onReply: (() -> Void)? {
        get { urgentView.onReply }
        set { urgentView.onReply = newValue }
    }

    var isControlHovered: Bool { urgentView.isControlHovered }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(sender: String, text: String, canReply: Bool) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        urgentView.sender = sender
        urgentView.text = text
        urgentView.canReply = canReply
        contentView = urgentView
        applyWindowLevelAndBehavior()
        setAccessibilityLabel("「\(sender)」发来加急带话")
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

    func present(on screen: NSScreen) {
        setFrame(screen.frame, display: true)
        alphaValue = 1
        orderFrontRegardless()
        NSAccessibility.post(element: urgentView, notification: .announcementRequested, userInfo: [
            .announcement: "「\(urgentView.sender)」发来加急带话：\(urgentView.text)",
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    func step(age: CFTimeInterval) {
        urgentView.update(age: age)
    }

    func dismiss() {
        urgentView.onAcknowledge = nil
        urgentView.onReply = nil
        ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            animator().alphaValue = 0
        }, completionHandler: {
            self.orderOut(nil)
        })
    }
}

// MARK: - Urgent View

final class VisitUrgentView: NSView {
    private enum HoveredControl: Equatable {
        case none, reply, acknowledge, bubbleDismiss(Int)
    }

    private struct Slot {
        let nx: CGFloat
        let ny: CGFloat
        let angleDeg: CGFloat
        let isHero: Bool
        let palette: Int
    }

    static let bubbleCount = 14
    private static let spawnInterval: CFTimeInterval = 0.18
    private static let popDuration: CFTimeInterval = 0.28

    private static let slots: [Slot] = [
        Slot(nx: 0.50, ny: 0.27, angleDeg: -1.5, isHero: true,  palette: 2),
        Slot(nx: 0.21, ny: 0.19, angleDeg:  4.0, isHero: false, palette: 0),
        Slot(nx: 0.79, ny: 0.20, angleDeg: -4.4, isHero: false, palette: 1),
        Slot(nx: 0.16, ny: 0.44, angleDeg: -3.2, isHero: false, palette: 1),
        Slot(nx: 0.84, ny: 0.42, angleDeg:  3.8, isHero: false, palette: 0),
        Slot(nx: 0.36, ny: 0.15, angleDeg:  2.4, isHero: false, palette: 1),
        Slot(nx: 0.65, ny: 0.16, angleDeg: -2.8, isHero: false, palette: 0),
        Slot(nx: 0.30, ny: 0.56, angleDeg:  4.5, isHero: false, palette: 0),
        Slot(nx: 0.70, ny: 0.55, angleDeg: -4.2, isHero: false, palette: 1),
        Slot(nx: 0.18, ny: 0.66, angleDeg:  2.6, isHero: false, palette: 1),
        Slot(nx: 0.81, ny: 0.65, angleDeg: -3.0, isHero: false, palette: 0),
        Slot(nx: 0.49, ny: 0.63, angleDeg:  1.8, isHero: false, palette: 1),
        Slot(nx: 0.34, ny: 0.37, angleDeg: -3.5, isHero: false, palette: 0),
        Slot(nx: 0.52, ny: 0.43, angleDeg:  0.8, isHero: true,  palette: 2)
    ]

    var sender = ""
    var text = ""
    var canReply = true
    var onAcknowledge: (() -> Void)?
    var onReply: (() -> Void)?
    private(set) var isControlHovered = false

    private var age: CFTimeInterval = 0
    private var barRect: CGRect = .zero
    private var replyRect: CGRect = .zero
    private var ackRect: CGRect = .zero
    private var dismissHits: [(index: Int, rect: CGRect)] = []
    private var hovered: HoveredControl = .none
    private var trackingAreaRef: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(age: CFTimeInterval) {
        self.age = age
        needsDisplay = true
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
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        isControlHovered = false
        if hovered != .none {
            hovered = .none
            NSCursor.arrow.set()
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if canReply, replyRect.contains(pt) {
            onReply?()
        } else if ackRect.contains(pt) {
            onAcknowledge?()
        } else if dismissHits.contains(where: { $0.rect.insetBy(dx: -4, dy: -4).contains(pt) }) {
            onAcknowledge?()
        }
    }

    private func updateHover(at pt: CGPoint) {
        isControlHovered = barRect.contains(pt)
        let next: HoveredControl
        if canReply, replyRect.contains(pt) {
            next = .reply
        } else if ackRect.contains(pt) {
            next = .acknowledge
        } else if let hit = dismissHits.reversed().first(where: { $0.rect.insetBy(dx: -4, dy: -4).contains(pt) }) {
            next = .bubbleDismiss(hit.index)
        } else {
            next = .none
        }
        if next != hovered {
            hovered = next
            if next == .none {
                NSCursor.arrow.set()
            } else {
                NSCursor.pointingHand.set()
            }
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, bounds.width > 0 else { return }
        ctx.clear(bounds)

        let scrimAlpha = min(1, age / 1.2) * 0.24
        ctx.setFillColor(NSColor(calibratedRed: 36/255, green: 8/255, blue: 6/255, alpha: scrimAlpha).cgColor)
        ctx.fill(bounds)

        dismissHits.removeAll(keepingCapacity: true)
        for (index, slot) in Self.slots.enumerated() {
            let localAge = age - Double(index) * Self.spawnInterval
            guard localAge > 0 else { continue }
            let popT = CGFloat(min(1, localAge / Self.popDuration))
            let scale = max(0.05, Self.easeOutBack(popT))
            let bob = CGFloat(sin(age * 4.5 + Double(index) * 1.1)) * 1.6
            let alpha = CGFloat(min(1, localAge / 0.12))
            drawUrgentBubble(in: ctx, index: index, slot: slot, scale: scale, bobY: bob, alpha: alpha)
        }

        drawActionBar(in: ctx)
    }

    private func drawUrgentBubble(in ctx: CGContext, index: Int, slot: Slot, scale: CGFloat, bobY: CGFloat, alpha: CGFloat) {
        let maxTextW: CGFloat = slot.isHero ? 300 : 230
        let padX: CGFloat = slot.isHero ? 18 : 13
        let padY: CGFloat = slot.isHero ? 14 : 10
        let tailH: CGFloat = 8
        let dismissSize: CGFloat = 16

        let badgeText = slot.palette == 2 ? "🚨 加急带话" : (slot.palette == 0 ? "🚨 加急" : "⚡ 急事")
        let senderText = "来自「\(sender)」"

        let fillColor: CGColor
        let borderColor: CGColor
        let badgeBg: CGColor
        let badgeFg: NSColor
        let senderFg: NSColor
        let bodyFg: NSColor

        switch slot.palette {
        case 2:
            fillColor = NSColor(calibratedRed: 217/255, green: 56/255, blue: 50/255, alpha: 1).cgColor
            borderColor = NSColor(calibratedRed: 255/255, green: 218/255, blue: 150/255, alpha: 0.92).cgColor
            badgeBg = NSColor(calibratedRed: 1, green: 230/255, blue: 145/255, alpha: 1).cgColor
            badgeFg = NSColor(calibratedRed: 165/255, green: 30/255, blue: 26/255, alpha: 1)
            senderFg = NSColor(calibratedRed: 1, green: 236/255, blue: 205/255, alpha: 1)
            bodyFg = .white
        case 1:
            fillColor = NSColor(calibratedRed: 1, green: 249/255, blue: 236/255, alpha: 1).cgColor
            borderColor = NSColor(calibratedRed: 232/255, green: 136/255, blue: 36/255, alpha: 1).cgColor
            badgeBg = NSColor(calibratedRed: 232/255, green: 136/255, blue: 36/255, alpha: 0.16).cgColor
            badgeFg = NSColor(calibratedRed: 194/255, green: 96/255, blue: 12/255, alpha: 1)
            senderFg = NSColor(calibratedRed: 145/255, green: 92/255, blue: 42/255, alpha: 1)
            bodyFg = NSColor(calibratedRed: 46/255, green: 30/255, blue: 18/255, alpha: 1)
        default:
            fillColor = NSColor(calibratedRed: 1, green: 246/255, blue: 244/255, alpha: 1).cgColor
            borderColor = NSColor(calibratedRed: 224/255, green: 72/255, blue: 62/255, alpha: 1).cgColor
            badgeBg = NSColor(calibratedRed: 224/255, green: 72/255, blue: 62/255, alpha: 0.15).cgColor
            badgeFg = NSColor(calibratedRed: 198/255, green: 42/255, blue: 36/255, alpha: 1)
            senderFg = NSColor(calibratedRed: 140/255, green: 70/255, blue: 64/255, alpha: 1)
            bodyFg = NSColor(calibratedRed: 46/255, green: 26/255, blue: 24/255, alpha: 1)
        }

        let badgeAttr = PaperArt.attributed(string: badgeText, attributes: [
            .font: NSFont.systemFont(ofSize: slot.isHero ? 11.5 : 10, weight: .bold),
            .foregroundColor: badgeFg
        ])
        let senderAttr = NSAttributedString(string: senderText, attributes: [
            .font: NSFont.systemFont(ofSize: slot.isHero ? 12 : 10.5, weight: .semibold),
            .foregroundColor: senderFg
        ])
        let bodyAttr = NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: slot.isHero ? 18 : 13.5, weight: .bold),
            .foregroundColor: bodyFg
        ])

        let badgeSize = badgeAttr.size()
        let badgePillW = ceil(badgeSize.width) + 12
        let badgePillH = ceil(badgeSize.height) + 4
        let senderSize = senderAttr.size()
        let bodyBounds = bodyAttr.boundingRect(
            with: CGSize(width: maxTextW, height: 180),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        let headerRowW = badgePillW + 6 + ceil(senderSize.width) + dismissSize + 10
        let cardW = max(slot.isHero ? 260 : 196, padX * 2 + max(headerRowW, ceil(bodyBounds.width)))
        let cardH = padY + badgePillH + 7 + ceil(bodyBounds.height) + padY

        let cx = bounds.width * slot.nx
        let cy = bounds.height * slot.ny + bobY
        let card = CGRect(x: -cardW / 2, y: -cardH / 2, width: cardW, height: cardH)
        let rad = slot.angleDeg * .pi / 180

        ctx.saveGState()
        ctx.translateBy(x: cx, y: cy)
        ctx.rotate(by: rad)
        ctx.scaleBy(x: scale, y: scale)
        ctx.setAlpha(alpha)

        let path = bubblePath(card: card, tailH: tailH)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 5), blur: 14,
                      color: NSColor(calibratedWhite: 0, alpha: slot.isHero ? 0.34 : 0.22).cgColor)
        ctx.setFillColor(fillColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.setStrokeColor(borderColor)
        ctx.setLineWidth(slot.isHero ? 2.2 : 1.6)
        ctx.addPath(path)
        ctx.strokePath()

        let pillRect = CGRect(x: card.minX + padX, y: card.minY + padY, width: badgePillW, height: badgePillH)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: badgePillH / 2, cornerHeight: badgePillH / 2, transform: nil)
        ctx.setFillColor(badgeBg)
        ctx.addPath(pillPath)
        ctx.fillPath()
        badgeAttr.draw(at: CGPoint(x: pillRect.minX + 6, y: pillRect.minY + 2))
        senderAttr.draw(at: CGPoint(x: pillRect.maxX + 6, y: pillRect.midY - senderSize.height / 2))

        let dismissLocal = CGRect(x: card.maxX - 9 - dismissSize, y: card.minY + 8, width: dismissSize, height: dismissSize)
        let dismissHovered = hovered == .bubbleDismiss(index)
        let circle = CGPath(ellipseIn: dismissLocal, transform: nil)
        ctx.setFillColor((slot.palette == 2
            ? NSColor(calibratedWhite: 1, alpha: dismissHovered ? 0.28 : 0.16)
            : NSColor(calibratedWhite: 0, alpha: dismissHovered ? 0.16 : 0.07)).cgColor)
        ctx.addPath(circle)
        ctx.fillPath()
        ctx.setStrokeColor((slot.palette == 2
            ? NSColor(calibratedWhite: 1, alpha: 0.92)
            : NSColor(calibratedWhite: 0.25, alpha: 0.8)).cgColor)
        ctx.setLineWidth(1.3)
        ctx.setLineCap(.round)
        let dInset: CGFloat = 4.6
        ctx.move(to: CGPoint(x: dismissLocal.minX + dInset, y: dismissLocal.minY + dInset))
        ctx.addLine(to: CGPoint(x: dismissLocal.maxX - dInset, y: dismissLocal.maxY - dInset))
        ctx.move(to: CGPoint(x: dismissLocal.maxX - dInset, y: dismissLocal.minY + dInset))
        ctx.addLine(to: CGPoint(x: dismissLocal.minX + dInset, y: dismissLocal.maxY - dInset))
        ctx.strokePath()

        let textRect = CGRect(x: card.minX + padX, y: pillRect.maxY + 7,
                              width: cardW - padX * 2, height: ceil(bodyBounds.height) + 4)
        bodyAttr.draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

        // Convert close button center to view coordinates for hit-testing
        let hitCenter = CGPoint(
            x: cx + (dismissLocal.midX * cos(rad) - dismissLocal.midY * sin(rad)) * scale,
            y: cy + (dismissLocal.midX * sin(rad) + dismissLocal.midY * cos(rad)) * scale
        )
        let hitSize = dismissSize * scale
        dismissHits.append((index, CGRect(x: hitCenter.x - hitSize / 2, y: hitCenter.y - hitSize / 2,
                                         width: hitSize, height: hitSize)))
        ctx.restoreGState()
    }

    private func drawActionBar(in ctx: CGContext) {
        let btnH: CGFloat = 36
        let replyW: CGFloat = 112
        let ackW: CGFloat = 166
        let gap: CGFloat = 12
        let padX: CGFloat = 14
        let padY: CGFloat = 9
        let innerW = canReply ? replyW + gap + ackW : ackW
        let barW = innerW + padX * 2
        let barH = btnH + padY * 2
        let barY = max(40, bounds.height - 140)
        barRect = CGRect(x: bounds.midX - barW / 2, y: barY, width: barW, height: barH)

        let capsule = CGPath(roundedRect: barRect, cornerWidth: barH / 2, cornerHeight: barH / 2, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: NSColor(calibratedWhite: 0, alpha: 0.35).cgColor)
        ctx.setFillColor(NSColor(calibratedRed: 28/255, green: 22/255, blue: 20/255, alpha: 0.90).cgColor)
        ctx.addPath(capsule)
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.setStrokeColor(NSColor(calibratedRed: 242/255, green: 120/255, blue: 92/255, alpha: 0.55).cgColor)
        ctx.setLineWidth(1.2)
        ctx.addPath(capsule)
        ctx.strokePath()
        ctx.restoreGState()

        var cursorX = barRect.minX + padX
        let btnY = barRect.minY + padY
        if canReply {
            replyRect = CGRect(x: cursorX, y: btnY, width: replyW, height: btnH)
            let isHov = hovered == .reply
            let pill = CGPath(roundedRect: replyRect, cornerWidth: btnH / 2, cornerHeight: btnH / 2, transform: nil)
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: isHov ? 0.22 : 0.12).cgColor)
            ctx.addPath(pill); ctx.fillPath()
            ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: isHov ? 0.65 : 0.35).cgColor)
            ctx.setLineWidth(1)
            ctx.addPath(pill); ctx.strokePath()
            drawBarLabel("💬 马上回话", in: replyRect, color: .white)
            cursorX += replyW + gap
        } else {
            replyRect = .zero
        }

        ackRect = CGRect(x: cursorX, y: btnY, width: ackW, height: btnH)
        let isHov = hovered == .acknowledge
        let ackPill = CGPath(roundedRect: ackRect, cornerWidth: btnH / 2, cornerHeight: btnH / 2, transform: nil)
        ctx.setFillColor(NSColor(calibratedRed: isHov ? 236/255 : 217/255, green: 62/255, blue: 54/255, alpha: 1).cgColor)
        ctx.addPath(ackPill); ctx.fillPath()
        drawBarLabel("👌 知道了（全部收起）", in: ackRect, color: .white)
    }

    private func drawBarLabel(_ text: String, in rect: CGRect, color: NSColor) {
        let attr = PaperArt.attributed(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: color
        ])
        let size = attr.size()
        attr.draw(at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2))
    }

    private func bubblePath(card: CGRect, tailH: CGFloat) -> CGPath {
        let r: CGFloat = 14
        let x0 = card.minX, x1 = card.maxX, y0 = card.minY, y1 = card.maxY
        let tx = card.midX
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x0 + r, y: y0))
        p.addLine(to: CGPoint(x: x1 - r, y: y0))
        p.addArc(tangent1End: CGPoint(x: x1, y: y0), tangent2End: CGPoint(x: x1, y: y0 + r), radius: r)
        p.addLine(to: CGPoint(x: x1, y: y1 - r))
        p.addArc(tangent1End: CGPoint(x: x1, y: y1), tangent2End: CGPoint(x: x1 - r, y: y1), radius: r)
        p.addLine(to: CGPoint(x: tx + 7, y: y1))
        p.addLine(to: CGPoint(x: tx, y: y1 + tailH))
        p.addLine(to: CGPoint(x: tx - 7, y: y1))
        p.addLine(to: CGPoint(x: x0 + r, y: y1))
        p.addArc(tangent1End: CGPoint(x: x0, y: y1), tangent2End: CGPoint(x: x0, y: y1 - r), radius: r)
        p.addLine(to: CGPoint(x: x0, y: y0 + r))
        p.addArc(tangent1End: CGPoint(x: x0, y: y0), tangent2End: CGPoint(x: x0 + r, y: y0), radius: r)
        p.closeSubpath()
        return p
    }

    private static func easeOutBack(_ t: CGFloat) -> CGFloat {
        let c1: CGFloat = 1.70158
        let c3 = c1 + 1
        let u = min(max(t, 0), 1) - 1
        return 1 + c3 * u * u * u + c1 * u * u
    }
}

// MARK: - Preview

/// 调试用（`--render-urgent-overlay <out.png>`）：不开窗口，把加急连弹气泡画成一张图（按 1440×900 屏幕）
enum VisitUrgentOverlayPreview {
    static func render(to path: String) {
        let view = VisitUrgentView(frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        view.sender = "阿橘"
        view.text = "紧急！楼下咖啡店买一送一最后五分钟，速来！"
        view.update(age: 3.0)
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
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
            print("写不出加急预览图：\(error.localizedDescription)")
        }
    }
}
