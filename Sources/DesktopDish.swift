import AppKit

final class DesktopDish {
    unowned let rest: DesktopRest
    let view = DishView(frame: R(x: 0, y: 0, width: 264, height: 252))
    let window: NSPanel
    private let url: URL
    private let date: () -> Date
    private let firstHunger: Date
    private var delayUntil = -Double.infinity
    private(set) var dropFrom = P.zero
    private(set) var drop = -Double.infinity
    private(set) var finish = -Double.infinity
    private(set) var notice = ""
    private(set) var until = -Double.infinity
    private var started: Double?
    private var target: UUID?
    private var profile: HomeProfile { rest.pond.store.profile }
    var fish: HomeProfile.Fish? { profile.served }
    var hungry: Bool { date() >= (profile.meals?.hungryAt ?? firstHunger) }
    var now: Double { rest.pond.now }
    var elapsed: Double { started.map { now - $0 } ?? 0 }
    var satisfied: Bool { started.map { finish >= $0 } ?? false }
    var ready: Bool {
        !view.held && !view.open && now >= delayUntil && hungry && fish != nil
    }
    var facing: CGFloat {
        let x = window.frame.midX
        return rest.home.x <= x ? 1 : -1
    }
    var goal: P { point(window.frame.midX - rest.feedingDistance(water: false) * facing, window.frame.minY + 16) }
    private var initial: P { point(rest.home.x + 732 - 132, rest.home.y - 14) }

