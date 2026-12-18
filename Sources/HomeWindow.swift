import AppKit
import ArcadeArt

private final class HomeButton: NSButton {
    enum Style { case glass, paper, gold, teal, tag, target, icon, coin }
    var style = Style.paper
    var imageName: String?
    var display = ""
    var actionBlock: () -> Void = {}
    override var isFlipped: Bool { true }
    var onHover: ((Bool) -> Void)?
    var onDrag: ((CGPoint?) -> Void)?
    private var hovered = false {
        didSet {
            needsDisplay = true
            onHover?(hovered)
        }
    }
    override func mouseDown(with event: NSEvent) {
        guard let onDrag else {
            super.mouseDown(with: event)
            return
        }
        onDrag(superview?.convert(event.locationInWindow, from: nil))
    }
    override func mouseDragged(with event: NSEvent) {
        guard let onDrag else {
            super.mouseDragged(with: event)
            return
        }
        onDrag(superview?.convert(event.locationInWindow, from: nil))
    }
    override func mouseUp(with event: NSEvent) {
        guard let onDrag else {
            super.mouseUp(with: event)
            return
        }
        onDrag(nil)
    }
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
            owner: self)
        tracking = area
        addTrackingArea(area)
    }
    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }
    override func resetCursorRects() { if isEnabled { addCursorRect(bounds, cursor: .pointingHand) } }
    override func draw(_ dirtyRect: NSRect) {
        let active = isEnabled && (hovered || isHighlighted)
        if style == .target {
            if active && onHover == nil && bounds.width < 270 {
                let r = bounds.insetBy(dx: 3, dy: 3)
                HomeArt.round(
                    r, 20, HomeArt.cream.withAlphaComponent(0.08), false,
                    HomeArt.cream.withAlphaComponent(0.85))
            }
            return
        }
        let r = bounds.insetBy(dx: 4, dy: 5).offsetBy(dx: 0, dy: isHighlighted ? 2 : (active ? -2 : 0))
        let glass = style == .glass || style == .coin || style == .icon
        let s = ArcadeView.skin(Int32(CatSettings.shared.shortcutTheme))
        let palette = ccMarketColors(s.theme)
        let selected = style == .gold || style == .teal
        var bg = glass ? palette.well : palette.card
        var fg = glass && s.theme == 0 ? UInt32(0xffffff) : palette.ink
        if selected {
            bg = style == .gold ? palette.coin : palette.button
            fg = style == .gold ? palette.ink : palette.buttonInk
        }
        if active { bg = s.theme == 1 ? 0x46edcd : s.theme == 2 ? 0xffcb94 : 0xaaedff; fg = palette.ink }
        if !isEnabled { bg = palette.rail; fg = palette.soft }
        let x = Int32(r.minX), y = Int32(r.minY), width = Int32(r.width), height = Int32(r.height)
        let radius = min(16,height/2)
        if !isHighlighted {
            ccRound(s,x+(s.theme == 1 ? 2:0),y+3,width,height,radius,palette.edge,0,0)
        }
        ccRound(s,x,y,width,height,radius,bg,palette.edge,2)
        let foreground = ArcadeView.color(fg)
        var textArea = r
        if let icon = imageName {
            let iconOnly = display.isEmpty
            let edge: CGFloat = iconOnly ? 16 : 17
            let x = iconOnly ? r.midX - edge / 2 : r.minX + 14
            if style == .coin {
                HomeArt.round(
                    NSRect(x: x - 4, y: r.midY - 12, width: 24, height: 24), 12, HomeArt.accent, false,
                    HomeArt.color(0xbf7416))
            }
            HomeArt.symbol(
                icon, NSRect(x: x, y: r.midY - edge / 2, width: edge, height: edge),
                style == .coin ? HomeArt.color(0xa45813) : foreground)
            textArea.origin.x += 28
            textArea.size.width -= 32
        }
        if !display.isEmpty {
            HomeArt.text(
                display, textArea, style == .tag ? 13 : (style == .coin ? 17 : (r.width < 107 ? 13 : 15)), .bold, foreground)
        }
    }
}

