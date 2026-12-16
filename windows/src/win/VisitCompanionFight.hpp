#pragma once
// Sources/VisitCompanionFight.swift：主人家这边自家猫和客人猫打一架（凑近了每只客人每次来掷一次、菜单里点「打一架」
// 直接冲过去；三幕：对峙 → 扭打 → 结果），陪客人玩的节奏（谁是这一轮的玩伴），以及客人那边收到 fought 时的处理。
// 只由 VisitCompanion.hpp 末尾 include（模板成员的定义）。烟尘特效窗口（FightCloudWindow）是平台的：P::FightCloud。

namespace coolcat {

// MARK: - Host: Fights

/// 每帧：没在打就看看打不打得起来，在打就推下一幕
template <class P>
void VisitCompanionT<P>::updateFight(const RoamWorld& host, const VisitHostCat& home, double now) {
    if (fight) {
        advanceFight(host, now);
        return;
    }
    if (fightRequest && now - fightRequest->since > VisitFight::requestTimeout) {
        const std::string id = fightRequest->id;
        fightRequest.reset();
        const int index = indexOf([&](const Visitor& v) { return v.id == id; });
        const std::string name = index >= 0 ? visitors[static_cast<size_t>(index)].profile.displayName() : "客人";
        postNotice("🥊 没打起来，「" + name + "」溜得太快了");
        // 飞爪抓来的没打成：也放它回去
        if (index >= 0 && visitors[static_cast<size_t>(index)].clawed) visitors[static_cast<size_t>(index)].leaving = true;
    }
    // 开会时（可能在共享屏幕）不打；自家猫得在这块屏幕上、站在地上
    if ((busyReason && busyReason().has_value()) || !home.cat) return;
    // 在八角笼里打、或者战书还在路上：不再另外打一架
    if (arenaBout || arenaChallenge) return;
    const VisitHostCatPosition cat = *home.cat;
    const float range = VisitFight::range * host.scale;
    const float minGap = VisitFight::minGap * host.scale;
    for (size_t index = 0; index < visitors.size(); ++index) {
        const Visitor& visitor = visitors[index];
        const float gap = std::fabs(visitor.roam.pos.x - cat.pos.x);
        if (!canFight(visitor) || visitor.roam.surfaceID != cat.surfaceID || !(gap < range) || !(gap > minGap)) {
            continue;
        }
        const bool requested = fightRequest && fightRequest->id == visitor.id;
        // 太累了（哪边都算）：凑在一起也打不起来；点了「打一架」的作罢，说一声（飞爪抓来的放它回去）
        if (MyStamina::shared().isTired() || Stamina::isTired(Stamina::of(visitor.profile))) {
            if (requested) {
                fightRequest.reset();
                postNotice(MyStamina::shared().isTired() ? tiredNotice()
                                                         : "😮‍💨 「" + visitor.profile.displayName() + "」累趴了，打不动");
                if (visitor.clawed) visitors[index].leaving = true;
            }
            continue;
        }
        if (!requested) {
            // 没点「打一架」：两只一起玩的时候才可能打起来，每次来只掷一次
            if (!home.playmate || fightRolled.count(visitor.id)) continue;
            fightRolled.insert(visitor.id);
            if (!(randomDouble(0, 1) < VisitFight::chance)) continue;
        }
        startFight(index, cat.pos, now);
        return;
    }
}

/// 能打的客人猫：在地上站着、没在走、没在送信、没被拴、没在挨揍吃鱼
template <class P>
bool VisitCompanionT<P>::canFight(const Visitor& visitor) const {
    const RoamDirector& roam = visitor.roam;
    const RoamPose pose = roam.pose();
    return !visitor.leaving && !visitor.leash && !visitor.reaction && !visitor.queued && !roam.isHome &&
           roam.surfaceID && !roam.clipEdge() && pose != RoamPose::air && pose != RoamPose::climb &&
           pose != RoamPose::peek;
}

template <class P>
void VisitCompanionT<P>::startFight(size_t index, Pt hostFeet, double now) {
    const Visitor& visitor = visitors[index];
    fightRequest.reset();
    fightRolled.insert(visitor.id);
    // 胜率按两边战斗力算；飞爪抓来的：自家猫有主场优势
    const double chance =
        CombatPower::winChance(MyCombatPower::shared().value(), CombatPower::of(visitor.profile), visitor.clawed,
                               MyStamina::shared().value(), Stamina::of(visitor.profile));
    const bool hostWins = forcedFightOutcome.value_or(randomDouble(0, 1) < chance);
    VisitFight next;
    next.visitorID = visitor.id;
    next.start = now;
    next.hostWins = hostWins;
    next.injuries = VisitFight::pickInjuries([] { return randomDouble(0, 1); });
    next.hostFeet = hostFeet;
    next.guestFeet = visitor.roam.pos;
    fight = next;
    postNotice("🥊 「" + visitor.profile.displayName() + "」和你家猫打起来了！");
}

/// 推到下一幕：进扭打时冒烟尘，进结果时收烟尘、落伤、告诉对方，演完放手
template <class P>
void VisitCompanionT<P>::advanceFight(const RoamWorld& host, double now) {
    if (!fight) return;
    VisitFight current = *fight;
    // 客人猫没了（对方断了）、开会了（可能在共享屏幕）：架不打了，不算输赢
    const int found = indexOf([&](const Visitor& v) { return v.id == current.visitorID; });
    const bool busy = busyReason && busyReason().has_value();
    if (found < 0 || !(!busy || current.reached >= VisitFight::Phase::aftermath)) {
        endFight();
        return;
    }
    const size_t index = static_cast<size_t>(found);
    const VisitFight::Phase phase = current.phase(now);
    updateFightOverlay(current, host.scale, visitors[index], now);
    if (!(phase > current.reached)) return;
    current.reached = phase;
    fight = current;
    switch (phase) {
        case VisitFight::Phase::faceOff:
        case VisitFight::Phase::brawl:
            break;
        case VisitFight::Phase::aftermath:
            settleFight(current, index);
            break;
        case VisitFight::Phase::over:
            // 客人猫打输了：哭着跑回家；打赢了接着玩。飞爪抓来的：打完不管输赢都放它回去
            if (current.hostWins || visitors[index].clawed) visitors[index].leaving = true;
            endFight();
            break;
    }
}

/// 结果：输的落下伤、两边冒气泡、告诉客人那边（够新的话）
template <class P>
void VisitCompanionT<P>::settleFight(const VisitFight& result, size_t index) {
    const std::string name = visitors[index].profile.displayName();
    const std::string hurt = FightInjuryDescribe(result.injuries);
    notebook.fought(result.hostWins, name);
    // 真的同事的猫才算（演示猫、飞爪抓来的分身没有对手，不涨不跌也不累）；飞爪抓来的本尊是友谊赛：只累不涨跌
    std::string power;
    if (visitors[index].link) {
        const CombatPower::Bout bout = visitors[index].clawed ? CombatPower::Bout::friendly : CombatPower::Bout::casual;
        const PowerChange change = MyCombatPower::shared().record(bout, result.hostWins);
        power = powerChange(change, MyStamina::shared().spend(bout, result.hostWins, now()));
        // 登记里的战斗力跟着变（同事菜单里的胜率）
        network.refreshAdvertisement();
    }
    if (result.hostWins) {
        visitors[index].injuries.insert(result.injuries.begin(), result.injuries.end());
        postNotice("🏆 你家猫打赢了！「" + name + "」" + hurt + power);
    } else {
        MyInjuries::shared().state.add(result.injuries, now());
        postNotice("🤕 你家猫打输了：" + hurt + power);
    }
    if (visitors[index].version < VisitService::fightsSince) return;
    std::optional<std::vector<std::string>> injuries;
    if (result.hostWins) {
        std::vector<std::string> raw;
        for (const FightInjury injury : result.injuries) raw.push_back(rawValue(injury));
        injuries = raw;
    }
    if (visitors[index].link) visitors[index].link->send(VisitMessage::fought(!result.hostWins, injuries));
}

/// 收摊：烟尘收起来，「打一架」的请求也作废
template <class P>
void VisitCompanionT<P>::endFight() {
    fight.reset();
    fightRequest.reset();
    if (fightCloud) fightCloud->orderOut();
    fightCloud.reset();
}

// MARK: Looks

/// 客人猫打架这一下画成什么样（nil = 没在打）
template <class P>
std::optional<VisitorLook> VisitCompanionT<P>::fightLook(const Visitor& visitor, double now) const {
    if (!fight || fight->visitorID != visitor.id) return std::nullopt;
    return VisitCompanionT::look(*fight, now, false);
}

/// 自家猫打架这一下画成什么样（nil = 没在打）：外壳照这个画，打着的时候漫游停下
template <class P>
std::optional<VisitorLook> VisitCompanionT<P>::hostFightLook(double now) const {
    if (auto look = arenaHostLook()) return look;
    if (!fight) return std::nullopt;
    return VisitCompanionT::look(*fight, now, true);
}

/// 对峙：压低身子、背毛竖起来，后半段扭屁股蓄力；扭打：整只裹进烟尘；
/// 结果：赢的冒小星星，输的先被打趴、头顶绕金星，再站起来掉眼泪
template <class P>
VisitorLook VisitCompanionT<P>::look(const VisitFight& current, double now, bool isHost) {
    const float facing = isHost ? current.hostFacing() : current.guestFacing();
    const double elapsed = now - current.start;
    VisitorLook result;
    result.facing = facing;
    switch (current.phase(now)) {
        case VisitFight::Phase::faceOff:
            result.pose = elapsed < 0.9 ? RoamPose::stalk : RoamPose::wiggle;
            result.effects = {VisitorEffect::hackles()};
            return result;
        case VisitFight::Phase::brawl:
            result.pose = RoamPose::stand;
            result.hidden = true;
            return result;
        case VisitFight::Phase::aftermath:
        case VisitFight::Phase::over: {
            const bool won = current.hostWins == isHost;
            const double sinceBrawl = elapsed - VisitFight::faceOffTime - VisitFight::brawlTime;
            if (!won && sinceBrawl < 0.9) {
                result.pose = RoamPose::stalk;
                result.crouch = 1;
                result.effects = {VisitorEffect::stars(static_cast<float>(std::min(1.0, sinceBrawl / 0.9)))};
                return result;
            }
            result.pose = RoamPose::stand;
            result.effects = {won ? VisitorEffect::victory() : VisitorEffect::tear()};
            return result;
        }
    }
    return result;
}

// MARK: Overlay

/// 两只猫中间的特效：对峙时的闪电、扭打的烟尘、打完散开的尘团
template <class P>
void VisitCompanionT<P>::updateFightOverlay(const VisitFight& current, float unit, const Visitor& visitor,
                                            double now) {
    if (!fightCloud) {
        fightCloud = std::make_shared<FightCloud>();
        fightCloud->setFighters({CatRenderer::fighterColors(std::nullopt), CatRenderer::fighterColors(visitor.profile)});
    }
    const float elapsed = static_cast<float>(now - current.start);
    const float brawlStart = static_cast<float>(VisitFight::faceOffTime);
    const float brawlEnd = brawlStart + static_cast<float>(VisitFight::brawlTime);
    const Pt center = current.cloudCenter(48 * unit);
    const float radius = 72 * unit;
    switch (current.phase(now)) {
        case VisitFight::Phase::faceOff: {
            // 两只猫脑袋之间
            const float lift = 72 * unit;
            const Pt from{current.hostFeet.x + current.hostFacing() * 30 * unit, current.hostFeet.y + lift};
            const Pt target{current.guestFeet.x + current.guestFacing() * 30 * unit, current.guestFeet.y + lift};
            fightCloud->render(FightCloudScene::tension(from, target, elapsed), center, radius);
            break;
        }
        case VisitFight::Phase::brawl:
            fightCloud->render(FightCloudScene::brawl(elapsed - brawlStart), center, radius);
            break;
        case VisitFight::Phase::aftermath: {
            // 两只猫脑袋大概在哪：脚底往上、往前（烟尘散开、输的盖「K.O.!」、赢的撒彩纸）
            const float lift = 72 * unit;
            const Pt hostHead{current.hostFeet.x + current.hostFacing() * 24 * unit, current.hostFeet.y + lift};
            const Pt guestHead{current.guestFeet.x + current.guestFacing() * 24 * unit, current.guestFeet.y + lift};
            fightCloud->render(FightCloudScene::aftermath(elapsed - brawlEnd, current.hostWins ? hostHead : guestHead,
                                                          current.hostWins ? guestHead : hostHead),
                               center, radius);
            break;
        }
        case VisitFight::Phase::over:
            fightCloud->orderOut();
            break;
    }
}

// MARK: Menu

/// 菜单里点了「打一架」：自家猫冲过去（出门在外就算了）
template <class P>
void VisitCompanionT<P>::requestFight(const std::string& visitorID) {
    const int index = indexOf([&](const Visitor& v) { return v.id == visitorID; });
    if (index < 0 || fight) return;
    if (isOut()) {
        postNotice("🥊 你家猫出门串门去了，没法打");
        return;
    }
    if (arenaBout) {
        postNotice("🥊 你家猫正在八角笼里打，顾不上");
        return;
    }
    if (MyStamina::shared().isTired()) {
        postNotice(tiredNotice());
        return;
    }
    if (Stamina::isTired(Stamina::of(visitors[static_cast<size_t>(index)].profile))) {
        postNotice("😮‍💨 「" + visitors[static_cast<size_t>(index)].profile.displayName() + "」累趴了，打不动");
        return;
    }
    fightRequest = FightRequest{visitorID, P::mediaTime()};
    postNotice("🥊 你家猫冲「" + visitors[static_cast<size_t>(index)].profile.displayName() + "」去了！");
}

/// 能不能点「打一架」：没在打、这只能打
template <class P>
bool VisitCompanionT<P>::fightAvailable(const Visitor& visitor) const {
    return !fight && !fightRequest && canFight(visitor);
}

/// 演示（`--fight-demo [win|lose]`）：有客人就冲第一只去
template <class P>
void VisitCompanionT<P>::demoFight() {
    int index = indexOf([](const Visitor& v) { return v.link != nullptr; });
    if (index < 0 && !visitors.empty()) index = 0;
    if (index < 0) return;
    requestFight(visitors[static_cast<size_t>(index)].id);
}

// MARK: - Host: Playdate

/// 这只客人猫是否已打完招呼、且此刻适合陪玩
template <class P>
bool VisitCompanionT<P>::isPlayableVisitor(const Visitor& visitor) const {
    return !visitor.leaving && !visitor.roam.isHome && !visitor.leash && visitor.roam.hasFinishedGreeting();
}

/// 现在要不要让自家猫去陪客人玩（每帧问一次）
/// - canPlay: 现在方便玩（没开会、agent 没在等你、没开番茄钟、没在踢文件、自家猫没出门）
/// - autoPlay: 可以自己跳下座位去陪客人玩（专注模式时不去；点了「打一架」只看 canPlay）
/// - userBusy: 你正在打字：玩够最少的时间就回座位
template <class P>
bool VisitCompanionT<P>::updatePlaydate(double now, bool canPlay, bool autoPlay, bool userBusy) {
    // 菜单里点了「打一架」、或者正在打：自家猫一定出来（冲过去 / 留在原地打完）
    if (canPlay && (fightRequest || fight)) return true;
    bool hasGuest = false;
    for (const Visitor& visitor : visitors) hasGuest = hasGuest || isPlayableVisitor(visitor);
    const bool playing = playdate.update(now, hasGuest, autoPlay, userBusy);
    if (!playing) {
        playdatePartnerID.reset();
    } else if (playdatePartnerID) {
        const std::string partnerID = *playdatePartnerID;
        const int index =
            indexOf([&](const Visitor& v) { return v.id == partnerID && isPlayableVisitor(v); });
        if (index < 0) playdatePartnerID.reset();
    }
    return playing;
}

/// 自家猫的玩伴：点了「打一架」就冲那只去，不然本轮锁定单只已打完招呼的客人猫（1 对 1 互动）
template <class P>
std::optional<RoamPlaymate> VisitCompanionT<P>::playmateForHost(Pt cat) {
    const Visitor* partner = nullptr;
    const Visitor* requested = nullptr;
    if (fightRequest) {
        for (const Visitor& v : visitors) {
            if (v.id == fightRequest->id && !v.leaving && !v.roam.isHome && !v.leash) {
                requested = &v;
                break;
            }
        }
    }
    if (requested) {
        partner = requested;
        playdatePartnerID = requested->id;
    } else {
        std::vector<const Visitor*> guests;
        for (const Visitor& v : visitors) {
            if (isPlayableVisitor(v)) guests.push_back(&v);
        }
        const Visitor* existing = nullptr;
        if (playdatePartnerID) {
            for (const Visitor* v : guests) {
                if (v->id == *playdatePartnerID) {
                    existing = v;
                    break;
                }
            }
        }
        if (existing) {
            partner = existing;
        } else {
            // guests.min(by:)：距离一样时取前面那只
            for (const Visitor* v : guests) {
                if (!partner || std::fabs(v->roam.pos.x - cat.x) < std::fabs(partner->roam.pos.x - cat.x)) partner = v;
            }
            playdatePartnerID = partner ? std::optional<std::string>(partner->id) : std::nullopt;
        }
    }
    if (!partner) return std::nullopt;
    const bool airborne = partner->roam.pose() == RoamPose::air;
    RoamPlaymate mate;
    mate.pos = partner->roam.pos;
    mate.surfaceID = airborne ? std::nullopt : partner->roam.surfaceID;
    mate.speed = partner->speed;
    mate.homeAfter = true;
    mate.hunting = partner->roam.isHunting();
    return mate;
}

// MARK: - Guest: Fight Result

/// 自家猫在同事家打了一架：打赢了冒个喜报，打输了伤跟着猫回家（还记仇）
template <class P>
void VisitCompanionT<P>::guestFought(bool won, const std::vector<std::string>& raw) {
    if (!trip_ || trip_->state != TripState::away || trip_->fightResult) return;
    Trip current = *trip_;
    current.fightResult = won;
    setTrip(current);
    notebook.fought(won, std::nullopt);
    // 被飞爪抓去打的：自家猫没得选，友谊赛不涨不跌、也不扣体力
    std::string power;
    if (!current.grabbed) {
        power = powerChange(MyCombatPower::shared().record(CombatPower::Bout::casual, won),
                            MyStamina::shared().spend(CombatPower::Bout::casual, won, now()));
        network.refreshAdvertisement();
    }
    if (won) {
        // 之前吃过亏、纸条正贴着：纸条上会写打赢了，不再冒一样的气泡
        if (!logTrip([](VisitTripLog& log) { log.recordFight(true, {}); })) {
            postNotice("🏆 你家猫在「" + current.hostName + "」家打架打赢了！" + power);
        }
        return;
    }
    std::unordered_set<FightInjury> unique;
    for (const std::string& value : raw) {
        if (auto injury = FightInjuryFromRaw(value)) unique.insert(*injury);
    }
    std::vector<FightInjury> injuries(unique.begin(), unique.end());
    std::sort(injuries.begin(), injuries.end(),
              [](FightInjury a, FightInjury b) { return std::string(rawValue(a)) < std::string(rawValue(b)); });
    MyInjuries::shared().state.add(injuries, now());
    memory.record(VisitEvent::hit, current.hostID, current.hostName, now());
    // 纸条上写着输了、伤在哪：不再冒一样的气泡
    if (logTrip([&](VisitTripLog& log) { log.recordFight(false, injuries); })) return;
    const std::string hurt = injuries.empty() ? "" : "，" + FightInjuryDescribe(injuries);
    postNotice("🤕 你家猫在「" + current.hostName + "」家打架打输了" + hurt + power);
}

/// 自家猫太累了：告诉你怎么回体力
template <class P>
std::string VisitCompanionT<P>::tiredNotice() {
    return "😮‍💨 你家猫累趴了（⚡ " + std::to_string(MyStamina::shared().value()) +
           "），喂条小鱼干或者让它在座位上歇会儿";
}

/// 战斗力、体力变化写在提示末尾：「（⚔️ 23 → 24 · ⚡ 80 → 70）」
template <class P>
std::string VisitCompanionT<P>::powerChange(PowerChange change, PowerChange stamina) {
    if (AccountCombat::shared().active()) return "（战力不变 · 体力由小聚结算）";
    return "（⚔️ " + std::to_string(change.before) + " → " + std::to_string(change.after) + " · ⚡ " +
           std::to_string(stamina.before) + " → " + std::to_string(stamina.after) + "）";
}

/// 打完架回家的提示
template <class P>
std::string VisitCompanionT<P>::fightHomecoming(bool won, const std::string& host) const {
    if (won) return "🏆 打赢了架，雄赳赳气昂昂地从「" + host + "」家回来了";
    const bool limping = MyInjuries::shared().state.current(now()).count(FightInjury::limp) > 0;
    return limping ? "🤕 打输了架，一瘸一拐地从「" + host + "」家回来了"
                   : "🤕 打输了架，鼻青脸肿地从「" + host + "」家回来了";
}

}  // namespace coolcat
