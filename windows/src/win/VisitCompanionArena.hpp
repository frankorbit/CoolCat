#pragma once
// Sources/VisitCompanionArena.swift：约架（八角笼）。
//
//     发起方 → challenge（我的名片：战斗力、体力）
//     被挑战方 → 头顶冒气泡问主人应不应战（30 秒没点算没理）→ 应战就掷骰子、回 duel（种子、谁赢、输的伤）/ 不应战回 busy
//     两边各自记上战斗力和体力的涨跌（开打前就记，中途退出也躲不掉），按同一个种子演同一场：
//     八角笼升起，自家猫跳进笼子，三个回合打完分胜负，笼子升走，猫自己走回座位
//     两边都认得围观（challenge 带 ring）：亮相后定格 30 秒准备时间，被挑战方同时请局域网里的同事围观押注
//     （VisitCompanionRingside.hpp），倒数完再揭晓结果
// 只由 VisitCompanion.hpp 末尾 include（模板成员的定义）。画笼子的窗口是平台的：P::ArenaWin。

namespace coolcat {

// MARK: - Arena: Menu

/// 菜单里显示：现在下不了战书的原因（nullopt = 下得了）
template <class P>
std::optional<std::string> VisitCompanionT<P>::challengeBlocker(const Peer& peer, Date at) const {
    if (!peer.acceptsChallenges()) return std::string("对方版本太旧，接不了战书");
    const CatSettings& settings = CatSettings::shared();
    if (!settings.visits || staysHome(settings.visitDoorMode)) return std::string("不合群中");
    if (peer.door == VisitDoorMode::antisocial) return std::string("对方不合群");
    if (MyStamina::shared().isTired()) {
        return "你家猫累趴了 ⚡" + std::to_string(MyStamina::shared().value());
    }
    if (arenaBout) return std::string("正在八角笼里打");
    if (arenaChallenge) return std::string("战书还在路上");
    if (arenaInvite) return std::string("先回了别人的战书");
    if (isOut()) return std::string("你家猫出门了");
    if (fight || fightRequest || clawGrab) return std::string("你家猫正忙着");
    const auto cooldown = arenaCooldowns.find(peer.name);
    if (cooldown != arenaCooldowns.end() && cooldown->second > at) {
        return "刚打过，" + std::to_string(static_cast<int>((cooldown->second - at) / 60) + 1) + " 分钟后再约";
    }
    return std::nullopt;
}

/// 菜单里的胜率（旧版和纯局域网不知道对方体力时，按满的算）
template <class P>
double VisitCompanionT<P>::challengeOdds(const Peer& peer) const {
    return CombatPower::winChance(MyCombatPower::shared().value(), peer.power.value_or(CombatPower::initial), false,
                                  MyStamina::shared().value(), peer.stamina.value_or(Stamina::maximum));
}

// MARK: - Arena: Challenger

/// 给这位同事下战书
template <class P>
void VisitCompanionT<P>::challenge(const Peer& peer) {
    if (challengeBlocker(peer, now())) return;
    LinkPtr link = network.connect(peer);
    const std::string peerName = peer.name;
    const CatProfile card = CatProfileMine();
    arenaChallenge = ArenaChallenge{peerName, link, P::mediaTime(), card};
    link->onMessage = [this](const VisitMessage& message) { handleChallengeReply(message); };
    link->onClose = [this, peerName, weak = std::weak_ptr<Link>(link)] {
        const LinkPtr keep = weak.lock();
        if (!keep || !arenaChallenge || arenaChallenge->link != keep) return;
        arenaChallenge.reset();
        postNotice(keep->didConnect() ? "🥊 「" + peerName + "」那边断了，战书没送到"
                                      : "🥊 连不上「" + peerName + "」，战书没送到");
    };
    link->send(VisitMessage::challenge(card, network.myID, true));
    postNotice("🥊 战书送到「" + peerName + "」家了，等它应战…");
}

template <class P>
void VisitCompanionT<P>::handleChallengeReply(const VisitMessage& message) {
    if (!arenaChallenge) return;
    const std::string peerName = arenaChallenge->peerName;
    // dropChallengeLink() 会清掉 arenaChallenge：名片先拷出来
    const CatProfile card = arenaChallenge->card;
    switch (message.kind) {
        case VisitMessage::Kind::duel: {
            dropChallengeLink();
            const bool challengerWins = message.challengerWins;
            const CatProfile& profile = message.profile;
            const int theirBefore = CombatPower::of(profile);
            // 和对方掷骰子时用的是同一个胜率（两边名片上的战斗力、体力），涨跌才对得上
            const double chance = CombatPower::winChance(CombatPower::of(card), theirBefore, false, Stamina::of(card),
                                                         Stamina::of(profile));
            const PowerChange myPower =
                MyCombatPower::shared().record(CombatPower::Bout::challenger, challengerWins, chance);
            const PowerChange stamina =
                MyStamina::shared().spend(CombatPower::Bout::challenger, challengerWins, now());
            if (!challengerWins) MyInjuries::shared().state.add(arenaInjuries(message.injuries), now());
            const int theirAfter = profile.accountCombat.value_or(false) ? theirBefore :
                CombatPower::applying(CombatPower::Bout::challenged, !challengerWins, theirBefore, 1 - chance);
            ArenaMatch match;
            match.script = ArenaScript(message.seed, challengerWins, message.prep.value_or(0));
            match.mySide = ArenaScript::Side::challenger;
            match.localCard = card;
            match.myName = card.displayName();
            match.opponent = profile;
            match.myPower = myPower;
            match.theirPower = {theirBefore, theirAfter};
            startArena(match, stamina, peerName);
            break;
        }
        case VisitMessage::Kind::busy: {
            dropChallengeLink();
            const VisitBusyReason reason = message.reason ? VisitBusyReasonFromRaw(*message.reason)
                                                                .value_or(VisitBusyReason::declined)
                                                          : VisitBusyReason::declined;
            switch (reason) {
                case VisitBusyReason::declined: postNotice("🥊 「" + peerName + "」没接你的战书，怂了"); break;
                case VisitBusyReason::noAnswer: postNotice("🥊 「" + peerName + "」一直没理你的战书"); break;
                default: postNotice("🥊 " + notice(reason, peerName)); break;
            }
            break;
        }
        default: break;
    }
}

template <class P>
void VisitCompanionT<P>::dropChallengeLink() {
    if (!arenaChallenge) return;
    const LinkPtr link = arenaChallenge->link;
    arenaChallenge.reset();
    if (!link) return;
    link->onMessage = nullptr;
    link->onClose = nullptr;
    link->close();
}

// MARK: - Arena: Challenged

/// 收到战书：走得开就冒气泡问你应不应战，走不开直接回 busy
template <class P>
void VisitCompanionT<P>::receivedChallenge(const CatProfile& profile, const std::optional<std::string>& peerID,
                                          bool ring, const LinkPtr& link) {
    if (const std::optional<VisitBusyReason> reason = challengeRefusal()) {
        link->send(VisitMessage::busy(std::string(rawValue(*reason))), true);
        return;
    }
    // 连接留在 incoming 里，等它真的关了再放手：回 duel / busy 是排队发的，
    // 连接一析构（~VisitLink）套接字就关了，排着队没发出去的就丢了
    const LinkPtr keep = link;
    const LinkKey key = keep.get();
    pendingGuests.erase(key);
    auto bubble = std::make_shared<Bubble>();
    bubble->update(challengeBubbleContent(profile));
    bubble->setOpenProgress(0);
    bubble->onReply = [this] { answerChallenge(true); };
    bubble->onDismiss = [this] { answerChallenge(false); };
    arenaInvite = ArenaInvite{profile, keep, bubble, 0, peerID, ring};
    keep->onMessage = nullptr;
    keep->onClose = [this, key] {
        // 先拿住：下面从 incoming 里删掉时连接可能就析构了，而我们还在它的回调里
        LinkPtr closed;
        if (auto it = incoming.find(key); it != incoming.end()) closed = it->second;
        incoming.erase(key);
        // 对方等不及先走了：收起气泡
        if (!arenaInvite || arenaInvite->link.get() != key) return;
        arenaInvite->bubble->orderOut();
        arenaInvite.reset();
    };
}

/// 接不了战书的原因（nullopt = 问主人）
template <class P>
std::optional<VisitBusyReason> VisitCompanionT<P>::challengeRefusal() const {
    const CatSettings& settings = CatSettings::shared();
    if (!settings.visits) return VisitBusyReason::off;
    if (settings.visitDoorMode == VisitDoorMode::antisocial) return VisitBusyReason::closed;
    if (busyReason) {
        if (const std::optional<VisitBusyReason> busy = busyReason()) return busy;
    }
    if (MyStamina::shared().isTired()) return VisitBusyReason::tired;
    if (arenaInvite || arenaChallenge) return VisitBusyReason::queued;
    if (arenaBout || isOut() || fight || fightRequest || clawGrab) return VisitBusyReason::away;
    // 正在围观别人打：看完再说
    if (ringside) return VisitBusyReason::away;
    return std::nullopt;
}

/// 战书气泡：谁、多强、你家猫赢了涨多少、胜率
template <class P>
VisitBubbleContent VisitCompanionT<P>::challengeBubbleContent(const CatProfile& profile) {
    const int theirs = CombatPower::of(profile), stamina = Stamina::of(profile);
    const int mine = MyCombatPower::shared().value(), myStamina = MyStamina::shared().value();
    const double chance = CombatPower::winChance(mine, theirs, false, myStamina, stamina);
    return bubbleContent("🥊 「" + profile.displayName() + "」（⚔️ " + std::to_string(theirs) + " ⚡ " +
                             std::to_string(stamina) + "）向你家猫下战书！",
                         "八角笼里见：你家猫 ⚔️ " + std::to_string(mine) + " ⚡ " + std::to_string(myStamina) +
                             "，胜率 " + std::to_string(static_cast<int>(std::lround(chance * 100))) + "%，" +
                             combatDuelTerms(chance) + "。不想打就点叉",
                         true, true, VisitBubbleStyle::openedLetter, "应战");
}

/// 应不应战：应战就由这边掷骰子定输赢，告诉对方，两边一起开打
template <class P>
void VisitCompanionT<P>::answerChallenge(bool accept, VisitBusyReason reason) {
    if (!arenaInvite) return;
    const ArenaInvite invite = *arenaInvite;
    arenaInvite.reset();
    invite.bubble->orderOut();
    // 回的话发完才关：关了再从 incoming 里放手（连接一直有 incoming 握着，发得完）
    const LinkKey key = invite.link.get();
    incoming[key] = invite.link;
    invite.link->onClose = [this, key] {
        LinkPtr closed;
        if (auto it = incoming.find(key); it != incoming.end()) closed = it->second;
        incoming.erase(key);
    };
    if (!accept) {
        invite.link->send(VisitMessage::busy(std::string(rawValue(reason))), true);
        return;
    }
    // 点之前状况变了（出门了、累了、开会了……）：照实回绝
    if (const std::optional<VisitBusyReason> refusal = challengeRefusal()) {
        invite.link->send(VisitMessage::busy(std::string(rawValue(*refusal))), true);
        return;
    }
    const CatProfile card = CatProfileMine();
    const int theirBefore = CombatPower::of(invite.profile);
    const double chance = CombatPower::winChance(MyCombatPower::shared().value(), theirBefore, false,
                                                 MyStamina::shared().value(), Stamina::of(invite.profile));
    const bool iWin = randomDouble(0, 1) < chance;
    const int64_t seed = static_cast<int64_t>(randomDouble(0, 1) * 2147483647.0);
    const std::vector<FightInjury> injuries = VisitFight::pickInjuries([] { return randomDouble(0, 1); });
    std::vector<std::string> raw;
    for (FightInjury injury : injuries) raw.emplace_back(rawValue(injury));
    // 发起方认得围观才开准备时间（旧版本收到 prep 也不认，会马上开打，两边就对不上了）
    const double prep = invite.ring ? VisitService::ringPrep : 0;
    invite.link->send(VisitMessage::duel(card, seed, !iWin, raw, prep > 0 ? std::optional<double>(prep) : std::nullopt),
                      true);
    const PowerChange myPower = MyCombatPower::shared().record(CombatPower::Bout::challenged, iWin, chance);
    const PowerChange stamina = MyStamina::shared().spend(CombatPower::Bout::challenged, iWin, now());
    if (!iWin) MyInjuries::shared().state.add(injuries, now());
    const int theirAfter = invite.profile.accountCombat.value_or(false) ? theirBefore : CombatPower::applying(CombatPower::Bout::challenger, !iWin, theirBefore, 1 - chance);
    ArenaMatch match;
    match.script = ArenaScript(seed, !iWin, prep);
    match.mySide = ArenaScript::Side::challenged;
    match.localCard = card;
    match.myName = card.displayName();
    match.opponent = invite.profile;
    match.myPower = myPower;
    match.theirPower = {theirBefore, theirAfter};
    std::optional<RingsideBroadcast> broadcast;
    if (prep > 0) {
        broadcast = inviteRingside(VisitMessage::ringside(invite.profile, card, 1 - chance, prep), invite.from, seed,
                                   !iWin);
    }
    if (broadcast) match.prepCaption = "请了 " + std::to_string(broadcast->links.size()) + " 位同事围观押注";
    startArena(match, stamina, invite.profile.displayName(), broadcast);
}

/// 摆好问你应不应战的气泡；30 秒没点算没理
template <class P>
void VisitCompanionT<P>::stepArenaInvite(float dt, const HomeBubbleAnchor& anchor,
                                         const std::shared_ptr<Bubble>& above, float pt) {
    if (!arenaInvite) return;
    ArenaInvite invite = *arenaInvite;
    invite.age += static_cast<double>(dt);
    if (invite.age >= answerWindow) {
        arenaInvite = invite;
        answerChallenge(false, VisitBusyReason::noAnswer);
        return;
    }
    const float openProgress = static_cast<float>(
        std::min(1.0, std::max(0.0, (invite.age - bubbleClosedHold) / bubbleOpenDuration)));
    invite.bubble->setOpenProgress(openProgress);
    Pt point = anchor.point;
    if (above && above->isVisible()) point.y = std::max(point.y, above->frame().maxY() + 4 * pt);
    invite.bubble->place(point, anchor.bounds, anchor.edgeAlpha);
    arenaInvite = invite;
}

// MARK: - Arena: Bout

/// cooldownKey：菜单里认人用的名字（发起方用对方登记的名字，名片上的名字可能和登记的对不上）
template <class P>
void VisitCompanionT<P>::startArena(const ArenaMatch& match, PowerChange stamina, const std::string& cooldownKey,
                                   std::optional<RingsideBroadcast> ringsideCall) {
    arenaCooldowns[cooldownKey] = now() + arenaCooldown;
    notebook.fought(match.iWon(), match.opponent.displayName());
    network.refreshAdvertisement();
    // 正在围观别人那一场（发战书前就开始看了）：自己要上场，那场不看了
    cancelRingside(std::nullopt);
    arenaBout = ArenaBout{match, P::mediaTime(), std::make_shared<ArenaWin>(), stamina, std::move(ringsideCall)};
    postNotice("🥊 八角笼约架：你家猫 vs 「" + match.opponent.displayName() + "」，开打！");
}

/// 推一帧八角笼；告诉 main.cpp 自家猫这一帧摆在哪。visible：主屏幕可见区域（Mac 屏幕坐标）
template <class P>
ArenaCatControl VisitCompanionT<P>::stepArena(double at, const Rect& visible, float unit) {
    // 战书等太久：算了
    if (arenaChallenge && at - arenaChallenge->since > challengeTimeout + (arenaChallenge->link->usesRelay() ? 16 : 0)) {
        const std::string peerName = arenaChallenge->peerName;
        dropChallengeLink();
        postNotice("🥊 「" + peerName + "」一直没回战书");
    }
    if (rankedReplay) {
        const double elapsed = at-rankedReplay->start;
        if (arenaBout || elapsed>=rankedReplay->match.script.playbackDuration()) {
            rankedReplay->window->orderOut();
            rankedReplay.reset();
        } else if (elapsed>=0) {
            const bool meeting = busyReason && busyReason()==VisitBusyReason::meeting;
            rankedReplay->window->show(rankedReplay->match,elapsed,visible,unit,!meeting);
        }
    }
    if (!arenaBout) return {};
    const double time = at - arenaBout->start;
    if (time<0) return {};
    if (time >= arenaBout->match.script.betsClose()) revealRingside();
    const ArenaBout bout = *arenaBout;
    const ArenaScript& script = bout.match.script;
    if (time >= script.playbackDuration()) {
        const Pt exit = bout.window->myFeetOnScreen(bout.match, script.playbackDuration() - 0.01);
        endArena();
        return {ArenaCatControl::Kind::release, exit};
    }
    // 开会时（可能在共享屏幕）笼子先收起来，照样计时、猫照样藏着；散会了接着演
    const bool meeting = busyReason && busyReason() == std::optional<VisitBusyReason>(VisitBusyReason::meeting);
    bout.window->show(bout.match, time, visible, unit, !meeting);
    // 跳进笼子之前猫还没到：先藏在笼子正中间（窗口里不画）
    return {ArenaCatControl::Kind::hold,
            bout.window->myFeetOnScreen(bout.match, std::max(time, ArenaScript::descendEnd))};
}

/// 散场：收起笼子，冒结果气泡
template <class P>
void VisitCompanionT<P>::endArena() {
    if (!arenaBout) return;
    const ArenaBout bout = *arenaBout;
    arenaBout.reset();
    bout.window->orderOut();
    // 还没揭晓就散了（藏起来、关了串门）：连接一关，围观的那边当这场没打成，押的退回去
    if (bout.ringside && !bout.ringside->revealed) {
        for (const LinkPtr& link : bout.ringside->links) link->close();
    }
    const ArenaMatch& match = bout.match;
    const std::string power =
        "⚔️ " + std::to_string(match.myPower.before) + " → " + std::to_string(match.myPower.after);
    const std::string stamina = !match.script.ranked() && AccountCombat::shared().active() ? " · 体力由小聚结算" :
        " · ⚡ " + std::to_string(bout.stamina.before) + " → " + std::to_string(bout.stamina.after);
    const std::string name = match.opponent.displayName();
    postNotice(match.iWon() ? "🏆 八角笼里赢了「" + name + "」！（" + power + stamina + "）"
                            : "🤕 八角笼里输给了「" + name + "」（" + power + stamina + "）");
}

/// 关了串门、藏起来：战书都作废（正在演的那一场照样演完，输赢早记上了），围观的那一场也不看了（押的退回去）
template <class P>
void VisitCompanionT<P>::cancelArenaRequests() {
    if (arenaChallenge) dropChallengeLink();
    if (arenaInvite) answerChallenge(false, VisitBusyReason::off);
    cancelRingside(std::nullopt);
}

/// 自家猫的样子：在笼子里打的时候桌面上的猫整只不画
template <class P>
std::optional<VisitorLook> VisitCompanionT<P>::arenaHostLook() const {
    if (!arenaBout) return std::nullopt;
    VisitorLook look;
    look.hidden = true;
    return look;
}

/// duel 里输的那只落下的伤：去重、按原始值排序（和 Swift 一样）
template <class P>
std::vector<FightInjury> VisitCompanionT<P>::arenaInjuries(const std::optional<std::vector<std::string>>& raw) {
    std::vector<FightInjury> out;
    if (!raw) return out;
    for (const std::string& value : *raw) {
        const std::optional<FightInjury> injury = FightInjuryFromRaw(value);
        if (injury && std::find(out.begin(), out.end(), *injury) == out.end()) out.push_back(*injury);
    }
    std::sort(out.begin(), out.end(),
              [](FightInjury a, FightInjury b) { return std::string(rawValue(a)) < std::string(rawValue(b)); });
    return out;
}

}  // namespace coolcat
