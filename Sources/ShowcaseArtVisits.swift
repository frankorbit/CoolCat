import AppKit
import CoreGraphics

// MARK: - Visits Showcase

/// README 配图：串门（客人猫跳进来打招呼、跟着一起举牌）、带话（写一句 → 整屏大信纸）。
/// 客人猫用 App 里的 RoamView 真画，名字牌、特效和实际一致；逗客人猫和猫咪阵容在 ShowcaseArtPranks
extension ShowcaseArt {
    struct VisitPanel {
        var rect: CGRect
        var title: String
        var subtitle: String
        var colors: (NSColor, NSColor)
    }

    /// 圆角渐变面板 + 标题 + 说明 + 地面线（和其他配图同一套样式）；深色面板（终端）用浅色字、不画地面线
    static func drawVisitPanels(_ panels: [VisitPanel], in ctx: CGContext) {
        for panel in panels {
            fillGradient(panel.rect, radius: 18, colors: panel.colors, in: ctx)
            let dark = (panel.colors.0.usingColorSpace(.deviceRGB)?.brightnessComponent ?? 1) < 0.4
            text(panel.title, at: CGPoint(x: panel.rect.minX + 22, y: panel.rect.minY + 18), size: 20,
                 weight: .heavy, color: dark ? .white : rgb(0x1D1D24), in: ctx)
            text(panel.subtitle, at: CGPoint(x: panel.rect.minX + 22, y: panel.rect.minY + 50), size: 13,
                 weight: .regular, color: dark ? rgb(0xB4B8C4) : rgb(0x6B6E78), in: ctx,
                 maxWidth: panel.rect.width - 44)
            guard !dark else { continue }
            let floorY = panel.rect.maxY - 30
            ctx.setStrokeColor(NSColor(calibratedWhite: 0, alpha: 0.12).cgColor)
            ctx.setLineWidth(1.5)
            ctx.move(to: CGPoint(x: panel.rect.minX + 18, y: floorY))
            ctx.addLine(to: CGPoint(x: panel.rect.maxX - 18, y: floorY))
            ctx.strokePath()
        }
    }

