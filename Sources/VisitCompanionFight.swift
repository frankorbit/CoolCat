import AppKit
import QuartzCore

// MARK: - Host: Fights

/// 主人家这边：自家猫和来串门的客人猫打一架。两只猫一起玩、凑到同一个面上离得很近时，每只客人猫每次来掷一次；
/// 菜单里点「打一架」就直接冲过去打。三幕：对峙（压低身子炸毛）→ 扭打（两只都裹进一团烟尘）→ 结果（输的落下伤）
extension VisitCompanion {
    /// 每帧：没在打就看看打不打得起来，在打就推下一幕
    func updateFight(host: RoamWorld, home: VisitHostCat, now: CFTimeInterval) {
        guard royalPresence.active(at: now) == nil, !hostIsFrightened(at: now) else { return }
        if fight != nil {
            advanceFight(host: host, now: now)
            return
        }
        if let request = fightRequest, now - request.since > VisitFight.requestTimeout {
            fightRequest = nil
            let name = visitors.first { $0.id == request.id }?.profile.displayName ?? "客人"
            onNotice?("🥊 没打起来，「\(name)」溜得太快了")
            // 飞爪抓来的没打成：也放它回去
            if let index = visitors.firstIndex(where: { $0.id == request.id && $0.clawed }) {
                visitors[index].leaving = true
            }
        }
        // 开会时（可能在共享屏幕）不打；自家猫得在这块屏幕上、站在地上
        guard busyReason?() == nil, let cat = home.cat else { return }
        // 在八角笼里打、或者战书还在路上：不再另外打一架
        guard arenaBout == nil, arenaChallenge == nil else { return }
        let range = VisitFight.range * host.scale, minGap = VisitFight.minGap * host.scale
        for index in visitors.indices {
            let visitor = visitors[index]
            let gap = abs(visitor.roam.pos.x - cat.pos.x)
            guard canFight(visitor), visitor.roam.surfaceID == cat.surfaceID, gap < range, gap > minGap else {
                continue
            }
            let requested = fightRequest?.id == visitor.id
            // 太累了（哪边都算）：凑在一起也打不起来；点了「打一架」的作罢，说一声（飞爪抓来的放它回去）
            if MyStamina.shared.isTired || Stamina.isTired(Stamina.of(visitor.profile)) {
                if requested {
                    fightRequest = nil
                    onNotice?(MyStamina.shared.isTired ? Self.tiredNotice
                        : "😮‍💨 「\(visitor.profile.displayName)」累趴了，打不动")
                    if visitor.clawed { visitors[index].leaving = true }
                }
                continue
            }
            if !requested {
                // 没点「打一架」：两只一起玩的时候才可能打起来，每次来只掷一次
                guard home.playmate != nil, !fightRolled.contains(visitor.id) else { continue }
                fightRolled.insert(visitor.id)
                guard Double.random(in: 0..<1) < VisitFight.chance else { continue }
            }
            startFight(with: index, hostFeet: cat.pos, now: now)
            return
        }
    }

    /// 能打的客人猫：在地上站着、没在走、没在送信、没被拴、没在挨揍吃鱼
    private func canFight(_ visitor: Visitor) -> Bool {
        let roam = visitor.roam
        return !visitor.leaving && visitor.leash == nil && visitor.reaction == nil
            && visitor.queued == nil && !roam.isHome && roam.surfaceID != nil && roam.clipEdge == nil
            && ![.air, .climb, .peek].contains(roam.pose)
    }

    private func startFight(with index: Int, hostFeet: CGPoint, now: CFTimeInterval) {
        let visitor = visitors[index]
        if activateRoyalPresence(.host, now: now)
            || activateRoyalPresence(.visitor(visitor.id), now: now) { return }
        fightRequest = nil
        fightRolled.insert(visitor.id)
        // 胜率按两边战斗力算；飞爪抓来的：自家猫有主场优势
        let chance = CombatPower.winChance(mine: MyCombatPower.shared.value, theirs: CombatPower.of(visitor.profile),
                                           homeEdge: visitor.clawed, myStamina: MyStamina.shared.value,
                                           theirStamina: Stamina.of(visitor.profile))
        let hostWins = forcedFightOutcome ?? (Double.random(in: 0..<1) < chance)
        fight = VisitFight(visitorID: visitor.id, start: now, hostWins: hostWins,
                           injuries: VisitFight.pickInjuries { Double.random(in: 0..<1) },
                           hostFeet: hostFeet, guestFeet: visitor.roam.pos)
        onNotice?("🥊 「\(visitor.profile.displayName)」和你家猫打起来了！")
    }

