import AppKit

// MARK: - Arena State

/// 我下给同事的战书：连着对方，等它点应战
struct ArenaChallenge {
    let peerName: String
    let link: VisitLink
    let since: CFTimeInterval
    /// 送出去的名片：对方按这上面的战斗力、体力掷骰子，回来算涨跌也照它算（等回信这会儿体力还在回）
    let card: CatProfile
}

/// 同事下给我的战书：自家猫头顶冒个气泡问你应不应战
struct ArenaInvite {
    let profile: CatProfile
    /// 发起方这次启动的编号（请同事围观时不发给它）
    let from: String?
    /// 发起方认得围观：应战时开准备时间、请同事押注
    let ring: Bool
    let link: VisitLink
    let bubble: VisitBubbleWindow
    var age: CFTimeInterval = 0
}

/// 正在演的一场八角笼
struct ArenaBout {
    let match: ArenaMatch
    let start: CFTimeInterval
    let window: ArenaWindow
    /// 自家猫体力的涨跌（散场气泡里写）
    let stamina: (before: Int, after: Int)
    /// 请来围观的同事（被挑战方才有）：准备时间倒数完在这些连接上揭晓结果
    var ringside: RingsideBroadcast?
}

/// 被挑战方请同事围观：连着每位同事，押注截止时告诉它们谁赢
struct RingsideBroadcast {
    let links: [VisitLink]
    let seed: Int
    let challengerWins: Bool
    var revealed = false
}

/// 八角笼这一帧要 AppDelegate 怎么摆自家猫
enum ArenaCatControl: Equatable {
    /// 没在打
    case none
    /// 猫在笼子里（屏幕坐标）：座位空着、桌面上的猫藏起来
    case hold(CGPoint)
    /// 散场：从这儿跳出笼子，自己走回座位
    case release(CGPoint)
}

// MARK: - Arena

/// 约架（八角笼）：
///
///     发起方 → challenge（我的名片：战斗力、体力）
///     被挑战方 → 头顶冒气泡问主人应不应战（30 秒没点算没理）→ 应战就掷骰子、回 duel（种子、谁赢、输的伤）/ 不应战回 busy
///     开打前各自记录消耗（登录后只上报体力事件），按同一个种子演同一场：
///     八角笼升起，自家猫跳进笼子，三个回合打完分胜负，笼子升走，猫自己走回座位
///     两边都认得围观（challenge 带 ring）：亮相后定格 30 秒准备时间，被挑战方同时请局域网里的同事围观押注
///     （VisitCompanionRingside），倒数完再揭晓结果
extension VisitCompanion {
    /// 战书等对方点多久（对方 30 秒没点算没理，这边多等 10 秒）
    static let challengeTimeout: CFTimeInterval = answerWindow + 10
    /// 和同一位同事打完一场，多久以后才能再约
    static let arenaCooldown: TimeInterval = 10 * 60

    var isInArena: Bool { arenaBout != nil }

    /// 菜单里显示：现在下不了战书的原因（nil = 下得了）
    func challengeBlocker(for peer: VisitNetwork.Peer, now: Date = Date()) -> String? {
        guard peer.acceptsChallenges else { return "对方版本太旧，接不了战书" }
        guard CatSettings.shared.visits, !CatSettings.shared.visitDoorMode.staysHome else { return "不合群中" }
        if peer.door == .antisocial { return "对方不合群" }
        if MyStamina.shared.isTired { return "你家猫累趴了 ⚡\(MyStamina.shared.value)" }
        if arenaBout != nil { return "正在八角笼里打" }
        if arenaChallenge != nil { return "战书还在路上" }
        if arenaInvite != nil { return "先回了别人的战书" }
        if isOut { return "你家猫出门了" }
        if fight != nil || fightRequest != nil || clawGrab != nil { return "你家猫正忙着" }
        if let until = arenaCooldowns[peer.name], until > now {
            return "刚打过，\(Int(until.timeIntervalSince(now) / 60) + 1) 分钟后再约"
        }
        return nil
    }

    /// 菜单里的胜率（旧版和纯局域网不知道对方体力时，按满的算）
    func challengeOdds(for peer: VisitNetwork.Peer) -> Double {
        CombatPower.winChance(mine: MyCombatPower.shared.value, theirs: peer.power ?? CombatPower.initial,
                              myStamina: MyStamina.shared.value, theirStamina: peer.stamina ?? Stamina.maximum)
    }

    // MARK: Challenger