final class HomeWindow: NSPanel {
    private enum Page {
        case room, fishing, catchCard, collection, furniture, box, mouse, trip, ledger
    }
    private let scene = HomeScene(frame: NSRect(x: 0, y: 0, width: 660, height: 440))
    private let store: HomeStore
    private var home: HomeProfile { store.profile }
    private var page = Page.room
    private var timer: Timer?
    private var zone = HomeProfile.Zone.shallow
    private var selected = 0
    private var roll = 0
    private var piece = HomeProfile.Furniture.cushion
    private var mouseRound = 0
    private var firstCaught = false
    private var ledgerPage = 0
    private var confirmingCancel = false
    private var tripMinute = 0
    private var message = ""
    private var until: TimeInterval = 0
    private var catchReward = 0
    private var drawings: [() -> Void] = []
    private var numberActions: [HomeButton] = []
    var canPlay: () -> Bool = { true }
    override var canBecomeKey: Bool { true }

    init(store: HomeStore) {
        self.store = store
        super.init(
            contentRect: scene.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        title = "窗边小家"
        acceptsMouseMovedEvents = true
        appearance = NSAppearance(named: .aqua)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        contentView = scene
        scene.paint = { [weak self] in
            guard let self else { return }
            self.drawings.forEach { $0() }
            if !self.message.isEmpty {
                let y: CGFloat = self.page == .room ? 17 : (self.page == .fishing ? 81 : 116)
                let rect = NSRect(x: 199, y: y, width: 262, height: 38)
                HomeArt.round(rect, 19, HomeArt.color(0x412f25, 0.91), true)
                HomeArt.text(self.message, rect, 14, .medium, HomeArt.cream)
            }
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(resigned), name: NSWindow.didResignKeyNotification, object: self)
    }
    func present() throws {
        guard HomeArt.town != nil, HomeArt.houses != nil, HomeArt.room != nil, HomeArt.sea != nil,
            HomeArt.sprites != nil
        else {
            throw CocoaError(.fileNoSuchFile)
        }
        try store.apply(.open, revision: home.revision)
        scene.play = RoomPlay()
        go(.room)
        center()
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1 / 30, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }
    private func tick() {
        guard canPlay() else {
            close()
            return
        }
        if !message.isEmpty && scene.clock() >= until {
            message = ""
            scene.needsDisplay = true
        }
        if page == .fishing && scene.cast != nil { updateFishing() }
        if (page == .trip || page == .room) && tripMinute != remaining { render() }
        if page == .room && (!scene.reduced || scene.play.chasing || scene.play.age > 0) {
            scene.advance()
        } else if (!scene.reduced && scene.card == nil) || scene.petStart != nil
            || scene.ballStart != nil
        {
            scene.needsDisplay = true
        }
        if let start = scene.petStart, scene.clock() - start > 1.4 { scene.petStart = nil }
        if let start = scene.ballStart, scene.clock() - start > 5.1 { scene.ballStart = nil }
    }
    @objc private func resigned() { if isVisible { close() } }
    override func close() {
        timer?.invalidate()
        timer = nil
        scene.cast = nil
        scene.ballStart = nil
        scene.petStart = nil
        super.close()
    }
    override func cancelOperation(_ sender: Any?) { if page == .room { close() } else { go(.room) } }
    override func keyDown(with event: NSEvent) {
        guard canPlay() else {
            close()
            return
        }
        if event.keyCode == 53 {
            cancelOperation(self)
            return
        }
        if event.keyCode == 49 && scene.cast != nil {
            if !event.isARepeat { pull() }
            return
        }
        if let n = Int(event.charactersIgnoringModifiers ?? ""), numberActions.indices.contains(n - 1) {
            if !event.isARepeat { numberActions[n - 1].performClick(nil) }
            return
        }
        super.keyDown(with: event)
    }
    private var menuStyle = -1
    func refreshStyle() {
        guard isVisible, menuStyle != CatSettings.shared.shortcutTheme else { return }
        menuStyle = CatSettings.shared.shortcutTheme
        scene.needsDisplay = true
        scene.subviews.forEach { $0.needsDisplay = true }
    }
    func refreshBalance() { if isVisible && page != .fishing { render() } }
    private func go(_ next: Page) {
        page = next
        message = ""
        scene.cast = nil
        scene.blockedHole = nil
        scene.guardHole = nil
        mouseRound = 0
        ledgerPage = 0
        confirmingCancel = false
        selected = max(0, home.fish.count - 1)
        if next == .mouse { scene.trail = Int.random(in: 0..<3) }
        render()
    }
    private func toast(_ value: String) {
        message = value
        until = scene.clock() + 2.3

        scene.needsDisplay = true
    }
    @discardableResult private func apply(_ action: HomeProfile.Action) -> Bool {
        do {
            try store.apply(action, revision: home.revision)
            return true
        } catch {
            toast((error as? HomeProfile.Failure)?.rawValue ?? "保存失败，暂未扣除材料和爪币")
            return false
        }
    }
    private func finish(_ action: HomeProfile.Action) {
        let old = home.balance
        guard apply(action) else { return }
        go(.room)
        let delta = home.balance - old
        toast(home.latest + (delta > 0 ? "  +\(delta) 爪币" : ""))
    }

    // The same controls serve mouse input, VoiceOver and scripted panel tests.
    @discardableResult private func button(
        _ name: String, _ rect: NSRect, _ style: HomeButton.Style = .paper,
        title: String? = nil, icon: String? = nil, enabled: Bool = true, numbered: Bool = false,
        _ action: @escaping () -> Void
    ) -> HomeButton {
        let b = HomeButton(title: name, target: self, action: #selector(click(_:)))
        b.frame = rect
        b.setAccessibilityLabel(name)
        b.display = title ?? name
        b.imageName = icon
        b.style = style
        b.isBordered = false
        b.isEnabled = enabled
        b.actionBlock = action
        if numbered { numberActions.append(b) }
        scene.addSubview(b)
        return b
    }
    @objc private func click(_ sender: HomeButton) {
        guard sender.superview === scene, canPlay() else { return }
        sender.actionBlock()
    }
    private func word(
        _ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ size: CGFloat = 15,
        _ color: NSColor = HomeArt.ink, _ align: NSTextAlignment = .center
    ) {
        drawings.append {
            HomeArt.text(
                value, NSRect(x: x, y: y, width: width, height: 30), size, .semibold, color, align)
        }
    }
    private func sheet(_ title: String, top: CGFloat = 234, height: CGFloat = 184) {
        scene.card = NSRect(x: 88, y: top, width: 484, height: height)
        word(title, 100, top + 15, 460, 19)
    }
    private func label(_ text: String, _ y: CGFloat, _ w: CGFloat) {
        let r = NSRect(x: 330 - w / 2, y: y, width: w, height: 36)
        drawings.append {
            HomeArt.round(r, 18, HomeArt.color(0x412f25, 0.88), true)
            HomeArt.text(text, r, 14, .medium, HomeArt.cream)
        }
    }
    private func render() {
        scene.hover = nil
        scene.onStep = {}
        if scene.play.dragging { scene.play.release(now: scene.clock(), reduced: scene.reduced) }
        scene.subviews.forEach { $0.removeFromSuperview() }
        drawings.removeAll()
        numberActions.removeAll()
        tripMinute = remaining
        scene.mode = .room
        scene.card = nil
        scene.featured = nil
        scene.residents = home.residents
        scene.placed = home.placed
        scene.zone = zone
        switch page {
        case .room: room()
        case .fishing: fishing()
        case .catchCard, .collection: collection()
        case .furniture: furniture()
        case .box: box()
        case .mouse: mouse()
        case .trip: trip()
        case .ledger: ledger()
        }
        if page != .room {
            button(
                "回到小家", NSRect(x: 12, y: 11, width: page == .fishing ? 47 : 101, height: 45),
                title: page == .fishing ? "" : "小家", icon: "chevron.left"
            ) {
                [unowned self] in go(.room)
            }
        }
        if page != .mouse && page != .fishing {
            let wallet = button(
                "查看收支", NSRect(x: page == .room ? 13 : 118, y: 11, width: 96, height: 45), .coin,
                title: String(home.balance), icon: "pawprint.fill"
            ) { [unowned self] in
                if home.wallet.account != nil { store.showShop?(3) }
                else { go(page == .ledger ? .room : .ledger) }
            }
            wallet.toolTip = (home.wallet.account == nil ? "本机存档" : "小聚账号") + " · \(home.balance) 爪币 · 查看收支"
        }
        if page == .room && store.showShop != nil {
            button("小窝商店", NSRect(x: 503,y:11,width:98,height:45), .glass, title:"商店",icon:"bag.fill") {
                [unowned self] in store.showShop?(0)
            }
        }
        button("关闭", NSRect(x: 603, y: 11, width: 44, height: 45), .icon, title: "", icon: "xmark") {
            [unowned self] in
            close()
        }
        scene.needsDisplay = true
    }
    private func room() {
        func area(_ name: String, _ rect: NSRect, _ action: @escaping () -> Void) -> HomeButton {
            let b = button(name, rect, .target, action)
            b.onHover = { [weak scene] inside in
                guard let scene else { return }
                if inside { scene.hover = name } else if scene.hover == name { scene.hover = nil }
                scene.needsDisplay = true
            }
            return b
        }
        _ = area("打开纸箱", NSRect(x: 44, y: 267, width: 99, height: 66)) { [unowned self] in go(.box) }
        _ = area("鱼缸与收藏", NSRect(x: 546, y: 157, width: 109, height: 73)) { [unowned self] in
            openTank()
        }
        _ = area("窗台软垫", NSRect(x: 260, y: 321, width: 120, height: 43)) { [unowned self] in
            decorate(.cushion)
        }
        let cat = area("摸摸小猫", .zero) { [unowned self] in
            scene.petStart = scene.clock()
            scene.needsDisplay = true
        }
        let toy = area("逗猫星", .zero) { [weak scene] in
            guard let scene else { return }
            scene.play.tug(scene.play.star, now: scene.clock())
            scene.play.release(now: scene.clock(), reduced: scene.reduced)
        }
        toy.onDrag = { [weak scene] point in
            guard let scene else { return }
            if let point {
                scene.play.tug(point, now: scene.clock())
            } else {
                scene.play.release(now: scene.clock(), reduced: scene.reduced)
            }
            scene.onStep()
            scene.needsDisplay = true
        }
        let visitor = area("追蝴蝶", .zero) { [weak scene] in
            guard let scene else { return }
            scene.play.chaseButterfly(now: scene.clock())
            scene.advance()
        }
        let peek = area("捉探头的小老鼠", .zero) { [unowned self] in
            scene.play.quiet()
            go(.mouse)
        }
        scene.onStep = { [weak scene, weak cat, weak toy, weak visitor, weak peek] in
            guard let scene else { return }
            let p = scene.play
            visitor?.isHidden = p.visit != .butterfly || p.dragging
            if p.visit == .butterfly {
                visitor?.frame = CGRect(x: p.butterfly.x - 15, y: p.butterfly.y - 15, width: 30, height: 30)
            }
            peek?.isHidden = p.visit != .mouse
            peek?.frame = CGRect(x: scene.placed.contains(.tunnel) ? 90 : 103, y: 289, width: 34, height: 37)
            cat?.frame = NSRect(x: p.catX - 51, y: 228 - p.jump, width: 102, height: 94)
            toy?.frame = NSRect(x: p.star.x - 23, y: p.star.y - 23, width: 46, height: 46)
        }
        scene.onStep()
        let tankLabel = home.fish.isEmpty ? "去钓第一条鱼" : "鱼缸  \(home.tank.count)/\(home.tankCapacity)"
        drawings.append { [weak scene] in
            guard let scene, !scene.play.dragging else { return }
            func hint(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
                let r = CGRect(x: x - w / 2, y: y, width: w, height: 28)
                HomeArt.round(r, 14, HomeArt.color(0x412f25, 0.88), true, HomeArt.color(0xbfdafa, 0.38))
                HomeArt.text(text, r, 13, .medium, HomeArt.cream)
            }
            switch scene.hover {
            case "捉探头的小老鼠": hint("抓住它！", 104, 242, 86)
            case "打开纸箱": hint("纸箱里有动静", 103, 230, 118)
            case "鱼缸与收藏": hint(tankLabel, 586, 119, 119)
            case "逗猫星": hint("拖一拖，逗它玩", scene.play.star.x, scene.play.star.y - 58, 132)
            case "窗台软垫": hint("布置软垫", 321, 310, 87)
            default: break
            }
        }
        if !home.owned.contains(.cushion) && home.balance >= 24 && !home.tank.isEmpty {
            button("试试软垫", NSRect(x: 258, y: 335, width: 124, height: 37), .tag, icon: "plus.circle.fill") {
                [unowned self] in decorate(.cushion)
            }
        }
        let name = home.trip == nil ? "探险" : (remaining == 0 ? "收信" : "\(remaining) 分钟")
        button(
            "近路探险", NSRect(x: 183, y: 381, width: 92, height: 44), .glass, title: name, icon: "map.fill"
        ) {
            [unowned self] in go(.trip)
        }
        button(
            "去钓鱼", NSRect(x: 274, y: 378, width: 112, height: 50), .gold,
            title: home.pending == nil ? "去钓鱼" : "处理渔获",
            icon: "water.waves"
        ) { [unowned self] in startFishing() }
        button(
            "布置小家", NSRect(x: 385, y: 381, width: 92, height: 44), .glass, title: "布置",
            icon: "paintbrush.fill"
        ) {
            [unowned self] in decorate(.cushion)
        }
    }
    private func openTank() { if home.fish.isEmpty { startFishing() } else { go(.collection) } }
    private func startFishing() {
        if home.pending != nil {
            catchReward = 0
            go(.catchCard)
        } else {
            startCast()
        }
    }
    private func startCast(retry: Bool = false) {
        page = .fishing
        message = ""
        if !retry { roll = Int.random(in: 0..<2) }
        scene.lureSpecies = home.nextSpecies(in: zone, roll: roll).index
        scene.cast = HomeCast(start: scene.clock(), beginner: home.fish.isEmpty, retry: retry)
        render()
    }
    private func fishing() {
        scene.mode = .fishing
        for z in HomeProfile.Zone.allCases {
            button(
                z.title, NSRect(x: 205 + 84 * z.rawValue, y: 12, width: 82, height: 42),
                z == zone ? .gold : .glass
            ) { [unowned self] in
                guard zone != z, scene.cast?.phase != .reeling else { return }
                zone = z
                startCast()
            }
        }
        waterButton = button("点击水面提竿", NSRect(x: 0, y: 116, width: 660, height: 246), .target) {
            [weak self] in self?.pull()
        }
        reelButton = button("提竿", NSRect(x: 250, y: 366, width: 160, height: 56), .gold) {
            [weak self] in self?.pull()
        }
        updateFishing()
    }
    private weak var reelButton: HomeButton?
    private weak var waterButton: HomeButton?
    private func pull() {
        guard page == .fishing, canPlay() else { return }
        if scene.cast?.phase == .escaped {
            startCast(retry: true)
            return
        }
        scene.cast?.pull(at: scene.clock())
        updateFishing()
    }
    func updateFishing() {
        guard page == .fishing, scene.cast != nil else { return }
        scene.cast?.advance(to: scene.clock())
        guard let cast = scene.cast else { return }
        let title: String
        switch cast.phase {
        case .waiting, .nibble: title = "等鱼咬钩…"
        case .bite: title = "提竿"
        case .reeling: title = "收线中…"
        case .escaped: title = "再抛一竿"
        case .landed:
            finishCast()
            return
        }
        if let b = reelButton, b.display != title {
            let enabled = cast.phase == .bite || cast.phase == .escaped
            b.display = title
            b.isEnabled = enabled
            b.setAccessibilityLabel(title)
            waterButton?.isEnabled = enabled
            waterButton?.setAccessibilityLabel("点击水面" + title)
            b.needsDisplay = true
        }
        scene.needsDisplay = true
    }
    private func finishCast() {
        guard page == .fishing, scene.cast?.phase == .landed else { return }
        let old = home.balance
        guard apply(.reel(zone, speciesRoll: roll, tailRoll: Int.random(in: 0..<100))) else {
            let error = message
            startCast()
            toast(error)
            return
        }
        catchReward = home.balance - old
        go(.catchCard)
    }
    private func collection() {
        let result = page == .catchCard
        let pending = result ? home.pending : nil
        guard let item = pending ?? (home.fish.indices.contains(selected) ? home.fish[selected] : nil)
        else {
            go(.room)
            return
        }
        scene.mode = .catchCard
        scene.featured = item
        scene.zone = HomeProfile.Zone(rawValue: item.species / 2) ?? .shallow
        let inTank = home.tank.contains(item.id)
        let info = result ? (pending == nil ? "新发现" : "又钓到了") : (inTank ? "鱼缸中" : "收藏中")
        sheet(item.name, top: 256, height: 158)
        let subtitle =
            result
            ? (catchReward > 0 ? "爪币 +\(catchReward)" : "已发现 \(home.species.count)/6 种")
            : "第 \(selected+1) / \(home.fish.count) 条  ·  \(item.id.uuidString.prefix(8))"
        word(info + "   ·   " + subtitle, 95, 304, 470, 14)
        if !result && home.fish.count > 1 {
            for d in [-1, 1] {
                button(
                    d < 0 ? "上一条" : "下一条", NSRect(x: d < 0 ? 160 : 443, y: 132, width: 56, height: 57),
                    title: "",
                    icon: d < 0 ? "chevron.left" : "chevron.right"
                ) { [unowned self] in
                    selected = (selected + d + home.fish.count) % home.fish.count
                    render()
                }
            }
        }
        if pending != nil {
            let full = home.inventory[.feed] == 6
            button("放生", NSRect(x: 108, y: 343, width: 123, height: 50)) { [unowned self] in
                if apply(.resolve(item.id, .release)) { startFishing() }
            }
            button(
                "换鱼料 +1", NSRect(x: 232, y: 343, width: 154, height: 50), title: full ? "鱼料已满" : "换鱼料 +1",
                enabled: !full
            ) { [unowned self] in finish(.resolve(item.id, .feed)) }
            button("留下", NSRect(x: 388, y: 343, width: 163, height: 50), .gold, title: "收入收藏") {
                [unowned self] in
                if apply(.resolve(item.id, .keep)) { go(.collection) }
            }
        } else if !inTank && home.tank.count == home.tankCapacity {
            let step = home.tankCapacity == 5 ? 110 : 156
            let left = (660 - home.tankCapacity * step) / 2
            for (i, old) in home.residents.enumerated() {
                button(
                    "换出 \(i+1) · " + HomeProfile.Fish.names[old.species],
                    NSRect(x: left + i * step, y: 343, width: step-1, height: 50),
                    title: home.tankCapacity == 5 ? "换出第 \(i+1) 条" : nil
                ) { [unowned self] in finish(.display(item.id, replacing: old.id)) }
            }
        } else {
            button("再钓一条", NSRect(x: 138, y: 343, width: 175, height: 52)) { [unowned self] in
                startFishing()
            }
            button(inTank ? "收回收藏" : "放进鱼缸", NSRect(x: 321, y: 343, width: 200, height: 52), .gold) {
                [unowned self] in
                finish(inTank ? .remove(item.id) : .display(item.id, replacing: nil))
            }
        }
    }
    private func decorate(_ item: HomeProfile.Furniture) {
        piece = item
        go(.furniture)
    }
    private func furniture() {
        scene.placed.insert(piece)
        let owned = home.owned.contains(piece)
        let visible = home.placed.contains(piece)
        let price = piece.cost
        let canBuy = home.balance >= price
        label(visible ? "已摆放 · " + piece.name : "试摆 · " + piece.name, 94, 203)
        button(
            "窗台软垫", NSRect(x: 46, y: 365, width: 156, height: 53), piece == .cushion ? .gold : .paper
        ) {
            [unowned self] in decorate(.cushion)
        }
        button(
            "纸箱隧道", NSRect(x: 209, y: 365, width: 156, height: 53), piece == .tunnel ? .gold : .paper
        ) {
            [unowned self] in decorate(.tunnel)
        }
        let display =
            owned
            ? (visible ? "收起" : "摆放") : (canBuy ? "购买 · \(price) 爪币" : "还差 \(price-home.balance) 爪币")
        button(display, NSRect(x: 399, y: 365, width: 217, height: 53), .teal, enabled: owned || canBuy) {
            [unowned self] in
            if !owned && home.wallet.account != nil {
                store.buyWindow?(piece == .cushion ? "cushion" : "boxTunnel")
            } else {
                finish(owned ? .place(piece, !visible) : .buy(piece))
            }
        }
    }
    private func box() {
        sheet("纸箱里的宝贝")
        drawings.append { HomeArt.sprite(7, NSRect(x: 277, y: 139, width: 106, height: 111)) }
        let full = home.inventory[.board] == 6
        let counts = HomeProfile.Material.allCases.map {
            $0.name + "  \(home.inventory[$0,default:0])/6"
        }.joined(
            separator: "     ")
        word(counts, 100, 286, 460, 14)
        button(
            "折纸球 · 纸板 −1", NSRect(x: 109, y: 339, width: 206, height: 52),
            enabled: home.inventory[.board, default: 0] > 0
        ) { [unowned self] in
            scene.ballStart = scene.clock()
            finish(.fold)
        }
        button(
            "捕鼠", NSRect(x: 320, y: 339, width: 231, height: 52), .gold,
            title: full ? "放弃新增纸板并捕鼠" : "捉老鼠 · 纸板 +1"
        ) {
            [unowned self] in go(.mouse)
        }
    }
    private func mouse() {
        scene.mode = .mouse
        if scene.guardHole != nil {
            if mouseRound == 0 {
                label(firstCaught ? "拦住了！下一轮要小心纸球被推开" : "它钻过去了！这次跟着脚印走", 58, 316)
                button("下一回合", NSRect(x: 239, y: 365, width: 182, height: 55), .gold) { [unowned self] in
                    mouseRound = 1
                    scene.guardHole = nil
                    scene.blockedHole = nil
                    scene.trail = Int.random(in: 0..<3)
                    render()
                }
            } else {
                label(home.latest, 58, 316)
                button("回纸箱", NSRect(x: 154, y: 365, width: 164, height: 55)) { [unowned self] in go(.box) }
                let full = home.inventory[.board] == 6
                button(
                    "再来一次", NSRect(x: 325, y: 365, width: 193, height: 55), .gold,
                    title: full ? "放弃新增并再玩" : "再来一次"
                ) { [unowned self] in go(.mouse) }
            }
            return
        }
        label(scene.blockedHole == nil ? "选一个洞口，用纸球堵住它" : "点另一个洞口，让小猫守住它", 51, 275)
        label(mouseRound == 0 ? "第 1 回合   ·   跟着脚印找出口" : "第 2 回合   ·   老鼠会推开纸球", 373, 290)
        for i in 0..<3 {
            button(
                ["左洞", "中洞", "右洞"][i], HomeScene.hole(i), .target, enabled: scene.blockedHole != i,
                numbered: true
            ) {
                [unowned self] in
                guard let blocked = scene.blockedHole else {
                    scene.blockedHole = i
                    render()
                    return
                }
                if mouseRound == 0 {
                    firstCaught = i == scene.trail || blocked == scene.trail
                } else {
                    guard apply(.mouse(caught: firstCaught && i == scene.trail, discardOverflow: true)) else {
                        return
                    }
                }
                scene.guardHole = i
                render()
            }
        }
    }
    private var remaining: Int {
        guard let trip = home.trip else { return 0 }
        return max(0, Int(ceil(trip.due.timeIntervalSinceNow / 60)))
    }
    private func trip() {
        if let trip = home.trip {
            let full = home.inventory[trip.reward] == 6
            sheet(remaining == 0 ? "明信片到了" : "还有约 \(remaining) 分钟")
            word("带回" + trip.reward.name + " × 1   ·   关掉小家也会继续", 95, 289, 470)
            if remaining == 0 {
                button(
                    full ? "材料已满，放弃新增并收取" : "收取明信片", NSRect(x: 190, y: 341, width: 280, height: 53), .gold
                ) {
                    [unowned self] in finish(.returnFromTrip(trip.id, discardOverflow: full))
                }
            } else if confirmingCancel {
                button("继续探险", NSRect(x: 110, y: 341, width: 198, height: 52)) { [unowned self] in
                    confirmingCancel = false
                    render()
                }
                button("确认结束，不领材料", NSRect(x: 312, y: 341, width: 240, height: 52)) { [unowned self] in
                    finish(.cancelTrip(trip.id))
                }
            } else {
                button("提前结束…", NSRect(x: 230, y: 341, width: 200, height: 52)) { [unowned self] in
                    confirmingCancel = true
                    render()
                }
            }
        } else {
            sheet("出门转转")
            word("约 10 分钟后寄回明信片，猫会留在桌面陪你", 95, 288, 470, 14)
            for (i, item) in [HomeProfile.Material.board, .grass].enumerated() {
                let text =
                    (i == 0 ? "旧书堆" : "阳台") + " · " + item.name + (home.inventory[item] == 6 ? "已满" : " +1")
                button(text, NSRect(x: 107 + 223 * i, y: 341, width: 220, height: 53), .gold) {
                    [unowned self] in
                    if apply(.depart(item)) { go(.trip) }
                }
            }
        }
    }
    private func ledger() {
        sheet("爪币收支", top: 90, height: 323)
        word("本机存档   ·   今日 \(home.wallet.earned)/24 · 爪印 \(home.wallet.stamps)/5   ·   最近 100 笔", 96, 131, 468, 13)
        for (i, row) in home.ledger.reversed().dropFirst(ledgerPage * 5).prefix(5).enumerated() {
            let y = CGFloat(169 + i * 34)
            word(String(format: "%02d/%02d", row.day / 100 % 100, row.day % 100), 120, y, 64, 13)
            word(row.label, 206, y, 164, 14, HomeArt.ink, .left)
            word(
                String(format: "%+d", row.delta), 370, y, 55, 15,
                row.delta > 0 ? HomeArt.teal : HomeArt.color(0xb5442d)
            )
            word("余 \(row.balance)", 439, y, 102, 14, HomeArt.ink, .right)
        }
        button("较新", NSRect(x: 127, y: 350, width: 195, height: 45), enabled: ledgerPage > 0) {
            [unowned self] in
            ledgerPage -= 1
            render()
        }
        button(
            "较早", NSRect(x: 334, y: 350, width: 195, height: 45),
            enabled: home.ledger.count > (ledgerPage + 1) * 5
        ) { [unowned self] in
            ledgerPage += 1
            render()
        }
    }
}
