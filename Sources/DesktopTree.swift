import AppKit

final class DesktopTree {
    unowned let rest: DesktopRest
    let view = TreeView(frame: R(x: 0, y: 0, width: 264, height: 338))
    let window: NSPanel
    private let url: URL
    private(set) var trip: TreeTrip?
    private(set) var due: Double
    private(set) var warning = -Double.infinity
    private var lastDraw = -Double.infinity
    var reduced: Bool { rest.pond.reduced }
    var goal: P { window.convertPoint(toScreen: view.convert(TreeTrip.floor, to: nil)) }
    var swing: CGFloat { reduced ? 0 : (trip?.swing ?? 0) + 0.045 * sin(rest.time * 2.7) }
    static func ball(at angle: CGFloat) -> P {
        point(TreeTrip.pivot.x + TreeTrip.cord * sin(angle), TreeTrip.pivot.y + TreeTrip.cord * cos(angle))
    }
    private var initial: P {
        let origin = point(rest.home.x + 918 - 132, rest.home.y - 26)
        if let screen = rest.pond.window?.screen, origin.x + 264 > screen.visibleFrame.maxX {
            return point(screen.visibleFrame.maxX - 274, rest.home.y + 185)
        }
        return origin
    }
    init(_ rest: DesktopRest) {
        self.rest = rest
        due = rest.pond.now + .random(in: 16...28)
        url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("tree-position.json")
        window = DesktopItemPanel(view)
        view.tree = self
        let origin = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(P.self, from: $0) }
        move(origin ?? initial, on: nil)
        window.orderFrontRegardless()
    }
    func move(_ pos: P, on screen: NSScreen?) {
        let center = point(pos.x + 132, pos.y + 80)
        guard
            let display = screen ?? NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? rest.pond.window?.screen ?? NSScreen.main
        else { return }
        let f = display.visibleFrame.insetBy(dx: 2, dy: 2)
        window.setFrameOrigin(
            point(
                min(max(pos.x, f.minX), f.maxX - view.bounds.width).rounded(),
                min(max(pos.y, f.minY), f.maxY - view.bounds.height).rounded()))
    }
    func save() {
        do { try JSONEncoder().encode(window.frame.origin).write(to: url, options: .atomic) } catch {
            warning = rest.pond.now + 3
        }
    }
    func reset() {
        move(initial, on: rest.pond.window?.screen)
        save()
    }
    func update(_ now: Double) {
        view.capture(NSEvent.mouseLocation)
        if now - lastDraw > 0.08 || trip != nil {
            lastDraw = now
            view.needsDisplay = true
        }
    }
    func start(sleep: Bool) {
        trip = TreeTrip(sleep: sleep, reduced: reduced, raised:rest.pond.store.profile.upgraded("tree"))
        view.needsDisplay = true
    }
    func leave() { trip?.leave() }
    func sleep() { trip?.requestSleep() }
    func step(_ dt: Double, tired: Bool) {
        if !view.dragging { trip?.advance(dt, reduced: reduced, tired: tired) }
    }
    func finish() {
        trip = nil
        view.needsDisplay = true
        due = rest.pond.now + .random(in: 52...94)
    }
}

final class TreeView: NSView {
    weak var tree: DesktopTree?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var grab: (cursor: P, origin: P, sleep: Bool)?
    private var over = false
    private var top = false
    private(set) var dragging = false
    var held: Bool { grab != nil }
    private func hit(_ p: P) -> Bool {
        guard let tree else { return false }
        if tree.rest.pond.store.profile.upgraded("tree") && R(x:151,y:52,width:76,height:21).contains(p) { return true }
        if R(x: 105, y: 76, width: 130, height: 38).contains(p)
            || R(x: 170, y: 109, width: 28, height: 122).contains(p)
            || R(x: 54, y: 193, width: 120, height: 20).contains(p)
            || R(x: 75, y: 210, width: 28, height: 103).contains(p)
            || R(x: 121, y: 227, width: 103, height: 84).contains(p)
            || R(x: 30, y: 306, width: 205, height: 18).contains(p)
        {
            return true
        }
        let b = DesktopTree.ball(at: tree.swing)
        if hypot(b.x - p.x, b.y - p.y) < 15 { return true }
        if tree.rest.keyboard == nil, let trip = tree.trip {
            let center =
                trip.stage == .climb ? point(trip.feet.x - 24, trip.feet.y) : point(trip.feet.x, trip.feet.y - 24)
            return NSBezierPath(ovalIn: oval(center.x, center.y, 38, 30)).contains(p)
        }
        return false
    }
    func capture(_ cursor: P) {
        guard let w = window else { return }
        let p = convert(w.convertPoint(fromScreen: cursor), from: nil)
        let inside = hit(p)
        if inside != over || (inside && top != (p.y < 115)) { needsDisplay = true }
        over = inside
        top = p.y < 115
        let ignore = !held && !over
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
    }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let w = window, hit(p) else { return }
        grab = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin, p.y < 115)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window, let tree, let grab else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - grab.cursor.x
        let dy = p.y - grab.cursor.y
        guard dragging || hypot(dx, dy) > 4 else { return }
        dragging = true
        tree.move(
            point(grab.origin.x + dx, grab.origin.y + dy),
            on: NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? w.screen)
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            grab = nil
            dragging = false
            needsDisplay = true
        }
        guard let grab, let tree else { return }
        if dragging { tree.save() } else { tree.rest.callTree(sleep: grab.sleep) }
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = tree?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: R) {
        guard let tree, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = over && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let rest = tree.rest
        let art = WaterArt(ctx, rest.time)
        art.tower(tree.swing)
        if rest.keyboard == nil, let trip = tree.trip { art.treeCat(trip, reduced: tree.reduced) }
        art.cushionSeam()
        let warning = rest.pond.now < tree.warning
        if warning || (!rest.arranging && over && !dragging && tree.trip == nil) {
            let r = oval(151, 48, 90, 12)
            let tip =
                rest.phase == .toTree
                ? "点击取消" : rest.away || !rest.canLeave ? "等猫咪空闲再来吧" : top ? "点软垫睡觉 · 拖动摆放" : "点一下爬架 · 拖动摆放"
            A.round(r, 12, A.color(0xfffae9, 0.98), true, A.color(0x795333))
            A.text(warning ? "位置未能保存" : tip, r, 11)
        }
    }
}
