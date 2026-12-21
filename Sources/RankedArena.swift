import AppKit
import ArcadeArt

/// Official fights never pass through peer-to-peer duel, local XP or the local fish jar.
final class RankedArena: NSObject {
    private let visits: VisitCompanion
    private var cloud: CloudVisitClient { visits.network.cloud }
    private var observed = Set<String>()
    private var requested = Set<String>()
    private(set) var watching = Set<String>()
    private(set) var betting = Set<String>()
    private var lastPenalty = 0
    private var accountID: Int?
    private var receivedAt = 0.0
    func seconds(_ m: BattleTicket) -> Int {
        guard let state = cloud.battle, m.phase == "sealed" else { return 0 }
        return max(0,Int(ceil(m.deadline-state.now-(CACurrentMediaTime()-receivedAt))))
    }
    func isLive(_ m: BattleTicket) -> Bool {
        guard let state = cloud.battle, let end = m.endsAt else { return false }
        return m.phase == "done" && end-state.now > CACurrentMediaTime()-receivedAt
    }
    func showsCard(_ m: BattleTicket) -> Bool {
        if m.phase == "sealed" || isLive(m) { return true }
        guard m.phase == "done", m.support != nil, let state = cloud.battle, let end = m.endsAt else { return false }
        // Keep the card on screen while waiting for the first post-fight poll.
        return end + 10 - state.now > CACurrentMediaTime() - receivedAt
    }
    var playing: Bool { replay != nil || glove.active != 0 }
    private var replay: (match: ArenaMatch, start: Double, window: ArenaWindow)?
    let card = ArcadeCardPanel()
    func openMedals(returning: @escaping () -> Void = {}) {
        guard let state = cloud.battle else { return }
        card.showMedals(state, returning:returning)
        cloud.refresh()
    }
    private let styles = ["均衡", "迅捷", "强攻", "坚韧"]

    init(visits: VisitCompanion) { self.visits = visits }

    func grow(_ source: BondSource) {
        guard source != .visit, cloud.connected, cloud.battle != nil else { return }
        cloud.battleCommand(["op":"grow","source":source.rawValue,"event":UUID().uuidString]) { _ in }
    }

    var glove = CCGloveCue()

    private func observeGlove(_ m: BattleTicket, me: Int, serverTime: Double) {
        guard m.supported, let side = m.fighters.firstIndex(where: { $0.uid == me }) else { return }
        let remaining = (m.playAt ?? m.deadline) - serverTime
        ccGloveObserve(&glove, Int64(me), m.id, m.phase, Int32(side), remaining, CACurrentMediaTime())
    }

    func receive(_ state: BattleState) {
        guard let me = cloud.user?.id else { return }
        if accountID != me {
            card.dismiss()
            accountID = me
            lastPenalty = 0
            watching.removeAll()
            betting.removeAll()
            observed.removeAll()
            requested.removeAll()
            replay?.window.orderOut(nil)
            replay = nil
        }
        let penalty = state.conductPenalty ?? 0
        if penalty > lastPenalty, let notice = state.conductNotice { visits.onNotice?(notice) }
        lastPenalty = penalty
        card.updateMedals(state)
        if let medal = state.medals?.first {
            let key = "arena.medalNotice.\(me)"
            if medal.weekStart > UserDefaults.standard.integer(forKey:key) {
                UserDefaults.standard.set(medal.weekStart, forKey:key)
                visits.onNotice?("周冠军奖章已到账！在八角笼排行榜查看")
            }
        }
        let ids = Set(state.matches.map(\.id))
        receivedAt = CACurrentMediaTime()
        betting.formIntersection(state.matches.filter { $0.phase == "sealed" && $0.stake == 0 }.map(\.id))
        watching.formIntersection(ids)
        requested.formIntersection(ids)
        var seen = Set<String>()
        for m in state.matches where m.supported {
            let mine = m.fighters.firstIndex { $0.uid == me }
            if mine != nil { observeGlove(m, me: me, serverTime: state.now) }
            let key = m.id + m.phase
            seen.insert(key)
            if !observed.contains(key) {
                let a = m.fighters[0].card.displayName
                if mine != nil || watching.contains(m.id) || m.stake > 0 {
                    ArenaLibrary.shared.prepare(m.fighters[0].card, m.fighters[1].card)
                }
                if m.phase == "invite" && mine == 1 {
                    if CatSettings.shared.fullClickThrough {
                        visits.onNotice?("「\(a)」邀请你参加正式赛，按住 ⌥ 点八角笼应战")
                    }
                } else if m.phase == "sealed", mine != nil {
                    visits.onNotice?("已应战，封盘后自动开播")
                }
            }
            if m.phase == "done", mine != nil || watching.contains(m.id) || m.stake > 0,
               !requested.contains(m.id), visits.arenaBout == nil {
                requested.insert(m.id)
                read(m.id, live: true)
            }
        }
        observed = seen
    }

