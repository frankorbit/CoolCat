import AppKit

// Exercise the native panel and actual actions without starting desktop services or networking.
_ = NSApplication.shared
do {
    let cat = CatPhysics()
    let initial = cat.mealsToday
    var idle = ScriptedFrameInput(now:100,activeKeys:[],orderedKeys:[],mouseScreenPos:.zero,mouseVelocity:.zero,
        leftMouseDown:false,rightMouseDown:false,lastMouseMoveTime:0,lastMouseClickTime:0,lastKeyActivityTime:0)
    for i in 1...9 {
        cat.feed()
        precondition(cat.feedAge != nil && cat.feedRefuseAge == nil)
        cat.feed() // A second click while chewing must not count twice.
        for _ in 0..<270 {
            idle.now += 1.0/60
            cat.step(dt:1.0/60,windowFrameInScreen:.zero,scripted:idle)
        }
        precondition(cat.feedAge == nil && cat.mealsToday == initial+i)
    }
    print("Nine consecutive meals passed")
}
let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: base) }
let store = try HomeStore(directory: base)
let window = HomeWindow(store: store)
let canvas = window.contentView!
let scene = canvas as! HomeScene
scene.clock = { 3 }
func click(_ title: String) {
    let buttons = canvas.subviews.compactMap { $0 as? NSButton }
    guard let button = buttons.first(where: { $0.title == title && $0.isEnabled }) else {
        fatalError("Missing \(title) in \(buttons.map(\.title))")
    }
    button.performClick(nil)
}
func snapshot(_ name: String) throws {
    guard let directory = ProcessInfo.processInfo.environment["HOME_RENDER_DIR"] else { return }
    canvas.layoutSubtreeIfNeeded()
    let image = canvas.bitmapImageRepForCachingDisplay(in: canvas.bounds)!
    canvas.cacheDisplay(in: canvas.bounds, to: image)
    try image.representation(using: .png, properties: [:])!.write(
        to:
            URL(fileURLWithPath: directory).appendingPathComponent(name + ".png"))
}
var requestedShop: Int?
store.showShop = { requestedShop = $0 }
try window.present()
click("小窝商店")
precondition(requestedShop == 0)
try snapshot("initial")
let initialStyle = CatSettings.shared.shortcutTheme
for theme in 0...2 {
    CatSettings.shared.shortcutTheme = theme
    window.refreshStyle()
    try snapshot("room-\(theme)")
}
CatSettings.shared.shortcutTheme = initialStyle
window.refreshStyle()
// Send real window coordinates through the panel, including a drag outside
// the original star button, so hit-testing and the moving hit area are exercised.
var instant = 3.0
scene.clock = { instant }
func sendMouse(_ type: NSEvent.EventType, _ point: CGPoint) {
    let event = NSEvent.mouseEvent(
        with: type, location: scene.convert(point, to: nil), modifierFlags: [],
        timestamp: instant, windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    window.sendEvent(event)
}
scene.advance()
if !scene.reduced {
    let toy = scene.play.star
    sendMouse(.leftMouseDown, toy)
    precondition(scene.play.dragging)
    instant += 0.12
    sendMouse(.leftMouseDragged, CGPoint(x: 221, y: 148))
    scene.advance()
    precondition(scene.play.star.x == 221 && scene.play.catX < 318)
    sendMouse(.leftMouseUp, CGPoint(x: 221, y: 148))
    precondition(!scene.play.dragging)
    var jumped = false
    for _ in 0..<95 {
        instant += 1.0 / 30
        scene.advance()
        if scene.play.jump > 60 && !jumped {
            jumped = true
            try snapshot("leap")
        }
    }
    precondition(jumped && scene.play.jump == 0 && abs(scene.play.star.x - 404) < 12)
    scene.play = RoomPlay()
    scene.play.invite(.butterfly)
    for _ in 0..<84 {
        instant += 1.0 / 30
        scene.advance()
    }
    try snapshot("butterfly")
    click("追蝴蝶")
    instant += 0.43
    scene.advance()
    precondition(scene.play.jump > 40)
    scene.play = RoomPlay()
    scene.play.invite(.mouse)
    scene.onStep()
    click("捉探头的小老鼠")
    precondition(scene.mode == .mouse)
    click("回到小家")
    scene.play = RoomPlay()
    scene.onStep()
}
func space() {
    let key = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: instant, windowNumber: window.windowNumber, context: nil, characters: " ",
        charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
    window.sendEvent(key)
}
func waitForBite() {
    instant = scene.cast!.biteAt + 30
    window.updateFishing()
    precondition(scene.cast?.phase == .bite)
}
func settle() {
    let revision = store.profile.revision
    instant += 1
    window.updateFishing()
    window.updateFishing()
    precondition(scene.cast == nil && store.profile.revision == revision + 1)
}
click("鱼缸与收藏")
try snapshot("cast")
let firstCast = scene.cast!
instant = firstCast.start + firstCast.nibbles[0] + 0.15
space()
precondition(scene.cast?.phase == .nibble)
try snapshot("nibble")
waitForBite()
try snapshot("bite")
click("点击水面提竿")
space()
precondition(scene.cast?.phase == .reeling && store.profile.balance == 12 && store.profile.fish.isEmpty)
instant += 0.34
window.updateFishing()
try snapshot("reeling")
settle()
precondition(store.profile.balance == 18)
try store.apply(.care, revision: store.profile.revision)
precondition(store.profile.balance == 24)
try snapshot("fish")
click("放进鱼缸")
click("试试软垫")
precondition(!store.profile.owned.contains(.cushion))
click("纸箱隧道")
try snapshot("tunnel")
click("窗台软垫")
try snapshot("shop")
click("购买 · 24 爪币")
scene.clock = { instant + 4 }
scene.advance()
RunLoop.main.run(until: Date().addingTimeInterval(0.08))
try snapshot("home")
precondition(store.profile.balance == 0)
click("打开纸箱")
try snapshot("box")
click("捕鼠")
for round in 0..<2 {
    let target = scene.trail
    try snapshot("mouse")
    let titles = ["左洞", "中洞", "右洞"]
    click(titles[(target + 1) % 3])
    click(titles[target])
    try snapshot("mouse-result")
    if round == 0 { click("下一回合") }
}
precondition(store.profile.miceCaught == 1 && store.profile.balance == 6)
click("回纸箱")
click("折纸球 · 纸板 −1")
click("近路探险")
try snapshot("trip")
click("阳台 · 猫草 +1")
precondition(store.profile.trip?.reward == .grass)
click("回到小家")
click("查看收支")
try snapshot("ledger")
click("回到小家")
click("去钓鱼")
scene.clock = { instant }
click("深水")
scene.cast = HomeCast(start: instant, beginner: false, escapeRoll: 10)
waitForBite()
click("提竿")
settle()
click("再钓一条")
click("夜色")
scene.cast = HomeCast(start: instant, beginner: false, escapeRoll: 9)
waitForBite()
try snapshot("night")
let before = store.profile
let species = scene.lureSpecies
space()
instant += 0.4
window.updateFishing()
precondition(scene.cast?.phase == .escaped && store.profile == before)
try snapshot("escaped")
click("提竿")
precondition(scene.cast?.phase == .waiting && scene.lureSpecies == species)
waitForBite()
space()
settle()
click("放进鱼缸")
precondition(store.profile.species.count == 3 && store.profile.balance == 12)
click("鱼缸与收藏")
click("上一条")
click("放进鱼缸")
precondition(store.profile.tank.count == 3)
try snapshot("full")
window.close()
let saved = try HomeStore(directory: base)
precondition(saved.profile == store.profile)
let again = HomeWindow(store: saved)
try again.present()
precondition(
    saved.profile.balance == 12 && saved.profile.residents.count == 3 && saved.profile.placed.contains(.cushion))
again.close()
print("Home panel passed: one-click fishing, escape, retry, tank, furniture, mouse, crafting, trip, ledger, reopen")

// Optional local-only integration using the disposable fixture created by
// tests/cloud-visits/server.py. No stored login, guest save or public URL.
if let address = ProcessInfo.processInfo.environment["PAW_TEST_URL"], let url = URL(string:address),
   url.scheme == "http", url.host == "127.0.0.1" {
    let cloud = CloudVisitClient(baseURL:url,persists:false)
    cloud.battleCard = { (CatProfile(name:"测试猫",breed:"orange",coat:"orange",eye:"amber",petID:nil,accessory:""),false) }
    cloud.configure(enabled:true,peerID:"test-paw-alice",name:"测试猫",door:.open)
    cloud.login(username:"alice",password:"local-test-password") { precondition($0) }
    func wait(_ label:String, _ condition:()->Bool) {
        let until = Date().addingTimeInterval(12)
        while Date() < until && !condition() { RunLoop.main.run(until:Date().addingTimeInterval(0.05)) }
        precondition(condition(),"\(label) · \(cloud.status)")
    }
    wait("登录") { cloud.battle?.wallet != nil }
    let account = try HomeStore(directory:base.appendingPathComponent("paw"),account:cloud.user!.id)
    let shop = PawShop(account,cloud:cloud)
    cloud.onBattle = { [weak shop] in shop?.receive($0) }
    shop.receive(cloud.battle!)
    for action in [HomeProfile.Action.open,.care,.stockPond(.deep,speciesRoll:1,tailRoll:7),.play,.tend] {
        try account.apply(action,revision:account.profile.revision)
    }
    wait("活动及回执") { account.profile.wallet.pending.isEmpty && account.profile.balance == 32 }
    let desktop = DesktopHomeController()
    let screen = NSScreen.main!
    desktop.panel = PondPanel(display:screen,store:account)
    desktop.install(on:screen,menu:desktop.makeMenu())
    let furniture = desktop.rest.layout!
    shop.layout = { furniture }
    furniture.setVisible(Furniture.allCases,true)
    precondition(furniture.visibleCount == 4 && !furniture.visible(.yarn))
    let visits = VisitCompanion(network:VisitNetwork(cloud:cloud))
    let dock = ArcadeDock(visits:visits,ranked:RankedArena(visits:visits),settings:{_ in},enableVisits:{})
    var didOpenNest = false
    dock.nestRows = { [ArcadeRow("桌面小家","布置家具",0) { didOpenNest = true }] }
    dock.openShop = { shop.show(0) }
    let anchor = NSPanel(contentRect:NSRect(x:200,y:200,width:280,height:230),styleMask:.borderless,backing:.buffered,defer:false)
    anchor.orderFrontRegardless()
    let prefs = CatSettings.shared
    let oldKeys = (prefs.showNestShortcut,prefs.showShopShortcut)
    prefs.showNestShortcut = true
    prefs.showShopShortcut = true
    defer { (prefs.showNestShortcut,prefs.showShopShortcut) = oldKeys }
    func updateRail() { dock.update(home:anchor,now:CACurrentMediaTime()) }
    updateRail()
    let rail = NSApp.windows.compactMap { $0.contentView as? ArcadeView }.first { $0.keys.contains(.shop) }!
    func press(_ key: ArcadeKey) { rail.tap?(NSPoint(x:18,y:rail.keys.firstIndex(of:key)!*44+17)) }
    press(.nest)
    updateRail()
    let choices = NSApp.windows.compactMap { $0.contentView as? ArcadeView }.first { $0.selection == .nest && !$0.rows.isEmpty }!
    choices.tap?(NSPoint(x:50,y:134))
    precondition(didOpenNest && rail.selection == nil)
    dock.openStandings()
    updateRail()
    precondition(choices.podium && !choices.showingBets)
    choices.tap?(NSPoint(x:145,y:22))
    updateRail()
    precondition(choices.showingBets && choices.page == 0 && choices.rows.first?.name == "赌神虚位以待")
    precondition(dock.betRows(nil)[0].name == "赌神榜暂不可用")
    precondition(cloud.battle?.betBoard?.total == 0)
    precondition(dock.betRows(cloud.battle?.betBoard)[0].name == "赌神虚位以待")
    typealias Board = BattleState.BetBoard
    let top = Board.Entry(rank:1,profit:128,name:"花卷大王",mine:false)
    let only = dock.betRows(Board(rows:[top],total:1,myRank:0,myProfit:0))
    precondition(only[0].button == "赌神附体")
    let entries = [top,Board.Entry(rank:2,profit:0,name:"栗子",mine:true),
                   Board.Entry(rank:3,profit:-36,name:"鱼干搬运工",mine:false)]
    let demo = dock.betRows(Board(rows:entries,total:3,myRank:2,myProfit:0))
    precondition(demo.map(\.button) == ["赌神附体","第 2 名","慈善赌怪"])
    precondition(demo[0].detail.contains("+128") && demo[2].detail.contains("-36"))
    if let dir = ProcessInfo.processInfo.environment["HOME_RENDER_DIR"] {
        let preview = ArcadeView(frame:NSRect(x:0,y:0,width:284,height:254))
        preview.selection = .arena
        preview.podium = true
        preview.showingBets = true
        preview.rows = demo
        preview.footer = choices.footer
        for theme in 0...2 {
            preview.theme = Int32(theme)
            let image = NSImage(size:preview.bounds.size)
            image.lockFocusFlipped(true)
            preview.draw(preview.bounds)
            image.unlockFocus()
            let bitmap = NSBitmapImageRep(data:image.tiffRepresentation!)!
            try bitmap.representation(using:.png,properties:[:])!.write(
                to:URL(fileURLWithPath:dir).appendingPathComponent("bets-\(theme).png"))
        }
    }
    choices.tap?(NSPoint(x:76,y:22))
    precondition(choices.podium && !choices.showingBets)
    choices.tap?(NSPoint(x:228,y:22))
    precondition(!choices.podium)
    dock.dismiss()
    print("PASS: bet standings, first and last titles, tabs and return")
    prefs.showNestShortcut = false
    updateRail()
    precondition(!rail.keys.contains(.nest) && rail.keys.contains(.shop))
    press(.shop)
    dock.hide()
    anchor.orderOut(nil)
    print("PASS: nest and shop are independently accessible from the keyboard rail")
    var panel = NSApp.windows.first { $0.title == "小窝商店" }!
    func button(_ name:String, _ view:NSView?) -> NSButton? {
        guard let view else { return nil }
        if let b=view as? NSButton, b.title==name, b.isEnabled { return b }
        for v in view.subviews { if let b=button(name,v) { return b } }
        return nil
    }
    func shopShot(_ name:String) throws {
        RunLoop.main.run(until:Date().addingTimeInterval(0.25))
        guard let dir=ProcessInfo.processInfo.environment["HOME_RENDER_DIR"], let v=panel.contentView else { return }
        let bitmap = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
        v.cacheDisplay(in:v.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir).appendingPathComponent(name+".png"))
    }
    func confirm(_ name:String) {
        button(name,panel.contentView)!.performClick(nil)
        wait("确认购买") { button("确认购买",panel.attachedSheet?.contentView) != nil }
        button("确认购买",panel.attachedSheet?.contentView)!.performClick(nil)
        wait("关闭弹窗") { panel.attachedSheet == nil }
    }
    button("试摆",panel.contentView)!.performClick(nil)
    precondition(account.profile.balance == 32 && !furniture.visible(.yarn))
    button("设心愿",panel.contentView)!.performClick(nil)
    let settings = CatSettings.shared
    let oldTheme = settings.shortcutTheme
    defer { settings.shortcutTheme = oldTheme }
    for theme in 0...2 {
        settings.shortcutTheme = theme
        shop.refreshStyle()
        try shopShot("market-\(theme)")
        if let dir = ProcessInfo.processInfo.environment["HOME_RENDER_DIR"] {
            let preview = ArcadeView(frame:NSRect(x:0,y:0,width:284,height:286))
            preview.theme = Int32(theme)
            preview.selection = .nest
            preview.rows = [ArcadeRow("收起桌面小家","正在发呆",0) {}, ArcadeRow("窗口小家","钓鱼、捕鼠和探险",2) {}, ArcadeRow("布置家具","已摆放 5 件 · 管理摆放",7) {}]
            preview.footer = "选择小猫的活动空间"
            let rail = ArcadeView(frame:NSRect(x:0,y:0,width:42,height:260))
            rail.theme = Int32(theme)
            rail.selection = .nest
            rail.keys = [.mail,.arena,.visit,.nest,.shop,.tools]
            let image = NSImage(size:NSSize(width:366,height:314))
            image.lockFocusFlipped(true)
            NSColor(white:0.93,alpha:1).setFill()
            NSRect(x:0,y:0,width:366,height:314).fill()
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.translateBy(x:12,y:36)
            rail.draw(rail.bounds)
            ctx.translateBy(x:56,y:-22)
            preview.draw(preview.bounds)
            image.unlockFocus()
            let b = NSBitmapImageRep(data:image.tiffRepresentation!)!
            try b.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir).appendingPathComponent("nest-\(theme).png"))
        }
    }
    settings.shortcutTheme = oldTheme
    shop.refreshStyle()
    try shopShot("paw-shop")
    button("下一页 ›",panel.contentView)!.performClick(nil)
    try shopShot("market-more")
    button("‹ 上一页",panel.contentView)!.performClick(nil)
    button("购买",panel.contentView)!.performClick(nil)
    wait("购买预览") { button("取消",panel.attachedSheet?.contentView) != nil }
    if let dir = ProcessInfo.processInfo.environment["HOME_RENDER_DIR"], let v = panel.attachedSheet?.contentView {
        let bitmap = v.bitmapImageRepForCachingDisplay(in:v.bounds)!
        v.cacheDisplay(in:v.bounds,to:bitmap)
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir).appendingPathComponent("market-confirm.png"))
    }
    button("取消",panel.attachedSheet?.contentView)!.performClick(nil)
    wait("取消扣款") { panel.attachedSheet == nil }
    precondition(account.profile.balance == 32)
    shop.layout = nil
    shop.show(0)
    try shopShot("market-alone")
    shop.layout = { furniture }
    shop.show(0)
    precondition(account.profile.wallet.wish == "yarn")
    confirm("购买")
    wait("解锁毛线球") { account.profile.balance == 8 && account.profile.wallet.items.contains("yarn") }
    precondition(account.profile.wallet.wish == nil && furniture.visible(.yarn) && furniture.visibleCount == 5)
    furniture.setVisible([.yarn],false)
    precondition(furniture.unlocked(.yarn) && !furniture.visible(.yarn))
    button("小鱼干",panel.contentView)!.performClick(nil)
    try shopShot("paw-fish")
    confirm("8 币购买")
    wait("爪币换鱼干") { account.profile.balance == 0 && cloud.battle?.fish == 6 }
    shop.show(3)
    try shopShot("paw-history")
    account.interaction(.mouse(caught:true,discardOverflow:true))
    wait("捕鼠奖励") { account.profile.wallet.pending.isEmpty && account.profile.balance == 4 }
    button("手作",panel.contentView)!.performClick(nil)
    try shopShot("market-craft")
    confirm("3 币制作")
    wait("制作纸球") { account.profile.wallet.order == nil && account.profile.wallet.paperReady == true }
    precondition(account.profile.balance == 1 && account.profile.availableMaterial(.board) == 0)
    desktop.rest.tick()
    precondition(desktop.rest.phase == .playing && desktop.rest.activeToy?.paper == true)
    precondition(account.profile.wallet.paperReady == false)
    for _ in 0..<1200 {
        desktop.panel.pond.now += 1.0/60
        desktop.rest.tick()
        if desktop.rest.phase != .playing { break }
    }
    precondition(desktop.rest.paperToy == nil)
    shop.close()
    desktop.close()
    cloud.logout()
    print("PASS: AppKit → PHP → MariaDB guest-isolated shop, wish, furniture, 8:1 and ledger")

    // Earn a test balance through normal rules, keeping the online fixture untouched.
    let url = base.appendingPathComponent("growth")
    var p = HomeProfile()
    for day in 0..<121 {
        for action in [HomeProfile.Action.open,.care,.play,.tend,.mouse(caught:true,discardOverflow:true),
                       .stockPond(.deep,speciesRoll:0,tailRoll:70)] {
            p = try p.applying(action,now:Date().addingTimeInterval(Double(day-121)*86400))
        }
    }
    for item in HomeProfile.goods where item.key != "shelf" {
        p = try p.applying(.purchase(item.key),now:Date())
    }
    try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
    try JSONEncoder().encode(p).write(to:url.appendingPathComponent("home-v1.json"))
    let guest = try HomeStore(directory:url)
    let living = DesktopHomeController()
    living.panel = PondPanel(display:screen,store:guest)
    living.install(on:screen,menu:living.makeMenu())
    let layout = living.rest.layout!
    let studio = PawShop(guest,cloud:cloud)
    studio.layout = { layout }
    studio.show(4)
    panel = NSApp.windows.first { $0.title == "小窝商店" && $0.isVisible }!
    button("设心愿",panel.contentView)!.performClick(nil)
    precondition(guest.profile.wallet.wish == "up.tank")
    try shopShot("upgrades")
    confirm("120 币升级")
    precondition(guest.profile.wallet.wish == nil)
    precondition(guest.profile.tankCapacity == 5 && guest.profile.balance == p.balance-120)
    for part in HomeProfile.upgrades.dropFirst() { guest.interaction(.purchase(part.key)) }
    for zone in [HomeProfile.Zone.shallow,.night] {
        guest.interaction(.stockPond(zone,speciesRoll:1,tailRoll:50))
    }
    living.panel.pond.refreshTank()
    precondition(living.panel.pond.residents.count == 5)
    studio.show(5)
    button("设心愿",panel.contentView)!.performClick(nil)
    precondition(guest.profile.wallet.wish == "theme.cream")
    try shopShot("themes")
    button("试用",panel.contentView)!.performClick(nil)
    precondition(layout.previewTheme == "theme.cream" && guest.profile.style("bed") == nil)
    studio.show(4)
    precondition(layout.previewTheme == nil)
    studio.show(5)
    confirm("600 币购买")
    button("整套应用",panel.contentView)!.performClick(nil)
    precondition(guest.profile.style("tank") == "theme.night")
    try shopShot("night-theme")
    layout.celebrate(0)
    if !living.panel.pond.reduced { precondition(layout.victoryColor == 0xff4668) }
    button("关闭",panel.contentView)!.performClick(nil)
    precondition(guest.profile.wallet.mutedLights == true)
    guest.interaction(.purchase("theme.cream"))
    guest.interaction(.purchase("theme.forest"))
    for (i,id) in Furniture.allCases.enumerated() {
        guest.interaction(.style(HomeProfile.themes[i%3].key,base:id.rawValue))
    }
    for id in Furniture.allCases { precondition(guest.profile.upgraded(id.rawValue)) }
    // The raised platform must be reachable and both jumps must land on the same surfaces.
    for raised in [false,true] {
        var climb = TreeTrip(sleep:false,reduced:false,raised:raised)
        var reached = false
        for _ in 0..<1500 {
            climb.advance(1.0/60,reduced:false,tired:false)
            if climb.stage == .perch {
                reached = true
                precondition(climb.feet == (raised ? point(184,55) : TreeTrip.top))
            }
            if climb.done { break }
        }
        precondition(reached && climb.done && climb.feet == TreeTrip.floor)
    }
    let afterStyles = try HomeStore(directory:url)
    precondition(afterStyles.profile == guest.profile)
    precondition(layout.tank.view.hit(point(109,94)) && layout.box.view.hit(point(56,48)))
    if let dir = ProcessInfo.processInfo.environment["HOME_RENDER_DIR"] {
        let page = NSImage(size:NSSize(width:880,height:648))
        page.lockFocusFlipped(true)
        NSColor(white:0.94,alpha:1).setFill()
        NSRect(x:0,y:0,width:880,height:648).fill()
        for (i,id) in Furniture.allCases.enumerated() {
            let view = layout.panel(id)!.contentView!
            let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:rep)
            let image = NSImage(size:view.bounds.size)
            image.addRepresentation(rep)
            let r = layout.artworkBounds(id)
            let scale = min(180/r.width,152/r.height)
            let center = NSPoint(x:110+(i%4)*220,y:92+(i/4)*216)
            let dst = NSRect(x:center.x-r.midX*scale,y:center.y-r.midY*scale,
                             width:view.bounds.width*scale,height:view.bounds.height*scale)
            image.draw(in:dst,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            let title = id.title as NSString
            let attrs: [NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:14,weight:.medium),.foregroundColor:NSColor.black]
            title.draw(at:NSPoint(x:center.x-title.size(withAttributes:attrs).width/2,y:center.y+91),withAttributes:attrs)
        }
        page.unlockFocus()
        let bitmap = NSBitmapImageRep(data:page.tiffRepresentation!)!
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:dir).appendingPathComponent("furniture-set.png"))
    }
    studio.show(6)
    button("拍照",panel.contentView)!.performClick(nil)
    wait("拍照") { button("冲印 12 币",panel.contentView) != nil }
    confirm("冲印 12 币")
    let photo = guest.profile.photos.first!
    precondition(photo.framed)
    button("桌面展示",panel.contentView)!.performClick(nil)
    studio.show(6)
    try shopShot("photos")
    if let dir = ProcessInfo.processInfo.environment["HOME_RENDER_DIR"] {
        try Data(contentsOf:guest.photoURL(photo.id)!).write(to:URL(fileURLWithPath:dir).appendingPathComponent("home-photo.png"))
    }
    let loaded = try HomeStore(directory:url)
    precondition(loaded.profile.photos.first == photo)
    studio.show(7)
    button("换鱼料",panel.contentView)!.performClick(nil)
    confirm("4 币制作")
    precondition(guest.profile.wallet.bubblesUntil! > Date().addingTimeInterval(1790))
    let earlier = Date().addingTimeInterval(-700)
    try guest.apply(.depart(.grass),revision:guest.profile.revision,now:earlier)
    guest.interaction(.returnFromTrip(guest.profile.trip!.id,discardOverflow:false))
    layout.setVisible([.garden],true)
    studio.show(7)
    confirm("6 币制作")
    living.rest.tick()
    precondition(living.rest.garden?.rareVisitor == true && guest.profile.wallet.bouquetReady == false)
    guest.interaction(.purchase("shelf"))
    studio.show(6)
    for _ in 0..<2 {
        button("拍照",panel.contentView)!.performClick(nil)
        wait("相册刷新") { button("冲印 12 币",panel.contentView) != nil }
        confirm("冲印 12 币")
        button("桌面展示",panel.contentView)!.performClick(nil)
    }
    let rack = NSApp.windows.first { $0.title == "奖杯架" && $0.isVisible }
    precondition((rack?.contentView as? NSStackView)?.arrangedSubviews.count == 3)
    precondition(guest.profile.photos.filter { $0.framed }.count == 3)
    var tunnel = TunnelTrip(direction:1,reduced:false)
    tunnel.upgraded = true
    var peeks = 0, visible = false
    for _ in 0..<600 {
        tunnel.step(1.0/60)
        if tunnel.inWindow && !visible { peeks += 1 }
        visible = tunnel.inWindow
    }
    precondition(peeks == 2)
    print("PASS: AppKit paper chase, bubbles, special butterfly, two tunnel peeks and printed photo")
    studio.close()
    living.close()
    print("PASS: all upgrades, five fish, theme preview, purchase, mixing and result light controls")
}
