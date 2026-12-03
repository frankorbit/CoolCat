import AppKit
import QuartzCore

// MARK: - Host: Actions Menu

extension VisitCompanion {
    /// 点了一只客人猫：揍一拳、揪尾巴、喂小鱼干、拴起来 / 解开、让它带回话
    func showActions(forVisitorIn window: RoamWindow, event: NSEvent) {
        guard let visitor = visitors.first(where: { $0.window === window }) else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(VisitActionItem(title: "「\(visitor.profile.displayName)」", enabled: false) {})
        menu.addItem(.separator())
        actionItems(for: visitor).forEach(menu.addItem)
        NSMenu.popUpContextMenu(menu, with: event, for: window.walkerView)
    }

    /// 菜单栏「🏠 串门」里每只客人猫的子菜单：和点它弹出来的一样，不用追着猫点
    func actionMenu(forVisitorID visitorID: UUID) -> NSMenu? {
        guard let visitor = visitors.first(where: { $0.id == visitorID }) else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        actionItems(for: visitor).forEach(menu.addItem)
        return menu
    }

    /// 能对这只客人猫做的事（菜单项都按 id / 窗口弱引用找猫，菜单开着时猫走了也不出错）
    private func actionItems(for visitor: Visitor) -> [NSMenuItem] {
        let visitorID = visitor.id
        let window = visitor.window
        if visitor.leaving {
            return [VisitActionItem(title: "🏠 正要回家了", enabled: false) {}]
        }
        // 打着架：揍、喂这些点了也只会排着队等打完，先都不让点
        if royalPresence.active(at: CACurrentMediaTime()) != nil {
            return [VisitActionItem(title: "🐯 正在释放王之霸气", enabled: false) {}]
        }
        if fight?.visitorID == visitor.id {
            return [VisitActionItem(title: "🥊 正在打架，等打完", enabled: false) {}]
        }
        var items: [NSMenuItem] = []
        if let letter = visitor.letter {
            items.append(VisitActionItem(title: "💌 \(letter)", enabled: false) {})
            if visitor.letterImage != nil {
                // 加急样式的连弹气泡里不放图：从这儿看
                items.append(VisitActionItem(title: "🖼 看它带来的图", enabled: true) { [weak self] in
                    self?.showLetterImage(visitorID: visitorID)
                })
            }
            items.append(.separator())
        }
        let free = visitor.reaction == nil && visitor.queued == nil
        items += [VisitEvent.hit, .bully, .feed].map { action in
            VisitActionItem(title: action.menuTitle, enabled: free) { [weak self, weak window] in
                if let window { self?.perform(action, onVisitorIn: window) }
            }
        }
        if visitor.profile.petSpec?.hasRoyalPresence == true {
            items.append(VisitActionItem(title: "🐯 王之霸气（生气）",
                enabled: canUseRoyalPresence(.visitor(visitorID), now: CACurrentMediaTime())) { [weak self] in
                    self?.activateRoyalPresence(.visitor(visitorID))
                })
        }
        let replyTitle = visitor.reply == nil
            ? (visitor.letter != nil ? "💬 给它回句话…" : "💬 让它带句话回去…")
            : "💬 已经回过话啦"
        let replyItem = VisitActionItem(title: replyTitle, enabled: visitor.reply == nil) { [weak self] in
            self?.requestReply(visitorID: visitorID)
        }
        let fightItem = VisitActionItem(title: "🥊 打一架", enabled: fightAvailable(for: visitor)) { [weak self] in
            self?.requestFight(visitorID: visitorID)
        }
        return items + [fightItem, .separator(), leashItem(for: visitor, window: window, free: free), .separator(),
                        replyItem]
    }

    private func leashItem(for visitor: Visitor, window: RoamWindow, free: Bool) -> NSMenuItem {
        if let leash = visitor.leash {
            let left = VisitorLeash.countdown(leash.remaining(at: CACurrentMediaTime()))
            return VisitActionItem(title: "🪢 解开绳子（还剩 \(left)）", enabled: true) { [weak self, weak window] in
                if let window { self?.perform(.unleash, onVisitorIn: window) }
            }
        }
        // 旧版本的客人那边到点会把猫叫回去，拴不住（两边对不上，会出现两只猫）
        guard visitor.version >= VisitService.eventsSince else {
            return VisitActionItem(title: "🪢 对方版本太旧，拴不住", enabled: false) {}
        }
        return VisitActionItem(title: VisitEvent.leash.menuTitle, enabled: free) { [weak self, weak window] in
            if let window { self?.perform(.leash, onVisitorIn: window) }
        }
    }

