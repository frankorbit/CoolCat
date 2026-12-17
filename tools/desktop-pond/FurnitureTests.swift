import AppKit

extension Demo {
  func checkFurniture() {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try! HomeStore(directory: directory)
    try! store.apply(.open, revision: 0)
    for i in 0...1 {
      try! store.apply(
        .stockPond(.shallow, speciesRoll: i, tailRoll: 99), revision: store.profile.revision)
    }
    let display = NSScreen.main!
    let window = PondPanel(display: display, store: store)
    let p = window.pond
    p.welcome = 0
    p.reduced = true
    window.orderFrontRegardless()
    let r = DesktopRest(p)
    var clock = Date(timeIntervalSince1970: 1_800_000_000)
    r.installFurniture(on: display, date: { clock })
    let layout = r.layout!
    defer {
      for id in Furniture.allCases { layout.panel(id)?.orderOut(nil) }
      window.orderOut(nil)
      r.walkWindow.orderOut(nil)
    }
    let root = NSMenu()
    for _ in 0..<2 { root.addItem(NSMenuItem()) }
    layout.install(in: root)
    let menu = root.items[3].submenu!
    let all = Furniture.allCases
    precondition(layout.visibleCount == 12 && menu.items.filter { $0.state == .on }.count == 12)
    let out = URL(fileURLWithPath: CommandLine.arguments.last!)
    let base = window.frame.origin
    let area = R(x: base.x - 8, y: base.y - 1, width: 976, height: 326)
    func shot(_ name: String) {
      let panels: [NSWindow] = all.compactMap { layout.panel($0) }
      renderDesktop(
        out.appendingPathComponent(name + ".png"), area: area,
        windows: panels + [window, r.walkWindow])
    }
    func tick(_ dt: Double) {
      clock.addTimeInterval(dt)
      p.tick(p.now + dt)
    }
    func drag(_ id: Furniture, from: P, by delta: P) {
      let w = layout.panel(id)!
      let end = point(from.x + delta.x, from.y + delta.y)
      func send(_ type: NSEvent.EventType, _ at: P) {
        let event = NSEvent.mouseEvent(
          with: type, location: w.convertPoint(fromScreen: at),
          modifierFlags: [], timestamp: p.now, windowNumber: w.windowNumber, context: nil,
          eventNumber: 1, clickCount: 1, pressure: 1)!
        w.sendEvent(event)
      }
      send(.leftMouseDown, from)
      send(.leftMouseDragged, end)
      send(.leftMouseUp, end)
    }
    func checkPlacement() {
      let start = layout.file.current
      let energy = r.routine.fatigue
      layout.toggleMode()
      precondition(!layout.canUndo)
      let bed = layout.location(.bed)!
      drag(.bed, from: r.bed, by: point(59, 128))
      precondition(layout.canUndo && layout.location(.bed) != bed)
      layout.setVisible([.tree, .scratch, .tunnel, .litter, .fountain, .wand, .yarn], false)
      let bar = p.placementBar
      let undo = point(bar.undo.midX, bar.undo.midY)
      let done = point(bar.done.midX, bar.done.midY)
      precondition(p.target(undo) == .undoPlacement && p.target(done) == .finishPlacement)
      tick(0.1)
      precondition(!r.away && r.routine.fatigue == energy)
      shot("placement")
      p.action(.undoPlacement)
      precondition(layout.visibleCount == 12 && layout.location(.bed) != bed)
      p.action(.undoPlacement)
      precondition(layout.location(.bed) == bed && !layout.canUndo && p.target(undo) == nil)
      precondition(layout.file.current == start && layout.file.saved == nil)
      p.action(.finishPlacement)
      precondition(!layout.arranging && p.target(done) == nil)
      print("Placement passed: real drag, multi-item undo, disabled hit regions, fatigue pause and finish")
    }
    checkPlacement()
    precondition(menu.items.filter { $0.image != nil }.count == 12)
    layout.tank.activate()
    tick(0.1)
    precondition(p.showing && !layout.box.window.isVisible && layout.visible(.box))
    layout.toggleMode()
    precondition(!layout.arranging && p.showing)
    p.action(.bowl)
    tick(0.1)
    precondition(!p.showing && layout.box.window.isVisible)
    let initialBox = layout.box.window.frame.origin
    let tank = layout.tank
    let first = tank.window.frame.origin
    let center = point(first.x + 64, first.y + 62)
    tank.view.capture(center)
    drag(.tank, from: center, by: point(246, 121))
    precondition(tank.window.frame.origin == point(first.x + 246, first.y + 121))
    precondition(layout.box.window.frame.origin == initialBox && window.frame.origin == base)
    let tankPosition = tank.window.frame.origin
    layout.toggleMode()
    let yarn = r.yarn!
    let grip = r.wand!.model.grip
    let ball = yarn.ball.center
    drag(.yarn, from: ball, by: point(-60, 121))
    drag(.wand, from: grip, by: point(-54, 66))
    drag(.box, from: point(initialBox.x + 64, initialBox.y + 55), by: point(310, 136))
    tick(7)
    precondition(yarn.ball.center.y == ball.y + 121 && !yarn.active && !yarn.requested)
    precondition(r.wand!.model.grip.y == grip.y + 66 && !r.wand!.interested && !r.away)
    layout.toggleMode()
    layout.setVisible(all.filter { ![.tank, .box, .bed, .garden, .dish].contains($0) }, false)
    layout.savePlan()
    let saved = layout.file.current
    precondition(saved.stored.count == 7 && layout.file.saved == saved)
    shot("furniture-arranged")
    layout.setVisible(all, false)
    tick(125)
    precondition(all.allSatisfy { layout.panel($0)?.isVisible == false })
    precondition(!r.away && p.mouse.stage == .idle && !p.showing)
    p.action(.box)
    p.action(.bowl)
    tick(0.1)
    precondition(!r.away && !p.showing && p.mouse.stage == .idle)
    shot("furniture-stored")
    layout.move(.tank, to: first)
    layout.restorePlan()
    precondition(tank.window.frame.origin == tankPosition && layout.visibleCount == 5)
    layout.updateMenu(root)
    precondition(menu.items.filter { $0.state == .on }.count == 5)
    layout.tank.activate()
    precondition(r.away)
    tick(0.1)
    precondition(p.showing && !r.away)
    layout.setVisible([.tank], false)
    precondition(!p.showing && store.profile.fish.count == 2)
    layout.box.activate()
    tick(0.1)
    precondition(p.mouse.stage == .rustle && !r.away)
    layout.setVisible([.box], false)
    precondition(p.mouse.stage == .idle)
    let fish = store.profile.fish[0]
    r.dish!.serve(fish.id)
    tick(2)
    precondition(r.phase == .eating)
    layout.setVisible([.dish], false)
    tick(0.2)
    precondition(
      !r.away && store.profile.served == fish && store.profile.meals?.eaten.isEmpty == true)
    let live = layout.file.current
    for id in all { layout.panel(id)?.orderOut(nil) }
    let freshStore = try! HomeStore(directory: directory)
    let freshPanel = PondPanel(display: display, store: freshStore)
    let fresh = DesktopRest(freshPanel.pond)
    fresh.installFurniture(on: display, date: { clock })
    let reloaded = fresh.layout!
    defer { freshPanel.orderOut(nil) }
    precondition(reloaded.file.current == live && reloaded.file.saved == saved)
    precondition(!reloaded.visible(.dish) && !reloaded.visible(.tank))
    reloaded.restorePlan()
    precondition(reloaded.location(.tank) == tankPosition && reloaded.visible(.dish))
    precondition(freshStore.profile.served == fish)
    precondition(reloaded.location(.yarn) == saved.positions["yarn"])
    precondition(reloaded.location(.wand) == saved.positions["wand"])
    reloaded.setVisible(all, true)
    precondition(all.allSatisfy { reloaded.panel($0)?.isVisible == true })
    reloaded.setVisible(all, false)
    reloaded.setVisible([.bed], true)
    freshPanel.pond.reduced = true
    fresh.toggle()
    freshPanel.pond.tick(freshPanel.pond.now + 0.1)
    precondition(fresh.phase == .inBed)
    reloaded.setVisible([.bed], false)
    freshPanel.pond.tick(freshPanel.pond.now + 0.1)
    precondition(!fresh.away && !fresh.walkWindow.isVisible && !fresh.bedWindow.isVisible)
    checkEdges(fresh, reloaded, display, out)
    for id in all { reloaded.panel(id)?.orderOut(nil) }
    print(
      "Furniture passed: 12 items, separate tank and box, toy placement, hide all, menu states, interrupted meal and games, auto-save, reload, saved layout"
    )
  }

