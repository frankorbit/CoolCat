import AppKit

// MARK: - Ringside State

/// 正在围观的一场（别人的八角笼）
struct RingsideWatch {
    let link: VisitLink
    let challenger: CatProfile
    let challenged: CatProfile
    /// 发起方开打时的胜率（押注按它定赔率）
    let chance: Double
    let prep: Double
    /// 收到邀请的时刻：这边的「开打第 0 秒」
    let start: CFTimeInterval
    let window: RingsideWindow
    /// 揭晓了：种子、谁赢
    var result: (seed: Int, challengerWins: Bool)?
    var playback: ArenaPlayback?
    /// 押了哪边、几条
    var bet: (side: ArenaScript.Side, stake: Int)?
    /// 押中了拿回多少（揭晓时就放进罐子；散场时才说）
    var payout = 0
    /// 点了叉：窗口收起来，押的照样算，散场时冒一句
    var hidden = false

    /// 这一场（含准备时间）多长、押注什么时候截止
    var script: ArenaScript {
        ArenaScript(seed: result?.seed ?? 0, challengerWins: result?.challengerWins ?? true, prep: prep)
    }

    func chance(of side: ArenaScript.Side) -> Double { side == .challenger ? chance : 1 - chance }

    func name(of side: ArenaScript.Side) -> String {
        (side == .challenger ? challenger : challenged).displayName
    }
}

// MARK: - Ringside

/// 围观八角笼、押小鱼干：
///
///     被挑战方应战（两边都认得围观）→ 给局域网里其他认得围观的同事各发一条 ringside（两边名片、胜率、准备时间）
///     同事那边屏幕右下角弹出一个小笼子：两只猫亮相、定格倒数 10 秒，下面两个筹码「押红方 / 押蓝方」，点一下押 1 条
///     倒数完被挑战方在同一条连接上发 ringResult（种子、谁赢）就关；围观的照它演后半场，押中了按赔率拿回鱼干
///     没等到结果连接就断了（对方关了 App、藏起来了）：这场没打成，押的鱼干退回去
extension VisitCompanion {
    /// 围观小笼子的大小（相对八角笼窗口）
    static let ringsideScale: CGFloat = 0.5
    /// 押注截止后多久还没等到结果就算这场没打成
    static let ringsideResultGrace: CFTimeInterval = 6
    /// 最多请几位同事围观（局域网里人太多时只挑前面这几位）
    static let ringsideMaxGuests = 16

    // MARK: Fighter (Challenged Side)

    /// 应战后请局域网里认得围观的同事来看（不请发起方）：invitation 是发给它们的 ringside，结果（种子、谁赢）先留着。
    /// 连不上的那几位自己会断，不影响开打
    func inviteRingside(_ invitation: VisitMessage, excluding challengerID: String?, seed: Int,
                        challengerWins: Bool) -> RingsideBroadcast? {
        let guests = network.peers.filter { peer in
            peer.ringAware && peer.door != .antisocial && peer.id != challengerID
        }.prefix(Self.ringsideMaxGuests)
        guard !guests.isEmpty else { return nil }
        let links = guests.map { peer -> VisitLink in
            let link = network.connect(to: peer)
            let key = ObjectIdentifier(link)
            ringsideCalls[key] = link
            link.onClose = { [weak self] in self?.ringsideCalls[key] = nil }
            link.send(invitation)
            return link
        }
        return RingsideBroadcast(links: links, seed: seed, challengerWins: challengerWins)
    }

    /// 押注截止：告诉围观的同事谁赢了，发完就关
    func revealRingside() {
        guard var bout = arenaBout, var broadcast = bout.ringside, !broadcast.revealed else { return }
        broadcast.revealed = true
        bout.ringside = broadcast
        arenaBout = bout
        for link in broadcast.links {
            link.send(.ringResult(seed: broadcast.seed, challengerWins: broadcast.challengerWins,
                                  skills: bout.match.playback?.plan), thenClose: true)
        }
    }

    // MARK: Spectator

