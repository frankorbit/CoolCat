import AppKit
import QuartzCore

// MARK: - Per Frame

extension VisitCompanion {
    /// 每帧：超时检查
    func tick(now: CFTimeInterval) {
        if let current = trip {
            let waited = now - current.since
            switch current.state {
            case .knocking where waited > Self.knockTimeout:
                tripEnded(notice: "「\(current.hostName)」没开门，下次再去")
            case .going where waited > Self.goingTimeout:
                recall()
            // 被拴住了：拴到点再多等 90 秒（松开后还要跑出对方的屏幕）
            case .away where now > max(current.since + Self.awayTimeout, (current.leashedUntil ?? 0) + 90):
                recall(force: true)
            default:
                break
            }
        }
        for (key, pending) in pendingGuests where now - pending.since > Self.enterTimeout {
            pending.link.close()
            pendingGuests[key] = nil
        }
        // 连进来一直不敲门：关掉
        for (key, since) in awaitingKnock where now - since > Self.knockWait {
            awaitingKnock[key] = nil
            incoming[key]?.close()
        }
    }

    /// 每帧推着客人猫走、摆好它们的窗口。走出屏幕了就告诉对方「它走了」
    /// - Parameters:
    ///   - host: 自家座位那块屏幕的漫游世界（地面、窗口顶、窗框、光标……客人猫和自家猫踩同一套）
    ///   - home: 自家猫在哪（客人进门先跑去它旁边打招呼）、是不是正在陪客人玩（客人们也把它当玩伴）
    ///   - coop: 同步给客人猫的互动/环境状态
    ///   - onGreet: 打招呼的那一刻（让自家猫冒个气泡）
    func stepVisitors(dt: CGFloat, host: RoamWorld, home: VisitHostCat, time: CGFloat,
                      coop: VisitCoopContext = VisitCoopContext(),
                      onGreet: (CatProfile) -> Void) {
        // 你不在时收到的信：回来一打字就提醒；开会时（可能在共享屏幕）不冒，信的内容别给别人看到
        if home.keyIdle < 0.4, busyReason?() == nil, let notice = mailbox.takeUnreadNotice() { onNotice?(notice) }
        var left: [Visitor] = []
        for index in visitors.indices {
            let events = stepVisitor(index, dt: dt, host: host, home: home, time: time, coop: coop)
            if events.contains(.greeted) { onGreet(visitors[index].profile) }
            for event in events {
                switch event {
                case .landed:
                    onVisitorLanded?(visitors[index].roam.pos, visitors[index].roam.surfaceID)
                case .releasedTrinket(let kind, let at, let vx):
                    onVisitorReleasedTrinket?(kind, at, vx)
                case .kickedFile(let angle, let dir):
                    coop.fileKick?.kicked(by: visitors[index].id.uuidString, angle: angle, dir: dir)
                case .kickTargetUnreachable:
                    coop.fileKick?.targetUnreachable(for: visitors[index].id.uuidString)
                default:
                    break
                }
            }
            if events.contains(.arrivedHome) { left.append(visitors[index]) }
        }
        for gone in left {
            // 跳出屏幕了：告诉对方，它那边的猫可以回家了（有回话一并带回去）
            coop.fileKick?.releaseClaim(for: gone.id.uuidString)
            onVisitorGone?(gone.id.uuidString)
            gone.link?.onClose = nil
            gone.link?.send(.bye(reply: gone.reply), thenClose: true)
            gone.bubble?.orderOut(nil)
            gone.noteOverlay?.dismiss()
            gone.window.orderOut(nil)
            if replyingToVisitorID == gone.id { replyingToVisitorID = nil }
        }
        visitors.removeAll { visitor in left.contains { $0.window === visitor.window } }
    }