    private func read(_ id: String, live: Bool) {
        cloud.battleCommand(["op":"read","id":id]) { [weak self] result in
            guard let self else { return }
            guard case .success(let data) = result,
                  let r = try? JSONDecoder().decode(BattleResponse.self, from: data),
                  r.match.id == id, let at = r.match.playAt, let me = self.cloud.user?.id,
                  let match = Self.resolve(r.match, me: me) else {
                if case .failure = result { self.requested.remove(id) }
                if !live { self.visits.onNotice?("暂时取不到战报") }
                return
            }
            let elapsed = live ? r.now - at : 0
            guard elapsed < match.script.playbackDuration else { return }
            let start = CACurrentMediaTime() - elapsed
            if live, match.leftCat == nil, !self.visits.isOut, self.visits.arenaBout == nil,
               self.visits.fight == nil, self.visits.clawGrab == nil,
               let i = r.match.fighters.firstIndex(where: { $0.uid == me }), let awards = r.match.awards {
                self.replay?.window.orderOut(nil)
                self.replay = nil
                self.visits.arenaBout = ArenaBout(match: match, start: start, window: ArenaWindow(),
                    stamina: (r.match.fighters[i].stamina, awards[i].stamina))
            } else if self.visits.arenaBout == nil {
                self.replay?.window.orderOut(nil)
                self.replay = (match,start,ArenaWindow())
            }
        }
    }

    static func resolve(_ m: BattleTicket, me: Int) -> ArenaMatch? {
        guard m.supported, m.phase == "done", let report = m.report, let script = ArenaScript(report: report),
              let awards = m.awards, awards.count == 2 else { return nil }
        let mine = m.fighters.firstIndex { $0.uid == me }
        let i = mine ?? 0, j = 1-i
        let a = m.fighters[i], b = m.fighters[j]
        var match = ArenaMatch(script: script, mySide: i == 0 ? .challenger : .challenged,
            myName: a.card.displayName, opponent: b.card, myPower: (a.power,awards[i].power),
            theirPower: (b.power,awards[j].power), leftCat: mine == nil ? a.card : nil, localCard: a.card)
        let reason = ["ko":"击倒","points":"血量判定","decider":"加赛"][report.endReason] ?? ""
        let extra = mine == nil ? (m.stake == 0 ? "围观" : "押 \(m.stake) 条 · 返还 \(m.payout) 条")
            : "经验 +\(awards[i].xp) · 体力 \(awards[i].stamina)"
        match.spectatorResult = SpectatorResult(title: m.fighters[report.winner].card.displayName + " 胜",
            good: mine == nil ? m.stake == 0 || m.payout > 0 : match.iWon, line: "\(reason) · \(extra)")
        match.playback = ArenaPlayback(host: match)
        return match
    }

    func step(now: Double, screen: NSScreen, unit: CGFloat) {
        guard let replay else { return }
        let elapsed = now - replay.start
        guard elapsed >= 0 else { return }
        if elapsed >= replay.match.script.playbackDuration || visits.arenaBout != nil {
            replay.window.orderOut(nil)
            self.replay = nil
            return
        }
        replay.window.show(replay.match, time: elapsed, on: screen, unit: unit,
                           onScreen: visits.busyReason?() != .meeting)
    }