    /// 推到下一幕：进扭打时冒烟尘，进结果时收烟尘、落伤、告诉对方，演完放手
    private func advanceFight(host: RoamWorld, now: CFTimeInterval) {
        guard var current = fight else { return }
        // 客人猫没了（对方断了）、开会了（可能在共享屏幕）：架不打了，不算输赢
        guard let index = visitors.firstIndex(where: { $0.id == current.visitorID }),
              busyReason?() == nil || current.reached >= .aftermath else {
            endFight()
            return
        }
        let phase = current.phase(at: now)
        updateFightOverlay(current, unit: host.scale, visitor: visitors[index], now: now)
        guard phase > current.reached else { return }
        current.reached = phase
        fight = current
        switch phase {
        case .faceOff, .brawl:
            break
        case .aftermath:
            settleFight(current, visitorIndex: index)
        case .over:
            // 客人猫打输了：哭着跑回家；打赢了接着玩
            // 飞爪抓来的：打完不管输赢都放它回去
            if current.hostWins || visitors[index].clawed { visitors[index].leaving = true }
            endFight()
        }
    }

    /// 结果：输的落下伤、两边冒气泡、告诉客人那边（够新的话）
    private func settleFight(_ fight: VisitFight, visitorIndex index: Int) {
        let name = visitors[index].profile.displayName
        let hurt = FightInjury.describe(fight.injuries)
        notebook.fought(won: fight.hostWins, guest: name)
        // 真的同事的猫才算战斗力（演示猫、飞爪抓来的分身没有对手，不涨不跌）
        let power = visitors[index].link == nil ? "" : Self.powerChange(
            MyCombatPower.shared.record(.casual, won: fight.hostWins),
            stamina: MyStamina.shared.spend(.casual, won: fight.hostWins))
        // 登记里的战斗力跟着变（同事菜单里的胜率）
        if !power.isEmpty { network.refreshAdvertisement() }
        if fight.hostWins {
            visitors[index].injuries.formUnion(fight.injuries)
            onNotice?("🏆 你家猫打赢了！「\(name)」\(hurt)\(power)")
        } else {
            MyInjuries.shared.state.add(fight.injuries, at: Date())
            onNotice?("🤕 你家猫打输了：\(hurt)\(power)")
        }
        guard visitors[index].version >= VisitService.fightsSince else { return }
        visitors[index].link?.send(.fought(won: !fight.hostWins,
                                           injuries: fight.hostWins ? fight.injuries.map(\.rawValue) : nil))
    }

    /// 收摊：烟尘收起来，「打一架」的请求也作废
    func endFight() {
        fight = nil
        fightRequest = nil
        fightCloud?.orderOut(nil)
        fightCloud = nil
    }

    // MARK: Looks

    /// 客人猫打架这一下画成什么样（nil = 没在打）
    func fightLook(for visitor: Visitor, now: CFTimeInterval) -> VisitorLook? {
        guard let fight, fight.visitorID == visitor.id else { return nil }
        return Self.look(in: fight, now: now, isHost: false)
    }

    /// 自家猫打架这一下画成什么样（nil = 没在打）：AppDelegate 照这个画，打着的时候漫游停下
    func hostFightLook(now: CFTimeInterval, facing: CGFloat = 1) -> VisitorLook? {
        if let look = arenaHostLook(facing: facing) { return look }
        if let look = royalLook(for: .host, facing: facing, now: now) { return look }
        guard let fight else { return nil }
        return Self.look(in: fight, now: now, isHost: true)
    }