    /// 推自家猫带回来的「回话」气泡（不管自家猫当前在漫游还是已经坐回键盘前）
    func stepHomeReply(dt: CGFloat, roam: RoamDirector, roamWindow: RoamWindow?, roamScreen: NSScreen,
                       homeRect: CGRect, homeScreen: NSScreen, scale: CGFloat, isPetVisible: Bool) {
        guard isPetVisible else {
            dismissHomeReply()
            return
        }
        guard var current = homeReply else { return }
        if !current.bubble.isHovered {
            current.age += Double(dt)
        }
        if current.age >= Self.homeReplyDuration {
            current.bubble.orderOut(nil)
            homeReply = nil
            return
        }
        let headPoint: CGPoint
        let bounds: CGRect
        let edgeAlpha: CGFloat
        if !roam.isHome && !roam.isAwayVisiting, let rw = roamWindow {
            let unit = scale * CatRenderer.walkerArtScale
            let headX = rw.frame.minX + (CatRenderer.walkerFeet.x + roam.facing * 12) * unit
            let headTopY = rw.frame.maxY - (roam.pose == .curl ? 92 : 34) * unit + 4
            headPoint = CGPoint(x: headX, y: headTopY)
            bounds = roamScreen.visibleFrame
            edgeAlpha = Self.edgeFadeAlpha(x: roam.pos.x, minX: bounds.minX, maxX: bounds.maxX, unit: unit)
        } else if roam.isHome {
            headPoint = CGPoint(x: homeRect.midX, y: homeRect.minY + homeRect.height * 0.86)
            bounds = homeScreen.visibleFrame
            edgeAlpha = 1
        } else {
            headPoint = CGPoint(x: homeRect.midX, y: homeRect.midY)
            bounds = homeScreen.visibleFrame
            edgeAlpha = 0
        }
        let timeAlpha = Self.timedBubbleAlpha(age: current.age, duration: Self.homeReplyDuration)
        current.bubble.place(aboveHead: headPoint, in: bounds, alpha: edgeAlpha * timeAlpha)
        homeReply = current
    }

    /// 现在要不要让自家猫去陪客人玩（每帧问一次）
    /// - Parameters:
    ///   - canPlay: 现在方便玩（没开会、agent 没在等你、没开番茄钟、没在踢文件、自家猫没出门）
    ///   - userBusy: 你正在打字：玩够最少的时间就回座位
    func updatePlaydate(now: CFTimeInterval, canPlay: Bool, userBusy: Bool) -> Bool {
        let hasGuest = visitors.contains { !$0.leaving && !$0.roam.isHome && !$0.isCourier && $0.leash == nil }
        return playdate.update(now: now, hasGuest: hasGuest, canPlay: canPlay, userBusy: userBusy)
    }

    /// 自家猫的玩伴：离它最近的那只客人猫（正要走的不算）
    func playmateForHost(near cat: CGPoint) -> RoamPlaymate? {
        let guests = visitors.filter { !$0.leaving && !$0.roam.isHome && !$0.isCourier && $0.leash == nil }
        guard let nearest = guests.min(by: { abs($0.roam.pos.x - cat.x) < abs($1.roam.pos.x - cat.x) }) else {
            return nil
        }
        let airborne = nearest.roam.pose == .air
        return RoamPlaymate(pos: nearest.roam.pos, surfaceID: airborne ? nil : nearest.roam.surfaceID,
                            speed: nearest.speed, homeAfter: true)
    }

