import AppKit

extension Demo {
    // Sweep the clocks at 120 Hz, including the frames between screenshots.
    private func checkFurnitureBeats() {
        var last = DesktopDish.Meal(0, reduced: false)
        var bites = 0
        var drink = Drinking(facing: 1, reduced: false)
        var laps = 0
        var previousTongue: CGFloat = 0
        var finalSip = false
        for i in 1...720 {
            let t = CGFloat(i) / 120
            let bite = DesktopDish.Meal(t, reduced: false)
            precondition(bite.remaining <= last.remaining && bite.remaining >= 0)
            precondition(abs(bite.beat.dip - last.beat.dip) < 0.06)
            if bite.beat.dip >= 0.95 && last.beat.dip < 0.95 { bites += 1 }
            if bite.beat.morsel > 0.95 { precondition(bite.beat.dip < 0.85) }
            last = bite
            drink.advance(1.0/120)
            let pose = drink.pose(t)
            if pose.lap > 0.9 && previousTongue <= 0.9 { laps += 1 }
            if pose.lap > 0 { precondition(pose.beat.dip > 0.99 && pose.beat.swallow == 0) }
            if drink.satisfied && pose.beat.swallow > 0.9 { finalSip = true }
            previousTongue = pose.lap
            let near = XiaoheiStudio.Stroke(t, near: true)
            let far = XiaoheiStudio.Stroke(t, near: false)
            precondition(near.lift * far.lift == 0)
            precondition(near.load * near.lift < 0.001 && far.load * far.lift < 0.001)
            var rake = CatRenderer.WalkerPose(pose: .crouch, phase: t, facing: -1, air: 0, time: t, blink: false)
            rake.contact = .scratching
            rake.scratchStretch = 1
            let cat = SiameseFurniture.frame(rake)
            precondition(cat.front.toe.y == 455 || cat.farFront.toe.y == 445)
            precondition(abs(cat.front.toe.x * SiameseFurniture.unit + near.x * SiameseFurniture.padScale) < 0.001)
            precondition(abs(cat.farFront.toe.x * SiameseFurniture.unit + far.x * SiameseFurniture.padScale) < 0.001)
        }
        precondition(bites == 3 && last.remaining < 0.001 && (8...10).contains(laps) && finalSip)
        print("Choreography passed: three distinct bites, steady laps, final swallow, planted support paw")
    }

    func checkIntegration() {
        checkFurnitureBeats()
        checkIntegration(siamese: false)
        checkIntegration(siamese: true)
    }