    /// 菜单里点了：先排着，等猫落地（不在半空、不在爬窗框、不在屏幕边）再演
    func perform(_ action: VisitEvent, onVisitorIn window: RoamWindow) {
        guard let index = visitors.firstIndex(where: { $0.window === window }),
              !visitors[index].leaving else { return }
        switch action {
        case .unleash:
            release(index, notice: "🪢 解开了，「\(visitors[index].profile.displayName)」一溜烟跑回家了")
        case .leash where visitors[index].leash != nil || visitors[index].version < VisitService.eventsSince:
            return
        default:
            guard visitors[index].reaction == nil, visitors[index].queued == nil else { return }
            visitors[index].queued = action
        }
    }

    /// 演示（`--prank-demo hit,feed,leash`）：给第一只客人猫依次来一遍（有真客人先对真客人）
    func demoAction(_ action: VisitEvent) {
        guard let window = (visitors.first { $0.link != nil } ?? visitors.first)?.window else { return }
        perform(action, onVisitorIn: window)
    }
}

// MARK: - Host: Per Frame

extension VisitCompanion {
    /// 每帧推一下互动：开始排着的、演完的收尾、拴着的看看该不该松开
    /// - Returns: 这一帧怎么画（nil = 照漫游画，漫游照常走）
    func stepActions(_ visitor: inout Visitor, host: RoamWorld, now: CFTimeInterval, time: CGFloat) -> VisitorLook? {
        startQueued(&visitor, host: host, now: now)
        if let reaction = visitor.reaction, reaction.isDone(at: now) {
            visitor.reaction = nil
            switch reaction.event {
            // 挨了一拳：缓过来就哭着跑回家（拴着跑不了）
            case .hit where visitor.leash == nil:
                visitor.leaving = true
            // 吃了鱼：多待半分钟（封顶）
            case .feed:
                let extra = VisitorReaction.extraStay(after: visitor.extraStay)
                visitor.arrived += extra
                visitor.extraStay += extra
            default:
                break
            }
        }
        if var leash = visitor.leash {
            // 到点了、开会了（可能在共享屏幕）、对方断了 / 关了串门：松开
            if leash.remaining(at: now) <= 0 || busyReason?() != nil || visitor.leaving {
                releaseLeash(&visitor, notice: "🪢 「\(visitor.profile.displayName)」的绳子松开了，一溜烟跑回家了")
            } else {
                leash.follow(surfaces: host.surfaces, floor: host.floor)
                visitor.leash = leash
            }
        }
        return VisitorLook.make(reaction: visitor.reaction, leash: visitor.leash, facing: visitor.roam.facing,
                                now: now, time: time)
    }

    private func startQueued(_ visitor: inout Visitor, host: RoamWorld, now: CFTimeInterval) {
        guard let action = visitor.queued else { return }
        if visitor.leaving {
            visitor.queued = nil
            return
        }
        let roam = visitor.roam
        let grounded = !roam.isHome && roam.surfaceID != nil && roam.clipEdge == nil
            && ![.air, .climb, .peek].contains(roam.pose)
        guard grounded || visitor.leash != nil else { return }
        visitor.queued = nil
        notebook.did(action, toGuest: visitor.profile.displayName)
        switch action {
        case .leash:
            var leash = VisitorLeash(stake: roam.pos, surfaceID: roam.surfaceID ?? 0,
                                     until: now + VisitorLeash.maxDuration,
                                     unit: CatSettings.shared.scale * CatRenderer.walkerArtScale)
            // 站在窗口顶的边上：木桩往里钉，挣扎时别走到半空
            leash.follow(surfaces: host.surfaces, floor: host.floor)
            visitor.leash = leash
            tell(visitor, .leash, seconds: VisitorLeash.maxDuration)
        case .hit, .bully, .feed:
            visitor.reaction = VisitorReaction(event: action, start: now)
            tell(visitor, action)
        case .unleash:
            break
        }
    }

