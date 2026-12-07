import AppKit
import QuartzCore

// MARK: - Claw: Grabber

/// 机械飞爪：把同事的猫抓过来揍一顿。
/// - 对方认得飞爪（局域网登记里写着 claw=1，或公网好友同步里 claw 为真）：连过去发 grab，对方那边飞爪把它家猫拎出屏幕顶后回 grabbed，
///   这边飞爪拎着本尊回来、松爪、自家猫冲上去打一架；之后按普通客人走（fought / bye 照发，打完放它回去）
/// - 对方是旧版本、或者连不上对方的电脑：照着小本本里记下的样子（没见过就按名字挑一只）画个分身抓回来揍，对方那边不受影响
extension VisitCompanion {
    /// 菜单里为什么不能对这位同事放飞爪（nil = 能放）
    func clawBlocker(for peer: VisitNetwork.Peer) -> String? {
        if peer.door == .antisocial { return "对方不合群" }
        if clawGrab != nil { return "飞爪还在外面" }
        if isOut { return "自家猫出门了" }
        if fight != nil { return "正在打架" }
        if arenaBout != nil { return "正在八角笼里打" }
        if arenaChallenge != nil { return "战书还在路上" }
        if MyStamina.shared.isTired { return "你家猫累趴了 ⚡\(MyStamina.shared.value)" }
        if visitors.count + pendingGuests.count >= Self.maxGuests { return "客人太多了" }
        if busyReason?() != nil { return "现在不方便" }
        return nil
    }

    /// 放飞爪去抓这位同事的猫
    func grab(_ peer: VisitNetwork.Peer) {
        guard CatSettings.shared.visits, !CatSettings.shared.visitDoorMode.staysHome,
              clawBlocker(for: peer) == nil else { return }
        var plan = ClawGrabPlan(peerID: peer.id, peerName: peer.name, since: CACurrentMediaTime())
        plan.relayed = peer.cloudUserID != nil
        if peer.clawAware {
            let link = network.connect(to: peer)
            clawLink = link
            link.onMessage = { [weak self] message in self?.handleClawReply(message) }
            link.onClose = { [weak self, weak link] in self?.clawLinkClosed(didConnect: link?.didConnect ?? false) }
            link.send(.grab(profile: .mine, from: network.myID))
        } else {
            plan.prey = standIn(named: peer.name)
            plan.standIn = .oldVersion
        }
        clawGrab = plan
        onNotice?("🦾 机械飞爪出发！去「\(peer.name)」家抓猫…")
    }

    /// 演示（`--claw-demo`）：不走网络，抓一只「阿橘」回来揍
    func demoClaw() {
        guard clawGrab == nil, visitors.count < Self.maxGuests else { return }
        var plan = ClawGrabPlan(peerID: "demo", peerName: "阿橘", since: CACurrentMediaTime())
        let pet = PetLibrary.shared.pet(id: "orange-tabby")
        plan.prey = CatProfile(name: "阿橘", breed: pet?.name ?? "大橘",
                               coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                               eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id,
                               accessory: CatAccessory.scarf.rawValue, petSpec: pet)
        plan.standIn = .demo
        clawGrab = plan
        onNotice?("🦾 机械飞爪出发！去「阿橘」家抓猫…")
    }

    /// 分身长什么样：来过的照记下的画；没见过的按名字固定挑一只内置猫（同一个名字每次都一样）
    func standIn(named name: String) -> CatProfile {
        if var known = lookbook.look(of: name) ?? notebook.look(of: name) {
            known.injuries = nil
            return known
        }
        let pets = PetLibrary.builtIns
        guard !pets.isEmpty else {
            let coats = CatCoatTheme.allCases
            let coat = coats[VisitLookbook.stableIndex(for: name, count: coats.count)]
            return CatProfile(name: name, breed: coat.breedName, coat: coat.rawValue,
                              eye: EyeColorTheme.warmAmber.rawValue, petID: nil, accessory: CatAccessory.none.rawValue)
        }
        let pet = pets[VisitLookbook.stableIndex(for: name, count: pets.count)]
        return CatProfile(name: name, breed: pet.name, coat: pet.style.baseCoat.rawValue,
                          eye: EyeColorTheme.warmAmber.rawValue, petID: pet.id,
                          accessory: CatAccessory.none.rawValue, petSpec: pet)
    }

    private func handleClawReply(_ message: VisitMessage) {
        guard var plan = clawGrab, plan.prey == nil, !plan.missed else { return }
        switch message {
        case .grabbed(let profile, let version):
            plan.prey = profile
            plan.version = version ?? 1
        case .busy(let reason):
            plan.missed = true
            plan.missReason = reason
            dropClawLink()
        default:
            return
        }
        clawGrab = plan
    }

