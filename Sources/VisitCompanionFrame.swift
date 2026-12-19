import AppKit
import QuartzCore

// MARK: - Per Frame

extension VisitCompanion {
    /// 每帧：超时检查
    /// 出门这一趟各个阶段等太久了：算了
    private func checkTripTimeout(_ current: Trip, now: CFTimeInterval) {
        let waited = now - current.since
        switch current.state {
        case .knocking where waited > (current.answering ? Self.answerTimeout : Self.knockTimeout) + (current.link.usesRelay ? 16 : 0):
            if !current.link.didConnect {
                tripEnded(notice: Self.unreachableNotice(host: current.hostName))
            } else {
                tripEnded(notice: current.answering ? VisitBusyReason.noAnswer.notice(host: current.hostName)
                                                    : "「\(current.hostName)」没开门，下次再去")
            }
        case .going where waited > Self.goingTimeout:
            recall()
        // 被拴住了：拴到点再多等 90 秒（松开后还要跑出对方的屏幕）
        case .away where now > max(current.since + Self.awayTimeout, (current.leashedUntil ?? 0) + 90):
            recall(force: true)
        // 飞爪拎到一半没了下文（每帧的循环停了）：不拎了，告诉对方
        case .snatched where waited > ClawRig.descend + ClawRig.grip + ClawRig.lift + 6:
            recall(force: true)
        default:
            break
        }
    }

