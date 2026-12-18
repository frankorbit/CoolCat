import AppKit

final class DesktopLitter: MovableDesktopItem {
    unowned let rest: DesktopRest
    let view = LitterView(frame: R(x: 0, y: 0, width: 288, height: 178))
    let window: NSPanel
    private let url: URL
    private let date: () -> Date
    private var state: LitterState
    private var unreadable = false
    private var retry = -Double.infinity
    private var finished = -Double.infinity
    private(set) var visit: LitterVisit?
    private(set) var lastSide: CGFloat = 1
    private(set) var warning = -Double.infinity
    private var initial: P { point(rest.home.x + 386 - LitterVisit.center, rest.home.y + 106) }
    private var facing: CGFloat { visit?.facing ?? (rest.home.x <= window.frame.midX ? 1 : -1) }
    var goal: P { point(window.frame.midX - LitterVisit.approach * facing, window.frame.maxY - LitterVisit.floor) }
    var ready: Bool { !view.held && rest.pond.now >= retry && date() >= state.due }
    var mound: CGFloat { 1 - ease((rest.pond.now - finished - 5) / 2) }
    init(_ rest: DesktopRest, date: @escaping () -> Date) {
        self.rest = rest
        self.date = date
        url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("litter-v1.json")
        state = LitterState(now: date())
        if FileManager.default.fileExists(atPath: url.path) {
            do { state = try JSONDecoder().decode(LitterState.self, from: Data(contentsOf: url)) } catch {
                unreadable = true
                warning = rest.pond.now + 4
            }
        }
        window = DesktopItemPanel(view)
        view.item = self
        move(state.origin ?? initial, on: nil)
        window.orderFrontRegardless()
    }
    func move(_ origin: P, on preferred: NSScreen?) {
        let center = point(origin.x + LitterVisit.center, origin.y + 62)
        guard
            let screen = preferred ?? NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? rest.pond.window?.screen ?? NSScreen.main
        else { return }
        let f = screen.visibleFrame.insetBy(dx: 2, dy: 2)
        let x = min(max(origin.x, f.minX), f.maxX - view.bounds.width)
        let y = min(max(origin.y, f.minY), f.maxY - view.bounds.height)
        window.setFrameOrigin(point(x.rounded(), y.rounded()))
    }
    func save() {
        state.origin = window.frame.origin
        do {
            guard !unreadable else { throw HomeProfile.Failure.corrupt }
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
        } catch { warning = rest.pond.now + 3 }
        view.needsDisplay = true
    }
    func activate() { rest.callLitter() }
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
        if now - finished >= 5 && finished.isFinite {
            view.needsDisplay = true
            if now - finished >= 7 { finished = -Double.infinity }
        }
    }
    func needSooner(in seconds: Double) {
        let earlier = date().addingTimeInterval(seconds)
        guard earlier < state.due else { return }
        state.due = earlier
        save()
    }
    func start() {
        visit = LitterVisit(facing: facing, reduced: rest.pond.reduced)
        view.needsDisplay = true
    }
    func hurry() { visit?.hurry() }
    func step(_ dt: Double) {
        guard !view.dragging, let previous = visit else { return }
        visit?.step(dt)
        // Do not reset the need on arrival, or for an interrupted walk.
        if !previous.covered && visit?.covered == true {
            state.covered(at: date())
            save()
        }
        view.needsDisplay = true
    }
    func finish() {
        if let visit, visit.covered {
            lastSide = visit.facing
            finished = rest.pond.now
        } else {
            retry = rest.pond.now + 12
        }
        visit = nil
        view.needsDisplay = true
    }
}

final class LitterView: DesktopDragView {
    private var box: DesktopLitter? { item as? DesktopLitter }
    override func hit(_ p: P) -> Bool {
        if NSBezierPath(roundedRect: R(x: 76, y: 76, width: 136, height: 85), xRadius: 16, yRadius: 16).contains(p) {
            return true
        }
        if p.y >= 34 && p.y < 82 && abs(p.x - (214 - 0.32 * (p.y - 34))) < (p.y < 61 ? 14 : 6) { return true }
        guard box?.rest.keyboard == nil, let pos = box?.visit?.feet else { return false }
        return NSBezierPath(ovalIn: oval(pos.x, pos.y - 28, 34, 29)).contains(p)
    }
    override func draw(_ dirtyRect: R) {
        guard let box, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = over && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let rest = box.rest
        WaterArt(ctx, rest.time).litter(box, highlight: over && !dragging && box.visit == nil)
        let failed = rest.pond.now < box.warning
        if failed || (!rest.arranging && over && !dragging && box.visit == nil) {
            let tip: String
            if rest.phase == .toLitter {
                tip = "点击取消"
            } else if rest.away || !rest.canLeave {
                tip = "猫咪空闲时再来吧"
            } else {
                tip = "点一下上厕所 · 拖动摆放"
            }
            let r = oval(144, 30, 85, 12)
            A.round(r, 12, A.color(0xfff8e6, 0.98), true, A.color(0x694455))
            A.text(failed ? "猫砂盆状态未能保存" : tip, r, 11)
        }
    }
}
