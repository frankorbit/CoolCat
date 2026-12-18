import AppKit

final class DesktopFountain {
    unowned let rest: DesktopRest
    let view = FountainView(frame: R(x: 0, y: 0, width: 216, height: 164))
    let window: NSPanel
    private let url: URL
    private let date: () -> Date
    private var state: FountainState
    private var unreadable = false
    private var lastDraw = -Double.infinity
    private var retry = -Double.infinity
    private(set) var warning = -Double.infinity
    private(set) var session: Drinking?
    private var initial: P { point(rest.home.x + 700 - 108, rest.home.y + 88) }
    var thirsty: Bool { date() >= state.due }
    var ready: Bool { !view.held && rest.pond.now >= retry && thirsty }
    var facing: CGFloat { rest.home.x <= window.frame.midX ? 1 : -1 }
    var goal: P { point(window.frame.midX - rest.feedingDistance(water: true) * facing, window.frame.minY + 15) }
    init(_ rest: DesktopRest, date: @escaping () -> Date) {
        self.rest = rest
        self.date = date
        url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("fountain-v1.json")
        state = FountainState(now: date())
        if FileManager.default.fileExists(atPath: url.path) {
            do { state = try JSONDecoder().decode(FountainState.self, from: Data(contentsOf: url)) } catch {
                unreadable = true
                warning = rest.pond.now + 4
            }
        }
        window = DesktopItemPanel(view)
        view.fountain = self
        move(state.origin ?? initial, on: nil)
        window.orderFrontRegardless()
    }
    func move(_ origin: P, on screen: NSScreen?) {
        let center = point(origin.x + 108, origin.y + 38)
        guard
            let display = screen ?? NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? rest.pond.window?.screen ?? NSScreen.main
        else { return }
        let f = display.visibleFrame.insetBy(dx: 2, dy: 2)
        let x = min(max(origin.x, f.minX), f.maxX - view.bounds.width)
        let y = min(max(origin.y, f.minY), f.maxY - view.bounds.height)
        window.setFrameOrigin(point(x.rounded(), y.rounded()))
    }
    private func save() {
        do {
            guard !unreadable else { throw HomeProfile.Failure.corrupt }
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
        } catch { warning = rest.pond.now + 3 }
        view.needsDisplay = true
    }
    func savePosition() {
        state.origin = window.frame.origin
        save()
    }
    func reset() {
        move(initial, on: rest.pond.window?.screen)
        savePosition()
    }
    func update(_ now: Double) {
        view.capture(NSEvent.mouseLocation)
        if session != nil || now - lastDraw > 0.06 {
            lastDraw = now
            view.needsDisplay = true
        }
    }
    // Never postpone a drink that was already due.
    func thirstSooner(in seconds: Double) {
        let earlier = date().addingTimeInterval(seconds)
        guard earlier < state.due else { return }
        state.due = earlier
        save()
    }
    func arrive() {
        session = Drinking(facing: facing, reduced: rest.pond.reduced)
    }
    func step(_ dt: Double) {
        guard let previous = session, !view.held else { return }
        session?.advance(dt)
        if !previous.satisfied && session?.satisfied == true {
            state.drink(at: date())
            rest.drank()
            save()
        }
    }
    func retarget() { session = nil }
    func stop() {
        session = nil
        retry = rest.pond.now + 10
        view.needsDisplay = true
    }
}

final class FountainView: NSView {
    weak var fountain: DesktopFountain?
    private var grab: (cursor: P, origin: P)?
    private(set) var dragging = false
    var held: Bool { grab != nil }
    private var over = false
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func hit(_ p: P) -> Bool {
        NSBezierPath(ovalIn: oval(108, 122, 45, 12)).contains(p)
            || NSBezierPath(roundedRect: R(x: 66, y: 119, width: 84, height: 34), xRadius: 14, yRadius: 14).contains(p)
            || NSBezierPath(ovalIn: oval(108, 91, 22, 17)).contains(p)
            || R(x: 88, y: 96, width: 40, height: 25).contains(p)
    }
    func capture(_ cursor: P) {
        guard let w = window else { return }
        let inside = hit(convert(w.convertPoint(fromScreen: cursor), from: nil))
        if inside != over {
            over = inside
            needsDisplay = true
        }
        let ignore = !held && !inside
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window, hit(convert(event.locationInWindow, from: nil)) else { return }
        grab = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let grab, let w = window, let fountain else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - grab.cursor.x
        let dy = p.y - grab.cursor.y
        guard dragging || hypot(dx, dy) > 4 else { return }
        dragging = true
        fountain.move(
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
        guard grab != nil, let fountain else { return }
        if dragging {
            fountain.savePosition()
        } else if hit(convert(event.locationInWindow, from: nil)) {
            fountain.rest.callFountain()
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = fountain?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: R) {
        guard let fountain, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = over && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let rest = fountain.rest
        WaterArt(ctx, rest.time).fountain(fountain, selected: over && !dragging && fountain.session == nil)
        let failed = rest.pond.now < fountain.warning
        if failed || (!rest.arranging && over && !dragging && fountain.session == nil) {
            let tip: String
            if rest.phase == .toFountain {
                tip = "点击取消"
            } else if rest.away || !rest.canLeave {
                tip = "猫咪空闲时再来吧"
            } else {
                tip = fountain.thirsty ? "口渴啦 · 点一下喝水" : "点一下喝水 · 拖动摆放"
            }
            let r = oval(108, 43, 86, 12)
            A.round(r, 12, A.color(0xfffae7, 0.98), true, A.color(0x654836))
            A.text(failed ? "饮水机状态未能保存" : tip, r, 11)
        }
    }
}