    /// 给这位同事下战书
    func challenge(_ peer: VisitNetwork.Peer) {
        guard challengeBlocker(for: peer) == nil else { return }
        let link = network.connect(to: peer)
        let card = CatProfile.mine
        ArenaLibrary.shared.prepare(card)
        arenaChallenge = ArenaChallenge(peerName: peer.name, link: link, since: CACurrentMediaTime(), card: card)
        link.onMessage = { [weak self] message in self?.handleChallengeReply(message) }
        link.onClose = { [weak self, weak link] in
            guard let self, let link, self.arenaChallenge?.link === link else { return }
            self.arenaChallenge = nil
            self.onNotice?(link.didConnect ? "🥊 「\(peer.name)」那边断了，战书没送到" : "🥊 连不上「\(peer.name)」，战书没送到")
        }
        link.send(.challenge(profile: card, from: network.myID, ring: true))
        onNotice?("🥊 战书送到「\(peer.name)」家了，等它应战…")
    }

    private func handleChallengeReply(_ message: VisitMessage) {
        guard let current = arenaChallenge else { return }
        switch message {
        case let .duel(profile, seed, challengerWins, injuries, prep, skills):
            ArenaLibrary.shared.prepare(current.card, profile, resources: skills?.resources)
            dropChallengeLink()
            let theirBefore = CombatPower.of(profile)
            // 和对方掷骰子时用的是同一个胜率（两边名片上的战斗力、体力），涨跌才对得上
            let chance = CombatPower.winChance(mine: CombatPower.of(current.card), theirs: theirBefore,
                                               myStamina: Stamina.of(current.card), theirStamina: Stamina.of(profile))
            let myPower = MyCombatPower.shared.record(.challenger, won: challengerWins, chance: chance)
            let stamina = MyStamina.shared.spend(.challenger, won: challengerWins)
            if !challengerWins {
                MyInjuries.shared.state.add(Self.injuries(from: injuries), at: Date())
            }
            let theirAfter = profile.accountCombat == true ? theirBefore
                : CombatPower.applying(.challenged, won: !challengerWins, chance: 1 - chance, to: theirBefore)
            startArena(ArenaMatch(script: ArenaScript(seed: seed, challengerWins: challengerWins, prep: prep ?? 0),
                                  mySide: .challenger,
                                  myName: current.card.displayName, opponent: profile, myPower: myPower,
                                  theirPower: (theirBefore, theirAfter), localCard: current.card,
                                  playback: skills.map { ArenaPlayback(receiving: $0) }), stamina: stamina,
                       cooldownKey: current.peerName)
        case .busy(let raw):
            dropChallengeLink()
            let reason = raw.flatMap(VisitBusyReason.init(rawValue:)) ?? .declined
            switch reason {
            case .declined: onNotice?("🥊 「\(current.peerName)」没接你的战书，怂了")
            case .noAnswer: onNotice?("🥊 「\(current.peerName)」一直没理你的战书")
            default: onNotice?("🥊 " + reason.notice(host: current.peerName))
            }
        default:
            break
        }
    }

    private func dropChallengeLink() {
        guard let current = arenaChallenge else { return }
        arenaChallenge = nil
        current.link.onMessage = nil
        current.link.onClose = nil
        current.link.close()
    }

    // MARK: Challenged

    /// 收到战书：走得开就冒气泡问你应不应战，走不开直接回 busy
    func receivedChallenge(from profile: CatProfile, peerID: String?, ring: Bool, link: VisitLink) {
        let key = ObjectIdentifier(link)
        if let reason = challengeRefusal(from: profile) {
            link.send(.busy(reason: reason.rawValue), thenClose: true)
            return
        }
        // 连接留在 incoming 里，等它真的关了再放手：回 duel / busy 要等发完才关
        pendingGuests[key] = nil
        let bubble = VisitBubbleWindow()
        ArenaLibrary.shared.prepare(profile, CatProfile.mine)
        bubble.update(content: Self.challengeBubbleContent(for: profile))
        bubble.setOpenProgress(0)
        bubble.onReply = { [weak self] in self?.answerChallenge(accept: true) }
        bubble.onDismiss = { [weak self] in self?.answerChallenge(accept: false) }
        arenaInvite = ArenaInvite(profile: profile, from: peerID, ring: ring, link: link, bubble: bubble)
        link.onMessage = nil
        link.onClose = { [weak self, weak link] in
            guard let self else { return }
            defer { self.incoming[key] = nil }
            // 对方等不及先走了：收起气泡
            guard let invite = self.arenaInvite, invite.link === link else { return }
            invite.bubble.orderOut(nil)
            self.arenaInvite = nil
        }
    }

