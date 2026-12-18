import AppKit

enum Furniture: String, Codable, CaseIterable {
  case tank, box, bed, dish, fountain, litter, tree, scratch, tunnel, garden, yarn, wand
  var title: String {
    switch self {
    case .tank: return "鱼缸"
    case .box: return "纸箱"
    case .bed: return "猫窝"
    case .dish: return "猫碗"
    case .fountain: return "饮水机"
    case .litter: return "猫砂盆"
    case .tree: return "猫爬架"
    case .scratch: return "猫抓板"
    case .tunnel: return "猫隧道"
    case .garden: return "花盆"
    case .yarn: return "毛线球"
    case .wand: return "逗猫棒"
    }
  }
}

/// Only placement belongs here. Inventory, growth and care deadlines remain
/// in their original stores and never roll back when restoring a layout.
struct FurniturePlan: Codable, Equatable {
  var positions: [String: P] = [:]
  var stored: Set<Furniture> = []
  var catOrigin: P?
}
struct FurnitureFile: Codable {
  var current = FurniturePlan()
  var saved: FurniturePlan?
}

final class FurnitureLayout: NSObject {
  unowned let rest: DesktopRest
  let tank: DesktopStation
  let box: DesktopStation
  private let url: URL
  private(set) var previewTheme: String?
  private(set) var victoryColor: Int?
  private var lightReset: DispatchWorkItem?
  func refreshDecor(preview: String? = nil) {
    previewTheme = preview
    for id in Furniture.allCases { panel(id)?.contentView?.needsDisplay = true }
  }
  func celebrate(_ side: Int) {
    let p = rest.pond.store.profile
    guard !rest.pond.reduced, p.wallet.mutedLights != true,
          [Furniture.tank,.bed].contains(where: { visible($0) && p.style($0.rawValue) == "theme.night" }) else { return }
    lightReset?.cancel()
    victoryColor = side == 0 ? 0xff4668 : 0x31baff
    refreshDecor(preview:previewTheme)
    let reset = DispatchWorkItem { [weak self] in
      self?.victoryColor = nil
      self?.refreshDecor(preview:self?.previewTheme)
    }
    lightReset = reset
    DispatchQueue.main.asyncAfter(deadline:.now()+3,execute:reset)
  }
  private(set) var file = FurnitureFile()
  private var unreadable = false
  private var saveFailed = false
  private(set) var arranging = false
  private(set) var notice = ""
  private let menu = NSMenu()
  private var entries: [Furniture: NSMenuItem] = [:]
  private let summary = NSMenuItem()
  private let mode = NSMenuItem()
  private let restoreItem = NSMenuItem()
  private let info = NSMenuItem()
  private var context: Furniture?
  private var changes: [FurniturePlan] = []
  var canUndo: Bool { arranging && changes.count > 1 && drag == nil }
  var moving: Furniture? { drag?.id }
  var hasError: Bool { unreadable || saveFailed }
  private let undoItem = NSMenuItem()
  private let putAway = NSMenuItem()
  private var drag: (id: Furniture, cursor: P, origin: P)?
  var handling: Bool { drag != nil || tank.view.held || box.view.held }
  var visibleCount: Int { Furniture.allCases.filter(visible).count }
  func unlocked(_ id: Furniture) -> Bool {
    [.tank,.box,.bed,.dish].contains(id) || rest.pond.store.profile.wallet.items.contains(id.rawValue)
  }
  func visible(_ id: Furniture) -> Bool { unlocked(id) && !file.current.stored.contains(id) }
  func placePurchased(_ id: Furniture) {
    guard unlocked(id) else { return }
    file.current.stored.insert(id)
    setVisible([id],true)
  }

  static func screen(at p: P, preferred: NSScreen? = nil) -> R {
    (preferred ?? NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main
      ?? NSScreen.screens[0]).visibleFrame
  }

