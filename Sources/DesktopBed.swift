import AppKit

// Draw a two-tone glow from the actual artwork's alpha. No rectangular
// backing or new window, so clear areas still belong to the desktop.
enum DesktopHover {
    static func begin(_ ctx: CGContext, active: Bool) {
        guard active else { return }
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 9, color: A.color(0xffa52e, 0.98).cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        ctx.setShadow(offset: .zero, blur: 3, color: A.color(0xfff9c2).cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    }
    static func end(_ ctx: CGContext, active: Bool) {
        guard active else { return }
        ctx.endTransparencyLayer()
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}

// Furniture and the moving cat have separate transparent surfaces.
final class DesktopItemPanel: NSPanel {
    weak var manager: FurnitureLayout?
    var furniture: Furniture?
    private var pressedAt: P?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .mouseMoved && !ignoresMouseEvents {
            if manager?.arranging == true { NSCursor.openHand.set() }
            else { NSCursor.pointingHand.set() }
        }
        guard let manager, let furniture else { super.sendEvent(event); return }
        if manager.handle(event, in: self, id: furniture) { return }
        if event.type == .leftMouseDown { pressedAt = manager.location(furniture) }
        super.sendEvent(event)
        guard event.type == .leftMouseUp else { return }
        defer { pressedAt = nil }
        // A click on a temporarily relocated item must not replace its saved monitor position.
        if let pressedAt, pressedAt != manager.location(furniture),
           furniture != .yarn && furniture != .tank && furniture != .box {
            manager.remember(furniture)
        }
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    init(_ view: NSView) {
        super.init(
            contentRect: view.bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = view
    }
}

final class CushionView: NSView {
    weak var rest: DesktopRest?
    var held: Bool { press != nil }
    private var press: (pointer: P, origin: P)?
    private(set) var dragging = false
    private var hover = false
    var feet: P { point(75, 106) }
    private var bedding: R {
        rest?.keyboard == nil ? R(x: 9, y: 65, width: 132, height: 84)
            : R(x: 0, y: 58, width: 150, height: 92)
    }
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func containsItem(_ p: P) -> Bool {
        if NSBezierPath(ovalIn: oval(75, 109, rest?.keyboard == nil ? 61 : 72, 28)).contains(p) { return true }
        return rest?.keyboard == nil && rest?.phase == .inBed && NSBezierPath(ovalIn: oval(75, 89, 40, 25)).contains(p)
    }
    func updateCapture(_ screenPoint: P) {
        guard let w = window else { return }
        let over = containsItem(convert(w.convertPoint(fromScreen: screenPoint), from: nil))
        let ignore = press == nil && !over
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
        if over != hover {
            hover = over
            needsDisplay = true
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window, containsItem(convert(event.locationInWindow, from: nil)) else { return }
        press = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin)
        dragging = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window, let press, let rest else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        let dx = p.x - press.pointer.x
        let dy = p.y - press.pointer.y
        guard dragging || hypot(dx, dy) > 4 else { return }
        dragging = true
        let display = NSScreen.screens.first(where: { $0.frame.contains(p) }) ?? w.screen
        rest.place(point(press.origin.x + dx, press.origin.y + dy), on: display)
        needsDisplay = true
    }
    override func mouseUp(with event: NSEvent) {
        guard press != nil else { return }
        if dragging {
            rest?.savePosition()
        } else if containsItem(convert(event.locationInWindow, from: nil)) {
            rest?.toggle()
        }
        press = nil
        dragging = false
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = rest?.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let rest, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = hover && !dragging
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let art = WaterArt(ctx, rest.time)
        let occupied = rest.phase == .inBed
        art.ellipse(oval(75, 130, 54, 4), 0x2c1b24, 0.23)
        ctx.saveGState()
        if dragging || hover { ctx.setShadow(offset: .zero, blur: 6, color: A.accent.cgColor) }
        A.sprite(6, bedding)
        ctx.restoreGState()
        if occupied && rest.keyboard == nil { drawNap(rest, scale: 0.55, in: ctx) }
        let failed = rest.pond.now < rest.saveWarningUntil
        if failed || (hover && !rest.arranging && !dragging && !rest.away) {
            let r = oval(75, 68, 69, 12)
            A.round(r, 12, A.color(0xfff8e5, 0.97), true, A.color(0x693d21, 0.6))
            let label = rest.canLeave ? "点一下睡觉 · 拖动摆放" : "玩完再睡 · 可拖动"
            A.text(failed ? "位置未能保存" : label, r, 11)
        }
    }
    func drawNap(_ rest: DesktopRest, motion: CatRenderer.WalkerPose? = nil, scale: CGFloat, in ctx: CGContext) {
        let art = WaterArt(ctx, rest.time)
        let pose = motion ?? rest.resolvePose()
        art.ellipse(oval(75, 107, 33, 5), 0x532615, 0.32)
        DesktopPetArt.draw(pose, feet: feet, scale: scale, in: ctx)
        // Let the padded front seam overlap the paws slightly.
        ctx.saveGState()
        ctx.move(to: point(13, 97))
        ctx.addQuadCurve(to: point(137, 97), control: point(75, 122))
        ctx.addLine(to: point(137, 146))
        ctx.addLine(to: point(13, 146))
        ctx.closePath()
        ctx.clip()
        A.sprite(6, bedding)
        ctx.restoreGState()
    }
}

private final class BedWalkerView: NSView {
    private var over = false
    private var press: P?
    private var bedOrigin: P?
    private var movingBed = false
    private var heartUntil = -Double.infinity
    private var sampling = false
    private var mask: NSBitmapImageRep?
    private var maskArea = CGRect.zero
    private var maskTime = -Double.infinity
    private var maskPhase: DesktopRest.Phase?
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // A small tile around the pointer is enough for precise click-through.
    // Never rasterize the whole Retina panel again just to read one alpha.
    private func hit(_ p: P, rest: DesktopRest) -> Bool {
        guard bounds.contains(p), !rest.arranging, p.y > 0 else { return false }
        let side = 64
        if mask == nil {
            mask = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        }
        guard let mask else { return false }
        if maskPhase != rest.phase || !maskArea.contains(p) || rest.pond.now - maskTime >= 0.05 {
            let r = CGRect(x: Int(p.x)-side/2, y: Int(p.y)-side/2, width: side, height: side)
            guard let context = NSGraphicsContext(bitmapImageRep: mask) else { return false }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
            let g = context.cgContext
            g.saveGState()
            g.translateBy(x: -r.minX, y: r.maxY)
            g.scaleBy(x: 1, y: -1)
            g.clear(r)
            sampling = true
            draw(r)
            sampling = false
            g.restoreGState()
            NSGraphicsContext.restoreGraphicsState()
            maskArea = r
            maskTime = rest.pond.now
            maskPhase = rest.phase
        }
        return (mask.colorAt(x: Int(p.x - maskArea.minX), y: Int(p.y - maskArea.minY))?.alphaComponent ?? 0) > 0.35
    }
    func capture(_ cursor: P) {
        guard let rest, let w = window else { return }
        let local = convert(w.convertPoint(fromScreen: cursor), from: nil)
        // Don't steal a toy from under the player's finger as the cat catches it.
        let toyUnderCursor = (rest.placed(.yarn) && rest.yarn?.contains(cursor) == true)
            || (rest.placed(.wand) && rest.wand?.contains(cursor) == true)
        let inside = !toyUnderCursor && w.isVisible && rest.keyboard != nil && hit(local, rest: rest)
        if over != inside { over = inside; needsDisplay = true }
        let ignore = !inside && press == nil
        if w.ignoresMouseEvents != ignore { w.ignoresMouseEvents = ignore }
    }
    override func mouseDown(with event: NSEvent) {
        guard over, let w = window else { return }
        press = w.convertPoint(toScreen: event.locationInWindow)
        bedOrigin = rest?.phase == .inBed ? rest?.bedWindow.frame.origin : nil
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window, let press, let bedOrigin, let rest, rest.phase == .inBed else { return }
        let cursor = w.convertPoint(toScreen: event.locationInWindow)
        let dx = cursor.x - press.x, dy = cursor.y - press.y
        guard movingBed || hypot(dx, dy) > 4 else { return }
        movingBed = true
        rest.place(point(bedOrigin.x + dx, bedOrigin.y + dy), on: NSScreen.screens.first { $0.frame.contains(cursor) })
        rest.syncActor()
    }
    override func mouseUp(with event: NSEvent) {
        defer { press = nil; bedOrigin = nil; movingBed = false }
        if movingBed {
            rest?.savePosition()
            rest?.layout?.remember(.bed)
            return
        }
        guard let press, let rest, let w = window else { return }
        let end = w.convertPoint(toScreen: event.locationInWindow)
        guard hypot(end.x - press.x, end.y - press.y) < 6 else { return }
        switch rest.phase {
        case .inBed, .onTree, .inLitter, .inTunnel, .scratching, .drinking:
            rest.wake(for: nil)
        case .home:
            rest.pond.action(.cat)
        default:
            heartUntil = rest.pond.now + 0.75
        }
        needsDisplay = true
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = rest?.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    weak var rest: DesktopRest?
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let rest, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let highlight = over && !sampling
        DesktopHover.begin(ctx, active: highlight)
        defer {
            DesktopHover.end(ctx, active: highlight)
            if !sampling, let keyboard = rest.keyboard, let window {
                let physics = keyboard.catView.physics
                if physics.catAway, physics.formChangeProgress != nil, window.frame.intersects(keyboard.frame) {
                    // The keyboard draws the original wisps. Continue them only
                    // across opaque pixels of the cat passing in front of it.
                    ctx.saveGState()
                    ctx.translateBy(x: keyboard.frame.minX - window.frame.minX,
                                    y: window.frame.maxY - keyboard.frame.maxY)
                    ctx.scaleBy(x: keyboard.frame.width / CatPhysics.canvasSize.width,
                                y: keyboard.frame.height / CatPhysics.canvasSize.height)
                    ctx.setBlendMode(.sourceAtop)
                    CatRenderer.drawFormChange(in: ctx, physics: physics)
                    ctx.restoreGState()
                }
            }
            if !sampling && rest.pond.now < heartUntil {
                let y = max(16, bounds.height - rest.actorBottom - 150 * rest.actorScale)
                A.symbol("heart.fill", oval(bounds.midX, y, 11, 11), A.color(0xf86777))
            }
        }
        let pose = rest.motion.pose ?? rest.resolvePose()
        if rest.keyboard != nil {
            let anchor = point(bounds.midX, bounds.height - rest.actorBottom)
            if rest.drawFurnitureActor(pose, at: anchor, in: ctx) { return }
            DesktopPetArt.draw(pose, feet: anchor, scale: rest.actorScale, in: ctx)
            return
        }
        if rest.garden?.visit?.airborne != true && rest.wand?.chase?.airborne != true {
            WaterArt(ctx, rest.time).ellipse(oval(65, 100, 30, 4), 0x11243c, 0.24)
        }
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 3, color: A.color(0xfff5da, 0.64).cgColor)
        DesktopPetArt.draw(pose, feet: point(65, 99), scale: 0.49, in: ctx)
        ctx.restoreGState()
    }
}

final class DesktopRest {
    enum Phase { case home, toBed, inBed, returning, playing, butterfly, toDish, eating, toTree, onTree, teasing, toScratch, scratching, toTunnel, inTunnel, toFountain, drinking, toLitter, inLitter }
    unowned let pond: PondView
    let cushion = CushionView(frame: R(x: 0, y: 0, width: 150, height: 150))
    private let walker = BedWalkerView(frame: R(x: 0, y: 0, width: 130, height: 110))
    let bedWindow: NSPanel
    let walkWindow: NSPanel
    private(set) var litter: DesktopLitter?
    func addLitter(date: @escaping () -> Date = Date.init) {
        litter = DesktopLitter(self, date: date)
    }
    // Manual calls and autonomous choices share the same departure path.
    // Keep the current feet when linking activities away from home.
    private var automaticChoice = false
    private var manualInteraction = false
    private func depart(_ destination: Phase) {
        manualInteraction = !automaticChoice
        if phase == .home { position = home }
        atStation = false
        if pond.mouse.stage != .idle { pond.mouse.rest(pond.now) }
        watchingUntil = -Double.infinity
        returningNaturally = false
        pond.welcome = 0
        stride = 0
        phase = destination
        pond.needsDisplay = true
    }
    func callLitter() {
        guard placed(.litter), let litter else { return }
        if phase == .toLitter || phase == .inLitter { wake(for: nil); return }
        guard phase == .home, canLeave else { return }
        depart(.toLitter)
        litter.view.needsDisplay = true
    }
    private(set) var fountain: DesktopFountain?
    func addFountain(date: @escaping () -> Date = Date.init) {
        fountain = DesktopFountain(self, date: date)
    }
    func callFountain() {
        guard placed(.fountain), fountain != nil else { return }
        if phase == .toFountain || phase == .drinking { leaveFountain(); return }
        guard phase == .home, canLeave else { return }
        depart(.toFountain)
    }
    private func leaveFountain() {
        fountain?.stop()
        phase = .returning
        stride = 0
    }
    private(set) var tunnel: DesktopTunnel?
    func addTunnel() { tunnel = DesktopTunnel(self) }
    func callTunnel(from side: CGFloat = 0) {
        guard placed(.tunnel), let tunnel else { return }
        if phase == .toTunnel || phase == .inTunnel { wake(for: nil); return }
        guard phase == .home, canLeave else { return }
        depart(.toTunnel)
        tunnel.select(side)
    }
    private(set) var scratch: DesktopScratch?
    func addScratch() { scratch = DesktopScratch(self) }
    func callScratch() {
        guard placed(.scratch), let scratch else { return }
        if phase == .scratching || phase == .toScratch { wake(for: nil); return }
        guard phase == .home, canLeave else { return }
        depart(.toScratch)
        scratch.view.needsDisplay = true
    }
    private(set) var wand: DesktopWand?
    func addWand(on screen: NSScreen) { wand = DesktopWand(self, screen: screen) }
    private func beginTeasing(_ wand: DesktopWand) {
        if phase == .toTree { tree?.finish() }
        if phase == .toScratch { scratch?.finish() }
        if phase == .toTunnel { tunnel?.finish() }
        if phase == .toLitter { litter?.finish() }
        if phase == .toFountain || phase == .drinking { fountain?.stop() }
        garden?.leave()
        dish?.stop()
        yarn?.cancel()
        depart(.teasing)
        wand.start(position)
        showWalker()
        wand.window.orderFrontRegardless()
    }
    private func finishTeasing() {
        wand?.stop()
        played(18)
        phase = .returning
        stride = 0
    }
    private(set) var tree: DesktopTree?
    private var treeSleep = false
    private var napAfterPlay = false
    func addTree() { tree = DesktopTree(self) }
    func callTree(sleep: Bool, automatic: Bool = false) {
        guard placed(.tree), let tree else { return }
        if phase == .onTree {
            if sleep && tree.trip?.playing == true { tree.sleep() }
            else { tree.leave() }
            return
        }
        if phase == .toTree { wake(for: nil); return }
        guard phase == .home, canLeave else { return }
        depart(.toTree)
        treeSleep = sleep
        napAfterPlay = automatic && Int.random(in: 0..<3) == 0
    }
    private(set) var dish: DesktopDish?
    func addDish(date: @escaping () -> Date = Date.init) {
        dish = DesktopDish(self, date: date)
    }
    private func leaveDish() {
        dish?.stop()
        phase = .returning
        stride = 0
    }
    private(set) var garden: DesktopGarden?
    func addGarden(date: @escaping () -> Date = Date.init) {
        garden = DesktopGarden(self, date: date)
    }
    func endVisit() {
        guard phase == .butterfly else { return }
        garden?.leave()
        phase = .returning
        played(12)
        stride = 0
    }
    private(set) var yarn: DesktopYarn?
    func addYarn(on screen: NSScreen) {
        yarn = DesktopYarn(self, frame: screen.visibleFrame)
    }
    private let url: URL
    private(set) var phase = Phase.home
    private(set) var nap = RoamDirector.Nap(hold: 30)
    private(set) var position = P.zero
    private(set) var direction: CGFloat = 1
    private(set) var stride: CGFloat = 0
    private(set) var running = false
    private var travelSpeed: CGFloat = 0
    private(set) var saveWarningUntil: Double = -1
    var layout: FurnitureLayout?
    private var automaticStation = false
    private var pending: PondView.Target?
    private var previous: TimeInterval
    private(set) var routine: CatRoutine
    private var watchingUntil = -Double.infinity
    private var returningNaturally = false
    private var nextDecision = -Double.infinity
    private var waking = false
    var away: Bool { phase != .home }
    var canLeave: Bool { !pond.showing && !pond.mouse.engaged && pond.down == nil }
    var time: CGFloat { pond.reduced ? 2 : pond.now.truncatingRemainder(dividingBy: 3600) }
    weak var keyboard: OverlayWindow?
    var atStation = false
    var home: P {
        if let keyboard, !atStation {
            let scale = CatSettings.shared.scale
            return point(keyboard.frame.minX + CatPhysics.seatAnchor.x * scale,
                         keyboard.frame.maxY - CatPhysics.seatAnchor.y * scale)
        }
        return pond.window!.convertPoint(toScreen: pond.convert(point(pond.feetX, 188), to: nil))
    }
    var bed: P { bedWindow.convertPoint(toScreen: cushion.convert(cushion.feet, to: nil)) }

    init(_ pond: PondView) {
        self.pond = pond
        routine = CatRoutine(now: pond.now)
        previous = pond.now
        url = pond.store.url.deletingLastPathComponent().appendingPathComponent("bed-position.json")
        bedWindow = DesktopItemPanel(cushion)
        walkWindow = DesktopItemPanel(walker)
        cushion.rest = self
        walker.rest = self
        pond.rest = self
        let saved = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(P.self, from: $0) }
        let origin = saved ?? defaultOrigin
        place(origin, on: nil)
        bedWindow.orderFrontRegardless()
    }
    private var defaultOrigin: P { point(home.x + 338 - 75, home.y - 34) }
    func place(_ origin: P, on display: NSScreen?) {
        let center = point(origin.x + 75, origin.y + 35)
        let screen =
            display ?? NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? pond.window?.screen
            ?? NSScreen.main
        guard let screen else { return }
        let frame = screen.visibleFrame.insetBy(dx: 2, dy: 2)
        let x = min(max(origin.x, frame.minX), frame.maxX - cushion.bounds.width)
        let y = min(max(origin.y, frame.minY), frame.maxY - cushion.bounds.height)
        bedWindow.setFrameOrigin(point(x.rounded(), y.rounded()))
    }
    func reset() {
        place(defaultOrigin, on: pond.window?.screen)
        savePosition()
    }
    func savePosition() {
        do {
            try JSONEncoder().encode(bedWindow.frame.origin).write(to: url, options: .atomic)
            saveWarningUntil = -1
        } catch { saveWarningUntil = pond.now + 3 }
        cushion.needsDisplay = true
    }
    // Only committed bites and swallows change another item's deadline.
    func ate() {
        fountain?.thirstSooner(in: .random(in: 12...24))
        litter?.needSooner(in: .random(in: 80...115))
    }
    func drank() { litter?.needSooner(in: .random(in: 65...105)) }
    func played(_ cost: TimeInterval) {
        routine.played(cost, at: pond.now)
        if cost >= 12 { fountain?.thirstSooner(in: .random(in: 36...60)) }
    }
    func newFish() { routine.landed(at: pond.now) }
    func toggleAutonomy() {
        routine.enabled.toggle()
        watchingUntil = -Double.infinity
    }
    var watchingFish: Bool {
        phase == .home && pond.now < watchingUntil && !pond.residents.isEmpty
    }
    private var available: Bool {
        layout?.arranging != true && layout?.handling != true && canLeave && pending == nil && pond.mouse.stage == .idle && pond.now - pond.pet > 2
            && pond.now - pond.result > 2 && !cushion.held && yarn?.ball.held != true
            && yarn?.requested != true && wand?.interested != true && garden?.view.held != true
            && dish?.view.open != true && dish?.view.held != true && tree?.view.held != true
            && scratch?.view.held != true && tunnel?.view.held != true && litter?.view.held != true
            && fountain?.view.held != true
    }
    private var needs: CatRoutine.Needs {
        CatRoutine.Needs(litter: placed(.litter) && litter?.ready == true,
                         meal: placed(.dish) && dish?.ready == true,
                         drink: placed(.fountain) && fountain?.ready == true)
    }
    private func startNeed(_ activity: CatRoutine.Activity) {
        manualInteraction = false
        defer { manualInteraction = false }
        switch activity {
        case .meal: depart(.toDish)
        case .drink: depart(.toFountain)
        case .litter:
            depart(.toLitter)
            litter?.view.needsDisplay = true
        default: assertionFailure("Expected a care activity")
        }
    }
    private func decide(_ now: Double, elapsed: Double) {
        guard routine.enabled, available else {
            watchingUntil = -Double.infinity
            return
        }
        // After a suspended timer, resolve outstanding needs before starting
        // a new ambient encounter on the first frame back.
        let ambient = elapsed < 1
        let scene = CatRoutine.Scene(
            needs: needs, butterfly: placed(.garden) && now >= (garden?.due ?? .infinity),
            tank: ambient && placed(.tank) && !pond.residents.isEmpty,
            yarn: ambient && placed(.yarn) && yarn?.ball.moving == false,
            tree: placed(.tree) ? tree?.due ?? .infinity : .infinity,
            scratch: placed(.scratch) ? scratch?.due ?? .infinity : .infinity,
            tunnel: placed(.tunnel) ? tunnel?.due ?? .infinity : .infinity,
            mouse: !placed(.box) || !ambient || pond.reduced ? .infinity : pond.mouse.nextVisit)
        guard !watchingFish || scene.needs.urgent != nil else { return }
        guard now >= nextDecision || scene.needs.urgent != nil || scene.butterfly || routine.tired else { return }
        guard let activity = routine.next(scene, at: now) else { return }
        watchingUntil = -Double.infinity
        routine.chose(activity, at: now)
        automaticChoice = true
        defer { automaticChoice = false }
        switch activity {
        case .meal, .drink, .litter: startNeed(activity)
        case .bed:
            if placed(.bed) { toggle() }
            else if placed(.tree), tree != nil { callTree(sleep: true, automatic: true) }
            else { routine.rested() }
        case .treeNap, .tree: callTree(sleep: activity == .treeNap, automatic: true)
        case .tunnel: callTunnel()
        case .scratch: callScratch()
        case .yarn:
            if let yarn { startPlay(yarn) }
        case .butterfly:
            garden?.invite(now)
            if garden?.visit != nil {
                depart(.butterfly)
            }
        case .watchFish, .mouse:
            let target: PondView.Target = activity == .watchFish ? .bowl : .box
            if !route(to: target, automatic: true) { observe(target) }
        }
    }

    var descriptionOfDay: String {
        switch phase {
        case .home:
            if pond.showing { return "正在钓鱼" }
            if pond.mouse.stage != .idle { return "在纸箱旁抓老鼠" }
            if watchingFish { return "趴在鱼缸边看鱼" }
            if placed(.dish) && dish?.hungry == true && dish?.fish == nil { return "肚子饿了 · 可以往猫碗里放鱼" }
            return routine.fatigue >= 75 ? "有点困了" : "在发呆"
        case .toBed: return "准备回窝睡觉"
        case .inBed: return "在窝里打盹"
        case .returning: return "正在往回走"
        case .playing: return paperToy == nil ? "在追毛线球" : "在追彩色纸球"
        case .butterfly: return "在扑蝴蝶"
        case .toDish, .eating: return "正在开饭"
        case .toTree, .onTree: return tree?.trip?.asleep == true ? "在爬架上睡觉" : "在爬架上玩"
        case .teasing: return "在追逗猫棒"
        case .toScratch, .scratching: return "在磨爪子"
        case .toTunnel, .inTunnel: return "在钻隧道"
        case .toFountain, .drinking: return "正在喝水"
        case .toLitter, .inLitter: return "在用猫砂盆"
        }
    }
    var arranging: Bool { layout?.arranging == true }
    func placed(_ id: Furniture) -> Bool { layout?.visible(id) ?? true }
    private func station(for target: PondView.Target) -> DesktopStation? {
        target == .bowl ? layout?.tank : layout?.box
    }
    func route(to target: PondView.Target, automatic: Bool) -> Bool {
        guard let station = station(for: target) else { return false }
        if !placed(station.kind) || layout?.arranging == true { return true }
        if pond.showing || pond.mouse.engaged { return false }
        let goal = station.destination(forGame: !automatic || target == .box)
        if !away && hypot(home.x - goal.x, home.y - goal.y) < 1 {
            pond.faceStation(station, at: goal, automatic: automatic)
            return false
        }
        if pending != nil && !automaticStation { return true }
        pending = target
        automaticStation = automatic
        if away { wake(for: nil) }
        else { depart(.returning) }
        return true
    }
    private func observe(_ target: PondView.Target) {
        guard routine.enabled && layout?.arranging != true else { return }
        if target == .bowl {
            if !pond.residents.isEmpty { watchingUntil = pond.now + .random(in: 4...6) }
        } else { pond.mouse.lookForMouse(at: pond.now) }
    }

    // Remove the active pose before hiding its window. No meal, thirst,
    // litter or catch is settled just because the user stored the item.
    func detach(_ id: Furniture) {
        let active: Bool
        switch id {
        case .tank, .box:
            let target: PondView.Target = id == .tank ? .bowl : .box
            if pending == target { pending = nil; automaticStation = false }
            if id == .tank {
                pond.cast = nil
                pond.retry = false
                watchingUntil = -Double.infinity
            } else { pond.mouse.rest(pond.now) }
            pond.normalizeFacing()
            return
        case .bed:
            active = phase == .toBed || phase == .inBed
            if phase == .inBed { position = bed }
            waking = false
        case .dish:
            active = phase == .toDish || phase == .eating
            dish?.view.close()
            dish?.stop()
        case .tree:
            active = phase == .toTree || phase == .onTree
            if active { tree?.finish() }
        case .litter:
            active = phase == .toLitter || phase == .inLitter
            if active { litter?.finish() }
        case .fountain:
            active = phase == .toFountain || phase == .drinking
            if active { fountain?.stop() }
        case .garden:
            active = phase == .butterfly
            garden?.leave()
        case .scratch:
            active = phase == .toScratch || phase == .scratching
            if active { scratch?.finish() }
        case .tunnel:
            active = phase == .toTunnel || phase == .inTunnel
            if active { tunnel?.finish() }
        case .yarn:
            active = phase == .playing
            yarn?.cancel()
        case .wand:
            active = phase == .teasing
            wand?.stop()
        }
        if active {
            phase = .returning
            stride = 0
            returningNaturally = false
            showWalker()
        }
    }
    func toggle() {
        guard placed(.bed) else { return }
        if phase == .playing || phase == .butterfly || phase == .toDish || phase == .eating || phase == .teasing
            || phase == .toFountain || phase == .drinking {
            if phase == .toFountain || phase == .drinking { fountain?.stop() }
            wand?.stop()
            dish?.stop()
            garden?.leave()
            yarn?.cancel()
            phase = .toBed
            waking = false
            stride = 0
            return
        }
        if away {
            wake(for: nil)
            return
        }
        guard canLeave else { return }
        depart(.toBed)
        waking = false
        pending = nil
        cushion.needsDisplay = true
    }
    func wake(for activity: PondView.Target?) {
        returningNaturally = false
        if let activity, pending == nil { pending = activity }
        switch phase {
        case .toLitter:
            litter?.finish()
            phase = .returning
        case .inLitter: litter?.hurry()
        case .toTunnel:
            tunnel?.finish()
            phase = .returning
        case .inTunnel: tunnel?.hurry()
        case .toScratch:
            scratch?.finish()
            phase = .returning
        case .scratching: scratch?.leave()
        case .teasing: finishTeasing()
        case .toTree:
            tree?.finish()
            phase = .returning
        case .onTree: tree?.leave()
        case .toDish, .eating: leaveDish()
        case .toFountain, .drinking: leaveFountain()
        case .butterfly: endVisit()
        case .playing:
            finishPlay()
        case .home, .returning: break
        case .toBed: phase = .returning
        case .inBed:
            if !waking {
                nap.wakeNow(startled: true)
                waking = true
            }
        }
    }
    // Keep the feet in front of the carton or aquarium until the cat clears it.
    // Recompute the waypoint every frame so the user can move either destination.
    private func waypoint(to goal: P) -> P {
        let base = home
        let outgoing = phase != .returning
        let far = outgoing ? goal : position
        let near = outgoing ? position : goal
        guard far.y > base.y - 7 else { return goal }
        let dx = far.x - base.x
        if dx > 188 && near.x < base.x + 180 && (outgoing || position.x > base.x + 188) {
            return point(base.x + 188, base.y - 7)
        }
        if dx < -145 && near.x > base.x - 138 && (outgoing || position.x < base.x - 145) {
            return point(base.x - 145, base.y - 7)
        }
        return goal
    }

    private var mustDismount: Bool {
        phase == .inBed || phase == .onTree || phase == .scratching || phase == .inTunnel || phase == .inLitter
    }
    private(set) var paperToy: DesktopYarn?
    var activeToy: DesktopYarn? { paperToy ?? yarn }
    private func retirePaper() {
        paperToy?.window.orderOut(nil)
        paperToy = nil
    }
    private func startPlay(_ toy: DesktopYarn) {
        if toy !== paperToy { retirePaper() }
        wand?.stop()
        if phase == .butterfly { endVisit() }
        if phase == .toTree { tree?.finish() }
        if phase == .toScratch { scratch?.finish() }
        if phase == .toTunnel { tunnel?.finish() }
        if phase == .toLitter { litter?.finish() }
        if phase == .toFountain || phase == .drinking { fountain?.stop() }
        dish?.stop()
        depart(.playing)
        toy.start(at: position)
    }
    private func finishPlay() {
        activeToy?.cancel()
        retirePaper()
        routine.putYarnAway(at: pond.now)
        played(24)
        phase = .returning
        stride = 0
    }
    private func showWalker() {
        if keyboard != nil { return } // positioned once after the activity has advanced
        walkWindow.setFrameOrigin(point(position.x - 65, position.y - 11))
        if !walkWindow.isVisible { walkWindow.orderFrontRegardless() }
        walker.needsDisplay = true
    }
    private var lastActorPaint = -Double.infinity
    var actorScale: CGFloat {
        let settings = CatSettings.shared
        return settings.scale * CatRenderer.walkerArtScale * CatRenderer.desktopMagnification(for: settings.customPetID)
    }
    var reach: CGFloat { keyboard == nil ? 1 : max(1, 1.65 * CatSettings.shared.scale) }
    var actorBottom: CGFloat { ceil(36 * CatSettings.shared.scale) }

    // Furniture keeps its own hit area. Only one click-through canvas follows the
    // cat, so a larger head, tail or jumping pose never gets cropped by a prop.
    private var attachment: (NSView, P)? {
        switch phase {
        case .home: return atStation ? (pond, pond.actorFeet) : nil
        case .inBed: return (cushion, cushion.feet)
        case .onTree: if let tree, let trip = tree.trip { return (tree.view, trip.feet) }
        case .inLitter: if let litter, let visit = litter.visit { return (litter.view, visit.feet) }
        case .inTunnel: if let tunnel, let trip = tunnel.trip { return (tunnel.view, trip.feet) }
        case .scratching: if let scratch, let visit = scratch.visit { return (scratch.view, visit.feet) }
        default: break
        }
        return nil
    }

    func captureActor(_ cursor: P) { walker.capture(cursor) }

    private(set) var motion = DesktopMotion()

    func syncActor() {
        guard away || atStation else {
            if motion.pose != nil { motion = DesktopMotion() }
            if walkWindow.isVisible { walkWindow.orderOut(nil) }
            return
        }
        let anchor = attachment
        motion.update(self, attached: anchor != nil)
        var feet = position
        if let (view, local) = anchor, let window = view.window {
            feet = window.convertPoint(toScreen: view.convert(local, to: nil))
        }
        let unit = CatSettings.shared.scale
        // Leave enough room for the fully extended stride without resizing
        // the window on each transition between a walk and a gallop.
        let siamese = CatSettings.shared.customPetID == VectorCatSkin.siamese.rawValue
        let w = ceil((siamese ? 244 : 170) * unit) * 2
        let h = ceil((siamese ? 300 : 285) * unit) + actorBottom
        let frame = R(x: (feet.x - w / 2).rounded(), y: (feet.y - actorBottom).rounded(), width: w, height: h)
        let moved = walkWindow.frame != frame
        if walkWindow.frame.size != frame.size {
            walkWindow.setFrame(frame, display: false)
        } else if moved {
            walkWindow.setFrameOrigin(frame.origin)
        }
        let starting = !walkWindow.isVisible
        if starting { walkWindow.orderFrontRegardless() }
        walker.capture(NSEvent.mouseLocation)
        let quiet = (phase == .inBed && nap.asleep) || (atStation && !pond.mouse.engaged && !pond.showing)
        if starting || moved || !quiet || pond.now - lastActorPaint >= 1.0 / 15 {
            walker.needsDisplay = true
            lastActorPaint = pond.now
        }
    }

    func drawFurnitureActor(_ pose: CatRenderer.WalkerPose, at anchor: P, in ctx: CGContext) -> Bool {
        guard let (_, local) = attachment else { return false }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: anchor.x - local.x, y: anchor.y - local.y)
        let art = WaterArt(ctx, time)
        switch phase {
        case .home: pond.drawActor(pose, in: ctx, scale: actorScale)
        case .inBed: cushion.drawNap(self, motion: pose, scale: actorScale, in: ctx)
        case .onTree:
            if let tree, let trip = tree.trip {
                art.treeCat(trip, reduced: tree.reduced, motion: pose, scale: actorScale)
                art.cushionSeam()
            }
        case .inLitter: if let visit = litter?.visit { art.litterCat(visit, motion: pose, scale: actorScale) }
        case .inTunnel: if let trip = tunnel?.trip { art.tunnelCat(trip, motion: pose, scale: actorScale) }
        case .scratching: if let visit = scratch?.visit { art.scratchCat(visit, motion: pose, scale: actorScale) }
        default: return false
        }
        return true
    }