    /// 接不了战书的原因（nil = 问主人）
    private func challengeRefusal(from profile: CatProfile) -> VisitBusyReason? {
        guard CatSettings.shared.visits else { return .off }
        if CatSettings.shared.visitDoorMode == .antisocial { return .closed }
        if let busy = busyReason?() { return busy }
        if MyStamina.shared.isTired { return .tired }
        if arenaInvite != nil || arenaChallenge != nil { return .queued }
        if arenaBout != nil || isOut || fight != nil || fightRequest != nil || clawGrab != nil { return .away }
        // 正在围观别人打：看完再说
        if ringside != nil { return .away }
        return nil
    }

    /// 战书气泡：谁、多强、你家猫赢了涨多少、胜率
    private static func challengeBubbleContent(for profile: CatProfile) -> VisitBubbleContent {
        let theirs = CombatPower.of(profile), stamina = Stamina.of(profile)
        let chance = CombatPower.winChance(mine: MyCombatPower.shared.value, theirs: theirs,
                                           myStamina: MyStamina.shared.value, theirStamina: stamina)
        return VisitBubbleContent(
            header: "🥊 「\(profile.displayName)」（⚔️ \(theirs) ⚡ \(stamina)）向你家猫下战书！",
            text: "八角笼里见：你家猫 ⚔️ \(MyCombatPower.shared.value) ⚡ \(MyStamina.shared.value)，"
                + "胜率 \(Int((chance * 100).rounded()))%，\(CombatPower.duelTerms(chance: chance))。不想打就点叉",
            showReplyButton: true, showDismissButton: true, style: .openedLetter, replyTitle: "应战", isChallenge: true)
    }

    /// 应不应战：应战就由这边掷骰子定输赢，告诉对方，两边一起开打
    func answerChallenge(accept: Bool, reason: VisitBusyReason = .declined) {
        guard let invite = arenaInvite else { return }
        arenaInvite = nil
        invite.bubble.orderOut(nil)
        // 回的话发完才关：关了再从 incoming 里放手
        let key = ObjectIdentifier(invite.link)
        invite.link.onClose = { [weak self] in self?.incoming[key] = nil }
        guard accept else {
            invite.link.send(.busy(reason: reason.rawValue), thenClose: true)
            return
        }
        // 点之前状况变了（出门了、累了、开会了……）：照实回绝
        if let refusal = challengeRefusal(from: invite.profile) {
            invite.link.send(.busy(reason: refusal.rawValue), thenClose: true)
            return
        }
        let card = CatProfile.mine
        let theirBefore = CombatPower.of(invite.profile)
        let chance = CombatPower.winChance(mine: MyCombatPower.shared.value, theirs: theirBefore,
                                           myStamina: MyStamina.shared.value, theirStamina: Stamina.of(invite.profile))
        let iWin = Double.random(in: 0..<1) < chance
        let seed = Int.random(in: 0..<Int(Int32.max))
        let injuries = VisitFight.pickInjuries { Double.random(in: 0..<1) }
        // 发起方认得围观才开准备时间（旧版本收到 prep 也不认，会马上开打，两边就对不上了）
        let prep = invite.ring ? VisitService.ringPrep : 0
        let myPower = MyCombatPower.shared.record(.challenged, won: iWin, chance: chance)
        let stamina = MyStamina.shared.spend(.challenged, won: iWin)
        if !iWin { MyInjuries.shared.state.add(injuries, at: Date()) }
        let theirAfter = invite.profile.accountCombat == true ? theirBefore
            : CombatPower.applying(.challenger, won: !iWin, chance: 1 - chance, to: theirBefore)
        var match = ArenaMatch(script: ArenaScript(seed: seed, challengerWins: !iWin, prep: prep), mySide: .challenged,
                               myName: card.displayName, opponent: invite.profile, myPower: myPower,
                               theirPower: (theirBefore, theirAfter), localCard: card)
        let playback = ArenaPlayback(host: match)
        match.playback = playback
        invite.link.send(.duel(profile: card, seed: seed, challengerWins: !iWin, injuries: injuries.map(\.rawValue),
                               prep: prep > 0 ? prep : nil, skills: playback.plan),
                         thenClose: true)
        let ringside = prep > 0
            ? inviteRingside(.ringside(challenger: invite.profile, challenged: card, chance: 1 - chance, prep: prep,
                                       resources: playback.plan.resources),
                             excluding: invite.from, seed: seed, challengerWins: !iWin)
            : nil
        if let count = ringside?.links.count { match.prepCaption = "请了 \(count) 位同事围观押注" }
        startArena(match, stamina: stamina, cooldownKey: invite.profile.displayName, ringside: ringside)
    }