    func tick(now: CFTimeInterval) {
        // 身上的伤到点好了
        if MyInjuries.shared.state.healIfDue(at: Date()) { onNotice?("🩹 伤好了，绷带拆掉啦") }
        if let current = trip { checkTripTimeout(current, now: now) }
        // 有猫在敲门，一直没点开不开：告诉对方没人应门
        if let request = knockRequest, now - request.guest.since > Self.answerWindow {
            answerKnock(open: false, reason: .noAnswer)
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
                      onGreet: (CatProfile, String?) -> Void) {
        // 打架：凑近了掷一掷打不打、点了「打一架」就开打；打着的推下一幕
        updateFight(host: host, home: home, now: CACurrentMediaTime())
        var left: [Visitor] = []
        for index in visitors.indices {
            let events = stepVisitor(index, dt: dt, host: host, home: home, time: time, coop: coop)
            // 飞爪抓来的不算来串门，不冒「来串门啦」
            if events.contains(.greeted) && !visitors[index].clawed {
                onGreet(visitors[index].profile, visitors[index].letter)
            }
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
            gone.urgentOverlay?.dismiss()
            gone.window.orderOut(nil)
            if replyingToVisitorID == gone.id { replyingToVisitorID = nil }
            if playdatePartnerID == gone.id { playdatePartnerID = nil }
        }
        visitors.removeAll { visitor in left.contains { $0.window === visitor.window } }
        // 客人都走了：「这次来掷没掷过打不打」的记录清掉
        if visitors.isEmpty { fightRolled.removeAll() }
    }

    /// 推自家猫带回来的「回话」气泡和「串门小纸条」（不管自家猫当前在漫游还是已经坐回键盘前）
    func stepHomeReply(dt: CGFloat, roam: RoamDirector, roamWindow: RoamWindow?, roamScreen: NSScreen,
                       homeRect: CGRect, homeScreen: NSScreen, scale: CGFloat, isPetVisible: Bool) {
        guard isPetVisible else {
            dismissHomeReply()
            // 小纸条留着：小猫再出来时接着贴
            tripNote?.bubble.orderOut(nil)
            return
        }
        let seat = HomeBubbleAnchor(point: CGPoint(x: homeRect.midX, y: homeRect.minY + homeRect.height * 0.86),
                                    bounds: homeScreen.visibleFrame, edgeAlpha: 1)
        // 小纸条一贴就是几分钟：贴在桌面画布顶上，猫头顶冒的提示气泡（画布顶往下一截）留在它下面，不会被压住
        let noteSeat = HomeBubbleAnchor(point: CGPoint(x: homeRect.midX, y: homeRect.maxY + 2),
                                        bounds: homeScreen.visibleFrame, edgeAlpha: 1)
        let anchor: HomeBubbleAnchor
        if !roam.isHome && !roam.isAwayVisiting, let rw = roamWindow {
            let unit = scale * CatRenderer.walkerArtScale
            let headX = rw.frame.minX + (CatRenderer.walkerFeet.x + roam.facing * 12) * unit
            let headTopY = rw.frame.maxY - (roam.pose == .curl ? 92 : 34) * unit + 4
            let bounds = roamScreen.visibleFrame
            anchor = HomeBubbleAnchor(point: CGPoint(x: headX, y: headTopY), bounds: bounds,
                                      edgeAlpha: Self.edgeFadeAlpha(x: roam.pos.x, minX: bounds.minX,
                                                                    maxX: bounds.maxX, unit: unit))
        } else if roam.isHome {
            anchor = seat
        } else {
            anchor = HomeBubbleAnchor(point: CGPoint(x: homeRect.midX, y: homeRect.midY),
                                      bounds: homeScreen.visibleFrame, edgeAlpha: 0)
        }
        // 问你开不开门的气泡：猫在屏幕边上、出门了就摆在座位上，免得看不见
        let followsCat = anchor.edgeAlpha >= 0.95
        stepKnockRequest(dt: dt, anchor: followsCat ? anchor : seat, above: followsCat ? homeReply?.bubble : nil)
        stepArenaInvite(dt: dt, anchor: followsCat ? anchor : seat,
                        above: knockRequest?.bubble ?? (followsCat ? homeReply?.bubble : nil))
        stepTripNote(elapsed: dt, anchor: roam.isHome ? noteSeat : anchor, seat: noteSeat, catIsHome: roam.isHome,
                     yieldToReply: homeReply != nil || knockRequest != nil)
        guard var current = homeReply else { return }
        guard anchor.edgeAlpha >= 0.95 || roam.isHome || current.age > 0 else {
            if current.bubble.isVisible { current.bubble.orderOut(nil) }
            current.bubble.setOpenProgress(0)
            homeReply = current
            return
        }
        if current.age < Self.bubbleRevealTotal || !current.bubble.isHovered {
            current.age += Double(dt)
        }
        if current.age >= Self.homeReplyDuration {
            current.bubble.orderOut(nil)
            homeReply = nil
            return
        }
        let openProgress = CGFloat(min(1, max(0, (current.age - Self.bubbleClosedHold) / Self.bubbleOpenDuration)))
        current.bubble.setOpenProgress(openProgress)
        let timeAlpha = Self.timedBubbleAlpha(age: current.age, duration: Self.homeReplyDuration)
        current.bubble.place(aboveHead: anchor.point, in: anchor.bounds, alpha: anchor.edgeAlpha * timeAlpha)
        homeReply = current
    }

    /// 摆好问你开不开门的气泡；回话气泡也在猫头顶时叠在它上面
    private func stepKnockRequest(dt: CGFloat, anchor: HomeBubbleAnchor, above other: VisitBubbleWindow?) {
        guard var request = knockRequest else { return }
        request.age += Double(dt)
        let openProgress = CGFloat(min(1, max(0, (request.age - Self.bubbleClosedHold) / Self.bubbleOpenDuration)))
        request.bubble.setOpenProgress(openProgress)
        var point = anchor.point
        if let other, other.isVisible { point.y = max(point.y, other.frame.maxY + 4) }
        request.bubble.place(aboveHead: point, in: anchor.bounds, alpha: anchor.edgeAlpha)
        knockRequest = request
    }

    /// 推一只客人猫走一帧，交出这一帧的事件（打了招呼、跳出屏幕了）
    private func stepVisitor(_ index: Int, dt: CGFloat, host: RoamWorld, home: VisitHostCat,
                             time: CGFloat, coop: VisitCoopContext) -> [RoamEvent] {
        var current = visitors[index]
        let petID = current.profile.petSpec?.id ?? current.profile.petID
        current.roam.usesSiamesePivot = petID == SiamesePet.id
        current.roam.artMagnification = CatRenderer.desktopMagnification(for: petID)
        let artUnit = host.scale * current.roam.artMagnification
        let before = current.roam.pos
        let unit = host.scale
        let floor = host.floor
        let seatX = current.edge == .left ? floor.minX - 220 * unit : floor.maxX + 220 * unit
        if current.greetSpot == nil {
            let activeGreeting = visitors.prefix(index).filter {
                !$0.leaving && $0.leash == nil && !$0.roam.hasFinishedGreeting
            }
            let existingSpots = activeGreeting.compactMap(\.greetSpot)
            let queue = activeGreeting.filter { $0.edge == current.edge }.count
            current.greetSpot = VisitGreeting.spot(host: host, hostCat: home.cat, from: current.edge,
                                                   queue: queue, avoiding: existingSpots)
        }
        let now = CACurrentMediaTime()
        // 拴着的、或者主人正在给它写回话时不催着离开
        if now - current.arrived > Self.maxStay, current.leash == nil, replyingToVisitorID != current.id,
           fight?.visitorID != current.id {
            current.leaving = true
        }
        // 被揍、吃鱼、拴着：漫游先停，画面由互动接管
        // 打着架：姿势由打架接管（漫游、揍 / 喂这些都先停）
        let fightLook = fightLook(for: current, now: now)
        let look = fightLook ?? stepActions(&current, host: host, now: now, time: time)
        let finishingKick = current.roam.pose == .kick
        if current.leaving && !finishingKick {
            coop.fileKick?.releaseClaim(for: current.id.uuidString)
        }
        updateVisitorPetting(&current, dt: dt, enabled: coop.petEnabled && look == nil)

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
        world.knockAllowed = !current.leaving && current.leash == nil && look == nil && host.knockAllowed
        world.snowySurfaces = host.snowySurfaces
        world.greetSpot = current.greetSpot
        world.signTarget = nil
        world.focusSpot = nil
        world.kickTarget = nil
        world.playmate = nil
        world.holdStill = false

        var visitorSignLines: [String] = []
        if !current.leaving && current.leash == nil && look == nil {
            let coopSlot = visitors.prefix(index).filter {
                !$0.leaving && $0.leash == nil && !$0.roam.isHome
            }.count
            let leashedSpots = visitors.compactMap { visitor -> RoamSignTarget? in
                guard !visitor.leaving, !visitor.roam.isHome, let leash = visitor.leash else { return nil }
                return RoamSignTarget(surfaceID: leash.surfaceID, x: leash.stake.x)
            }
            if coop.canKickOnHomeScreen,
               let target = coop.fileKick?.kickTarget(for: current.id.uuidString, surfaces: coop.surfaces,
                                                      floor: coop.floor, scale: unit, from: current.roam.pos) {
                world.kickTarget = target
            } else if let sign = coop.signTarget {
                world.signTarget = VisitCoopSpot.spot(beside: sign, in: host, slot: coopSlot, avoiding: leashedSpots)
                visitorSignLines = coop.isFocusSign
                    ? ["一起休息一下～", "\(current.profile.displayName) 也提醒你"]
                    : ["快去看看！", "\(current.profile.displayName) 一起催你"]
            } else if let focus = coop.focusSpot {
                world.focusSpot = VisitCoopSpot.spot(beside: focus, in: host, slot: coopSlot, avoiding: leashedSpots)
            } else if current.petHappyTimer > 0.3 && current.roam.pose != .curl {
                world.holdStill = true
            } else if current.id == playdatePartnerID
                && (current.roam.hasFinishedGreeting || fightRequest?.id == current.id) {
                world.playmate = home.playmate
            }
        }

        // 鼠标停在它身上：原地坐好等你点（不追着玩、不乱跑；被揍、拴着、要走了的不管）
        if current.window.walkerView.isHovered && !current.leaving
            && current.leash == nil && look == nil {
            world.holdStill = true
            world.playmate = nil
        }
        if let pack = current.window.walkerView.visitPack {
            current.roam.allowsTricks = RoamDirector.Trick.allCases.allSatisfy { pack.count(String(describing: $0)) > 0 }
        }
        let events = look == nil ? current.roam.update(dt: dt, world: world) : []
        current.speed = dt > 0 && look == nil ? (current.roam.pos.x - before.x) / dt : 0
        if events.contains(.greeted) || look != nil || current.reply != nil {
            current.bubbleRevealed = true
        }
        let anchorX = look.map { (current.leash?.stake.x ?? current.roam.pos.x) + $0.offset.x * artUnit } ?? current.roam.pos.x
        let edgeAlpha = Self.edgeFadeAlpha(x: anchorX, minX: host.floor.minX, maxX: host.floor.maxX, unit: artUnit)
        if !current.bubbleRevealed && current.letter != nil && !current.bubbleDismissed && !current.overlayClosed {
            if edgeAlpha >= 0.6 {
                current.onScreenAge += Double(dt)
                if current.onScreenAge >= Self.bubbleRevealFallback {
                    current.bubbleRevealed = true
                }
            }
        }
        let typingAck = current.bubbleAge >= 1.5 && home.keyIdle < 0.4 && replyingToVisitorID != current.id
        if current.letter != nil && !current.readAckSent && !current.bubbleDismissed && !current.overlayClosed
            && current.bubbleRevealed
            && (current.bubble?.isHovered == true || typingAck) {
            current.readAckSent = true
            current.link?.send(.read)
            if typingAck && current.noteStyle == .fullScreen {
                current.overlayClosed = true
                current.bubbleDismissed = true
                current.noteOverlay?.dismiss()
                current.noteOverlay = nil
            }
        }
        let mouthLetter: Trinket? = (current.reply != nil
            || (current.letter != nil && !current.bubbleDismissed && !current.overlayClosed
                && (!current.bubbleRevealed || current.bubbleAge < 0.05)))
            ? .letter : nil
        let carriedTrinket = mouthLetter ?? current.roam.carriedTrinket.flatMap(Trinket.init(rawValue:))
        let tag = current.leash.map { " · 拴着 " + VisitorLeash.countdown($0.remaining(at: now)) } ?? ""
        let decor = VisitorDecor(
            signLines: visitorSignLines,
            trinket: carriedTrinket,
            look: look,
            base: fightLook != nil ? fight?.guestFeet : current.leash?.stake,
            tagSuffix: tag,
            clickable: !current.leaving && fightLook == nil && !current.roam.isCarried,
            santaHat: coop.santaHat || (current.profile.siameseSanta == true && VectorCatSkin.supports(ArenaLibrary.pet(current.profile))),
            pawSnow: current.pawSnow,
            kickTime: current.roam.kickPose?.t ?? 0,
            kickAngle: current.roam.kickPose?.angle ?? 0,
            petting: min(1, current.petHappyTimer / 0.6),
            musicBeat: (!current.roam.isNapping && look == nil) ? coop.musicBeat : nil,
            musicNotes: coop.musicNotes,
            headphones: coop.headphones,
            injuries: current.injuries
        )
        current.window.show(current.roam, as: current.profile, petScale: CatSettings.shared.scale * current.roam.artMagnification, time: time,
                            decor: decor)
        updateVisitorBubble(&current, dt: dt, host: host, look: look, edgeAlpha: edgeAlpha, screenBounds: coop.screenBounds)
        updateVisitorOverlay(&current, dt: dt)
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
        let unit = CatSettings.shared.scale * CatRenderer.walkerArtScale * current.roam.artMagnification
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

    private func updateVisitorBubble(_ current: inout Visitor, dt: CGFloat, host: RoamWorld,
                                     look: VisitorLook?, edgeAlpha: CGFloat, screenBounds customScreenBounds: CGRect?) {
        guard let bubble = current.bubble else { return }
        if current.bubbleDismissed || current.roam.isHome {
            if bubble.isVisible { bubble.orderOut(nil) }
            return
        }
        if current.reply == nil && !current.bubbleRevealed {
            if bubble.isVisible { bubble.orderOut(nil) }
            bubble.setOpenProgress(0)
            return
        }
        let unit = CatSettings.shared.scale * CatRenderer.walkerArtScale * current.roam.artMagnification
        if current.reply == nil && (current.bubbleAge < Self.bubbleRevealTotal
            || (!bubble.isHovered && replyingToVisitorID != current.id)) {
            current.bubbleAge += Double(dt)
        }
        if current.reply == nil && current.bubbleAge >= Self.visitorBubbleDuration {
            current.bubbleDismissed = true
            bubble.orderOut(nil)
            return
        }
        if current.reply == nil {
            let openProgress = CGFloat(min(1, max(0, (current.bubbleAge - Self.bubbleClosedHold) / Self.bubbleOpenDuration)))
            bubble.setOpenProgress(openProgress)
        }
        let renderedPose = look?.pose ?? current.roam.pose
        let renderedFacing = look?.facing ?? current.roam.facing
        let headX = current.window.frame.minX + (CatRenderer.walkerFeet.x + renderedFacing * 12) * unit
        let tagTopCanvasY: CGFloat = (renderedPose == .curl ? 104 : 46) - 12
        let headTopY = current.window.frame.maxY - tagTopCanvasY * unit + 4
        let screenBounds = customScreenBounds
            ?? (current.window.screen ?? NSScreen.main)?.visibleFrame
            ?? CGRect(x: host.floor.minX, y: host.floor.y,
                      width: host.floor.width, height: max(400, host.screenTop - host.floor.y))
        let timeAlpha: CGFloat = current.reply != nil
            ? 1
            : Self.timedBubbleAlpha(age: current.bubbleAge, duration: Self.visitorBubbleDuration)
        bubble.place(aboveHead: CGPoint(x: headX, y: headTopY), in: screenBounds, alpha: edgeAlpha * timeAlpha)
    }

    /// 全屏大信纸 / 加急连弹气泡：等客人猫进屏打完招呼再弹出，超时或点「知道了 / 回话」后收起
    private func updateVisitorOverlay(_ current: inout Visitor, dt: CGFloat) {
        guard current.noteStyle != .envelope, let letter = current.letter else {
            if let overlay = current.noteOverlay { overlay.dismiss(); current.noteOverlay = nil }
            if let overlay = current.urgentOverlay { overlay.dismiss(); current.urgentOverlay = nil }
            return
        }
        let showing = current.bubbleRevealed && !current.overlayClosed && !current.leaving
            && current.reply == nil && busyReason?() == nil && !current.roam.isHome
        guard showing else {
            if let overlay = current.noteOverlay { overlay.dismiss(); current.noteOverlay = nil }
            if let overlay = current.urgentOverlay { overlay.dismiss(); current.urgentOverlay = nil }
            return
        }
        let visitorID = current.id
        let targetScreen = NSScreen.screens.first { $0.frame.contains(current.roam.pos) }
            ?? current.window.screen ?? NSScreen.main

        switch current.noteStyle {
        case .fullScreen:
            if let urgent = current.urgentOverlay { urgent.dismiss(); current.urgentOverlay = nil }
            if current.noteOverlay == nil, let screen = targetScreen {
                let overlay = VisitNoteOverlay(sender: current.profile.displayName, text: letter,
                                               canReply: current.reply == nil, image: current.letterImage)
                overlay.onAcknowledge = { [weak self] in self?.dismissNotePresentation(visitorID: visitorID) }
                overlay.onReply = { [weak self] in self?.replyFromOverlay(visitorID: visitorID) }
                if current.letterImage != nil {
                    overlay.onImageClick = { [weak self] in self?.showLetterImage(visitorID: visitorID) }
                }
                overlay.present(on: screen)
                current.window.orderFrontRegardless()
                current.noteOverlay = overlay
            }
        case .urgent:
            if let note = current.noteOverlay { note.dismiss(); current.noteOverlay = nil }
            if current.urgentOverlay == nil, let screen = targetScreen {
                let overlay = VisitUrgentOverlay(sender: current.profile.displayName, text: letter,
                                                 canReply: current.reply == nil)
                overlay.onAcknowledge = { [weak self] in self?.dismissNotePresentation(visitorID: visitorID) }
                overlay.onReply = { [weak self] in self?.replyFromOverlay(visitorID: visitorID) }
                overlay.present(on: screen)
                current.window.orderFrontRegardless()
                current.urgentOverlay = overlay
            }
            current.urgentOverlay?.step(age: current.bubbleAge)
        case .envelope:
            break
        }

        let paused = replyingToVisitorID == current.id || (current.urgentOverlay?.isControlHovered == true)
        if !paused {
            current.bubbleAge += Double(dt)
        }
        if current.bubbleAge >= Self.overlayMaxDuration {
            current.overlayClosed = true
            current.bubbleDismissed = true
            current.noteOverlay?.dismiss()
            current.noteOverlay = nil
            current.urgentOverlay?.dismiss()
            current.urgentOverlay = nil
        }
    }

    private static func edgeFadeAlpha(x: CGFloat, minX: CGFloat, maxX: CGFloat, unit: CGFloat) -> CGFloat {
        let margin = 40 * unit
        guard margin > 0 else { return 1 }
        let dist = min(x - minX, maxX - x)
        return min(1, max(0, (dist + margin) / (margin * 1.5)))
    }

    static func timedBubbleAlpha(age: CFTimeInterval, duration: CFTimeInterval) -> CGFloat {
        let fadeIn = min(1, age / 0.15)
        let fadeOut = max(0, min(1, (duration - age) / 0.6))
        return CGFloat(fadeIn * fadeOut)
    }
}
