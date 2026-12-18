import AppKit

final class WandView: NSView {
    static let anchor = point(198, 174)
    weak var toy: DesktopWand?
    var hovered = false
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        toy?.grab(w.convertPoint(toScreen: event.locationInWindow))
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window else { return }
        toy?.move(w.convertPoint(toScreen: event.locationInWindow), release: false)
    }
    override func mouseUp(with event: NSEvent) {
        guard let w = window else { return }
        toy?.move(w.convertPoint(toScreen: event.locationInWindow), release: true)
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = toy?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: R) {
        guard let toy, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = hovered && !toy.held
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        WaterArt(ctx, toy.rest.time).teaser(toy, highlight: hovered || toy.held)
        if !toy.rest.arranging && hovered && !toy.held && toy.chase == nil {
            let r = oval(136, 46, 99, 12)
            A.round(r, 12, A.color(0xfffae9, 0.98), true, A.color(0x795333))
            A.text(toy.rest.canLeave ? "拖动逗猫棒 · 往上提让猫扑" : "等猫咪玩完再来吧", r, 11)
        }
    }
}

private final class WandShadow: NSView {
    weak var toy: DesktopWand?
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: R) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let fade = min(1, (toy?.chase?.height ?? 0) / 245)
        WaterArt(ctx, 0).ellipse(oval(36, 6, 30 - 14 * fade, 4 - 1.5 * fade), 0x11243c, 0.24 - 0.12 * fade)
    }
}

final class DesktopWand {
    unowned let rest: DesktopRest
    private let view = WandView(frame: R(x: 0, y: 0, width: 246, height: 222))
    private let shadow = WandShadow(frame: R(x: 0, y: 0, width: 72, height: 12))
    let window: NSPanel
    let shadowWindow: NSPanel
    private(set) var model: FeatherWand
    private(set) var chase: WandPursuit?
    private(set) var flash = -Double.infinity
    private var offset: P?
    private var dragged = false
    private var until = -Double.infinity
    private var previousDraw = -Double.infinity
    var held: Bool { offset != nil }
    var interested: Bool { held || rest.pond.now < until }
    private static func initial(_ home: P, _ frame: R) -> P {
        let x = home.x + 1140
        if x < frame.maxX - 18 { return point(x, frame.minY + 74) }
        return point(min(frame.maxX - 20, home.x + 263), frame.minY + 124)
    }
    init(_ rest: DesktopRest, screen: NSScreen) {
        self.rest = rest
        let frame = screen.visibleFrame
        model = FeatherWand(grip: Self.initial(rest.home, frame), frame: frame)
        window = DesktopItemPanel(view)
        shadowWindow = DesktopItemPanel(shadow)
        view.toy = self
        shadow.toy = self
        place()
        window.orderFrontRegardless()
    }
    private func place() {
        window.setFrameOrigin(
            point(
                (model.grip.x - WandView.anchor.x).rounded(),
                (model.grip.y - view.bounds.height + WandView.anchor.y).rounded()))
        view.needsDisplay = true
    }
    func place(_ grip: P, on frame: R) {
        model = FeatherWand(grip: grip, frame: frame)
        place()
    }
    func reset() {
        guard let frame = (rest.pond.window?.screen ?? NSScreen.main)?.visibleFrame else { return }
        stop()
        model = FeatherWand(grip: Self.initial(rest.home, frame), frame: frame)
        place()
    }
    func updateScreen() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(model.grip) }) else {
            reset()
            return
        }
        model.move(model.grip, on: screen.visibleFrame)
        place()
    }
    func contains(_ p: P) -> Bool {
        if hypot(p.x - model.lure.x, p.y - model.lure.y) < 23 || hypot(p.x - model.bell.x, p.y - model.bell.y) < 11 {
            return true
        }
        // Include the string, not just the handle, bell and feathers.
        let ax = model.bell.x - model.tip.x, ay = model.bell.y - model.tip.y
        let px = p.x - model.tip.x, py = p.y - model.tip.y
        let u = max(0, min(1, (ax * px + ay * py) / max(1, ax * ax + ay * ay)))
        if hypot(px - u * ax, py - u * ay) < 6 { return true }
        let dx = model.grip.x - p.x
        let dy = p.y - model.grip.y
        let curve = (158 - sqrt(158 * 158 - 256 * max(0, min(94, dy)))) / 128
        let x = 80 * curve + 6 * curve * (1 - curve)
        let y = 158 * curve - 64 * curve * curve
        return hypot(dx - x, dy - y) < 12 || hypot(dx, dy) < 16
            || (dy >= 0 && dy < 35 && abs(dx - 0.56 * dy) < 10)
    }
    func capture(_ p: P) {
        let over = contains(p)
        if view.hovered != over {
            view.hovered = over
            view.needsDisplay = true
        }
        let ignore = !held && !over
        if window.ignoresMouseEvents != ignore { window.ignoresMouseEvents = ignore }
    }
    func grab(_ p: P) {
        guard contains(p) else { return }
        offset = point(model.grip.x - p.x, model.grip.y - p.y)
        dragged = false
        window.orderFrontRegardless()
        capture(p)
    }
    func move(_ p: P, release: Bool) {
        guard let offset else { return }
        let next = point(p.x + offset.x, p.y + offset.y)
        if dragged || hypot(next.x - model.grip.x, next.y - model.grip.y) > 2 {
            dragged = true
            let frame = NSScreen.screens.first(where: { $0.frame.contains(p) })?.visibleFrame ?? model.frame
            model.move(next, on: frame)
            place()
        }
        if release {
            if !dragged { model.flick(-1) }
            self.offset = nil
            until = rest.pond.now + (dragged ? 1.25 : 2.4)
            capture(p)
        }
    }
    func start(_ p: P) {
        chase = WandPursuit(from: p)
        chase?.upgraded = rest.pond.store.profile.upgraded("wand")
    }
    func stop() {
        offset = nil
        until = -Double.infinity
        chase = nil
        shadowWindow.orderOut(nil)
        view.needsDisplay = true
    }
    func tick(_ delta: Double) {
        let now = rest.pond.now
        var left = min(delta, 0.20)
        let reduced = rest.pond.reduced
        let old = chase?.hits
        while left > 0 {
            let dt = min(left, 1.0 / 120)
            model.step(dt, reduced: reduced)
            chase?.step(dt, wand: &model, interested: interested, reduced: reduced)
            left -= dt
        }
        if old != chase?.hits { flash = now }
        if let chase, chase.airborne {
            shadowWindow.setFrameOrigin(point(chase.position.x - 36, chase.position.y - chase.height - 5))
            if !shadowWindow.isVisible { shadowWindow.orderFrontRegardless() }
            shadow.needsDisplay = true
        } else if shadowWindow.isVisible {
            shadowWindow.orderOut(nil)
        }
        if held || chase != nil || now - previousDraw > 0.08 {
            view.needsDisplay = true
            previousDraw = now
        }
        capture(NSEvent.mouseLocation)
    }
}
