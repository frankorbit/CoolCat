#pragma once
// Sources/VisitCompanionRingside.swift：围观八角笼、押小鱼干。
//
//     被挑战方应战（两边都认得围观）→ 给局域网里其他认得围观的同事各发一条 ringside（两边名片、胜率、准备时间）
//     同事那边屏幕左下方弹出一个小笼子：两只猫亮相、定格倒数 30 秒，下面两个筹码「押红方 / 押蓝方」，点一下押 1 条
//     倒数完被挑战方在同一条连接上发 ringResult（种子、谁赢）就关；围观的照它演后半场，押中了按赔率拿回鱼干
//     没等到结果连接就断了（对方关了 App、藏起来了）：这场没打成，押的鱼干退回去
// 只由 VisitCompanion.hpp 末尾 include（模板成员的定义）。小笼子窗口是平台的：P::RingsideWin。

namespace coolcat {

// MARK: - Ringside: Fighter (Challenged Side)

/// 应战后请局域网里认得围观的同事来看（不请发起方）：invitation 是发给它们的 ringside，结果（种子、谁赢）先留着。
/// 连不上的那几位自己会断，不影响开打
template <class P>
std::optional<typename VisitCompanionT<P>::RingsideBroadcast> VisitCompanionT<P>::inviteRingside(
    const VisitMessage& invitation, const std::optional<std::string>& challengerID, int64_t seed, bool challengerWins) {
    RingsideBroadcast broadcast;
    broadcast.seed = seed;
    broadcast.challengerWins = challengerWins;
    for (const Peer& peer : network.peers()) {
        if (broadcast.links.size() >= ringsideMaxGuests) break;
        if (!peer.ringAware || peer.door == VisitDoorMode::antisocial) continue;
        if (challengerID && peer.id == *challengerID) continue;
        LinkPtr link = network.connect(peer);
        const LinkKey key = link.get();
        ringsideCalls[key] = link;
        link->onClose = [this, key] {
            // 先拿住：下面从 ringsideCalls 里删掉时连接可能就析构了，而我们还在它的回调里
            LinkPtr closed;
            if (auto it = ringsideCalls.find(key); it != ringsideCalls.end()) closed = it->second;
            ringsideCalls.erase(key);
        };
        link->send(invitation);
        broadcast.links.push_back(link);
    }
    if (broadcast.links.empty()) return std::nullopt;
    return broadcast;
}

/// 押注截止：告诉围观的同事谁赢了，发完就关
template <class P>
void VisitCompanionT<P>::revealRingside() {
    if (!arenaBout || !arenaBout->ringside || arenaBout->ringside->revealed) return;
    arenaBout->ringside->revealed = true;
    const RingsideBroadcast broadcast = *arenaBout->ringside;
    for (const LinkPtr& link : broadcast.links) {
        auto result=VisitMessage::ringResult(broadcast.seed,broadcast.challengerWins);
        result.skills=arenaBout->match.skills;
        link->send(result,true);
    }
}

// MARK: - Ringside: Spectator

/// 同事请我围观：走得开就弹小笼子，走不开直接挂断（不打扰）
template <class P>
void VisitCompanionT<P>::receivedRingside(const VisitMessage& invitation, const LinkPtr& link) {
    const LinkPtr keep = link;
    const LinkKey key = keep.get();
    pendingGuests.erase(key);
    if (ringsideRefusal() || !std::isfinite(invitation.chance) || invitation.prep.value_or(0) <= 0) {
        keep->close();
        return;
    }
    auto window = std::make_shared<RingsideWin>();
    window->onBet = [this](ArenaScript::Side side) { betOnRingside(side); };
    window->onDismiss = [this] { hideRingside(); };
    RingsideWatch watch;
    watch.link = keep;
    watch.challenger = invitation.profile;
    watch.challenged = invitation.opponent;
    watch.chance = std::min(CombatPower::maxChance, std::max(CombatPower::minChance, invitation.chance));
    watch.skills=invitation.skills;
    watch.prep = std::min(ArenaScript::maxPrep, invitation.prep.value_or(0));
    watch.start = P::mediaTime();
    watch.window = window;
    ringside = watch;
    keep->onMessage = [this, key](const VisitMessage& message) {
        if (!ringside || ringside->link.get() != key || message.kind != VisitMessage::Kind::ringResult) return;
        if(!ringside->revealed) ringside->skills=message.skills;
        revealedRingside(message.seed, message.challengerWins);
    };
    keep->onClose = [this, key] {
        LinkPtr closed;
        if (auto it = incoming.find(key); it != incoming.end()) closed = it->second;
        incoming.erase(key);
        // 没等到结果就断了：这场没打成
        if (!ringside || ringside->link.get() != key || ringside->revealed) return;
        cancelRingside("🥊 「" + ringside->nameOf(ArenaScript::Side::challenger) + "」和「" +
                       ringside->nameOf(ArenaScript::Side::challenged) + "」那一场没打成");
    };
    postNotice("🥊 「" + invitation.profile.displayName() + "」和「" + invitation.opponent.displayName() +
               "」在八角笼开打了！左下方押小鱼干");
}

/// 围观不了的原因（nullopt = 弹小笼子）
template <class P>
std::optional<VisitBusyReason> VisitCompanionT<P>::ringsideRefusal() const {
    const CatSettings& settings = CatSettings::shared();
    if (!settings.visits) return VisitBusyReason::off;
    if (settings.visitDoorMode == VisitDoorMode::antisocial) return VisitBusyReason::closed;
    // 开会（可能在共享屏幕）、藏起来、专注……都不打扰
    if (busyReason) {
        if (const std::optional<VisitBusyReason> busy = busyReason()) return busy;
    }
    if (arenaBout || arenaInvite || ringside) return VisitBusyReason::away;
    return std::nullopt;
}

/// 点了筹码：押 1 条（只能押一边，最多 5 条，倒数完就不收了）
template <class P>
void VisitCompanionT<P>::betOnRingside(ArenaScript::Side side) {
    if (!ringside || ringside->revealed) return;
    const double time = P::mediaTime() - ringside->start;
    if (time >= ringside->script().betsClose()) return;
    if (ringside->stake > 0 && (ringside->betSide != side || ringside->stake >= Wager::maxStake)) return;
    if (!MyFishJar::shared().take(1)) return;
    ringside->betSide = side;
    ringside->stake += 1;
}

/// 揭晓：押中了马上把鱼干放进罐子（散场前关掉 App 也不吃亏），散场时再说
template <class P>
void VisitCompanionT<P>::revealedRingside(int64_t seed, bool challengerWins) {
    if (!ringside || ringside->revealed) return;
    ringside->revealed = true;
    ringside->seed = seed;
    ringside->challengerWins = challengerWins;
    if (ringside->stake > 0 && (ringside->betSide == ArenaScript::Side::challenger) == challengerWins) {
        ringside->payout = Wager::payout(ringside->stake, ringside->chanceOf(ringside->betSide));
        MyFishJar::shared().add(ringside->payout);
    }
}

/// 点了叉：小笼子收起来，押的照样算
template <class P>
void VisitCompanionT<P>::hideRingside() {
    if (!ringside) return;
    ringside->hidden = true;
    ringside->window->orderOut();
}

/// 不看了（自己要上场、关了串门、藏起来、对方断了）：没揭晓的押注退回去
template <class P>
void VisitCompanionT<P>::cancelRingside(const std::optional<std::string>& notice) {
    if (!ringside) return;
    const RingsideWatch watch = *ringside;
    ringside.reset();
    watch.window->orderOut();
    watch.link->onMessage = nullptr;
    watch.link->close();
    if (watch.revealed || watch.stake <= 0) {
        if (notice) postNotice(*notice);
        return;
    }
    MyFishJar::shared().add(watch.stake);
    postNotice(notice.value_or("🥊 不看了") + "，押的 " + std::to_string(watch.stake) + " 条小鱼干退回鱼干罐");
}

/// 推一帧围观的小笼子（摆在这块屏幕左下方）
template <class P>
void VisitCompanionT<P>::stepRingside(double at, const Rect& visible, float unit) {
    if (!ringside) return;
    const RingsideWatch watch = *ringside;
    const double time = at - watch.start;
    const ArenaScript script = watch.script();
    if (!watch.revealed && time > script.betsClose() + ringsideResultGrace) {
        cancelRingside("🥊 「" + watch.nameOf(ArenaScript::Side::challenger) + "」和「" +
                       watch.nameOf(ArenaScript::Side::challenged) + "」那一场没等到结果");
        return;
    }
    if (time >= script.playbackDuration()) {
        finishRingside(watch);
        return;
    }
    // 开会时（可能在共享屏幕）先收起来，照样计时
    const bool meeting = busyReason && busyReason() == std::optional<VisitBusyReason>(VisitBusyReason::meeting);
    if (watch.hidden || meeting) {
        if (watch.window->isVisible()) watch.window->orderOut();
        return;
    }
    watch.window->show(ringsideMatch(watch), time, ringsideBar(watch, time), visible, unit * ringsideScale);
}

/// 散场：收起小笼子，说一句押注输赢
template <class P>
void VisitCompanionT<P>::finishRingside(const RingsideWatch& watch) {
    ringside.reset();
    watch.window->orderOut();
    watch.link->close();
    if (!watch.revealed) return;
    const std::string winner = watch.challengerWins ? watch.challenger.displayName() : watch.challenged.displayName();
    if (watch.stake <= 0) {
        postNotice("🥊 八角笼散场：「" + winner + "」赢了");
        return;
    }
    const std::string jar = std::to_string(MyFishJar::shared().value());
    const std::string stake = std::to_string(watch.stake);
    postNotice(watch.payout > 0 ? "🎰 押中了！「" + winner + "」赢了，" + stake + " 条换回 " +
                                      std::to_string(watch.payout) + " 条小鱼干（鱼干罐 " + jar + " 条）"
                                : "💸 押错了，「" + winner + "」赢了，" + stake + " 条小鱼干打了水漂（鱼干罐 " + jar +
                                      " 条）");
}

/// 围观时画的那一场：左边发起方、右边被挑战方，都不是自家猫
template <class P>
ArenaMatch VisitCompanionT<P>::ringsideMatch(const RingsideWatch& watch) const {
    const ArenaScript script = watch.script();
    const int beforeRed = CombatPower::of(watch.challenger), beforeBlue = CombatPower::of(watch.challenged);
    ArenaMatch match;
    match.script = script;
    match.skills=watch.skills;
    match.mySide = ArenaScript::Side::challenger;
    match.myName = watch.challenger.displayName();
    match.opponent = watch.challenged;
    match.myPower = {beforeRed, watch.challenger.accountCombat.value_or(false) ? beforeRed : CombatPower::applying(CombatPower::Bout::challenger, script.challengerWins, beforeRed,
                                                      watch.chance)};
    match.theirPower = {beforeBlue, watch.challenged.accountCombat.value_or(false) ? beforeBlue : CombatPower::applying(CombatPower::Bout::challenged, !script.challengerWins,
                                                          beforeBlue, 1 - watch.chance)};
    match.leftCat = watch.challenger;
    match.prepCaption = "押注中：点下面的筹码押小鱼干";
    const std::string winner = watch.nameOf(script.winner());
    SpectatorResult result;
    result.title = "「" + winner + "」赢了！";
    if (watch.stake > 0) {
        const bool won = watch.betSide == script.winner();
        result.good = won;
        result.line = won ? "🎰 押中了：" + std::to_string(watch.stake) + " 条换回 " + std::to_string(watch.payout) +
                                " 条 🐟"
                          : "💸 押错了：" + std::to_string(watch.stake) + " 条打了水漂";
    }
    match.spectatorResult = result;
    return match;
}

/// 小笼子下面那条押注栏
template <class P>
RingsideBar VisitCompanionT<P>::ringsideBar(const RingsideWatch& watch, double time) const {
    const ArenaScript script = watch.script();
    RingsideBar bar;
    bar.names = {watch.challenger.displayName(), watch.challenged.displayName()};
    bar.chances = {watch.chance, 1 - watch.chance};
    bar.jar = MyFishJar::shared().value();
    bar.betSide = watch.betSide;
    bar.stake = watch.stake;
    const bool open = !watch.revealed && time < script.betsClose();
    bar.open = open;
    const std::string stake = std::to_string(watch.stake);
    if (open) {
        const int left = std::max(1, static_cast<int>(std::ceil(script.betsClose() - time)));
        bar.status = bar.jar == 0 && watch.stake == 0
                         ? "⏱ " + std::to_string(left) + " 秒 · 鱼干罐空了，明天补到 " +
                               std::to_string(MyFishJar::allowance) + " 条"
                         : "⏱ " + std::to_string(left) + " 秒 · 点筹码押 1 条，最多 " +
                               std::to_string(Wager::maxStake) + " 条，只能押一边";
    } else if (!watch.revealed) {
        bar.status = "等裁判揭晓…";
    } else if (script.phase(script.playbackTime(time)) >= ArenaScript::Phase::result) {
        const std::string winner = watch.nameOf(script.winner());
        if (watch.stake > 0) {
            bar.status = watch.payout > 0 ? "🎰 「" + winner + "」赢了 · " + stake + " 条换回 " +
                                                std::to_string(watch.payout) + " 条"
                                          : "💸 「" + winner + "」赢了 · 押的 " + stake + " 条没了";
        } else {
            bar.status = "「" + winner + "」赢了";
        }
    } else if (watch.stake > 0) {
        bar.status = "押了「" + watch.nameOf(watch.betSide) + "」" + stake + " 条 · 开打！";
    } else {
        bar.status = "没押 · 看个热闹";
    }
    return bar;
}

}  // namespace coolcat
