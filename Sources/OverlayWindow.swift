import Foundation
import AppKit

final class CatCanvasView: NSView {
    let physics = CatPhysics()
    var onRequestPermission: (() -> Void)?
    var onRightClickMenu: ((NSEvent) -> Void)?

    private var lastHoverCanvasPt: CGPoint?
    private var isDragging = false
    private var dragStartScreenPt: CGPoint = .zero
    private var dragStartWindowOrigin: CGPoint = .zero
    private var isShowingOpenHand = false
    private var desktopHover = false
    func resetDesktopHover() {
        if desktopHover { desktopHover = false; needsDisplay = true }
    }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        let scaleX = bounds.width / CatPhysics.canvasSize.width
        let scaleY = bounds.height / CatPhysics.canvasSize.height
        ctx.saveGState()
        ctx.scaleBy(x: scaleX, y: scaleY)

        let status = InputEngine.shared.status
        let highlight = physics.desktopHomeActive && desktopHover && !isDragging
        DesktopHover.begin(ctx, active: highlight)
        CatRenderer.draw(in: ctx, physics: physics, showPermissionPill: status.needsAttention,
                         permissionPillText: status.permissionPillText)
        DesktopHover.end(ctx, active: highlight)

        ctx.restoreGState()
    }

    func canvasPoint(fromScreenPoint screenPt: CGPoint) -> CGPoint? {
        guard let win = window else { return nil }
        let frame = win.frame
        guard frame.contains(screenPt) else { return nil }
        let localX = (screenPt.x - frame.minX) / frame.width * CatPhysics.canvasSize.width
        // Convert bottom-up screen Y to flipped top-down canvas Y
        let localY = (frame.maxY - screenPt.y) / frame.height * CatPhysics.canvasSize.height
        return CGPoint(x: localX, y: localY)
    }

    /// Called on every 60fps tick to handle smart click-through AND petting strokes.
    func updateHoverAndClickThrough(at screenPt: CGPoint = NSEvent.mouseLocation) {
        guard let win = window else { return }

        if isDragging {
            win.ignoresMouseEvents = false
            return
        }

        guard let pt = canvasPoint(fromScreenPoint: screenPt) else {
            resetDesktopHover()
            lastHoverCanvasPt = nil
            if !win.ignoresMouseEvents {
                win.ignoresMouseEvents = true
            }
            resetCursorIfNeeded()
            return
        }

        let zone = CatRenderer.hitTest(point: pt, physics: physics, showPermissionPill: InputEngine.shared.status.needsAttention)
        let enabled = !CatSettings.shared.fullClickThrough || NSEvent.modifierFlags.contains(.option)
        let highlight = physics.desktopHomeActive && zone != .none && (enabled || zone == .permissionPill)
        if desktopHover != highlight { desktopHover = highlight; needsDisplay = true }

        // Petting triggers strictly on the cat's head (never on keyboard or torso)!
        if zone == .head {
            if let prev = lastHoverCanvasPt {
                let delta = hypot(pt.x - prev.x, pt.y - prev.y)
                if delta > 1.2 && delta < 80 {
                    physics.registerPetStroke(canvasPoint: pt, delta: delta, isHead: true)
                }
            }
            lastHoverCanvasPt = pt
        } else {
            lastHoverCanvasPt = nil
        }

        // Smart Click-Through logic (hold Option ⌥ to temporarily unlock Full Click-Through!)
        let optionHeld = NSEvent.modifierFlags.contains(.option)
        if CatSettings.shared.fullClickThrough && !optionHeld {
            // Keep permission pill clickable only if permission isn't granted yet
            win.ignoresMouseEvents = (zone != .permissionPill)
            resetCursorIfNeeded()
        } else {
            let shouldCapture = (zone != .none)
            if win.ignoresMouseEvents == shouldCapture {
                win.ignoresMouseEvents = !shouldCapture
            }
            if zone == .head || zone == .body {
                if !isShowingOpenHand {
                    NSCursor.openHand.set()
                    isShowingOpenHand = true
                }
            } else if zone == .permissionPill {
                NSCursor.pointingHand.set()
                isShowingOpenHand = false
            } else {
                resetCursorIfNeeded()
            }
        }
    }

    private func resetCursorIfNeeded() {
        if isShowingOpenHand {
            NSCursor.arrow.set()
            isShowingOpenHand = false
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let win = window else { return }
        let screenPt = NSEvent.mouseLocation
        let showPill = InputEngine.shared.status.needsAttention

        if let pt = canvasPoint(fromScreenPoint: screenPt) {
            let zone = CatRenderer.hitTest(point: pt, physics: physics, showPermissionPill: showPill)
            if zone == .permissionPill {
                onRequestPermission?()
                return
            }
        }

        isDragging = true
        dragStartScreenPt = screenPt
        dragStartWindowOrigin = win.frame.origin
        NSCursor.closedHand.set()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDragging, let win = window else { return }
        let currentScreenPt = NSEvent.mouseLocation
        let newOrigin = CGPoint(
            x: dragStartWindowOrigin.x + (currentScreenPt.x - dragStartScreenPt.x),
            y: dragStartWindowOrigin.y + (currentScreenPt.y - dragStartScreenPt.y)
        )
        win.setFrameOrigin(newOrigin)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDragging, let win = window else { return }
        isDragging = false
        NSCursor.openHand.set()
        // Save position
        UserDefaults.standard.set(Double(win.frame.origin.x), forKey: "CoolCat.PosX")
        UserDefaults.standard.set(Double(win.frame.origin.y), forKey: "CoolCat.PosY")
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClickMenu?(event)
    }
}

