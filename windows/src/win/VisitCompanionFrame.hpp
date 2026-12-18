#pragma once
// Sources/VisitCompanionFrame.swift：超时检查（tick）、每帧推着客人猫走并摆好它们的窗口 / 气泡 / 全屏信纸 / 加急连弹，
// 自家猫带回来的回话气泡、关着门时问你开不开门的气泡。只由 VisitCompanion.hpp 末尾 include（模板成员的定义）。
// tick 在 Swift 里由自己的 0.5 秒 Timer 调（小猫藏起来时也跑）；这里由 App 的主循环每 0.5 秒调一次（见 VisitCompanion.hpp 开头）。
// 坐标：Mac 约定、物理像素。Swift 里按「点」写的几个距离（气泡离头 4 点、抚摸判定的移动量）乘 screenScale()。

namespace coolcat {

// MARK: - Per Frame

/// 超时检查（App 每 0.5 秒调一次，小猫藏起来时也调）
template <class P>
void VisitCompanionT<P>::tick(double now) {
    // 身上的伤到点好了
    if (MyInjuries::shared().state.healIfDue(coolcat::now())) postNotice("🩹 伤好了，绷带拆掉啦");
    if (trip_) {
        const Trip current = *trip_;
        const double waited = now - current.since;
        switch (current.state) {
            case TripState::knocking:
                if (waited > (current.answering ? answerTimeout : knockTimeout) + (current.link->usesRelay() ? 16 : 0)) {
                    if (!current.link->didConnect()) {
                        tripEnded(unreachableNotice(current.hostName));
                    } else {
                        tripEnded(current.answering ? coolcat::notice(VisitBusyReason::noAnswer, current.hostName)
                                                    : "「" + current.hostName + "」没开门，下次再去");
                    }
                }
                break;
            case TripState::going:
                if (waited > goingTimeout) recall();
                break;
            // 被拴住了：拴到点再多等 90 秒（松开后还要跑出对方的屏幕）
            case TripState::away:
                if (now > std::max(current.since + awayTimeout, current.leashedUntil.value_or(0) + 90)) {
                    recall(false, true);
                }
                break;
            // 飞爪拎到一半没了下文（每帧的循环停了）：不拎了，告诉对方
            case TripState::snatched:
                if (waited > ClawRig::descend + ClawRig::grip + ClawRig::lift + 6) recall(false, true);
                break;
        }
    }
    // 有猫在敲门，一直没点开不开：告诉对方没人应门
    if (knockRequest && now - knockRequest->guest.since > answerWindow) {
        answerKnock(false, VisitBusyReason::noAnswer);
    }
    // close 会同步回调 onClose（从这几张表里删自己）：先挑出到点的，再一个个关
    std::vector<LinkKey> expired;
    for (const auto& entry : pendingGuests) {
        if (now - entry.second.since > enterTimeout) expired.push_back(entry.first);
    }
    for (const LinkKey key : expired) {
        auto it = pendingGuests.find(key);
        if (it == pendingGuests.end()) continue;
        const LinkPtr link = it->second.link;
        link->close();
        pendingGuests.erase(key);
    }
    // 连进来一直不敲门：关掉
    std::vector<LinkKey> silent;
    for (const auto& entry : awaitingKnock) {
        if (now - entry.second > knockWait) silent.push_back(entry.first);
    }
    for (const LinkKey key : silent) {
        awaitingKnock.erase(key);
        auto it = incoming.find(key);
        if (it == incoming.end()) continue;
        const LinkPtr link = it->second;
        link->close();
    }
}

/// 每帧推着客人猫走、摆好它们的窗口。走出屏幕了就告诉对方「它走了」
/// - host: 自家座位那块屏幕的漫游世界（地面、窗口顶、窗框、光标……客人猫和自家猫踩同一套）
/// - home: 自家猫在哪（客人进门先跑去它旁边打招呼）、是不是正在陪客人玩（客人们也把它当玩伴）
/// - coop: 同步给客人猫的互动/环境状态
/// - onGreet: 打招呼的那一刻（让自家猫冒个气泡）
template <class P>
void VisitCompanionT<P>::stepVisitors(
    float dt, const RoamWorld& host, const VisitHostCat& home, float time, const VisitCoopContext& coop,
    const std::function<void(const CatProfile&, const std::optional<std::string>&)>& onGreet) {
    // Swift 里是 CatSettings.shared.scale：Windows 上换成这块屏幕的 pixelsPerPoint（漫游世界的 scale 倒推）
    petScale_ = host.scale / CatRenderer::walkerArtScale;
    // 打架：凑近了掷一掷打不打、点了「打一架」就开打；打着的推下一幕
    updateFight(host, home, P::mediaTime());
    std::vector<Visitor> left;
    for (size_t index = 0; index < visitors.size(); ++index) {
        const std::vector<RoamEvent> events = stepVisitor(index, dt, host, home, time, coop);
        const Visitor& visitor = visitors[index];
        for (const RoamEvent& event : events) {
            // 飞爪抓来的不算来串门，不冒「来串门啦」
            if (event.kind == RoamEvent::Kind::greeted && onGreet && !visitor.clawed) {
                onGreet(visitor.profile, visitor.letter);
                break;
            }
        }
        for (const RoamEvent& event : events) {
            switch (event.kind) {
                case RoamEvent::Kind::landed:
                    if (onVisitorLanded) onVisitorLanded(visitor.roam.pos, visitor.roam.surfaceID);
                    break;
                case RoamEvent::Kind::releasedTrinket:
                    if (onVisitorReleasedTrinket) onVisitorReleasedTrinket(event.trinketKind, event.at, event.vx);
                    break;
                case RoamEvent::Kind::kickedFile:
                    if (coop.fileKick && coop.fileKick->kicked) coop.fileKick->kicked(visitor.id, event.angle, event.dir);
                    break;
                case RoamEvent::Kind::kickTargetUnreachable:
                    if (coop.fileKick && coop.fileKick->targetUnreachable) coop.fileKick->targetUnreachable(visitor.id);
                    break;
                default:
                    break;
            }
        }
        for (const RoamEvent& event : events) {
            if (event.kind == RoamEvent::Kind::arrivedHome) {
                left.push_back(visitor);
                break;
            }
        }
    }
    for (const Visitor& gone : left) {
        // 跳出屏幕了：告诉对方，它那边的猫可以回家了（有回话一并带回去）
        if (coop.fileKick && coop.fileKick->releaseClaim) coop.fileKick->releaseClaim(gone.id);
        if (onVisitorGone) onVisitorGone(gone.id);
        if (gone.link) {
            gone.link->onClose = nullptr;
            gone.link->send(VisitMessage::bye(gone.reply), true);
        }
        if (gone.bubble) gone.bubble->orderOut();
        if (gone.noteOverlay) gone.noteOverlay->dismiss();
        if (gone.urgentOverlay) gone.urgentOverlay->dismiss();
        gone.window->orderOut();
        if (replyingToVisitorID == gone.id) replyingToVisitorID.reset();
        if (playdatePartnerID == gone.id) playdatePartnerID.reset();
    }
    visitors.erase(std::remove_if(visitors.begin(), visitors.end(),
                                  [&](const Visitor& visitor) {
                                      return std::any_of(left.begin(), left.end(), [&](const Visitor& gone) {
                                          return gone.window == visitor.window;
                                      });
                                  }),
                   visitors.end());
    // 客人都走了：「这次来掷没掷过打不打」的记录清掉
    if (visitors.empty()) fightRolled.clear();
}

/// 推自家猫带回来的「回话」气泡和「串门小纸条」（不管自家猫当前在漫游还是已经坐回键盘前）
template <class P>
void VisitCompanionT<P>::stepHomeReply(float dt, const RoamDirector& roam, const std::optional<Rect>& roamWindowFrame,
                                       const Rect& roamVisible, const Rect& homeRect, const Rect& homeVisible,
                                       float scale, bool isPetVisible) {
    if (!isPetVisible) {
        dismissHomeReply();
        // 小纸条留着：小猫再出来时接着贴
        if (tripNote) tripNote->bubble->orderOut();
        return;
    }
    // 这块屏幕的缩放：Swift 里按点写的「+4」「+2」换成像素
    const float pt = scale / std::max(0.01f, CatSettings::shared().scale);
    const HomeBubbleAnchor seat{Pt{homeRect.midX(), homeRect.minY() + homeRect.height * 0.86f}, homeVisible, 1};
    // 小纸条一贴就是几分钟：贴在桌面画布顶上，猫头顶冒的提示气泡（画布顶往下一截）留在它下面，不会被压住
    const HomeBubbleAnchor noteSeat{Pt{homeRect.midX(), homeRect.maxY() + 2 * pt}, homeVisible, 1};
    HomeBubbleAnchor anchor;
    if (!roam.isHome && !roam.isAwayVisiting() && roamWindowFrame) {
        const float unit = scale * CatRenderer::walkerArtScale;
        const float headX = roamWindowFrame->minX() + (CatRenderer::walkerFeet.x + roam.facing * 12) * unit;
        const float headTopY = roamWindowFrame->maxY() - (roam.pose() == RoamPose::curl ? 92 : 34) * unit + 4 * pt;
        anchor = HomeBubbleAnchor{Pt{headX, headTopY}, roamVisible,
                                  edgeFadeAlpha(roam.pos.x, roamVisible.minX(), roamVisible.maxX(), unit)};
    } else if (roam.isHome) {
        anchor = seat;
    } else {
        anchor = HomeBubbleAnchor{Pt{homeRect.midX(), homeRect.midY()}, homeVisible, 0};
    }
    // 问你开不开门的气泡：猫在屏幕边上、出门了就摆在座位上，免得看不见
    const bool followsCat = anchor.edgeAlpha >= 0.95f;
    stepKnockRequest(dt, followsCat ? anchor : seat,
                     followsCat && homeReply ? homeReply->bubble : std::shared_ptr<Bubble>(), pt);
    stepArenaInvite(dt, followsCat ? anchor : seat,
                    knockRequest ? knockRequest->bubble
                                 : (followsCat && homeReply ? homeReply->bubble : std::shared_ptr<Bubble>()),
                    pt);
    stepTripNote(dt, roam.isHome ? noteSeat : anchor, noteSeat, roam.isHome,
                 homeReply.has_value() || knockRequest.has_value());
    if (!homeReply) return;
    HomeReply current = *homeReply;
    if (!(anchor.edgeAlpha >= 0.95f || roam.isHome || current.age > 0)) {
        if (current.bubble->isVisible()) current.bubble->orderOut();
        current.bubble->setOpenProgress(0);
        homeReply = current;
        return;
    }
    if (current.age < bubbleRevealTotal || !current.bubble->isHovered()) {
        current.age += static_cast<double>(dt);
    }
    if (current.age >= homeReplyDuration) {
        current.bubble->orderOut();
        homeReply.reset();
        return;
    }
    const float openProgress = static_cast<float>(
        std::min(1.0, std::max(0.0, (current.age - bubbleClosedHold) / bubbleOpenDuration)));
    current.bubble->setOpenProgress(openProgress);
    const float timeAlpha = static_cast<float>(timedBubbleAlpha(current.age, homeReplyDuration));
    current.bubble->place(anchor.point, anchor.bounds, anchor.edgeAlpha * timeAlpha);
    homeReply = current;
}

/// 摆好问你开不开门的气泡；回话气泡也在猫头顶时叠在它上面
template <class P>
void VisitCompanionT<P>::stepKnockRequest(float dt, const HomeBubbleAnchor& anchor,
                                          const std::shared_ptr<Bubble>& above, float pt) {
    if (!knockRequest) return;
    KnockRequest request = *knockRequest;
    request.age += static_cast<double>(dt);
    const float openProgress = static_cast<float>(
        std::min(1.0, std::max(0.0, (request.age - bubbleClosedHold) / bubbleOpenDuration)));
    request.bubble->setOpenProgress(openProgress);
    Pt point = anchor.point;
    if (above && above->isVisible()) point.y = std::max(point.y, above->frame().maxY() + 4 * pt);
    request.bubble->place(point, anchor.bounds, anchor.edgeAlpha);
    knockRequest = request;
}

/// 推一只客人猫走一帧，交出这一帧的事件（打了招呼、跳出屏幕了）
template <class P>
std::vector<RoamEvent> VisitCompanionT<P>::stepVisitor(size_t index, float dt, const RoamWorld& host,
                                                       const VisitHostCat& home, float time,
                                                       const VisitCoopContext& coop) {
    Visitor current = visitors[index];
    const auto& card = current.profile;
    current.roam.artMagnification = CatRenderer::desktopMagnification(card.petSpec ? card.petSpec->id : card.petID.value_or(""));
    const float artUnit = host.scale * current.roam.artMagnification;
    const Pt before = current.roam.pos;
    const float unit = host.scale;
    const RoamSurface& floor = host.floor;
    const float seatX = current.edge == RoamEdge::left ? floor.minX - 220 * unit : floor.maxX + 220 * unit;
    if (!current.greetSpot) {
        std::vector<RoamSignTarget> existingSpots;
        int queue = 0;
        for (size_t i = 0; i < index; ++i) {
            const Visitor& other = visitors[i];
            if (other.leaving || other.leash || other.roam.hasFinishedGreeting()) continue;
            if (other.greetSpot) existingSpots.push_back(*other.greetSpot);
            if (other.edge == current.edge) queue += 1;
        }
        current.greetSpot = VisitGreeting::spot(host, home.cat, current.edge, queue, existingSpots);
    }
    const double now = P::mediaTime();
    // 拴着的、或者主人正在给它写回话时不催着离开
    if (now - current.arrived > maxStay && !current.leash && replyingToVisitorID != current.id &&
        !(fight && fight->visitorID == current.id)) {
        current.leaving = true;
    }
    // 被揍、吃鱼、拴着：漫游先停，画面由互动接管
    // 打着架：姿势由打架接管（漫游、揍 / 喂这些都先停）
    const std::optional<VisitorLook> fought = fightLook(current, now);
    const std::optional<VisitorLook> look = fought ? fought : stepActions(current, host, now, time);
    const bool finishingKick = current.roam.pose() == RoamPose::kick;
    if (current.leaving && !finishingKick) {
        if (coop.fileKick && coop.fileKick->releaseClaim) coop.fileKick->releaseClaim(current.id);
    }
    updateVisitorPetting(current, dt, coop.petEnabled && !look);

    RoamWorld world = host;
    world.seat = Pt{seatX, floor.y};
    world.homeRect = Rect{seatX, floor.y, 1, 1};
    world.keyIdle = 1000;
    world.userActive = false;
    world.mustStayHome = current.leaving && !finishingKick;
    world.wanderAllowed = true;
    world.needsAttention = false;
    world.returnAfterTask = false;
    world.visitExit = std::nullopt;
    world.knockAllowed = !current.leaving && !current.leash && !look && host.knockAllowed;
    world.snowySurfaces = host.snowySurfaces;
    world.greetSpot = current.greetSpot;
    world.signTarget = std::nullopt;
    world.focusSpot = std::nullopt;
    world.kickTarget = std::nullopt;
    world.playmate = std::nullopt;
    world.holdStill = false;

    std::vector<std::string> visitorSignLines;
    if (!current.leaving && !current.leash && !look) {
        int coopSlot = 0;
        for (size_t i = 0; i < index; ++i) {
            const Visitor& other = visitors[i];
            if (!other.leaving && !other.leash && !other.roam.isHome) coopSlot += 1;
        }
        std::vector<RoamSignTarget> leashedSpots;
        for (const Visitor& other : visitors) {
            if (other.leaving || other.roam.isHome || !other.leash) continue;
            RoamSignTarget spot;
            spot.surfaceID = other.leash->surfaceID;
            spot.x = other.leash->stake.x;
            leashedSpots.push_back(spot);
        }
        std::optional<RoamKickTarget> kickTarget;
        if (coop.canKickOnHomeScreen && coop.fileKick && coop.fileKick->kickTarget) {
            kickTarget = coop.fileKick->kickTarget(current.id, coop.surfaces, coop.floor, unit, current.roam.pos);
        }
        if (kickTarget) {
            world.kickTarget = kickTarget;
        } else if (coop.signTarget) {
            world.signTarget =
                VisitCoopSpot::spot(*coop.signTarget, host, coopSlot, VisitGreeting::slotSpacing, leashedSpots);
            visitorSignLines = coop.isFocusSign
                                   ? std::vector<std::string>{"一起休息一下～", current.profile.displayName() + " 也提醒你"}
                                   : std::vector<std::string>{"快去看看！", current.profile.displayName() + " 一起催你"};
        } else if (coop.focusSpot) {
            world.focusSpot =
                VisitCoopSpot::spot(*coop.focusSpot, host, coopSlot, VisitGreeting::slotSpacing, leashedSpots);
        } else if (current.petHappyTimer > 0.3f && current.roam.pose() != RoamPose::curl) {
            world.holdStill = true;
        } else if (playdatePartnerID == current.id &&
                   (current.roam.hasFinishedGreeting() || (fightRequest && fightRequest->id == current.id))) {
            world.playmate = home.playmate;
        }
    }

    // 鼠标停在它身上：原地坐好等你点（不追着玩、不乱跑；被揍、拴着、要走了的不管）
    if (current.window->isHovered() && !current.leaving && !current.leash && !look) {
        world.holdStill = true;
        world.playmate = std::nullopt;
    }
    const std::vector<RoamEvent> events = !look ? current.roam.update(dt, world) : std::vector<RoamEvent>{};
    current.speed = dt > 0 && !look ? (current.roam.pos.x - before.x) / dt : 0;
    const bool greeted = std::any_of(events.begin(), events.end(),
                                     [](const RoamEvent& e) { return e.kind == RoamEvent::Kind::greeted; });
    if (greeted || look || current.reply) {
        current.bubbleRevealed = true;
    }
    const float anchorX =
        look ? (current.leash ? current.leash->stake.x : current.roam.pos.x) + look->offset.x * artUnit : current.roam.pos.x;
    const float edgeAlpha = edgeFadeAlpha(anchorX, host.floor.minX, host.floor.maxX, artUnit);
    if (!current.bubbleRevealed && current.letter && !current.bubbleDismissed && !current.overlayClosed) {
        if (edgeAlpha >= 0.6f) {
            current.onScreenAge += static_cast<double>(dt);
            if (current.onScreenAge >= bubbleRevealFallback) {
                current.bubbleRevealed = true;
            }
        }
    }
    const bool typingAck = current.bubbleAge >= 1.5 && home.keyIdle < 0.4 && replyingToVisitorID != current.id;
    if (current.letter && !current.readAckSent && !current.bubbleDismissed && !current.overlayClosed &&
        current.bubbleRevealed && ((current.bubble && current.bubble->isHovered()) || typingAck)) {
        current.readAckSent = true;
        if (current.link) current.link->send(VisitMessage::read());
        if (typingAck && current.noteStyle == VisitNoteStyle::fullScreen) {
            current.overlayClosed = true;
            current.bubbleDismissed = true;
            if (current.noteOverlay) current.noteOverlay->dismiss();
            current.noteOverlay.reset();
        }
    }
    const bool mouthLetter =
        current.reply || (current.letter && !current.bubbleDismissed && !current.overlayClosed &&
                          (!current.bubbleRevealed || current.bubbleAge < 0.05));
    std::optional<Trinket> carriedTrinket;
    if (mouthLetter) {
        carriedTrinket = Trinket::letter;
    } else if (const std::optional<int> carried = current.roam.carriedTrinket()) {
        carriedTrinket = TrinketFromRaw(*carried);
    }
    const std::string tag =
        current.leash ? " · 拴着 " + VisitorLeash::countdown(current.leash->remaining(now)) : std::string();
    Decor decor;
    decor.signLines = visitorSignLines;
    decor.trinket = carriedTrinket;
    decor.look = look;
    if (fought) {
        decor.base = fight ? std::optional<Pt>(fight->guestFeet) : std::nullopt;
    } else {
        decor.base = current.leash ? std::optional<Pt>(current.leash->stake) : std::nullopt;
    }
    decor.tagSuffix = tag;
    decor.clickable = !current.leaving && !fought && !current.roam.isCarried();
    decor.santaHat = coop.santaHat;
    decor.pawSnow = current.pawSnow;
    const auto kick = current.roam.kickPose();
    decor.kickTime = kick ? kick->t : 0;
    decor.kickAngle = kick ? kick->angle : 0;
    decor.petting = std::min(1.0f, current.petHappyTimer / 0.6f);
    decor.musicBeat = (!current.roam.isNapping() && !look) ? coop.musicBeat : std::nullopt;
    decor.musicNotes = coop.musicNotes;
    decor.headphones = coop.headphones;
    decor.injuries = current.injuries;
    current.window->show(current.roam, current.profile, petScale_ * current.roam.artMagnification, time, decor);
    updateVisitorBubble(current, dt, host, look, edgeAlpha, coop.screenBounds);
    updateVisitorOverlay(current, dt);
    visitors[index] = current;
    return events;
}

/// 悬停在客人猫头顶来回揉搓即可撸它（保持窗口完全点击穿透）
template <class P>
void VisitCompanionT<P>::updateVisitorPetting(Visitor& current, float dt, bool enabled) {
    current.petHappyTimer = std::max(0.0f, current.petHappyTimer - dt);
    if (!enabled || current.leaving || current.roam.kicking || current.roam.isHome || !current.window->isVisible()) {
        current.lastPetCursor.reset();
        current.petStrokeAccum = 0;
        return;
    }
    // 移动量按「点」判断（和 Mac 一样的手感）：像素 ÷ 屏幕缩放
    const float pt = screenScale();
    const float unit = petScale_ * CatRenderer::walkerArtScale * current.roam.artMagnification;
    const float canvasHeadX = CatRenderer::walkerFeet.x + current.roam.facing * 16;
    float canvasHeadY = 108;
    switch (current.roam.pose()) {
        case RoamPose::curl: canvasHeadY = 138; break;
        case RoamPose::sit:
        case RoamPose::sign: canvasHeadY = 100; break;
        default: canvasHeadY = 108; break;
    }
    const Rect frame = current.window->frame();
    const Pt headCenter{frame.minX() + canvasHeadX * unit, frame.maxY() - canvasHeadY * unit};
    const Pt mouse = P::mouseLocation();
    if (!(std::hypot(mouse.x - headCenter.x, mouse.y - headCenter.y) <= 32 * unit)) {
        current.lastPetCursor.reset();
        current.petStrokeAccum = std::max(0.0f, current.petStrokeAccum - 20 * dt);
        return;
    }
    if (current.lastPetCursor) {
        const float delta = std::hypot(mouse.x - current.lastPetCursor->x, mouse.y - current.lastPetCursor->y) / pt;
        if (delta > 1.2f && delta < 80) {
            current.petStrokeAccum += delta;
            if (current.petStrokeAccum >= 22) {
                current.petHappyTimer = 1.8f;
                current.petStrokeAccum = 0;
            }
        }
    }
    current.lastPetCursor = mouse;
}

template <class P>
void VisitCompanionT<P>::updateVisitorBubble(Visitor& current, float dt, const RoamWorld& host,
                                             const std::optional<VisitorLook>& look, float edgeAlpha,
                                             const std::optional<Rect>& customScreenBounds) {
    if (!current.bubble) return;
    const std::shared_ptr<Bubble> bubble = current.bubble;
    if (current.bubbleDismissed || current.roam.isHome) {
        if (bubble->isVisible()) bubble->orderOut();
        return;
    }
    if (!current.reply && !current.bubbleRevealed) {
        if (bubble->isVisible()) bubble->orderOut();
        bubble->setOpenProgress(0);
        return;
    }
    const float unit = petScale_ * CatRenderer::walkerArtScale * current.roam.artMagnification;
    if (!current.reply &&
        (current.bubbleAge < bubbleRevealTotal || (!bubble->isHovered() && replyingToVisitorID != current.id))) {
        current.bubbleAge += static_cast<double>(dt);
    }
    if (!current.reply && current.bubbleAge >= visitorBubbleDuration) {
        current.bubbleDismissed = true;
        bubble->orderOut();
        return;
    }
    if (!current.reply) {
        const float openProgress = static_cast<float>(
            std::min(1.0, std::max(0.0, (current.bubbleAge - bubbleClosedHold) / bubbleOpenDuration)));
        bubble->setOpenProgress(openProgress);
    }
    const RoamPose renderedPose = look ? look->pose : current.roam.pose();
    const float renderedFacing = look ? look->facing : current.roam.facing;
    const Rect frame = current.window->frame();
    const float headX = frame.minX() + (CatRenderer::walkerFeet.x + renderedFacing * 12) * unit;
    const float tagTopCanvasY = (renderedPose == RoamPose::curl ? 104.0f : 46.0f) - 12;
    const float headTopY = frame.maxY() - tagTopCanvasY * unit + 4 * screenScale();
    Rect screenBounds;
    if (customScreenBounds) {
        screenBounds = *customScreenBounds;
    } else if (frame.width > 0) {
        screenBounds = P::screenContaining(Pt{frame.midX(), frame.midY()}).visibleFrame;
    } else {
        screenBounds = Rect{host.floor.minX, host.floor.y, host.floor.width(),
                            std::max(400.0f, host.screenTop - host.floor.y)};
    }
    const float timeAlpha =
        current.reply ? 1.0f : static_cast<float>(timedBubbleAlpha(current.bubbleAge, visitorBubbleDuration));
    bubble->place(Pt{headX, headTopY}, screenBounds, edgeAlpha * timeAlpha);
}

/// 全屏大信纸 / 加急连弹气泡：等客人猫进屏打完招呼再弹出，超时或点「知道了 / 回话」后收起
template <class P>
void VisitCompanionT<P>::updateVisitorOverlay(Visitor& current, float dt) {
    if (current.noteStyle == VisitNoteStyle::envelope || !current.letter) {
        dismissOverlays(current);
        return;
    }
    const std::string letter = *current.letter;
    const bool busy = busyReason && busyReason().has_value();
    const bool showing = current.bubbleRevealed && !current.overlayClosed && !current.leaving && !current.reply &&
                         !busy && !current.roam.isHome;
    if (!showing) {
        dismissOverlays(current);
        return;
    }
    const std::string visitorID = current.id;
    const RoamScreen targetScreen = P::screenContaining(current.roam.pos);

    switch (current.noteStyle) {
        case VisitNoteStyle::fullScreen:
            if (current.urgentOverlay) {
                current.urgentOverlay->dismiss();
                current.urgentOverlay.reset();
            }
            if (!current.noteOverlay) {
                auto overlay = std::make_shared<NoteOverlay>(current.profile.displayName(), letter, !current.reply,
                                                             current.letterImage);
                overlay->onAcknowledge = [this, visitorID] { dismissNotePresentation(visitorID); };
                overlay->onReply = [this, visitorID] { replyFromOverlay(visitorID); };
                if (current.letterImage) {
                    overlay->onImageClick = [this, visitorID] { showLetterImage(visitorID); };
                }
                overlay->present(targetScreen);
                current.window->orderFrontRegardless();
                current.noteOverlay = overlay;
            }
            break;
        case VisitNoteStyle::urgent:
            if (current.noteOverlay) {
                current.noteOverlay->dismiss();
                current.noteOverlay.reset();
            }
            if (!current.urgentOverlay) {
                auto overlay = std::make_shared<UrgentOverlay>(current.profile.displayName(), letter, !current.reply);
                overlay->onAcknowledge = [this, visitorID] { dismissNotePresentation(visitorID); };
                overlay->onReply = [this, visitorID] { replyFromOverlay(visitorID); };
                overlay->present(targetScreen);
                current.window->orderFrontRegardless();
                current.urgentOverlay = overlay;
            }
            current.urgentOverlay->step(current.bubbleAge);
            break;
        case VisitNoteStyle::envelope:
            break;
    }

    const bool paused = replyingToVisitorID == current.id ||
                        (current.urgentOverlay && current.urgentOverlay->isControlHovered());
    if (!paused) {
        current.bubbleAge += static_cast<double>(dt);
    }
    if (current.bubbleAge >= overlayMaxDuration) {
        current.overlayClosed = true;
        current.bubbleDismissed = true;
        dismissOverlays(current);
    }
}

template <class P>
float VisitCompanionT<P>::edgeFadeAlpha(float x, float minX, float maxX, float unit) {
    const float margin = 40 * unit;
    if (!(margin > 0)) return 1;
    const float dist = std::min(x - minX, maxX - x);
    return std::min(1.0f, std::max(0.0f, (dist + margin) / (margin * 1.5f)));
}

template <class P>
double VisitCompanionT<P>::timedBubbleAlpha(double age, double duration) {
    const double fadeIn = std::min(1.0, age / 0.15);
    const double fadeOut = std::max(0.0, std::min(1.0, (duration - age) / 0.6));
    return fadeIn * fadeOut;
}

}  // namespace coolcat
