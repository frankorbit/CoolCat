import AppKit

extension Demo {
    func checkDish(_ p: PondView) {
        let out = URL(fileURLWithPath: CommandLine.arguments.last!)
        let frames = out.appendingPathComponent("frames")
        let export = ProcessInfo.processInfo.environment["DESKTOP_DISH_FRAMES"] == "1"
        if export { try! FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true) }
        panel.orderFrontRegardless()
        p.mouse.rest(p.now)
        p.welcome = 0
        p.result = p.now - 5
        p.pet = p.now - 5
        p.landed = false
        p.reduced = false
        let directory = p.store.url.deletingLastPathComponent()
        let initial = try! HomeStore(directory: directory).profile
        precondition(initial.meals == nil && initial.fish.count == 4)
        var clock = Date()
        let r = DesktopRest(p)
        r.addDish(date: { clock })
        let dish = r.dish!
        let win = dish.window
        let view = dish.view
        let origin = panel.frame.origin
        let windows = [panel!, win, r.walkWindow]
        let area = R(x: origin.x, y: origin.y, width: 600, height: 236)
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
        func center() -> P { point(win.frame.midX, win.frame.minY + 33) }
        func drag(_ destination: P) {
            let from = center()
            view.updateCapture(from)
            send(.leftMouseDown, from)
            send(.leftMouseDragged, destination)
            send(.leftMouseUp, destination)
            precondition(!view.open && !view.dragging && panel.frame.origin == origin)
        }
        func click(_ pos: P) {
            view.updateCapture(pos)
            precondition(!win.ignoresMouseEvents)
            send(.leftMouseDown, pos)
            send(.leftMouseUp, pos)
        }
        func slot(_ i: Int) -> P {
            let rect = view.slot(i)
            return win.convertPoint(toScreen: view.convert(point(rect.midX, rect.midY), to: nil))
        }
        drag(point(origin.x + 458, origin.y + 43))
        let saved = win.frame.origin
        view.updateCapture(origin)
        precondition(win.ignoresMouseEvents && !win.canBecomeKey)
        let fish = dish.choices()[0].item
        precondition(fish.species == 0 && dish.choices().count == 4 && dish.choices().last!.item.special)
        click(center())
        click(slot(0))
        precondition(dish.fish == fish && p.residents.count == 2 && !dish.hungry)
        precondition((try? p.store.profile.applying(.eat(fish.id), now: clock)) == nil)
        let reload = try! HomeStore(directory: directory)
        precondition(reload.profile.served == fish && reload.profile.residents == p.residents)
        // A new catch can fill the last tank slot while dinner is waiting.
        let refilled = try! reload.profile.applying(.stockPond(.shallow, speciesRoll: 0, tailRoll: 99), now: clock)
        let back = try! refilled.applying(.takeBack(fish.id), now: clock)
        precondition(back.residents == refilled.residents && back.tank.count == 3 && back.available(fish.id))
        tick(3)
        precondition(!r.away)
        click(center())
        precondition(dish.fish == nil && p.residents == initial.residents)
        tick(3)
        clock.addTimeInterval(31)
        var walked = false
        var bit = false
        var full = false
        for i in 0..<240 {
            autoreleasepool {
                if i == 15 { click(center()) }
                if i == 42 { click(slot(0)) }
                tick(1.0 / 20)
                if (28..<42).contains(i) { view.updateCapture(slot(0)) }
                if i == 10 { shot("hungry") }
                if i == 35 { shot("choices") }
                if i == 58 { shot("served") }
                if r.phase == .toDish && !walked {
                    walked = true
                    precondition(r.walkWindow.isVisible && r.walkWindow.ignoresMouseEvents)
                }
                if dish.elapsed > 0.4 && !bit {
                    precondition(dish.fish == fish)
                    shot("eating")
                    bit = true
                }
                if dish.satisfied && !full {
                    shot("full")
                    full = true
                }
                if export {
                    renderDesktop(
                        frames.appendingPathComponent(String(format: "%03d.png", i)), area: area, windows: windows)
                }
            }
        }
        let after = try! HomeStore(directory: directory).profile
        precondition(walked && bit && full && !r.away && !dish.hungry)
        precondition(after.meals?.eaten == [fish.id] && after.served == nil && after.fish == initial.fish)
        precondition(dish.choices().count == 3 && p.residents == after.residents)
        precondition((try? after.applying(.serve(fish.id, firstHunger: clock), now: clock)) == nil)
        precondition((try? after.applying(.eat(fish.id), now: clock)) == nil)
        precondition((try? after.applying(.display(fish.id, replacing: nil), now: clock)) == nil)
        let restored = DesktopDish(r, date: { clock })
        precondition(restored.window.frame.origin == saved && !restored.hungry)
        restored.window.orderOut(nil)
        click(center())
        click(slot(0))
        let next = dish.fish!
        precondition(!after.tank.contains(next.id) && after.residents == p.residents)
        tick(3)
        precondition(!r.away)
        p.action(.bowl)
        clock.addTimeInterval(130)
        tick(1)
        precondition(p.showing && !r.away && dish.hungry)
        p.action(.bowl)
        r.toggle()
        tick(8)
        tick(2)
        precondition(r.nap.asleep && dish.fish == next)
        r.toggle()
        tick(2)
        tick(6)
        tick(0.2)
        precondition(r.phase == .toDish)
        drag(point(origin.x + 400, origin.y + 90))
        tick(6)
        precondition(r.phase == .eating && r.position == dish.goal)
        tick(1)
        drag(point(origin.x + 456, origin.y + 40))
        tick(0.1)
        precondition(r.phase == .toDish && dish.fish == next)
        tick(4)
        click(center())
        tick(1)
        tick(6)
        precondition(!r.away && dish.fish == nil && dish.choices().count == 3)
        p.reduced = true
        dish.serve(next.id)
        tick(2)
        precondition(r.phase == .eating)
        p.action(.box)
        tick(0.1)
        precondition(p.mouse.stage == .rustle && dish.fish == next)
        precondition(p.store.profile.meals?.eaten == [fish.id])
        for w in windows + [r.bedWindow] { w.orderOut(nil) }
        print(
            "Dish passed: migration, drag, pick, tank sync, return, hunger, walk, eat once, restore, fishing and nap exclusion, retarget, interruption, reduced motion"
        )
    }
}
