#pragma once
// Sources/VisitCompanionActions.swift：点了客人猫弹出来的互动菜单（揍一拳、揪尾巴、喂小鱼干、拴起来 / 解开、带回话、打一架），
// 每帧推一下互动（排着的开演、演完的收尾、拴着的看该不该松开），以及客人那边收到 happened 时的记仇记恩、拴绳倒计时。
// 只由 VisitCompanion.hpp 末尾 include（模板成员的定义）。
// 和 Swift 的差别：NSMenu → std::vector<VisitActionItem>（P::popUpMenu 弹出来；托盘菜单拿 actionMenu 拼成子菜单）；
// 菜单项的闭包按客人猫的 id / 窗口指针找猫，菜单开着时猫走了也不出错（和 Swift 的弱引用一样）。

namespace coolcat {

// MARK: - Host: Actions Menu

/// 点了一只客人猫：揍一拳、揪尾巴、喂小鱼干、拴起来 / 解开、让它带回话
template <class P>
void VisitCompanionT<P>::showActions(const RoamWin* window, Pt screenPoint) {
    const int index = indexOf([&](const Visitor& v) { return v.window.get() == window; });
    if (index < 0) return;
    // 菜单是模态的：开着的时候每帧的循环照跑，这只猫可能走掉，先拿住它的窗口（点它的那条消息还在这扇窗口的栈上）
    const std::shared_ptr<RoamWin> keepAlive = visitors[static_cast<size_t>(index)].window;
    std::vector<VisitActionItem> items;
    items.push_back(VisitActionItem::make("「" + visitors[static_cast<size_t>(index)].profile.displayName() + "」", false));
    items.push_back(VisitActionItem::divider());
    for (VisitActionItem& item : actionItems(visitors[static_cast<size_t>(index)])) items.push_back(std::move(item));
    P::popUpMenu(items, screenPoint);
}

/// 菜单栏「🏠 串门」里每只客人猫的子菜单：和点它弹出来的一样，不用追着猫点
template <class P>
std::optional<std::vector<VisitActionItem>> VisitCompanionT<P>::actionMenu(const std::string& visitorID) {
    const int index = indexOf([&](const Visitor& v) { return v.id == visitorID; });
    if (index < 0) return std::nullopt;
    return actionItems(visitors[static_cast<size_t>(index)]);
}

/// 能对这只客人猫做的事（菜单项都按 id / 窗口找猫，菜单开着时猫走了也不出错）
template <class P>
std::vector<VisitActionItem> VisitCompanionT<P>::actionItems(const Visitor& visitor) {
    const std::string visitorID = visitor.id;
    const RoamWin* window = visitor.window.get();
    if (visitor.leaving) {
        return {VisitActionItem::make("🏠 正要回家了", false)};
    }
    // 打着架：揍、喂这些点了也只会排着队等打完，先都不让点
    if (fight && fight->visitorID == visitor.id) {
        return {VisitActionItem::make("🥊 正在打架，等打完", false)};
    }
    std::vector<VisitActionItem> items;
    if (visitor.letter) {
        items.push_back(VisitActionItem::make("💌 " + *visitor.letter, false));
        if (visitor.letterImage) {
            // 加急样式的连弹气泡里不放图：从这儿看
            items.push_back(VisitActionItem::make("🖼 看它带来的图", true, [this, visitorID] { showLetterImage(visitorID); }));
        }
        items.push_back(VisitActionItem::divider());
    }
    const bool free = !visitor.reaction && !visitor.queued;
    for (const VisitEvent action : {VisitEvent::hit, VisitEvent::bully, VisitEvent::feed}) {
        items.push_back(VisitActionItem::make(menuTitle(action), free, [this, window, action] { perform(action, window); }));
    }
    const std::string replyTitle = !visitor.reply ? (visitor.letter ? "💬 给它回句话…" : "💬 让它带句话回去…")
                                                  : "💬 已经回过话啦";
    VisitActionItem replyItem =
        VisitActionItem::make(replyTitle, !visitor.reply, [this, visitorID] { requestReply(visitorID); });
    VisitActionItem fightItem =
        VisitActionItem::make("🥊 打一架", fightAvailable(visitor), [this, visitorID] { requestFight(visitorID); });
    items.push_back(fightItem);
    items.push_back(VisitActionItem::divider());
    items.push_back(leashItem(visitor, window, free));
    items.push_back(VisitActionItem::divider());
    items.push_back(replyItem);
    return items;
}

template <class P>
VisitActionItem VisitCompanionT<P>::leashItem(const Visitor& visitor, const RoamWin* window, bool free) {
    if (visitor.leash) {
        const std::string left = VisitorLeash::countdown(visitor.leash->remaining(P::mediaTime()));
        return VisitActionItem::make("🪢 解开绳子（还剩 " + left + "）", true,
                                     [this, window] { perform(VisitEvent::unleash, window); });
    }
    // 旧版本的客人那边到点会把猫叫回去，拴不住（两边对不上，会出现两只猫）
    if (visitor.version < VisitService::eventsSince) {
        return VisitActionItem::make("🪢 对方版本太旧，拴不住", false);
    }
    return VisitActionItem::make(menuTitle(VisitEvent::leash), free,
                                 [this, window] { perform(VisitEvent::leash, window); });
}

/// 菜单里点了：先排着，等猫落地（不在半空、不在爬窗框、不在屏幕边）再演
template <class P>
void VisitCompanionT<P>::perform(VisitEvent action, const RoamWin* window) {
    const int found = indexOf([&](const Visitor& v) { return v.window.get() == window; });
    if (found < 0 || visitors[static_cast<size_t>(found)].leaving) return;
    const size_t index = static_cast<size_t>(found);
    Visitor& visitor = visitors[index];
    if (action == VisitEvent::unleash) {
        release(index, "🪢 解开了，「" + visitor.profile.displayName() + "」一溜烟跑回家了");
        return;
    }
    if (action == VisitEvent::leash && (visitor.leash || visitor.version < VisitService::eventsSince)) return;
    if (visitor.reaction || visitor.queued) return;
    visitor.queued = action;
}

/// 演示（`--prank-demo hit,feed,leash`）：给第一只客人猫依次来一遍（有真客人先对真客人）
template <class P>
void VisitCompanionT<P>::demoAction(VisitEvent action) {
    int index = indexOf([](const Visitor& v) { return v.link != nullptr; });
    if (index < 0 && !visitors.empty()) index = 0;
    if (index < 0) return;
    perform(action, visitors[static_cast<size_t>(index)].window.get());
}

// MARK: - Host: Per Frame

/// 每帧推一下互动：开始排着的、演完的收尾、拴着的看看该不该松开
/// - Returns: 这一帧怎么画（nil = 照漫游画，漫游照常走）
template <class P>
std::optional<VisitorLook> VisitCompanionT<P>::stepActions(Visitor& visitor, const RoamWorld& host, double now,
                                                           float time) {
    startQueued(visitor, host, now);
    if (visitor.reaction && visitor.reaction->isDone(now)) {
        const VisitorReaction reaction = *visitor.reaction;
        visitor.reaction.reset();
        switch (reaction.event) {
            // 挨了一拳：缓过来就哭着跑回家（拴着跑不了）
            case VisitEvent::hit:
                if (!visitor.leash) visitor.leaving = true;
                break;
            // 吃了鱼：多待半分钟（封顶）
            case VisitEvent::feed: {
                const double extra = VisitorReaction::extraStay(visitor.extraStay);
                visitor.arrived += extra;
                visitor.extraStay += extra;
                break;
            }
            default:
                break;
        }
    }
    if (visitor.leash) {
        VisitorLeash leash = *visitor.leash;
        // 到点了、开会了（可能在共享屏幕）、对方断了 / 关了串门：松开
        const bool busy = busyReason && busyReason().has_value();
        if (leash.remaining(now) <= 0 || busy || visitor.leaving) {
            releaseLeash(visitor, "🪢 「" + visitor.profile.displayName() + "」的绳子松开了，一溜烟跑回家了");
        } else {
            leash.follow(host.surfaces(), host.floor);
            visitor.leash = leash;
        }
    }
    return VisitorLook::make(visitor.reaction, visitor.leash, visitor.roam.facing, now, time);
}

template <class P>
void VisitCompanionT<P>::startQueued(Visitor& visitor, const RoamWorld& host, double now) {
    if (!visitor.queued) return;
    const VisitEvent action = *visitor.queued;
    if (visitor.leaving) {
        visitor.queued.reset();
        return;
    }
    const RoamDirector& roam = visitor.roam;
    const RoamPose pose = roam.pose();
    const bool grounded = !roam.isHome && roam.surfaceID && !roam.clipEdge() && pose != RoamPose::air &&
                          pose != RoamPose::climb && pose != RoamPose::peek;
    if (!grounded && !visitor.leash) return;
    visitor.queued.reset();
    notebook.did(action, visitor.profile.displayName());
    switch (action) {
        case VisitEvent::leash: {
            VisitorLeash leash(roam.pos, roam.surfaceID.value_or(0), now + VisitorLeash::maxDuration,
                               petScale_ * CatRenderer::walkerArtScale);
            // 站在窗口顶的边上：木桩往里钉，挣扎时别走到半空
            leash.follow(host.surfaces(), host.floor);
            visitor.leash = leash;
            tell(visitor, VisitEvent::leash, VisitorLeash::maxDuration);
            break;
        }
        case VisitEvent::hit:
        case VisitEvent::bully:
        case VisitEvent::feed:
            if (action==VisitEvent::hit && visitor.link && AccountCombat::shared().recordPunch(visitor.link->usesRelay()))
                postNotice("今天已揍 1 拳，再揍会降低今天的正式赛胜率");
            visitor.reaction = VisitorReaction{action, now};
            tell(visitor, action);
            break;
        case VisitEvent::unleash:
            break;
    }
}

template <class P>
void VisitCompanionT<P>::release(size_t index, const std::string& text) {
    Visitor visitor = visitors[index];
    releaseLeash(visitor, text);
    visitors[index] = visitor;
}

/// 松开绳子：猫一溜烟跑回家，告诉对方
template <class P>
void VisitCompanionT<P>::releaseLeash(Visitor& visitor, const std::string& text) {
    if (!visitor.leash) return;
    visitor.leash.reset();
    visitor.leaving = true;
    tell(visitor, VisitEvent::unleash);
    postNotice(text);
}

/// 告诉客人那边（对方够新才说；演示猫没有连接）
template <class P>
void VisitCompanionT<P>::tell(const Visitor& visitor, VisitEvent event, std::optional<double> seconds) {
    if (visitor.version < VisitService::eventsSince) return;
    if (visitor.link) visitor.link->send(VisitMessage::happened(rawValue(event), seconds));
}

// MARK: - Guest

/// 自家猫在同事家遇到了事：冒个气泡、记仇记恩；被拴住了这段时间叫不回来
template <class P>
void VisitCompanionT<P>::guestHappened(const std::string& raw, std::optional<double> seconds) {
    const double now = P::mediaTime();
    const std::optional<VisitEvent> parsed = VisitEventFromRaw(raw);
    if (!trip_ || trip_->state != TripState::away || !parsed || trip_->eventCount >= maxEventsPerTrip) return;
    const VisitEvent event = *parsed;
    if (!(event == VisitEvent::unleash || now - trip_->lastEventAt >= minEventGap)) return;
    Trip current = *trip_;
    switch (event) {
        case VisitEvent::leash: {
            // 一趟只拴一次（主人家松开就会让猫回家）：反复发「拴起来」也续不上
            if (current.leashedUntil) return;
            const double span =
                std::min(std::max(seconds.value_or(VisitorLeash::maxDuration), 0.0), VisitorLeash::maxDuration);
            current.leashedUntil = now + span;
            break;
        }
        case VisitEvent::unleash:
            // 没拴过、已经松过就不理；松开后再等 90 秒（对方的猫跑出屏幕才说走了）。
            // 到点那一刻主人家发的 unleash 会比这边算的到期时间晚一点点到，所以不看还剩没剩时间
            if (!current.leashedUntil || current.unleashed) return;
            current.unleashed = true;
            current.leashedUntil = now;
            break;
        case VisitEvent::feed: {
            // 主人家留它多待一会儿：这边的超时跟着往后挪，同样封顶
            const double extra = VisitorReaction::extraStay(current.extraStay);
            current.since += extra;
            current.extraStay += extra;
            break;
        }
        case VisitEvent::hit:
        case VisitEvent::bully:
            break;
    }
    current.eventCount += 1;
    current.lastEventAt = now;
    // 松开不算「最后遇到的事」：回家时说的还是被拴了
    current.lastEvent = event == VisitEvent::unleash ? VisitEvent::leash : event;
    setTrip(current);
    memory.record(event, current.hostID, current.hostName, coolcat::now());
    const std::optional<double> span =
        event == VisitEvent::leash && current.leashedUntil ? std::optional<double>(*current.leashedUntil - now)
                                                           : std::nullopt;
    const Date date = coolcat::now();
    const bool noted = logTrip([&](VisitTripLog& log) { log.record(event, span, date); });
    if (!noted) postNotice(guestNotice(event, current.hostName));
}

/// 家里有急事（开会、agent 等你批准、要踢文件、开番茄钟、关了串门）：被拴着也挣断绳子回来。
/// 连接一断，对方那边的绳子跟着松开，两边对得上
template <class P>
void VisitCompanionT<P>::recallUrgently() {
    if (!trip_) return;
    if (trip_->isLeashed(P::mediaTime())) {
        // 写进小报告（回家时冒的气泡会被小报告收掉，写在纸条上才看得到为什么提前回来）
        const Date date = coolcat::now();
        logTrip([&](VisitTripLog& log) { log.breakFree(date); });
    }
    recall(false, true);
}

/// 在同事家被拴着：菜单里显示还剩多久（nil = 没拴着）
template <class P>
std::optional<double> VisitCompanionT<P>::leashedLeft() const {
    if (!trip_ || !trip_->leashedUntil) return std::nullopt;
    const double left = *trip_->leashedUntil - P::mediaTime();
    return left > 0 ? std::optional<double>(left) : std::nullopt;
}

}  // namespace coolcat
