import AppKit

extension Demo {
    func checkYarn(_ p: PondView) {
        let frame = R(x: -900, y: 80, width: 900, height: 620)
        for sign: CGFloat in [-1, 1] {
            var ball = YarnBall(frame: frame, x: -450)
            let start = ball.center
            let end = point(start.x + sign * 65, start.y + 30)
            ball.grab(start, at: 0)
            ball.release(end, at: 0.05)
            precondition(ball.velocity.x * sign > 900 && ball.velocity.y > 0)
            var reversed = false
            var bounced = false
            for _ in 0..<900 {
                let vy = ball.velocity.y
                ball.step(1.0 / 120, reduced: false)
                if ball.velocity.x * sign < 0 { reversed = true }
                if vy < 0 && ball.velocity.y > 0 { bounced = true }
                precondition(ball.bounds.insetBy(dx: -0.01, dy: -0.01).contains(ball.center))
            }
            precondition(reversed && bounced && !ball.moving)
            ball.grab(ball.center, at: 9)
            ball.drag(end, at: 9.2)
            ball.release(end, at: 10)
            precondition(ball.velocity == .zero)
        }
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let export = ProcessInfo.processInfo.environment["DESKTOP_YARN_FRAMES"] == "1"
        let frames = out.appendingPathComponent("frames")
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        panel.orderFrontRegardless()
        let screen = panel.screen!
        let snapshot = p.store.profile
        p.mouse.rest(p.now)
        p.reduced = false
        p.welcome = 0
        let rest = DesktopRest(p)
        rest.addYarn(on: screen)
        let toy = rest.yarn!
        let win = toy.window
        let base = panel.frame.origin
        let area = R(x: base.x - 18, y: screen.visibleFrame.minY, width: 1590, height: 224)
        let windows = [panel!, rest.bedWindow, rest.walkWindow, win]
        func shot(_ name: String) {
            renderDesktop(out.appendingPathComponent(name + ".png"), area: area, windows: windows)
        }
        func send(_ type: NSEvent.EventType, _ at: P) {
            let event = NSEvent.mouseEvent(
                with: type, location: win.convertPoint(fromScreen: at), modifierFlags: [], timestamp: p.now,
                windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            win.sendEvent(event)
        }
        func advance(_ seconds: Double) {
            for _ in 0..<Int(seconds * 30) { p.tick(p.now + 1.0 / 30) }
        }
        func nudge() {
            let center = toy.ball.center
            toy.capture(center)
            send(.leftMouseDown, center)
            send(.leftMouseUp, center)
        }
        toy.capture(point(base.x + 5, base.y + 30))
        precondition(win.ignoresMouseEvents && !win.canBecomeKey)
        let first = toy.ball.center
        toy.capture(first)
        precondition(!win.ignoresMouseEvents)
        let bed = rest.bedWindow.frame
        shot("ready")
        var high = false
        var swats = 0
        var ran = false
        for i in 0..<245 {
            autoreleasepool {
                p.tick(p.now + 1.0 / 30)
                if i == 8 { send(.leftMouseDown, first) }
                if (9...24).contains(i) {
                    let u = CGFloat(i - 8) / 16
                    send(.leftMouseDragged, point(first.x - 290 * ease(u), first.y + 90 * ease(u)))
                }
                if (25...29).contains(i) {
                    let u = CGFloat(i - 24)
                    send(.leftMouseDragged, point(first.x - 290 + 10 * u, first.y + 90 + 5 * u))
                }
                if i == 30 {
                    send(.leftMouseUp, point(first.x - 230, first.y + 120))
                    precondition(!toy.ball.held && toy.ball.velocity.x > 200 && toy.ball.velocity.y > 0)
                }
                if i == 32 { shot("throw") }
                if i == 50 { shot("run") }
                if toy.ball.height > 90 { high = true }
                if let chase = toy.chase {
                    if chase.speed > 200 { ran = true }
                    if chase.hits > swats {
                        swats = chase.hits
                        shot("tap-\(swats)")
                    }
                    precondition(p.target(point(150, 155)) == nil && rest.walkWindow.ignoresMouseEvents)
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", i)), area: area, windows: windows)
                }
            }
        }
        advance(13)
        precondition(high && ran && swats >= 2 && rest.phase == .home && !toy.ball.moving)
        precondition(rest.bedWindow.frame == bed && panel.frame.origin == base && p.store.profile == snapshot)
        nudge()
        advance(0.35)
        precondition(toy.active)
        let center = toy.ball.center
        toy.capture(center)
        send(.leftMouseDown, center)
        advance(0.5)
        precondition(toy.ball.held && toy.ball.center == center)
        let shifted = point(center.x > toy.ball.bounds.midX ? center.x - 250 : center.x + 250, center.y + 80)
        send(.leftMouseDragged, shifted)
        let before = rest.position
        advance(0.35)
        precondition(toy.ball.held && toy.ball.velocity == .zero && before != rest.position)
        send(.leftMouseUp, shifted)
        advance(0.1)
        p.action(.bowl)
        advance(5)
        precondition(p.showing && !toy.active)
        nudge()
        advance(1)
        precondition(!toy.active && toy.requested && p.showing)
        p.action(.bowl)
        advance(0.2)
        precondition(toy.active)
        rest.toggle()
        advance(10)
        precondition(rest.phase == .inBed && !toy.active)
        nudge()
        advance(1)
        precondition(toy.active && rest.phase == .playing)
        p.action(.box)
        advance(5)
        precondition(p.mouse.stage == .peek && !toy.active)
        p.action(.box)
        advance(0.1)
        nudge()
        advance(0.5)
        precondition(p.mouse.engaged && !toy.active)
        advance(3.5)
        precondition(toy.active)
        toy.reset()
        precondition(toy.ball.center == first)
        p.reduced = true
        advance(4)
        precondition(!toy.ball.moving && !toy.active)
        for w in windows { w.orderOut(nil) }
        print(
            "Yarn passed: throw, bounce, stop, drag, tap, chase, repeated swats, re-grab, deferred play, wake, reset, reduced motion"
        )
    }
}