    /// 去抓本尊的那条连接断了（送货前）：没连上过就是被防火墙挡了，抓个分身；连上过就是本尊挣脱了
    private func clawLinkClosed(didConnect: Bool) {
        clawLink = nil
        guard var plan = clawGrab, plan.stage == .launching || plan.stage == .fishing, !plan.missed,
              plan.standIn == nil else { return }
        if plan.prey == nil && !didConnect {
            plan.prey = standIn(named: plan.peerName)
            plan.standIn = .unreachable
        } else {
            plan.prey = nil
            plan.missed = true
            plan.escaped = true
        }
        clawGrab = plan
    }

    private func dropClawLink() {
        clawLink?.onMessage = nil
        clawLink?.onClose = nil
        clawLink?.close()
        clawLink = nil
    }

    /// 飞爪不抓了（关了串门、小猫藏起来了）：收起来，挂着的猫放下
    func cancelClaw() {
        if let id = clawGrab?.visitorID, let index = visitors.firstIndex(where: { $0.id == id }) {
            visitors[index].roam.dropFromClaw()
        }
        dropClawLink()
        clawGrab = nil
        clawRig = nil
        clawWindow?.orderOut(nil)
    }

    /// 每帧推着飞爪走（抓的一方）
    func stepClaw(now: CFTimeInterval, scene: ClawScene) {
        guard var plan = clawGrab else {
            if clawWindow?.isVisible == true { clawWindow?.orderOut(nil) }
            return
        }
        switch plan.stage {
        case .launching:
            let rig = clawRig ?? ClawRig(mission: .launch, start: now, top: scene.top, target: scene.launchSpot,
                                         offscreen: scene.offscreen)
            clawRig = rig
            showClaw(rig.frame(at: now), scene: scene)
            if rig.isDone(at: now) {
                plan.stage = .fishing
                plan.since = now
                clawRig = nil
                clawWindow?.orderOut(nil)
            }
        case .fishing:
            plan = stepFishing(plan, now: now, scene: scene)
        case .delivering:
            stepDelivering(plan, now: now, scene: scene)
        case .missing:
            break
        }
        if plan.stage == .delivering || plan.stage == .missing {
            guard let rig = clawRig else {
                clawGrab = nil
                return
            }
            showClaw(rig.frame(at: now), scene: scene)
            if rig.isDone(at: now) {
                clawGrab = nil
                clawRig = nil
                clawWindow?.orderOut(nil)
                return
            }
        }
        clawGrab = plan
    }

    /// 飞出去了：等对方拎起猫（或者回绝）；拿到猫、扑空、连不上都在这儿转到下一段
    private func stepFishing(_ plan: ClawGrabPlan, now: CFTimeInterval, scene: ClawScene) -> ClawGrabPlan {
        var plan = plan
        let waited = now - plan.since
        if plan.missed {
            plan.stage = .missing
            clawRig = ClawRig(mission: .miss, start: now, top: scene.top, target: scene.launchSpot,
                              offscreen: scene.offscreen)
            onNotice?(missNotice(for: plan))
        } else if let prey = plan.prey {
            if waited >= ClawGrabPlan.minFishing { plan = startDelivery(plan, prey: prey, now: now, scene: scene) }
        } else if clawLink?.didConnect != true, waited > ClawGrabPlan.connectTimeout {
            // 局域网里握手是毫秒级的：这么久还没连上，多半是防火墙把包丢了（连接一直挂着），抓个分身
            plan.prey = standIn(named: plan.peerName)
            plan.standIn = .unreachable
            dropClawLink()
        } else if waited > plan.fishPatience {
            // 连上了，对方一直没回音：扑空
            plan.missed = true
            dropClawLink()
        }
        return plan
    }

    /// 拎着猫往下飞：松爪之前猫挂在爪子上，松爪那一刻掉下去，自家猫冲上去打
    private func stepDelivering(_ plan: ClawGrabPlan, now: CFTimeInterval, scene: ClawScene) {
        guard let rig = clawRig, let id = plan.visitorID,
              let index = visitors.firstIndex(where: { $0.id == id }) else { return }
        let frame = rig.frame(at: now)
        if frame.holding {
            let feet = ClawRig.feet(hangingFrom: frame.tip, facing: visitors[index].roam.facing, unit: scene.unit)
            visitors[index].roam.hang(at: feet)
        } else if visitors[index].roam.isCarried {
            visitors[index].roam.dropFromClaw()
            // 对方半路断了（已经在往外走）：不追
            guard !visitors[index].leaving else { return }
            if fight != nil || fightRequest != nil {
                // 飞爪在外面这几秒，自家猫和别的客人打起来了：抓来的这只趁乱溜走
                visitors[index].leaving = true
                onNotice?("🦾 你家猫正忙着打架，「\(visitors[index].profile.displayName)」趁乱溜了")
            } else {
                requestFight(visitorID: id)
            }
        }
    }

