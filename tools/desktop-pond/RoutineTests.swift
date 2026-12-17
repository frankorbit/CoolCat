import AppKit

extension Demo {
    func checkRoutine(_ menu: NSMenu) {
        var brain = CatRoutine(now: 0)
        var scene = CatRoutine.Scene(needs: .init(litter: true, meal: true, drink: true),
                                     butterfly: true, tank: true, yarn: true, tree: 0)
        brain.idle(95)
        precondition(brain.next(scene, at: 100) == .litter)
        scene.needs.litter = false
        precondition(brain.next(scene, at: 100) == .meal)
        scene.needs.meal = false
        precondition(brain.next(scene, at: 100) == .drink)
        scene.needs.drink = false
        precondition(brain.next(scene, at: 100) == .treeNap)
        brain.chose(.treeNap, at: 100)
        precondition(brain.next(scene, at: 100) == .bed)
        brain.rested()
        precondition(brain.next(scene, at: 100) == .butterfly)
        scene = .init(yarn: true)
        precondition(brain.next(scene, at: 100) == .yarn)
        brain.putYarnAway(at: 100)
        precondition(brain.next(scene, at: 101) == nil)
        brain.landed(at: 101)
        scene.tank = true
        precondition(brain.next(scene, at: 104) == .watchFish)
        brain.enabled = false
        precondition(brain.next(scene, at: 104) == nil)
        try! checkSharedDay(menu)
        print("Routine passed: care priority, fatigue, nap choice, play cooldown, tank and pause")
    }
}

extension Demo {
    private func checkSharedDay(_ menu: NSMenu) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try HomeStore(directory: directory)
        try store.apply(.open, revision: 0)
        for i in 0...1 {
            try store.apply(.stockPond(.shallow, speciesRoll: i, tailRoll: 99), revision: store.profile.revision)
        }
        let screen = NSScreen.main!
        let window = PondPanel(display: screen, store: store)
        window.orderFrontRegardless()
        let p = window.pond
        let r = DesktopRest(p)
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        r.addLitter(date: { date })
        r.addDish(date: { date })
        r.addFountain(date: { date })
        let fish = store.profile.fish[0]
        let remaining = store.profile.fish[1]
        func tick(_ dt: Double) {
            date.addTimeInterval(dt)
            p.tick(p.now + dt)
        }
        p.reduced = true
        p.welcome = 0
        r.newFish()
        tick(2)
        tick(0.1)
        precondition(r.watchingFish)
        rest = r
        defer { rest = nil }
        menuNeedsUpdate(menu)
        precondition(menu.items.first === activity && activity.title.contains("看鱼") && autonomy.state == .on)
        let preview = URL(fileURLWithPath: CommandLine.arguments.last!).appendingPathComponent("watch-fish.png")
        renderDesktop(preview, area: window.frame, windows: [window])
        toggleAutonomy()
        menuNeedsUpdate(menu)
        precondition(autonomy.state == .off)
        r.dish!.serve(fish.id)
        date.addTimeInterval(31)
        tick(3)
        precondition(!r.away && !r.watchingFish && r.dish!.ready)
        toggleAutonomy()
        tick(0.1)
        precondition(r.phase == .inLitter)
        tick(10)
        tick(0.1)
        precondition(r.phase == .eating && !r.litter!.ready)
        tick(3.2)
        precondition(store.profile.meals?.eaten == [fish.id])
        tick(1.5)
        tick(0.1)
        precondition(r.phase == .drinking)
        tick(7)
        tick(0.1)
        precondition(!r.away && !r.fountain!.thirsty && p.residents == [remaining])
        r.played(24)
        let saved = try HomeStore(directory: directory)
        precondition(saved.profile == store.profile)
        // Let the monotonic post-drink cooldown elapse alongside the wall
        // clock, without consuming the needs before we inspect them.
        toggleAutonomy()
        tick(11)
        precondition(!r.fountain!.thirsty)
        date.addTimeInterval(50)
        precondition(r.fountain!.ready)
        date.addTimeInterval(45)
        precondition(r.litter!.ready)
        toggleAutonomy()
        print("Shared day passed: watch, pause, litter → meal → drink without returning home, single meal, saved needs")

        r.addGarden(date: { date })
        r.addTree()
        r.addScratch()
        r.addTunnel()
        r.addYarn(on: screen)
        r.addWand(on: screen)
        let garden = r.garden!
        for _ in 0..<3 {
            garden.water()
            date.addTimeInterval(31)
            tick(0.1)
        }
        p.reduced = false
        var activities = Set<String>()
        var lastPhase = r.phase
        var since = p.now
        for _ in 0..<3600 {
            autoreleasepool {
                tick(0.1)
                if r.phase != lastPhase {
                    since = p.now
                    lastPhase = r.phase
                    activities.insert(String(describing: r.phase))
                }
                let owners = [r.tree?.trip != nil, r.litter?.visit != nil, r.fountain?.session != nil,
                              r.scratch?.visit != nil, r.tunnel?.trip != nil, r.garden?.visit != nil,
                              r.yarn?.chase != nil, r.wand?.chase != nil, r.phase == .inBed,
                              r.phase == .eating, p.mouse.stage != .idle, p.showing]
                precondition(owners.filter { $0 }.count <= 1, "Multiple activities in \(r.phase)")
                precondition(p.now - since < 55, "Stalled in \(r.phase)")
            }
        }
        precondition(store.profile == saved.profile && p.residents == [remaining])
        precondition(activities.contains("butterfly") && activities.contains("drinking"))
        print("360s simulation passed:", activities.sorted())
        for w in [window, r.walkWindow, r.bedWindow, r.tree!.window, r.litter!.window,
                  r.dish!.window, r.fountain!.window, r.scratch!.window, r.tunnel!.window, garden.window,
                  garden.butterflyWindow, r.yarn!.window, r.wand!.window, r.wand!.shadowWindow] {
            w.orderOut(nil)
        }
    }
}
