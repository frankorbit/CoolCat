#pragma once
// Sources/VisitCompanionClaw.swift：机械飞爪，把同事的猫抓过来揍一顿。
// - 对方认得飞爪（局域网登记里写着 claw=1，或公网好友同步里 claw 为真）：连过去发 grab，对方那边飞爪把它家猫拎出屏幕顶后回 grabbed，
//   这边飞爪拎着本尊回来、松爪、自家猫冲上去打一架；之后按普通客人走（fought / bye 照发，打完放它回去）
// - 对方是旧版本、或者连不上对方的电脑：照着记下的样子（没见过就按名字挑一只）画个分身抓回来揍，对方那边不受影响
// 只由 VisitCompanion.hpp 末尾 include（模板成员的定义）。画飞爪的窗口是平台的：P::ClawWin。

namespace coolcat {

// MARK: - Claw: Grabber

/// 菜单里为什么不能对这位同事放飞爪（nullopt = 能放）
template <class P>
std::optional<std::string> VisitCompanionT<P>::clawBlocker(const Peer& peer) const {
    if (peer.door == VisitDoorMode::antisocial) return std::string("对方不合群");
    if (clawGrab) return std::string("飞爪还在外面");
    if (isOut()) return std::string("自家猫出门了");
    if (fight) return std::string("正在打架");
    if (arenaBout) return std::string("正在八角笼里打");
    if (arenaChallenge) return std::string("战书还在路上");
    if (MyStamina::shared().isTired()) return "你家猫累趴了 ⚡" + std::to_string(MyStamina::shared().value());
    if (static_cast<int>(visitors.size() + pendingGuests.size()) >= maxGuests) return std::string("客人太多了");
    if (busyReason && busyReason()) return std::string("现在不方便");
    return std::nullopt;
}

/// 放飞爪去抓这位同事的猫
template <class P>
void VisitCompanionT<P>::grab(const Peer& peer) {
    const CatSettings& settings = CatSettings::shared();
    if (!settings.visits || staysHome(settings.visitDoorMode) || clawBlocker(peer)) return;
    ClawGrabPlan plan(peer.id, peer.name, P::mediaTime());
    plan.relayed = peer.cloudUserID != 0;
    if (peer.clawAware) {
        LinkPtr link = network.connect(peer);
        clawLink = link;
        link->onMessage = [this](const VisitMessage& message) { handleClawReply(message); };
        link->onClose = [this, weak = std::weak_ptr<Link>(link)] {
            // 先拿住：clawLinkClosed 里会放掉 clawLink，而我们还在它的回调里
            const LinkPtr keep = weak.lock();
            clawLinkClosed(keep ? keep->didConnect() : false);
        };
        link->send(VisitMessage::grab(CatProfileMine(), network.myID));
    } else {
        plan.prey = standIn(peer.name);
        plan.standIn = ClawGrabPlan::StandIn::oldVersion;
    }
    clawGrab = plan;
    postNotice("🦾 机械飞爪出发！去「" + peer.name + "」家抓猫…");
}

/// 演示（`--claw-demo`）：不走网络，抓一只「阿橘」回来揍
template <class P>
void VisitCompanionT<P>::demoClaw() {
    if (clawGrab || static_cast<int>(visitors.size()) >= maxGuests) return;
    ClawGrabPlan plan("demo", "阿橘", P::mediaTime());
    const std::optional<PetSpec> pet = PetLibrary::shared().pet("orange-tabby");
    CatProfile profile;
    profile.name = "阿橘";
    profile.breed = pet ? pet->name : std::string("大橘");
    profile.coat = pet ? std::string(baseCoatRawValue(pet->style)) : std::string(rawValue(CatCoatTheme::orangeWhite));
    profile.eye = rawValue(EyeColorTheme::warmAmber);
    profile.petID = pet ? std::optional<std::string>(pet->id) : std::nullopt;
    profile.accessory = rawValue(CatAccessory::scarf);
    profile.petSpec = pet;
    plan.prey = profile;
    plan.standIn = ClawGrabPlan::StandIn::demo;
    clawGrab = plan;
    postNotice("🦾 机械飞爪出发！去「阿橘」家抓猫…");
}

/// 分身长什么样：来过的照记下的画；没见过的按名字固定挑一只内置猫（同一个名字每次都一样）
template <class P>
CatProfile VisitCompanionT<P>::standIn(const std::string& name) const {
    std::optional<CatProfile> known = lookbook.look(name);
    if (!known) known = notebook.look(name);
    if (known) {
        known->injuries = std::nullopt;
        return *known;
    }
    const std::vector<PetSpec>& pets = PetLibrary::builtIns();
    CatProfile profile;
    profile.name = name;
    profile.eye = rawValue(EyeColorTheme::warmAmber);
    profile.accessory = rawValue(CatAccessory::none);
    if (pets.empty()) {
        const std::vector<CatCoatTheme>& coats = CatCoatThemeAllCases();
        const CatCoatTheme coat =
            coats[static_cast<size_t>(VisitLookbook::stableIndex(name, static_cast<int>(coats.size())))];
        profile.breed = breedName(coat);
        profile.coat = rawValue(coat);
        return profile;
    }
    const PetSpec& pet = pets[static_cast<size_t>(VisitLookbook::stableIndex(name, static_cast<int>(pets.size())))];
    profile.breed = pet.name;
    profile.coat = baseCoatRawValue(pet.style);
    profile.petID = pet.id;
    profile.petSpec = pet;
    return profile;
}

template <class P>
void VisitCompanionT<P>::handleClawReply(const VisitMessage& message) {
    if (!clawGrab || clawGrab->prey || clawGrab->missed) return;
    ClawGrabPlan plan = *clawGrab;
    switch (message.kind) {
        case VisitMessage::Kind::grabbed:
            plan.prey = message.profile;
            plan.version = message.version.value_or(1);
            break;
        case VisitMessage::Kind::busy:
            plan.missed = true;
            plan.missReason = message.reason;
            dropClawLink();
            break;
        default:
            return;
    }
    clawGrab = plan;
}

/// 去抓本尊的那条连接断了（送货前）：没连上过就是被防火墙挡了，抓个分身；连上过就是本尊挣脱了
template <class P>
void VisitCompanionT<P>::clawLinkClosed(bool didConnect) {
    clawLink.reset();
    if (!clawGrab) return;
    ClawGrabPlan plan = *clawGrab;
    const bool outThere =
        plan.stage == ClawGrabPlan::Stage::launching || plan.stage == ClawGrabPlan::Stage::fishing;
    if (!outThere || plan.missed || plan.standIn) return;
    if (!plan.prey && !didConnect) {
        plan.prey = standIn(plan.peerName);
        plan.standIn = ClawGrabPlan::StandIn::unreachable;
    } else {
        plan.prey = std::nullopt;
        plan.missed = true;
        plan.escaped = true;
    }
    clawGrab = plan;
}

template <class P>
void VisitCompanionT<P>::dropClawLink() {
    const LinkPtr link = std::move(clawLink);
    clawLink.reset();
    if (!link) return;
    link->onMessage = nullptr;
    link->onClose = nullptr;
    link->close();
}

/// 飞爪不抓了（关了串门、小猫藏起来了）：收起来，挂着的猫放下
template <class P>
void VisitCompanionT<P>::cancelClaw() {
    if (clawGrab && clawGrab->visitorID) {
        const std::string id = *clawGrab->visitorID;
        const int index = indexOf([&](const Visitor& v) { return v.id == id; });
        if (index >= 0) visitors[static_cast<size_t>(index)].roam.dropFromClaw();
    }
    dropClawLink();
    clawGrab.reset();
    clawRig.reset();
    if (clawWindow) clawWindow->orderOut();
}

/// 每帧推着飞爪走（抓的一方）
template <class P>
void VisitCompanionT<P>::stepClaw(double now, const ClawScene& scene) {
    if (!clawGrab) {
        if (clawWindow && clawWindow->isVisible()) clawWindow->orderOut();
        return;
    }
    ClawGrabPlan plan = *clawGrab;
    switch (plan.stage) {
        case ClawGrabPlan::Stage::launching: {
            if (!clawRig) {
                clawRig = ClawRig{ClawRig::Mission::launch, now, scene.top, scene.launchSpot, scene.offscreen()};
            }
            const ClawRig rig = *clawRig;
            showClaw(rig.frame(now), scene);
            if (rig.isDone(now)) {
                plan.stage = ClawGrabPlan::Stage::fishing;
                plan.since = now;
                clawRig.reset();
                if (clawWindow) clawWindow->orderOut();
            }
            break;
        }
        case ClawGrabPlan::Stage::fishing:
            plan = stepFishing(plan, now, scene);
            break;
        case ClawGrabPlan::Stage::delivering:
            stepDelivering(plan, now, scene);
            break;
        case ClawGrabPlan::Stage::missing:
            break;
    }
    if (plan.stage == ClawGrabPlan::Stage::delivering || plan.stage == ClawGrabPlan::Stage::missing) {
        if (!clawRig) {
            clawGrab.reset();
            return;
        }
        const ClawRig rig = *clawRig;
        showClaw(rig.frame(now), scene);
        if (rig.isDone(now)) {
            clawGrab.reset();
            clawRig.reset();
            if (clawWindow) clawWindow->orderOut();
            return;
        }
    }
    clawGrab = plan;
}

/// 飞出去了：等对方拎起猫（或者回绝）；拿到猫、扑空、连不上都在这儿转到下一段
template <class P>
ClawGrabPlan VisitCompanionT<P>::stepFishing(ClawGrabPlan plan, double now, const ClawScene& scene) {
    const double waited = now - plan.since;
    if (plan.missed) {
        plan.stage = ClawGrabPlan::Stage::missing;
        clawRig = ClawRig{ClawRig::Mission::miss, now, scene.top, scene.launchSpot, scene.offscreen()};
        postNotice(missNotice(plan));
    } else if (plan.prey) {
        if (waited >= ClawGrabPlan::minFishing) plan = startDelivery(plan, *plan.prey, now, scene);
    } else if (!(clawLink && clawLink->didConnect()) && waited > ClawGrabPlan::connectTimeout) {
        // 局域网里握手是毫秒级的：这么久还没连上，多半是防火墙把包丢了（连接一直挂着），抓个分身
        plan.prey = standIn(plan.peerName);
        plan.standIn = ClawGrabPlan::StandIn::unreachable;
        dropClawLink();
    } else if (waited > plan.fishPatience()) {
        // 连上了，对方一直没回音：扑空
        plan.missed = true;
        dropClawLink();
    }
    return plan;
}

/// 拎着猫往下飞：松爪之前猫挂在爪子上，松爪那一刻掉下去，自家猫冲上去打
template <class P>
void VisitCompanionT<P>::stepDelivering(const ClawGrabPlan& plan, double now, const ClawScene& scene) {
    if (!clawRig || !plan.visitorID) return;
    const std::string id = *plan.visitorID;
    const int found = indexOf([&](const Visitor& v) { return v.id == id; });
    if (found < 0) return;
    Visitor& visitor = visitors[static_cast<size_t>(found)];
    const ClawRig::Frame frame = clawRig->frame(now);
    if (frame.holding) {
        visitor.roam.hang(ClawRig::feet(frame.tip, visitor.roam.facing, scene.unit));
    } else if (visitor.roam.isCarried()) {
        visitor.roam.dropFromClaw();
        // 对方半路断了（已经在往外走）：不追
        if (visitor.leaving) return;
        if (fight || fightRequest) {
            // 飞爪在外面这几秒，自家猫和别的客人打起来了：抓来的这只趁乱溜走
            visitor.leaving = true;
            postNotice("🦾 你家猫正忙着打架，「" + visitor.profile.displayName() + "」趁乱溜了");
        } else {
            requestFight(id);
        }
    }
}

/// 拎着猫飞回来：猫先进门（挂在爪子上），本尊的连接转交给主人家这一侧
template <class P>
ClawGrabPlan VisitCompanionT<P>::startDelivery(ClawGrabPlan plan, const CatProfile& prey, double now,
                                               const ClawScene& scene) {
    LinkPtr link = !plan.standIn ? clawLink : nullptr;
    if (link) {
        clawLink.reset();
        adoptAsHost(link);
    }
    // 分身没真来过：不记进小本本的来访和 lookbook
    const std::string id = admit(prey, link, std::nullopt, std::nullopt, std::nullopt, plan.version, !plan.standIn);
    const ClawRig rig{ClawRig::Mission::deliver, now, scene.top, scene.dropSpot, scene.offscreen()};
    const int index = indexOf([&](const Visitor& v) { return v.id == id; });
    if (index >= 0) {
        Visitor& visitor = visitors[static_cast<size_t>(index)];
        visitor.clawed = true;
        visitor.roam.hang(ClawRig::feet(rig.frame(now).tip, visitor.roam.facing, scene.unit));
    }
    plan.stage = ClawGrabPlan::Stage::delivering;
    plan.since = now;
    plan.visitorID = id;
    clawRig = rig;
    const std::string name = prey.displayName();
    if (!plan.standIn || *plan.standIn == ClawGrabPlan::StandIn::demo) {
        postNotice("🦾 飞爪把「" + name + "」抓来了，揍它！");
    } else if (*plan.standIn == ClawGrabPlan::StandIn::oldVersion) {
        postNotice("🦾 「" + plan.peerName + "」的版本太旧，飞爪抓来的是它的分身（本尊还在它家）");
    } else {
        postNotice("🦾 连不上「" + plan.peerName + "」的电脑，飞爪抓来的是它的分身");
    }
    return plan;
}

template <class P>
std::string VisitCompanionT<P>::missNotice(const ClawGrabPlan& plan) {
    if (plan.escaped) return "🦾 「" + plan.peerName + "」挣脱飞爪跑掉了";
    if (plan.missReason) return "🦾 飞爪扑空了：" + VisitBusyReasonNotice(plan.missReason, plan.peerName);
    return "🦾 飞爪扑空了：「" + plan.peerName + "」那边没反应";
}

template <class P>
void VisitCompanionT<P>::showClaw(const ClawRig::Frame& frame, const ClawScene& scene) {
    if (!clawWindow) clawWindow = std::make_shared<ClawWin>();
    clawWindow->show(frame, scene.unit, scene.time);
}

// MARK: - Claw: Being Grabbed

/// 同事放飞爪来抓自家猫：抓得走就把这条连接接过来当这趟「串门」用（自家猫当客人），等 main.cpp 演完拎猫
template <class P>
void VisitCompanionT<P>::beingGrabbed(const CatProfile& profile, const std::optional<std::string>& peerID,
                                      const LinkPtr& link) {
    const std::string name = profile.displayName();
    if (const std::optional<VisitBusyReason> reason = snatchRefusal()) {
        link->send(VisitMessage::busy(std::string(rawValue(*reason))), true);
        // 开会（可能在共享屏幕）、藏起来、关了串门时不冒气泡
        if (*reason != VisitBusyReason::meeting && *reason != VisitBusyReason::hidden &&
            *reason != VisitBusyReason::off) {
            postNotice("🦾 「" + name + "」放飞爪来抓你家猫，扑了个空");
        }
        return;
    }
    // 先拿住：下面从 incoming 里删掉时连接可能就析构了，而我们还在它的回调里
    const LinkPtr keep = link;
    Trip current;
    current.state = TripState::snatched;
    current.link = keep;
    current.hostName = name;
    current.hostID = peerID.value_or(name);
    current.since = P::mediaTime();
    current.grabbed = true;
    setTrip(current);
    const LinkKey key = keep.get();
    incoming.erase(key);
    awaitingKnock.erase(key);
    pendingGuests.erase(key);
    keep->onMessage = [this](const VisitMessage& message) { handleAsGuest(message); };
    keep->onClose = [this] { tripEnded(std::nullopt); };
    lookbook.remember(profile, name, now());
    lookbook.save();
    postNotice("🦾 一只机械飞爪从天而降，要把你家猫抓去「" + name + "」家！");
}

/// 抓不走的原因（nullopt = 抓得走）
template <class P>
std::optional<VisitBusyReason> VisitCompanionT<P>::snatchRefusal() const {
    const CatSettings& settings = CatSettings::shared();
    if (!settings.visits) return VisitBusyReason::off;
    if (settings.visitDoorMode == VisitDoorMode::antisocial) return VisitBusyReason::closed;
    if (busyReason) {
        if (const std::optional<VisitBusyReason> busy = busyReason()) return busy;
    }
    // 正在打架、正冲过去打、刚抓来一只还没打完：走不开
    const bool clawedHere = indexOf([](const Visitor& v) { return v.clawed; }) >= 0;
    // 在八角笼里打、战书还在路上：也走不开
    if (trip_ || clawGrab || fight || fightRequest || clawedHere || arenaBout || arenaChallenge) {
        return VisitBusyReason::away;
    }
    return snatchBlocker ? snatchBlocker() : std::nullopt;
}

/// 自家猫被飞爪拎出屏幕顶了：算去对方家了（回来时从 edge 那条边走回来），告诉对方可以放下来了
template <class P>
void VisitCompanionT<P>::snatchLifted(RoamEdge edge) {
    if (!trip_ || trip_->state != TripState::snatched) return;
    Trip current = *trip_;
    current.state = TripState::away;
    current.since = P::mediaTime();
    setTrip(current);
    exitEdge_ = edge;
    current.link->send(VisitMessage::grabbed(CatProfileMine(), VisitService::protocolVersion));
}

}  // namespace coolcat
