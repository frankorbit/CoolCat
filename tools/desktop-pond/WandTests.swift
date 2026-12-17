import AppKit

extension Demo {
    private func checkWandFlight() {
        let screen = R(x: 0, y: 0, width: 1100, height: 760)
        var rod = FeatherWand(grip: point(500, 183), frame: screen)
        var cat = WandPursuit(from: point(350, 23))
        var pulled = false
        for _ in 0..<240 {
            let dt = 1.0 / 120
            rod.step(dt, reduced: false)
            cat.step(dt, wand: &rod, interested: true, reduced: false)
            if cat.airborne && !pulled {
                pulled = true
                rod.move(point(905, 170), on: screen)
            }
            if cat.stage == .land { break }
        }
        precondition(pulled && cat.misses == 1 && cat.hits == 0 && cat.height == 0)
        for p in [point(-500, -100), point(1700, 900)] {
            rod.move(p, on: screen)
            rod.step(0.01, reduced: false)
            precondition(screen.contains(rod.grip) && screen.contains(rod.tip) && screen.contains(rod.lure))
        }
    }
    func checkWand(_ p: PondView) {
        checkWandFlight()
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_WAND_FRAMES"] == "1"
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        panel.orderFrontRegardless()
        p.mouse.rest(p.now)
        p.reduced = false
        p.welcome = 0
        p.pet = p.now - 5
        p.result = p.now - 5
        let base = panel.frame.origin
        let before = p.store.profile
        let r = DesktopRest(p)
        r.addWand(on: panel.screen!)
        let toy = r.wand!
        let win = toy.window
        let windows = [panel!, toy.shadowWindow, r.walkWindow, win]
        let area = R(x: base.x, y: base.y, width: 724, height: 328)
        func shot(_ name: String) {
            renderDesktop(out.appendingPathComponent(name + ".png"), area: area, windows: windows)
        }
        func tick(_ dt: Double) { p.tick(p.now + dt) }
        func send(_ type: NSEvent.EventType, _ cursor: P) {
            let event = NSEvent.mouseEvent(
                with: type, location: win.convertPoint(fromScreen: cursor), modifierFlags: [], timestamp: p.now,
                windowNumber: win.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
            win.sendEvent(event)
        }
        func grab(_ at: P) {
            toy.capture(at)
            precondition(!win.ignoresMouseEvents)
            send(.leftMouseDown, at)
            precondition(toy.held)
        }
        func drag(_ x: CGFloat, _ y: CGFloat) { send(.leftMouseDragged, point(base.x + x, base.y + y)) }
        toy.capture(base)
        precondition(win.ignoresMouseEvents && !win.canBecomeKey)
        grab(toy.model.grip)
        var ran = false
        var jumped = false
        var tapped = false
        var hit = false
        var turned = false
        for i in 0..<288 {
            autoreleasepool {
                let t = CGFloat(i) / 24
                if t < 2.35 {
                    drag(412 + 225 * ease(t / 1.8), 34 + sin(t * 5) * 5)
                } else if t < 4.5 {
                    drag(637 + 17 * ease((t - 2.35) / 0.45), 34 + 145 * ease((t - 2.35) / 0.52))
                } else if t < 7.8 {
                    drag(
                        654 - 232 * ease((t - 4.5) / 0.68), 179 - 110 * ease((t - 4.5) / 1.1) + 80 * ease((t - 6) / 0.45)
                    )
                } else if i == 188 {
                    send(.leftMouseUp, toy.model.grip)
                    precondition(!toy.held)
                }
                tick(1.0 / 24)
                if let cat = toy.chase {
                    precondition(r.phase == .teasing && r.walkWindow.ignoresMouseEvents && panel.frame.origin == base)
                    if cat.speed > 220 && !ran {
                        ran = true
                        shot("pursuit")
                    }
                    if cat.airborne && cat.height > 105 && !jumped {
                        jumped = true
                        precondition(toy.shadowWindow.isVisible && toy.shadowWindow.ignoresMouseEvents)
                        shot("jump")
                    }
                    if cat.stage == .tap && !tapped {
                        tapped = true
                        shot("low")
                    }
                    if cat.height > 90 && p.now - toy.flash < 0.09 && !hit {
                        hit = true
                        shot("hit")
                    }
                    if cat.speed > 200 && cat.facing < 0 { turned = true }
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", i)), area: area, windows: windows)
                }
            }
        }
        print("Wand states", ran, jumped, tapped, hit, turned)
        precondition(ran && jumped && tapped && hit && turned, "run \(ran) leap \(jumped) tap \(tapped) hit \(hit) turn \(turned)")
        precondition(!r.away && toy.chase == nil && !toy.shadowWindow.isVisible)
        // Picking up the feathers retains the grab offset. Fishing keeps priority.
        p.action(.bowl)
        let at = toy.model.lure
        let grip = toy.model.grip
        grab(at)
        let to = point(at.x + 45, at.y + 10)
        send(.leftMouseDragged, to)
        tick(0.1)
        precondition(p.showing && !r.away && abs(toy.model.grip.x - grip.x - 45) < 1)
        p.action(.bowl)
        tick(0.1)
        precondition(r.phase == .teasing)
        send(.leftMouseUp, to)
        p.action(.box)
        tick(6)
        precondition(toy.chase == nil && p.mouse.stage == .rustle)
        p.mouse.rest(p.now)
        r.toggle()
        tick(8)
        tick(2)
        precondition(r.nap.asleep)
        p.reduced = true
        grab(toy.model.grip)
        tick(1)
        tick(1)
        tick(0.1)
        precondition(r.phase == .teasing && toy.chase?.airborne == false && toy.model.angle == 0)
        send(.leftMouseUp, toy.model.grip)
        toy.reset()
        tick(2)
        tick(2)
        precondition(!r.away && toy.chase == nil && !toy.held && p.store.profile == before)
        for w in windows + [r.bedWindow] { w.orderOut(nil) }
        print(
            "Wand passed: tracking, low tap, jump, contact, miss, reverse, release, capture, bounds, fishing, box, wake, reduced motion, reset"
        )
    }
}
