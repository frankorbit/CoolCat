import AppKit
import SwiftUI
import ArcadeArt

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
let output = URL(fileURLWithPath:CommandLine.arguments[1])
let base = URL(string:CommandLine.arguments[2])!
precondition(base.host == "127.0.0.1")
let cloud = CloudVisitClient(baseURL:base,persists:false)
func wait(_ what:String, _ condition:() -> Bool) {
    let end = Date().addingTimeInterval(12)
    while !condition() && Date() < end { RunLoop.main.run(until:Date().addingTimeInterval(0.03)) }
    precondition(condition(),what + " " + cloud.status)
}
func save(_ view:NSView, _ name:String) {
    view.layoutSubtreeIfNeeded()
    view.displayIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
    view.cacheDisplay(in:view.bounds,to:rep)
    try! rep.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(name+".png"))
}
func capture(_ view:NSView, _ name:String, _ width:CGFloat,_ height:CGFloat) {
    let window = NSWindow(contentRect:NSRect(x:-3200,y:-3200,width:width,height:height),
                          styleMask:.borderless,backing:.buffered,defer:false)
    window.contentView = view
    window.orderFrontRegardless()
    RunLoop.main.run(until: Date().addingTimeInterval(0.15))
    save(view,name)
    window.orderOut(nil)
}
for x in [-1440,0,1440] {
    let area = NSRect(x:x,y:34,width:1440,height:820)
    for left in [true,false] {
        for y in [0,140,810] {
            let base = NSRect(x:x+(left ? 0 : 1156),y:y,width:284,height:0)
            let frame = ArcadeCardPanel.placement(anchor:base,left:left,area:area)
            precondition(area.contains(frame) && frame.size == ArcadeCardPanel.size)
        }
    }
}
let keys: [ArcadeKey] = [.visit,.nest,.shop,.breaker]
for theme in 0...2 {
    for mask in 0..<16 {
        let selected = keys.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element)
        for ticket in [nil,"每天一张 · 1 条小鱼干"] {
            let quick = QuickMenu(keys:selected,balance:"128 条",ticket:ticket,focus:true)
            let menu = ArcadeView(frame:NSRect(x:0,y:0,width:284,height:quick.height))
            menu.theme = Int32(theme)
            menu.quick = quick
            menu.selection = .tools
            for (i,tile) in quick.tiles.enumerated() {
                precondition(menu.bounds.contains(tile.rect))
                precondition(menu.hit(NSPoint(x:tile.rect.midX,y:tile.rect.midY)) == i)
                for old in quick.tiles.prefix(i) { precondition(!tile.rect.intersects(old.rect)) }
            }
            if mask == 15 && ticket != nil { capture(menu,"quick\(theme)",284,quick.height) }
        }
    }
    let rail = ArcadeView()
    rail.keys = [.mail,.arena,.tools]
    rail.badges = [2,1,0,0,0,0,0]
    rail.theme = Int32(theme)
    capture(rail,"rail\(theme)",42,128)
}
var mail = VisitMailbox()
for i in 1...11 { mail.receive(from:"猫",text:String(i),at:Date()) }
precondition(mail.unread==10)
mail.markRead(mail.letters[5])
mail.markRead(mail.letters[5])
precondition(mail.unread==9 && mail.isUnread(mail.letters[4]))
let model = LotteryController(cloud)
UserDefaults.standard.removeObject(forKey:"CoolCat.Lottery.notified.1")
var notices = 0
model.notice = { _ in notices += 1 }
cloud.onPawLogout = { model.reset() }
cloud.battleCard = { (CatProfile(name:"猫",breed:"tabby",coat:"",eye:"",petID:nil,accessory:""),false) }
cloud.onBattle = { model.sync($0) }
cloud.configure(enabled:false,peerID:"device-alice",name:"猫",door:.open)
cloud.login(username:"alice",password:"local-test-password") { precondition($0) }
wait("login") { model.state != nil }
precondition(model.fish == 5)
for s in ["","1","00"," 01","1234","-01","００７","12a","123\n"] {
    model.draft = s
    precondition(!model.canBuy)
}
for s in ["000","999","007"] { model.draft = s; precondition(model.canBuy) }
func ticket(_ name:String) {
    capture(NSHostingView(rootView:LotteryView(model:model,cloud:cloud)),name,356,456)
}
model.draft = ""
ticket("blank")
model.draft = "007"
ticket("choose")
model.buy()
precondition(model.busy && !model.canBuy)
model.buy()
wait("purchase") { model.state?.ticket == "007" && !model.busy }
precondition(model.fish == 4 && !model.canBuy)
ticket("receipt")
var purchased = cloud.battle!
// The disposable DB fixture moves the ticket to yesterday to avoid changing the clock.
purchased.lottery = FishLottery(day:model.state!.day-1,unread:0,sales:true,more:false,
                                ticket:model.state!.ticket,previous:nil,letters:[])
