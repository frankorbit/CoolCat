import AppKit

// The two dependencies below supply constants without loading real account settings.
enum VisitLetter { static let imageOnlyText = "🖼 给你带了一张图" }
struct CatSettings {
  static let shared = CatSettings()
  let fullScreenOverlay = false
}
let scale = 2
func cacheVisitView(_ view: NSView, to url: URL) throws {
  let size = view.bounds.size
  guard
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
      pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
      bitsPerPixel: 0)
  else { throw NSError(domain: "golden", code: 6) }
  rep.size = size
  view.cacheDisplay(in: view.bounds, to: rep)
  guard let png = rep.representation(using: .png, properties: [:]) else {
    throw NSError(domain: "golden", code: 7)
  }
  try png.write(to: url)
}
let app = NSApplication.shared
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let panel = VisitBubbleWindow()
let note = VisitBubbleContent(
  header: "⚠️ 你家猫在「我是一只狗」家", text: "🪢 被拴起来了，要拴 10 分钟（菜单栏上有倒计时）\n🐟 吃了一条小鱼干", showReplyButton: false,
  showDismissButton: true, isTripReport: true)
let small = VisitBubbleContent(
  header: nil, text: "喵～今天也要加油哦", showReplyButton: false, showDismissButton: true)
let large = VisitBubbleContent(
  header: "「阿橘」带话", text: "看我拍的晚霞", showReplyButton: true, showDismissButton: true,
  image: PaperArt.asset("insert"))
let challenge = VisitBubbleContent(
  header: "🥊 「阿橘」（⚔️ 120 ⚡ 50）向你家猫下战书！",
  text: "八角笼里见：你家猫 ⚔️ 100 ⚡ 25，胜率 40%，赢 +5 / 输 -5。不想打就点叉",
  showReplyButton: true, showDismissButton: true, replyTitle: "应战", isChallenge: true)
for (i, c) in [note, small, large, challenge].enumerated() {
  panel.update(content: c)
  let v = panel.contentView!
  print(i, v.bounds)
  for n in (i == 0 ? Array(0...70) : [0, 12, 19, 26, 34, 42, 56]) {
    panel.setOpenProgress(CGFloat(n - 10) / 40)
    try cacheVisitView(v, to: out.appendingPathComponent(String(format: "scene%d-%03d.png", i, n)))
  }
}
let long = VisitBubbleContent(
  header: "🤕 从「名字非常非常长的橘猫要回家了」家回来了",
  text: "🥊 打架打输了：鼻青脸肿、尾巴打了个结\n👊 挨了 2 拳\n😈 被揪了 2 次尾巴\n🪢 被拴起来了，要拴 10 分钟（菜单栏上有倒计时）\n🐟 吃了一条小鱼干",
  showReplyButton: false, showDismissButton: true, isTripReport: true)
let shortHeight = PaperLetter(note, imageSize: nil, replyWidth: 0)!.size.height
panel.update(content: long)
precondition(panel.contentView!.bounds.height > shortHeight)
panel.setOpenProgress(1)
try cacheVisitView(panel.contentView!, to: out.appendingPathComponent("long.png"))
let probe = NSImage(size: NSSize(width: 600, height: 120))
probe.lockFocusFlipped(true)
NSColor.white.setFill()
NSRect(x: 0, y: 0, width: 600, height: 120).fill()
for (index, line) in ["⚔️ 235 ⚡ 32  🐱 测试  🎯 开启了专注模式  ⏳ 正在下载更新", "😮‍💨 「我是猫猫」累趴了，打不动  ☕  ☀️  🕶️  🪢  🎲  🐟"]
  .enumerated()
{
  let a = PaperArt.attributed(
    string: line,
    attributes: [.font: NSFont.systemFont(ofSize: 18), .foregroundColor: NSColor.black])
  a.draw(at: CGPoint(x: 10, y: 15 + index * 45))
}
probe.unlockFocus()
try NSBitmapImageRep(data: probe.tiffRepresentation!)!.representation(using: .png, properties: [:])!
  .write(to: out.appendingPathComponent("labels.png"))