    init(_ rest: DesktopRest, date: @escaping () -> Date) {
        self.rest = rest
        self.date = date
        firstHunger = date().addingTimeInterval(30)
        url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("dish-position.json")
        window = DesktopItemPanel(view)
        view.dish = self
        let origin = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(P.self, from: $0) }
        move(origin ?? initial, on: nil)
        window.orderFrontRegardless()
    }
    func move(_ origin: P, on screen: NSScreen?) {
        let center = point(origin.x + 132, origin.y + 32)
        guard
            let display = screen ?? NSScreen.screens.first(where: { $0.frame.contains(center) })
                ?? rest.pond.window?.screen ?? NSScreen.main
        else { return }
        let v = display.visibleFrame.insetBy(dx: 2, dy: 2)
        let x = min(max(origin.x, v.minX), v.maxX - view.bounds.width)
        let y = min(max(origin.y, v.minY), v.maxY - view.bounds.height)
        window.setFrameOrigin(point(x.rounded(), y.rounded()))
    }
    func savePosition() {
        do { try JSONEncoder().encode(window.frame.origin).write(to: url, options: .atomic) } catch { show("位置未能保存") }
    }
    func reset() {
        move(initial, on: rest.pond.window?.screen)
        savePosition()
        view.close()
    }
    func show(_ text: String) {
        notice = text
        until = now + 2.2
        view.needsDisplay = true
    }
    struct Choice {
        let item: HomeProfile.Fish
        var count: Int
    }
    func choices() -> [Choice] {
        var groups: [Int: Choice] = [:]
        for f in profile.fish.reversed() where profile.available(f.id) {
            let key = f.species + (f.special ? HomeProfile.Fish.names.count : 0)
            groups[key, default: Choice(item: f, count: 0)].count += 1
        }
        return groups.keys.sorted().compactMap { groups[$0] }
    }
    private func apply(_ action: HomeProfile.Action) -> Bool {
        do {
            let pond = rest.pond
            try pond.store.apply(action, revision: profile.revision, now: date())
            pond.refreshTank()
            view.needsDisplay = true
            return true
        } catch {
            show("保存失败，鱼还在原处")
            delayUntil = now + 10
            return false
        }
    }
    func serve(_ id: UUID, from: P = point(132, 140)) {
        guard apply(.serve(id, firstHunger: firstHunger)) else { return }
        dropFrom = from
        drop = now
        delayUntil = now + 1.6
        show(hungry ? "开饭啦！" : "放好啦，饿了就来吃")
    }
    func takeBack() {
        guard let fish, apply(.takeBack(fish.id)) else { return }
        show(profile.tank.contains(fish.id) ? "已放回鱼缸" : "已收回渔获")
    }
    func arrive() {
        started = now
        target = fish?.id
    }
    func stop() {
        started = nil
        target = nil
    }
    // Only settle the original fish after the last bite, never while walking or dragging.
    func eat() -> Bool {
        if satisfied { return now - finish < 1.25 }
        guard let target, target == fish?.id, hungry else { return false }
        guard elapsed >= 3.05 else { return true }
        guard apply(.eat(target)) else { return false }
        finish = now
        rest.ate()
        return true
    }
    // One clock drives the mouth, the amount left in the dish and the
    // crumbs. A bite closes on the food before the head starts to lift.
    struct Meal {
        var beat = CatRenderer.WalkerPose.ContactBeat()
        var remaining: CGFloat = 1
        var crumbs: CGFloat = 0
        init(_ age: CGFloat, reduced: Bool) {
            if reduced {
                beat.lean = age < 3.05 ? 1 : 0
                beat.dip = beat.lean
                return
            }
            func ramp(_ time: CGFloat, _ duration: CGFloat) -> CGFloat {
                ease((age - time) / duration)
            }
            beat.lean = ramp(0, 0.39) * (1 - ramp(2.68, 0.52))
            beat.dip = 0.44 * beat.lean
            // The middle bite is quicker, with a longer chew before the last.
            for (time, portion): (CGFloat, CGFloat) in [(0.48, 0.28), (1.31, 0.30), (2.34, 0.42)] {
                let grip = ramp(time - 0.25, 0.23) * (1 - ramp(time + 0.065, 0.235))
                let lift = ramp(time + 0.03, 0.15) * (1 - ramp(time + 0.28, 0.23))
                beat.dip += 0.56 * grip
                beat.morsel += lift
                beat.blink += ramp(time - 0.05, 0.09) * (1 - ramp(time + 0.16, 0.13))
                for offset: CGFloat in [0.24, 0.43] {
                    beat.chew += ramp(time + offset - 0.09, 0.08) * (1 - ramp(time + offset, 0.09))
                }
                remaining -= portion * ramp(time + 0.035, 0.15)
                let spread = (age - time - 0.09) / 0.35
                if spread > 0 && spread < 1 { crumbs = spread }
            }
            beat.swallow = ramp(2.83, 0.26) * (1 - ramp(3.12, 0.28))
            beat.rest = ramp(3.03, 0.34) * (1 - ramp(3.87, 0.40))
            beat.blink += beat.rest
            remaining = max(0, remaining)
        }
    }
    var meal: Meal { Meal(elapsed, reduced: rest.pond.reduced) }
    var bite: CGFloat { started == nil || satisfied ? 0 : meal.beat.dip }
    var pose: CatRenderer.WalkerPose? {
        guard rest.phase == .eating else { return nil }
        if satisfied && !rest.pond.reduced && profile.upgraded("dish") {
            let u = min(1, max(0, (now - finish) / 1.25))
            let lift = ease(u / 0.24) * (1 - ease((u - 0.76) / 0.24))
            let beat = CatRenderer.WalkerPose.ContactBeat(lean: 0.4*lift, dip: lift, blink: lift)
            var pose = CatRenderer.WalkerPose(pose: .pawShake, contact: .drinking,
                muzzleTarget: point(45,-28), beat: beat, phase: 0, facing: facing, air: 0,
                time: rest.time, blink: lift > 0.6, shake: u)
            pose.lap = lift * max(0, -cos(6 * .pi * u))
            return pose
        }
        let beat = meal.beat
        return CatRenderer.WalkerPose(
            pose: satisfied ? .sit : .crouch, contact: .eating, beat: beat, phase: 0, facing: facing, air: 0,
            time: rest.time, blink: satisfied || beat.blink > 0.65, crouchProgress: beat.dip)
    }
}