    private func checkIntegration(siamese: Bool) {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let trial = root.appendingPathComponent("Trial"), dir = root.appendingPathComponent("Home")
        let source = try! HomeStore(directory: trial)
        try! source.apply(.open, revision: 0)
        for i in 0...1 {
            try! source.apply(.stockPond(.shallow, speciesRoll: i, tailRoll: 99), revision: source.profile.revision)
        }
        let old = try! HomeStore(directory: dir)
        try! old.apply(.care, revision: 0)
        let original = try! Data(contentsOf: source.url)
        let store = try! HomeStore.sharedHome(directory: dir, trial: trial)
        precondition(store.profile.cared && store.profile.residents.count == 2)
        try! store.apply(.stockPond(.shallow, speciesRoll: 1, tailRoll: 3), revision: store.profile.revision)
        let reopened = try! HomeStore.sharedHome(directory: dir, trial: trial)
        precondition(reopened.profile == store.profile && (try! Data(contentsOf: source.url)) == original)
        let area = NSScreen.main!.visibleFrame
        let base = URL(fileURLWithPath: CommandLine.arguments.last!)
        let out = siamese ? base.appendingPathComponent("siamese") : base
        try! fm.createDirectory(at: out, withIntermediateDirectories: true)
        let settings = CatSettings.shared
        let previousPet = settings.customPetID, previousCoat = settings.coatTheme
        let previousAccessory = settings.accessory
        let savedPersistence = settings.persistChanges
        settings.persistChanges = false
        settings.accessory = .shades
        settings.customPetID = siamese ? VectorCatSkin.siamese.rawValue : XiaoheiVector.petID
        settings.coatTheme = siamese ? .siamese : .classicBlack
        defer {
            settings.accessory = previousAccessory
            settings.customPetID = previousPet
            settings.coatTheme = previousCoat
            settings.persistChanges = savedPersistence
        }
        let magnification = CatRenderer.desktopMagnification(for: settings.customPetID)
        print("Integration:", settings.customPetID ?? "default")
        precondition(PetLibrary.shared.active?.id == settings.customPetID && !XiaoheiStudio.cells.isEmpty)
        let seat = OverlayWindow()
        let origin = area.maxX - seat.frame.width
        seat.setFrameOrigin(point(origin, area.minY))
        seat.orderFrontRegardless()
        defer { seat.orderOut(nil) }
        let session = DesktopHomeController()
        try! session.open(store: reopened, keyboard: seat, close: {})
        let p = session.panel.pond, r = session.rest!, layout = r.layout!
        if r.routine.enabled { r.toggleAutonomy() }
        session.menuNeedsUpdate(session.menu)
        let copy = session.menu.copy() as! NSMenu
        precondition(copy.items.contains { $0.target === session && $0.action == #selector(DesktopHomeController.nap) })
        precondition(layout.visible(.bed) && layout.visible(.tank) && layout.visibleCount <= 5)
        if !layout.visible(.box) { layout.setVisible([.box], true) }
        // Optional real-time contact sheets use only the two transparent
        // panels under test, never a recording of the user's screen.
        let record = ProcessInfo.processInfo.environment["COOLCAT_MOTION_FRAMES"] == "1"
        var counts: [String: Int] = [:]
        func recordMotion() {
            guard record, let pose = r.motion.pose else { return }
            let prop: NSWindow
            var offset: CGFloat = 0
            switch pose.contact {
            case .fishing:
                prop = session.panel
                offset = p.reversed ? -56 : 56
            case .drinking: prop = r.fountain!.window
            case .eating: prop = r.dish!.window
            case .scratching: prop = r.scratch!.window
            case .burying, .squatting: prop = r.litter!.window
            case .none: return
            }
            let key = String(describing: pose.contact)
            let index = counts[key, default: 0]
            let frame = r.walkWindow.frame
            let area = R(x: frame.midX + offset - 215, y: frame.minY + r.actorBottom - 48, width: 430, height: 305)
            let url = out.appendingPathComponent(String(format: "%@-%04d.png", key, index))
            renderDesktop(url, area: area, windows: [prop, r.walkWindow])
            counts[key] = index + 1
        }
        func advance(_ seconds: Double) {
            for _ in 0..<Int(seconds * 24) {
                seat.catView.physics.step(dt: 1.0 / 24, windowFrameInScreen: seat.frame)
                session.tick(p.now + 1.0 / 24)
                recordMotion()
            }
        }
        let windows: [NSWindow] = Furniture.allCases.compactMap { layout.panel($0) } + [seat, session.panel!, r.walkWindow]
        func shot(_ name: String) {
            let width = min(1420, area.width)
            let rect = R(x: area.minX, y: area.minY, width: width, height: max(345, seat.frame.height))
            precondition(rect.intersects(layout.tank.window.frame))
            if r.walkWindow.isVisible { precondition(rect.intersects(r.walkWindow.frame)) }
            renderDesktop(out.appendingPathComponent("integrated-" + name + ".png"), area: rect, windows: windows)
        }
        // Keep captures reproducible on an ultrawide display as well.
        seat.setFrameOrigin(point(min(area.minX + 1060, origin), area.minY))
        advance(0.3)
        precondition(!p.showsPet && !seat.catView.physics.catAway)
        precondition(seat.catView.physics.desktopHomeActive)
        precondition(r.actorScale == settings.scale * CatRenderer.walkerArtScale * magnification)
        let physics = seat.catView.physics
        // Compare the same instant against the original keyboard renderer.
        // Include the full keyboard on Siamese. Xiaohei has a separate idle
        // cache on the lower keyboard.
        var previousPortrait: Data?
        func checkSeat(_ name: String, away: Bool, changing: Bool) {
            precondition(physics.desktopHomeActive && physics.catAway == away)
            precondition((physics.formChangeProgress != nil) == changing)
            precondition(r.walkWindow.isVisible == away)
            seat.catView.resetDesktopHover()
            let rect = seat.frame
            let top = siamese ? rect : R(x: rect.minX, y: rect.maxY - rect.height*0.65, width: rect.width, height: rect.height*0.65)
            let url = root.appendingPathComponent("seat.png")
            func pixels() -> Data {
                renderDesktop(url, area: top, windows: [seat])
                return try! Data(contentsOf: url)
            }
            let desktop = pixels()
            physics.desktopHomeActive = false
            let original = pixels()
            physics.desktopHomeActive = true
            precondition(desktop == original, "Keyboard portrait or form change diverged at \(name)")
            if siamese && name.hasPrefix("typing-") {
                precondition(desktop != previousPortrait, "No visible typing change at \(name)")
            }
            previousPortrait = desktop
            shot(name)
        }
        checkSeat("keyboard", away: false, changing: false)
        let forehead = siamese ? VectorCatRig.head(in: physics) : XiaoheiDeskMotion(physics).headCenter
        precondition(CatRenderer.hitTest(point: point(forehead.x, forehead.y-49), physics: physics,
                                        showPermissionPill: false) == .head)
        // The two hands are indexed from the viewer’s perspective.
        physics.triggerKeyDown(.j)
        advance(1.0 / 24)
        precondition(XiaoheiDeskMotion(physics).left.lift > 0)
        checkSeat("typing-left", away: false, changing: false)
        advance(0.16)
        physics.triggerKeyDown(.a)
        advance(1.0 / 24)
        precondition(XiaoheiDeskMotion(physics).right.lift > 0)
        checkSeat("typing-right", away: false, changing: false)
        advance(0.6)
        func at(_ window: NSWindow, _ p: P) -> P {
            window.convertPoint(toScreen: window.contentView!.convert(p, to: nil))
        }
        let empty = point(area.minX + 5, area.maxY - 5)
        let hidden = Furniture.allCases.filter { !layout.visible($0) }
        layout.setVisible(hidden, true)
        let sites: [(Furniture, P)] = [
            (.tank, point(64, 92)), (.box, point(64, 89)), (.bed, point(75, 109)),
            (.garden, point(92, 202)), (.dish, point(132, 223)), (.fountain, point(108, 126)),
            (.litter, point(143, 124)), (.scratch, point(101, 117)), (.tree, point(171, 94)),
            (.tunnel, point(195, 110))]
        for (id, position) in sites {
            let w = layout.panel(id)!
            session.refreshPointer(at: at(w, position))
            precondition(!w.ignoresMouseEvents, "missed hover: \(id)")
            session.refreshPointer(at: at(w, point(2, 2)))
            precondition(w.ignoresMouseEvents, "blocked empty corner: \(id)")
        }
        let string = r.wand!.model
        session.refreshPointer(at: point((string.bell.x + string.tip.x)/2, (string.bell.y + string.tip.y)/2))
        precondition(!r.wand!.window.ignoresMouseEvents)
        let loose = r.yarn!.ball.center
        session.refreshPointer(at: point(loose.x + r.yarn!.tailSide * 40, loose.y - 18))
        precondition(!r.yarn!.window.ignoresMouseEvents)
        session.refreshPointer(at: r.yarn!.ball.center)
        precondition(!r.yarn!.window.ignoresMouseEvents)
        session.refreshPointer(at: r.wand!.model.grip)
        precondition(!r.wand!.window.ignoresMouseEvents)
        session.refreshPointer(at: empty)
        precondition(r.yarn!.window.ignoresMouseEvents && r.wand!.window.ignoresMouseEvents)
        layout.setVisible(hidden, false)
        session.refreshPointer(at: at(layout.tank.window, point(64, 92)))
        shot("hover-tank")
        session.refreshPointer(at: at(seat, point(184, 122)))
        precondition(!seat.ignoresMouseEvents && layout.tank.window.ignoresMouseEvents)
        shot("hover-keyboard")
        session.refreshPointer(at: empty)
        precondition(seat.ignoresMouseEvents)
        print("Pointer passed: all 12 props, keyboard, enter and exit in a single frame, clear corners")
        settings.scale *= 1.2
        precondition(abs(r.actorScale - 1.2 * magnification * CatRenderer.walkerArtScale * (seat.frame.width / CatPhysics.canvasSize.width)) < 0.001)
        settings.scale = seat.frame.width / CatPhysics.canvasSize.width
        // No animation tick between entry and the down event.
        let bed = r.bedWindow
        let press = at(bed, point(75, 109))
        session.refreshPointer(at: press)
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: bed.convertPoint(fromScreen: press),
                modifierFlags: [], timestamp: p.now, windowNumber: bed.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)!
            bed.sendEvent(event)
        }
        precondition(r.phase == .toBed)
        advance(0.125)
        checkSeat("depart", away: true, changing: true)
        advance(0.46)
        precondition(physics.formChangeProgress == nil)
        if !p.reduced { precondition(r.walkWindow.isVisible) }
        shot("walking")
        advance(6)
        precondition(r.phase == .inBed && seat.catView.physics.catAway && !p.showsPet)
        precondition(r.walkWindow.isVisible && r.walkWindow.frame.width >= 300 * settings.scale)
        shot("nap")
        let cat = r.walkWindow
        let belly = point(cat.frame.width/2, cat.frame.height-r.actorBottom-50)
        session.refreshPointer(at: at(cat, point(4, 4)))
        precondition(cat.ignoresMouseEvents)
        // Compare a vertical sweep against the full actor. Several consecutive
        // points share the same cached tile, including its transparent edge.
        let view = cat.contentView!
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let density = CGFloat(bitmap.pixelsHigh) / view.bounds.height
        var opaque = 0
        for y in stride(from: 8, to: Int(cat.frame.height) - 8, by: 7) {
            let x = Int(belly.x)
            let a = bitmap.colorAt(x: Int(CGFloat(x)*density), y: Int(CGFloat(y)*density))!.alphaComponent
            guard a > 0.98 || a < 0.02 else { continue }
            session.refreshPointer(at: at(cat, point(CGFloat(x), CGFloat(y))))
            precondition(cat.ignoresMouseEvents == (a < 0.02), "Hit mask diverged at y=\(y)")
            if a > 0.98 { opaque += 1 }
        }
        precondition(opaque > 2)
        let wake = at(cat, belly)
        session.refreshPointer(at: wake)
        precondition(!cat.ignoresMouseEvents, "sleeping cat should be clickable")
        shot("hover-nap")
        for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: cat.convertPoint(fromScreen: wake),
                modifierFlags: [], timestamp: p.now, windowNumber: cat.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)!
            cat.sendEvent(event)
        }
        for _ in 0..<480 where physics.catAway { advance(1.0 / 24) }
        advance(0.125)
        checkSeat("return", away: false, changing: true)
        advance(0.6)
        checkSeat("seated-again", away: false, changing: false)
        print("Keyboard passed: original portrait, both hands, head hit, departure, return and settled portrait")
        precondition(!r.away && !p.showsPet && !seat.catView.physics.catAway)
        layout.tank.activate()
        if siamese && !p.reduced {
            // Inspect each step of the long trip past the old speed threshold.
            var previous: CGFloat = 0
            var phase: CGFloat = 0
            var samples = 0
            while !p.showing && samples < 600 {
                let start = r.position
                advance(1.0/24)
                guard let pose = r.motion.pose, pose.pose == .walk || pose.pose == .run else { break }
                let speed = 24 * hypot(r.position.x - start.x, r.position.y - start.y)
                precondition(abs(speed - previous) <= 2100 / 24.0 + 0.01)
                precondition(pose.phase >= phase && pose.phase - phase < .pi)
                previous = speed
                phase = pose.phase
                samples += 1
                if samples == 20 { shot("running") }
            }
            precondition(samples > 20)
            print("Gait passed:", samples, "continuous steps")
        } else {
            advance(0.86)
            shot("running")
        }
        for _ in 0..<600 where !p.showing { advance(1.0 / 24) }
        advance(0.65)
        precondition(p.showing && p.showsPet && seat.catView.physics.catAway)
        precondition(r.motion.pose?.contact == .fishing)
        shot("fishing")
        let shift: CGFloat = siamese ? (p.reversed ? -31 : 31) : 0
        let face = at(cat, point(cat.frame.width/2 + shift * settings.scale,
                                 cat.frame.height - r.actorBottom - (siamese ? 150 : 116) * settings.scale))
        session.refreshPointer(at: face)
        precondition(!cat.ignoresMouseEvents)
        shot("hover-cat")
        session.refreshPointer(at: at(session.panel, point(p.poolRect.midX, p.poolRect.midY)))
        precondition(!session.panel.ignoresMouseEvents && p.pointer == .water && cat.ignoresMouseEvents)
        shot("hover-pond")
        print("Pointer passed: moving cat, click to wake, fishing water and clear actor margins")
        p.cast = HomeCast(start: p.now, beginner: false, escapeRoll: 99)
        for _ in 0..<180 where p.cast?.phase != .bite { advance(1.0 / 24) }
        precondition(p.cast?.phase == .bite)
        p.action(.water)
        advance(0.32)
        precondition(p.cast?.phase == .reeling && r.motion.pose?.contact == .fishing)
        shot("reel")
        advance(16)
        precondition(!r.away && !p.showsPet && !seat.catView.physics.catAway)
        // Exercise the real actor over each prop, including repeated drawing
        // without a simulation tick and transitions back to the keyboard.
        let wasReduced = p.reduced
        p.reduced = false
        func until(_ match: () -> Bool) {
            for _ in 0..<720 {
                if match() { return }
                advance(1.0 / 24)
            }
            preconditionFailure("Timed out in \(r.phase)")
        }
        func detail(_ name: String, _ prop: NSWindow, _ contact: CatRenderer.WalkerPose.Contact) {
            let motion = r.motion.pose!
            precondition(motion.contact == contact && motion.pose == .crouch && seat.catView.physics.catAway)
            if contact == .drinking || contact == .eating {
                let target = motion.muzzleTarget!
                precondition(abs(target.x - 59) < 0.01 && target.y < 0)
                let originalScale = settings.scale
                settings.scale = originalScale * 1.2
                let scaled = r.resolvePose().muzzleTarget!
                settings.scale = originalScale
                precondition(abs(scaled.y * 1.2 - target.y) < 0.001)
            }
            let area = R(x: cat.frame.midX - 215, y: cat.frame.minY + r.actorBottom - 54, width: 430, height: 305)
            let url = out.appendingPathComponent("motion-\(name).png")
            renderDesktop(url, area: area, windows: [prop, cat])
            let before = try! Data(contentsOf: url)
            renderDesktop(url, area: area, windows: [prop, cat])
            precondition(r.motion.pose?.time == motion.time && r.motion.pose?.phase == motion.phase)
            precondition(before == (try! Data(contentsOf: url)))
        }
        func seated() -> Bool { !r.away && !r.atStation && !seat.catView.physics.catAway }
        layout.setVisible([.fountain, .scratch, .litter, .dish], true)
        r.callFountain()
        until { r.phase == .drinking && (r.motion.pose?.lap ?? 0) > 0.84 }
        detail("drink", r.fountain!.window, .drinking)
        settings.accessory = .none
        detail("drink-bare", r.fountain!.window, .drinking)
        settings.accessory = .shades
        until { r.motion.pose?.lap == 0 }
        detail("lap-rest", r.fountain!.window, .drinking)
        until { (r.motion.pose?.beat.swallow ?? 0) > 0.9 }
        detail("swallow", r.fountain!.window, .drinking)
        until { r.fountain!.session?.secondRound == true }
        until { (r.motion.pose?.beat.swallow ?? 0) > 0.9 }
        r.callFountain()
        advance(0.1)
        precondition(r.motion.pose?.contact != .drinking)
        until(seated)
        r.callScratch()
        until { r.scratch?.visit?.active == true }
        detail("scratch", r.scratch!.window, .scratching)
        // The board is static while the actor animates the paws and curls.
        let board = r.scratch!.view
        // Drain the pending layout/snapshot paint before isolating the
        // animation step. A real pointer entering the board can dirty it.
        board.displayIfNeeded()
        precondition(!board.needsDisplay, "Pending board paint was not drained")
        r.scratch!.step(1.0 / 240)
        precondition(!board.needsDisplay, "Paw animation invalidated the stationary board")
        let stroke = r.motion.pose!.phase
        advance(0.22)
        precondition(cat.isVisible && r.motion.pose!.phase > stroke)
        detail("pull", r.scratch!.window, .scratching)
        until(seated)
        r.callLitter()
        until { (r.motion.pose?.squat ?? 0) > 0.98 }
        detail("squat", r.litter!.window, .squatting)
        until { r.motion.pose?.contact == .burying && (r.motion.pose?.scratchStretch ?? 0) > 0.8 }
        detail("bury", r.litter!.window, .burying)
        until(seated)
        let fish = r.dish!.choices()[0].item
        try! reopened.apply(.serve(fish.id, firstHunger: .distantPast), revision: reopened.profile.revision)
        p.refreshTank()
        r.toggleAutonomy()
        until { r.phase == .eating && r.dish!.bite > 0.95 }
        r.toggleAutonomy()
        detail("eat", r.dish!.window, .eating)
        advance(0.32)
        detail("chew", r.dish!.window, .eating)
        settings.accessory = .none
        detail("chew-bare", r.dish!.window, .eating)
        settings.accessory = .shades
        until(seated)
        precondition(reopened.profile.meals?.eaten == [fish.id] && r.motion.pose == nil)
        var quiet = Drinking(facing: -1, reduced: true)
        quiet.advance(0.6)
        precondition(quiet.pose(2).lap == 0 && quiet.pose(2).contact == .drinking)
        p.reduced = wasReduced
        print("Motion passed: drink, swallow, interrupt, alternate paws, squat, bury, eat once, reduced motion, stable repaint")
        layout.box.activate()
        for _ in 0..<600 where p.mouse.stage != .peek { advance(1.0 / 24) }
        precondition(p.mouse.stage == .peek)
        layout.box.activate()
        advance(0.5)
        shot("hunt")
        precondition(p.showsPet && p.mouse.engaged && seat.catView.physics.catAway)
        layout.setVisible([.garden], false)
        session.close()
        precondition(!seat.catView.physics.desktopHomeActive)
        precondition(!seat.catView.physics.catAway && windows.allSatisfy { !$0.isVisible || $0 === seat })
        let second = DesktopHomeController()
        try! second.open(store: reopened, keyboard: seat, close: {})
        precondition(second.rest.layout?.visible(.garden) == false)
        // A stopped app clock must leave no independent actor callbacks.
        if siamese {
            let pond = second.panel.pond
            pond.reduced = false
            second.rest.layout!.tank.activate()
            let start = pond.now
            for frame in 1...12 {
                let now = start + Double(frame) / 60
                second.tick(now)
                precondition(pond.now == now && second.rest.walkWindow.isVisible)
                precondition(second.rest.walkWindow.contentView?.needsDisplay == false)
            }
            let paused = pond.now
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            precondition(pond.now == paused, "A second clock advanced the actor")
            print("Clock passed: actor drawn on the app tick, no independent refresh")
        }
        second.close()
        print("Passed: import once, shared menu, keyboard, nap, fishing, return, hunt and teardown")
    }
}