    /// 推一只客人猫走一帧，交出这一帧的事件（打了招呼、跳出屏幕了）
    private func stepVisitor(_ index: Int, dt: CGFloat, host: RoamWorld, home: VisitHostCat,
                             time: CGFloat, coop: VisitCoopContext) -> [RoamEvent] {
        var current = visitors[index]
        let before = current.roam.pos
        let unit = host.scale
        let floor = host.floor
        let seatX = current.edge == .left ? floor.minX - 220 * unit : floor.maxX + 220 * unit
        if current.greetSpot == nil && !current.isCourier {
            // 好几只一起来：一只挨一只排开，不叠在一起
            let queue = visitors.prefix(index).filter { $0.edge == current.edge }.count
            current.greetSpot = VisitGreeting.spot(host: host, hostCat: home.cat, from: current.edge, queue: queue)
        }
        let now = CACurrentMediaTime()
        // 拴着的、或者主人正在给它写回话时不催着离开
        if now - current.arrived > Self.maxStay, current.leash == nil, replyingToVisitorID != current.id {
            current.leaving = true
        }
        // 被揍、吃鱼、拴着：漫游先停，画面由互动接管
        let look = stepActions(&current, host: host, now: now, time: time)
        let finishingKick = current.roam.pose == .kick
        if current.leaving && !finishingKick {
            coop.fileKick?.releaseClaim(for: current.id.uuidString)
        }
        updateVisitorPetting(&current, dt: dt, enabled: coop.petEnabled && !current.isCourier && look == nil)

        var world = host
        world.seat = CGPoint(x: seatX, y: floor.y)
        world.homeRect = CGRect(x: seatX, y: floor.y, width: 1, height: 1)
        world.keyIdle = 1000
        world.userActive = false
        world.mustStayHome = current.leaving && !finishingKick
        world.wanderAllowed = true
        world.needsAttention = false
        world.returnAfterTask = false
        world.visitExit = nil
        world.knockAllowed = !current.leaving && !current.isCourier && current.leash == nil && look == nil && host.knockAllowed
        world.snowySurfaces = host.snowySurfaces
        world.greetSpot = current.isCourier ? nil : current.greetSpot
        world.signTarget = nil
        world.focusSpot = nil
        world.kickTarget = nil
        world.playmate = nil
        world.holdStill = false

        var visitorSignLines: [String] = []
        if current.isCourier && !current.leaving {
            // 送信：带话占满屏幕时到屏幕底边正中坐下（信纸铺满屏幕，猫坐在信纸前）；否则去你最前面那扇窗口顶上举牌
            world.signTarget = CatSettings.shared.visitNoteFullScreen
                ? RoamSignTarget(surfaceID: floor.id, x: floor.minX + floor.width / 2) : home.letterSpot
        } else if !current.leaving && current.leash == nil && look == nil {
            if coop.canKickOnHomeScreen,
               let target = coop.fileKick?.kickTarget(for: current.id.uuidString, surfaces: coop.surfaces,
                                                      floor: coop.floor, scale: unit, from: current.roam.pos) {
                world.kickTarget = target
            } else if let sign = coop.signTarget {
                world.signTarget = Self.companionSpot(beside: sign, in: host, index: index, spacing: 96 * unit)
                visitorSignLines = coop.isFocusSign
                    ? ["一起休息一下～", "\(current.profile.displayName) 也提醒你"]
                    : ["快去看看！", "\(current.profile.displayName) 一起催你"]
            } else if let focus = coop.focusSpot {
                world.focusSpot = Self.companionSpot(beside: focus, in: host, index: index, spacing: 82 * unit)
            } else if current.petHappyTimer > 0.3 && current.roam.pose != .curl {
                world.holdStill = true
            } else {
                world.playmate = home.playmate
            }
        }

        // 鼠标停在它身上：原地坐好等你点（不追着玩、不乱跑；被揍、拴着、送信、要走了的不管）
        if current.window.walkerView.isHovered && !current.leaving && !current.isCourier
            && current.leash == nil && look == nil {
            world.holdStill = true
            world.playmate = nil
        }
        let events = look == nil ? current.roam.update(dt: dt, world: world) : []
        current.speed = dt > 0 && look == nil ? (current.roam.pos.x - before.x) / dt : 0
        checkLetter(&current, keyIdle: home.keyIdle, now: now)
        updateNoteOverlay(&current)
        // 占满屏幕时信写在大信纸上，牌子上只写是谁的信；信纸收起了（点了回话）牌子上照常写全
        let courierSign = current.isCourier && current.roam.isHoldingSign
            ? (CatSettings.shared.visitNoteFullScreen && !current.noteOverlayClosed
                ? ["✉️ 「\(current.profile.displayName)」的信"]
                : VisitLetter.signLines(from: current.profile.displayName, text: current.letter ?? "")) : []
        let finalSign = courierSign.isEmpty ? visitorSignLines : courierSign
        let courierCarrying: Trinket? = current.isCourier && !current.roam.isHoldingSign ? .letter : nil
        let carriedTrinket = courierCarrying ?? current.roam.carriedTrinket.flatMap(Trinket.init(rawValue:))
        let tag = current.leash.map { " · 拴着 " + VisitorLeash.countdown($0.remaining(at: now)) } ?? ""
        let decor = VisitorDecor(
            signLines: finalSign,
            trinket: carriedTrinket,
            look: look,
            base: current.leash?.stake,
            tagSuffix: tag,
            clickable: !current.leaving,
            santaHat: coop.santaHat,
            pawSnow: current.pawSnow,
            kickTime: current.roam.kickPose?.t ?? 0,
            kickAngle: current.roam.kickPose?.angle ?? 0,
            petting: min(1, current.petHappyTimer / 0.6),
            musicBeat: (!current.roam.isNapping && look == nil && !current.isCourier) ? coop.musicBeat : nil,
            musicNotes: coop.musicNotes,
            headphones: coop.headphones
        )
        current.window.show(current.roam, as: current.profile, petScale: CatSettings.shared.scale, time: time,
                            decor: decor)
        updateVisitorBubble(&current, dt: dt, host: host, screenBounds: coop.screenBounds)
        visitors[index] = current
        return events
    }