    /// 对峙：压低身子、背毛竖起来，后半段扭屁股蓄力；扭打：整只裹进烟尘；
    /// 结果：赢的冒小星星，输的先被打趴、头顶绕金星，再站起来掉眼泪
    static func look(in fight: VisitFight, now: CFTimeInterval, isHost: Bool) -> VisitorLook {
        let facing = isHost ? fight.hostFacing : fight.guestFacing
        let elapsed = now - fight.start
        switch fight.phase(at: now) {
        case .faceOff:
            return VisitorLook(pose: elapsed < 0.9 ? .stalk : .wiggle, facing: facing, effects: [.hackles])
        case .brawl:
            var hidden = VisitorLook(pose: .stand, facing: facing)
            hidden.hidden = true
            return hidden
        case .aftermath, .over:
            let won = fight.hostWins == isHost
            let sinceBrawl = elapsed - VisitFight.faceOffTime - VisitFight.brawlTime
            if !won && sinceBrawl < 0.9 {
                return VisitorLook(pose: .stalk, facing: facing, crouch: 1,
                                   effects: [.stars(CGFloat(min(1, sinceBrawl / 0.9)))])
            }
            return VisitorLook(pose: .stand, facing: facing, effects: [won ? .victory : .tear])
        }
    }

    // MARK: Overlay

    /// 两只猫中间的特效：对峙时的闪电、扭打的烟尘、打完散开的尘团
    private func updateFightOverlay(_ fight: VisitFight, unit: CGFloat, visitor: Visitor, now: CFTimeInterval) {
        let overlay = fightCloud ?? FightCloudWindow()
        if fightCloud == nil {
            overlay.fighters = (CatRenderer.fighterColors(for: nil), CatRenderer.fighterColors(for: visitor.profile))
            fightCloud = overlay
        }
        let elapsed = CGFloat(now - fight.start)
        let brawlStart = CGFloat(VisitFight.faceOffTime)
        let brawlEnd = brawlStart + CGFloat(VisitFight.brawlTime)
        let center = fight.cloudCenter(lift: 48 * unit)
        let radius = 72 * unit
        switch fight.phase(at: now) {
        case .faceOff:
            // 两只猫脑袋之间
            let lift = 72 * unit
            overlay.render(.tension(from: CGPoint(x: fight.hostFeet.x + fight.hostFacing * 30 * unit,
                                                  y: fight.hostFeet.y + lift),
                                    target: CGPoint(x: fight.guestFeet.x + fight.guestFacing * 30 * unit,
                                                y: fight.guestFeet.y + lift), time: elapsed),
                           around: center, radius: radius)
        case .brawl:
            overlay.render(.brawl(time: elapsed - brawlStart), around: center, radius: radius)
        case .aftermath:
            // 两只猫脑袋大概在哪：脚底往上、往前
            let lift = 72 * unit
            let hostHead = CGPoint(x: fight.hostFeet.x + fight.hostFacing * 24 * unit, y: fight.hostFeet.y + lift)
            let guestHead = CGPoint(x: fight.guestFeet.x + fight.guestFacing * 24 * unit, y: fight.guestFeet.y + lift)
            overlay.render(.aftermath(time: elapsed - brawlEnd, winnerHead: fight.hostWins ? hostHead : guestHead,
                                      loserHead: fight.hostWins ? guestHead : hostHead),
                           around: center, radius: radius)
        case .over:
            overlay.orderOut(nil)
        }
    }

    // MARK: Menu

    /// 菜单里点了「打一架」：自家猫冲过去（出门在外就算了）
    func requestFight(visitorID: UUID) {
        guard let visitor = visitors.first(where: { $0.id == visitorID }), fight == nil else { return }
        guard !isOut else {
            onNotice?("🥊 你家猫出门串门去了，没法打")
            return
        }
        guard arenaBout == nil else {
            onNotice?("🥊 你家猫正在八角笼里打，顾不上")
            return
        }
        guard !MyStamina.shared.isTired else {
            onNotice?(Self.tiredNotice)
            return
        }
        guard !Stamina.isTired(Stamina.of(visitor.profile)) else {
            onNotice?("😮‍💨 「\(visitor.profile.displayName)」累趴了，打不动")
            return
        }
        let now = CACurrentMediaTime()
        guard royalPresence.active(at: now) == nil, !hostIsFrightened(at: now) else { return }
        fightRequest = (visitorID, now)
        onNotice?("🥊 你家猫冲「\(visitor.profile.displayName)」去了！")
    }

