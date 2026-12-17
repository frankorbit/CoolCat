import AppKit

extension Demo {
    func checkGarden(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_GARDEN_FRAMES"] == "1"
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        let before = p.store.profile
        panel.orderFrontRegardless()
        p.mouse.rest(p.now)
        p.reduced = false
        p.welcome = 0
        p.result = p.now - 5
        p.pet = p.now - 5
        let base = panel.frame.origin
        let r = DesktopRest(p)
        var clock = Date(timeIntervalSince1970: 1_790_000_000)
        r.addGarden(date: { clock })
        let garden = r.garden!
        let win = garden.window
        let area = R(x: base.x, y: base.y, width: 838, height: 276)
        let windows = [panel!, r.bedWindow, win, r.walkWindow, garden.butterflyWindow]
        func shot(_ name: String) {
            renderDesktop(out.appendingPathComponent(name + ".png"), area: area, windows: windows)
        }
        func frame(_ i: Int) {
            if export {
                renderDesktop(
                    frames.appendingPathComponent(String(format: "%03d.png", i)), area: area, windows: windows)
            }
        }
        func tick(_ seconds: Double) { p.tick(p.now + seconds) }
        func send(_ type: NSEvent.EventType, _ at: P) {
            let event = NSEvent.mouseEvent(
                with: type, location: win.convertPoint(fromScreen: at), modifierFlags: [], timestamp: p.now,
                windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            win.sendEvent(event)
        }
        func click() {
            let pos = point(win.frame.midX, win.frame.minY + 39)
            garden.view.updateCapture(pos)
            precondition(!win.ignoresMouseEvents)
            send(.leftMouseDown, pos)
            send(.leftMouseUp, pos)
        }
        precondition(!win.canBecomeKey && garden.thirsty && garden.growth == 0)
        let pot = point(win.frame.midX, win.frame.minY + 39)
        garden.view.updateCapture(pot)
        send(.leftMouseDown, pot)
        let shifted = point(pot.x - 18, pot.y + 14)
        send(.leftMouseDragged, shifted)
        send(.leftMouseUp, shifted)
        let placed = win.frame.origin
        precondition(placed == garden.plant.origin && garden.plant.drinks == 0 && panel.frame.origin == base)
        garden.view.updateCapture(base)
        precondition(win.ignoresMouseEvents)
        shot("seedling")
        for i in 0..<3 {
            let start = clock
            click()
            let state = garden.plant
            precondition(state.drinks == i + 1)
            click()
            precondition(state == garden.plant)
            for j in 0..<56 {
                autoreleasepool {
                    clock = start.addingTimeInterval(Double(j) / 55 * 30)
                    tick(1.0 / 24)
                    if i == 0 && j == 19 {
                        shot("watering")
                        let url = p.store.url.deletingLastPathComponent().appendingPathComponent("garden-v1.json")
                        let saved = try! JSONDecoder().decode(FlowerPlant.self, from: Data(contentsOf: url))
                        precondition(saved.growth(at: clock) == garden.growth)
                        precondition(saved.growth(at: clock.addingTimeInterval(180)) == 1.0 / 3)
                    }
                    frame(i * 56 + j)
                }
            }
            let settled = garden.growth
            clock.addTimeInterval(300)
            precondition(garden.growth == settled)
            if i < 2 { precondition(garden.thirsty && garden.due == nil) }
            shot(["leaves", "buds", "flowers"][i])
        }
        precondition(garden.growth == 1 && garden.due != nil)
        let delay = garden.due! - p.now
        precondition((4.9...12.1).contains(delay))
        tick(delay + 0.01)
        precondition(r.phase == .butterfly && garden.visit != nil && garden.butterflyWindow.ignoresMouseEvents)
        let flight = garden.visit!
        var jumped = false
        for i in 0..<158 {
            autoreleasepool {
                tick(1.0 / 24)
                frame(168 + i)
                if i == 40 { shot("visitor") }
                if let visit = garden.visit, visit.height > 80 && !jumped {
                    jumped = true
                    precondition(r.walkWindow.isVisible && r.walkWindow.ignoresMouseEvents)
                    precondition(hypot(visit.feet.x - visit.butterfly.x, visit.feet.y - visit.butterfly.y) < 68)
                    shot("pounce")
                }
            }
        }
        precondition(jumped && flight.end < 6.58 && garden.visit == nil && !garden.butterflyWindow.isVisible)
        tick(6)
        precondition(!r.away)
        p.action(.bowl)
        tick(90)
        precondition(p.showing && garden.visit == nil && !r.away)
        p.action(.bowl)
        r.toggle()
        tick(8)
        tick(2)
        precondition(r.nap.asleep && garden.visit == nil)
        r.toggle()
        tick(1)
        tick(6)
        tick(0.1)
        precondition(garden.visit != nil)
        p.action(.box)
        precondition(garden.visit == nil)
        tick(6)
        precondition(p.mouse.stage == .rustle)
        let state = garden.plant
        click()
        precondition(garden.growth == 1 && garden.plant.drinks == 4)
        let restored = DesktopGarden(r, date: { clock })
        precondition(
            restored.window.frame.origin == placed && restored.growth == 1 && restored.plant.origin == state.origin)
        precondition(p.store.profile == before)
        restored.window.orderOut(nil)
        for w in windows { w.orderOut(nil) }
        print(
            "Garden passed: drag, dry pause, timed growth, repeated watering, flowering, random visit, pounce, fishing and sleep exclusion, box interruption, restore"
        )
    }
}
