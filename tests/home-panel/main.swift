import AppKit

// Exercise the native panel and actual actions without starting desktop services or networking.
_ = NSApplication.shared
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
try window.present()
try snapshot("initial")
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
precondition(store.profile.miceCaught == 1 && store.profile.balance == 8)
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
precondition(store.profile.species.count == 3 && store.profile.balance == 18)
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
    saved.profile.balance == 18 && saved.profile.residents.count == 3 && saved.profile.placed.contains(.cushion))
again.close()
print("Home panel passed: one-click fishing, escape, retry, tank, furniture, mouse, crafting, trip, ledger, reopen")
