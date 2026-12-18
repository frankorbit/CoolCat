import AppKit

final class DesktopScratch: MovableDesktopItem {
    unowned let rest: DesktopRest
    let view = ScratchView(frame: R(x: 0, y: 0, width: 206, height: 154))
    let window: NSPanel
    private let url: URL
    private(set) var visit: ScratchVisit?
    private(set) var due: Double
    private(set) var warning = -Double.infinity
    private var initial: P { point(rest.home.x + 217 - 103, rest.home.y - 14) }
    private var facing: CGFloat { visit?.facing ?? (rest.home.x <= window.frame.midX ? 1 : -1) }
    var goal: P { point(window.frame.midX - 57 * facing, window.frame.minY + 14) }
    init(_ rest: DesktopRest) {
        self.rest = rest
        url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("scratch-position.json")
        due = rest.pond.now + .random(in: 9...14)
        window = DesktopItemPanel(view)
        view.item = self
        let saved = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(P.self, from: $0) }
        move(saved ?? initial, on: nil)
        window.orderFrontRegardless()
    }
    func move(_ origin: P, on preferred: NSScreen?) {
        let center = point(origin.x + 103, origin.y + 36)
        guard
            let display = preferred ?? NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? rest.pond.window?.screen ?? NSScreen.main
        else { return }
        let f = display.visibleFrame.insetBy(dx: 2, dy: 2)
        let x = min(max(origin.x, f.minX), f.maxX - view.bounds.width)
        let y = min(max(origin.y, f.minY), f.maxY - view.bounds.height)
        window.setFrameOrigin(point(x.rounded(), y.rounded()))
    }
    func activate() { rest.callScratch() }
    func save() {
        do {
            try JSONEncoder().encode(window.frame.origin).write(to: url, options: .atomic)
        } catch { warning = rest.pond.now + 3 }
        view.needsDisplay = true
    }
    func reset() {
        move(initial, on: rest.pond.window?.screen)
        save()
    }
    func update(_ now: Double) {
        // The fishing pool expands into the gap between the box and the bed.
        let pond = rest.pond
        if pond.showing && !view.held, let main = pond.window {
            let pool = main.convertToScreen(pond.convert(pond.poolRect, to: nil))
            let pad = window.convertToScreen(view.convert(oval(103, 115, 56, 29), to: nil))
            if pool.intersects(pad) {
                if window.isVisible { window.orderOut(nil) }
                return
            }
        }
        view.capture(NSEvent.mouseLocation)
        if !window.isVisible { window.orderFrontRegardless() }
        if warning >= 0 && warning <= now {
            warning = -Double.infinity
            view.needsDisplay = true
        }
    }
    func start() {
        visit = ScratchVisit(facing: facing, reduced: rest.pond.reduced)
        visit?.upgraded = rest.pond.store.profile.upgraded("scratch")
        view.needsDisplay = true
    }
    func leave() { visit?.leave() }
    func step(_ dt: Double) {
        if !view.dragging { visit?.step(dt) }
        // In the integrated view, paws and paper curls belong to the actor.
        // Only the standalone board paints the moving cat itself.
        if rest.keyboard == nil { view.needsDisplay = true }
    }
    func finish() {
        visit = nil
        due = rest.pond.now + .random(in: 65...115)
        view.needsDisplay = true
    }
}

final class ScratchView: DesktopDragView {
    private var board: DesktopScratch? { item as? DesktopScratch }
    override func hit(_ p: P) -> Bool {
        if board?.rest.pond.store.profile.upgraded("scratch") == true && R(x:49,y:46,width:26,height:62).contains(p) { return true }
        if R(x: 48, y: 90, width: 110, height: 48).contains(p) { return true }
        guard board?.rest.keyboard == nil, let pos = board?.visit?.feet else { return false }
        return NSBezierPath(ovalIn: oval(pos.x, pos.y - 27, 35, 28)).contains(p)
    }
    override func draw(_ dirtyRect: R) {
        guard let board, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = over && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let rest = board.rest
        WaterArt(ctx, rest.time).scratchBoard(rest.keyboard == nil ? board.visit : nil, hover: over && !dragging && board.visit == nil)
        let failed = rest.pond.now < board.warning
        if failed || (!rest.arranging && over && !dragging && board.visit == nil) {
            let tip = rest.phase == .toScratch ? "点击取消" : rest.away || !rest.canLeave ? "猫咪空闲时再来吧" : "点一下磨爪 · 拖动摆放"
            let r = oval(103, failed ? 18 : 60, 83, 12)
            A.round(r, 12, A.color(0xfffaea, 0.98), true, A.color(0x77492e))
            A.text(failed ? "位置未能保存" : tip, r, 11)
        }
    }
}