final class OverlayWindow: NSPanel {
    let catView = CatCanvasView()

    init() {
        let scale = CatSettings.shared.scale
        let size = CGSize(
            width: CatPhysics.canvasSize.width * scale,
            height: CatPhysics.canvasSize.height * scale
        )
        let origin = OverlayWindow.initialOrigin(for: size)

        super.init(
            contentRect: CGRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true

        applyWindowLevelAndBehavior()

        catView.frame = CGRect(origin: .zero, size: size)
        catView.autoresizingMask = [.width, .height]
        contentView = catView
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

    func applyScale(_ newScale: CGFloat) {
        CatSettings.shared.scale = newScale
        let oldFrame = frame
        let newSize = CGSize(
            width: CatPhysics.canvasSize.width * newScale,
            height: CatPhysics.canvasSize.height * newScale
        )
        // Anchor bottom-center so scaling feels grounded
        let newOrigin = CGPoint(
            x: oldFrame.midX - newSize.width * 0.5,
            y: oldFrame.minY
        )
        setFrame(CGRect(origin: newOrigin, size: newSize), display: true)
        UserDefaults.standard.set(Double(newOrigin.x), forKey: "CoolCat.PosX")
        UserDefaults.standard.set(Double(newOrigin.y), forKey: "CoolCat.PosY")
    }

    func resetPosition() {
        let origin = OverlayWindow.defaultOrigin(for: frame.size)
        setFrameOrigin(origin)
        UserDefaults.standard.set(Double(origin.x), forKey: "CoolCat.PosX")
        UserDefaults.standard.set(Double(origin.y), forKey: "CoolCat.PosY")
    }

    private static func initialOrigin(for size: CGSize) -> CGPoint {
        let d = UserDefaults.standard
        if d.object(forKey: "CoolCat.PosX") != nil && d.object(forKey: "CoolCat.PosY") != nil {
            let x = CGFloat(d.double(forKey: "CoolCat.PosX"))
            let y = CGFloat(d.double(forKey: "CoolCat.PosY"))
            let saved = CGPoint(x: x, y: y)
            // Ensure saved origin is still on a connected display
            let rect = CGRect(origin: saved, size: size)
            if NSScreen.screens.contains(where: { $0.frame.intersects(rect) }) {
                return saved
            }
        }
        return defaultOrigin(for: size)
    }

    private static func defaultOrigin(for size: CGSize) -> CGPoint {
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(
            x: screen.maxX - size.width - 28,
            y: screen.minY + 18
        )
    }
}

/// 暹罗猫动作验收用独立浮窗。沿用主时钟，不切换当前猫咪或启动第二套输入监听。
final class SiamesePreviewView: NSView {
    private var start = CACurrentMediaTime()
    private enum Demo { case actions, peek, slowPeek, sit, slowSit, jump, slowJump, run, slowRun, walk, sequence, lookAtTail, slowBlink, patMouse, lick, knead, lookAround, stretch, yawn, nuzzle, petting, typing, none }
    private var demo: Demo = .actions
    private var reviewingClimbAndWave = true
    private var selectedAction: SiameseAction?
    private var slowActions = false
    private var peeking: Bool { demo == .peek || demo == .slowPeek }
    private var peekHome: NSPoint?
    private var peekEdge: SiamesePeek.Edge?
    private var peekPinned = false
    private var peekInteraction = SiamesePeek.Interaction()
    private var peekFrame: SiamesePeek?
    private var sitting: Bool { demo == .sit || demo == .slowSit }
    private var jumping: Bool { demo == .jump || demo == .slowJump }
    private var jumpFacing: CGFloat = -1
    private var originalSize = CGSize.zero
    private var running: Bool { demo == .run || demo == .slowRun }
    private var moving: Bool { running || demo == .walk }
    private struct Route {
        let cycles: Int
        let origin, facing, scale: CGFloat
        var elapsed: CGFloat = 0
        var residual: CGFloat = 0
    }
    private var route: Route?

    // Move just this panel, leaving the real desktop pet, visitors and
    // their positions alone. Round the window, retain fractional paw travel.
    func tickPreview() {
        if peeking, let panel = window {
            tickPeek(panel)
        }
        if moving, let panel = window {
            if route == nil {
                let frame = panel.frame
                let screen = panel.screen?.visibleFrame ?? frame
                let left = max(0, frame.minX - screen.minX)
                let right = max(0, screen.maxX - frame.maxX)
                let length = running ? SiameseRun.strideLength : SiameseWalk.strideLength
                let room = max(left, right)
                // Leave space for extended paws and tail. On a short desktop
                // use one smaller stride without changing the contact timing.
                var unit = min(bounds.width / (running ? 244 : 212), bounds.height / 190) * 0.91
                if running, room > 0 { unit = min(unit, room / (length + 1)) }
                let cycles = unit > 0 ? min(3, Int(room / (unit * length))) : 0
                route = Route(cycles: cycles, origin: frame.minX, facing: left >= right ? -1 : 1, scale: unit)
                start = CACurrentMediaTime()
            }
            if var step = route {
                step.elapsed = demo == .slowRun ? elapsed / 3 : elapsed
                let distance = running ? SiameseRun(cycles: step.cycles).distance(at: step.elapsed)
                    : SiameseWalk(cycles: step.cycles).pose(at: step.elapsed).distance
                let x = step.origin + step.facing * step.scale * distance
                if panel.frame.minX != x.rounded() {
                    panel.setFrameOrigin(NSPoint(x: x.rounded(), y: panel.frame.minY))
                }
                step.residual = x - panel.frame.minX
                route = step
            }
        }
        needsDisplay = true
    }

    private func tickPeek(_ panel: NSWindow) {
        let now = elapsed
        // Show all three edges once. Leave a face at the bottom to
        // interact with and right-click instead of leaving an empty panel.
        let time = demo == .slowPeek ? now / 3 : now
        let pose = SiamesePeek(at: time)
        if !peekPinned, peekEdge != pose.edge, let screen = panel.screen?.visibleFrame {
            let frame = panel.frame
            if peekHome == nil { peekHome = frame.origin }
            let x: CGFloat
            let y: CGFloat
            switch pose.edge {
            case .bottom:
                x = screen.midX - frame.width / 2
                y = screen.minY
            case .left, .right:
                x = pose.edge == .left ? screen.minX : screen.maxX - frame.width
                y = screen.midY - frame.height / 2
            }
            panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
            peekEdge = pose.edge
        }
        let cursor = NSEvent.pressedMouseButtons == 0 ? convert(panel.mouseLocationOutsideOfEventStream, from: nil) : nil
        peekInteraction.update(at: now, pose: pose, cursor: cursor, bounds: bounds)
        peekFrame = SiamesePeek(at: time, tracking: peekInteraction.tracking, shy: peekInteraction.shy)
    }

    private var lick: SiameseLickPaw?
    private var motion: SiameseIdleMotion?
    private var motionStart: CGFloat = 0
    private var knead: SiameseKnead?
    private var lookAround: SiameseLookAround?
    private var stretch: SiameseStretch?
    private var yawn: SiameseYawn?
    private var nuzzle: SiameseNuzzle?
    private var typing = SiameseTyping()
    private var petting = SiamesePetting()
    private var lastTouch: CGPoint?
    private var elapsed: CGFloat { CGFloat(CACurrentMediaTime() - start) }

    // Keep the three-part review playing while the main pet responds
    // to typing. Individual replays remain interactive throughout.
    private func updateSequence(at now: CGFloat) {
        guard demo == .sequence else { return }
        let duration = SiameseIdle.duration
        let actions = SiameseIdleMotion.Action.allCases
        let index = Int(now / duration)
        guard index < actions.count else {
            motion = nil
            demo = .none
            return
        }
        if motion?.action != actions[index] {
            motion = SiameseIdleMotion(actions[index])
            motionStart = CGFloat(index) * duration
        }
    }

    func press(_ key: PhysicalKey) {
        let now = elapsed
        updateSequence(at: now)
        guard !moving, !jumping, !sitting, !peeking, demo != .actions, demo != .sequence else { return }
        motion?.interrupt(at: now - motionStart)
        if demo == .typing { typing = .demo(at: now) }
        demo = .none
        nuzzle?.interrupt(at: now)
        yawn?.interrupt(at: now)
        stretch?.interrupt(at: now)
        lookAround?.interrupt(at: now)
        knead?.interrupt(at: now)
        lick?.interrupt(at: now)
        typing.press(key, at: now)
    }

    private func restart(_ action: Demo) {
        start = CACurrentMediaTime()
        lastTouch = nil
        petting = SiamesePetting()
        typing = SiameseTyping()
        route = nil
        motionStart = 0
        switch action {
        case .sequence, .lookAtTail: motion = SiameseIdleMotion(.lookAtTail)
        case .slowBlink: motion = SiameseIdleMotion(.slowBlink)
        case .patMouse: motion = SiameseIdleMotion(.patMouse)
        default: motion = nil
        }
        lick = action == .lick ? SiameseLickPaw() : nil
        knead = action == .knead ? SiameseKnead() : nil
        lookAround = action == .lookAround ? SiameseLookAround() : nil
        stretch = action == .stretch ? SiameseStretch() : nil
        yawn = action == .yawn ? SiameseYawn() : nil
        nuzzle = action == .nuzzle ? SiameseNuzzle() : nil
        if peeking {
            if let origin = peekHome { window?.setFrameOrigin(origin) }
            peekHome = nil
            peekPinned = false
            peekEdge = nil
            peekFrame = nil
            peekInteraction = SiamesePeek.Interaction()
        }
        let wasJumping = jumping
        demo = action
        if jumping != wasJumping { fitPreview() }
    }

    // Keep the landing surface stationary. A wider transparent panel fits
    // the whole arc without moving the desktop pet or changing its size.
    private func fitPreview() {
        guard let panel = window, let screen = panel.screen?.visibleFrame else { return }
        let frame = panel.frame
        var size = originalSize
        if jumping {
            jumpFacing = frame.midX >= screen.midX ? -1 : 1
            let stage = SiameseJump.stage
            let scale = min(0.91 * originalSize.width / 244 / SiameseRun.units,
                            screen.width / stage.width, screen.height / stage.height)
            size = CGSize(width: ceil(stage.width * scale), height: ceil(stage.height * scale))
        }
        let x = jumpFacing < 0 ? frame.maxX - size.width : frame.minX
        let origin = NSPoint(x: max(screen.minX, min(x, screen.maxX - size.width)),
                             y: max(screen.minY, min(frame.minY, screen.maxY - size.height)))
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    @objc private func replayActions(_ sender: NSMenuItem) {
        reviewingClimbAndWave = sender.tag == -1
        selectedAction = SiameseAction(rawValue: sender.tag)
        restart(.actions)
    }

    @objc private func toggleActionSpeed() {
        if demo == .actions {
            let now = CACurrentMediaTime()
            start = now - (now - start) * (slowActions ? 1.0 / 3.0 : 3.0)
            slowActions.toggle()
        } else {
            slowActions = true
            restart(.actions)
        }
    }

    @objc private func replayPeek() { restart(.peek) }
    @objc private func replaySlowPeek() { restart(.slowPeek) }
    @objc private func replaySit() { restart(.sit) }
    @objc private func replaySlowSit() { restart(.slowSit) }
    @objc private func replayJump() { restart(.jump) }
    @objc private func replaySlowJump() { restart(.slowJump) }
    @objc private func replayRun() { restart(.run) }
    @objc private func replaySlowRun() { restart(.slowRun) }
    @objc private func replayWalk() { restart(.walk) }
    @objc private func replaySequence() { restart(.sequence) }
    @objc private func replayTail() { restart(.lookAtTail) }
    @objc private func replayBlink() { restart(.slowBlink) }
    @objc private func replayMouse() { restart(.patMouse) }
    @objc private func replayLick() { restart(.lick) }
    @objc private func replayKnead() { restart(.knead) }
    @objc private func replayLookAround() { restart(.lookAround) }
    @objc private func replayStretch() { restart(.stretch) }
    @objc private func replayYawn() { restart(.yawn) }
    @objc private func replayNuzzle() { restart(.nuzzle) }
    @objc private func replayPetting() { restart(.petting) }
    @objc private func replayTyping() { restart(.typing) }

    var dismiss: (() -> Void)?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let now = elapsed
        updateSequence(at: now)
        if demo == .actions {
            let clock = slowActions ? now / 3 : now
            let frame: SiameseActionFrame
            if reviewingClimbAndWave {
                let split = SiameseAction.climb.duration
                let t = clock.truncatingRemainder(dividingBy: split + SiameseAction.wave.duration)
                frame = t < split ? SiameseAction.climb.frame(at: t) : SiameseAction.wave.frame(at: t - split)
            } else {
                let duration = selectedAction?.duration ?? SiameseAction.duration
                frame = SiameseAction.replay(at: clock.truncatingRemainder(dividingBy: duration), only: selectedAction)
            }
            let fade = min(frame.time, frame.action.duration - frame.time) / 0.12
            if fade < 1 {
                ctx.saveGState()
                ctx.setAlpha(max(0, fade))
                ctx.beginTransparencyLayer(auxiliaryInfo: nil)
                frame.draw(in: ctx, bounds: bounds)
                ctx.endTransparencyLayer()
                ctx.restoreGState()
            } else {
                frame.draw(in: ctx, bounds: bounds)
            }
            return
        }
        if peeking {
            peekFrame?.draw(in: ctx, bounds: bounds)
            return
        }
        if sitting {
            let time = demo == .slowSit ? now / 3 : now
            SiameseSit(at: time).draw(in: ctx, bounds: bounds)
            return
        }
        if jumping {
            let time = demo == .slowJump ? now / 3 : now
            SiameseJump(at: time).draw(in: ctx, bounds: bounds, facing: jumpFacing)
            return
        }
        if moving {
            guard let step = route else { return }
            let feet = CGPoint(x: bounds.midX + step.residual, y: bounds.maxY - 12 * step.scale)
            if running {
                let pose = SiameseRun(cycles: step.cycles).pose(at: step.elapsed)
                SiameseRunArt.draw(in: ctx, feet: feet, scale: step.scale, facing: step.facing,
                                    time: step.elapsed, pose: pose)
            } else {
                let pose = SiameseWalk(cycles: step.cycles).pose(at: step.elapsed)
                SiameseWalkArt.draw(in: ctx, feet: feet, scale: step.scale, facing: step.facing,
                                     time: step.elapsed, pose: pose)
            }
            return
        }
        let keys = demo == .typing ? SiameseTyping.demo(at: now) : typing
        let pointer = window.flatMap { panel -> CGPoint? in
            guard demo != .sequence, NSEvent.pressedMouseButtons == 0, !NSApp.isHidden else { return nil }
            return convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        }
        let touched = SiameseIdle.draw(in: ctx, bounds: bounds, time: now,
                                       typing: keys.pose(at: now), pet: petting.current,
                                       nuzzle: nuzzle?.pose(at: now) ?? .init(),
                                       yawn: yawn?.pose(at: now) ?? .init(),
                                       stretch: stretch?.pose(at: now) ?? .init(),
                                       lookAround: lookAround?.pose(at: now) ?? .init(),
                                       knead: knead?.pose(at: now) ?? .init(),
                                       lick: lick?.pose(at: now) ?? .init(),
                                       motion: motion?.pose(at: now - motionStart) ?? .init(), cursor: pointer,
                                       keyboard: CatSettings.shared.keyboardTheme, showLegends: CatSettings.shared.showKeyLegends)
        if demo == .petting, let touched, let lastTouch,
           hypot(touched.x - lastTouch.x, touched.y - lastTouch.y) > 1 {
            demo = .none
            petting.sample(nil, at: now)
        }
        lastTouch = touched
        let point = demo == .petting ? SiamesePetting.demoPoint(at: now) : touched
        if petting.sample(point, at: now) {
            nuzzle?.interrupt(at: now)
            yawn?.interrupt(at: now)
            stretch?.interrupt(at: now)
            lookAround?.interrupt(at: now)
            knead?.interrupt(at: now)
            lick?.interrupt(at: now)
            motion?.interrupt(at: now - motionStart)
            if demo == .typing {
                typing = keys
                demo = .none
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { dismiss?() }
        else if let panel = window {
            let origin = panel.frame.origin
            panel.performDrag(with: event)
            if peeking, panel.frame.origin != origin {
                peekPinned = true
                peekHome = panel.frame.origin
            }
            if moving, panel.frame.origin != origin {
                // Dropping the preview starts a new route on the new screen.
                route = nil
            }
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let pair = menu.addItem(withTitle: "连播攀爬和挥手", action: #selector(replayActions(_:)), keyEquivalent: "")
        pair.target = self
        pair.tag = -1
        pair.state = demo == .actions && reviewingClimbAndWave ? .on : .off
        let all = menu.addItem(withTitle: "连播动作 18–31", action: #selector(replayActions(_:)), keyEquivalent: "")
        all.target = self
        all.tag = 0
        all.state = demo == .actions && !reviewingClimbAndWave && selectedAction == nil ? .on : .off
        let list = NSMenu()
        for action in SiameseAction.allCases {
            let item = list.addItem(withTitle: "\(action.rawValue) · \(action.title)",
                                    action: #selector(replayActions(_:)), keyEquivalent: "")
            item.target = self
            item.tag = action.rawValue
            item.state = demo == .actions && selectedAction == action ? .on : .off
        }
        menu.addItem(withTitle: "单个动作循环", action: nil, keyEquivalent: "").submenu = list
        let slow = menu.addItem(withTitle: "慢放动作 18–31（1/3 速度）", action: #selector(toggleActionSpeed), keyEquivalent: "")
        slow.target = self
        slow.state = demo == .actions && slowActions ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: "重播偷看（底边、左侧、右侧）", action: #selector(replayPeek), keyEquivalent: "").target = self
        menu.addItem(withTitle: "慢放偷看（1/3 速度）", action: #selector(replaySlowPeek), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播坐下", action: #selector(replaySit), keyEquivalent: "").target = self
        menu.addItem(withTitle: "慢放坐下（1/3 速度）", action: #selector(replaySlowSit), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播跳跃", action: #selector(replayJump), keyEquivalent: "").target = self
        menu.addItem(withTitle: "慢放跳跃（1/3 速度）", action: #selector(replaySlowJump), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播跑步", action: #selector(replayRun), keyEquivalent: "").target = self
        menu.addItem(withTitle: "慢放跑步（1/3 速度）", action: #selector(replaySlowRun), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播走路（漫游与串门）", action: #selector(replayWalk), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "连播看尾巴、慢眨眼、拍拍小老鼠", action: #selector(replaySequence), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "重播看尾巴", action: #selector(replayTail), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播慢眨眼（猫咪的爱）", action: #selector(replayBlink), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播拍拍小老鼠", action: #selector(replayMouse), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播舔爪子", action: #selector(replayLick), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播踩奶", action: #selector(replayKnead), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播东张西望", action: #selector(replayLookAround), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播伸懒腰", action: #selector(replayStretch), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播打哈欠", action: #selector(replayYawn), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播撒娇动作", action: #selector(replayNuzzle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播摸头动作", action: #selector(replayPetting), keyEquivalent: "").target = self
        menu.addItem(withTitle: "重播打字动作", action: #selector(replayTyping), keyEquivalent: "").target = self
        menu.addItem(withTitle: "关闭暹罗猫预览", action: #selector(closePreview), keyEquivalent: "").target = self
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    @objc private func closePreview() { dismiss?() }

    static func makePanel(beside home: OverlayWindow) -> NSPanel {
        let anchor = home.frame
        let visible = (home.screen ?? NSScreen.main)?.visibleFrame ?? anchor
        let size = anchor.size
        let left = anchor.minX - size.width
        let x = left >= visible.minX ? left : anchor.maxX
        let frame = NSRect(x: max(visible.minX, min(x, visible.maxX - size.width)),
                           y: max(visible.minY, min(anchor.minY, visible.maxY - size.height)),
                           width: size.width, height: size.height)
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = "CoolCat · 暹罗猫动作预览"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.level = home.level
        panel.collectionBehavior = home.collectionBehavior
        let view = SiamesePreviewView(frame: NSRect(origin: .zero, size: size))
        view.toolTip = "右键选择或重播动作，拖动调整位置，双击关闭预览"
        panel.contentView = view
        view.originalSize = size
        view.fitPreview()
        return panel
    }
}