    /// 能不能点「打一架」：没在打、这只能打
    func fightAvailable(for visitor: Visitor) -> Bool {
        fight == nil && fightRequest == nil && canFight(visitor)
            && royalPresence.active(at: CACurrentMediaTime()) == nil
            && !hostIsFrightened(at: CACurrentMediaTime())
    }

    /// 演示（`--fight-demo [win|lose]`）：有客人就冲第一只去
    func demoFight() {
        guard let visitor = visitors.first(where: { $0.link != nil }) ?? visitors.first else { return }
        requestFight(visitorID: visitor.id)
    }
}

// MARK: - Host: Playdate

/// 自家猫陪客人玩（也管「打一架」时冲过去）
extension VisitCompanion {
    /// 这只客人猫是否已打完招呼、且此刻适合陪玩
    private func isPlayableVisitor(_ visitor: Visitor) -> Bool {
        !visitor.leaving && !visitor.roam.isHome && visitor.leash == nil && visitor.roam.hasFinishedGreeting
    }

    /// 现在要不要让自家猫去陪客人玩（每帧问一次）
    /// - Parameters:
    ///   - canPlay: 现在方便玩（没开会、agent 没在等你、没开番茄钟、没在踢文件、自家猫没出门）
    ///   - autoPlay: 可以自己跳下座位去陪客人玩（专注模式时不去；点了「打一架」只看 canPlay）
    ///   - userBusy: 你正在打字：玩够最少的时间就回座位
    func updatePlaydate(now: CFTimeInterval, canPlay: Bool, autoPlay: Bool, userBusy: Bool) -> Bool {
        if hostIsFrightened(at: now) {
            _ = playdate.update(now: now, hasGuest: false, canPlay: false, userBusy: false)
            playdatePartnerID = nil
            return false
        }
        // 菜单里点了「打一架」、或者正在打：自家猫一定出来（冲过去 / 留在原地打完）
        if canPlay && (fightRequest != nil || fight != nil) { return true }
        let hasGuest = visitors.contains(where: isPlayableVisitor)
        let playing = playdate.update(now: now, hasGuest: hasGuest, canPlay: autoPlay, userBusy: userBusy)
        if !playing {
            playdatePartnerID = nil
        } else if let partnerID = playdatePartnerID,
                  !visitors.contains(where: { $0.id == partnerID && isPlayableVisitor($0) }) {
            playdatePartnerID = nil
        }
        return playing
    }

    /// 自家猫的玩伴：点了「打一架」就冲那只去，不然本轮锁定单只已打完招呼的客人猫（1 对 1 互动）
    func playmateForHost(near cat: CGPoint) -> RoamPlaymate? {
        let partner: Visitor?
        if let request = fightRequest,
           let requested = visitors.first(where: {
               $0.id == request.id && !$0.leaving && !$0.roam.isHome && $0.leash == nil
           }) {
            partner = requested
            playdatePartnerID = requested.id
        } else {
            let guests = visitors.filter(isPlayableVisitor)
            if let partnerID = playdatePartnerID, let existing = guests.first(where: { $0.id == partnerID }) {
                partner = existing
            } else {
                partner = guests.min(by: { abs($0.roam.pos.x - cat.x) < abs($1.roam.pos.x - cat.x) })
                playdatePartnerID = partner?.id
            }
        }
        guard let partner else { return nil }
        let airborne = partner.roam.pose == .air
        return RoamPlaymate(pos: partner.roam.pos, surfaceID: airborne ? nil : partner.roam.surfaceID,
                            speed: partner.speed, homeAfter: true, hunting: partner.roam.isHunting)
    }
}