    func tick() {
        let now = pond.now
        let dt = max(0, now - previous)
        previous = now
        layout?.tick()
        if phase != .playing && paperToy != nil { retirePaper() }
        if phase == .home && !atStation && available {
            let store = pond.store
            if store.profile.wallet.paperReady == true, let screen = pond.window?.screen {
                if (try? store.apply(.trigger(.paper),revision:store.profile.revision)) != nil {
                    let toy = DesktopYarn(self,frame:screen.visibleFrame,paper:true)
                    paperToy = toy
                    startPlay(toy)
                    manualInteraction = false
                }
            } else if store.profile.wallet.bouquetReady == true, placed(.garden),
                      let garden, garden.window.screen != nil, garden.visit == nil {
                if (try? store.apply(.trigger(.bouquet),revision:store.profile.revision)) != nil {
                    garden.invite(now,special:true)
                    if garden.visit != nil { depart(.butterfly) }
                }
            }
        }
        paperToy?.tick(dt)
        if placed(.bed) { cushion.updateCapture(NSEvent.mouseLocation) }
        if saveWarningUntil >= 0 && now >= saveWarningUntil {
            saveWarningUntil = -1
            cushion.needsDisplay = true
        }
        if automaticStation && (yarn?.requested == true || wand?.interested == true || !routine.enabled) {
            pending = nil
            automaticStation = false
        }
        if placed(.yarn), let toy = yarn {
            toy.tick(dt)
            if toy.requested && pending == nil && canLeave {
                if mustDismount {
                    wake(for: nil)
                } else {
                    startPlay(toy)
                }
            }
        }
        if placed(.wand), let wand {
            wand.tick(dt)
            if wand.interested && phase != .teasing && pending == nil && canLeave {
                if mustDismount {
                    wake(for: nil)
                } else { beginTeasing(wand) }
            }
        }
        if placed(.litter) { litter?.update(now) }
        if placed(.fountain) { fountain?.update(now) }
        if placed(.tunnel) { tunnel?.update(now) }
        if placed(.scratch) { scratch?.update(now) }
        if placed(.tree) { tree?.update(now) }
        if placed(.dish) { dish?.view.updateCapture(NSEvent.mouseLocation) }
        if placed(.garden) { garden?.tick(now) }
        if let moving = layout?.moving, let panel = layout?.panel(moving), panel.ignoresMouseEvents {
            panel.ignoresMouseEvents = false
        }
        // A fishing or hunting session temporarily owns the seated pose.
        // Leave the result visible, then walk back to the live keyboard position.
        if phase == .home && atStation && !pond.showing && pond.mouse.stage == .idle
            && !watchingFish && now - pond.result > 1.85 && pond.down == nil {
            depart(.returning)
        }
        if phase == .home {
            if !arranging { routine.idle(dt) }
            if !atStation { decide(now, elapsed: dt) }
            if phase == .toBed { return }
        } else if phase == .returning && returningNaturally {
            // A second need can take us directly from one item to the next.
            returningNaturally = false
            if routine.enabled, available, let next = needs.urgent { startNeed(next) }
        }
        switch phase {
        case .inLitter:
            guard let litter else { phase = .returning; return }
            litter.step(dt)
            if litter.visit?.stage == .done {
                if manualInteraction { pond.store.interaction(.tend) }
                position = litter.goal
                litter.finish()
                returningNaturally = true
                stride = 0
                phase = .returning
                showWalker()
            }
        case .inTunnel:
            guard let tunnel else { phase = .returning; return }
            tunnel.step(dt)
            if tunnel.trip?.stage == .done {
                if manualInteraction { pond.store.interaction(.play) }
                position = tunnel.exit
                tunnel.finish()
                played(12)
                returningNaturally = true
                stride = 0
                phase = .returning
                showWalker()
            }
        case .scratching:
            guard let scratch else { phase = .returning; return }
            scratch.step(dt)
            if scratch.visit?.done == true {
                if manualInteraction { pond.store.interaction(.play) }
                position = scratch.goal
                scratch.finish()
                played(9)
                returningNaturally = true
                stride = 0
                phase = .returning
                showWalker()
            }
        case .teasing:
            guard let chase = wand?.chase else { finishTeasing(); return }
            position = chase.position
            direction = chase.facing
            if chase.stage == .done {
                if manualInteraction { pond.store.interaction(.play) }
                finishTeasing()
                returningNaturally = true
            }
            showWalker()
        case .toTree where tree == nil:
            phase = .returning
        case .onTree:
            guard let tree else { phase = .returning; return }
            tree.step(dt, tired: napAfterPlay || routine.fatigue >= 66)
            if tree.trip?.done == true {
                if manualInteraction { pond.store.interaction(.play) }
                position = tree.goal
                if tree.trip?.rested == true { routine.rested() }
                else { played(20) }
                tree.finish()
                returningNaturally = true
                stride = 0
                phase = .returning
                showWalker()
            }
        case .butterfly:
            garden?.fly(now)
            guard let visit = garden?.visit, !visit.done else {
                endVisit()
                return
            }
            position = pond.reduced ? visit.launch : visit.feet
            direction = visit.facing
            showWalker()
        case .playing:
            guard let chase = activeToy?.chase else {
                finishPlay()
                return
            }
            position = chase.position
            direction = chase.facing
            showWalker()
            if chase.phase == .done {
                if manualInteraction { pond.store.interaction(.play) }
                finishPlay()
                returningNaturally = true
            }
        case .home: break
        case .drinking:
            guard let fountain, let session = fountain.session else { leaveFountain(); return }
            if position != fountain.goal || fountain.view.dragging {
                if session.satisfied { leaveFountain() }
                else {
                    fountain.retarget()
                    phase = .toFountain
                    stride = 0
                }
            } else {
                fountain.step(dt)
                if fountain.session?.done == true {
                    if manualInteraction { pond.store.interaction(.tend) }
                    leaveFountain()
                    returningNaturally = true
                } else { showWalker() }
            }
        case .eating:
            guard let dish else { leaveDish(); return }
            if !dish.satisfied && (position != dish.goal || dish.view.dragging) {
                dish.stop()
                phase = .toDish
            } else if !dish.view.held && !dish.eat() {
                returningNaturally = dish.satisfied
                leaveDish()
            } else { showWalker() }
        case .toBed, .toDish, .toTree, .toScratch, .toTunnel, .toFountain, .toLitter, .returning:
            var goal = phase == .toBed ? bed : home
            if phase == .returning, let pending, let station = station(for: pending) {
                goal = station.destination(forGame: !automaticStation || pending == .box)
            }
            if phase == .toTree, let tree { goal = tree.goal }
            if phase == .toScratch, let scratch { goal = scratch.goal }
            if phase == .toTunnel, let tunnel { goal = tunnel.entrance }
            if phase == .toLitter, let litter { goal = litter.goal }
            if phase == .toFountain, let fountain { goal = fountain.goal }
            if phase == .toDish {
                guard let dish, dish.fish != nil else { leaveDish(); return }
                goal = dish.goal
            }
            let distance = hypot(goal.x - position.x, goal.y - position.y)
            let speed: CGFloat
            if keyboard != nil && CatSettings.shared.customPetID == VectorCatSkin.siamese.rawValue && !pond.reduced {
                // Accelerate out of rest, blend into a walk and brake at the
                // destination. The old 600pt threshold jumped from 540 to 158.
                let blend = ease((distance - 145) / (pending == nil ? 525 : 260))
                let cruise = min(950, max(460, distance * 0.9))
                let desired = min(158 + (cruise - 158)*blend, max(42, sqrt(distance*1800)))
                if stride == 0 { travelSpeed = 0 }
                travelSpeed += min(2100*dt, max(-2100*dt, desired - travelSpeed))
                speed = travelSpeed
                running = speed > 250
            } else {
                running = distance > 600 || pending != nil
                speed = running ? max(325, distance * 0.9) : 158
            }
            var budget = pond.reduced ? CGFloat.infinity : dt * speed
            let route = layout == nil ? [waypoint(to: goal), goal] : [goal]
            for target in route {
                let dx = target.x - position.x
                let dy = target.y - position.y
                let length = hypot(dx, dy)
                if length < 0.01 {
                    position = target
                    continue
                }
                if abs(dx) > 0.5 { direction = dx > 0 ? 1 : -1 }
                let step = min(length, budget)
                stride += step * 2 * CGFloat.pi / ((running ? 94 : 59) * (keyboard == nil ? 1 : actorScale / 0.8))
                budget -= step
                if step < length {
                    position.x += dx * step / length
                    position.y += dy * step / length
                    break
                }
                position = target
            }
            // In integrated play the same actor window follows the cat onto
            // furniture. syncActor owns its visibility, including the return
            // to the keyboard. Only the standalone demo hands off drawing.
            if position == goal && phase == .toLitter, let litter {
                if litter.view.held { showWalker() }
                else {
                    if keyboard == nil { walkWindow.orderOut(nil) }
                    phase = .inLitter
                    litter.start()
                }
            } else if position == goal && phase == .toTunnel, let tunnel {
                if tunnel.view.held { showWalker() }
                else {
                    if keyboard == nil { walkWindow.orderOut(nil) }
                    phase = .inTunnel
                    tunnel.enter()
                }
            } else if position == goal && phase == .toScratch, let scratch {
                if scratch.view.held { showWalker() }
                else {
                    if keyboard == nil { walkWindow.orderOut(nil) }
                    phase = .scratching
                    scratch.start()
                }
            } else if position == goal && phase == .toTree, let tree {
                if tree.view.held { showWalker() }
                else {
                    if keyboard == nil { walkWindow.orderOut(nil) }
                    phase = .onTree
                    tree.start(sleep: treeSleep)
                }
            } else if position == goal && phase == .toFountain, let fountain {
                if !fountain.view.held {
                    phase = .drinking
                    fountain.arrive()
                }
                showWalker()
            } else if position == goal && phase == .toDish, let dish {
                if !dish.view.held {
                    phase = .eating
                    dish.arrive()
                }
                showWalker()
            } else if position == goal {
                if keyboard == nil { walkWindow.orderOut(nil) }
                position = goal
                if phase == .toBed {
                    if manualInteraction { pond.store.interaction(.tend) }
                    phase = .inBed
                    nap = RoamDirector.Nap(hold: 30)
                    if pond.reduced { nap.t = RoamDirector.Nap.settleTime }
                    cushion.needsDisplay = true
                } else {
                    phase = .home
                    nextDecision = now + .random(in: 3...6)
                    let resume = pending
                    pending = nil
                    if let resume {
                        if let station = station(for: resume) {
                            pond.faceStation(station, at: goal, automatic: automaticStation)
                        }
                        let automatic = automaticStation
                        automaticStation = false
                        if automatic { observe(resume) }
                        else { pond.action(resume) }
                    }
                }
            } else {
                showWalker()
            }
        case .inBed:
            if !cushion.dragging { nap.t += dt * nap.speed }
            if nap.t >= nap.total || (pond.reduced && waking) {
                position = bed
                routine.rested()
                returningNaturally = !waking
                phase = .returning
                stride = 0
            }
            if keyboard == nil { cushion.needsDisplay = true }
        }
    }
}
