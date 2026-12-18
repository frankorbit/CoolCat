import AppKit

final class GardenView: NSView {
    weak var garden: DesktopGarden?
    var held: Bool { grab != nil }
    private var grab: (p: P, origin: P)?
    private(set) var dragging = false
    private var over = false
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private func hit(_ p: P) -> Bool {
        guard let garden else { return false }
        if garden.rest.pond.store.profile.upgraded("garden") && hypot(p.x-45,p.y-111) < 18 { return true }
        let h = 20 + 90 * ease(garden.growth / 0.85)
        if R(x: 52, y: 175, width: 80, height: 58).contains(p) { return true }
        if NSBezierPath(ovalIn: oval(92, 175 - h / 2, 38, h / 2 + 7)).contains(p) { return true }
        if garden.growth > 0.68 && hypot(p.x - 92, p.y - 80) < 29 { return true }
        if garden.growth > 0.60 && NSBezierPath(ovalIn: oval(92, 114, 54, 21)).contains(p) { return true }
        return garden.thirsty && hypot(p.x - 139, p.y - 161) < 13
    }
    func updateCapture(_ cursor: P) {
        guard let w = window else { return }
        let inside = hit(convert(w.convertPoint(fromScreen: cursor), from: nil))
        if over != inside {
            over = inside
            needsDisplay = true
        }
        let ignore = grab == nil && !inside
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window, hit(convert(event.locationInWindow, from: nil)) else { return }
        grab = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window, let grab, let garden else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - grab.p.x
        let dy = p.y - grab.p.y
        guard dragging || hypot(dx, dy) > 4 else { return }
        dragging = true
        garden.move(
            point(grab.origin.x + dx, grab.origin.y + dy),
            on: NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? w.screen)
    }
    override func mouseUp(with event: NSEvent) {
        guard grab != nil, let garden else { return }
        if dragging { garden.savePosition() } else if hit(convert(event.locationInWindow, from: nil)) { garden.water() }
        grab = nil
        dragging = false
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = garden?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let garden, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = over && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let rest = garden.rest
        let now = rest.pond.now
        let art = WaterArt(ctx, rest.time)
        art.planter(garden.growth, moist: garden.remaining > 0, highlight: over || dragging)
        if garden.thirsty && !rest.arranging {
            let y = 161 + sin(rest.time * 2) * 1.6
            art.ellipse(oval(139, y, 11, 11), 0xfff5db)
            art.ring(oval(139, y, 11, 11), 0x84542e, 0.85)
            A.symbol("drop.fill", oval(139, y, 6, 8), A.color(0x238ed6))
        }
        if !rest.pond.reduced { art.watering(now - garden.poured) }
        if !rest.arranging && !dragging && (now < garden.noticeUntil || (over && garden.visit == nil)) {
            let label = now < garden.noticeUntil ? garden.notice : garden.tip
            let y = 66 - 40 * ease(garden.growth / 0.8)
            let r = oval(92, y, 84, 12)
            A.round(r, 12, A.color(0xfff8e5, 0.98), true, A.color(0x693d21, 0.6))
            A.text(label, r, 11)
        }
    }
}

private final class VisitorWingView: NSView {
    weak var garden: DesktopGarden?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let garden, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        if let visit = garden.visit {
            WaterArt(ctx, garden.rest.time).butterfly(visit, reduced: garden.rest.pond.reduced, rare:garden.rareVisitor)
        }
    }
}