    /// 悬停在客人猫头顶来回揉搓即可撸它（保持窗口完全点击穿透）
    private func updateVisitorPetting(_ current: inout Visitor, dt: CGFloat, enabled: Bool) {
        current.petHappyTimer = max(0, current.petHappyTimer - dt)
        guard enabled, !current.leaving, !current.roam.kicking,
              !current.roam.isHome, current.window.isVisible else {
            current.lastPetCursor = nil
            current.petStrokeAccum = 0
            return
        }
        let unit = CatSettings.shared.scale * CatRenderer.walkerArtScale
        let canvasHeadX = CatRenderer.walkerFeet.x + current.roam.facing * 16
        let canvasHeadY: CGFloat
        switch current.roam.pose {
        case .curl: canvasHeadY = 138
        case .sit, .sign: canvasHeadY = 100
        default: canvasHeadY = 108
        }
        let frame = current.window.frame
        let headCenter = CGPoint(x: frame.minX + canvasHeadX * unit, y: frame.maxY - canvasHeadY * unit)
        let mouse = NSEvent.mouseLocation
        guard hypot(mouse.x - headCenter.x, mouse.y - headCenter.y) <= 32 * unit else {
            current.lastPetCursor = nil
            current.petStrokeAccum = max(0, current.petStrokeAccum - 20 * dt)
            return
        }
        if let prev = current.lastPetCursor {
            let delta = hypot(mouse.x - prev.x, mouse.y - prev.y)
            if delta > 1.2 && delta < 80 {
                current.petStrokeAccum += delta
                if current.petStrokeAccum >= 22 {
                    current.petHappyTimer = 1.8
                    current.petStrokeAccum = 0
                }
            }
        }
        current.lastPetCursor = mouse
    }

    /// 并排站位：在目标旁边错开一个身位，不遮挡主猫
    private static func companionSpot(beside target: RoamSignTarget, in world: RoamWorld,
                                      index: Int, spacing: CGFloat) -> RoamSignTarget {
        let surface = world.surface(id: target.surfaceID) ?? world.floor
        let minX = surface.minX + 30 * world.scale
        let maxX = max(minX, surface.maxX - 30 * world.scale)
        let step = CGFloat(index / 2 + 1) * spacing
        let dir: CGFloat = index % 2 == 0 ? 1 : -1
        var x = target.x + dir * step
        if x < minX || x > maxX { x = target.x - dir * step }
        return RoamSignTarget(surfaceID: target.surfaceID, x: min(max(x, minX), maxX))
    }

    private func updateVisitorBubble(_ current: inout Visitor, dt: CGFloat, host: RoamWorld,
                                     screenBounds customScreenBounds: CGRect?) {
        guard let bubble = current.bubble else { return }
        if current.bubbleDismissed || current.roam.isHome {
            if bubble.isVisible { bubble.orderOut(nil) }
            return
        }
        if current.reply == nil && !bubble.isHovered && replyingToVisitorID != current.id {
            current.bubbleAge += Double(dt)
        }
        if current.reply == nil && current.bubbleAge >= Self.visitorBubbleDuration {
            current.bubbleDismissed = true
            bubble.orderOut(nil)
            return
        }
        let unit = CatSettings.shared.scale * CatRenderer.walkerArtScale
        let headX = current.window.frame.minX + (CatRenderer.walkerFeet.x + current.roam.facing * 12) * unit
        let tagTopCanvasY: CGFloat = (current.roam.pose == .curl ? 104 : 46) - 12
        let headTopY = current.window.frame.maxY - tagTopCanvasY * unit + 4
        let screenBounds = customScreenBounds
            ?? (current.window.screen ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: host.floor.minX, y: host.floor.y,
                      width: host.floor.width, height: max(400, host.screenTop - host.floor.y))
        let edgeAlpha = Self.edgeFadeAlpha(x: current.roam.pos.x, minX: host.floor.minX, maxX: host.floor.maxX, unit: unit)
        let timeAlpha: CGFloat = current.reply != nil
            ? 1
            : Self.timedBubbleAlpha(age: current.bubbleAge, duration: Self.visitorBubbleDuration)
        bubble.place(aboveHead: CGPoint(x: headX, y: headTopY), in: screenBounds, alpha: edgeAlpha * timeAlpha)
    }