  init(_ rest: DesktopRest) {
    self.rest = rest
    url = rest.pond.store.url.deletingLastPathComponent().appendingPathComponent("layout-v1.json")
    tank = DesktopStation(rest, .tank)
    box = DesktopStation(rest, .box)
    super.init()
    if FileManager.default.fileExists(atPath: url.path) {
      do { file = try JSONDecoder().decode(FurnitureFile.self, from: Data(contentsOf: url)) } catch
      {
        unreadable = true
        notice = "布局无法读取，已保留原文件"
      }
    }
    for id in Furniture.allCases {
      guard let panel = panel(id) else { continue }
      panel.manager = self
      panel.furniture = id
      // Import individual positions from previous versions only once.
      if file.current.positions[id.rawValue] == nil {
        file.current.positions[id.rawValue] = location(id)
      }
    }
    if file.current.catOrigin == nil { file.current.catOrigin = rest.pond.window?.frame.origin }
    apply()
  }

  // Start with a small set on the keyboard display, leaving space for the pond.
  // Once a plan exists (including plans from the standalone app), always respect it.
  func prepareKeyboardLayout(on screen: NSScreen, keyboard: R) {
    guard !unreadable, !FileManager.default.fileExists(atPath: url.path) else { return }
    let frame = screen.visibleFrame
    let left = keyboard.minX - frame.minX
    let right = frame.maxX - keyboard.maxX
    let useRight = right > left
    let width = min(1060, max(left, right))
    let x = useRight ? frame.maxX - width : frame.minX
    let y = frame.minY + 4
    var items: [(Furniture, CGFloat, CGFloat)] = [(.tank, 70, 64), (.bed, width - 78, 75)]
    if width >= 590 { items.append((.box, 460, 64)) }
    if width >= 745 { items.append((.garden, 580, 92)) }
    if width >= 850 { items.append((.dish, 690, 132)) }
    for (id, center, anchor) in items {
      move(id, to: point(x + center - anchor, y), on: screen)
      file.current.positions[id.rawValue] = location(id)
    }
    setVisible(Furniture.allCases.filter { id in !items.contains { $0.0 == id } }, false)
  }

