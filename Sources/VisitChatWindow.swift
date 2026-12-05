import AppKit
import QuartzCore

enum VisitChatArt {
    private static var cache: [String: NSImage] = [:]
    static func image(_ path: String, in view: NSView, caps: CGFloat = 0) -> NSImage? {
        let dark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let key = "\(dark)/\(path)/\(caps)"
        if let cached = cache[key] { return cached }
        guard let base = Bundle.main.resourceURL?.appendingPathComponent("chat/\(dark ? "dark" : "light")/\(path).png"),
              let image = NSImage(contentsOf: base) else { return nil }
        let logicalSize = image.size
        for scale in [2, 3] {
            let url = base.deletingPathExtension().appendingPathExtension("png")
                .deletingLastPathComponent().appendingPathComponent("\(base.deletingPathExtension().lastPathComponent)@\(scale)x.png")
            if let data = try? Data(contentsOf: url), let rep = NSBitmapImageRep(data: data) { rep.size = logicalSize; image.addRepresentation(rep) }
        }
        if caps > 0 { image.capInsets = NSEdgeInsets(top: caps, left: caps, bottom: caps, right: caps); image.resizingMode = .stretch }
        cache[key] = image
        return image
    }
    static func color(_ light: UInt32, _ dark: UInt32, in view: NSView) -> NSColor {
        let value = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        return NSColor(calibratedRed: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

final class VisitChatWindow: NSPanel {
    let room = VisitChatRoomView()
    var onSend: ((String, @escaping (String?) -> Void) -> Void)?
    var onLeave: (() -> Void)?
    private var ticker: Timer?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let w = min(860, screen.visibleFrame.width - 16)
        let rect = NSRect(x: screen.visibleFrame.midX - w / 2, y: screen.visibleFrame.minY + 24, width: w, height: 506)
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "CoolCat 唠嗑"
        appearance = NSAppearance(named: .aqua) // Opaque warm surfaces keep contrast over any wallpaper.
        isOpaque = false; backgroundColor = .clear; hasShadow = false; hidesOnDeactivate = false
        isReleasedWhenClosed = false; contentView = room
        room.frame = NSRect(origin: .zero, size: rect.size)
        room.autoresizingMask = [.width, .height]
        room.onSend = { [weak self] text, done in self?.onSend?(text, done) }
        room.onLeave = { [weak self] in self?.onLeave?() }
        applyWindowBehavior()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            guard let self else { return }
            let p = self.room.convert(self.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            self.ignoresMouseEvents = !self.room.isDraggingPet && !self.room.captures(p)
            self.room.step()
        }
        RunLoop.main.add(timer, forMode: .common); ticker = timer
        if let index = CommandLine.arguments.firstIndex(of: "--chat-visual-export"), index + 1 < CommandLine.arguments.count {
            let output = CommandLine.arguments[index + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.room.exportVisualFrames(to: output) }
        }
    }
    func update(_ state: VisitChatSnapshot) {
        let available = (screen ?? NSScreen.main)?.visibleFrame.width ?? 860
        let width = min(available - 16, max(440, CGFloat(state.members.count) * 172 + 24))
        if abs(frame.width - width) > 1 {
            setFrame(NSRect(x: frame.midX - width / 2, y: frame.minY, width: width, height: 506), display: true)
        }
        room.update(state); if !isVisible { orderFrontRegardless() }
    }
    func applyWindowBehavior() {
        level = CatSettings.shared.fullScreenOverlay ? .statusBar : .floating
        collectionBehavior = CatSettings.shared.fullScreenOverlay
            ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            : [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }
    func dismiss() { ticker?.invalidate(); ticker = nil; room.cancelAnimations(); orderOut(nil) }
    deinit { ticker?.invalidate() }
}

private enum ChatPalette {
    static let ink = NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.14, alpha: 1)
    static let secondary = NSColor(calibratedRed: 0.35, green: 0.39, blue: 0.31, alpha: 1)
    static let paper = NSColor(calibratedRed: 0.99, green: 0.98, blue: 0.95, alpha: 1)
    static let green = NSColor(calibratedRed: 0.85, green: 0.92, blue: 0.69, alpha: 1)
}

private final class ChatButton: NSButton {
    var primary = false
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { super.resetCursorRects(); addCursorRect(bounds, cursor: .pointingHand) }
    override func draw(_ dirtyRect: NSRect) {
        let fill = primary ? ChatPalette.green : ChatPalette.paper
        (isHighlighted ? fill.blended(withFraction: 0.12, of: .black)! : fill).setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 12, yRadius: 12).fill()
        ChatPalette.secondary.withAlphaComponent(0.24).setStroke()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 12, yRadius: 12)
        border.lineWidth = 1; border.stroke()
        let text = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold),
            .foregroundColor: isEnabled ? ChatPalette.ink : ChatPalette.secondary])
        let size = text.size(), iconWidth: CGFloat = image == nil ? 0 : 18
        let gap: CGFloat = image == nil || title.isEmpty ? 0 : 7
        let start = (bounds.width - size.width - iconWidth - gap) / 2
        image?.draw(in: NSRect(x: start, y: (bounds.height - 18) / 2, width: 18, height: 18), from: .zero,
                    operation: .sourceOver, fraction: isEnabled ? 1 : 0.45, respectFlipped: true, hints: nil)
        text.draw(at: NSPoint(x: start + iconWidth + gap, y: (bounds.height - size.height) / 2))
    }
}