try! String(model.state!.day).write(to:output.appendingPathComponent("sale"),atomically:true,encoding:.utf8)
wait("rollover") { FileManager.default.fileExists(atPath:output.appendingPathComponent("rollover").path) }
cloud.refresh()
wait("award") { model.state?.unread == 1 }
let drawn = cloud.battle!
let result = model.letters[0]
precondition(result.draw=="070" && result.number=="007" && result.hits==1 && result.prize==2 && model.fish==7 && notices==1)
let visits = VisitCompanion(network:VisitNetwork(cloud:cloud))
let arena = RankedArena(visits:visits)
var pane: SettingsPane?
let dock = ArcadeDock(visits:visits,ranked:arena,settings:{ pane=$0 },enableVisits:{})
let home = NSPanel(contentRect:NSRect(x:80,y:90,width:280,height:210),styleMask:.borderless,backing:.buffered,defer:false)
home.alphaValue = 0.01
home.orderFrontRegardless()
dock.lottery.sync(cloud.battle!)
var clock = CACurrentMediaTime()
func update() {
    clock += 0.5
    dock.update(home:home,now:clock)
}
func shown(_ key:ArcadeKey) -> ArcadeView {
    update()
    return NSApp.windows.filter(\.isVisible).compactMap { $0.contentView as? ArcadeView }
        .first { $0.keys.isEmpty && $0.selection == key }!
}
update()
let rail = NSApp.windows.compactMap { $0.contentView as? ArcadeView }.first { $0.window?.isVisible == true && !$0.keys.isEmpty }!
precondition(rail.keys == [.mail,.arena,.tools])
rail.tap?(NSPoint(x:20,y:104))
let popup = shown(.tools)
precondition(popup.quick?.tiles.first?.action == .lottery)
func tap(_ action:QuickMenu.Action) {
    let r = popup.quick!.tiles.first { $0.action==action }!.rect
    popup.tap?(NSPoint(x:r.midX,y:r.midY))
    update()
}
var focus = 0
dock.toggleFocus = { focus += 1 }
tap(.focus)
precondition(focus==1 && popup.selection == .tools)
tap(.open(.visit))
precondition(popup.selection == .visit)
popup.tap?(NSPoint(x:220,y:20))
update()
tap(.settings)
precondition(pane == .shortcuts && !popup.window!.isVisible)
dock.openTools()
update()
tap(.lottery)
precondition(!popup.window!.isVisible)
let lottoWindow = NSApp.windows.first { $0.title == "鱼干彩票" && $0.isVisible }!
precondition(lottoWindow.canBecomeKey && !lottoWindow.styleMask.contains(.titled))
precondition(lottoWindow.standardWindowButton(.closeButton) == nil)
precondition(abs(lottoWindow.frame.minX-popup.window!.frame.minX)<2)
precondition(abs(lottoWindow.frame.minY-popup.window!.frame.minY)<2)
print("PASS · ticket anchored to menu",lottoWindow.frame,popup.window!.frame)
dock.lottery.draft = "123"
dock.lottery.goBack()
update()
precondition(popup.selection == .tools && dock.lottery.draft == "123")
rail.tap?(NSPoint(x:20,y:56))
save(shown(.arena),"arena")
popup.tap?(NSPoint(x:205,y:20))
update()
precondition(popup.podium)
precondition(popup.rows.first?.name.contains("周冠军奖章") == true)
popup.tap?(NSPoint(x:235,y:72))
update()
precondition(arena.card.isVisible && arena.card.title == "周冠军奖章")
precondition(arena.card.standardWindowButton(.closeButton) == nil)
precondition(abs(arena.card.frame.minX-popup.window!.frame.minX)<2)
save(arena.card.contentView!,"medals-empty")
arena.card.returnToMenu()
update()
precondition(popup.podium && popup.window!.isVisible)
popup.tap?(NSPoint(x:150,y:20))
popup.tap?(NSPoint(x:205,y:20))
update()
precondition(!popup.podium)
popup.tap?(NSPoint(x:60,y:popup.bounds.height-20))
update()
precondition(popup.challengeList)
rail.tap?(NSPoint(x:20,y:17))
save(shown(.mail),"mail")
precondition(rail.badges[0] == 1 && popup.rows.count == 1)
popup.tap?(NSPoint(x:235,y:72))
precondition(dock.lottery.letter?.draw=="070")
wait("open mail") { dock.lottery.state?.unread==0 }
dock.lottery.goBack()
update()
precondition(popup.selection == .mail && rail.badges[0] == 0)
CatSettings.shared.fullClickThrough = true
update()
precondition(rail.window!.ignoresMouseEvents && !popup.window!.isVisible)
CatSettings.shared.fullClickThrough = false
dock.hide()
home.orderOut(nil)
print("PASS · dock buttons, focus, visit/back, settings, ticket window, draft, arena tabs, inbox, read badge, click-through")