    /// 同事请我围观：走得开就弹小笼子，走不开直接挂断（不打扰）
    func receivedRingside(challenger: CatProfile, challenged: CatProfile, chance: Double, prep: Double,
                          resources: [ArenaSkillPlan.Resource]?, link: VisitLink) {
        let key = ObjectIdentifier(link)
        pendingGuests[key] = nil
        guard ringsideRefusal() == nil, chance.isFinite, prep > 0 else {
            link.close()
            return
        }
        ArenaLibrary.shared.prepare(challenger, challenged, resources: resources)
        let window = RingsideWindow()
        window.onBet = { [weak self] side in self?.betOnRingside(side) }
        window.onDismiss = { [weak self] in self?.hideRingside() }
        let odds = min(CombatPower.maxChance, max(CombatPower.minChance, chance))
        ringside = RingsideWatch(link: link, challenger: challenger, challenged: challenged, chance: odds,
                                 prep: min(ArenaScript.maxPrep, prep), start: CACurrentMediaTime(), window: window)
        if let resources {
            ringside?.playback = ArenaPlayback(receiving: .init(resources: resources, casts: []), prelude: true)
        }
        link.onMessage = { [weak self, weak link] message in
            guard let self, let link, self.ringside?.link === link,
                  case let .ringResult(seed, challengerWins, skills) = message else { return }
            self.revealedRingside(seed: seed, challengerWins: challengerWins, skills: skills)
        }
        link.onClose = { [weak self, weak link] in
            guard let self else { return }
            self.incoming[key] = nil
            // 没等到结果就断了：这场没打成
            guard let watch = self.ringside, watch.link === link, watch.result == nil else { return }
            self.cancelRingside(notice: "🥊 「\(watch.name(of: .challenger))」和「\(watch.name(of: .challenged))」那一场没打成")
        }
        onNotice?("🥊 「\(challenger.displayName)」和「\(challenged.displayName)」在八角笼开打了！右下角押小鱼干")
    }

    /// 围观不了的原因（nil = 弹小笼子）
    private func ringsideRefusal() -> VisitBusyReason? {
        guard CatSettings.shared.visits else { return .off }
        if CatSettings.shared.visitDoorMode == .antisocial { return .closed }
        // 开会（可能在共享屏幕）、藏起来、专注……都不打扰
        if let busy = busyReason?() { return busy }
        if arenaBout != nil || arenaInvite != nil || ringside != nil { return .away }
        return nil
    }

    /// 点了筹码：押 1 条（只能押一边，最多 5 条，倒数完就不收了）
    func betOnRingside(_ side: ArenaScript.Side) {
        guard var watch = ringside, watch.result == nil else { return }
        let time = CACurrentMediaTime() - watch.start
        guard time < watch.script.betsClose else { return }
        if let bet = watch.bet, bet.side != side || bet.stake >= Wager.maxStake { return }
        guard MyFishJar.shared.take(1) else { return }
        watch.bet = (side, (watch.bet?.stake ?? 0) + 1)
        ringside = watch
    }

    /// 揭晓：押中了马上把鱼干放进罐子（散场前关掉 App 也不吃亏），散场时再说
    private func revealedRingside(seed: Int, challengerWins: Bool, skills: ArenaSkillPlan?) {
        guard var watch = ringside, watch.result == nil else { return }
        watch.result = (seed, challengerWins)
        let previous = watch.playback
        watch.playback = skills.map { ArenaPlayback(receiving: $0, previous: previous) }
        if let bet = watch.bet, (bet.side == .challenger) == challengerWins {
            watch.payout = Wager.payout(stake: bet.stake, chance: watch.chance(of: bet.side))
            MyFishJar.shared.add(watch.payout)
        }
        ringside = watch
    }

    /// 点了叉：小笼子收起来，押的照样算
    func hideRingside() {
        guard var watch = ringside else { return }
        watch.hidden = true
        watch.window.orderOut(nil)
        ringside = watch
    }

    /// 不看了（自己要上场、关了串门、藏起来、对方断了）：没揭晓的押注退回去
    func cancelRingside(notice: String?) {
        guard let watch = ringside else { return }
        ringside = nil
        watch.window.orderOut(nil)
        watch.link.onMessage = nil
        watch.link.close()
        guard watch.result == nil, let bet = watch.bet else {
            if let notice { onNotice?(notice) }
            return
        }
        MyFishJar.shared.add(bet.stake)
        onNotice?((notice ?? "🥊 不看了") + "，押的 \(bet.stake) 条小鱼干退回鱼干罐")
    }

    /// 推一帧围观的小笼子（摆在这块屏幕右下角）
    func stepRingside(now: CFTimeInterval, screen: NSScreen, unit: CGFloat) {
        guard let watch = ringside else { return }
        let time = now - watch.start
        let script = watch.script
        if watch.result == nil && time > script.betsClose + Self.ringsideResultGrace {
            cancelRingside(notice: "🥊 「\(watch.name(of: .challenger))」和「\(watch.name(of: .challenged))」那一场没等到结果")
            return
        }
        guard time < script.playbackDuration else {
            finishRingside(watch)
            return
        }
        // 开会时（可能在共享屏幕）先收起来，照样计时
        guard !watch.hidden, busyReason?() != .meeting else {
            if watch.window.isVisible { watch.window.orderOut(nil) }
            return
        }
        // Do not play a placeholder seed while the reveal is in flight.
        let playTime = watch.result == nil ? min(time, script.betsClose - 0.01) : time
        watch.window.show(match: ringsideMatch(watch), time: playTime, bar: ringsideBar(watch, time: time),
                          on: screen, unit: unit * Self.ringsideScale)
    }