    /// 摆好问你应不应战的气泡；30 秒没点算没理
    func stepArenaInvite(dt: CGFloat, anchor: HomeBubbleAnchor, above other: VisitBubbleWindow?) {
        guard var invite = arenaInvite else { return }
        invite.age += Double(dt)
        guard invite.age < Self.answerWindow else {
            arenaInvite = invite
            answerChallenge(accept: false, reason: .noAnswer)
            return
        }
        let openProgress = CGFloat(min(1, max(0, (invite.age - Self.bubbleClosedHold) / Self.bubbleOpenDuration)))
        invite.bubble.setOpenProgress(openProgress)
        var point = anchor.point
        if let other, other.isVisible { point.y = max(point.y, other.frame.maxY + 4) }
        invite.bubble.place(aboveHead: point, in: anchor.bounds, alpha: anchor.edgeAlpha)
        arenaInvite = invite
    }

    // MARK: Bout

    /// cooldownKey：菜单里认人用的名字（发起方用对方登记的名字，名片上的名字可能和登记的对不上）
    private func startArena(_ match: ArenaMatch, stamina: (before: Int, after: Int), cooldownKey: String,
                            ringside: RingsideBroadcast? = nil) {
        arenaCooldowns[cooldownKey] = Date().addingTimeInterval(Self.arenaCooldown)
        notebook.fought(won: match.iWon, guest: match.opponent.displayName)
        network.refreshAdvertisement()
        // 正在围观别人那一场（发战书前就开始看了）：自己要上场，那场不看了
        cancelRingside(notice: nil)
        arenaBout = ArenaBout(match: match, start: CACurrentMediaTime(), window: ArenaWindow(), stamina: stamina,
                              ringside: ringside)
        onNotice?("🥊 八角笼约架：你家猫 vs 「\(match.opponent.displayName)」，开打！")
    }

    /// 推一帧八角笼；告诉 AppDelegate 自家猫这一帧摆在哪
    func stepArena(now: CFTimeInterval, screen: NSScreen, unit: CGFloat) -> ArenaCatControl {
        // 战书等太久：算了
        if let current = arenaChallenge, now - current.since > Self.challengeTimeout + (current.link.usesRelay ? 16 : 0) {
            dropChallengeLink()
            onNotice?("🥊 「\(current.peerName)」一直没回战书")
        }
        guard let bout = arenaBout else { return .none }
        let time = now - bout.start
        let script = bout.match.script
        if time < 0 { return .none }
        if time >= script.betsClose { revealRingside() }
        guard time < script.playbackDuration else {
            let exit = bout.window.myFeetOnScreen(bout.match, time: script.playbackDuration - 0.01)
            endArena()
            return .release(exit)
        }
        // 开会时（可能在共享屏幕）笼子先收起来，照样计时、猫照样藏着；散会了接着演
        bout.window.show(bout.match, time: time, on: screen, unit: unit, onScreen: busyReason?() != .meeting)
        // 跳进笼子之前猫还没到：先藏在笼子正中间（窗口里不画）
        return .hold(bout.window.myFeetOnScreen(bout.match, time: max(time, ArenaScript.descendEnd)))
    }

    /// 散场：收起笼子，冒结果气泡
    func endArena() {
        guard let bout = arenaBout else { return }
        // 还没揭晓就散了（藏起来、关了串门）：连接一关，围观的那边当这场没打成，押的退回去
        if let ringside = bout.ringside, !ringside.revealed { ringside.links.forEach { $0.close() } }
        arenaBout = nil
        bout.window.orderOut(nil)
        let match = bout.match
        let power = "⚔️ \(match.myPower.before) → \(match.myPower.after)"
        let stamina = match.script.report == nil && match.localCard?.accountCombat == true
            ? " · 体力由小聚结算" : " · ⚡ \(bout.stamina.before) → \(bout.stamina.after)"
        onNotice?(match.iWon ? "🏆 八角笼里赢了「\(match.opponent.displayName)」！（\(power)\(stamina)）"
            : "🤕 八角笼里输给了「\(match.opponent.displayName)」（\(power)\(stamina)）")
    }

    /// 关了串门、藏起来：战书都作废（正在演的那一场照样演完，输赢早记上了），围观的那一场也不看了（押的退回去）
    func cancelArenaRequests() {
        if arenaChallenge != nil { dropChallengeLink() }
        if arenaInvite != nil { answerChallenge(accept: false, reason: .off) }
        cancelRingside(notice: nil)
    }

    /// 自家猫的样子：在笼子里打的时候桌面上的猫整只不画
    func arenaHostLook(facing: CGFloat) -> VisitorLook? {
        guard arenaBout != nil else { return nil }
        var look = VisitorLook(pose: .stand, facing: facing)
        look.hidden = true
        return look
    }

    private static func injuries(from raw: [String]?) -> [FightInjury] {
        Array(Set((raw ?? []).compactMap(FightInjury.init(rawValue:)))).sorted { $0.rawValue < $1.rawValue }
    }
}