let icons =
  "🥊🐟🪢⚡🦾🏠💌🤕🔔👊⚔🚨😈🚪💬🎯🐾🍅🏆🙈🌙🎄🎧💧🎰🖼🐱☕💞⚠🎙🩹🔑😮💨😼📜🧣🎀🕶💢✉😾✨💸🗑👋🤖♥👀🪟🔒☀🪫🤫😖🐼👂🩼😿😋👟🎉🪶🎁📷🙋💤🚫💃✌🔋📶🙀🔌🍜👌🟢🆕📒☮🍬💝📸👑♪♫♬♩✦✧✢✳✶✻🎲✓⚙⚛⭐⏱⏳😮‍💨⌨🎨👆📹"
let canvas = NSImage(size: CGSize(width: 720, height: 540))
canvas.lockFocusFlipped(true)
NSColor(srgbRed: 1, green: 0.97, blue: 0.925, alpha: 1).setFill()
NSRect(x: 0, y: 0, width: 720, height: 540).fill()
for (i, ch) in icons.enumerated() {
  guard let image = PaperArt.icon(ch) else { fatalError("missing art for \(ch)") }
  PaperArt.draw(
    image, in: CGRect(x: 10 + 60 * (i % 12), y: 10 + 60 * (i / 12), width: 40, height: 40))
}
canvas.unlockFocus()
try NSBitmapImageRep(data: canvas.tiffRepresentation!)!.representation(
  using: .png, properties: [:])!.write(to: out.appendingPathComponent("all-icons.png"))
precondition(icons.count == 107 && Set(icons).count == icons.count)
let menu = NSMenu()
menu.addItem(withTitle: "　💌 传话", action: nil, keyEquivalent: "")
menu.addItem(withTitle: "🖼 　12:55「阿橘」：🐟　看图", action: nil, keyEquivalent: "")
let visits = NSMenu()
let door = visits.addItem(withTitle: "🏠 开门（欢迎串门）", action: nil, keyEquivalent: "")
door.state = .on
let combat = visits.addItem(withTitle: "⚔️ 战斗力 97/100 · ⚡ 体力 100/100", action: nil, keyEquivalent: "")
let visitItem = NSMenuItem(title: "🏠 串门", action: nil, keyEquivalent: "")
visitItem.submenu = visits
menu.insertItem(visitItem, at: 1)
PaperArt.decorate(menu)
precondition(door.state == .on && door.title == "开门（欢迎串门）")
precondition(combat.attributedTitle?.containsAttachments == true)
for item in menu.items + visits.items {
  precondition(item.image != nil)
  #if compiler(>=6.4)
  if #available(macOS 27.0, *) {
    precondition(item.preferredImageVisibility == .visible)
  }
  #endif
}
precondition(menu.items.last?.image != nil && menu.items.last?.title.contains("🐟") == true)
precondition(menu.items.first?.image != nil && menu.items.first?.title == "传话")
let sheet = PaperLetter(
  large,
  imageSize: VisitLetterImage.fittedSize(large.image!.size, in: CGSize(width: 204, height: 150)),
  replyWidth: 44)!
var calls = [0, 0, 0]
panel.onReply = { calls[0] += 1 }
panel.onDismiss = { calls[1] += 1 }
panel.onImageClick = { calls[2] += 1 }
panel.update(content: large)
let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
for progress: CGFloat in [0.4, 1] {
  panel.setOpenProgress(progress)
  for r in [sheet.reply!, sheet.dismiss!, sheet.image!] {
    let pt = panel.contentView!.convert(CGPoint(x: r.midX, y: r.midY), to: nil)
    let event = NSEvent.mouseEvent(
      with: .leftMouseUp, location: pt, modifierFlags: [], timestamp: 0,
      windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)!
    panel.contentView!.mouseUp(with: event)
  }
  let expected = (progress == 1 ? 1 : 0) + (reduced ? 1 : 0)
  precondition(calls == [expected, expected, expected])
}
print("OK", icons.count, "artworks, menu, opening, reply, dismiss, image")
