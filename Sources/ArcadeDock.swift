import AppKit
import ArcadeArt

enum ArcadeKey: Int, CaseIterable {
    case mail, arena, visit, tools, nest, shop, breaker
    var title: String { ["小猫信箱", "小猫擂台", "小猫串门", "常用操作", "小窝", "商店", "桌面破坏赛"][rawValue] }
    var enabled: Bool {
        let s = CatSettings.shared
        switch self {
        case .mail: return s.showMailShortcut
        case .arena: return s.showArenaShortcut
        case .visit: return s.showVisitShortcut
        case .tools: return s.showToolsShortcut
        case .nest: return s.showNestShortcut
        case .shop: return s.showShopShortcut
        case .breaker: return s.showBreakerShortcut
        }
    }
}

struct ArcadeRow {
    let name, detail, button: String
    let icon, tone: Int32
    let action: (() -> Void)?
    init(_ name: String, _ detail: String, _ icon: Int32, _ button: String = "", _ tone: Int32 = 2,
         action: (() -> Void)? = nil) {
        self.name = name
        self.detail = detail
        self.icon = icon
        self.button = button
        self.tone = button.isEmpty ? 0 : tone
        self.action = action
    }
}

// AppKit supplies native text while the same integer-coordinate pixel art runs on both desktops.
final class ArcadeView: NSView {
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var tap: ((NSPoint) -> Void)?
    var keys: [ArcadeKey] = []
    var badges = Array(repeating:0,count:ArcadeKey.allCases.count)
    var podium = false
    var homeKey: ArcadeKey?
    var showingBets = false
    var gloveFrame: CCGloveFrame?
    var inviteCard = false
    var watch: (id:String, red:String, blue:String, card:CCWatchCard)?
    private static let arenaNight = PaperArt.asset("arena-night")
    private static let stadiumArt: CCWatchBackground = { _, x, y, w, h in
        arenaNight?.draw(in: NSRect(x:Int(x), y:Int(y), width:Int(w), height:Int(h)), from:.zero,
                         operation:.sourceOver, fraction:1, respectFlipped:true, hints:nil)
        let bottom = NSRect(x:Int(x),y:Int(y+h)-25,width:Int(w),height:25)
        let base = ArcadeView.color(0x0b0820)
        NSGradient(starting:base.withAlphaComponent(0),ending:base)?.draw(in:bottom,angle:90)
    }
    private static let gloveAtlas = PaperArt.asset("arena-gloves")
    private static let gloveArt: CCGloveArt = { _, blue, x, y, w, h, angle in
        guard let image = gloveAtlas, let g = NSGraphicsContext.current?.cgContext else { return }
        let src = NSRect(x: Int(blue == 0 ? CCAtlasRed : CCAtlasBlue),
                         y: Int(image.size.height)-Int(CCAtlasY)-Int(CCAtlasH),
                         width: Int(CCAtlasW), height: Int(CCAtlasH))
        g.saveGState()
        g.translateBy(x: x, y: y)
        g.rotate(by: angle)
        g.interpolationQuality = .high
        image.draw(in: NSRect(x: -w/2, y: -h/2, width: w, height: h),
                   from: src, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        g.restoreGState()
    }
    var bulletin: BattleState.Bulletin?
    var elapsed: Double = 0
    var theme: Int32 = 0
    var grid = false
    var heading = ""
    var commands: [NSMenuItem] = []
    var selection: ArcadeKey?
    var rows: [ArcadeRow] = []
    var footer = ""
    var page = 0
    var pages = 1
    var hover = -1 { didSet {
        if hover != oldValue {
            if !keys.isEmpty { toolTip = keys.indices.contains(hover) ? keys[hover].title : nil }
            needsDisplay = true
        }
    } }

    override func mouseDown(with event: NSEvent) {
        tap?(convert(event.locationInWindow, from: nil))
    }

    func hit(_ p: NSPoint) -> Int {
        guard bounds.contains(p) else { return -1 }
        if let watch { return Int(ccWatchHit(watch.card,p.x,p.y)) }
        if inviteCard { return rows.count == 2 ? Int(ccInviteHit(p.x,p.y)) : -1 }
        if !keys.isEmpty { return Int(p.y) % 44 < 40 ? Int(p.y)/44 : -1 }
        if selection == .nest {
            let y = Int(p.y) - 112
            return y >= 0 && y%54 < 48 && p.x >= 12 && p.x < 272 && y/54 < rows.count ? y/54 : -1
        }
        if selection == .tools {
            return Int(ccHitTool(grid ? 1 : 0,Int32(commands.count),Int32(p.x),Int32(p.y)))
        }
        let y = Int(p.y) - 48
        guard p.x >= 10, p.x < 271, y >= 0, y % 58 < 54, y/58 < rows.count else { return -1 }
        return y/58
    }

    static func color(_ rgb: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat(rgb >> 8 & 255)/255,
                blue: CGFloat(rgb & 255)/255, alpha: 1)
    }
    static func skin(_ theme: Int32) -> CCSkin {
        let ink = CCInk(context: nil, fill: { _,x,y,w,h,rgb in
            ArcadeView.color(rgb).setFill()
            NSRect(x: Int(x), y: Int(y), width: Int(w), height: Int(h)).fill()
        })
        return CCSkin(ink: ink, round: { _,x,y,w,h,r,fill,edge,n in
            let rect = NSRect(x:Int(x),y:Int(y),width:Int(w),height:Int(h))
            let path = NSBezierPath(roundedRect:rect,xRadius:CGFloat(r),yRadius:CGFloat(r))
            ArcadeView.color(fill).setFill()
            path.fill()
            if n>0 { ArcadeView.color(edge).setStroke(); path.lineWidth = CGFloat(n); path.stroke() }
        }, poly: { _,pts,count,fill,edge,n in
            guard let pts else { return }
            let path = NSBezierPath()
            path.move(to:NSPoint(x:Int(pts[0]),y:Int(pts[1])))
            for i in 1..<Int(count) { path.line(to:NSPoint(x:Int(pts[i*2]),y:Int(pts[i*2+1]))) }
            path.close()
            path.lineJoinStyle = .round
            ArcadeView.color(fill).setFill()
            path.fill()
            if n>0 { ArcadeView.color(edge).setStroke(); path.lineWidth = CGFloat(n); path.stroke() }
        }, theme: theme)
    }
    override func draw(_ dirtyRect: NSRect) {
        let skin = Self.skin(theme)
        if let gloveFrame {
            NSColor.clear.setFill()
            bounds.fill(using: .copy)
            ccDrawGloves(skin, gloveFrame, Self.gloveArt)
            return
        }
        let primary = ccText(skin), muted = ccSoft(skin)
        func label(_ text: String, _ x: Int, _ y: Int, _ width: Int, _ size: CGFloat,
                   _ color: UInt32 = 0x20134b, center: Bool = false) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            style.alignment = center ? .center : .left
            var attr: [NSAttributedString.Key:Any] = [
                .font: NSFont.systemFont(ofSize: size, weight: size >= 15 ? .heavy : .semibold),
                .foregroundColor: Self.color(color), .paragraphStyle: style
            ]
            let str = text.replacingOccurrences(of: "\n", with: " ") as NSString
            var measured = str.size(withAttributes: attr)
            if (bulletin != nil || inviteCard) && measured.width > CGFloat(width) {
                let fit = max(11, floor(size * CGFloat(width) / measured.width))
                attr[.font] = NSFont.systemFont(ofSize: fit, weight: .bold)
                measured = str.size(withAttributes: attr)
            }
            if self.selection == .tools && !self.grid && width >= 220 && measured.width > CGFloat(width) {
                style.lineBreakMode = .byWordWrapping
                str.draw(with:NSRect(x:x,y:y-16,width:width,height:33),
                         options:[.usesLineFragmentOrigin,.truncatesLastVisibleLine],attributes:attr)
            } else {
                let height = Int(ceil(measured.height))
                str.draw(in:NSRect(x:x,y:y-height/2,width:width,height:height+1), withAttributes:attr)
            }
        }
        if let watch {
            NSColor.clear.setFill()
            bounds.fill(using: .copy)
            typealias Caption = (String,Int,Int,Int,CGFloat,UInt32,Bool) -> Void
            var caption: Caption = label
            withUnsafeMutablePointer(to: &caption) { ptr in
                ccDrawWatch(skin,watch.card,Int32(hover),watch.red,watch.blue,Self.stadiumArt,Self.gloveArt,ptr) {
                    context, text, x, y, width, size, color in
                    guard let context, let text else { return }
                    context.assumingMemoryBound(to: Caption.self).pointee(
                        String(cString:text),Int(x),Int(y),Int(width),CGFloat(size),color,true)
                }
            }
            return
        }
        if inviteCard {
            NSColor.clear.setFill()
            bounds.fill(using: .copy)
            guard rows.count == 2 else { return }
            ccDrawInvite(skin, Int32(hover), Self.gloveArt)
            let g = NSGraphicsContext.current?.cgContext
            g?.saveGState()
            g?.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.16, d: 1, tx: 14, ty: 0))
            let name = rows[0].name
            let challenger = name.count > 9 ? String(name.prefix(8)) + "…" : name
            label(challenger + "向你发起挑战",192,63,251,28,0xffffff,center:true)
            label("拒绝",201,113,116,23,0xffffff,center:true)
            label("应战",332,113,118,24,0x130725,center:true)
            g?.restoreGState()
            return
        }
        if let news = bulletin {
            NSColor.clear.setFill()
            bounds.fill(using: .copy)
            let scene = ccBroadcast(skin,elapsed,news.crowned ? 1 : 0,news.ko ? 1 : 0)
            if scene.versus != 0 {
                label(news.winner,Int(scene.left)-65,123,130,16,0xfff3ce,center:true)
                label(news.loser,Int(scene.right)-65,123,130,16,0xc5faff,center:true)
            }
            if scene.result != 0 {
                let headline = news.crowned ? "新王加冕" : (news.ko ? "击倒获胜" : "赛果揭晓")
                label("八角笼  /  "+headline,Int(scene.caption)-82,30,164,15,0xffffff,center:true)
                let x = Int(scene.score), y = 71 + Int(scene.rise)
                label(news.winner,x-135,y,110,19,0xffdd6a,center:true)
                label("战胜",x-24,y,48,14,0xc7b5e8,center:true)
                label(news.loser,x+25,y,110,19,0xffffff,center:true)
                label("八角笼之王  ·  "+news.champion,Int(scene.belt)-128,117,256,17,0x24112e,center:true)
            }
            return
        }
        for (i,k) in keys.enumerated() {
            let n = badges[k.rawValue]
            ccDrawKey(skin, Int32(i*44), Int32(k.rawValue), selection == k || homeKey == k ? 1 : 0, hover == i ? 1 : 0, Int32(n))
            if n > 0 { label(k == .mail ? String(n) : "!", 25, i*44+8, 17, 11, 0xffffff, center: true) }
        }
        guard keys.isEmpty, let selection else { return }
        if selection == .nest {
            let palette = ccMarketColors(theme)
            let onBand = theme == 0 ? UInt32(0xffffff) : palette.ink
            ccMarketPanel(skin,284,Int32(bounds.height),1)
            label("小猫的小窝",113,53,157,22,onBand)
            label(footer,114,80,155,12,onBand)
            for (i,row) in rows.enumerated() {
                let y = 112 + i*54
                ccMarketTile(skin,14,Int32(y),254,45,0,hover == i ? 1 : 0,row.action == nil ? 1 : 0)
                if i==0 { ccMarketKey(skin,23,Int32(y+6),0) }
                else if i==1 { ccIcon(skin,23,Int32(y+6),2) }
                else { ccIcon(skin,23,Int32(y+6),7) }
                label(row.name,65,y+15,166,15,palette.ink)
                label(row.detail,65,y+33,184,11,palette.soft)
                if row.action != nil { label("›",240,y+20,20,22,palette.ink,center:true) }
            }
            return
        }
        ccBackdrop(skin, Int32(bounds.height.rounded()), Int32(selection.rawValue))
        let tools = selection == .tools
        if podium {
            ccStandingTabs(skin,showingBets ? 1 : 0)
            label("正式赛榜",47,22,67,14,primary,center:true)
            label("赌神榜",114,22,67,14,primary,center:true)
        } else {
            label(tools ? heading : selection.title,52,22,theme == 1 ? 122 : 193,tools && !grid ? 16 : 21,theme == 0 ? 0xffffff : primary)
        }
        if selection == .arena {
            ccArenaTab(skin)
            label(podium ? "‹ 返回" : "排行榜",190,22,78,14,0x4f2409,center:true)
        }
        if tools {
            for (i,cmd) in commands.enumerated() {
                let x = 12 + (grid ? (i%2)*132 : 0), y = 48 + (grid ? i/2 : i)*44
                let w = grid ? 126 : 258
                let enabled = cmd.submenu != nil || (cmd.isEnabled && cmd.action != nil)
                ccToolTile(skin,Int32(x),Int32(y),Int32(w),hover == i ? 1 : 0,cmd.state == .on ? 1 : 0,enabled ? 1 : 0)
                var title = cmd.title.trimmingCharacters(in:.whitespaces)
                if grid {
                    if i == 5 {
                        HomeArt.symbol("house.fill", CGRect(x:x+10, y:y+9, width:18, height:18), HomeArt.color(Int(primary)))
                    } else {
                        ccToolIcon(skin,Int32(x+8),Int32(y+6),Int32(i))
                    }
                    title = ["喂小鱼干",cmd.state == .on ? "取消专注" : "专注模式","番茄钟","串门","设置",cmd.title,"隐藏小猫","更多"][i]
                } else if cmd.state == .on { title = "✓ " + title }
                let arrow = cmd.submenu != nil
                let inset = grid ? 37 : 10
                label(title,x+inset,y+18,w-inset-(arrow ? 16 : 6),grid ? 15 : 13,enabled ? primary : muted)
                if arrow { label("›",x+w-15,y+17,14,18,primary) }
            }
        }
        for (i,row) in rows.enumerated() {
            let y = 48 + 58*i
            let crown = row.icon == 8
            ccDrawRow(skin,Int32(i),crown ? 3 : row.icon,hover == i && row.action != nil ? 1 : 0,row.tone)
            if crown { ccGoldCrown(skin,38,Int32(y+13),1) }
            let width = row.tone == 0 ? 202 : 134
            label(row.name, 60, y+16, width, 17,primary)
            label(row.detail, 60, y+39, width, 13, muted)
            label(row.button, 198, y+26, 66, podium ? 11 : row.button == "押注围观" ? 13 : 15, row.tone == 1 || theme != 0 ? 0xffffff : primary, center: true)
        }
        let y = Int(bounds.height)-20
        label(footer, 16, y, pages > 1 ? 159 : 248, 12, muted)
        if pages > 1 { label("◀    \(page+1)/\(pages)    ▶", 176, y, 94, 13, primary, center: true) }
    }
}