    private static func edgeFadeAlpha(x: CGFloat, minX: CGFloat, maxX: CGFloat, unit: CGFloat) -> CGFloat {
        let margin = 40 * unit
        guard margin > 0 else { return 1 }
        let dist = min(x - minX, maxX - x)
        return min(1, max(0, (dist + margin) / (margin * 1.5)))
    }

    private static func timedBubbleAlpha(age: CFTimeInterval, duration: CFTimeInterval) -> CGFloat {
        let fadeIn = min(1, age / 0.25)
        let fadeOut = max(0, min(1, (duration - age) / 0.6))
        return CGFloat(fadeIn * fadeOut)
    }

    /// 送信的猫举着牌：你看到了（举起来几秒后你一打字、或者点了大信纸）就告诉对方；举太久没人看、或者你开会了，信收进信箱。
    /// 送完就回去。你正在给它写回话时打字不算看到（别打两个字它就走了，回话带不回去）；
    /// 但开会、举太久、对方断了照样收进信箱
    func checkLetter(_ visitor: inout Visitor, keyIdle: Double, now: CFTimeInterval) {
        guard visitor.isCourier, let letter = visitor.letter else { return }
        if visitor.roam.isHoldingSign, visitor.heldSince == nil { visitor.heldSince = now }
        let held = visitor.heldSince.map { now - $0 } ?? 0
        let typedAfterSign = held > Self.letterGrace && keyIdle < 0.4 && replyingToVisitorID != visitor.id
        let seen = typedAfterSign || visitor.noteAcknowledged
        let giveUp = held > Self.letterMaxHold || busyReason?() != nil || visitor.leaving
        guard seen || giveUp else { return }
        visitor.delivered = true
        visitor.leaving = true
        mailbox.receive(from: visitor.profile.displayName, text: letter, at: Date(), read: seen)
        if seen { visitor.link?.send(.read) }
    }

    /// 带话占满屏幕：送信的猫坐下举牌那一刻铺开大信纸；送完、要走了、你点了「回话」就收起来
    private func updateNoteOverlay(_ current: inout Visitor) {
        let showing = current.isCourier && !current.leaving && current.roam.isHoldingSign
            && CatSettings.shared.visitNoteFullScreen && !current.noteOverlayClosed
        if showing, current.noteOverlay == nil {
            let overlay = VisitNoteOverlay(sender: current.profile.displayName, text: current.letter ?? "",
                                           canReply: current.reply == nil)
            let visitorID = current.id
            overlay.onAcknowledge = { [weak self] in self?.acknowledgeNote(visitorID: visitorID) }
            overlay.onReply = { [weak self] in self?.replyFromNote(visitorID: visitorID) }
            let pos = current.roam.pos
            let screen = NSScreen.screens.first { $0.frame.contains(pos) } ?? current.window.screen ?? NSScreen.main
            if let screen { overlay.present(on: screen) }
            // 猫坐在信纸前面
            current.window.orderFrontRegardless()
            current.noteOverlay = overlay
        } else if !showing, let overlay = current.noteOverlay {
            overlay.dismiss()
            current.noteOverlay = nil
        }
    }

    /// 点了大信纸（「知道了」或者随便点哪）：算你看到了，下一帧告诉对方、猫回家
    private func acknowledgeNote(visitorID: UUID) {
        guard let index = visitors.firstIndex(where: { $0.id == visitorID }) else { return }
        visitors[index].noteAcknowledged = true
    }

    /// 大信纸上点了「回话」：先把信纸收起来（别挡着写回话的框），再打开写回话
    private func replyFromNote(visitorID: UUID) {
        guard let index = visitors.firstIndex(where: { $0.id == visitorID }) else { return }
        visitors[index].noteOverlayClosed = true
        visitors[index].noteOverlay?.dismiss()
        visitors[index].noteOverlay = nil
        requestReply(visitorID: visitorID)
    }
}