// Keep a receipt open across two authentic server snapshots, including the midnight draw.
let live = LotteryController(cloud)
live.sync(purchased)
live.show(in:arena.card) {}
live.sync(drawn)
precondition(live.letter?.draw == "070" && live.letter?.prize == 2 && live.fish == 7)
wait("automatic reveal") { !live.busy }
precondition(live.letter?.number == "007" && live.fish == 7)
arena.card.dismiss()
model.open(result)
wait("read") { model.state?.unread==0 }
let drawView = NSHostingView(rootView:LotteryView(model:model,cloud:cloud))
let drawWindow = NSWindow(contentRect:NSRect(x:-3200,y:-3200,width:356,height:456),styleMask:.borderless,backing:.buffered,defer:false)
drawWindow.contentView = drawView
drawWindow.orderFrontRegardless()
let start = CACurrentMediaTime()
let preview = ProcessInfo.processInfo.environment["CC_DRAW_PREVIEW"] != nil
var captures = [(Int,NSBitmapImageRep)]()
for i in 0...108 {
    let next = start + Double(i)/24
    // Always service AppKit even if offscreen capture misses a presentation deadline.
    RunLoop.main.run(until:Date(timeIntervalSinceNow:0.003))
    while CACurrentMediaTime() < next {
        RunLoop.main.run(until:Date(timeIntervalSinceNow:min(0.01,max(0,next-CACurrentMediaTime()))))
    }
    if preview || [12,35,50,65,108].contains(i) {
        drawView.displayIfNeeded()
        let rep = drawView.bitmapImageRepForCachingDisplay(in:drawView.bounds)!
        drawView.cacheDisplay(in:drawView.bounds,to:rep)
        captures.append((i,rep))
    }
}
print("Draw sequence duration", CACurrentMediaTime()-start)
drawWindow.orderOut(nil)
for (i,rep) in captures {
    try! rep.representation(using:.png,properties:[:])!.write(to:output.appendingPathComponent(String(format:"draw-%03d.png",i)))
}
captures.removeAll()
model.letter = .init(day:result.day,hits:0,prize:0,seen:1,number:"123",draw:"070")
capture(NSHostingView(rootView:DrawFrame(letter:model.letter!,time:4,control:{})),"no-prize",324,242)
model.letter = nil
model.history = true
ticket("history")
precondition(model.fish==7 && notices==1)
cloud.logout()
wait("logout") { model.state==nil }
precondition(model.draft.isEmpty && model.letters.isEmpty && !model.canBuy)
print("PASS · 96 themed menu layouts, friend mail, native login, input, purchase, double click, rollover, result, read, logout")