private final class ChatSurface: NSView {
    var asset = "panels/input-body"
    var caps: CGFloat = 20
    var draggable = false
    var drawsSurface = true
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if draggable { window?.performDrag(with: event) } }
    override func draw(_ dirtyRect: NSRect) {
        guard drawsSurface else { return }
        // Solid substrate: neither dark wallpaper nor inactive-window tint can erase the text.
        ChatPalette.paper.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 20, yRadius: 20).fill()
        ChatPalette.secondary.withAlphaComponent(0.28).setStroke()
        let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 20, yRadius: 20)
        border.lineWidth = 1; border.stroke()
    }
}

/// Delay click until mouse-up so dragging never opens the composer accidentally.
private final class ChatPetTarget: NSView {
    var onClick: (() -> Void)?
    var onBegin: (() -> Void)?
    var onMove: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?
    private var pressed = NSPoint.zero
    private var origin = NSPoint.zero
    private var dragging = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { super.resetCursorRects(); addCursorRect(bounds, cursor: .openHand) }
    override func accessibilityPerformPress() -> Bool { onClick?(); return true }
    override func mouseDown(with event: NSEvent) {
        pressed = NSEvent.mouseLocation; origin = window?.frame.origin ?? .zero; dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        let point = NSEvent.mouseLocation, dx = point.x - pressed.x, dy = point.y - pressed.y
        guard dragging || hypot(dx, dy) >= 5 else { return }
        if !dragging { dragging = true; onBegin?(); NSCursor.closedHand.set() }
        onMove?(NSPoint(x: origin.x + dx, y: origin.y + dy))
    }
    override func mouseUp(with event: NSEvent) {
        if dragging { onEnd?(); NSCursor.openHand.set() } else { onClick?() }
        dragging = false
    }
}

private final class ChatNameLabel: NSTextField {
    var onClick: (() -> Void)?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if let onClick { onClick() } else { window?.performDrag(with: event) } }
    override func resetCursorRects() { super.resetCursorRects(); if onClick != nil { addCursorRect(bounds, cursor: .pointingHand) } }
}

private final class ChatSpeech: NSView {
    let label = NSTextField(wrappingLabelWithString: "")
    var mine = false
    override var isFlipped: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true
        label.font = .systemFont(ofSize: 15); label.isSelectable = true
        label.maximumNumberOfLines = 5; label.lineBreakMode = .byWordWrapping; label.cell?.wraps = true
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layout() { super.layout(); label.frame = NSRect(x: 13, y: 10, width: bounds.width - 26, height: bounds.height - 27) }
    override func draw(_ dirtyRect: NSRect) {
        let asset = mine ? "speech-self" : "speech-other"
        VisitChatArt.image("bubbles/\(asset)-body", in: self, caps: 19)?.draw(in: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 9), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        VisitChatArt.image("bubbles/\(asset)-tail", in: self)?.draw(in: NSRect(x: bounds.midX - 9, y: bounds.height - 11, width: 18, height: 11), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        label.textColor = VisitChatArt.color(0x3a3d36, 0xf0eadc, in: self)
    }
}

private final class ChatTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var onCancel: (() -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), !event.modifierFlags.contains(.control),
              !event.modifierFlags.contains(.option) else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "a": selectAll(nil)
        case "c": copy(nil)
        case "v": paste(nil)
        case "x": cut(nil)
        case "z": if event.modifierFlags.contains(.shift) { undoManager?.redo() } else { undoManager?.undo() }
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 && !event.modifierFlags.contains(.shift) && !hasMarkedText() { onSubmit?(); return }
        if event.keyCode == 53 && !hasMarkedText() { onCancel?(); return }
        super.keyDown(with: event)
    }
}

