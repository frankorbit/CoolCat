import AppKit

// MARK: - Window

/// 「小猫的小本本」窗口：摊开的手账，能拖着走；点 ×、按 Esc、点别处就合上。开着时每秒重画（记仇倒计时、伤多久好）
final class NotebookWindow: NSPanel {
    private let notebookView = NotebookView()
    private var ticker: Timer?
    /// 每次重画前取最新的一页
    var pageProvider: (() -> NotebookPage)?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: NotebookArt.width, height: NotebookArt.minHeight),
                   styleMask: [.borderless], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = notebookView
        notebookView.onClose = { [weak self] in self?.close() }
        NotificationCenter.default.addObserver(self, selector: #selector(lostFocus),
                                               name: NSWindow.didResignKeyNotification, object: self)
    }

    override var canBecomeKey: Bool { true }

    /// 在鼠标所在的屏幕中间偏上摊开
    func present() {
        refresh()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = frame.size
            setFrameOrigin(CGPoint(x: visible.midX - size.width / 2,
                                   y: max(visible.minY, visible.maxY - size.height - visible.height * 0.08)))
        }
        alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            animator().alphaValue = 1
        }
        ticker?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func refresh() {
        guard let page = pageProvider?() else { return }
        let height = min(NotebookArt.height(for: page), (screen ?? NSScreen.main)?.visibleFrame.height ?? 900)
        if abs(frame.height - height) > 0.5 {
            // 往下长：顶边不动
            setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: NotebookArt.width, height: height),
                     display: false)
        }
        notebookView.page = page
    }

    override func close() {
        ticker?.invalidate()
        ticker = nil
        super.close()
    }

    /// Esc 合上
    override func cancelOperation(_ sender: Any?) { close() }

    @objc private func lostFocus() { close() }
}

// MARK: - View

private final class NotebookView: NSView {
    var page: NotebookPage? { didSet { needsDisplay = true } }
    var onClose: (() -> Void)?
    private var closeHovered = false
    private var dragStart: CGPoint?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let page, let ctx = NSGraphicsContext.current?.cgContext else { return }
        NotebookArt.draw(page, size: bounds.size, closeHovered: closeHovered, in: ctx)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let hovered = NotebookArt.closeRect(in: bounds.size).insetBy(dx: -4, dy: -4)
            .contains(convert(event.locationInWindow, from: nil))
        if hovered != closeHovered {
            closeHovered = hovered
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if NotebookArt.closeRect(in: bounds.size).insetBy(dx: -4, dy: -4).contains(point) {
            onClose?()
            return
        }
        dragStart = NSEvent.mouseLocation
    }

    /// 拖着本子走
    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart, let window else { return }
        let now = NSEvent.mouseLocation
        window.setFrameOrigin(CGPoint(x: window.frame.minX + now.x - start.x, y: window.frame.minY + now.y - start.y))
        dragStart = now
    }

    override func mouseUp(with event: NSEvent) { dragStart = nil }
}

// MARK: - Preview

extension NotebookArt {
    /// `--render-notebook <目录>`：不开窗口，画一本记满了的、一本空的（看效果、配 README 用）
    static func renderPreview(toDirectory directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        for (name, page) in [("notebook.png", samplePage), ("notebook-empty.png", emptyPage)] {
            let height = height(for: page)
            guard let ctx = ShowcaseArt.makeContext(width: width, height: height) else { continue }
            draw(page, size: CGSize(width: width, height: height), closeHovered: false, in: ctx)
            ShowcaseArt.write(ctx.makeImage(), to: (directory as NSString).appendingPathComponent(name))
        }
    }

    private static func sampleCat(_ name: String, petID: String, accessory: CatAccessory) -> CatProfile {
        let pet = PetLibrary.shared.pet(id: petID)
        return CatProfile(name: name, breed: pet?.name ?? "", coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                          eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id, accessory: accessory.rawValue)
    }

    /// 效果图里自家的猫：暹罗「团子」（不用你设置里的猫）
    private static let host = CatProfile(name: "团子", breed: "暹罗", coat: CatCoatTheme.siamese.rawValue,
                                         eye: EyeColorTheme.siameseBlue.rawValue, petID: nil,
                                         accessory: CatAccessory.none.rawValue)

    private static var emptyPage: NotebookPage {
        NotebookPage(catName: "团子", date: Date(), myLook: host)
    }

    private static var samplePage: NotebookPage {
        let now = Date()
        let orange = sampleCat("阿橘", petID: "orange-tabby", accessory: .scarf)
        let coal = sampleCat("煤球", petID: "tuxedo", accessory: .bell)
        let snow = sampleCat("蓝胖", petID: "british-blue", accessory: .none)
        var book = VisitNotebook()
        for _ in 0..<3 { book.guestArrived(orange, at: now.addingTimeInterval(-600)) }
        book.guestArrived(coal, at: now.addingTimeInterval(-300))
        book.guestArrived(snow, at: now)
        book.did(.hit, toGuest: "阿橘")
        book.did(.leash, toGuest: "阿橘")
        book.did(.feed, toGuest: "煤球")
        book.did(.feed, toGuest: "煤球")
        book.did(.bully, toGuest: "蓝胖")
        book.fought(won: true, guest: "阿橘")
        book.fought(won: true, guest: nil)
        book.fought(won: false, guest: nil)
        let friends = [
            VisitMemory.Friend(host: "a", name: "阿橘", grudgeMinutes: 42, fish: 0, urge: VisitMemory.grudgeWeight),
            VisitMemory.Friend(host: "b", name: "煤球", grudgeMinutes: nil, fish: 3, urge: 3.25),
            VisitMemory.Friend(host: "c", name: "大黄", grudgeMinutes: nil, fish: 1, urge: 1.75)
        ]
        let diary = [
            VisitTripRecord(date: now.addingTimeInterval(-900), host: "阿橘",
                            lines: ["👊 挨了一拳", "🪢 被拴了 2 分钟"], gotHurt: true),
            VisitTripRecord(date: now.addingTimeInterval(-3000), host: "煤球",
                            lines: ["🐟 吃了 2 条小鱼干", "🏆 和它家的猫打了一架，打赢了"], gotHurt: false)
        ]
        var looks: [String: CatProfile] = [:]
        book.recentGuests.forEach { looks[$0.name] = $0.profile }
        return NotebookPage(catName: "团子", date: now, injuries: [.bump, .limp], healMinutes: 12, friends: friends,
                            guests: book.recentGuests, fightsWon: 7, fightsLost: 3, diary: diary, looks: looks,
                            myLook: host)
    }
}
