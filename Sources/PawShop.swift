import AppKit
import ArcadeArt

// Each store is either a guest save or one specific Xiaoju account. Only server
// snapshots populate an account wallet. Outbox acknowledgements share the save.
final class PawShop: NSObject, NSWindowDelegate {
    private struct Report: Decodable {
        let id: String
        let winner, red, blue, fish, coins: Int
        let at: Double
        let minority: Bool?
        var title: String {
            let team = winner == 0 ? "红方" : "蓝方"
            return team + "获胜  ·  \(red) : \(blue) 条" + (minority == true ? "  ✦ 少数派" : "")
        }
    }
    private struct Entry: Decodable {
        let kind, item: String
        let ts: Double
        let delta, balance: Int
        var label: String {
            switch kind {
            case "print": return "冲印照片"
            case "use": return HomeProfile.Treat(rawValue:item)?.name ?? "材料特效"
            case "buy","legacyUpgrade": return HomeProfile.catalog.first { $0.key == item }?.name ?? (item == "cushion" ? "窗台软垫" : "纸箱隧道")
            case "fish": return "购买正式鱼干 ×\(item)"
            case "stamp": return "集齐五枚爪印"
            case "arena": return "八角笼 · " + item.prefix(6)
            case "race": return "破坏赛 · 参赛与首胜"
            case "raceBet": return "破坏赛押注 · " + item.prefix(6)
            case "frame": return "装裱战报"
            case "collect": return "收藏战报"
            default: return ["open":"初次打开小家","care":"照顾小猫","catch":"钓鱼","play":"陪玩",
                             "tend":"照料小家","mouse":"捕鼠","caught":"成功捕鼠","trip":"探险"][item] ?? "小家活动"
            }
        }
    }
    private struct Reply: Decodable {
        let wallet: PawWallet
        let entries: [Entry]?
        let reports: [Report]?
        let saved, frames: [String]?
    }
    private final class ShopPanel: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) {
            if let parent = sheetParent { parent.endSheet(self,returnCode:.cancel) }
            else { performClose(sender) }
        }
        override func performClose(_ sender: Any?) {
            if attachedSheet == nil { close() }
        }
    }
    private final class Canvas: NSView {
        override var isFlipped: Bool { true }
        var art: (CCSkin)->Void = { _ in }
        var draggable = false
        override func mouseDown(with event: NSEvent) {
            if draggable { window?.performDrag(with:event) }
        }
        override func draw(_ rect: NSRect) {
            art(ArcadeView.skin(Int32(CatSettings.shared.shortcutTheme)))
        }
    }
    private final class List: NSView { override var isFlipped: Bool { true } }
    private final class Action: NSButton {
        var callback: () -> Void = {}
        var drawButton: ((CCSkin,Bool)->Void)?
        var hovered = false { didSet { needsDisplay = true } }
        private var area: NSTrackingArea?
        override var isFlipped: Bool { true }
        override func resetCursorRects() { if isEnabled { addCursorRect(bounds,cursor:.pointingHand) } }
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            let next = NSTrackingArea(rect:.zero,options:[.activeAlways,.inVisibleRect,.mouseEnteredAndExited],owner:self)
            addTrackingArea(next)
            area = next
        }
        override func mouseEntered(with event: NSEvent) { hovered = isEnabled }
        override func mouseExited(with event: NSEvent) { hovered = false }
        override func draw(_ rect: NSRect) {
            drawButton?(ArcadeView.skin(Int32(CatSettings.shared.shortcutTheme)), hovered || isHighlighted)
        }
        @objc func invoke() { callback() }
    }
    private static func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
                             _ size: CGFloat, _ color: UInt32, strong: Bool = false, center: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        style.alignment = center ? .center : .left
        let font = NSFont.systemFont(ofSize:size,weight:strong ? .heavy : .medium)
        let attr: [NSAttributedString.Key:Any] = [.font:font,.foregroundColor:ArcadeView.color(color),.paragraphStyle:style]
        let str = value as NSString
        let h = ceil(str.size(withAttributes:attr).height)
        str.draw(in:NSRect(x:x,y:(y-h/2).rounded(),width:width,height:h+2),withAttributes:attr)
    }
    private static func picture(_ skin: CCSkin, _ item: Int, _ x: CGFloat, _ y: CGFloat, _ scale: CGFloat) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.saveGState()
        c.translateBy(x:x,y:y)
        c.scaleBy(x:scale,y:scale)
        ccMarketProduct(skin,0,0,Int32(item))
        c.restoreGState()
    }
    private typealias Control = (String,Bool,()->Void)
    private func addButton(_ parent: NSView,_ frame: NSRect,_ control: Control,primary: Bool = false,
                           custom: ((CCSkin,Bool)->Void)? = nil) {
        let b = Action(title:control.0,target:nil,action:nil)
        b.isBordered = false
        b.target = b
        b.action = #selector(Action.invoke)
        b.callback = control.2
        b.isEnabled = control.1
        b.toolTip = control.0
        b.setAccessibilityLabel(control.0)
        b.frame = frame
        let title = control.0, enabled = control.1, w = frame.width, h = frame.height
        b.drawButton = custom ?? { s,hot in
            let p = ccMarketColors(s.theme)
            ccMarketTile(s,2,2,Int32(w)-6,Int32(h)-7,primary ? 1:0,hot ? 1:0,enabled ? 0:1)
            let color = !enabled ? p.soft : primary && !hot ? p.buttonInk : p.ink
            Self.text(title,0,h/2-1,w-1,13,color,strong:true,center:true)
        }
        parent.addSubview(b)
    }
    func refreshLayout() { render() }
    func refreshStyle() {
        if window?.isVisible == true && currentTheme != CatSettings.shared.shortcutTheme { render() }
    }
    private var currentTheme = -1
    private var selected = 0
    private static let navigation = [0,4,5,7,1,6,2,3]
    private static let titles = ["家具","小鱼干","战报","收支","升级","主题","相册","手作"]
    private static let sections = ["家具货架","正式小鱼干","八角笼战报","爪币流水","家具升级","小窝主题","小窝相册","材料与手作"]
    private static let icons = [2,13,12,15,11,5,14,4]
    private let store: HomeStore
    private let cloud: CloudVisitClient
    private var server: PawWallet?
    private var history: Reply?
    private var sending = false, buying = false, loading = false
    private var retryAfter = Date.distantPast
    private var notice = ""
    private var fish = 0
    private var window: NSPanel?
    private var display: NSPanel?
    private var preview: NSPanel?
    private var renderedTab = -1
    private var revealed = Set<String>()
    private func stopPreview() {
        if let layout = layout?(), layout.previewTheme != nil { layout.refreshDecor() }
    }
    func windowWillClose(_ notification: Notification) {
        stopPreview()
        preview?.orderOut(nil)
    }
    private func tryFurniture(_ icon: NSImage, _ id: Furniture) {
        guard let window, let layout = layout?(), !layout.unlocked(id) else { return }
        let image = NSImageView(image:icon)
        image.imageScaling = .scaleProportionallyUpOrDown
        let size = icon.representations.first?.size ?? icon.size
        let panel = preview ?? NSPanel(contentRect:NSRect(origin:.zero,size:size),
            styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.setContentSize(size)
        panel.contentView = image
        panel.setFrameOrigin(NSPoint(x:window.frame.minX-size.width-18,y:window.frame.minY+24))
        panel.setFrame(panel.constrainFrameRect(panel.frame,to:window.screen),display:true)
        preview = panel
        panel.orderFrontRegardless()
        message("正在试摆" + id.title + " · 可拖动，切换页面后自动收起")
    }

    private let date = DateFormatter()
    var layout: (() -> FurnitureLayout?)?
    var changed: (() -> Void)?
    var notify: ((String) -> Void)?
    private var profile: HomeProfile { store.profile }
    private var uid: Int? { profile.wallet.account }

    init(_ store: HomeStore, cloud: CloudVisitClient) {
        self.store = store
        self.cloud = cloud
        super.init()
        date.dateFormat = "MM/dd HH:mm"
        date.timeZone = TimeZone(secondsFromGMT: 28800)
        store.showShop = { [weak self] in self?.show($0) }
        store.buyWindow = { [weak self] item in self?.purchase("buy", item) }
        store.didChange = { [weak self] in
            DispatchQueue.main.async {
                self?.changed?()
                if let layout = self?.layout?() { layout.refreshDecor(preview:layout.previewTheme) }
                self?.render()
                self?.flush()
            }
        }
    }
    var isVisible: Bool { window?.isVisible == true }
    func hideShop() {
        if let sheet = window?.attachedSheet { window?.endSheet(sheet,returnCode:.cancel) }
        window?.close()
    }
    func close() {
        hideShop()
        display?.close()
    }
    func receive(_ state: BattleState) {
        guard let wallet = state.wallet, let uid, uid == cloud.user?.id else { return }
        let previous = server
        let results = state.matches.filter { $0.winnerSide != nil && ($0.endsAt ?? 0) <= state.now }
        if let result = results.first(where: { !revealed.contains($0.id) && state.now - ($0.endsAt ?? 0) < 4 }),
           let winner = result.winnerSide { layout?()?.celebrate(winner) }
        revealed = Set(results.map(\.id))
        if previous != wallet || state.fish != fish {
            fish = state.fish
            sync(wallet)
            if let previous, wallet.seq > previous.seq, wallet.balance > previous.balance,
               profile.wallet.pending.isEmpty, wallet.earned == previous.earned, wallet.opened == previous.opened {
                notify?("八角笼奖励 +\(wallet.balance - previous.balance) 爪币")
            }
            render()
            if window?.isVisible == true && (2...3).contains(selected) && history?.wallet.seq != wallet.seq { fetchHistory() }
        }
        flush()
    }
    private func sync(_ value: PawWallet, ack: String? = nil) {
        guard let uid, cloud.user?.id == uid else { return }
        let current = server.map { $0.seq > value.seq ? $0 : value } ?? value
        let before = profile
        do {
            try store.sync(balance:current.balance,earned:current.earned,stamps:current.stamps,items:current.items,ack:ack)
            server = current
            if let key = before.wallet.wish, let goal = HomeProfile.catalog.first(where: { $0.key == key }),
               before.balance < goal.cost, current.balance >= goal.cost {
                notify?(goal.name + "已攒够 · 去小家商店看看")
            }
        } catch { message("小家保存失败，联网后重试同步") }
    }
    private func send(_ body: [String:Any], completion: @escaping (Result<Reply,Error>)->Void) {
        guard let uid, cloud.user?.id == uid, cloud.connected else {
            completion(.failure(URLError(.notConnectedToInternet))); return
        }
        cloud.battleCommand(body) { [weak self] result in
            guard let self, self.cloud.user?.id == uid else { return }
            completion(result.flatMap { data in Result { try JSONDecoder().decode(Reply.self,from:data) } })
        }
    }
    private func flush() {
        guard !sending, server != nil, cloud.connected, Date() >= retryAfter else { return }
        if let order = profile.wallet.order {
            guard server?.craftVersion == 1 else { return }
            sending = true
            send(["op":"paw","kind":order.kind,"item":order.item,"event":order.id]) { [weak self] result in
                guard let self else { return }
                self.sending = false
                self.retryAfter = Date().addingTimeInterval(15)
                do {
                    switch result {
                    case .success(let reply):
                        let w = self.server.map { $0.seq > reply.wallet.seq ? $0 : reply.wallet } ?? reply.wallet
                        try self.store.finishOrder(order.id,wallet:(w.balance,w.earned,w.stamps,w.items))
                        self.server = w
                        self.message(self.profile.latest)
                    case .failure(let error):
                        let e = error as NSError
                        guard e.domain == "CoolCat.Cloud", [400,409].contains(e.code) else { return }
                        try self.store.finishOrder(order.id,wallet:nil)
                        self.message(e.localizedDescription)
                    }
                    self.retryAfter = .distantPast
                } catch { self.message("订单回执保存失败，将自动重试") }
            }
            return
        }
        guard let event = profile.wallet.pending.first else { return }
        sending = true
        send(["op":"paw","kind":"activity","item":event.kind,"event":event.id]) { [weak self] result in
            guard let self else { return }
            self.sending = false
            if case let .success(reply) = result { self.sync(reply.wallet,ack:event.id) }
            // A command schedules a poll, which must not immediately re-submit a failed event.
            if self.profile.wallet.pending.first?.id == event.id {
                self.retryAfter = Date().addingTimeInterval(15)
            }
        }
    }
    private func fetchHistory() {
        guard uid != nil, !loading, cloud.connected else { return }
        loading = true
        send(["op":"paw","kind":"history"]) { [weak self] result in
            guard let self else { return }
            self.loading = false
            switch result {
            case .success(let reply):
                self.history = reply
                self.sync(reply.wallet)
            case .failure(let error): self.notice = error.localizedDescription
            }
            self.render()
        }
    }
    private func message(_ value: String) {
        notice = value
        if window?.isVisible == true { render() } else { notify?(value) }
    }
    private func purchase(_ kind: String, _ item: String) {
        guard !buying, profile.wallet.order == nil else { message("上一笔订单确认中"); return }
        stopPreview()
        preview?.orderOut(nil)
        if uid == nil {
            guard kind == "buy" else { return }
            apply(.purchase(item))
            if profile.wallet.items.contains(item), let id = Furniture(rawValue:item) { layout?()?.placePurchased(id) }
            return
        }
        guard cloud.connected, cloud.user?.id == uid else { message("请连接小聚后再购买"); return }
        buying = true
        let event = UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"")
        var requestKind = kind
        if kind == "buy", let upgrade = HomeProfile.upgrades.first(where: { $0.key == item }),
           profile.wallet.items.contains(upgrade.base), server?.items.contains(upgrade.base) == false {
            requestKind = "legacyUpgrade"
        }
        let body = ["op":"paw","kind":requestKind,"item":item,"event":event]
        func submit(_ retry: Bool) {
            send(body) { [weak self] result in
                guard let self else { return }
                if retry, case let .failure(error) = result, error is URLError {
                    submit(false)
                    return
                }
                self.buying = false
                switch result {
                case .failure(let error):
                    self.message(error is URLError ? "暂未收到回执，请先在收支页核对结果" : error.localizedDescription)
                case .success(let reply):
                    self.sync(reply.wallet)
                    if kind == "buy", let id = Furniture(rawValue:item) { self.layout?()?.placePurchased(id) }
                    self.message(kind == "fish" ? "正式鱼干 +\(item) 条" : kind == "collect" ? "战报已收藏" :
                        kind == "frame" ? "装裱成功 · 可在桌面展示" : "购买成功")
                    if kind == "collect" || kind == "frame" { self.fetchHistory() }
                }
            }
        }
        submit(true)
    }

    private func confirm(_ title: String, _ detail: String, button: String = "确认购买", picture: NSImage? = nil, _ action: @escaping () -> Void) {
        guard let window, window.attachedSheet == nil else { return }
        let height: CGFloat = picture == nil ? 210:400
        let frame = NSRect(x:0,y:0,width:438,height:height)
        let sheet = ShopPanel(contentRect:frame,styleMask:.borderless,backing:.buffered,defer:false)
        sheet.isOpaque = false
        sheet.backgroundColor = .clear
        sheet.isReleasedWhenClosed = false
        let canvas = Canvas(frame:frame)
        sheet.contentView = canvas
        canvas.art = { s in
            let c = ccMarketColors(s.theme)
            ccRound(s,3,3,431,Int32(height)-7,18,c.base,c.edge,2)
            ccMarketCat(s,22,18,0)
            Self.text(title,108,47,314,18,c.ink,strong:true)
            if let picture {
                picture.draw(in:NSRect(x:64,y:85,width:310,height:187),from:.zero,operation:.sourceOver,
                             fraction:1,respectFlipped:true,hints:nil)
            }
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineSpacing = 4
            (detail as NSString).draw(in:NSRect(x:19,y:height-120,width:400,height:66),
                withAttributes:[.font:NSFont.systemFont(ofSize:14,weight:.medium),
                                .foregroundColor:ArcadeView.color(c.ink),.paragraphStyle:style])
        }
        addButton(canvas,NSRect(x:56,y:height-62,width:144,height:43),("取消",true,{ [weak sheet] in
            if let sheet { sheet.sheetParent?.endSheet(sheet,returnCode:.cancel) }
        }))
        (canvas.subviews.last as? NSButton)?.keyEquivalent = "\r"
        addButton(canvas,NSRect(x:211,y:height-62,width:171,height:43),(button,true,{ [weak sheet] in
            if let sheet { sheet.sheetParent?.endSheet(sheet,returnCode:.OK) }
        }),primary:true)
        window.beginSheet(sheet) { result in
            if result == .OK { action() }
        }
    }
    private var canOrder: Bool {
        !buying && profile.wallet.order == nil && (uid == nil || (cloud.connected && server?.craftVersion == 1))
    }
    private func order(_ item: String, _ title: String, _ detail: String, picture: NSImage? = nil) {
        confirm(title,detail,picture:picture) { [weak self] in
            guard let self, self.canOrder else { return }
            self.apply(.localOrder(item))
        }
    }
    private func apply(_ action: HomeProfile.Action) {
        do {
            try store.apply(action,revision:profile.revision)
            if case .wish(let key) = action {
                message(key == nil ? "已取消心愿" : (profile.wishText ?? "已设置心愿"))
            } else { message(profile.latest) }
        } catch { message((error as? HomeProfile.Failure)?.rawValue ?? "存档未能保存") }
    }
    private func selectTab() {
        stopPreview()
        preview?.orderOut(nil)
        notice = ""
        if (2...3).contains(selected) { fetchHistory() }
        render()
    }
    func show(_ tab: Int) {
        cloud.refresh()
        guard Self.titles.indices.contains(tab) else { return }
        if window == nil {
            let w = ShopPanel(contentRect:NSRect(x:0,y:0,width:764,height:562),
                            styleMask:[.borderless],backing:.buffered,defer:false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = true
            w.isReleasedWhenClosed = false
            w.title = "小窝商店"
            w.contentView = Canvas(frame:w.contentView!.bounds)
            w.delegate = self
            w.level = .floating
            w.hidesOnDeactivate = false
            w.center()
            window = w
        }
        selected = tab
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        selectTab()
    }

    private func render() {
        guard let w = window, w.isVisible, let view = w.contentView as? Canvas else { return }
        let prior = view.subviews.compactMap { $0 as? NSScrollView }.first
        let offset = renderedTab == selected ? prior?.contentView.bounds.origin.y ?? 0 : 0
        renderedTab = selected
        currentTheme = CatSettings.shared.shortcutTheme
        view.subviews.forEach { $0.removeFromSuperview() }
        let p = profile, progress = p.wallet, tab = selected
        let shopInfo = uid == nil ? "本机钱包" : cloud.connected ? "小聚钱包" : "小聚 · 离线"
        let footer = ["点击心形设置心愿，所有家具永久保留","8 币一条，每日限购 3 条。首次使用不足 5 条时补足，购买不会自动下注。","收藏免费，每张战报只需装裱一次","最近 100 笔收支，按北京时间显示",
                      "升级会解锁新造型与互动，不影响日常奖励","整套应用或逐件混搭，可随时恢复原色","照片保存在本机，冲印后可反复展示","捕鼠得纸板，重复鱼换鱼料，探险可带回猫草"]
        let status = progress.order != nil ? "订单确认中 · 联网后自动重试" : !notice.isEmpty && notice != p.wishText ? notice :
            !progress.pending.isEmpty ? "有 \(progress.pending.count) 项互动待同步" : footer[tab]
        view.draggable = true
        view.art = { skin in
            let c = ccMarketColors(skin.theme)
            let ink = skin.theme == 0 ? UInt32(0xffffff) : c.ink
            ccMarketPanel(skin,764,562,0)
            ccMarketHeader(skin,Int32(progress.earned),Int32(progress.stamps))
            Self.text("小窝商店",112,53,194,26,ink,strong:true)
            Self.text(p.wishText ?? shopInfo,113,80,204,13,ink)
            Self.text("\(p.balance) 爪币",364,62,89,p.balance < 10000 ? 16:13,ink,strong:true)
            Self.text("今日  \(progress.earned) / 24",476,53,104,13,ink,strong:true)
            Self.text("爪印  \(progress.stamps) / 5",590,53,104,13,ink,strong:true)
            Self.text(Self.sections[tab],165,130,223,19,c.ink,strong:true)
            let count = tab==0 ? "已拥有 \(HomeProfile.goods.filter { progress.items.contains($0.key) }.count) / \(HomeProfile.goods.count)" :
                tab==4 ? "已升级 \(HomeProfile.upgrades.filter { progress.items.contains($0.key) }.count) / 12" : ""
            Self.text(count,460,131,112,12,c.soft,center:true)
            ccMarketStar(skin,171,536,6,c.awning)
            Self.text(status,187,536,548,13,c.soft)
        }
        view.needsDisplay = true
        view.toolTip = shopInfo + " · 每日赚满 10 枚日常爪币盖 1 枚爪印，集齐 5 枚得 20 爪币"
        addButton(view,NSRect(x:706,y:42,width:42,height:42),("关闭商店",true,{ [weak self] in self?.window?.close() })) { s,hot in
            let c = ccMarketColors(s.theme)
            ccMarketTile(s,4,3,32,31,0,hot ? 1:0,0)
            Self.text("×",1,18,38,23,c.ink,strong:true,center:true)
        }
        for (i,key) in Self.navigation.enumerated() {
            let title = Self.titles[key]
            let frame = NSRect(x:18,y:121+i*47,width:124,height:44)
            addButton(view,frame,(title,true,{ [weak self] in self?.show(key) })) { s,hot in
                let c = ccMarketColors(s.theme)
                if tab==key || hot { ccMarketTile(s,3,3,116,36,tab==key ? 1:0,hot ? 1:0,0) }
                if key==3 { ccMarketCoin(s,15,8) }
                else { Self.picture(s,Self.icons[key],13,9,0.41) }
                Self.text(title,52,21,68,15,tab==key && !hot ? c.buttonInk:c.ink,strong:true)
            }
        }
        let scroll = NSScrollView(frame:NSRect(x:158,y:151,width:597,height:359))
        let list = List()
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        scroll.documentView = list
        view.addSubview(scroll)
        var y: CGFloat = 0
        func wishAction(_ key: String) -> Control {
            let wished = progress.wish == key
            return (wished ? "取消心愿" : "设心愿",true,{ [weak self] in self?.apply(.wish(wished ? nil : key)) })
        }
        var index = 0
        func row(_ title: String, _ note: String = "", _ controls: [Control] = [], icon: NSImage? = nil) {
            let i = index
            index += 1
            let art = tab==4 && i<12 ? i : Self.icons[tab]
            let card = Canvas(frame:NSRect(x:4,y:y+2,width:575,height:85))
            let n = controls.count
            card.art = { s in
                let c = ccMarketColors(s.theme)
                ccMarketTile(s,2,2,567,76,0,0,0)
                let x: CGFloat = tab==6 && icon != nil ? 108 : 76
                if let icon {
                    let scale = min((x-25)/max(1,icon.size.width),51/max(1,icon.size.height))
                    let size = NSSize(width:icon.size.width*scale,height:icon.size.height*scale)
                    let dst = NSRect(x:(x-size.width)/2,y:40-size.height/2,width:size.width,height:size.height)
                    icon.draw(in:dst,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
                } else if tab==3 { ccMarketCoin(s,25,25) }
                else if tab==1 && (1...3).contains(i) {
                    for j in 0..<i { Self.picture(s,13,18+CGFloat(j*5),CGFloat(25+j*10)-CGFloat(i-1)*5,0.56) }
                } else { Self.picture(s,tab==7 ? [4,0,5,1,13,11][i%6] : art,13,18,0.74) }
                let width = 550-x-95*CGFloat(n)
                Self.text(title,x,note.isEmpty ? 40:28,width,15,c.ink,strong:true)
                Self.text(note,x,52,width,12,c.soft)
            }
            card.toolTip = title+"  "+note
            list.addSubview(card)
            for (j,control) in controls.reversed().enumerated() {
                addButton(card,NSRect(x:464-j*95,y:21,width:91,height:38),control,primary:j==0)
            }
            y += 90
        }
        func product(_ item: String, _ title: String, _ note: String, _ price: Int?, _ icon: NSImage?,
                     _ controls: [Control], wish: Control?) {
            let i = index
            index += 1
            let card = Canvas(frame:NSRect(x:2+(i%3)*194,y:2+(i/3)*181,width:190,height:176))
            y = card.frame.maxY+3
            let product = HomeProfile.upgrades.firstIndex { $0.base == item } ?? 12
            let hint = controls.count
            card.art = { s in
                let c = ccMarketColors(s.theme)
                ccMarketTile(s,3,3,181,166,0,0,0)
                ccMarketWell(s,10,10,Int32(i%3))
                if let icon {
                    let k = min(98/max(1,icon.size.width),65/max(1,icon.size.height))
                    let w = icon.size.width*k,h = icon.size.height*k
                    icon.draw(in:NSRect(x:94-w/2,y:48-h/2,width:w,height:h),from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
                } else { Self.picture(s,product,58,16,1) }
                Self.text(title,9,101,170,15,c.ink,strong:true,center:true)
                if let price {
                    Self.text("\(price) 爪币",9,122,170,13,c.soft,strong:true,center:true)
                } else {
                    Self.text(note,9,120,170,12,c.soft,center:true)
                }
                if hint==0 { Self.text("已拥有",9,148,170,13,c.soft,strong:true,center:true) }
            }
            card.toolTip = title+"  "+note
            list.addSubview(card)
            if let wish {
                let on = progress.wish == item
                addButton(card,NSRect(x:143,y:11,width:33,height:33),wish) { s,hot in
                    let c = ccMarketColors(s.theme)
                    ccRound(s,2,2,27,27,14,c.card,c.edge,1)
                    Self.text(on || hot ? "♥":"♡",0,15,31,19,on || hot ? 0xd73860:c.soft,strong:true,center:true)
                }
            }
            for (j,control) in controls.enumerated() {
                let width = controls.count==1 ? 156 : j==0 ? 60:92
                let x = controls.count==1 ? 16 : j==0 ? 16:80
                addButton(card,NSRect(x:x,y:132,width:width,height:33),control,primary:j==controls.count-1)
            }
        }
        let layout = layout?()
        switch selected {
        case 0:
            for item in HomeProfile.goods {
                let key = item.key
                let id = Furniture(rawValue:key)
                let icon = id.flatMap { layout?.thumbnail($0) }
                if progress.items.contains(key) {
                    if let layout, let id {
                        let visible = layout.visible(id)
                        product(key,item.name,"已拥有",nil,icon,[(visible ? "收起" : "摆放",true,{ [weak self, weak layout] in
                            layout?.setVisible([id],!visible); self?.render()
                        })],wish:nil)
                    } else {
                        product(key,item.name,id == nil ? "可同时展示三张" : "在桌面小家摆放",nil,icon,[],wish:nil)
                    }
                    continue
                }
                var controls: [Control] = []
                if let icon, let id {
                    controls.append(("试摆",true,{ [weak self] in self?.tryFurniture(icon,id) }))
                }
                product(key,item.name,"\(item.cost) 爪币",item.cost,icon,controls + [
                    (p.balance >= item.cost ? "购买" : "差 \(item.cost-p.balance) 币",p.balance >= item.cost,{ [weak self] in
                        self?.confirm("购买\(item.name)？","消耗 \(item.cost) 爪币，购买后剩余 \(p.balance-item.cost) 币。") { [weak self] in
                            self?.purchase("buy",key)
                        }
                    })],wish:wishAction(key))
            }
        case 7:
            for treat in HomeProfile.Treat.allCases {
                let count = p.availableMaterial(treat.material)
                var info = [HomeProfile.Treat.paper:"小猫追逐一次",.bubbles:"鱼群聚拢 30 分钟",.bouquet:"召来一次稀有蝶"][treat]!
                let ready = treat == .paper && progress.paperReady == true || treat == .bouquet && progress.bouquetReady == true
                if ready { info = "待桌面小猫空闲后使用" }
                if treat == .bubbles, let until = progress.bubblesUntil, until > Date() { info = "至 " + date.string(from:until) }
                let needsGarden = treat == .bouquet && !p.ownsBase("garden")
                if needsGarden { info = "需要花盆" }
                let note = "\(treat.material.name) \(count)/6 · " + info
                row(treat.name,note,[("\(treat.cost) 币制作",canOrder && !ready && !needsGarden && count>0 && p.balance>=treat.cost,{ [weak self] in
                    self?.order(treat.rawValue,"制作" + treat.name + "？","消耗 \(treat.cost) 爪币和 1 份\(treat.material.name)。" + info)
                })])
            }
            row("纸板 \(p.inventory[.board,default:0])/6 · 鱼料 \(p.inventory[.feed,default:0])/6 · 猫草 \(p.inventory[.grass,default:0])/6",
                "折纸球消耗 1 份纸板",[("折纸球",p.availableMaterial(.board)>0,{[weak self] in self?.apply(.fold)})])
            if let spare = p.spareCatch {
                let full = p.inventory[.feed,default:0] >= 6
                row("重复渔获 · " + spare.name,full ? "鱼料已满" : "消耗这条鱼，保留图鉴",[("换鱼料",!full,{ [weak self] in
                    self?.apply(.makeFeed(spare.id))
                })])
            }
            if let trip = p.trip {
                let full = p.inventory[trip.reward,default:0] >= 6
                row("探险 · \(trip.reward.name)",full ? "已满，收取时放弃新增" : "返回时间 " + date.string(from:trip.due),
                    [("收取",trip.due <= Date(),{ [weak self] in self?.apply(.returnFromTrip(trip.id,discardOverflow:full)) })])
            } else {
                row("探险","10 分钟后带回材料",[("找纸板",true,{ [weak self] in self?.apply(.depart(.board)) }),
                                     ("找猫草",true,{ [weak self] in self?.apply(.depart(.grass)) })])
            }
        case 1:
            if let wallet = server {
                let left = wallet.limit - wallet.bought
                row("正式鱼干罐 · \(fish) 条","今日还可买 \(left) 条 · 正式赛奖励 \(wallet.bets)/2 场")
                for count in 1...3 {
                    let cost = wallet.price*count
                    let after = wallet.balance-cost
                    var detail = "购买后剩余 \(after) 爪币 · 鱼干 \(fish+count) 条"
                    if count>left { detail = "超过今日剩余额度" }
                    else if after<0 { detail = "还差 \(-after) 爪币" }
                    row("小鱼干 × \(count)",detail,[("\(cost) 币购买",count<=left && after>=0 && cloud.connected,{ [weak self] in
                        guard let self else { return }
                        var summary = "\(detail) · 今日还可买 \(left-count) 条"
                        if let goal = HomeProfile.catalog.first(where:{$0.key == progress.wish}) {
                            summary += "。距离\(goal.name)还差 \(max(0,goal.cost-after)) 币。"
                        }
                        self.confirm("花 \(cost) 爪币购买 \(count) 条正式鱼干？",summary) { [weak self] in
                            self?.purchase("fish",String(count))
                        }
                    })])
                }

            } else { row("正式鱼干需要小聚账号","登录支持账号钱包的小聚后购买，保留本机存档。") }
        case 2:
            let reports = history?.reports ?? []
            if reports.isEmpty { row(uid == nil ? "请先登录小聚" : "暂无战报","参加比赛或加入直播，揭晓后可在这里收藏。") }
            let saved = history?.saved ?? [], frames = history?.frames ?? []
            if display?.isVisible == true { row("战报展示中","",[("收起",true,{[weak self] in self?.display?.orderOut(nil); self?.render()})]) }
            for r in reports {
                let stamp = date.string(from:Date(timeIntervalSince1970:r.at))
                let text = "\(stamp)  ·  鱼干 \(r.fish)  ·  爪币 +\(r.coins)"
                if frames.contains(r.id) {
                    row(r.title,text,[("桌面展示",true,{ [weak self] in self?.showFrame(r) })])
                } else if saved.contains(r.id) {
                    row(r.title,text,[("装裱 12 币",p.balance>=12,{ [weak self] in
                        self?.confirm("将这场战报装裱为相框？","花费 12 爪币，之后可重复展示。") { [weak self] in self?.purchase("frame",r.id) }
                    })])
                } else {
                    row(r.title,text,[("收藏",true,{ [weak self] in self?.purchase("collect",r.id) })])
                }
            }
        case 4:
            for upgrade in HomeProfile.upgrades {
                guard let id = Furniture(rawValue:upgrade.base) else { continue }
                let owned = p.ownsBase(upgrade.base)
                let acquired = progress.items.contains(upgrade.key)
                let possible = p.balance >= upgrade.cost
                let name = owned ? upgrade.name : id.title + " · 未拥有"
                let detail = owned ? upgrade.detail : "先解锁" + id.title + "，再升级为" + upgrade.name
                var actions: [Control] = []
                if !owned {
                    actions.append(("去家具页",true,{ [weak self] in self?.show(0) }))
                } else if !acquired {
                    actions.append(wishAction(upgrade.key))
                    actions.append(("\(upgrade.cost) 币升级",possible,{ [weak self] in
                        self?.confirm("将\(id.title)升级为\(upgrade.name)？",
                                      "\(upgrade.detail)。花费 \(upgrade.cost) 爪币，剩余 \(p.balance-upgrade.cost) 币。") { [weak self] in
                            self?.purchase("buy",upgrade.key)
                        }
                    }))
                }
                row(acquired && owned ? name + "  ✓ 已升级" : name,detail,actions,icon:layout?.thumbnail(id))
            }
        case 5:
            for theme in HomeProfile.themes {
                let key = theme.key
                let owned = progress.items.contains(key)
                let trying = layout?.previewTheme == key
                var controls: [Control] = []
                if let layout {
                    controls.append((trying ? "结束试用" : "试用",true,{ [weak self,weak layout] in
                        layout?.refreshDecor(preview:trying ? nil : key)
                        self?.message(trying ? "已恢复原有搭配" : "正在试用" + theme.name + " · 离开主题页自动恢复")
                    }))
                }
                if owned {
                    controls.append(("整套应用",true,{ [weak self] in
                        self?.stopPreview()
                        self?.apply(.style(key,base:nil))
                    }))
                } else {
                    controls.append(wishAction(key))
                    controls.append(("\(theme.cost) 币购买",p.balance >= theme.cost,{ [weak self] in
                        self?.confirm("购买" + theme.name + "？","花费 \(theme.cost) 爪币，剩余 \(p.balance-theme.cost) 币。适用于全部 12 件家具，未拥有的家具解锁后可用。") { [weak self] in
                            self?.purchase("buy",key)
                        }
                    }))
                }
                let detail = key == "theme.night" ? "鱼缸与猫窝赛果灯" : key == "theme.forest" ? "松绿 · 浆果与新叶" : "暖杏 · 奶油雏菊"
                row(theme.name + (owned ? "  ✓" : ""),detail,controls,icon:Self.sample(key))
            }
            for piece in [HomeProfile.Furniture.cushion,.tunnel] where p.owned.contains(piece) {
                let bed = piece == .cushion
                let enabled = progress.windowStyles?.contains(piece) == true
                row(piece.name,bed ? "窗口外观 · 适用猫窝" : "窗口外观 · 需拥有猫隧道",[
                    (enabled ? "恢复" : "应用",p.ownsBase(bed ? "bed" : "tunnel"),{ [weak self] in
                        self?.apply(.windowStyle(piece,!enabled))
                    })])
            }
            let styles = HomeProfile.themes.filter { progress.items.contains($0.key) }
            if styles.isEmpty {
                row("适用全部 12 件家具",layout == nil ? "在桌面小家中打开商店可以试用。" : "试用只影响当前展示，购买后可以混搭。")
            } else {
                if progress.items.contains("theme.night") {
                    let off = progress.mutedLights == true
                    row("赛果灯","比赛揭晓后亮 3 秒 · 减少动态效果时关闭",[(off ? "开启" : "关闭",true,{ [weak self] in self?.apply(.muteLights(!off)) })])
                }
                row("逐件混搭","点击切换已拥有的主题和原色",[("全部原色",true,{ [weak self] in
                    self?.stopPreview()
                    self?.apply(.style(nil,base:nil))
                })])
                for id in Furniture.allCases where p.ownsBase(id.rawValue) {
                    let current = styles.firstIndex { $0.key == p.style(id.rawValue) }
                    let next = (current ?? -1)+1
                    let key = next < styles.count ? styles[next].key : nil
                    row(id.title,current.map { styles[$0].name } ?? "原色",[("切换",true,{ [weak self] in
                        self?.stopPreview()
                        self?.apply(.style(key,base:id.rawValue))
                    })],icon:layout?.thumbnail(id))
                }
            }
        case 6:
            row("小家相册 · \(p.photos.count)/100",layout == nil ? "打开桌面小家后可拍照" : "只取小家画面，不拍摄其他窗口",[("拍照",layout != nil && p.photos.count < 100,{ [weak self] in self?.takePhoto() })])
            if display?.isVisible == true { row("相框展示中","",[("收起",true,{[weak self] in self?.display?.orderOut(nil); self?.render()})]) }
            for shot in p.photos {
                guard let url = store.photoURL(shot.id) else { continue }
                let picture = NSImage(byReferencing:url)
                var controls: [Control] = []
                if shot.framed {
                    controls.append(("桌面展示",picture.isValid,{ [weak self] in self?.showPhoto(shot,picture) }))
                } else {
                    controls.append(("移除",p.wallet.order?.item != shot.id,{ [weak self] in
                        self?.confirm("移除这张照片？","将从本机相册永久移除。",button:"移除") { [weak self] in
                            self?.apply(.discardPhoto(shot.id))
                            if self?.profile.photos.contains(where: { $0.id == shot.id }) == false { try? FileManager.default.removeItem(at:url) }
                        }
                    }))
                    controls.append(("冲印 12 币",canOrder && p.balance>=12 && picture.isValid,{ [weak self] in
                        self?.order(shot.id,"冲印这张照片？","花费 12 爪币，之后可在桌面展示。",picture:picture)
                    }))
                }
                row(shot.name,picture.isValid ? date.string(from:shot.date) : "未找到本机原图",controls,icon:picture)
            }
        default:
            if uid == nil {
                for entry in p.ledger.reversed() { row(entry.label,"\(entry.day)  ·  \(entry.delta) 币  ·  余额 \(entry.balance)") }
            } else {
                for entry in history?.entries ?? [] {
                    row(entry.label,date.string(from:Date(timeIntervalSince1970:entry.ts))+"  ·  \(entry.delta) 币  ·  余额 \(entry.balance)")
                }
            }
            if y==0 { row("暂无收支记录") }
        }
        list.frame = NSRect(x:0,y:0,width:580,height:max(y,359))
        let end = max(0,y-359)
        list.scroll(NSPoint(x:0,y:min(offset,end)))
        if end>5 {
            for j in 0...1 {
                let next = j == 1
                let rect = NSRect(x:577+82*j,y:113,width:78,height:33)
                addButton(view,rect,(next ? "下一页 ›":"‹ 上一页",true,{ [weak list,weak scroll] in
                    guard let list, let pos = scroll?.contentView.bounds.origin.y else { return }
                    let step: CGFloat = tab == 0 ? 362 : 360
                    let dest = next ? (pos >= end-1 ? 0:min(end,pos+step)) : (pos <= 1 ? end:max(0,pos-step))
                    list.scroll(NSPoint(x:0,y:dest))
                }))
            }
        }
    }

    private static func sample(_ key: String) -> NSImage {
        NSImage(size:NSSize(width:36,height:36),flipped:true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let art = WaterArt(ctx,0)
            let tint = key == "theme.night" ? 0x272953 : key == "theme.forest" ? 0x9eb873 : 0xf6b669
            art.ellipse(oval(18,18,16,16),tint)
            art.finish(key,R(x:-12,y:6,width:40,height:40),winner:nil)
            return true
        }
    }

    private func takePhoto() {
        guard let layout = layout?() else { return }
        let rest = layout.rest
        // Draw only CoolCat's current pet pose and its own furniture artwork.
        let image = NSImage(size:NSSize(width:480,height:290))
        image.lockFocusFlipped(true)
        let art = WaterArt(NSGraphicsContext.current!.cgContext,rest.time)
        art.fill(R(x:0,y:0,width:480,height:290),0xffefd0,0xffc6a6,1)
        art.ellipse(oval(240,282,310,75),0xffe4c5)
        let visible = Furniture.allCases.filter(layout.visible)
        let picks = [Furniture.tank,.garden,.tree,.bed] + visible
        var seen = Set<Furniture>()
        let props = picks.filter { visible.contains($0) && seen.insert($0).inserted }.prefix(2)
        for (i,id) in props.enumerated() {
            if let pic = layout.thumbnail(id) {
                let k = 142/max(pic.size.width,pic.size.height)
                pic.draw(in:R(x:i == 0 ? 18 : 320,y:239-pic.size.height*k,width:pic.size.width*k,height:pic.size.height*k),
                         from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            }
        }
        art.ellipse(oval(240,234,61,9),0x723826,0.18)
        DesktopPetArt.draw(rest.resolvePose(),feet:point(240,232),scale:1.03,in:art.c)
        image.unlockFocus()
        guard let data = image.tiffRepresentation, let rep = NSBitmapImageRep(data:data),
              let png = rep.representation(using:.png,properties:[:]) else { message("照片生成失败"); return }
        do { try store.capture(rest.descriptionOfDay,png:png); message("已收入本机相册") }
        catch { message("保存照片失败") }
    }
    private var shown: [(id:String,view:NSView,height:Int)] = []
    private func showPhoto(_ shot: HomeProfile.Keepsake,_ image: NSImage) {
        let view = NSImageView(image:image)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.heightAnchor.constraint(equalToConstant:158).isActive = true
        view.widthAnchor.constraint(equalToConstant:270).isActive = true
        presentFrame(shot.id,view,168)
    }
    private func showFrame(_ r: Report) {
        let text = NSTextField(labelWithString:"🏆  \(r.title)\n\(date.string(from:Date(timeIntervalSince1970:r.at)))   ·   爪币 +\(r.coins)")
        text.maximumNumberOfLines = 2
        text.alignment = .center
        text.font = .systemFont(ofSize:14,weight:.semibold)
        presentFrame(r.id,text,62)
    }
    private func presentFrame(_ id: String,_ view: NSView,_ height: Int) {
        shown.removeAll { $0.id == id }
        shown.insert((id,view,height),at:0)
        shown = Array(shown.prefix(profile.wallet.items.contains("shelf") ? 3 : 1))
        let size = NSSize(width:304,height:shown.reduce(20) { $0+$1.height })
        let panel = display ?? NSPanel(contentRect:NSRect(origin:.zero,size:size),
            styleMask:[.titled,.closable,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.title = shown.count>1 ? "奖杯架" : "小家纪念相框"
        panel.isMovableByWindowBackground = true
        panel.setContentSize(size)
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 8
        stack.wantsLayer = true
        let c = ccMarketColors(Int32(CatSettings.shared.shortcutTheme))
        stack.layer?.backgroundColor = ArcadeView.color(c.base).cgColor
        stack.layer?.borderColor = ArcadeView.color(c.edge).cgColor
        stack.layer?.borderWidth = 3
        stack.layer?.cornerRadius = currentTheme == 0 ? 0:12
        for item in shown { (item.view as? NSTextField)?.textColor = ArcadeView.color(c.ink) }
        for item in shown { item.view.removeFromSuperview(); stack.addArrangedSubview(item.view) }
        panel.contentView = stack
        if display == nil { panel.center() }
        display = panel
        panel.orderFrontRegardless()
        render()
    }
}