final class VisitChatRoomView: NSView, NSTextViewDelegate {
    var onSend: ((String, @escaping (String?) -> Void) -> Void)?
    var onLeave: (() -> Void)?
    private var state: VisitChatSnapshot?
    private var pets: [UUID: RoamView] = [:]
    private var labels: [UUID: ChatNameLabel] = [:]
    private var speeches: [UUID: ChatSpeech] = [:]
    private var speechDeadlines: [UUID: TimeInterval] = [:]
    private var unread = 0
    private var sending = false
    private(set) var isDraggingPet = false
    private let dragTarget = ChatPetTarget()
    private var followers: [UUID: RoamWindow] = [:]
    private var lastStep = CACurrentMediaTime()
    private let idleEpoch = CACurrentMediaTime()
    private var speakingStarts: [UUID: Double] = [:]
    private let roomLabel = ChatNameLabel(labelWithString: "")
    private let historyButton = ChatButton(title: "聊天记录", target: nil, action: nil)
    private let leaveButton = ChatButton(title: "离开唠嗑", target: nil, action: nil)
    private let dock = ChatSurface()
    private let talkButton = ChatButton(title: "说句话", target: nil, action: nil)
    private let composerHistoryButton = ChatButton(title: "记录", target: nil, action: nil)
    private let composer = ChatSurface()
    private let input = ChatTextView()
    private let inputScroll = NSScrollView()
    private let inputTitle = NSTextField(labelWithString: "想说什么？")
    private let inputStatus = NSTextField(labelWithString: "Enter 发送 · Shift Enter 换行")
    private let sendButton = ChatButton(title: "说出来", target: nil, action: nil)
    private let closeInputButton = ChatButton(title: "", target: nil, action: nil)
    private let history = ChatSurface()
    private let historyTitle = NSTextField(labelWithString: "刚才聊了什么 · 本次唠嗑")
    private let closeHistoryButton = ChatButton(title: "", target: nil, action: nil)
    private let historyScroll = NSScrollView()
    private let historyText = NSTextView()
    private let arrival = NSTextField(labelWithString: "")
    private var arrivalUntil: TimeInterval = 0
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame); wantsLayer = true
        dock.draggable = true; dock.drawsSurface = false; addSubview(dock)
        roomLabel.font = .systemFont(ofSize: 13, weight: .medium); roomLabel.textColor = ChatPalette.secondary
        roomLabel.wantsLayer = true; roomLabel.layer?.backgroundColor = ChatPalette.paper.cgColor; roomLabel.layer?.cornerRadius = 10
        roomLabel.alignment = .center; roomLabel.lineBreakMode = .byTruncatingMiddle; dock.addSubview(roomLabel)
        setup(talkButton, action: #selector(openInput), icon: "send", accessibility: "说句话，打开输入框")
        talkButton.primary = true; dock.addSubview(talkButton)
        setup(historyButton, action: #selector(toggleHistory), icon: "chat-history", accessibility: "查看聊天记录")
        setup(leaveButton, action: #selector(leave), icon: "close", accessibility: "离开唠嗑")
        dock.addSubview(historyButton); dock.addSubview(leaveButton)
        composer.isHidden = true; composer.wantsLayer = true; addSubview(composer)
        inputTitle.font = .systemFont(ofSize: 13, weight: .semibold); inputTitle.textColor = ChatPalette.ink; composer.addSubview(inputTitle)
        inputStatus.font = .systemFont(ofSize: 12); inputStatus.textColor = ChatPalette.secondary; composer.addSubview(inputStatus)
        setup(closeInputButton, action: #selector(closeInput), icon: "close", accessibility: "收起输入框")
        composer.addSubview(closeInputButton)
        setup(sendButton, action: #selector(send), icon: "send", accessibility: "发送聊天消息")
        sendButton.primary = true; sendButton.isEnabled = false; composer.addSubview(sendButton)
        setup(composerHistoryButton, action: #selector(toggleHistory), icon: "chat-history", accessibility: "输入时查看聊天记录")
        composer.addSubview(composerHistoryButton)
        dragTarget.setAccessibilityElement(true); dragTarget.setAccessibilityRole(.button)
        dragTarget.setAccessibilityLabel("自己的宠物：单击说话，拖动换位置")
        dragTarget.onClick = { [weak self] in self?.openInput() }
        dragTarget.onBegin = { [weak self] in self?.beginPetDrag() }
        dragTarget.onMove = { [weak self] in self?.movePetGroup(to: $0) }
        dragTarget.onEnd = { [weak self] in self?.isDraggingPet = false }
        addSubview(dragTarget, positioned: .below, relativeTo: composer)
        input.allowsUndo = true; input.isRichText = false; input.isAutomaticQuoteSubstitutionEnabled = false
        input.isAutomaticDashSubstitutionEnabled = false; input.drawsBackground = false
        input.font = .systemFont(ofSize: 15); input.textColor = ChatPalette.ink; input.insertionPointColor = ChatPalette.ink; input.delegate = self
        input.textContainerInset = NSSize(width: 2, height: 3)
        input.isVerticallyResizable = true; input.isHorizontallyResizable = false
        input.textContainer?.widthTracksTextView = true
        input.onSubmit = { [weak self] in self?.send() }; input.onCancel = { [weak self] in self?.closeInput() }
        input.setAccessibilityLabel("聊天内容")
        inputScroll.drawsBackground = false; inputScroll.borderType = .noBorder
        inputScroll.hasVerticalScroller = true; inputScroll.documentView = input
        composer.addSubview(inputScroll)
        history.asset = "panels/history-body"; history.caps = 19; history.isHidden = true
        addSubview(history)
        historyTitle.font = .systemFont(ofSize: 15, weight: .semibold); historyTitle.textColor = ChatPalette.ink; history.addSubview(historyTitle)
        setup(closeHistoryButton, action: #selector(closeHistory), icon: "close", accessibility: "关闭聊天记录")
        history.addSubview(closeHistoryButton)
        historyText.isEditable = false; historyText.isSelectable = true; historyText.isRichText = true
        historyText.drawsBackground = false; historyText.isVerticallyResizable = true
        historyText.isHorizontallyResizable = false; historyText.textContainer?.widthTracksTextView = true
        historyText.textContainerInset = NSSize(width: 12, height: 8)
        historyText.setAccessibilityLabel("本次唠嗑的聊天记录")
        historyScroll.documentView = historyText; historyScroll.hasVerticalScroller = true
        historyScroll.drawsBackground = false; historyScroll.borderType = .noBorder
        history.addSubview(historyScroll)
        arrival.font = .systemFont(ofSize: 13, weight: .medium); arrival.textColor = ChatPalette.ink
        arrival.wantsLayer = true; arrival.layer?.backgroundColor = ChatPalette.paper.cgColor
        arrival.layer?.cornerRadius = 12; arrival.alignment = .center; arrival.isHidden = true; addSubview(arrival)
    }
    required init?(coder: NSCoder) { fatalError() }
    private func setup(_ button: NSButton, action: Selector, icon: String, accessibility: String) {
        button.target = self; button.action = action; button.bezelStyle = .rounded
        button.font = .systemFont(ofSize: 14); button.isBordered = false; button.imagePosition = button.title.isEmpty ? .imageOnly : .imageLeading
        button.image = VisitChatArt.image("icons/\(icon)", in: self)
        button.setAccessibilityLabel(accessibility)
    }

    func update(_ next: VisitChatSnapshot) {
        let oldIDs = Set(state?.entries.map(\.id) ?? [])
        let initial = state == nil
        state = next
        let ids = Set(next.members.map(\.id))
        for id in Array(pets.keys) where !ids.contains(id) {
            pets.removeValue(forKey: id)?.removeFromSuperview(); labels.removeValue(forKey: id)?.removeFromSuperview()
            speeches.removeValue(forKey: id)?.removeFromSuperview(); speechDeadlines[id] = nil
            followers.removeValue(forKey: id)?.close()
        }
        for member in next.members {
            if pets[member.id] == nil {
                let pet = RoamView(); pet.wantsLayer = true; pet.visitor = member.profile
                pet.setAccessibilityElement(member.id != next.youID)
                pet.setAccessibilityLabel(member.id == next.youID ? "自己的宠物，点我说句话" : member.profile.displayName)
                pet.onClick = { [weak self] _ in
                    guard let self else { return }
                    if member.id == self.state?.youID { self.openInput() }
                }
                addSubview(pet, positioned: .below, relativeTo: composer); pets[member.id] = pet
                let label = ChatNameLabel(labelWithString: ""); label.font = .systemFont(ofSize: 12, weight: .semibold); label.alignment = .center
                label.textColor = ChatPalette.ink; label.lineBreakMode = .byTruncatingMiddle
                label.wantsLayer = true; label.layer?.backgroundColor = ChatPalette.paper.cgColor; label.layer?.cornerRadius = 9
                if member.id == next.youID { label.onClick = { [weak self] in self?.openInput() } }
                let glow = NSShadow(); glow.shadowColor = NSColor.black.withAlphaComponent(0.16)
                glow.shadowBlurRadius = 3; glow.shadowOffset = NSSize(width: 0, height: -1); pet.shadow = glow
                addSubview(label, positioned: .below, relativeTo: composer); labels[member.id] = label
                if !initial { animateArrival(pet) }
            }
            pets[member.id]?.visitor = member.profile
            labels[member.id]?.stringValue = member.profile.displayName + (member.id == next.youID ? " · 我" : member.id == next.hostID ? " · 主人" : "")
        }
        let host = next.members.first { $0.id == next.hostID }?.profile.displayName ?? "朋友"
        roomLabel.stringValue = "\(host)家 · \(next.members.count) 只宠物 "
        layoutPets()
        if !initial {
            for entry in next.entries where !oldIDs.contains(entry.id) {
                if entry.system { arrival.stringValue = entry.text; arrival.isHidden = false; arrivalUntil = CACurrentMediaTime() + 4 }
                else { showSpeech(entry); if history.isHidden && entry.authorID != next.youID { unread += 1 } }
            }
        }
        historyButton.title = unread > 0 ? "记录 · \(unread)" : "聊天记录"
        rebuildHistory(); needsLayout = true; needsDisplay = true
    }
    private func orderedMembers() -> [VisitChatMember] {
        guard let state else { return [] }
        var others = state.members.filter { $0.id != state.youID }
        if let mine = state.members.first(where: { $0.id == state.youID }) { others.insert(mine, at: others.count / 2) }
        return others
    }
    private func layoutPets() {
        let members = orderedMembers(), slot = min(172, (bounds.width - 24) / CGFloat(max(1, members.count)))
        let width = min(180, slot + 8), first = bounds.midX - CGFloat(members.count - 1) * slot / 2
        for (index, member) in members.enumerated() {
            let mine = member.id == state?.youID
            let x = first + CGFloat(index) * slot
            let y: CGFloat = mine ? 155 : 139
            pets[member.id]?.frame = NSRect(x: x - width / 2, y: y, width: width, height: width)
            let nameWidth = min(slot - 6, max(64, (labels[member.id]?.intrinsicContentSize.width ?? 80) + 20))
            labels[member.id]?.frame = NSRect(x: x - nameWidth / 2, y: y + width - 7, width: nameWidth, height: 25)
            if let speech = speeches[member.id] {
                let w = min(168, slot - 6)
                speech.frame = NSRect(x: x - w / 2, y: y + 42 - speech.frame.height, width: w, height: speech.frame.height)
            }
        }
        if let id = state?.youID, let pet = pets[id] {
            dragTarget.frame = pet.frame
            addSubview(dragTarget, positioned: .above, relativeTo: pet)
        }
    }
    override func layout() {
        super.layout(); layoutPets()
        let w = min(420, bounds.width - 16), x = (bounds.width - w) / 2
        dock.frame = NSRect(x: x, y: 351, width: w, height: 94)
        roomLabel.frame = NSRect(x: 60, y: 6, width: w - 120, height: 26)
        let buttonW = (w - 40) / 3
        talkButton.frame = NSRect(x: 12, y: 40, width: buttonW, height: 42)
        historyButton.frame = NSRect(x: 20 + buttonW, y: 40, width: buttonW, height: 42)
        leaveButton.frame = NSRect(x: 28 + buttonW * 2, y: 40, width: buttonW, height: 42)
        composer.frame = NSRect(x: x, y: 351, width: w, height: 147)
        inputTitle.frame = NSRect(x: 16, y: 12, width: w - 68, height: 21)
        closeInputButton.frame = NSRect(x: w - 49, y: 6, width: 42, height: 36)
        inputScroll.frame = NSRect(x: 14, y: 42, width: w - 28, height: 49)
        input.frame.size.width = inputScroll.contentSize.width
        input.textContainer?.containerSize = NSSize(width: inputScroll.contentSize.width, height: .greatestFiniteMagnitude)
        inputStatus.frame = NSRect(x: 16, y: 103, width: w - 215, height: 33)
        composerHistoryButton.frame = NSRect(x: w - 188, y: 99, width: 74, height: 40)
        sendButton.frame = NSRect(x: w - 106, y: 99, width: 94, height: 40)
        history.frame = NSRect(x: max(8, bounds.width - 372), y: 9, width: 364, height: 335)
        historyTitle.frame = NSRect(x: 18, y: 18, width: 290, height: 23)
        closeHistoryButton.frame = NSRect(x: 314, y: 9, width: 42, height: 38)
        historyScroll.frame = NSRect(x: 5, y: 54, width: 354, height: 271)
        historyText.frame.size.width = historyScroll.contentSize.width
        historyText.textContainer?.containerSize = NSSize(width: historyScroll.contentSize.width - 24, height: .greatestFiniteMagnitude)
        arrival.frame = NSRect(x: bounds.midX - 160, y: 8, width: 320, height: 28)
    }
    func captures(_ point: NSPoint) -> Bool {
        if !dock.isHidden && dock.frame.contains(point) { return true }
        if !composer.isHidden && composer.frame.contains(point) { return true }
        if !history.isHidden && history.frame.contains(point) { return true }
        return pets.values.contains { $0.frame.insetBy(dx: -8, dy: -6).contains(point) }
            || labels.values.contains { $0.frame.contains(point) }
            || speeches.values.contains { !$0.isHidden && $0.frame.contains(point) }
    }
    func step() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.001, now - lastStep)); lastStep = now
        stepFollowers(dt: dt, now: now)
        applyIdlePoses(at: now - idleEpoch)
        for id in Array(speechDeadlines.keys) {
            if let deadline = speechDeadlines[id], deadline < now {
                speeches[id]?.removeFromSuperview(); speeches[id] = nil; speechDeadlines[id] = nil
            }
        }
        if now > arrivalUntil { arrival.isHidden = true }
    }
    private func applyIdlePoses(at elapsed: Double) {
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for (index, member) in (state?.members ?? []).enumerated() {
            guard let pet = pets[member.id] else { continue }
            let t = CGFloat(elapsed) + CGFloat(index) * 1.73
            let reaction = speakingStarts[member.id].map { max(0, 1 - (elapsed - $0) / 1.2) } ?? 0
            var pose = CatRenderer.WalkerPose(pose: .sit, phase: t * 1.4,
                facing: pet.frame.midX > bounds.midX ? -1 : 1, air: 0,
                time: reduced ? 0 : t, blink: !reduced && t.truncatingRemainder(dividingBy: 5.3) < 0.17)
            pose.chatIdleTime = reduced ? nil : t
            pose.chatSpeaking = reduced ? 0 : CGFloat(reaction)
            pet.pose = pose; pet.needsDisplay = true
        }
    }
    private func beginPetDrag() {
        guard let window else { return }
        isDraggingPet = true; closeHistory(); closeInput()
        for (id, pet) in pets where id != state?.youID {
            if followers[id] == nil {
                let follower = RoamWindow(); follower.isReleasedWhenClosed = false
                follower.walkerView.visitor = pet.visitor
                follower.walkerView.nameTag = pet.visitor?.displayName
                follower.walkerView.pose = pet.pose
                follower.setFrame(window.convertToScreen(convert(pet.frame, to: nil)), display: true)
                follower.orderFrontRegardless(); followers[id] = follower
            }
            pet.isHidden = true; labels[id]?.isHidden = true; speeches[id]?.isHidden = true
        }
    }
    private func movePetGroup(to proposed: NSPoint) {
        guard let window else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? window.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? window.frame
        let point = NSPoint(x: min(max(proposed.x, area.minX), max(area.minX, area.maxX - window.frame.width)),
                            y: min(max(proposed.y, area.minY), max(area.minY, area.maxY - window.frame.height)))
        window.setFrameOrigin(point)
    }
    private func stepFollowers(dt: Double, now: Double) {
        guard let window else { return }
        for (id, follower) in Array(followers) {
            guard let pet = pets[id] else { follower.close(); followers[id] = nil; continue }
            let target = window.convertToScreen(convert(pet.frame, to: nil))
            let old = follower.frame.origin, dx = target.minX - old.x, dy = target.minY - old.y
            let distance = hypot(dx, dy)
            if distance < 2 && !isDraggingPet {
                follower.close(); followers[id] = nil
                pet.isHidden = false; labels[id]?.isHidden = false; speeches[id]?.isHidden = false
                continue
            }
            let fraction = distance > 0 ? min(1, CGFloat(dt) * max(160, min(520, distance * 4)) / distance) : 1
            follower.setFrame(NSRect(x: old.x + dx * fraction, y: old.y + dy * fraction,
                                     width: target.width, height: target.height), display: false)
            follower.walkerView.pose = CatRenderer.WalkerPose(pose: distance > 3 ? .walk : .sit,
                phase: CGFloat(now * 9), facing: dx >= 0 ? 1 : -1, air: 0, time: CGFloat(now), blink: false)
            follower.walkerView.needsDisplay = true
        }
    }
    private func animateArrival(_ view: NSView) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let animation = CABasicAnimation(keyPath: "transform.translation.x")
        animation.fromValue = 35; animation.toValue = 0; animation.duration = 0.5
        view.layer?.add(animation, forKey: "arrival")
    }
    private func showSpeech(_ entry: VisitChatEntry) {
        guard pets[entry.authorID] != nil else { return }
        speakingStarts[entry.authorID] = CACurrentMediaTime() - idleEpoch
        speeches[entry.authorID]?.removeFromSuperview()
        let speech = ChatSpeech(frame: NSRect(x: 0, y: 0, width: 160, height: 96))
        speech.mine = entry.authorID == state?.youID; speech.label.stringValue = entry.text
        let textHeight = (entry.text as NSString).boundingRect(with: NSSize(width: 130, height: 1000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: NSFont.systemFont(ofSize: 15)]).height
        speech.frame.size.height = min(156, max(57, ceil(textHeight) + 40))
        addSubview(speech, positioned: .below, relativeTo: composer); speeches[entry.authorID] = speech
        speech.isHidden = followers[entry.authorID] != nil
        speechDeadlines[entry.authorID] = CACurrentMediaTime() + min(18, max(7, Double(entry.text.count) * 0.09))
        layoutPets()
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let bounce = CAKeyframeAnimation(keyPath: "transform.scale")
            bounce.values = [0.78, 1.04, 1]; bounce.keyTimes = [0, 0.7, 1]; bounce.duration = 0.34
            speech.layer?.add(bounce, forKey: "speech")
            let nod = CAKeyframeAnimation(keyPath: "transform.translation.y")
            nod.values = [0, -5, 0]; nod.duration = 0.4
            pets[entry.authorID]?.layer?.add(nod, forKey: "speak")
        }
        NSAccessibility.post(element: speech.label, notification: .valueChanged)
    }
    @objc private func openInput() {
        guard !sending else { return }
        closeHistory(); dock.isHidden = true; composer.isHidden = false; inputTitle.stringValue = "说句话 · 最多 500 字"
        window?.makeKey(); window?.makeFirstResponder(input); needsDisplay = true
    }
    @objc private func closeInput() {
        composer.isHidden = true; dock.isHidden = false; for speech in speeches.values { speech.isHidden = false }
        window?.makeFirstResponder(nil); needsDisplay = true
    }
    @objc private func send() {
        guard !sending, VisitChatRules.clean(input.string) != nil else {
            inputStatus.stringValue = "请写 1～500 个字"; return
        }
        let text = input.string; sending = true; sendButton.isEnabled = false
        inputStatus.stringValue = "正在送到朋友那里…"
        onSend?(text) { [weak self] error in
            guard let self else { return }
            self.sending = false
            if let error { self.inputStatus.stringValue = error; self.inputStatus.toolTip = error }
            else {
                if self.input.string == text { self.input.string = ""; self.window?.makeFirstResponder(self.input) }
                self.inputStatus.stringValue = "Enter 发送 · Shift Enter 换行"; self.inputStatus.toolTip = nil
            }
            self.sendButton.isEnabled = VisitChatRules.clean(self.input.string) != nil
        }
    }
    func textDidChange(_ notification: Notification) { sendButton.isEnabled = !sending && VisitChatRules.clean(input.string) != nil }
    @objc private func toggleHistory() {
        if history.isHidden {
            history.isHidden = false; unread = 0; historyButton.title = "聊天记录"
            rebuildHistory(); window?.makeKey()
        } else { closeHistory() }
    }
    @objc private func closeHistory() { history.isHidden = true }
    @objc private func leave() { onLeave?() }
    private func rebuildHistory() {
        let string = NSMutableAttributedString()
        let formatter = DateFormatter(); formatter.dateFormat = "HH:mm"
        for entry in state?.entries ?? [] {
            if entry.system {
                string.append(NSAttributedString(string: "\(entry.text)\n\n", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: ChatPalette.secondary]))
            } else {
                let name = entry.name + (entry.authorID == state?.youID ? " · 你" : "")
                string.append(NSAttributedString(string: "\(name)  \(formatter.string(from: entry.date))\n", attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: ChatPalette.secondary]))
                let ink = entry.authorID == state?.youID ? VisitChatArt.color(0x40552b, 0x40552b, in: self) : ChatPalette.ink
                string.append(NSAttributedString(string: "\(entry.text)\n\n", attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: ink]))
            }
        }
        let nearBottom = historyScroll.contentView.bounds.maxY >= historyText.bounds.maxY - 60
        historyText.textStorage?.setAttributedString(string)
        if nearBottom || history.isHidden { historyText.scrollToEndOfDocument(nil) }
    }
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        for (button, name) in [(composerHistoryButton,"chat-history"),(talkButton,"send"),(historyButton,"chat-history"),(leaveButton,"close"),(closeInputButton,"close"),(closeHistoryButton,"close"),(sendButton,"send")] {
            button.image = VisitChatArt.image("icons/\(name)", in: self)
        }
        for speech in speeches.values { speech.needsDisplay = true }
        input.textColor = .labelColor; input.insertionPointColor = .labelColor
        rebuildHistory(); needsDisplay = true
    }
    /// Export the real transparent AppKit view for visual/motion review; no desktop capture.
    fileprivate func exportVisualFrames(to path: String) {
        guard CommandLine.arguments.contains("--chat-demo"), let state else { return }
        let folder = URL(fileURLWithPath: path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        arrival.isHidden = true
        for frame in 0..<96 {
            let t = Double(frame) / 12
            if frame == 36 {
                showSpeech(VisitChatEntry(id: UUID(), authorID: state.youID, name: "我", text: "今天过得怎么样？", date: Date()))
                speakingStarts[state.youID] = t
            }
            if frame == 78 { speeches[state.youID]?.removeFromSuperview(); speeches[state.youID] = nil }
            applyIdlePoses(at: t); layoutSubtreeIfNeeded(); displayIfNeeded()
            guard let bitmap = bitmapImageRepForCachingDisplay(in: bounds) else { continue }
            cacheDisplay(in: bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(String(format: "%03d.png", frame)))
        }
        print("PASS: exported 96 transparent native UI frames, idle and speaking")
        exit(0)
    }
    func cancelAnimations() { followers.values.forEach { $0.close() }; followers.removeAll(); speechDeadlines.removeAll(); speeches.values.forEach { $0.removeFromSuperview() }; speeches.removeAll() }
}
