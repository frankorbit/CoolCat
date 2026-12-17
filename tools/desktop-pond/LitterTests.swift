import AppKit

extension Demo {
    func checkLitter(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_LITTER_FRAMES"] == "1"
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
        r.addLitter(date: { clock })
        let litter = r.litter!
        let win = litter.window
        let v = litter.view
        let windows = [panel!, win, r.walkWindow]
        let area = R(x: base.x, y: base.y, width: 632, height: 204)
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
            let to = point(origin.x + 144, origin.y + 34)
            let bed = r.bedWindow.frame.origin
            let age = litter.visit?.age
            v.capture(from)
            send(.leftMouseDown, from)
            send(.leftMouseDragged, to)
            precondition(v.dragging)
            tick(0.05)
            precondition(litter.visit?.age == age)
            send(.leftMouseUp, to)
            precondition(!v.held && !v.dragging && panel.frame.origin == base && r.bedWindow.frame.origin == bed)
        }
        v.capture(base)
        precondition(!win.canBecomeKey && win.ignoresMouseEvents && !litter.ready)
        drag(point(base.x + 337, base.y + 12))
        let saved = win.frame.origin
        clock.addTimeInterval(24.3)
        precondition(!r.away && !litter.ready)
        var walked = false
        var squat = false
        var turned = false
        var dug = false
        var covered = false
        var off = false
        var previous: CGFloat = 0
        var count = 0
        while count < 340 {
            autoreleasepool {
                tick(1.0 / 24)
                if r.phase == .toLitter {
                    precondition(litter.ready && r.walkWindow.isVisible && r.walkWindow.ignoresMouseEvents)
                    walked = true
                }
                if let visit = litter.visit {
                    precondition(r.phase == .inLitter && !r.walkWindow.isVisible)
                    precondition(visit.coverage >= previous && visit.coverage <= 1)
                    previous = visit.coverage
                    if visit.stage == .squat && visit.age > 1.5 && !squat {
                        shot("squat")
                        squat = true
                    }
                    if visit.stage == .turn && !turned {
                        precondition(squat && visit.clump)
                        shot("turn")
                        turned = true
                    }
                    if visit.stage == .bury && visit.rake > 2.25 && !dug {
                        precondition(turned && visit.clump && visit.coverage > 0 && litter.ready)
                        shot("dig")
                        dug = true
                    }
                    if visit.stage == .inspect && !covered {
                        precondition(dug && !visit.clump && visit.coverage == 1 && !litter.ready)
                        shot("covered")
                        covered = true
                    }
                    if visit.stage == .leave {
                        precondition(covered)
                        off = true
                    }
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", count)), area: area, windows: windows)
                }
            }
            count += 1
            if off && !r.away { break }
        }
        precondition(walked && off && !r.away && litter.visit == nil && litter.mound > 0)
        let restored = DesktopLitter(r, date: { clock })
        precondition(restored.window.frame.origin == saved && !restored.ready)
        restored.window.orderOut(nil)
        clock.addTimeInterval(160)
        tick(1)
        precondition(!litter.ready && !r.away)
        p.action(.bowl)
        clock.addTimeInterval(155)
        tick(0.1)
        precondition(litter.ready && p.showing && !r.away)
        p.action(.bowl)
        r.toggle()
        tick(6)
        tick(2)
        click()
        precondition(r.nap.asleep && litter.visit == nil)
        r.toggle()
        tick(2)
        tick(6)
        tick(0.1)
        precondition(r.phase == .toLitter)
        drag(point(base.x + 412, base.y + 48))
        tick(5)
        precondition(r.phase == .inLitter && r.position == litter.goal)
        tick(1.5)
        drag(point(base.x + 323, base.y + 16))
        precondition(litter.ready && litter.visit?.stage == .squat)
        p.action(.box)
        tick(1.1)
        precondition(litter.visit?.hurrying == true && !p.mouse.engaged)
        tick(2)
        precondition(!litter.ready && r.position == litter.goal && r.phase == .returning)
        tick(6)
        precondition(!r.away && p.mouse.stage == .rustle)
        p.mouse.rest(p.now)
        p.reduced = true
        click()
        tick(0.1)
        precondition(litter.visit?.reduced == true && litter.visit?.jumping == false)
        tick(10)
        tick(1)
        precondition(!r.away && !litter.ready)
        click()
        click()
        tick(1)
        precondition(!r.away && litter.visit == nil && p.store.profile == before)
        litter.reset()
        for w in windows + [r.bedWindow] { w.orderOut(nil) }
        print(
            "Litter passed: automatic walk, squat, turn, progressive burial, departure, cooldown, drag, retarget, pause, restore, fishing, sleep, box, reduced motion. Frames: \(count)"
        )
    }
}