// MARK: - Guest: Fight Result

extension VisitCompanion {
    /// 自家猫在同事家打了一架：打赢了冒个喜报，打输了伤跟着猫回家（还记仇）
    func guestFought(won: Bool, injuries raw: [String]) {
        guard var current = trip, current.state == .away, current.fightResult == nil else { return }
        current.fightResult = won
        trip = current
        notebook.fought(won: won, guest: nil)
        let power = Self.powerChange(MyCombatPower.shared.record(.casual, won: won),
                                     stamina: MyStamina.shared.spend(.casual, won: won))
        network.refreshAdvertisement()
        if won {
            // 之前吃过亏、纸条正贴着：纸条上会写打赢了，不再冒一样的气泡
            if !logTrip({ $0.recordFight(won: true, injuries: []) }) {
                onNotice?("🏆 你家猫在「\(current.hostName)」家打架打赢了！\(power)")
            }
            return
        }
        let injuries = Array(Set(raw.compactMap(FightInjury.init(rawValue:)))).sorted { $0.rawValue < $1.rawValue }
        MyInjuries.shared.state.add(injuries, at: Date())
        memory.record(.hit, host: current.hostID, name: current.hostName, at: Date())
        // 纸条上写着输了、伤在哪：不再冒一样的气泡
        if logTrip({ $0.recordFight(won: false, injuries: injuries) }) { return }
        let hurt = injuries.isEmpty ? "" : "，\(FightInjury.describe(injuries))"
        onNotice?("🤕 你家猫在「\(current.hostName)」家打架打输了\(hurt)\(power)")
    }

    /// 自家猫太累了：告诉你怎么回体力
    static var tiredNotice: String {
        "😮‍💨 你家猫累趴了（⚡ \(MyStamina.shared.value)），喂条小鱼干或者让它在座位上歇会儿"
    }

    /// 战斗力、体力变化写在提示末尾：「（⚔️ 23 → 24 · ⚡ 80 → 70）」
    static func powerChange(_ change: (before: Int, after: Int), stamina: (before: Int, after: Int)) -> String {
        "（⚔️ \(change.before) → \(change.after) · ⚡ \(stamina.before) → \(stamina.after)）"
    }

    /// 打完架回家的提示
    func fightHomecoming(won: Bool, host: String) -> String {
        if won { return "🏆 打赢了架，雄赳赳气昂昂地从「\(host)」家回来了" }
        let limping = MyInjuries.shared.state.current(at: Date()).contains(.limp)
        return limping ? "🤕 打输了架，一瘸一拐地从「\(host)」家回来了" : "🤕 打输了架，鼻青脸肿地从「\(host)」家回来了"
    }
}

// MARK: - Overlay Window

/// 打架时盖在两只猫上面的特效层：点击穿透的透明窗口，大到装得下闪电、烟尘和往外飞的毛
final class FightCloudWindow: NSPanel {
    enum Scene {
        /// 对峙：两只猫脑袋之间的闪电（屏幕坐标）
        case tension(from: CGPoint, target: CGPoint, time: CGFloat)
        /// 扭打：烟尘动画演到第几秒
        case brawl(time: CGFloat)
        /// 打完：分出胜负多久了；两只猫脑袋在哪（屏幕坐标）：烟尘散开、输的盖「K.O.!」、赢的撒彩纸
        case aftermath(time: CGFloat, winnerHead: CGPoint, loserHead: CGPoint)
    }