final class DesktopGarden {
    unowned let rest: DesktopRest
    private let url: URL
    private let date: () -> Date
    let view = GardenView(frame: R(x: 0, y: 0, width: 184, height: 244))
    private let wings = VisitorWingView(frame: R(x: 0, y: 0, width: 64, height: 64))
    let window: NSPanel
    let butterflyWindow: NSPanel
    private(set) var plant = FlowerPlant()
    private(set) var poured: Double = -.infinity
    private(set) var noticeUntil: Double = -.infinity
    private(set) var notice = ""
    private(set) var visit: ButterflyVisit?
    private(set) var due: Double?
    private var unreadable = false
    private var lastDraw: Double = -.infinity
    var growth: Double { plant.growth(at: date()) }
    var remaining: Double { plant.remaining(at: date()) }
    var thirsty: Bool { remaining == 0 && growth < 1 }
    var tip: String {
        if unreadable { return "花盆存档异常，已保留原文件" }
        if remaining > 0 { return growth >= 1 ? "花开啦 · 土壤湿润" : "正在生长 · 还需 \(Int(ceil(remaining))) 秒" }
        if growth >= 1 { return "花开啦 · 浇水吸引蝴蝶" }
        return "点水滴浇水 · 拖动花盆摆放"
    }
    private var initial: P { point(rest.home.x + 580 - 92, rest.home.y - 17) }
    init(_ rest: DesktopRest, date: @escaping () -> Date = Date.init) {
        self.rest = rest
        self.date = date
        url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("garden-v1.json")
        window = DesktopItemPanel(view)
        butterflyWindow = DesktopItemPanel(wings)
        view.garden = self
        wings.garden = self
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                let saved = try JSONDecoder().decode(FlowerPlant.self, from: Data(contentsOf: url))
                guard (0...4).contains(saved.drinks), (saved.drinks == 0) == (saved.lastWater == nil) else {
                    throw HomeProfile.Failure.corrupt
                }
                plant = saved
            } catch { unreadable = true }
        }
        move(plant.origin ?? initial, on: nil)
        window.orderFrontRegardless()
    }
    func move(_ origin: P, on preferred: NSScreen?) {
        let center = point(origin.x + 92, origin.y + 40)
        guard
            let screen = preferred ?? NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? rest.pond.window?
                .screen ?? NSScreen.main
        else { return }
        let v = screen.visibleFrame.insetBy(dx: 2, dy: 2)
        let x = min(max(origin.x, v.minX), v.maxX - view.bounds.width)
        let y = min(max(origin.y, v.minY), v.maxY - view.bounds.height)
        window.setFrameOrigin(point(x.rounded(), y.rounded()))
        if visit != nil { rest.endVisit() }
    }
    func reset() {
        move(initial, on: rest.pond.window?.screen)
        savePosition()
    }
    func savePosition() {
        var changed = plant
        changed.origin = window.frame.origin
        _ = save(changed)
    }
    private func show(_ message: String) {
        notice = message
        noticeUntil = rest.pond.now + 1.8
        view.needsDisplay = true
    }
    private func save(_ changed: FlowerPlant) -> Bool {
        if unreadable {
            show(tip)
            return false
        }
        do {
            try JSONEncoder().encode(changed).write(to: url, options: .atomic)
            plant = changed
            return true
        } catch {
            show("保存失败，请再试一次")
            return false
        }
    }
    func water() {
        guard rest.placed(.garden) else { return }
        var changed = plant
        let instant = date()
        guard changed.water(at: instant) else {
            if rest.pond.now >= noticeUntil { show(tip) }
            return
        }
        guard save(changed) else { return }
        rest.pond.store.interaction(.tend)
        poured = rest.pond.now
        if changed.growth(at: instant) >= 1 {
            show("浇好啦，等蝴蝶来访")
            if visit == nil { due = min(due ?? .infinity, poured + Double.random(in: 4...10)) }
        } else {
            show(["", "小苗喝饱啦", "准备长花苞啦", "快开花啦"][plant.drinks])
        }
    }
    func tick(_ now: Double) {
        view.updateCapture(NSEvent.mouseLocation)
        if now - lastDraw >= (thirsty ? 0.5 : 0.12) || now - poured < 1.8 || visit != nil {
            lastDraw = now
            view.needsDisplay = true
        }
        if growth >= 1 && due == nil && visit == nil {
            due = now + Double.random(in: 5...12)
            if now >= noticeUntil { show("开花啦！") }
        }
    }
    private(set) var rareVisitor = false
    func invite(_ now: Double, special: Bool = false) {
        guard !view.held, special || now >= (due ?? .infinity), let screen = window.screen else { return }
        rareVisitor = special || (rest.pond.store.profile.upgraded("garden") && Int.random(in:0..<4) == 0)
        visit = ButterflyVisit(
            start: now, home: rest.home, root: point(window.frame.midX, window.frame.minY + 12),
            display: screen.visibleFrame)
        self.due = nil
        butterflyWindow.orderFrontRegardless()
    }
    func fly(_ now: Double) {
        visit?.advance(to: now)
        guard let visit else { return }
        let p = rest.pond.reduced ? point(visit.root.x, visit.root.y + 168) : visit.butterfly
        butterflyWindow.setFrameOrigin(point((p.x - 32).rounded(), (p.y - 32).rounded()))
        wings.needsDisplay = true
    }
    func leave() {
        guard visit != nil else { return }
        visit = nil
        butterflyWindow.orderOut(nil)
        due = rest.pond.now + Double.random(in: 40...85)
    }
}