    var openFish: (() -> Void)?
    func menu() -> NSMenuItem {
        let root = NSMenuItem(title: "八角笼 · 正式赛", action: nil, keyEquivalent: "")
        let menu = NSMenu()
        root.submenu = menu
        func add(_ title: String, _ body: [String:Any]? = nil, to list: NSMenu? = nil) {
            let item = NSMenuItem(title: title, action: body == nil ? nil : #selector(choose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = body
            (list ?? menu).addItem(item)
        }
        if let reason = cloud.rankedUnavailableReason {
            add(reason)
            return root
        }
        guard let state = cloud.battle, let me = cloud.user?.id else { return root }
        add("战力 \(state.power) · 经验 \(state.xp)/\(state.need) · 体力 \(state.stamina)")
        add("\(state.wins) 胜 \(state.losses) 负 · 正式鱼干罐 \(state.fish) 条")
        if let medals = state.medals {
            add("周冠军奖章 · \(medals.count) 枚…",["op":"medals"])
            add("体力满 15 可参赛，体力不影响胜负")
            if let notice = state.conductNotice { add(notice) }
            add("流派保密 · 预计胜率按本场战力计算")
        }
        if let wallet = state.wallet {
            add("爪币 \(wallet.balance) · 今日奖励 \(wallet.bets)/2 场 · 购买小鱼干…",["op":"pawStore"])
        }
        add(String(format: "攻 %.1f · 防 %.1f · 速度 %d · 暴击 %d%% · 闪避 %d%%",
                   Double(state.atk200)/200, Double(state.def200)/200, state.speed, state.crit, state.evade))
        menu.addItem(.separator())
        var busy = false
        for m in state.matches where m.supported && m.phase != "done" {
            let mine = m.fighters.firstIndex { $0.uid == me }
            let a = m.fighters[0].card.displayName, b = m.fighters[1].card.displayName
            let seconds = max(0,Int(ceil(m.deadline-state.now)))
            add("\(a) vs \(b) · \(seconds) 秒 · \(Double(m.odds)/100)% / \(Double(10000-m.odds)/100)%")
            if let i = mine {
                busy = true
                let f = m.fighters[i]
                add("预计经验 · 胜 +\(f.winXP) / 负 +\(f.loseXP)")
                if m.phase == "invite" {
                    if i == 1 { add("应战",["op":"accept","id":m.id]) }
                    add(i == 0 ? "撤回战书" : "拒绝",["op":"decline","id":m.id])
                }
            } else if m.phase == "sealed" {
                add(watching.contains(m.id) ? "已加入围观" : "围观",["op":"watch","id":m.id])
                if m.stake == 0 && state.fish > 0 {
                    for i in 0...1 {
                        let item = NSMenuItem(title: "押 \(i == 0 ? a : b)", action: nil, keyEquivalent: "")
                        let choices = NSMenu()
                        item.submenu = choices
                        menu.addItem(item)
                        for n in 1...min(5,state.fish) {
                            add("\(n) 条",["op":"bet","side":i,"stake":n,"id":m.id],to:choices)
                        }
                    }
                } else if m.stake > 0 { add("已押 \(m.stake) 条") }
            }
        }
        if !busy {
            for (i,title) in styles.enumerated() {
                let detail = state.weekStart == nil ? "" : "   克制" + styles[(i+1)%4] + " · 被" + styles[(i+3)%4] + "克制"
                add((i == state.style ? "✓ " : "　") + title + detail,["op":"style","style":i])
            }
            menu.addItem(.separator())
            let peers = cloud.friends.filter { $0.online && $0.ranked == true }
            if peers.isEmpty { add("暂无支持正式赛的在线好友") }
            for f in peers { add("挑战 \(f.name) · @\(f.username)",["op":"challenge","peer":f.id]) }
        }
        if let id = state.last { add("回放最近一场",["op":"read","id":id]) }
        return root
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard let body = item.representedObject as? [String:Any] else { return }
        performAction(body)
    }

    func performAction(_ body: [String:Any]) {
        var body = body
        guard let op = body["op"] as? String else { return }
        if op == "medals" { openMedals(); return }
        if op == "pawStore" { openFish?(); return }
        if let id = body["id"] as? String {
            if op == "read" { read(id,live:false); return }
            if op == "watch" {
                guard let m = cloud.battle?.matches.first(where: { $0.id == id }) else { return }
                if isLive(m) {
                    watching.insert(id)
                    if requested.insert(id).inserted { read(id,live:true) }
                } else if m.phase == "sealed" {
                    // Claim a seat now. Playback still fetches its own report after sealing.
                    cloud.battleCommand(["op":"read","id":id]) { [weak self] result in
                        switch result {
                        case .success:
                            self?.watching.insert(id)
                            self?.visits.onNotice?("已加入围观")
                        case .failure(let error): self?.visits.onNotice?(error.localizedDescription)
                        }
                    }
                }
                return
            }
            if op == "bet" {
                guard let m = cloud.battle?.matches.first(where: { $0.id == id }), seconds(m)>0,
                      m.stake == 0, betting.insert(id).inserted else { return }
                if let eligible = m.pawEligible { body["paw"] = eligible }
            }
        }
        cloud.battleCommand(body) { [weak self] result in
            switch result {
            case .failure(let error):
                if op == "bet", let id = body["id"] as? String { self?.betting.remove(id) }
                self?.visits.onNotice?(error.localizedDescription)
            case .success(let data):
                if (op == "challenge" || op == "accept"),
                   let response = try? JSONDecoder().decode(BattleResponse.self,from:data),
                   response.match.supported, let self, let me = self.cloud.user?.id {
                    self.observeGlove(response.match, me: me, serverTime: response.now)
                    guard op == "challenge" else { return }
                    let f = response.match.fighters[0]
                    self.visits.onNotice?("已下战书 · 预计经验 胜 +\(f.winXP) / 负 +\(f.loseXP)")
                } else if op == "bet" { self?.visits.onNotice?("押注成功") }
            }
        }
    }
}