    private let overlayView = FightOverlayView()
    var fighters: (FightArt.Fighter, FightArt.Fighter) {
        get { overlayView.fighters }
        set { overlayView.fighters = newValue }
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        contentView = overlayView
        if CatSettings.shared.fullScreenOverlay {
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        } else {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    /// 摆到 center（屏幕坐标）周围，画这一幕
    func render(_ scene: Scene, around center: CGPoint, radius: CGFloat) {
        let size = CGSize(width: radius * 6, height: radius * 4.4)
        let frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height * 0.45, width: size.width,
                           height: size.height).integral
        if frame != self.frame { setFrame(frame, display: false) }
        overlayView.scene = scene
        overlayView.radius = radius
        overlayView.needsDisplay = true
        if !isVisible { orderFrontRegardless() }
    }
}

private final class FightOverlayView: NSView {
    var fighters = (FightArt.Fighter(fur: .white, dark: .gray, eye: .black),
                    FightArt.Fighter(fur: .white, dark: .gray, eye: .black))
    var scene = FightCloudWindow.Scene.brawl(time: 0)
    var radius: CGFloat = 60
    /// 这一架的节奏（每次打都换一套）
    private var brawl = BrawlFX(seed: UInt64.random(in: 0...UInt64.max), duration: CGFloat(VisitFight.brawlTime))
    private var lastBrawlTime: CGFloat = .greatestFiniteMagnitude
    /// 烟尘散开要多久
    static let settleTime: CGFloat = 0.6

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    /// 屏幕坐标 → 这个视图里的坐标（y 朝下）
    private func local(_ point: CGPoint) -> CGPoint {
        guard let frame = window?.frame else { return point }
        return CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let center = CGPoint(x: bounds.midX, y: bounds.height * 0.55)
        let stage = FightArt.BrawlStage(center: center, radius: radius, fighters: fighters)
        switch scene {
        case let .tension(start, target, time):
            let from = local(start), toward = local(target)
            FightArt.drawTension(time: time, from: from, to: toward, in: ctx)
            let middle = CGPoint(x: (from.x + toward.x) / 2, y: (from.y + toward.y) / 2 - radius * 0.5)
            FightFlourish.drawVersus(time: time, at: middle, size: radius * 0.55, in: ctx)
        case .brawl(let time):
            // 新的一架开打：换一套节奏
            if time < lastBrawlTime {
                brawl = BrawlFX(seed: UInt64.random(in: 0...UInt64.max), duration: CGFloat(VisitFight.brawlTime))
            }
            lastBrawlTime = time
            // 重击那一下整团一震
            let shake = FightFlourish.shake(brawl, time: time, radius: radius)
            ctx.saveGState()
            ctx.translateBy(x: shake.x, y: shake.y)
            FightArt.drawBrawl(brawl, time: time, stage: stage, in: ctx)
            FightFlourish.drawBrawlExtras(brawl, time: time, center: center, radius: radius, in: ctx)
            ctx.restoreGState()
        case let .aftermath(time, winnerHead, loserHead):
            lastBrawlTime = .greatestFiniteMagnitude
            if time < Self.settleTime { FightArt.drawSettling(progress: time / Self.settleTime, stage: stage, in: ctx) }
            FightFlourish.drawKnockout(time: time, loserHead: local(loserHead), winnerHead: local(winnerHead),
                                       size: radius * 0.7, in: ctx)
        }
    }
}

// MARK: - 大老虎专属技能

extension VisitCompanion {
    func hostIsFrightened(at now: CFTimeInterval) -> Bool {
        now < royalPresence.hostFrightenedUntil
    }

    func royalLook(for actor: RoyalPresence.Actor, facing: CGFloat, now: CFTimeInterval) -> VisitorLook? {
        guard let cast = royalPresence.active(at: now), cast.actor == actor else { return nil }
        let progress = cast.progress(at: now)
        return VisitorLook(pose: .stalk, facing: facing, crouch: 0.35,
                           effects: [.hackles, .anger(progress), .royalAura(progress)])
    }

    /// 排队互动落地后、普通打架判定之前处理怒气；不在 inout Visitor 更新中修改 visitors 数组。
    func updateRoyalPresence(now: CFTimeInterval) {
        if let cast = royalPresence.cast, case .visitor(let id) = cast.actor,
           !visitors.contains(where: { $0.id == id && !$0.leaving }) {
            royalPresence.forgetVisitor(id)
        }
        for visitor in visitors where !visitor.leaving && visitor.profile.petSpec?.hasRoyalPresence == true {
            guard let action = visitor.queued, [.hit, .bully, .leash].contains(action) else { continue }
            let grounded = !visitor.roam.isHome && visitor.roam.surfaceID != nil && visitor.roam.clipEdge == nil
                && ![RoamPose.air, .climb, .peek].contains(visitor.roam.pose)
            if grounded || visitor.leash != nil {
                if activateRoyalPresence(.visitor(visitor.id), now: now) { return }
            }
        }
    }

