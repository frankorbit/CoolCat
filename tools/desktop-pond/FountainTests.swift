import AppKit

extension Demo {
    func checkFountain(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_FOUNTAIN_FRAMES"] == "1"
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        panel.orderFrontRegardless()
        p.mouse.rest(p.now)
        p.reduced = false
        p.welcome = 0
        p.result = p.now - 5
        p.pet = p.now - 5
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let base = panel.frame.origin
        let before = p.store.profile
        let r = DesktopRest(p)
        r.addFountain(date: { clock })
        let fountain = r.fountain!
        let win = fountain.window
        let v = fountain.view
        let windows = [panel!, win, r.walkWindow]
        let area = R(x: base.x, y: base.y, width: 600, height: 212)
        func shot(_ name: String) {
            renderDesktop(out.appendingPathComponent(name + ".png"), area: area, windows: windows)
        }
        func tick(_ dt: Double) {
            clock.addTimeInterval(dt)
            p.tick(p.now + dt)
        }
        func send(_ type: NSEvent.EventType, _ at: P) {
            let event = NSEvent.mouseEvent(
                with: type, location: win.convertPoint(fromScreen: at), modifierFlags: [], timestamp: p.now,
                windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            win.sendEvent(event)
        }
        func center() -> P { point(win.frame.midX, win.frame.minY + 34) }
        func click() {
            let at = center()
            v.capture(at)
            precondition(!win.ignoresMouseEvents)
            send(.leftMouseDown, at)
            send(.leftMouseUp, at)
        }
        func drag(_ origin: P) {
            let from = center()
            let to = point(origin.x + 108, origin.y + 34)
            let bed = r.bedWindow.frame.origin
            v.capture(from)
            send(.leftMouseDown, from)
            send(.leftMouseDragged, to)
            precondition(v.dragging)
            tick(0.05)
            send(.leftMouseUp, to)
            precondition(!v.held && !v.dragging && panel.frame.origin == base && r.bedWindow.frame.origin == bed)
        }
        v.capture(base)
        precondition(!win.canBecomeKey && win.ignoresMouseEvents && !fountain.thirsty)
        drag(point(base.x + 360, base.y + 10))
        let saved = win.frame.origin
        tick(14.25)
        precondition(!r.away && !fountain.thirsty)
        var approach = false
        var first = false
        var second = false
        var satisfied = false
        var count = 0
        while count < 320 {
            autoreleasepool {
                tick(1.0 / 24)
                if r.phase == .toFountain {
                    precondition(fountain.thirsty && r.walkWindow.isVisible && r.walkWindow.ignoresMouseEvents)
                    approach = true
                }
                if let drink = fountain.session {
                    precondition(r.phase == .drinking && r.position == fountain.goal)
                    if drink.tongue > 0.84 && !first {
                        shot("lap")
                        first = true
                    }
                    if drink.secondRound && drink.tongue > 0.84 && !second {
                        shot("sip")
                        second = true
                    }
                    if drink.satisfied && !satisfied {
                        precondition(!fountain.thirsty)
                        shot("drank")
                        satisfied = true
                    }
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", count)), area: area, windows: windows)
                }
            }
            count += 1
            if satisfied && !r.away { break }
        }
        precondition(approach && first && second && satisfied && !r.away && fountain.session == nil)
        let restored = DesktopFountain(r, date: { clock })
        precondition(restored.window.frame.origin == saved && !restored.thirsty)
        restored.window.orderOut(nil)
        clock.addTimeInterval(105)
        tick(1)
        precondition(!fountain.thirsty && !r.away)
        p.action(.bowl)
        clock.addTimeInterval(90)
        tick(0.1)
        precondition(fountain.thirsty && p.showing && !r.away)
        p.action(.bowl)
        r.toggle()
        tick(6)
        tick(2)
        click()
        precondition(r.nap.asleep && fountain.session == nil)
        r.toggle()
        tick(2)
        tick(6)
        tick(0.1)
        precondition(r.phase == .toFountain)
        drag(point(base.x + 435, base.y + 42))
        tick(5)
        precondition(r.phase == .drinking && r.position == fountain.goal)
        tick(1.05)
        drag(point(base.x + 390, base.y + 14))
        precondition(fountain.thirsty && fountain.session == nil && r.phase == .toFountain)
        tick(4)
        precondition(r.phase == .drinking && r.position == fountain.goal)
        p.action(.box)
        tick(6)
        precondition(fountain.thirsty && !r.away && p.mouse.stage == .rustle)
        p.mouse.rest(p.now)
        // Move the cat's home to the opposite side and verify the mirrored drinking pose.
        drag(point(base.x+230,base.y+10))
        panel.setFrameOrigin(point(base.x+468,base.y))
        click()
        tick(5)
        tick(0.60)
        precondition(fountain.session?.facing == -1 && r.position == fountain.goal)
        shot("left-lap")
        click()
        tick(5)
        panel.setFrameOrigin(base)
        precondition(!r.away && fountain.thirsty)
        p.reduced = true
        click()
        tick(0.1)
        precondition(fountain.session?.reduced == true && fountain.session?.tongue == 0)
        tick(7)
        tick(1)
        precondition(!fountain.thirsty && !r.away)
        click()
        tick(0.1)
        click()
        tick(1)
        precondition(!r.away && fountain.session == nil && p.store.profile == before)
        fountain.reset()
        for w in windows + [r.bedWindow] { w.orderOut(nil) }
        print(
            "Fountain passed: thirst, walk, lap and swallow, cooldown, restore, drag, retarget, interruption, fishing, sleep, manual call, reduced motion. Frames: \(count)"
        )
    }
}