final class DishView: NSView {
    weak var dish: DesktopDish?
    private enum Part: Equatable {
        case bowl
        case pick(Int)
        case tray
    }
    private var press: (p: P, origin: P, part: Part)?
    private var hover: Part?
    private var lastTouch = -Double.infinity
    private var options: [DesktopDish.Choice] = []
    private(set) var dragging = false
    var held: Bool { press != nil }
    var open: Bool { !options.isEmpty }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    private var columns: Int { min(4, max(1, options.count)) }
    private var tray: R {
        let rows = (options.count + columns - 1) / columns
        let h = 31 + CGFloat(rows) * 47
        let width = max(136, CGFloat(columns) * 57 + 12)
        return R(x: 132 - width / 2, y: 179 - h, width: width, height: h)
    }
    func slot(_ i: Int) -> R {
        let row = i / columns
        let n = min(columns, options.count - row * columns)
        return R(
            x: 132 - 28.5 * CGFloat(n) + 57 * CGFloat(i % columns) + 2, y: tray.minY + 25 + 47 * CGFloat(row),
            width: 53, height: 44)
    }
    private func hit(_ p: P) -> Part? {
        if open && tray.contains(p) {
            if let i = options.indices.first(where: { slot($0).contains(p) }) { return .pick(i) }
            return .tray
        }
        if dish?.rest.pond.store.profile.upgraded("dish") == true && oval(184,219,18,10).contains(p) { return .bowl }
        if NSBezierPath(ovalIn: oval(132, 219, 45, 26)).contains(p)
            || (dish?.fish != nil && oval(132, 202, 24, 17).contains(p))
        {
            return .bowl
        }
        return nil
    }
    func close() {
        options.removeAll()
        needsDisplay = true
    }
    func updateCapture(_ cursor: P) {
        guard let w = window, let dish else { return }
        let previous = hover
        hover = hit(convert(w.convertPoint(fromScreen: cursor), from: nil))
        if hover != nil || held { lastTouch = dish.now }
        if open && dish.now - lastTouch > 3 { close() }
        let ignore = !held && hover == nil
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
        if previous != hover || held || dish.rest.phase == .eating || dish.now - dish.drop < 0.6
            || dish.now - dish.finish < 1.5 || dish.now - dish.until < 0.2 {
            needsDisplay = true
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window, let part = hit(convert(event.locationInWindow, from: nil)) else { return }
        press = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin, part)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window, let press, press.part == .bowl, let dish else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - press.p.x
        let dy = p.y - press.p.y
        guard dragging || hypot(dx, dy) > 4 else { return }
        dragging = true
        close()
        dish.move(
            point(press.origin.x + dx, press.origin.y + dy),
            on: NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? w.screen)
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            press = nil
            dragging = false
            needsDisplay = true
        }
        guard let press, let dish else { return }
        if dragging {
            dish.savePosition()
            return
        }
        guard press.part == hit(convert(event.locationInWindow, from: nil)) else { return }
        lastTouch = dish.now
        switch press.part {
        case .bowl:
            if open {
                close()
            } else if dish.fish != nil {
                dish.takeBack()
            } else {
                options = dish.choices()
                if !open { dish.show("还没有鱼，点鱼缸去钓鱼吧") } else { window?.orderFrontRegardless() }
            }
        case .pick(let i):
            let id = options[i].item.id
            let box = slot(i)
            close()
            dish.serve(id, from: point(box.midX, box.minY + 16))
        case .tray: break
        }
    }
    override func rightMouseDown(with event: NSEvent) {
        close()
        if let menu = dish?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: R) {
        guard let dish, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = hover != nil && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let art = WaterArt(ctx, dish.rest.time)
        art.dish(dish, selected: dragging || hover == .bowl)
        if dish.rest.arranging || dragging || (!dish.rest.pond.reduced && dish.fish != nil && dish.now - dish.drop < 0.44) { return }
        if open {
            A.round(tray, 16, A.color(0xfff8e6, 0.99), true, A.color(0x765336))
            var title = "选一条鱼放进碗里"
            for (i, choice) in options.enumerated() {
                let box = slot(i)
                let f = choice.item
                let hot = hover == .pick(i)
                if hot { title = f.name }
                A.round(box, 11, A.color(hot ? 0xffd27a : 0xf8e8cb))
                A.sprite(f.species, oval(box.midX, box.minY + 16, 17, 17), special: f.special)
                A.text("×\(choice.count)", oval(box.midX, box.maxY - 8, 26, 8), 10)
            }
            A.text(title, oval(132, tray.minY + 13, tray.width / 2, 11), 11)
        } else if dish.now < dish.until || (hover == .bowl && !dish.satisfied) {
            let tip = dish.fish.map { "点击收回" + $0.name } ?? "点一下放鱼 · 拖动摆放"
            let rect = oval(132, 153, 89, 12)
            A.round(rect, 12, A.color(0xfffae9, 0.98), true, A.color(0x765336))
            A.text(dish.now < dish.until ? dish.notice : tip, rect, 11)
        } else if dish.hungry && dish.fish == nil {
            let y = 175 + 1.6 * sin(art.t * 2)
            art.ellipse(oval(124, y + 19, 2.2, 2.2), 0xfff7df)
            art.ellipse(oval(129, y + 13, 3, 3), 0xfff7df)
            art.ellipse(oval(136, y, 17, 13), 0xfff7df)
            art.ring(oval(136, y, 17, 13), 0x855535)
            A.symbol("fish.fill", oval(136, y, 10, 7), A.color(0xe58248))
        }
    }
}