    /// 散场：收起小笼子，说一句押注输赢
    private func finishRingside(_ watch: RingsideWatch) {
        ringside = nil
        watch.window.orderOut(nil)
        watch.link.close()
        guard let result = watch.result else { return }
        let winner = result.challengerWins ? watch.challenger.displayName : watch.challenged.displayName
        guard let bet = watch.bet else {
            onNotice?("🥊 八角笼散场：「\(winner)」赢了")
            return
        }
        let jar = MyFishJar.shared.value
        onNotice?(watch.payout > 0
            ? "🎰 押中了！「\(winner)」赢了，\(bet.stake) 条换回 \(watch.payout) 条小鱼干（鱼干罐 \(jar) 条）"
            : "💸 押错了，「\(winner)」赢了，\(bet.stake) 条小鱼干打了水漂（鱼干罐 \(jar) 条）")
    }

    /// 围观时画的那一场：左边发起方、右边被挑战方，都不是自家猫
    private func ringsideMatch(_ watch: RingsideWatch) -> ArenaMatch {
        let script = watch.script
        let before = (CombatPower.of(watch.challenger), CombatPower.of(watch.challenged))
        let after = (watch.challenger.accountCombat == true ? before.0 : CombatPower.applying(.challenger, won: script.challengerWins, chance: watch.chance, to: before.0),
                     watch.challenged.accountCombat == true ? before.1 : CombatPower.applying(.challenged, won: !script.challengerWins, chance: 1 - watch.chance,
                                          to: before.1))
        var match = ArenaMatch(script: script, mySide: .challenger,
                               myName: watch.challenger.displayName, opponent: watch.challenged,
                               myPower: (before.0, after.0), theirPower: (before.1, after.1))
        match.leftCat = watch.challenger
        match.playback = watch.playback
        match.prepCaption = "押注中：点下面的筹码押小鱼干"
        let winner = watch.name(of: script.winner)
        if let bet = watch.bet {
            let won = bet.side == script.winner
            match.spectatorResult = SpectatorResult(title: "「\(winner)」赢了！", good: won,
                                                    line: won ? "🎰 押中了：\(bet.stake) 条换回 \(watch.payout) 条 🐟"
                                                        : "💸 押错了：\(bet.stake) 条打了水漂")
        } else {
            match.spectatorResult = SpectatorResult(title: "「\(winner)」赢了！", good: true, line: nil)
        }
        return match
    }

    /// 小笼子下面那条押注栏
    private func ringsideBar(_ watch: RingsideWatch, time: Double) -> RingsideBar {
        let script = watch.script
        var bar = RingsideBar(names: (watch.challenger.displayName, watch.challenged.displayName),
                              chances: (watch.chance, 1 - watch.chance), jar: MyFishJar.shared.value)
        bar.bet = watch.bet.map { RingsideBar.Bet(side: $0.side, stake: $0.stake) }
        let open = watch.result == nil && time < script.betsClose
        bar.open = open
        if open {
            let left = max(1, Int((script.betsClose - time).rounded(.up)))
            bar.status = bar.jar == 0 && watch.bet == nil
                ? "⏱ \(left) 秒 · 鱼干罐空了，明天补到 \(MyFishJar.allowance) 条"
                : "⏱ \(left) 秒 · 点筹码押 1 条，最多 \(Wager.maxStake) 条，只能押一边"
        } else if watch.result == nil {
            bar.status = "等裁判揭晓…"
        } else if script.phase(at: script.playbackTime(time)) >= .result {
            let winner = watch.name(of: script.winner)
            if let bet = watch.bet {
                bar.status = watch.payout > 0 ? "🎰 「\(winner)」赢了 · \(bet.stake) 条换回 \(watch.payout) 条"
                    : "💸 「\(winner)」赢了 · 押的 \(bet.stake) 条没了"
            } else {
                bar.status = "「\(winner)」赢了"
            }
        } else if let bet = watch.bet {
            bar.status = "押了「\(watch.name(of: bet.side))」\(bet.stake) 条 · 开打！"
        } else {
            bar.status = "没押 · 看个热闹"
        }
        return bar
    }
}