    private func release(_ index: Int, notice: String) {
        var visitor = visitors[index]
        releaseLeash(&visitor, notice: notice)
        visitors[index] = visitor
    }

    /// 松开绳子：猫一溜烟跑回家，告诉对方
    private func releaseLeash(_ visitor: inout Visitor, notice: String) {
        guard visitor.leash != nil else { return }
        visitor.leash = nil
        visitor.leaving = true
        tell(visitor, .unleash)
        onNotice?(notice)
    }

    /// 告诉客人那边（对方够新才说；演示猫没有连接）
    private func tell(_ visitor: Visitor, _ event: VisitEvent, seconds: Double? = nil) {
        guard visitor.version >= VisitService.eventsSince else { return }
        visitor.link?.send(.happened(event: event.rawValue, seconds: seconds))
    }
}

// MARK: - Guest

extension VisitCompanion {
    /// 一趟最多认几条 happened、两条之间至少隔多久（主人家一次只演一段，揪尾巴最短也要 1.4 秒）：
    /// 局域网里别人乱发也刷不了屏
    static let maxEventsPerTrip = 30
    static let minEventGap: CFTimeInterval = 0.5

    /// 自家猫在同事家遇到了事：冒个气泡、记仇记恩；被拴住了这段时间叫不回来
    func guestHappened(_ raw: String, seconds: Double?) {
        let now = CACurrentMediaTime()
        if guestRoyalEvent(raw, now: now) { return }
        guard var current = trip, current.state == .away, let event = VisitEvent(rawValue: raw),
              current.eventCount < Self.maxEventsPerTrip,
              event == .unleash || now - current.lastEventAt >= Self.minEventGap else { return }
        switch event {
        case .leash:
            // 一趟只拴一次（主人家松开就会让猫回家）：反复发「拴起来」也续不上
            guard current.leashedUntil == nil else { return }
            let span = min(max(seconds ?? VisitorLeash.maxDuration, 0), VisitorLeash.maxDuration)
            current.leashedUntil = now + span
        case .unleash:
            // 没拴过、已经松过就不理；松开后再等 90 秒（对方的猫跑出屏幕才说走了）。
            // 到点那一刻主人家发的 unleash 会比这边算的到期时间晚一点点到，所以不看还剩没剩时间
            guard current.leashedUntil != nil, !current.unleashed else { return }
            current.unleashed = true
            current.leashedUntil = now
        case .feed:
            // 主人家留它多待一会儿：这边的超时跟着往后挪，同样封顶
            let extra = VisitorReaction.extraStay(after: current.extraStay)
            current.since += extra
            current.extraStay += extra
        case .hit, .bully:
            break
        }
        current.eventCount += 1
        current.lastEventAt = now
        // 松开不算「最后遇到的事」：回家时说的还是被拴了
        current.lastEvent = event == .unleash ? .leash : event
        trip = current
        memory.record(event, host: current.hostID, name: current.hostName, at: Date())
        let span = event == .leash ? current.leashedUntil.map { $0 - now } : nil
        let noted = logTrip { $0.record(event, seconds: span, at: Date()) }
        if !noted { onNotice?(event.guestNotice(host: current.hostName)) }
    }

    /// 家里有急事（开会、agent 等你批准、要踢文件、开番茄钟、关了串门）：被拴着也挣断绳子回来。
    /// 连接一断，对方那边的绳子跟着松开，两边对得上
    func recallUrgently() {
        guard let current = trip else { return }
        if current.isLeashed(at: CACurrentMediaTime()) {
            // 写进小报告（回家时冒的气泡会被小报告收掉，写在纸条上才看得到为什么提前回来）
            logTrip { $0.breakFree(at: Date()) }
        }
        recall(force: true)
    }

    /// 在同事家被拴着：菜单里显示还剩多久（nil = 没拴着）
    var leashedLeft: CFTimeInterval? {
        guard let current = trip, let until = current.leashedUntil else { return nil }
        let left = until - CACurrentMediaTime()
        return left > 0 ? left : nil
    }
}

// MARK: - Menu Item

/// 点了就跑一段闭包的菜单项（VisitCompanion 不是 NSObject，没法当 target）
final class VisitActionItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, enabled: Bool, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        isEnabled = enabled
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func fire() { handler() }
}