  private func checkEdges(_ rest: DesktopRest, _ layout: FurnitureLayout,
                          _ display: NSScreen, _ out: URL) {
    let p = rest.pond
    let window = p.window!
    p.reduced = false
    rest.toggleAutonomy()
    let f = display.visibleFrame
    layout.setVisible([.tank, .box], true)
    layout.move(.tank, to: point(f.maxX, f.minY + 20), on: display)
    layout.move(.box, to: point(f.minX, f.minY + 20), on: display)
    func advance(_ seconds: Double) {
      for _ in 0..<Int(seconds * 30) { p.tick(p.now + 1 / 30) }
    }
    func waitForArrival() {
      for _ in 0..<600 where rest.away { p.tick(p.now + 1 / 30) }
      precondition(!rest.away)
    }
    layout.tank.activate()
    waitForArrival()
    precondition(p.reversed && p.showing)
    advance(0.7)
    let pool = window.convertToScreen(p.convert(p.poolRect, to: nil))
    precondition(f.contains(pool) && p.target(point(p.poolRect.midX, p.poolRect.midY)) == .water)
    precondition(pool.maxX < rest.home.x && rest.home.x < layout.tank.window.frame.midX)
    renderDesktop(out.appendingPathComponent("fishing-right.png"),
                  area: R(x: f.maxX - 465, y: f.minY, width: 465, height: 240),
                  windows: [layout.tank.window, window])
    let feet = rest.home
    p.action(.bowl)
    precondition(!p.showing && !p.reversed && rest.home == feet)
    layout.box.activate()
    waitForArrival()
    advance(0.7)
    precondition(p.reversed && p.mouse.stage == .peek && rest.home.x > layout.box.window.frame.midX)
    precondition(abs(rest.home.x - layout.box.window.frame.midX - 108) < 1)
    renderDesktop(out.appendingPathComponent("mouse-left.png"),
                  area: R(x: f.minX, y: f.minY, width: 465, height: 240),
                  windows: [layout.box.window, window])
    layout.box.activate()
    advance(1.1)
    let landing = window.frame.maxX - p.catX
    precondition(p.mouse.stage == .outcome && landing > f.minX + 42)
    renderDesktop(out.appendingPathComponent("pounce-left.png"),
                  area: R(x: f.minX, y: f.minY, width: 465, height: 240),
                  windows: [layout.box.window, window])
    layout.setVisible([.box], false)
    precondition(!p.reversed && p.mouse.stage == .idle)
    print("Edges passed: mirrored right fishing, pool clicks, stationary feet, left carton and storage")
  }
}