  func panel(_ id: Furniture) -> DesktopItemPanel? {
    let w: NSPanel?
    switch id {
    case .tank: w = tank.window
    case .box: w = box.window
    case .bed: w = rest.bedWindow
    case .dish: w = rest.dish?.window
    case .fountain: w = rest.fountain?.window
    case .litter: w = rest.litter?.window
    case .tree: w = rest.tree?.window
    case .scratch: w = rest.scratch?.window
    case .tunnel: w = rest.tunnel?.window
    case .garden: w = rest.garden?.window
    case .yarn: w = rest.yarn?.window
    case .wand: w = rest.wand?.window
    }
    return w as? DesktopItemPanel
  }
  func location(_ id: Furniture) -> P? {
    switch id {
    case .yarn: return rest.yarn?.ball.center
    case .wand: return rest.wand?.model.grip
    default: return panel(id)?.frame.origin
    }
  }
  func move(_ id: Furniture, to p: P, on display: NSScreen? = nil) {
    switch id {
    case .tank: tank.move(p, on: display)
    case .box: box.move(p, on: display)
    case .bed: rest.place(p, on: display)
    case .dish: rest.dish?.move(p, on: display)
    case .fountain: rest.fountain?.move(p, on: display)
    case .litter: rest.litter?.move(p, on: display)
    case .tree: rest.tree?.move(p, on: display)
    case .scratch: rest.scratch?.move(p, on: display)
    case .tunnel: rest.tunnel?.move(p, on: display)
    case .garden: rest.garden?.move(p, on: display)
    case .yarn: rest.yarn?.place(p, on: Self.screen(at: p, preferred: display))
    case .wand: rest.wand?.place(p, on: Self.screen(at: p, preferred: display))
    }
  }
  private func apply() {
    if let p = file.current.catOrigin {
      let screen =
        NSScreen.screens.first { $0.frame.contains(point(p.x + 150, p.y + 24)) } ?? NSScreen.main
      if let screen { rest.pond.place(p, screen) }
    }
    for id in Furniture.allCases {
      if let p = file.current.positions[id.rawValue] { move(id, to: p) }
      if visible(id) { panel(id)?.orderFrontRegardless() } else { panel(id)?.orderOut(nil) }
    }
    rest.pond.window?.orderFrontRegardless()
    rest.pond.needsDisplay = true
  }
  @objc func undoPlacement() {
    guard canUndo else { return }
    changes.removeLast()
    guard let previous = changes.last else { return }
    file.current = previous
    apply()
    persist()
  }
  func displaysChanged() {
    // Re-project the saved coordinates, without overwriting placements
    // on disconnected displays with their temporary fallback positions.
    for id in Furniture.allCases {
      if id == .yarn && (rest.yarn?.active == true || rest.yarn?.ball.held == true) { continue }
      if id == .wand && rest.wand?.interested == true { continue }
      if let p = file.current.positions[id.rawValue] { move(id, to: p) }
    }
  }
  private func persist(_ message: String = "") {
    if arranging && changes.last != file.current {
      changes.append(file.current)
      if changes.count > 51 { changes.removeFirst() }
    }
    guard !unreadable else { return }
    do {
      try JSONEncoder().encode(file).write(to: url, options: .atomic)
      saveFailed = false
      notice = message
    } catch {
      saveFailed = true
      notice = "保存失败，布局仅在本次生效"
    }
  }
  func remember(_ id: Furniture) {
    file.current.positions[id.rawValue] = location(id)
    persist()
  }
  func rememberCat() {
    file.current.catOrigin = rest.pond.window?.frame.origin
    persist()
  }
  func setVisible(_ ids: [Furniture], _ show: Bool) {
    for id in ids where unlocked(id) && visible(id) != show {
      if show {
        file.current.stored.remove(id)
        if let p = file.current.positions[id.rawValue] { move(id, to: p) }
        panel(id)?.orderFrontRegardless()
      } else {
        file.current.stored.insert(id)
        rest.detach(id)
        panel(id)?.orderOut(nil)
      }
    }
    rest.pond.needsDisplay = true
    persist()
  }
  @objc func savePlan() {
    for id in Furniture.allCases where visible(id) {
      file.current.positions[id.rawValue] = location(id)
    }
    file.saved = file.current
    persist("已保存布局 · 可随时还原")
  }
  @objc func restorePlan() {
    guard let saved = file.saved else { return }
    for id in Furniture.allCases { rest.detach(id) }
    file.current = saved
    apply()
    persist("已还原保存的布局")
  }
  func resetPositions() {
    tank.move(tank.initial, on: nil)
    box.move(box.initial, on: nil)
    file.current.catOrigin = rest.pond.window?.frame.origin
    for id in Furniture.allCases { file.current.positions[id.rawValue] = location(id) }
    persist()
  }
  func tick() {
    if visible(.tank) { tank.tick() }
    if visible(.box) {
      // The original carton sits over the fishing pool. Temporarily
      // move it out of the way without changing the saved placement.
      let pond = rest.pond
      if pond.showing, let w = pond.window {
        let pool = w.convertToScreen(pond.convert(pond.poolRect, to: nil))
        let carton = box.window.frame.insetBy(dx: 8, dy: 18)
        if pool.intersects(carton) && !box.view.held {
          if box.window.isVisible { box.window.orderOut(nil) }
          return
        }
      }
      if !box.window.isVisible { box.window.orderFrontRegardless() }
      box.tick()
    }
  }