final class ArcadeDock {
    private let visits: VisitCompanion
    private let ranked: RankedArena
    private let settings: (SettingsPane) -> Void
    private let enableVisits: () -> Void
    private let rail = ArcadeView(), menu = ArcadeView()
    private let spectator = ArcadeView()
    private let ringside = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
    private var skipped = Set<String>()
    private var preferred: String?
    private var resultStart = 0.0
    private var nextBout: String?
    private var amount = 1
    private let gloveView = ArcadeView()
    private let flight = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
    private var autoInvite: String?
    private let banner = ArcadeView()
    private let announcement = NSPanel(contentRect:.zero,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    private var reader: VisitBubbleWindow?
    private var openedAt = 0.0
    private var newsQueue = [BattleState.Bulletin]()
    private var seen = Set<String>()
    private var viewer: Int?
    private var stamp: Double?
    private var started = 0.0
    private let strip = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
    private let popup = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
    private var nextRefresh = 0.0
    private var buttons = 0
    private var monitor: Any?
    var nestRows: (() -> [ArcadeRow])?
    var openShop: (() -> Void)?
    var openBreaker: (() -> Void)?
    var closeNest: (() -> Bool)?
    var homeSelection: (() -> ArcadeKey?)?
    var makeMenu: (() -> NSMenu)?
    private var stack: [(title: String, items: [NSMenuItem], page: Int)] = []
    private var source: NSMenu?

    private var arenaFromMenu = false
    func openStandings() {
        select(.arena)
        menu.podium = true
        arenaFromMenu = true
        buttons = NSEvent.pressedMouseButtons
    }

    func openTools() {
        guard let root = makeMenu?() else { return }
        // The opening rightMouseDown is outside the dock. Don't count it as click-away.
        buttons = NSEvent.pressedMouseButtons
        select(.tools)
        source = root
        let entries = root.items.filter { !$0.isSeparatorItem && !$0.isHidden }
        let more = NSMenuItem(title:"更多",action:nil,keyEquivalent:"")
        let extra = NSMenu()
        for item in entries where item.identifier?.rawValue.hasPrefix("shortcut.") != true {
            root.removeItem(item)
            extra.addItem(item)
        }
        more.submenu = extra
        let tools = (0..<7).compactMap { i in entries.first { $0.identifier?.rawValue == "shortcut.\(i)" } }
        stack = [("常用操作",tools+[more],0)]
        refreshTools()
    }

    private func refreshTools() {
        guard let level = stack.last else { return }
        menu.grid = stack.count == 1
        menu.heading = menu.grid ? level.title : "‹ 返回 · " + level.title
        menu.pages = menu.grid ? 1 : max(1,(level.items.count+5)/6)
        menu.page = level.page
        menu.commands = Array(level.items.dropFirst(menu.page*6).prefix(menu.grid ? 8 : 6))
        menu.footer = menu.grid ? (level.items.first?.title ?? "") : "‹ 返回上一级"
        menu.needsDisplay = true
    }
    private func tapTools(_ p: NSPoint, _ index: Int) {
        if stack.count>1 && (p.y<44 || (p.y>=menu.bounds.height-32 && p.x<176)) {
            stack.removeLast()
        } else if index>=0 {
            let item = menu.commands[index]
            if let sub = item.submenu {
                stack.append((item.title,sub.items.filter { !$0.isSeparatorItem && !$0.isHidden },0))
            } else if item.isEnabled, let action = item.action {
                dismiss()
                NSApp.sendAction(action,to:item.target,from:item)
                return
            }
        } else if p.y>=menu.bounds.height-32 && p.x>=176 && menu.pages>1 {
            stack[stack.count-1].page = (menu.page+menu.pages+(p.x<223 ? -1 : 1)) % menu.pages
        }
        refreshTools()
    }

    init(visits: VisitCompanion, ranked: RankedArena, settings: @escaping (SettingsPane) -> Void,
         enableVisits: @escaping () -> Void) {
        self.visits = visits
        self.ranked = ranked
        self.settings = settings
        self.enableVisits = enableVisits
        for (panel,view) in [(strip,rail),(popup,menu),(announcement,banner),(flight,gloveView),(ringside,spectator)] {
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.hidesOnDeactivate = false
            panel.contentView = view
        }
        flight.ignoresMouseEvents = true
        announcement.ignoresMouseEvents = true
        banner.theme = 1
        spectator.tap = { [weak self] p in
            guard let self, let w = self.spectator.watch else { return }
            let hit = self.spectator.hit(p)
            if hit == CCWatchClose {
                self.skipped.insert(w.id)
                self.ringside.orderOut(nil)
            } else if hit == CCWatchShop {
                self.ranked.openFish?()
            } else if hit == CCWatchJoin {
                self.ranked.performAction(["op":"watch","id":w.id])
            } else if hit == CCWatchNext {
                self.preferred = self.nextBout
            } else if hit >= CCWatchAmount {
                self.amount = hit-Int(CCWatchAmount)+1
            } else if hit == CCWatchRed || hit == CCWatchBlue {
                self.ranked.performAction(["op":"bet","id":w.id,"side":hit,"stake":Int(w.card.amount)])
            }
        }
        rail.tap = { [weak self] p in
            guard let self else { return }
            let i = self.rail.hit(p)
            guard self.rail.keys.indices.contains(i) else { return }
            let key = self.rail.keys[i]
            if key == .nest && self.closeNest?() == true { self.dismiss(); return }
            if key == .shop { self.dismiss(); self.openShop?(); return }
            if key == .breaker { self.dismiss(); self.openBreaker?(); return }
            if key == .tools && self.rail.selection != key { self.openTools() }
            else { self.select(self.rail.selection == key ? nil : key) }
        }
        menu.tap = { [weak self] p in
            guard let self else { return }
            let tab = ccStandingHit(p.x,p.y)
            if self.menu.podium, tab >= 0 {
                self.menu.showingBets = tab == 1
                self.menu.page = 0
                self.nextRefresh = 0
                return
            }
            if !self.menu.inviteCard, self.menu.selection == .arena, p.x >= 186, p.x <= 272, p.y < 43 {
                self.autoInvite = nil
                self.menu.podium.toggle()
                if self.menu.podium { self.visits.network.cloud.refresh() }
                self.menu.showingBets = false
                self.menu.page = 0
                self.nextRefresh = 0
                return
            }
            let i = self.menu.hit(p)
            if self.menu.selection == .tools { self.tapTools(p,i); return }
            if i >= 0, let action = self.menu.rows[i].action {
                self.dismiss()
                action()
            } else if p.y >= self.menu.bounds.height-32, p.x >= 176, self.menu.pages > 1 {
                self.menu.page = (self.menu.page + (p.x < 223 ? -1 : 1) + self.menu.pages) % self.menu.pages
                self.nextRefresh = 0
            }
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown,.leftMouseDown,.rightMouseDown]) { [weak self] e in
            if let self, self.rail.selection != nil {
                if e.type == .keyDown {
                    if e.keyCode == 53 { self.dismiss() }
                } else if e.window !== self.strip && e.window !== self.popup { self.dismiss() }
            }
            return e
        }
    }
    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }

    var socialVisible: Bool { rail.selection == .visit || rail.selection == .arena }
    private func select(_ key: ArcadeKey?) {
        if key == .visit || key == .arena { visits.network.cloud.refreshSocial() }
        ranked.glove.offer = 0
        closeLetter()
        menu.podium = false
        menu.showingBets = false
        menu.inviteCard = false
        autoInvite = nil
        arenaFromMenu = false
        stack.removeAll()
        source = nil
        menu.commands = []
        menu.rows = []
        rail.selection = key
        menu.selection = key
        rail.needsDisplay = true
        menu.page = 0
        nextRefresh = 0
        if key == nil {
            popup.orderOut(nil)
            menu.rows = []
        }
    }
    func readLetter(_ letter: VisitMailbox.Letter) {
        dismiss()
        let window = VisitBubbleWindow()
        let image = letter.imageData.flatMap { VisitLetterImage.image(from:$0) }
        window.update(content:VisitBubbleContent(header:"来自「"+letter.from+"」",text:letter.text,
                      showReplyButton:false,showDismissButton:true,style:.openedLetter,image:image))
        window.setOpenProgress(0)
        window.onDismiss = { [weak self] in self?.closeLetter() }
        if let data = letter.imageData, let image {
            window.onImageClick = { VisitImageViewer.shared.show(image,data:data,from:letter.from) }
        }
        openedAt = CACurrentMediaTime()
        reader = window
    }

    private func closeLetter() {
        reader?.orderOut(nil)
        reader = nil
    }

    private func updateBroadcast(home: NSWindow, area: NSRect, now: Double) {
        let cloud = visits.network.cloud
        if viewer != cloud.user?.id || !cloud.loggedIn {
            skipped.removeAll()
            preferred = nil
            viewer = cloud.user?.id
            stamp = nil
            seen.removeAll()
            newsQueue.removeAll()
            banner.bulletin = nil
            if announcement.isVisible { announcement.orderOut(nil) }
        }
        guard cloud.loggedIn else { return }
        if cloud.connected, let state = cloud.battle, stamp != state.now {
            let items = state.bulletins ?? []
            seen.formIntersection(items.map(\.key))
            for item in items where seen.insert(item.key).inserted {
                if stamp != nil || state.now-item.at < 8 { newsQueue.append(item) }
            }
            stamp = state.now
        }
        if banner.bulletin != nil && now-started >= Double(CCShowSeconds) {
            banner.bulletin = nil
            announcement.orderOut(nil)
        }
        if banner.bulletin == nil && !newsQueue.isEmpty {
            banner.bulletin = newsQueue.removeFirst()
            started = now
        }
        guard banner.bulletin != nil else { return }
        let scale = min(1,area.width/500)
        let rect = NSRect(x:(area.midX-250*scale).rounded(),y:area.maxY-156*scale-8,width:500*scale,height:156*scale)
        if announcement.frame != rect {
            announcement.setFrame(rect,display:false)
            banner.setBoundsSize(NSSize(width:500,height:156))
        }
        if announcement.level != home.level { announcement.level = home.level }
        if announcement.collectionBehavior != home.collectionBehavior { announcement.collectionBehavior = home.collectionBehavior }
        banner.elapsed = now-started
        banner.needsDisplay = true
        announcement.alphaValue = ccBannerAlpha(banner.elapsed)
        if !announcement.isVisible { announcement.orderFrontRegardless() }
    }

    // A separate non-activating surface keeps the fight accessible even with the rail hidden.
    private func updateWatch(home: NSWindow, area: NSRect, pass: Bool, now: Double) {
        let cloud = visits.network.cloud
        guard cloud.rankedUnavailableReason == nil, let state = cloud.battle, let me = cloud.user?.id,
              visits.busyReason?() != .meeting else { ringside.orderOut(nil); return }
        let tickets = state.matches.filter { $0.supported && ranked.showsCard($0) }
        skipped.formIntersection(tickets.map(\.id))
        let available = tickets.filter { !skipped.contains($0.id) }
        let current = available.first { $0.id == spectator.watch?.id }
        guard let m = available.first(where: { $0.id == preferred }) ??
                current.flatMap({ m in
                    m.phase == "sealed" || m.stake > 0 || ranked.watching.contains(m.id) ||
                        m.fighters.contains(where: { $0.uid == me }) ? m : nil
                }) ??
                available.first(where: { $0.phase == "sealed" && $0.stake == 0 }) ?? available.first else {
            preferred = nil
            spectator.watch = nil
            if ringside.isVisible { ringside.orderOut(nil) }
            return
        }
        if spectator.watch?.id != m.id { amount = 1 }
        if let index = available.firstIndex(where: { $0.id == m.id }) {
            nextBout = available[(index+1)%available.count].id
        }
        amount = max(1,min(amount,state.fish))
        let remaining = Int32(ranked.seconds(m))
        let old = spectator.watch
        let animate: Int32 = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 1
        let ended = m.phase == "done" && !ranked.isLive(m)
        let winner: Int32 = ended && m.winnerSide == 0 ? 1 : ended && m.winnerSide == 1 ? 2 : 0
        if winner != 0 && (old?.id != m.id || old?.card.winner != winner) { resultStart = now }
        let card = CCWatchCard(seconds:remaining, odds:Int32(m.odds),
            fish:Int32(clamping:state.fish), amount:Int32(amount), stake:Int32(m.stake), side:Int32(m.side ?? 0),
            watching:ranked.watching.contains(m.id) || ended ? 1 : 0, pending:ranked.betting.contains(m.id) ? 1 : 0,
            multiple:available.count > 1 ? 1 : 0, frame:winner == 0 ? ccWatchFrame(now,animate) : 0,
            hasSupport:m.support == nil ? 0 : 1,
            redFans:Int32(clamping:m.support?.redFans ?? 0), blueFans:Int32(clamping:m.support?.blueFans ?? 0),
            redFish:Int32(clamping:m.support?.redFish ?? 0), blueFish:Int32(clamping:m.support?.blueFish ?? 0),
            participant:m.fighters.contains(where: { $0.uid == me }) ? 1 : 0,
            winner:winner, payout:winner == 0 ? 0 : Int32(clamping:m.payout),
            resultFrame:winner == 0 ? 0 : ccWatchResultFrame(now-resultStart,animate),
            paw:m.pawEligible.map { $0 ? 2 : 1 } ?? 0, reward:Int32(m.pawReward ?? 0))
        spectator.watch = (m.id,m.fighters[0].card.displayName,m.fighters[1].card.displayName,card)
        let theme = Int32(CatSettings.shared.shortcutTheme)
        let size = NSSize(width:Int(CCWatchWidth),height:Int(CCWatchHeight))
        let unit = CatSettings.shared.scale * CatRenderer.walkerArtScale
        let placement = ccPlaceWatch(area.width,area.height,ArenaArt.canvas.width*unit,ArenaArt.canvas.height*unit,
                                     Double(CatSettings.shared.shortcutSize)/100,12)
        let frame = NSRect(x:area.minX+placement.left,y:area.minY+placement.bottom,
                           width:size.width*placement.scale,height:size.height*placement.scale)
        if ringside.frame != frame {
            ringside.setFrame(frame,display:false)
            spectator.setBoundsSize(size)
            spectator.needsDisplay = true
        }
        if ringside.level != home.level { ringside.level = home.level }
        if ringside.collectionBehavior != home.collectionBehavior { ringside.collectionBehavior = home.collectionBehavior }
        if ringside.ignoresMouseEvents != pass { ringside.ignoresMouseEvents = pass }
        if spectator.theme != theme || old?.id != m.id || old?.red != spectator.watch?.red || old?.blue != spectator.watch?.blue ||
            old.map({ ccWatchSame($0.card,card) }) != 1 {
            spectator.theme = theme
            spectator.needsDisplay = true
        }
        if !ringside.isVisible { ringside.orderFrontRegardless() }
        spectator.hover = pass ? -1 : spectator.hit(spectator.convert(ringside.convertPoint(fromScreen:NSEvent.mouseLocation),from:nil))
    }

    private func updateGlove(home: NSWindow, area: NSRect, now: Double, invite: String?, pass: Bool) {
        guard ranked.glove.active != 0 || autoInvite != nil else { return }
        let enabled = CatSettings.shared.arenaGloveEffects && visits.busyReason?() == nil
        if let autoInvite, !enabled || autoInvite != invite || ranked.glove.kind == CCGloveBump { select(nil) }
        guard ranked.glove.active != 0 else { return }
        let owner = Int64(visits.network.cloud.user?.id ?? 0)
        var open: Int32 = 0
        let t = ccGloveStep(&ranked.glove, now, owner, invite ?? "", enabled ? 1 : 0, &open)
        guard t >= 0 else {
            flight.orderOut(nil)
            if open != 0, !pass, reader == nil, rail.selection == nil, NSEvent.pressedMouseButtons == 0 {
                select(.arena)
                arenaFromMenu = true
                autoInvite = invite
                menu.inviteCard = true
            }
            return
        }
        let scale = ccFlightScale(area.width,area.height,Double(CatSettings.shared.shortcutSize)/100)
        let f = ccGloveFrame(ranked.glove.kind, t, area.width/scale, area.height/scale,
                             (home.frame.midX-area.minX)/scale, (area.maxY-home.frame.maxY)/scale)
        let size = NSSize(width: Int(CCGloveWidth), height: Int(CCGloveHeight))
        let frame = NSRect(x: area.minX+f.left*scale, y: area.maxY-(f.top+size.height)*scale,
                           width: size.width*scale, height: size.height*scale)
        if flight.frame != frame {
            flight.setFrame(frame, display: false)
            gloveView.setBoundsSize(size)
        }
        if flight.level != home.level { flight.level = home.level }
        if flight.collectionBehavior != home.collectionBehavior { flight.collectionBehavior = home.collectionBehavior }
        flight.alphaValue = f.opacity
        gloveView.gloveFrame = f
        gloveView.needsDisplay = true
        if !flight.isVisible { flight.orderFrontRegardless() }
    }

    func dismiss() {
        closeLetter()
        if rail.selection != nil { select(nil) }
    }
    func hide() {
        if ringside.isVisible { ringside.orderOut(nil) }
        ranked.glove.active = 0
        if flight.isVisible { flight.orderOut(nil) }
        if announcement.isVisible { announcement.orderOut(nil) }
        dismiss()
        if strip.isVisible { strip.orderOut(nil) }
    }

    func update(home: NSWindow, now: Double) {
        let keys = [ArcadeKey.mail,.arena,.visit,.nest,.shop,.breaker,.tools].filter(\.enabled)
        guard home.isVisible, let area = home.screen?.visibleFrame else { hide(); return }
        if let reader {
            reader.setOpenProgress(min(1,max(0,(now-openedAt-VisitCompanion.bubbleClosedHold)/VisitCompanion.bubbleOpenDuration)))
            reader.place(aboveHead:NSPoint(x:home.frame.midX,y:home.frame.maxY-home.frame.height*0.12),in:area,alpha:1)
        }
        updateBroadcast(home:home,area:area,now:now)
        let pass = CatSettings.shared.fullClickThrough && !NSEvent.modifierFlags.contains(.option)
        let cloud = visits.network.cloud
        let invite = cloud.rankedUnavailableReason == nil ? cloud.battle?.matches.first {
            $0.supported && $0.phase == "invite" && $0.fighters[1].uid == cloud.user?.id
        }?.id : nil
        updateWatch(home:home,area:area,pass:pass,now:now)
        updateGlove(home: home, area: area, now: now, invite: invite, pass: pass)
        if keys.isEmpty && rail.selection != .tools && !arenaFromMenu {
            if strip.isVisible { strip.orderOut(nil) }
            if rail.selection != nil { select(nil) }
            return
        }
        let mouse = NSEvent.mouseLocation
        let down = NSEvent.pressedMouseButtons
        if let active = rail.selection, pass || (active != .tools && !arenaFromMenu && !keys.contains(active)) ||
            (down & ~buttons != 0 && !strip.frame.contains(mouse) && !popup.frame.contains(mouse)) { dismiss() }
        buttons = down
        let badges = [visits.mailbox.unread, invite != nil ? 1 : 0, visits.knockRequest == nil ? 0 : 1,0,0,0,cloud.breakerAlert ? 1 : 0]
        let homeKey = homeSelection?()
        if rail.keys != keys || rail.badges != badges || rail.homeKey != homeKey {
            rail.homeKey = homeKey
            rail.keys = keys
            rail.badges = badges
            rail.needsDisplay = true
            nextRefresh = 0
        }
        let f = home.frame
        let s = CatSettings.shared
        let scale = min(CGFloat(s.shortcutSize)/100,area.width/340,area.height/344)
        let inset = f.width*0.11
        let pos = ccPlacement(f.minX+inset-area.minX,f.maxX-inset-area.minX,area.width,scale,
                              Int32(s.shortcutSide),Int32(s.shortcutGap),keys.isEmpty ? 0 : 1)
        let y = f.minY+f.height*0.09+CGFloat(s.shortcutLift)
        func show(_ panel: NSPanel, _ view: ArcadeView, _ x: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            let scale = view.inviteCard ? ccFlightScale(area.width,area.height,Double(s.shortcutSize)/100) : scale
            let y = view.inviteCard ? area.midY-h*scale/2 : y
            let x = view.inviteCard ? (area.width-w*scale)/2 : x
            let frame = NSRect(x:max(area.minX,min(x+area.minX,area.maxX-w*scale)).rounded(),
                               y:max(area.minY,min(y,area.maxY-h*scale)).rounded(),width:w*scale,height:h*scale)
            if view.theme != s.shortcutTheme { view.theme = Int32(s.shortcutTheme); view.needsDisplay = true }
            if panel.level != home.level { panel.level = home.level }
            if panel.collectionBehavior != home.collectionBehavior { panel.collectionBehavior = home.collectionBehavior }
            if panel.ignoresMouseEvents != pass { panel.ignoresMouseEvents = pass }
            if panel.frame != frame { panel.setFrame(frame, display: false) }
            let logical = NSSize(width:w,height:h)
            if view.bounds.size != logical { view.setBoundsSize(logical); view.needsDisplay = true }
            if !panel.isVisible { panel.orderFrontRegardless() }
            view.hover = pass ? -1 : view.hit(view.convert(panel.convertPoint(fromScreen: mouse), from: nil))
        }
        if keys.isEmpty { if strip.isVisible { strip.orderOut(nil) } }
        else { show(strip,rail,pos.rail,42,CGFloat(keys.count*44-4)) }
        guard let key = rail.selection else { return }
        if key == .nest {
            if now >= nextRefresh {
                nextRefresh = now + 0.25
                menu.rows = nestRows?() ?? []
                menu.footer = "选择小猫的活动空间"
                menu.pages = 1
                menu.needsDisplay = true
            }
            show(popup,menu,pos.panel,284,CGFloat(124+54*menu.rows.count))
            return
        }
        if key == .tools {
            show(popup,menu,pos.panel,284,CGFloat(ccToolsHeight(menu.grid ? 1 : 0,Int32(menu.commands.count))))
            return
        }
        if now >= nextRefresh {
            nextRefresh = now + 0.25
            let rows = items(for: key)
            menu.pages = max(1,(rows.count+2)/3)
            menu.page = min(menu.page,menu.pages-1)
            menu.rows = Array(rows.dropFirst(menu.page*3).prefix(3))
            menu.needsDisplay = true
        }
        if menu.inviteCard {
            guard menu.rows.count == 2 else { dismiss(); return }
            show(popup,menu,0,CGFloat(CCInviteWidth),CGFloat(CCInviteHeight))
            return
        }
        show(popup,menu,pos.panel,284,CGFloat(ccHeight(Int32(menu.rows.count))))
    }

    // The same contact keeps its avatar when notifications reorder the list.
    private func avatar(_ identity: String) -> Int32 {
        3 + identity.utf8.reduce(Int32(0)) { ($0 + Int32($1)) % 3 }
    }

    func betRows(_ board: BattleState.BetBoard?) -> [ArcadeRow] {
        func signed(_ n: Int) -> String { n > 0 ? "+\(n)" : String(n) }
        menu.footer = "小鱼干净收益 · 返奖减本金"
        guard let board else { return [ArcadeRow("赌神榜暂不可用","等待小聚服务更新",1)] }
        if board.myRank > 0 {
            menu.footer = "我 · 第 \(board.myRank) 名   \(signed(board.myProfit)) 条小鱼干"
        }
        if board.rows.isEmpty { return [ArcadeRow("赌神虚位以待","押注后，赛果揭晓即可上榜",1)] }
        return board.rows.map { player in
            let first = player.rank == 1
            let last = !first && player.rank == board.total
            let title = first ? "赌神附体" : last ? "慈善赌怪" : "第 \(player.rank) 名"
            let name = (player.mine ? "我 · " : "") + player.name
            let score = (last ? "#\(player.rank)  " : "") + "净收益 \(signed(player.profit)) 条"
            return ArcadeRow(name,score,first ? 8 : avatar(player.name),title,first ? 1 : 2)
        }
    }

    private func items(for key: ArcadeKey) -> [ArcadeRow] {
        let s = CatSettings.shared
        let cloud = visits.network.cloud
        var rows = [ArcadeRow]()
        let social = { [settings] in settings(.social) }
        switch key {
        case .tools, .nest, .shop, .breaker: return []
        case .mail:
            visits.mailbox.markRead()
            menu.footer = "最近的带话与回信"
            if visits.mailbox.letters.isEmpty {
                return [ArcadeRow("还没有来信", "去好友家串门吧", 0, "串门") { [weak self] in
                    if ArcadeKey.visit.enabled { self?.select(.visit) } else { self?.settings(.interaction) }
                }]
            }
            for letter in visits.mailbox.letters {
                rows.append(ArcadeRow(letter.from,letter.text,avatar(letter.from),"拆信") { [weak self] in
                    self?.readLetter(letter)
                })
            }
        case .visit:
            menu.footer = "附近的小猫和小聚好友"
            if let guest = visits.knockRequest?.guest {
                for open in [true,false] {
                    rows.append(ArcadeRow(guest.profile.displayName,"正在敲门",2,open ? "开门" : "谢绝",open ? 1 : 2) { [visits] in
                        if visits.knockRequest?.guest.link === guest.link { visits.answerKnock(open: open) }
                    })
                }
            }
            if !s.visits {
                rows.append(ArcadeRow("串门未开启","开启局域网串门",2,"开启",1,action: enableVisits))
            } else if visits.isOut {
                rows.append(ArcadeRow("小猫出门了","叫它回家吧",3,"召回") { [visits] in _ = visits.recall(byUser:true) })
            } else if s.visitDoorMode.staysHome {
                rows.append(ArcadeRow("不合群模式","暂时不能出门",2,"设置") { [settings] in settings(.interaction) })
            } else {
                for peer in visits.peers where peer.canVisit {
                    let id = peer.id
                    rows.append(ArcadeRow(peer.name,peer.canKnock ? "需先敲门" : "欢迎串门",avatar(id),
                                          peer.canKnock ? "敲门" : "串门",1) { [visits] in
                        guard let target = visits.peers.first(where: { $0.id == id && $0.canVisit }),
                              visits.visit(target) else { visits.onNotice?("暂时不能出门"); return }
                    })
                }
            }
            if rows.isEmpty { rows.append(ArcadeRow("暂无可拜访的小猫","管理小聚好友",2,"好友",action: social)) }
        case .arena:
            menu.footer = "小聚正式赛"
            guard cloud.rankedUnavailableReason == nil, let state = cloud.battle, let me = cloud.user?.id else {
                let connecting = !cloud.connected || (cloud.user?.id ?? 0) <= 0
                let title = !cloud.loggedIn ? "还没登录小聚" : connecting ? "小聚连接中" : "正式赛暂不可用"
                let detail = !cloud.loggedIn ? "登录后参加正式赛" : connecting ? "正在自动重试" : "等待服务器数据"
                return [ArcadeRow(title,detail,1,cloud.loggedIn ? "设置" : "登录",1,action: social)]
            }
            menu.footer = "战力 \(state.power)   体力 \(state.stamina)"
            if menu.podium {
                if menu.showingBets { return betRows(state.betBoard) }
                guard let board = state.leaders else { return [ArcadeRow("排行榜暂不可用","等待小聚服务更新",1)] }
                let mine = state.myRank ?? 0
                menu.footer = mine > 0 ? "我的排名  第 \(mine) 名" : "我还未上榜"
                if board.isEmpty { return [ArcadeRow("冠军虚位以待","完成正式赛即可上榜",1)] }
                for (index,player) in board.enumerated() {
                    let title = index == 0 ? "八角笼之王" : "第 \(index+1) 名"
                    let record = "\(player.wins) 胜  \(player.losses) 负"
                    rows.append(ArcadeRow((player.mine ? "我 · " : "")+player.name,record,
                                index == 0 ? 8 : avatar(player.name),title,index == 0 ? 1 : 2))
                }
                return rows
            }
            if state.myRank == 1 { menu.footer = "八角笼之王  ·  战力 \(state.power)" }
            func command(_ op: String, _ id: String) -> () -> Void {
                { [ranked] in ranked.performAction(["op":op,"id":id]) }
            }
            var busy = false
            if let wallet = state.wallet, autoInvite == nil {
                rows.append(ArcadeRow("正式鱼干罐 · \(state.fish) 条","爪币 \(wallet.balance) · 今日奖励 \(wallet.bets)/2 场",5,"买鱼干",1,action:ranked.openFish))
            }
            var occupied = Set<Int>()
            for m in state.matches where m.supported && (m.phase != "done" || ranked.showsCard(m)) {
                if let autoInvite, m.id != autoInvite { continue }
                if m.phase == "done" {
                    let live = ranked.isLive(m)
                    let join = live && m.stake == 0 && !ranked.watching.contains(m.id) &&
                        !m.fighters.contains(where: { $0.uid == me })
                    rows.append(ArcadeRow(m.fighters.map { $0.card.displayName }.joined(separator:" vs "),
                                         live ? "直播中 · 已封盘" : "本场结算",5,join ? "围观" : "查看",2) { [weak self] in
                        self?.skipped.remove(m.id)
                        self?.preferred = m.id
                        if join { self?.ranked.performAction(["op":"watch","id":m.id]) }
                    })
                    continue
                }
                occupied.formUnion(m.fighters.map(\.uid))
                let time = "\(max(0,Int(ceil(m.deadline-state.now)))) 秒"
                if let mine = m.fighters.firstIndex(where: { $0.uid == me }) {
                    busy = true
                    let name = m.fighters[1-mine].card.displayName
                    if m.phase == "invite" {
                        if mine == 1 {
                            rows.insert(ArcadeRow(name,"发来战书 · "+time,1,"应战",1,action: command("accept",m.id)),at:0)
                        }
                        rows.insert(ArcadeRow(name,mine == 1 ? "婉拒这次挑战" : "等待应战 · "+time,1,
                                             mine == 1 ? "拒绝" : "撤回",action: command("decline",m.id)),at: mine)
                    } else {
                        rows.insert(ArcadeRow(name,"即将开赛 · "+time,1,"查看",2) { [weak self] in
                            self?.skipped.remove(m.id)
                            self?.preferred = m.id
                        },at:0)
                    }
                } else if m.phase == "sealed" {
                    let detail = m.stake > 0 ? "已押 \(m.stake) 条" : "开赛倒计时 \(ranked.seconds(m)) 秒"
                    rows.append(ArcadeRow(m.fighters.map { $0.card.displayName }.joined(separator:" vs "),
                                         detail,5,m.stake > 0 ? "查看" : "押注围观",1) { [weak self] in
                        self?.skipped.remove(m.id)
                        self?.preferred = m.id
                    })
                }
            }
            if autoInvite != nil { return rows }
            if !busy && !s.visits {
                rows.append(ArcadeRow("串门未开启","正式赛需开启串门",2,"开启",1,action: enableVisits))
            } else if !busy && s.visitDoorMode.staysHome {
                rows.append(ArcadeRow("不合群模式","换个模式参加比赛",2,"设置") { [settings] in settings(.interaction) })
            } else if !busy {
                // Friend.power is the local duel stat. Only the server snapshot supplies ranked power.
                for f in cloud.friends where f.online && f.ranked == true && !occupied.contains(f.id) {
                    rows.append(ArcadeRow(f.name,state.championPeer == f.id ? "八角笼之王" : "@"+f.username,
                                         state.championPeer == f.id ? 8 : avatar(String(f.id)),"挑战",1) { [ranked] in
                        ranked.performAction(["op":"challenge","peer":f.id])
                    })
                }
            }
            if rows.isEmpty { rows.append(ArcadeRow("暂无可挑战好友","邀请好友上线",3,"好友",action: social)) }
            if let last = state.last { rows.append(ArcadeRow("最近一场","正式赛战报",6,"回放",action:command("read",last))) }
        }
        return rows
    }
}