    func canUseRoyalPresence(_ actor: RoyalPresence.Actor, now: CFTimeInterval) -> Bool {
        guard busyReason?() == nil, royalPresence.ready(actor, at: now) else { return false }
        switch actor {
        case .host:
            return !isOut && CatProfile.mine.petSpec?.hasRoyalPresence == true
                && visitors.contains { !$0.leaving }
        case .visitor(let id):
            guard let tiger = visitors.first(where: { $0.id == id && !$0.leaving }),
                  tiger.profile.petSpec?.hasRoyalPresence == true else { return false }
            return !isOut || visitors.contains { $0.id != id && !$0.leaving }
        }
    }

    @discardableResult
    func activateRoyalPresence(_ actor: RoyalPresence.Actor, now: CFTimeInterval = CACurrentMediaTime()) -> Bool {
        guard canUseRoyalPresence(actor, now: now) else { return false }
        let frightenHost = actor != .host && !isOut
        guard royalPresence.start(actor, at: now, frightenHost: frightenHost) else { return false }
        endFight()
        playdatePartnerID = nil
        var tigerName = CatProfile.mine.displayName
        for index in visitors.indices {
            if actor == .visitor(visitors[index].id) {
                tigerName = visitors[index].profile.displayName
                visitors[index].queued = nil
                visitors[index].reaction = nil
                if visitors[index].leash != nil {
                    visitors[index].leash = nil
                    royalTell(visitors[index], event: VisitEvent.unleash.rawValue)
                }
                royalTell(visitors[index], event: RoyalPresence.roarEvent)
                continue
            }
            guard !visitors[index].leaving else { continue }
            visitors[index].queued = nil
            visitors[index].reaction = nil
            if visitors[index].leash != nil {
                visitors[index].leash = nil
                royalTell(visitors[index], event: VisitEvent.unleash.rawValue)
            }
            visitors[index].frightenedUntil = now + RoyalPresence.frightDuration
            visitors[index].leaving = true
            royalTell(visitors[index], event: RoyalPresence.frightEvent)
        }
        onNotice?("🐯 「\(tigerName)」生气了！王之霸气！" + (frightenHost ? "你家宠物吓得躲回座位了" : "来访宠物吓得跑回家了"))
        return true
    }

    private func royalTell(_ visitor: Visitor, event: String) {
        // happened 的未知 event 在旧版会被忽略；退场仍走兼容的 bye，不伪造打架或伤势。
        guard visitor.version >= VisitService.eventsSince else { return }
        visitor.link?.send(.happened(event: event))
    }

    /// 结果通知只来自当前串门连接，未知事件与现有互动共用兼容通道。
    func guestRoyalEvent(_ event: String, now: CFTimeInterval) -> Bool {
        guard event == RoyalPresence.roarEvent || event == RoyalPresence.frightEvent else { return false }
        guard var current = trip, current.state == .away,
              current.eventCount < Self.maxEventsPerTrip else { return true }
        if event == RoyalPresence.frightEvent {
            guard !current.frightenedByRoyalPresence else { return true }
            current.frightenedByRoyalPresence = true
            current.leashedUntil = now
            current.unleashed = true
        } else {
            guard now - current.lastRoyalRoarAt >= RoyalPresence.cooldown else { return true }
            current.lastRoyalRoarAt = now
        }
        current.eventCount += 1
        current.lastEventAt = now
        trip = current
        onNotice?(event == RoyalPresence.roarEvent
            ? "🐯 你家大老虎在「\(current.hostName)」家使出王之霸气！"
            : "💨 你家宠物被王之霸气吓到了，正在从「\(current.hostName)」家跑回来")
        return true
    }
}
