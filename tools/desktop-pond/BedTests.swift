import AppKit

func renderDesktop(_ url: URL, area: R, windows: [NSWindow]) {
    // Only render our own transparent panels. Never sample other apps.
    let result = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(area.width) * 2, pixelsHigh: Int(area.height) * 2,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    result.size = area.size
    let ctx = NSGraphicsContext(bitmapImageRep: result)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    for w in windows where w.isVisible {
        let view = w.contentView!
        let bm = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width) * 2,
            pixelsHigh: Int(view.bounds.height) * 2, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        bm.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: bm)
        ctx.cgContext.draw(bm.cgImage!, in: w.frame.offsetBy(dx: -area.minX, dy: -area.minY))
    }
    NSGraphicsContext.restoreGraphicsState()
    try! result.representation(using: .png, properties: [:])!.write(to: url)
}

extension Demo {
    func checkBed(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_BED_FRAMES"] == "1"
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        let original = p.store.profile
        panel.orderFrontRegardless()
        let homeOrigin = panel.frame.origin
        let r = DesktopRest(p)
        let bed = r.bedWindow
        let start = bed.frame.origin
        let area = R(origin: homeOrigin, size: CGSize(width: 650, height: 250))
        func tick(_ dt: Double) { p.tick(p.now + dt) }
        func capture(_ url: URL) {
            renderDesktop(url, area: area, windows: [panel!, bed, r.walkWindow])
        }
        func snapshot(_ name: String) { capture(out.appendingPathComponent(name + ".png")) }
        func send(_ type: NSEvent.EventType, _ screenPoint: P) {
            let ev = NSEvent.mouseEvent(
                with: type, location: bed.convertPoint(fromScreen: screenPoint), modifierFlags: [], timestamp: p.now,
                windowNumber: bed.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            bed.sendEvent(ev)
        }
        func drag(_ x: CGFloat, _ y: CGFloat) {
            let before = r.bed
            let goal = point(before.x + x, before.y + y)
            r.cushion.updateCapture(before)
            precondition(!bed.ignoresMouseEvents)
            send(.leftMouseDown, before)
            send(.leftMouseDragged, goal)
            send(.leftMouseUp, goal)
            precondition(hypot(goal.x - r.bed.x, goal.y - r.bed.y) < 2 && panel.frame.origin == homeOrigin)
        }
        func click() {
            let pt = r.bed
            r.cushion.updateCapture(pt)
            send(.leftMouseDown, pt)
            send(.leftMouseUp, pt)
        }
        p.reduced = false
        p.mouse.rest(p.now)
        p.result = p.now - 4
        r.cushion.updateCapture(homeOrigin)
        precondition(bed.ignoresMouseEvents && !bed.canBecomeKey)
        snapshot("awake")
        let grab = r.bed
        r.cushion.updateCapture(grab)
        send(.leftMouseDown, grab)
        for frame in 0..<30 {
            let u = ease((CGFloat(frame) - 4) / 20)
            let cursor = point(grab.x + 50 * u, grab.y + 65 * u)
            send(.leftMouseDragged, cursor)
            if export { capture(frames.appendingPathComponent(String(format: "%03d.png", frame))) }
        }
        send(.leftMouseUp, r.bed)
        precondition(panel.frame.origin == homeOrigin && bed.frame.origin != start)

        precondition(!r.away)
        tick(91)
        precondition(r.phase == .toBed && p.target(point(150, 155)) == nil)
        let t = p.now
        for frame in 0..<156 {
            autoreleasepool {
                p.tick(t + Double(frame) / 24)
                if frame == 23 {
                    precondition(r.walkWindow.isVisible && r.walkWindow.ignoresMouseEvents)
                    snapshot("walk")
                    drag(4, -2)
                }
                if export { capture(frames.appendingPathComponent(String(format: "%03d.png", frame + 30))) }
            }
        }
        precondition(r.phase == .inBed && r.nap.asleep && r.position == r.bed && !r.walkWindow.isVisible)
        snapshot("sleep")
        drag(-40, 16)
        precondition(r.phase == .inBed && r.nap.asleep)
        snapshot("moved")
        tick(31)
        tick(4)
        precondition(!r.away && !r.walkWindow.isVisible)
        click()
        tick(4)
        tick(2)
        precondition(r.phase == .inBed)
        p.action(.bowl)
        tick(1)
        tick(4)
        precondition(p.showing && !r.away)
        tick(95)
        precondition(!r.away && p.cast?.phase == .bite)
        p.action(.bowl)
        tick(3)
        tick(4)
        precondition(r.phase == .inBed)
        click()
        tick(1)
        tick(4)
        precondition(!r.away && !p.showing)
        p.reduced = true
        r.played(95)
        tick(3)
        tick(0.05)
        precondition(r.phase == .inBed && r.nap.asleep && !r.walkWindow.isVisible)
        p.action(.box)
        tick(0.1)
        tick(0.1)
        precondition(!r.away && p.mouse.stage == .rustle)
        tick(1)
        p.action(.box)
        tick(100)
        precondition(!r.away && p.mouse.engaged)
        let saved = bed.frame.origin
        precondition(saved != start && original.fish == p.store.profile.fish)
        bed.orderOut(nil)
        let restored = DesktopRest(p)
        precondition(restored.bedWindow.frame.origin == saved)
        restored.place(point(-1e6, -1e6), on: panel.screen)
        precondition(panel.screen!.visibleFrame.contains(restored.bedWindow.frame))
        restored.bedWindow.orderOut(nil)
        panel.orderOut(nil)
        print(
            "Bed passed: drag, independent position, automatic sleep, retarget, drag while sleeping, wake, deferred play, reduced motion, restore, screen bounds"
        )
    }
}