    /// 拎着猫飞回来：猫先进门（挂在爪子上），本尊的连接转交给主人家这一侧
    private func startDelivery(_ plan: ClawGrabPlan, prey: CatProfile, now: CFTimeInterval,
                               scene: ClawScene) -> ClawGrabPlan {
        var plan = plan
        let link = plan.standIn == nil ? clawLink : nil
        if let link {
            clawLink = nil
            adoptAsHost(link)
        }
        // 分身没真来过：不记进小本本的来访和 lookbook
        let id = admit(prey, link: link, version: plan.version, recordVisit: plan.standIn == nil)
        let rig = ClawRig(mission: .deliver, start: now, top: scene.top, target: scene.dropSpot,
                          offscreen: scene.offscreen)
        if let index = visitors.firstIndex(where: { $0.id == id }) {
            visitors[index].clawed = true
            let feet = ClawRig.feet(hangingFrom: rig.frame(at: now).tip, facing: visitors[index].roam.facing,
                                    unit: scene.unit)
            visitors[index].roam.hang(at: feet)
        }
        plan.stage = .delivering
        plan.since = now
        plan.visitorID = id
        clawRig = rig
        let name = prey.displayName
        switch plan.standIn {
        case nil, .demo: onNotice?("🦾 飞爪把「\(name)」抓来了，揍它！")
        case .oldVersion: onNotice?("🦾 「\(plan.peerName)」的版本太旧，飞爪抓来的是它的分身（本尊还在它家）")
        case .unreachable: onNotice?("🦾 连不上「\(plan.peerName)」的电脑，飞爪抓来的是它的分身")
        }
        return plan
    }

    private func missNotice(for plan: ClawGrabPlan) -> String {
        if plan.escaped { return "🦾 「\(plan.peerName)」挣脱飞爪跑掉了" }
        if let reason = plan.missReason {
            return "🦾 飞爪扑空了：" + VisitBusyReason.notice(reason, host: plan.peerName)
        }
        return "🦾 飞爪扑空了：「\(plan.peerName)」那边没反应"
    }

    private func showClaw(_ frame: ClawRig.Frame, scene: ClawScene) {
        let window = clawWindow ?? ClawWindow()
        clawWindow = window
        window.show(frame, unit: scene.unit, time: scene.time)
    }
}

// MARK: - Claw: Being Grabbed

extension VisitCompanion {
    /// 同事放飞爪来抓自家猫：抓得走就把这条连接接过来当这趟「串门」用（自家猫当客人），等 AppDelegate 演完拎猫
    func beingGrabbed(by profile: CatProfile, from peerID: String?, link: VisitLink) {
        let name = profile.displayName
        if let reason = snatchRefusal() {
            link.send(.busy(reason: reason.rawValue), thenClose: true)
            // 开会（可能在共享屏幕）、藏起来、关了串门时不冒气泡
            if ![.meeting, .hidden, .off].contains(reason) {
                onNotice?("🦾 「\(name)」放飞爪来抓你家猫，扑了个空")
            }
            return
        }
        let key = ObjectIdentifier(link)
        incoming[key] = nil
        awaitingKnock[key] = nil
        pendingGuests[key] = nil
        var current = Trip(state: .snatched, link: link, hostName: name, hostID: peerID ?? name,
                           since: CACurrentMediaTime())
        current.grabbed = true
        trip = current
        link.onMessage = { [weak self] message in self?.handleAsGuest(message) }
        link.onClose = { [weak self] in self?.tripEnded(notice: nil) }
        lookbook.remember(profile, as: name, at: Date())
        lookbook.save()
        onNotice?("🦾 一只机械飞爪从天而降，要把你家猫抓去「\(name)」家！")
    }

    /// 抓不走的原因（nil = 抓得走）
    private func snatchRefusal() -> VisitBusyReason? {
        guard CatSettings.shared.visits else { return .off }
        if CatSettings.shared.visitDoorMode == .antisocial { return .closed }
        if let busy = busyReason?() { return busy }
        // 正在打架、正冲过去打、刚抓来一只还没打完：走不开
        // 在八角笼里打、战书还在路上：也走不开
        if trip != nil || clawGrab != nil || fight != nil || fightRequest != nil || visitors.contains(where: \.clawed)
            || arenaBout != nil || arenaChallenge != nil {
            return .away
        }
        return snatchBlocker?()
    }

    /// 自家猫被飞爪拎出屏幕顶了：算去对方家了（回来时从 edge 那条边走回来），告诉对方可以放下来了
    func snatchLifted(edge: RoamEdge) {
        guard var current = trip, current.state == .snatched else { return }
        current.state = .away
        current.since = CACurrentMediaTime()
        trip = current
        exitEdge = edge
        current.link.send(.grabbed(profile: .mine, version: VisitService.protocolVersion))
    }
}
