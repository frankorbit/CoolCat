import AppKit

extension Demo {
    func checkScratch(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_SCRATCH_FRAMES"] == "1"
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        panel.orderFrontRegardless()
        p.mouse.rest(p.now)
        p.reduced = false
        p.welcome = 0
        p.result = p.now - 5
        p.pet = p.now - 5
        let base = panel.frame.origin
        let before = p.store.profile
        let r = DesktopRest(p)
        r.addScratch()
        let board = r.scratch!
        let win = board.window
        let view = board.view
        let windows = [panel!, win, r.walkWindow]
        let area = R(x: base.x, y: base.y, width: 592, height: 204)
        func shot(_ name: String) {
            renderDesktop(out.appendingPathComponent(name + ".png"), area: area, windows: windows)
        }
        func tick(_ dt: Double) { p.tick(p.now + dt) }
        func send(_ type: NSEvent.EventType, _ at: P) {
            let e = NSEvent.mouseEvent(
                with: type, location: win.convertPoint(fromScreen: at), modifierFlags: [], timestamp: p.now,
                windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            win.sendEvent(e)
        }
        func center() -> P { point(win.frame.midX, win.frame.minY + 37) }
        func press() {
            view.capture(center())
            precondition(!win.ignoresMouseEvents)
            send(.leftMouseDown, center())
        }
        func drag(_ dx: CGFloat, _ dy: CGFloat) {
            let to = point(center().x + dx, center().y + dy)
            let previous = board.visit?.age
            let bed = r.bedWindow.frame.origin
            press()
            send(.leftMouseDragged, to)
            precondition(view.dragging)
            tick(0.05)
            precondition(previous == board.visit?.age)
            send(.leftMouseUp, to)
            precondition(!view.held && !view.dragging && r.bedWindow.frame.origin == bed && panel.frame.origin == base)
        }
        func click() {
            press()
            send(.leftMouseUp, center())
        }
        precondition((8.9...14.1).contains(board.due - p.now))
        p.action(.bowl)
        tick(0.1)
        precondition(!win.isVisible && p.showing && !r.away)
        p.action(.bowl)
        tick(0.1)
        precondition(win.isVisible)
        drag(104, 6)
        precondition(!r.away)
        view.capture(base)
        precondition(win.ignoresMouseEvents && !win.canBecomeKey)
        let saved = win.frame.origin
        let another = DesktopScratch(r)
        precondition(another.window.frame.origin == saved)
        another.window.orderOut(nil)
        tick(board.due - p.now - 0.7)
        var previousCycle = 0.0
        var walked = false
        var first = false
        var second = false
        var off = false
        var count = 0
        while count < 370 {
            autoreleasepool {
                tick(1.0 / 24)
                if r.phase == .toScratch {
                    walked = true
                    precondition(r.walkWindow.isVisible && r.walkWindow.ignoresMouseEvents)
                }
                if let visit = board.visit {
                    precondition(r.phase == .scratching && !r.walkWindow.isVisible)
                    precondition(visit.cycle >= previousCycle && visit.cycle - previousCycle < 0.14)
                    previousCycle = visit.cycle
                    if visit.active && !first && visit.cycle > 0.18 {
                        shot("scratch")
                        first = true
                    }
                    if visit.active && visit.second && !second {
                        shot("again")
                        second = true
                    }
                    if visit.stepping && second { off = true }
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", count)), area: area, windows: windows)
                }
            }
            count += 1
            if off && !r.away { break }
        }
        precondition(walked && first && second && off && !r.away && board.visit == nil)
        precondition((59...116).contains(board.due - p.now))
        click()
        tick(0.2)
        precondition(r.phase == .toScratch)
        drag(36, 40)
        tick(5)
        precondition(r.phase == .scratching && r.position == board.goal)
        tick(1.2)
        precondition(board.visit?.active == true)
        drag(-20, 35)
        click()
        tick(1)
        precondition(r.phase == .returning && r.position == board.goal)
        tick(5)
        precondition(!r.away)
        p.reduced = true
        click()
        tick(0.1)
        precondition(board.visit?.reduced == true && board.visit?.stepping == false)
        p.action(.box)
        tick(1)
        tick(1)
        precondition(!r.away && p.mouse.stage == .rustle && board.visit == nil)
        p.mouse.rest(p.now)
        p.reduced = false
        r.toggle()
        tick(6)
        tick(2)
        precondition(r.nap.asleep)
        click()
        precondition(r.nap.asleep && board.visit == nil)
        r.toggle()
        tick(2)
        tick(6)
        p.action(.bowl)
        tick(board.due - p.now + 1)
        precondition(!r.away && board.visit == nil && p.showing)
        p.action(.bowl)
        board.reset()
        precondition(p.store.profile == before)
        for w in windows + [r.bedWindow] { w.orderOut(nil) }
        print(
            "Scratch passed: automatic walk, alternating strokes, two bouts, drag, pause, retarget, persistence, click and cancel, reduced motion, sleep, fishing, box. Frames: \(count)"
        )
    }
}
