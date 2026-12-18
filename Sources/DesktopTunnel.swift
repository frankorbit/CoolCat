import AppKit

final class DesktopTunnel {
    unowned let rest: DesktopRest
    let view = TunnelView(frame: R(x: 0, y: 0, width: 400, height: 170))
    let window: NSPanel
    private let url: URL
    private(set) var trip: TunnelTrip?
    private(set) var due: Double
    private(set) var warning = -Double.infinity
    private var selected: CGFloat?
    private var nearest: CGFloat { rest.home.x <= window.frame.midX ? 1 : -1 }
    private var direction: CGFloat { trip?.direction ?? selected ?? nearest }
    private var initial: P {
        let home = rest.home
        if let frame = rest.pond.window?.screen?.visibleFrame, home.x + 1480 < frame.maxX {
            return point(home.x + 1080, home.y - 18)
        }
        return point(home.x - 98, home.y + 104)
    }
    private func end(_ side: CGFloat) -> P {
        let p = point(TunnelTrip.center + side * TunnelTrip.approach, TunnelTrip.floor)
        return window.convertPoint(toScreen: view.convert(p, to: nil))
    }
    var entrance: P { end(-direction) }
    var exit: P { end(direction) }
    init(_ rest: DesktopRest) {
        self.rest = rest
        url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("tunnel-position.json")
        due = rest.pond.now + .random(in: 5...8)
        window = DesktopItemPanel(view)
        view.tunnel = self
        let saved = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(P.self, from: $0) }
        move(saved ?? initial, on: nil)
        window.orderFrontRegardless()
    }
    func move(_ origin: P, on screen: NSScreen?) {
        let center = point(origin.x + 200, origin.y + 60)
        guard
            let display = screen ?? NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? rest.pond.window?.screen ?? NSScreen.main
        else { return }
        // Leave space on each end for the whole cat, even at the edge of a screen.
        let f = display.visibleFrame.insetBy(dx: 2, dy: 2)
        let x = min(max(origin.x, f.minX), f.maxX - view.bounds.width)
        let y = min(max(origin.y, f.minY), f.maxY - view.bounds.height)
        window.setFrameOrigin(point(x.rounded(), y.rounded()))
    }
    func save() {
        do { try JSONEncoder().encode(window.frame.origin).write(to: url, options: .atomic) } catch {
            warning = rest.pond.now + 3
        }
        view.needsDisplay = true
    }
    func reset() {
        move(initial, on: rest.pond.window?.screen)
        save()
    }
    func update(_ now: Double) {
        view.capture(NSEvent.mouseLocation)
        if warning >= 0 && warning <= now {
            warning = -Double.infinity
            view.needsDisplay = true
        }
    }
    func select(_ side: CGFloat) {
        selected = side == 0 ? nil : -side
        view.needsDisplay = true
    }
    func enter() {
        trip = TunnelTrip(direction: direction, reduced: rest.pond.reduced)
        trip?.upgraded = rest.pond.store.profile.upgraded("tunnel")
        view.needsDisplay = true
    }
    func hurry() { trip?.hurry() }
    func step(_ dt: Double) {
        if !view.dragging { trip?.step(dt) }
        view.needsDisplay = true
    }
    func finish() {
        trip = nil
        selected = nil
        due = rest.pond.now + .random(in: 80...135)
        view.needsDisplay = true
    }
}

final class TunnelView: NSView {
    weak var tunnel: DesktopTunnel?
    private var grab: (cursor: P, origin: P, side: CGFloat)?
    private(set) var dragging = false
    var held: Bool { grab != nil }
    private var hover: CGFloat?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func hit(_ p: P) -> CGFloat? {
        for s in [-1.0, 1.0] {
            let x = TunnelTrip.center + s * TunnelTrip.port
            if NSBezierPath(ovalIn: oval(x, 110, 32, 44)).contains(p) { return s }
        }
        return R(x: 114, y: 67, width: 172, height: 86).contains(p) ? 0 : nil
    }
    func capture(_ cursor: P) {
        guard let w = window else { return }
        let part = hit(convert(w.convertPoint(fromScreen: cursor), from: nil))
        if part != hover {
            hover = part
            needsDisplay = true
        }
        let ignore = !held && part == nil
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window, let side = hit(convert(event.locationInWindow, from: nil)) else { return }
        grab = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin, side)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let grab, let w = window, let tunnel else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - grab.cursor.x
        let dy = p.y - grab.cursor.y
        guard dragging || hypot(dx, dy) > 4 else { return }
        dragging = true
        tunnel.move(
            point(grab.origin.x + dx, grab.origin.y + dy),
            on: NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? w.screen)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            grab = nil
            dragging = false
            needsDisplay = true
        }
        guard let grab, let tunnel else { return }
        if dragging {
            tunnel.save()
        } else if hit(convert(event.locationInWindow, from: nil)) != nil {
            tunnel.rest.callTunnel(from: grab.side)
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = tunnel?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: R) {
        guard let tunnel, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = hover != nil && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let rest = tunnel.rest
        WaterArt(ctx, rest.time).tunnel(tunnel.trip, drawCat: rest.keyboard == nil, highlight: dragging || tunnel.trip != nil ? nil : hover)
        let failed = rest.pond.now < tunnel.warning
        if failed || (!rest.arranging && hover != nil && !dragging && tunnel.trip == nil) {
            let tip: String
            if rest.phase == .toTunnel {
                tip = "点击取消"
            } else if rest.away || !rest.canLeave {
                tip = "等猫咪空闲时再来吧"
            } else {
                tip = hover == 0 ? "点一下钻隧道 · 拖动摆放" : "从这头钻进去 · 拖动摆放"
            }
            let r = oval(200, 39, 89, 12)
            A.round(r, 12, A.color(0xfffae7, 0.98), true, A.color(0x553451))
            A.text(failed ? "位置未能保存" : tip, r, 11)
        }
    }
}
