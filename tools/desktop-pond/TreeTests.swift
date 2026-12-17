import AppKit

extension Demo {
    func checkTree(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_TREE_FRAMES"] == "1"
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        panel.orderFrontRegardless()
        p.mouse.rest(p.now)
        p.welcome = 0
        p.result = p.now - 5
        p.pet = p.now - 5
        p.reduced = false
        // Even without manual input a tired cat settles after playing, then dismounts.
        var sleepy = TreeTrip(sleep: false, reduced: false)
        for _ in 0..<300 where !sleepy.asleep { sleepy.advance(0.05, reduced: false, tired: true) }
        precondition(sleepy.asleep && sleepy.rested)
        sleepy.advance(35, reduced: false, tired: true)
        sleepy.advance(2, reduced: false, tired: true)
        precondition(sleepy.done)
        let before = p.store.profile
        let base = panel.frame.origin
        let r = DesktopRest(p)
        r.addTree()
        let tree = r.tree!
        let win = tree.window
        let v = tree.view
        let windows = [panel!, win, r.walkWindow]
        let area = R(x: base.x, y: base.y, width: 626, height: 352)
        func shot(_ name: String) {
            renderDesktop(out.appendingPathComponent(name + ".png"), area: area, windows: windows)
        }
        func tick(_ dt: Double) { p.tick(p.now + dt) }
        func pos(_ x: CGFloat, _ y: CGFloat) -> P { win.convertPoint(toScreen: v.convert(point(x, y), to: nil)) }
        func send(_ type: NSEvent.EventType, _ cursor: P) {
            let event = NSEvent.mouseEvent(
                with: type, location: win.convertPoint(fromScreen: cursor), modifierFlags: [], timestamp: p.now,
                windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            win.sendEvent(event)
        }
        func click(top: Bool) {
            let at = top ? pos(170, 94) : pos(165, 270)
            v.capture(at)
            precondition(!win.ignoresMouseEvents)
            send(.leftMouseDown, at)
            send(.leftMouseUp, at)
        }
        func drag(_ origin: P) {
            let from = pos(89, 234)
            let to = point(from.x - win.frame.minX + origin.x, from.y - win.frame.minY + origin.y)
            v.capture(from)
            send(.leftMouseDown, from)
            send(.leftMouseDragged, to)
            send(.leftMouseUp, to)
            precondition(!v.dragging && panel.frame.origin == base)
        }
        drag(point(base.x + 330, base.y + 7))
        v.capture(pos(42, 150))
        precondition(win.ignoresMouseEvents && !win.canBecomeKey && !r.away)
        precondition((15.9...28.1).contains(tree.due - p.now))
        var climbed = false
        var tapped = false
        var perched = false
        var slept = false
        var landed = false
        var snooze = 0
        var count = 0
        while count < 480 {
            autoreleasepool {
                if count == 12 { click(top: false) }
                tick(1.0 / 20)
                if let trip = tree.trip {
                    precondition(r.phase == .onTree && !r.walkWindow.isVisible)
                    if trip.stage == .climb && trip.age > 0.4 && !climbed {
                        shot("climbing")
                        climbed = true
                    }
                    if trip.stage == .bat && trip.swing > 0.42 && !tapped {
                        shot("swat")
                        tapped = true
                    }
                    if trip.stage == .perch && trip.age > 0.6 && !perched {
                        shot("perch")
                        perched = true
                        click(top: true)
                    }
                    if trip.asleep {
                        snooze += 1
                        if snooze == 18 {
                            shot("doze")
                            slept = true
                        }
                        if snooze == 56 { click(top: true) }
                    }
                    if trip.stage == .land { landed = true }
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", count)), area: area, windows: windows)
                }
            }
            count += 1
            if landed && !r.away { break }
        }
        precondition(climbed && tapped && perched && slept && landed && !r.away)
        precondition(tree.trip == nil && !r.walkWindow.isVisible)
        // The next idle visit starts automatically, without a click.
        tick(tree.due - p.now + 0.05)
        precondition(r.phase == .onTree && tree.trip != nil)
        p.action(.bowl)
        tick(3)
        tick(5)
        precondition(p.showing && !r.away && tree.trip == nil)
        tick(tree.due - p.now + 1)
        precondition(r.phase == .home && p.showing)
        p.action(.bowl)
        p.mouse.rest(p.now)
        click(top: true)
        tick(5)
        tick(6)
        tick(3)
        precondition(tree.trip?.asleep == true)
        drag(point(base.x + 360, base.y + 20))
        precondition(tree.trip?.asleep == true && !r.walkWindow.isVisible)
        let restored = DesktopTree(r)
        precondition(restored.window.frame.origin == win.frame.origin)
        restored.window.orderOut(nil)
        tick(35)
        tick(2)
        tick(6)
        precondition(!r.away && tree.trip == nil)
        p.reduced = true
        click(top: true)
        tick(0.1)
        tick(3)
        tick(1)
        precondition(tree.trip?.asleep == true)
        p.action(.box)
        tick(1)
        tick(1)
        precondition(!r.away && p.mouse.stage == .rustle && p.store.profile == before)
        for w in windows + [r.bedWindow] { w.orderOut(nil) }
        print(
            "Tree passed: drag, click-through, climb, swats, high nap, wake, automatic play, interruptions, restore, reduced motion. Frames: \(count)"
        )
    }
}
