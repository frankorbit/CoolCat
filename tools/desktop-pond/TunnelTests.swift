import AppKit

extension Demo {
    func checkTunnel(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_TUNNEL_FRAMES"] == "1"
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
        r.addTunnel()
        let tunnel = r.tunnel!
        let win = tunnel.window
        let v = tunnel.view
        let area = R(x: base.x, y: base.y, width: 758, height: 216)
        let windows = [panel!, win, r.walkWindow]
        func shot(_ name: String) {
            renderDesktop(out.appendingPathComponent(name + ".png"), area: area, windows: windows)
        }
        func tick(_ dt: Double) { p.tick(p.now + dt) }
        func send(_ type: NSEvent.EventType, _ at: P) {
            let event = NSEvent.mouseEvent(
                with: type, location: win.convertPoint(fromScreen: at), modifierFlags: [], timestamp: p.now,
                windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            win.sendEvent(event)
        }
        func local(_ x: CGFloat) -> P { point(win.frame.minX + x, win.frame.minY + 60) }
        func click(_ x: CGFloat) {
            let at = local(x)
            v.capture(at)
            precondition(!win.ignoresMouseEvents)
            send(.leftMouseDown, at)
            send(.leftMouseUp, at)
        }
        func drag(_ origin: P) {
            let old = local(200)
            let new = point(origin.x + 200, origin.y + 60)
            let saved = tunnel.trip?.age
            let bed = r.bedWindow.frame.origin
            v.capture(old)
            send(.leftMouseDown, old)
            send(.leftMouseDragged, new)
            precondition(v.dragging)
            tick(0.06)
            precondition(saved == tunnel.trip?.age)
            send(.leftMouseUp, new)
            precondition(!v.held && !v.dragging && panel.frame.origin == base && r.bedWindow.frame.origin == bed)
        }
        precondition((4.99...8.01).contains(tunnel.due - p.now))
        v.capture(local(29))
        precondition(!win.canBecomeKey && win.ignoresMouseEvents)
        drag(point(base.x + 337, base.y + 14))
        let restored = DesktopTunnel(r)
        precondition(win.frame.origin == restored.window.frame.origin && !r.away)
        restored.window.orderOut(nil)
        tick(tunnel.due - p.now - 0.5)
        var approach = false
        var entered = false
        var peeked = false
        var exited = false
        var clear = false
        var x: CGFloat = 0
        var count = 0
        while count < 375 {
            autoreleasepool {
                tick(1.0 / 24)
                if r.phase == .toTunnel {
                    precondition(r.walkWindow.isVisible && r.walkWindow.ignoresMouseEvents)
                    approach = true
                }
                if let trip = tunnel.trip {
                    precondition(!r.walkWindow.isVisible && r.phase == .inTunnel && trip.direction == 1)
                    precondition(trip.feet.x >= x)
                    x = trip.feet.x
                    if trip.stage == .enter && x > 117 && !entered {
                        shot("enter")
                        entered = true
                    }
                    if trip.inWindow && !peeked {
                        shot("peek-tunnel")
                        peeked = true
                    }
                    if trip.stage == .exit && x > 284 && !exited {
                        shot("emerge")
                        exited = true
                    }
                    if trip.stage == .lookBack && !clear {
                        shot("outside")
                        clear = true
                    }
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", count)), area: area, windows: windows)
                }
            }
            count += 1
            if clear && !r.away { break }
        }
        precondition(approach && entered && peeked && exited && clear && !r.away && tunnel.trip == nil)
        // Right mouth to left mouth, retarget en route and move the occupied tunnel.
        click(286)
        tick(0.12)
        precondition(r.phase == .toTunnel)
        drag(point(base.x + 312, base.y + 50))
        tick(6)
        precondition(r.position == tunnel.entrance && tunnel.trip?.direction == -1)
        tick(2.50)
        precondition(tunnel.trip?.inWindow == true)
        drag(point(base.x + 282, base.y + 30))
        let exit = tunnel.exit
        precondition(exit.x < tunnel.entrance.x)
        tick(6)
        precondition(r.phase == .returning && r.position == exit)
        tick(6)
        precondition(!r.away)
        click(114)
        tick(5)
        precondition(tunnel.trip?.direction == 1)
        tick(1.4)
        let expected = tunnel.exit
        p.action(.bowl)
        tick(2)
        precondition(r.position == expected && r.phase == .returning)
        tick(6)
        precondition(p.showing && r.phase == .home)
        tick(tunnel.due - p.now + 1)
        precondition(!r.away && p.showing)
        p.action(.bowl)
        r.toggle()
        tick(6)
        tick(2)
        click(114)
        precondition(r.nap.asleep && tunnel.trip == nil)
        r.toggle()
        tick(2)
        tick(6)
        p.reduced = true
        p.mouse.rest(p.now)
        click(200)
        tick(0.1)
        precondition(tunnel.trip?.reduced == true)
        tick(2.5)
        precondition(tunnel.trip?.inWindow == true)
        click(200)
        tick(1)
        tick(1)
        precondition(!r.away && p.store.profile == before)
        tunnel.reset()
        for w in windows + [r.bedWindow] { w.orderOut(nil) }
        print(
            "Tunnel passed: automatic entry, both directions, peek, exit, drag, retarget, pause, restore, click-through, fishing, sleep, reduced motion. Frames: \(count)"
        )
    }
}