    /// 1280×460 的浅色画布
    static func beginCanvas() -> CGContext? {
        let width: CGFloat = 1280, height: CGFloat = 460
        guard let ctx = makeContext(width: width, height: height) else { return nil }
        CatSettings.shared.accessory = .none
        ctx.setFillColor(rgb(0xFAFAFC).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx
    }

    // MARK: Guest Cats

    /// 来串门的「阿橘」：大橘、琥珀眼、围巾
    static var guestProfile: CatProfile {
        let pet = PetLibrary.shared.pet(id: "orange-tabby")
        return CatProfile(name: "阿橘", breed: pet?.name ?? "大橘",
                          coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                          eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id,
                          accessory: CatAccessory.scarf.rawValue)
    }

    /// 自家猫：暹罗
    static func useHostSiamese() {
        PetLibrary.shared.select(nil)
        CatSettings.shared.coatTheme = .siamese
        CatSettings.shared.eyeTheme = .siameseBlue
        CatSettings.shared.accessory = .none
    }

    /// 客人猫这一下怎么画：名字牌、「点击逗它」高亮、互动特效
    struct GuestLook {
        var tag: String?
        var hint = false
        var effects: [VisitorEffect] = []
        /// 画成哪只猫（nil = 来串门的阿橘）
        var profile: CatProfile?
    }

    /// 用 App 里画客人猫的那个 RoamView 离屏画一只，再按脚底对齐贴进配图
    static func drawGuest(_ pose: CatRenderer.WalkerPose, feet: CGPoint, scale artScale: CGFloat,
                          look: GuestLook, in ctx: CGContext) {
        let side = CatRenderer.walkerCanvas.width
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side * 2), pixelsHigh: Int(side * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = NSSize(width: side, height: side)
        let view = RoamView(frame: NSRect(x: 0, y: 0, width: side, height: side))
        view.visitor = look.profile ?? guestProfile
        view.nameTag = look.tag
        view.clickHint = look.hint
        view.effects = look.effects
        view.pose = pose
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage else { return }
        let anchor = CatRenderer.walkerFeet
        let rect = CGRect(x: feet.x - anchor.x * artScale, y: feet.y - anchor.y * artScale,
                          width: side * artScale, height: side * artScale)
        // 配图的画布是 y 朝下翻过来的：贴位图要再翻一次
        ctx.saveGState()
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }

    /// 气泡提示（和小猫头顶冒的那种一样：深色圆角条、白字）
    private static func drawNotice(_ string: String, center: CGPoint, in ctx: CGContext) {
        let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let width = NSAttributedString(string: string, attributes: [.font: font]).size().width + 26
        let rect = CGRect(x: center.x - width / 2, y: center.y - 14, width: width, height: 28)
        ctx.saveGState()
        let shadow = NSColor(calibratedWhite: 0, alpha: 0.18).cgColor
        ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: shadow)
        ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.setFillColor(NSColor(calibratedWhite: 0.12, alpha: 0.88).cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        text(string, at: CGPoint(x: rect.minX + 13, y: rect.minY + 5), size: 13, weight: .semibold, color: .white,
             in: ctx)
    }

    static func walkerPose(_ pose: RoamPose, facing: CGFloat, time: CGFloat = 0.5, phase: CGFloat = 0,
                           signLines: [String] = [], trinket: Trinket? = nil) -> CatRenderer.WalkerPose {
        var walker = CatRenderer.WalkerPose(pose: pose, phase: phase, facing: facing, air: 0, time: time,
                                            blink: false)
        walker.signLines = signLines
        walker.trinket = trinket
        walker.moveBlend = pose == .walk || pose == .run ? 1 : 0
        walker.runBlend = pose == .run ? 1 : 0
        return walker
    }

    // MARK: Visit

    /// 串门配图：左边同事的猫从屏幕边跳进来、跑去跟你的猫打招呼；右边 agent 等你批准时，客人猫站在旁边一起举牌
    static func renderVisit(english: Bool) -> CGImage? {
        guard let ctx = beginCanvas() else { return nil }
        let panels = [
            VisitPanel(rect: CGRect(x: 40, y: 40, width: 590, height: 380),
                       title: english ? "A colleague's cat drops by" : "同事的猫跳进来串门",
                       subtitle: english ? "Same LAN, no setup, no approvals: it hops in with its name on top"
                        : "同一个局域网、不用设置、不用谁点同意：从屏幕边跳进来，头上顶着名字，先跑来打招呼",
                       colors: (rgb(0xFFF4E3), rgb(0xFFE9EF))),
            VisitPanel(rect: CGRect(x: 650, y: 40, width: 590, height: 380),
                       title: english ? "…and joins in" : "还会跟着一起忙",
                       subtitle: english
                        ? "Agent waiting? It nags along with your cat, and sits with you through a pomodoro"
                        : "agent 等你批准时站在旁边一起举牌催你；开番茄钟就挨着陪你，放歌也跟着摇",
                       colors: (rgb(0xE8F1FF), rgb(0xEFFBF1)))
        ]
        drawVisitPanels(panels, in: ctx)
        drawGreeting(in: panels[0].rect, english: english, ctx: ctx)
        drawJoinIn(in: panels[1].rect, english: english, ctx: ctx)
        PetLibrary.shared.select(nil)
        return ctx.makeImage()
    }

    /// 自家猫坐着，客人猫刚跳进来跑过去（身后几道速度线），头顶冒「来串门啦」
    private static func drawGreeting(in panel: CGRect, english: Bool, ctx: CGContext) {
        let floorY = panel.maxY - 30
        useHostSiamese()
        drawWalker(walkerPose(.sit, facing: 1, time: 0.3), feet: CGPoint(x: panel.minX + 190, y: floorY), k: 0.9,
                   alpha: 1, in: ctx)
        drawGuest(walkerPose(.run, facing: -1, time: 0.6, phase: 1.2), feet: CGPoint(x: panel.minX + 400, y: floorY),
                  scale: 0.9, look: GuestLook(tag: "阿橘"), in: ctx)
        ctx.setStrokeColor(NSColor(calibratedWhite: 0, alpha: 0.12).cgColor)
        ctx.setLineWidth(3)
        ctx.setLineCap(.round)
        for (index, lineY) in [floorY - 60, floorY - 40, floorY - 20].enumerated() {
            let startX = panel.minX + 500 + CGFloat(index) * 12
            ctx.move(to: CGPoint(x: startX, y: lineY))
            ctx.addLine(to: CGPoint(x: startX + 46, y: lineY))
        }
        ctx.strokePath()
        drawNotice(english ? "👋 「阿橘」is here to visit" : "👋 「阿橘」来串门啦",
                   center: CGPoint(x: panel.minX + 190, y: floorY - 196), in: ctx)
    }

    /// 窗口顶上：自家猫举「Claude Code 等你批准」，客人猫站在旁边举「快去看看！」
    private static func drawJoinIn(in panel: CGRect, english: Bool, ctx: CGContext) {
        let window = CGRect(x: panel.minX + 50, y: panel.maxY - 140, width: 490, height: 110)
        drawFakeWindow(window, title: english ? "Browser" : "浏览器", in: ctx)
        useHostSiamese()
        let approval = english ? "Claude Code needs approval" : "Claude Code 等你批准"
        drawWalker(walkerPose(.sign, facing: 1, time: 0.4, signLines: [approval, "CoolCat"]),
                   feet: CGPoint(x: window.minX + 150, y: window.minY), k: 0.9, alpha: 1, in: ctx)
        let nag = english ? ["Go take a look!", "阿橘 nags too"] : ["快去看看！", "阿橘 一起催你"]
        drawGuest(walkerPose(.sign, facing: -1, time: 1.2, signLines: nag),
                  feet: CGPoint(x: window.minX + 340, y: window.minY), scale: 0.9, look: GuestLook(), in: ctx)
    }

    // MARK: Note

    /// 带话配图：左边写一句话（常用带话一点就填）叼着信出门；右边同事屏幕铺开整屏大信纸，送信的猫坐在信纸前
    static func renderNote(english: Bool) -> CGImage? {
        guard let ctx = beginCanvas() else { return nil }
        let panels = [
            VisitPanel(rect: CGRect(x: 40, y: 40, width: 440, height: 380),
                       title: english ? "Write a line" : "写一句话，叼着信出门",
                       subtitle: english ? "Type up to \(VisitLetter.maxLength) characters or tap a saved phrase"
                           : "最多 \(VisitLetter.maxLength) 个字，常用带话点一下就填好",
                       colors: (rgb(0xFFF6E0), rgb(0xFFEDE3))),
            VisitPanel(rect: CGRect(x: 500, y: 40, width: 740, height: 380),
                       title: english ? "It fills their whole screen" : "同事那边整块屏幕铺开一张大信纸",
                       subtitle: english
                        ? "Click or keep typing to mark it read, or reply and the cat carries your answer back"
                        : "点一下或接着打字就算看到了；点「回话」写一句，猫叼着回话回去",
                       colors: (rgb(0xEDEBFF), rgb(0xFFE9F1)))
        ]
        drawVisitPanels(panels, in: ctx)
        drawComposeMock(in: panels[0].rect, english: english, ctx: ctx)
        let right = panels[1].rect
        drawNoteScreen(CGRect(x: right.minX + 40, y: right.minY + 92, width: right.width - 80, height: 248),
                       english: english, in: ctx)
        return ctx.makeImage()
    }

    /// 写带话的小输入框（照着 VisitComposePanel 的样子画）+ 叼着信封出门的自家猫
    private static func drawComposeMock(in panel: CGRect, english: Bool, ctx: CGContext) {
        let card = CGRect(x: panel.minX + 28, y: panel.minY + 92, width: panel.width - 56, height: 170)
        ctx.saveGState()
        let shadow = NSColor(calibratedWhite: 0, alpha: 0.14).cgColor
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 18, color: shadow)
        ctx.addPath(CGPath(roundedRect: card, cornerWidth: 14, cornerHeight: 14, transform: nil))
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillPath()
        ctx.restoreGState()
        text(english ? "Note for 「Mochi」" : "给「煤球」带话", at: CGPoint(x: card.minX + 16, y: card.minY + 12),
             size: 14, weight: .bold, color: rgb(0x1D1D24), in: ctx)
        let field = CGRect(x: card.minX + 16, y: card.minY + 40, width: card.width - 32, height: 30)
        ctx.addPath(CGPath(roundedRect: field, cornerWidth: 7, cornerHeight: 7, transform: nil))
        ctx.setStrokeColor(rgb(0x4A90E2).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokePath()
        text(english ? "Lunch together? New noodle place downstairs" : "中午一起吃饭吗？楼下新开了家面馆",
             at: CGPoint(x: field.minX + 9, y: field.minY + 6), size: 12.5, weight: .regular,
             color: rgb(0x1D1D24), in: ctx)
        drawPhraseChips(english ? ["Slacking time~", "Drink some water 💧", "Lunch?"]
                                : ["来摸鱼啦～", "喝口水歇会儿 💧", "午饭吃啥？"],
                        origin: CGPoint(x: card.minX + 16, y: card.minY + 82), in: ctx)
        let send = CGRect(x: card.maxX - 112, y: card.maxY - 44, width: 96, height: 28)
        ctx.addPath(CGPath(roundedRect: send, cornerWidth: 8, cornerHeight: 8, transform: nil))
        ctx.setFillColor(rgb(0x4A90E2).cgColor)
        ctx.fillPath()
        text(english ? "Send note" : "带话出发", at: CGPoint(x: send.minX + 20, y: send.minY + 5), size: 13,
             weight: .semibold, color: .white, in: ctx)
        text(english ? "Just visit" : "直接出发", at: CGPoint(x: send.minX - 74, y: send.minY + 5), size: 13,
             weight: .regular, color: rgb(0x6B6E78), in: ctx)
        useHostSiamese()
        drawWalker(walkerPose(.walk, facing: 1, time: 0.5, phase: 0.8, trinket: .letter),
                   feet: CGPoint(x: panel.maxX - 90, y: panel.maxY - 30), k: 0.62, alpha: 1, in: ctx)
        PetLibrary.shared.select(nil)
    }

    /// 一排「常用带话」小胶囊
    private static func drawPhraseChips(_ chips: [String], origin: CGPoint, in ctx: CGContext) {
        var chipX = origin.x
        let font = NSFont.systemFont(ofSize: 11)
        for chip in chips {
            let chipWidth = NSAttributedString(string: chip, attributes: [.font: font]).size().width + 18
            let rect = CGRect(x: chipX, y: origin.y, width: chipWidth, height: 22)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 11, cornerHeight: 11, transform: nil))
            ctx.setFillColor(rgb(0xF0F1F5).cgColor)
            ctx.fillPath()
            text(chip, at: CGPoint(x: rect.minX + 9, y: rect.minY + 3), size: 11, weight: .regular,
                 color: rgb(0x4A4D57), in: ctx)
            chipX += chipWidth + 6
        }
    }

    /// 缩小的一块屏幕：整屏大信纸（App 里的 VisitNoteView 真画）+ 屏幕底边坐着举牌的送信猫
    private static func drawNoteScreen(_ screen: CGRect, english: Bool, in ctx: CGContext) {
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: screen, cornerWidth: 10, cornerHeight: 10, transform: nil))
        ctx.clip()
        ctx.setFillColor(rgb(0xDADDE6).cgColor)
        ctx.fill(screen)
        drawFakeWindow(CGRect(x: screen.minX + 30, y: screen.minY + 26, width: screen.width * 0.62,
                              height: screen.height - 40), title: english ? "Editor" : "编辑器", in: ctx)
        let view = VisitNoteView(frame: NSRect(x: 0, y: 0, width: 1440, height: 1440 * screen.height / screen.width))
        view.sender = "阿橘"
        view.text = english ? "Lunch together?" : "中午一起吃饭吗？"
        if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            if let image = rep.cgImage {
                ctx.translateBy(x: screen.minX, y: screen.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(image, in: CGRect(origin: .zero, size: screen.size))
            }
        }
        ctx.restoreGState()
        let sign = "✉️ 「阿橘」" + (english ? "'s note" : "的信")
        drawGuest(walkerPose(.sign, facing: 1, time: 0.9, signLines: [sign]),
                  feet: CGPoint(x: screen.midX + 170, y: screen.maxY - 4), scale: 0.5, look: GuestLook(), in: ctx)
    }
}