  // Intercept placement before toy views can turn a drag into a throw or a chase.
  func handle(_ event: NSEvent, in panel: DesktopItemPanel, id: Furniture) -> Bool {
    switch event.type {
    case .rightMouseDown:
      guard let root = rest.pond.pondMenu, let view = panel.contentView else { return false }
      rest.dish?.view.close()
      context = id
      NSMenu.popUpContextMenu(root, with: event, for: view)
      context = nil
      return true
    case .leftMouseDown where arranging:
      guard let origin = location(id) else { return false }
      drag = (id, panel.convertPoint(toScreen: event.locationInWindow), origin)
      panel.orderFrontRegardless()
      return true
    case .leftMouseDragged, .leftMouseUp:
      guard let drag, drag.id == id else { return false }
      let p = panel.convertPoint(toScreen: event.locationInWindow)
      let next = point(drag.origin.x + p.x - drag.cursor.x, drag.origin.y + p.y - drag.cursor.y)
      move(id, to: next, on: NSScreen.screens.first { $0.frame.contains(p) })
      if event.type == .leftMouseUp {
        self.drag = nil
        if location(id) != drag.origin { remember(id) }
        rest.pond.window?.orderFrontRegardless()
      }
      return true
    default: return false
    }
  }
  // Cache only our own artwork once. Menu rows remain recognisable even
  // while the matching transparent window is stored.
  func thumbnail(_ id: Furniture) -> NSImage? {
    guard let view = panel(id)?.contentView else { return nil }
    let crop = artworkBounds(id)
    guard let rep = view.bitmapImageRepForCachingDisplay(in: crop) else { return nil }
    view.cacheDisplay(in: crop, to: rep)
    let scale = 23 / max(crop.width, crop.height)
    let image = NSImage(size: NSSize(width: crop.width * scale, height: crop.height * scale))
    image.addRepresentation(rep)
    return image
  }
  func artworkBounds(_ id: Furniture) -> R {
    if rest.pond.store.profile.upgraded(id.rawValue) {
      switch id {
      case .box: return oval(64,80,62,72)
      case .dish: return oval(148,218,62,33)
      case .tree: return oval(132,182,122,156)
      case .scratch: return oval(103,94,62,54)
      case .fountain: return oval(108,110,52,52)
      case .garden: return oval(92,162,69,80)
      case .yarn: return oval(68,69,57,33)
      case .wand: return oval(151,128,81,72)
      default: break
      }
    }
    let crop: R
    switch id {
    case .tank, .box: crop = oval(64, 95, 61, 51)
    case .bed: crop = oval(75, 106, 74, 42)
    case .dish: crop = oval(132, 218, 56, 32)
    case .fountain: crop = oval(108, 116, 52, 45)
    case .litter: crop = oval(147, 98, 83, 74)
    case .tree: crop = oval(132, 194, 122, 144)
    case .scratch: crop = oval(103, 115, 62, 37)
    case .tunnel: crop = oval(200, 110, 124, 56)
    case .garden: crop = oval(92, 165, 61, 77)
    case .yarn: crop = oval(68, 69, 32, 30)
    case .wand: crop = oval(151, 127, 69, 65)
    }
    return crop
  }
  func install(in root: NSMenu) {
    func add(_ item: NSMenuItem, _ title: String, _ action: Selector, to menu: NSMenu) {
      item.title = title
      item.action = action
      item.target = self
      menu.addItem(item)
    }
    putAway.action = #selector(storeContext)
    putAway.target = self
    root.insertItem(putAway, at: 2)
    root.insertItem(summary, at: 3)
    summary.submenu = menu
    menu.addItem(info)
    add(mode, "摆放模式", #selector(toggleMode), to: menu)
    add(undoItem, "撤销上次摆放", #selector(undoPlacement), to: menu)
    menu.addItem(.separator())
    for id in Furniture.allCases {
      let item = NSMenuItem()
      item.image = thumbnail(id)
      item.representedObject = id.rawValue
      add(item, id.title, #selector(toggleItem(_:)), to: menu)
      entries[id] = item
    }
    menu.addItem(.separator())
    add(NSMenuItem(), "全部收纳", #selector(storeAll), to: menu)
    add(NSMenuItem(), "全部摆出", #selector(showAll), to: menu)
    menu.addItem(.separator())
    add(NSMenuItem(), "保存当前布局", #selector(savePlan), to: menu)
    add(restoreItem, "还原保存的布局", #selector(restorePlan), to: menu)
    updateMenu(root)
  }
  func updateMenu(_ root: NSMenu) {
    putAway.isHidden = context == nil
    putAway.title = "收纳「" + (context?.title ?? "") + "」"
    summary.title =
      (arranging ? "正在摆放" : "家具管理") + "  ·  \(visibleCount)/\(Furniture.allCases.count)"
    if unreadable || saveFailed { summary.title += "  ⚠︎" }
    info.title = notice.isEmpty ? "勾选摆出 · 取消收纳 · 更改自动保存" : notice
    let playing = rest.pond.showing || rest.pond.mouse.engaged
    mode.title = arranging ? "完成摆放" : playing ? "结束当前游戏后可摆放" : "摆放模式 · 只移动，不玩耍"
    mode.action = playing ? nil : #selector(toggleMode)
    undoItem.isHidden = !canUndo
    mode.state = arranging ? .on : .off
    restoreItem.isHidden = file.saved == nil
    for (id, item) in entries {
      item.state = visible(id) ? .on : .off
      item.title = unlocked(id) ? id.title : id.title + " · 去商店解锁…"
    }
    let commands: [Selector: Furniture] = [
      #selector(DesktopHomeController.nap): .bed, #selector(DesktopHomeController.hunt): .box, #selector(DesktopHomeController.toggle): .tank,
      #selector(DesktopHomeController.climb): .tree, #selector(DesktopHomeController.treeNap): .tree,
      #selector(DesktopHomeController.useLitter): .litter,
      #selector(DesktopHomeController.drink): .fountain, #selector(DesktopHomeController.tunnel): .tunnel,
      #selector(DesktopHomeController.scratch): .scratch,
      #selector(DesktopHomeController.recallWand): .wand, #selector(DesktopHomeController.water): .garden,
      #selector(DesktopHomeController.recallYarn): .yarn,
    ]
    for item in root.items {
      if let action = item.action, let id = commands[action] {
        item.isHidden = !visible(id) || arranging
      }
    }
  }
  @objc func toggleMode() {
    guard !rest.pond.showing, !rest.pond.mouse.engaged else { return }
    // A system menu can interrupt the mouse-up of a placement drag.
    if let unfinished = drag {
      drag = nil
      remember(unfinished.id)
    }
    arranging.toggle()
    changes.removeAll(keepingCapacity: true)
    if arranging {
      for id in Furniture.allCases { rest.detach(id) }
      if let yarn = rest.yarn, yarn.ball.moving {
        move(.yarn, to: yarn.ball.center)
      }
      changes.append(file.current)
      rest.pond.window?.orderFrontRegardless()
    }
    for id in Furniture.allCases { panel(id)?.contentView?.needsDisplay = true }
    rest.pond.needsDisplay = true
    if !unreadable && !saveFailed { notice = "" }
  }
  @objc private func toggleItem(_ item: NSMenuItem) {
    guard let key = item.representedObject as? String, let id = Furniture(rawValue: key) else {
      return
    }
    guard unlocked(id) else { rest.pond.store.showShop?(0); return }
    setVisible([id], !visible(id))
  }
  @objc private func storeContext() {
    if let context { setVisible([context], false) }
  }
  @objc private func storeAll() { setVisible(Furniture.allCases, false) }
  @objc private func showAll() { setVisible(Furniture.allCases, true) }
}

extension DesktopRest {
  func installFurniture(on screen: NSScreen, date: @escaping () -> Date = Date.init) {
    addYarn(on: screen)
    addGarden(date: date)
    addDish(date: date)
    addTree()
    addWand(on: screen)
    addScratch()
    addTunnel()
    addFountain(date: date)
    addLitter(date: date)
    layout = FurnitureLayout(self)
  }
}
