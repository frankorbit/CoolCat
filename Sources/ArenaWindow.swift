import AppKit
import ArcadeArt
import CoreGraphics

// MARK: - Arena Match

/// 一场八角笼：剧本、我是哪一方、对手的名片、两边的战斗力涨跌。两边屏幕各画各的：自家猫永远在左边
struct ArenaMatch {
    let script: ArenaScript
    let mySide: ArenaScript.Side
    let myName: String
    let opponent: CatProfile
    let myPower: (before: Int, after: Int)
    let theirPower: (before: Int, after: Int)
    /// 围观别人打（左边那只是发起方，不是自家猫）：左边那只的名片；nil = 左边是自家猫
    var leftCat: CatProfile?
    /// Freeze the same card that was sent over the wire, including the breed.
    var localCard: CatProfile?
    var playback: ArenaPlayback?
    /// 围观时结果牌的标题（谁赢了、押没押中）和多出来的一行；nil = 照「你赢了 / 你输了」
    var spectatorResult: SpectatorResult?
    /// 准备时间里血条上方那行字
    var prepCaption = "同事们正在押注"

    var iWon: Bool { script.winner == mySide }
    /// 被挑战方看的时候整场左右翻过来（剧本里发起方在左）
    var mirror: CGFloat { mySide == .challenger ? 1 : -1 }

    /// 结果牌上的两行
    var resultLines: [String] {
        func line(_ name: String, _ power: (before: Int, after: Int)) -> String {
            "\(name)  ⚔️ \(power.before) → \(power.after)（\(CombatPower.describe(delta: power.after - power.before))）"
        }
        // 围观时左边也是同事的猫：两边都加引号
        let left = leftCat == nil ? myName : "「\(myName)」"
        if let hp = script.report?.events.last?.hp {
            let i = mySide == .challenger ? 0 : 1
            return ["\(left) · 战力 \(myPower.after) · 剩余 \(hp[i]) HP",
                    "「\(opponent.displayName)」 · 战力 \(theirPower.after) · 剩余 \(hp[1-i]) HP"]
                + [spectatorResult?.line].compactMap { $0 }
        }
        let lines = [line(left, myPower), line("「\(opponent.displayName)」", theirPower)]
        guard let extra = spectatorResult?.line else { return lines }
        return lines + [extra]
    }
}

/// 围观时结果牌上写什么
struct SpectatorResult {
    var title: String
    /// 金边（押中了、没押）还是红边（押错了）
    var good: Bool
    var line: String?
}

// MARK: - Window

/// 八角笼窗口：摆在主屏幕底部正中，点击穿透。八角笼升起、两只猫跳进去打、打完降台退场
final class ArenaWindow: NSPanel {
    let arenaView = ArenaView()
    private var soundtrackPlayer: NSSound?
    private var previousPosition = -1.0
    private var paused = false

    override func orderOut(_ sender: Any?) {
        arenaView.duel?.stop()
        soundtrackPlayer?.stop()
        soundtrackPlayer = nil
        super.orderOut(sender)
    }

    private func soundtrack(_ script: ArenaScript, _ raw: Double) {
        let t = script.openingTime(raw)
        guard t >= 0, ArenaRise.shared != nil else {
            soundtrackPlayer?.stop()
            soundtrackPlayer = nil
            return
        }
        let hold = raw >= 7.7 && raw < script.betsClose
        let position = hold ? 7.7 : riseSoundPosition(t, script.playbackTime(raw), script.fightEnd, script.verdictEnd)
        if let sound = soundtrackPlayer, abs(previousPosition-position) > 0.25 {
            sound.currentTime = position
        }
        previousPosition = position
        if soundtrackPlayer == nil, let url = Bundle.main.url(forResource: "Rise", withExtension: "wav"),
           let sound = NSSound(contentsOf: url, byReference: false) {
            soundtrackPlayer = sound
            sound.currentTime = position
            sound.play()
            paused = false
        }
        if hold != paused {
            if hold { soundtrackPlayer?.pause() } else { soundtrackPlayer?.resume() }
            paused = hold
        }
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        contentView = arenaView
        if CatSettings.shared.fullScreenOverlay {
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        } else {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    /// 摆到这块屏幕底部正中，画这一场第 time 秒（含准备时间）。onScreen = false：位置照算（散场时猫从哪儿出来），窗口先收起来（开会时）
    func show(_ match: ArenaMatch, time: Double, on screen: NSScreen, unit: CGFloat, onScreen: Bool = true) {
        let visible = screen.visibleFrame
        // Keep the same footprint from entrance through awards; avoid moving
        // the panel between individual attacks or changing the desktop pet.
        let paired = DuelTimeline.orientation(match) != nil
        let unit = paired ? min(unit * 0.92, visible.width * 0.54 / ArenaArt.canvas.width,
                                visible.height * 0.55 / 337.5) : unit
        let size = CGSize(width: ArenaArt.canvas.width * unit, height: ArenaArt.canvas.height * unit)
        let frame = CGRect(x: visible.midX - size.width / 2, y: visible.minY, width: size.width,
                           height: size.height).integral
        if frame != self.frame { setFrame(frame, display: false) }
        guard onScreen else {
            if isVisible { orderOut(nil) }
            return
        }
        soundtrack(match.script, time)
        arenaView.update(match, time: time, unit: unit)
        if !isVisible { orderFrontRegardless() }
    }

    /// 自家猫散场时站在哪（屏幕坐标）：从这儿跳出笼子、自己走回座位。time 含准备时间
    func myFeetOnScreen(_ match: ArenaMatch, time: Double) -> CGPoint {
        let local = arenaView.feet(of: match.mySide, in: match, time: match.script.playbackTime(time))
        return CGPoint(x: frame.minX + local.x, y: frame.maxY - local.y)
    }
}

// MARK: - View

/// 后半圈笼子画在自己身上，两只猫是两个 RoamView 子视图（和客人猫一个画法），前半圈笼子和特效画在最上层
final class ArenaView: NSView {
    private let myCat = RoamView()
    private let theirCat = RoamView()
    private let front = ArenaFrontView()
    private(set) var match: ArenaMatch?
    /// 剧本时间（准备时间里定格）
    private(set) var time: Double = 0
    /// 这一场开打多久了（含准备时间）：倒数用
    private(set) var rawTime: Double = 0
    private(set) var unit: CGFloat = 1
    /// 烟尘回合的节奏（种子跟着这一场走，两边一样）
    private var brawl: BrawlFX?
    private var healthScript: ArenaScript?
    private var skills: SiameseArena?
    private var skill: SiameseArena.Moment?
    private var activeSound: NSSound?
    private var opening: Double?
    private(set) var duel: DuelStage?

    private var duelVisible: Bool { duel?.picture != nil && (opening ?? ArenaScript.openingEnd) >= 9.92 }

    private var skillTitle: String? {
        if let duel { return duel.timeline.cue(at:time)?.title }
        guard let skill else { return nil }
        return skill.cue.title
    }

    private var closeStage: Bool {
        guard let match else { return false }
        return skills?.cues.contains(where: { $0.closeUp }) == true && match.playback?.background(match) == nil
    }

    private var tabbyEyes: NSColor? {
        guard let skill, skill.cue.closeUp, let match else { return nil }
        let card = skill.cue.side == match.mySide ? match.opponent : match.leftCat ?? match.localCard
        guard let card, card.coat == CatCoatTheme.orangeWhite.rawValue,
              card.petSpec == nil, card.petID == nil, card.accessory == CatAccessory.none.rawValue,
              card.injuries?.isEmpty != false else { return nil }
        return EyeColorTheme.saved(card.eye).primaryColor
    }

    private var actionScale: CGFloat {
        guard ArenaRise.shared != nil, let skill, skill.cue.closeUp else { return 1 }
        return riseActionScale(skill.u, skill.move == .finale ? 1 : 0)
    }

    private func skillArt(in g: CGContext) -> SiameseArenaArt? {
        guard let skill, let match else { return nil }
        let facing: CGFloat = skill.cue.side == match.mySide ? 1 : -1
        let card = skill.cue.side == match.mySide ? match.leftCat ?? match.localCard : match.opponent
        var mat = layout
        mat.unit *= actionScale
        return SiameseArenaArt(g:g, m:skill, layout:mat, facing:facing, tabbyEyes:tabbyEyes,
                                dress:SiameseDress(card, time:time),
                                skin: VectorCatSkin(petID: ArenaLibrary.pet(card)) ?? .siamese)
    }

    private func fighter(_ side: ArenaScript.Side, in match: ArenaMatch, time: Double) -> ArenaScript.Fighter {
        let base = match.script.fighter(side, at: time)
        guard let skill, skill.time == time, skill.cue.side != side else { return base }
        return skill.opponent(base)
    }
    private var fighters = (CatRenderer.fighterColors(for: nil), CatRenderer.fighterColors(for: nil))

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // 每个子视图各自一层：RoamView 画之前会 clear 自己那块，不分层就会把底下的笼子擦掉
        wantsLayer = true
        addSubview(myCat)
        addSubview(theirCat)
        addSubview(front)
        front.arena = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    /// time：这一场开打多久了（含准备时间）
    func update(_ match: ArenaMatch, time: Double, unit: CGFloat) {
        let resolved = match.playback?.resolve(match, time: match.script.playbackTime(time)) == true
        if resolved || self.match?.playback !== match.playback || self.match?.script != match.script || self.match?.leftCat != match.leftCat ||
            self.match?.localCard != match.localCard || self.match?.opponent != match.opponent ||
            self.match?.mySide != match.mySide {
            healthScript = match.playback?.plan.healthScript(match.script) ?? match.script
            duel = ArenaRise.shared == nil ? nil : DuelStage(match)
            skills = SiameseArena(match, packs: match.playback?.packs)
            brawl = BrawlFX(seed: UInt64(truncatingIfNeeded: match.script.seed),
                            duration: CGFloat(ArenaScript.cloudDuration))
            fighters = (CatRenderer.fighterColors(for: match.leftCat ?? match.localCard), CatRenderer.fighterColors(for: match.opponent))
            myCat.visitor = match.leftCat ?? match.localCard
            theirCat.visitor = match.opponent
            for view in [myCat, theirCat] {
                let id = ArenaLibrary.pet(view.visitor) ?? ""
                view.arenaPainter = xhPet(id) != 0 ? RisePaint.drawXiaohei : nil
            }
        }
        self.match = match
        rawTime = time
        let previousTime = self.time
        self.time = match.script.playbackTime(time)
        self.unit = unit
        let t = match.script.openingTime(time)
        opening = t < ArenaScript.openingEnd && ArenaRise.shared != nil ? t : nil
        if let duel, t >= 9.92, !duel.update(self.time, audible:window?.isVisible == true) {
            // A lost Metal device falls back to the existing native fighters.
            self.duel = nil
        }
        front.isHidden = opening != nil
        if front.isHidden {
            myCat.isHidden = true
            theirCat.isHidden = true
            needsDisplay = true
            return
        }
        if duelVisible {
            skill = nil
            myCat.isHidden = true
            theirCat.isHidden = true
            front.frame = bounds
            needsDisplay = true
            front.needsDisplay = true
            return
        }
        skill = skills?.moment(at: self.time)
        if window?.isVisible == true, let skill, previousTime < skill.cue.hit,
           skill.age >= 0, skill.age < 0.12, let sound = skill.cue.clip?.sound() {
            activeSound = sound
            sound.play()
        }
        front.frame = bounds
        place(myCat, side: match.mySide, match: match)
        place(theirCat, side: match.mySide.other, match: match)
        needsDisplay = true
        front.needsDisplay = true
    }

    /// 八角笼升起、散场升走：整体往上挪多少
    var cageOffset: CGFloat {
        let height = bounds.height
        if time < ArenaScript.descendEnd {
            let progress = CGFloat(time / ArenaScript.descendEnd)
            return height * pow(1 - progress, 3)
        }
        let end = match?.script.awardEnd ?? ArenaScript.resultEnd
        if time > end {
            return -height * FightFlourish.easeOut(CGFloat((time - end) / 0.8))
        }
        return 0
    }

    var layout: ArenaArt.Layout {
        var layout = ArenaArt.Layout(unit: unit, size: bounds.size)
        if let match, ArenaRise.shared != nil {
            layout.center.y = (CGFloat(riseFloor) + riseExitY(time-match.script.awardEnd)) * unit
        } else { layout.center.y += cageOffset }
        return layout
    }

    /// 这只猫的脚底（视图坐标）
    func feet(of side: ArenaScript.Side, in match: ArenaMatch, time: Double) -> CGPoint {
        let fighter = fighter(side, in: match, time: time)
        return layout.feet(x: fighter.x * match.mirror * actionScale, lift: fighter.lift * actionScale)
    }

    /// 脑袋大概在哪（视图坐标）
    func head(of side: ArenaScript.Side, in match: ArenaMatch) -> CGPoint {
        let fighter = fighter(side, in: match, time: time)
        let feet = feet(of: side, in: match, time: time)
        return CGPoint(x: feet.x + fighter.facing * match.mirror * 24 * unit, y: feet.y - 72 * unit)
    }

    private func place(_ view: RoamView, side: ArenaScript.Side, match: ArenaMatch) {
        let fighter = fighter(side, in: match, time: time)
        let phase = match.script.phase(at: time)
        view.isHidden = fighter.hidden || phase == .over || skill?.cue.side == side || tabbyEyes != nil ||
            match.playback?.scene(side, match: match, time: time) != nil
        view.alphaValue = ArenaRise.shared == nil ? 1 : 1-riseEase((time-match.script.awardEnd)/0.38)
        guard !view.isHidden else { return }
        let feet = feet(of: side, in: match, time: time)
        let zoom = skill?.cue.closeUp == true ? (skill?.focus ?? 0) : 0
        let unit = self.unit * (1 + zoom * 0.55) * actionScale
        let canvasSide = CatRenderer.walkerCanvas.width * unit
        view.frame = CGRect(x: feet.x - CatRenderer.walkerFeet.x * unit, y: feet.y - CatRenderer.walkerFeet.y * unit,
                            width: canvasSide, height: canvasSide)
        var pose = CatRenderer.WalkerPose(pose: fighter.pose, phase: CGFloat(time) * 8,
                                          facing: fighter.facing * match.mirror, air: 0.5, time: CGFloat(time),
                                          blink: false)
        let effects = fighter.effects.map(Self.visitorEffect)
        var look = VisitorLook(pose: fighter.pose, facing: fighter.facing * match.mirror, shake: fighter.shake,
                               crouch: fighter.crouch, effects: effects)
        look.air = fighter.pose == .air ? 0.5 : 0
        pose.apply(look)
        let card = side == match.mySide ? match.leftCat ?? match.localCard : match.opponent
        if let dress = SiameseDress(card, time: time) {
            pose.injuries = dress.injuries
            pose.santaHat = dress.santa
        }
        view.pose = pose
        view.effects = effects
        view.needsDisplay = true
    }

    private static func visitorEffect(_ effect: ArenaScript.Effect) -> VisitorEffect {
        switch effect {
        case .hackles: return .hackles
        case .anger(let progress): return .anger(progress)
        case .stars(let progress): return .stars(progress)
        case .victory: return .victory
        case .tear: return .tear
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        guard let match else { return }
        if let opening {
            if duelVisible, let duel {
                let opacity = riseEase((opening-9.92)/0.21)
                if opacity < 1 {
                    _ = ArenaRise.shared?.draw(match,time:opening,width:bounds.width,in:ctx)
                }
                ctx.saveGState()
                ctx.setAlpha(opacity)
                duel.draw(time,unit:unit,width:bounds.width,in:ctx)
                ctx.restoreGState()
                duel.title(time,unit:unit,in:ctx)
                return
            }
            let first = skills?.cues.first
            let dodge = first?.move == .dodge && match.script.report == nil ? first : nil
            _ = ArenaRise.shared?.draw(match, time: opening, width: bounds.width,
                                       dodge: dodge, in: ctx)
            if let first, first.move == .dodge, match.script.report == nil {
                ArenaRise.drawTitle(first.title, age: opening - 10.13, remaining: 10.94 - opening,
                                    left: first.side == match.mySide, unit: unit, in: ctx)
            }
            if let left = match.script.prepRemaining(at: rawTime) {
                ctx.saveGState()
                ctx.translateBy(x: 0, y: -62*unit)
                ArenaArt.drawPrep(seconds: left, caption: match.prepCaption, layout: layout, in: ctx)
                ctx.restoreGState()
            }
            return
        }
        ctx.saveGState()
        ctx.setAlpha(fade)
        if duelVisible, let duel {
            duel.draw(time,unit:unit,width:bounds.width,in:ctx)
            ctx.restoreGState()
            return
        }
        if let live = ArenaRise.shared {
            ctx.clip(to: CGRect(x: 0, y: 82.5*unit, width: bounds.width, height: 337.5*unit))
            live.live(match, time: time, width: bounds.width, skill: skillTitle, in: ctx)
            for side in [match.mySide, match.mySide.other] {
                let f = fighter(side, in: match, time: time)
                if f.hidden || skill?.cue.side == side || tabbyEyes != nil || time >= match.script.awardEnd { continue }
                let foot = feet(of: side, in: match, time: time)
                ctx.setFillColor(CatRenderer.rgb(0x090622,0.48*max(0,1-f.lift*2)).cgColor)
                ctx.fillEllipse(in: CGRect(x: foot.x-54*unit, y: layout.center.y-8*unit, width: 108*unit, height: 18*unit))
            }
        } else if let stage = match.playback?.background(match) {
            stage.drawArena("stage", progress: CGFloat(time / ArenaScript.duration),
                            layout: layout, facing: match.mirror, in: ctx)
        } else if closeStage {
            SiameseArenaArt.stage(in: ctx, layout: layout, night: skill?.night ?? 0)
        } else if skills?.cues.isEmpty == false {
            SiameseArenaArt.lights(in: ctx, layout: layout, night: skill?.night ?? 0)
        }
        if ArenaRise.shared == nil && !closeStage { ArenaArt.drawBack(layout, in: ctx) }
        if let art = skillArt(in: ctx) { drawSkill(art, back: true) }
        ctx.restoreGState()
    }

    private func drawSkill(_ art: SiameseArenaArt, back: Bool) {
        if art.m.cue.xiaohei {
            let g = art.g
            g.saveGState()
            g.translateBy(x: layout.center.x, y: layout.center.y)
            g.scaleBy(x: art.facing * unit, y: unit)
            let ink = RisePaint(g)
            withExtendedLifetime(ink) {
                xhDraw(ink.brush, art.m.move.xiaoheiID, art.m.u, art.m.age, Int32(art.m.cue.parts), back ? 0 : 1)
            }
            g.restoreGState()
        } else if art.m.cue.clip != nil, let match, let pack = match.playback?.pack(for: art.m.cue.side, match: match) {
            if !back { art.defender() }
            art.m.drawLayer(pack, back: back, art: art)
        } else if back {
            art.behind()
        } else {
            art.fighter()
        }
    }

    /// 散场最后 0.3 秒整体淡掉
    var fade: CGFloat { CGFloat(min(1, max(0, ((match?.script.awardEnd ?? ArenaScript.resultEnd) + 0.8 - time) / 0.3))) }

    /// 最上层：前半圈笼子、血条、回合牌、出拳特效、K.O.、结果牌
    fileprivate func drawFront(in ctx: CGContext) {
        guard let match else { return }
        let script = match.script
        let layout = layout
        let phase = script.phase(at: time)
        ctx.saveGState()
        ctx.setAlpha(fade)
        let live = ArenaRise.shared
        if live != nil { ctx.clip(to: CGRect(x: 0, y: 82.5*unit, width: bounds.width, height: 337.5*unit)) }
        for side in [match.mySide.other, match.mySide] where !duelVisible {
            if let (pack, name, progress) = match.playback?.scene(side, match: match, time: time) {
                pack.drawArena(name, progress: progress, layout: layout, facing: side == match.mySide ? 1 : -1, in: ctx)
            }
        }
        let art = skillArt(in: ctx)
        if let art { drawSkill(art, back: false) }
        // A low camera-side rail keeps faces and paw contacts in view.
        var frontLayout = layout
        if skills?.cues.isEmpty == false { frontLayout.fenceUnits = 20 }
        if live == nil && !closeStage { ArenaArt.drawFront(frontLayout, in: ctx) }
        let mine = match.mySide, them = match.mySide.other
        if live == nil && phase >= .intro && phase < .lift {
            let plateAlpha = CGFloat(min(1, (time - ArenaScript.entranceEnd) / 0.3))
            let plates = (plate(mine, name: match.myName, power: match.myPower.before, red: mine == .challenger),
                          plate(them, name: match.opponent.displayName, power: match.theirPower.before,
                                red: them == .challenger))
            let hide = skill?.cue.closeUp == true ? (skill?.hidePlates ?? 0) : 0
            ArenaArt.drawPlates(plates, layout: layout, alpha: plateAlpha * (1 - hide), in: ctx)
        }
        if let left = script.prepRemaining(at: rawTime) {
            ArenaArt.drawPrep(seconds: left, caption: match.prepCaption, layout: layout, in: ctx)
        }
        switch phase {
        case .intro:
            FightFlourish.drawVersus(time: CGFloat(time - ArenaScript.entranceEnd),
                                     at: CGPoint(x: layout.center.x, y: layout.center.y - 130 * unit), size: 56 * unit,
                                     in: ctx)
        case .faceOff:
            if skill == nil {
                FightArt.drawTension(time: CGFloat(time - ArenaScript.introEnd), from: head(of: mine, in: match),
                                     to: head(of: them, in: match), in: ctx)
            }
        case .rounds:
            if duelVisible, let duel { duel.impacts(time,mine:mine,unit:unit,in:ctx) }
            else if skill?.cue.closeUp != true { drawRounds(match, layout: layout, in: ctx) }
        case .knockout:
            let age = CGFloat(time - script.fightEnd)
            // 新版由灯光层绘制局部闪光，避免照亮窗口边界
            let flash: CGFloat = skill?.move == .finale ? 0.14 : 0.55
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: flash * exp(-age * 8)).cgColor)
            if live == nil { ctx.fill(bounds) }
            if live != nil {
                FightFlourish.drawStamp("K.O.!", time: age, at: CGPoint(x: layout.center.x, y: 150*unit),
                                         size: 44*unit, in: ctx, life: 1.6)
                break
            }
            var loser = head(of: script.loser, in: match)
            if let skill, skill.cue.closeUp, skill.move == .finale { loser.y -= 72 * unit * skill.focus }
            FightFlourish.drawKnockout(time: age, loserHead: loser,
                                       winnerHead: head(of: script.winner, in: match), size: 64 * unit, in: ctx)
        case .result:
            FightFlourish.drawConfetti(time: CGFloat(time - script.verdictEnd),
                                       from: head(of: script.winner, in: match), size: 64 * unit, in: ctx)
            if live != nil { break }
            let title = match.spectatorResult.map { ($0.title, $0.good) }
                ?? (match.iWon ? "你赢了！" : "你输了…", match.iWon)
            ArenaArt.drawResult(title: title.0, good: title.1, lines: match.resultLines,
                                age: time - script.verdictEnd, layout: layout, in: ctx)
        case .descend, .entrance, .lift, .over:
            break
        }
        if let live, phase < .lift {
            let plates = (plate(mine, name: match.myName, power: match.myPower.before, red: mine == .challenger),
                          plate(them, name: match.opponent.displayName, power: match.theirPower.before, red: them == .challenger))
            live.live(match, time: time, width: bounds.width, skill: skillTitle, plates: plates,
                      chain: duel?.timeline.chain(at: time), in: ctx)
        }
        if duelVisible, phase == .rounds { duel?.title(time,unit:unit,in:ctx) }
        if let cue = skill?.cue, phase == .rounds || phase == .faceOff {
            ArenaRise.drawTitle(cue.title, age: time - cue.start, remaining: min(cue.end, script.fightEnd) - time,
                                left: cue.side == mine, unit: unit,
                                tigerFinale: art?.skin == .tiger && cue.move == .finale,
                                icon: cue.clip.flatMap { match.playback?.pack(for: cue.side, match: match)?.icons[$0.id] }, in: ctx)
        }
        ctx.restoreGState()
    }

    private func plate(_ side: ArenaScript.Side, name: String, power: Int, red: Bool) -> ArenaArt.Plate {
        let script = healthScript
        let rage = script?.report?.events.last(where: { Double($0.contactMs)/1000 <= time })?.rage
        return ArenaArt.Plate(name: name, power: power, health: script?.health(of: side, at: time) ?? 100,
                              trailing: script?.health(of: side, at: time - 0.5) ?? 100, red: red, rage: rage?[side == .challenger ? 0 : 1])
    }

    /// 回合里：回合牌、看得见的每一拳、连击数；烟尘回合整团滚来滚去
    private func drawRounds(_ match: ArenaMatch, layout: ArenaArt.Layout, in ctx: CGContext) {
        let script = match.script
        if skill == nil, ArenaRise.shared == nil, let round = script.round(at: time) {
            let titles = ["第 1 回合", "第 2 回合", "决胜回合"]
            ArenaArt.drawRoundBanner(script.report == nil ? titles[min(round.index, titles.count - 1)] : (round.index == 5 ? "加赛" : "第 \(round.index + 1) 回合"), age: round.age, layout: layout,
                                     in: ctx)
        }
        if let cloud = script.cloudTime(at: time), let brawl {
            let center = CGPoint(x: layout.center.x, y: layout.center.y - 48 * unit)
            let radius = 80 * unit
            let shake = FightFlourish.shake(brawl, time: CGFloat(cloud), radius: radius)
            ctx.saveGState()
            ctx.translateBy(x: shake.x, y: shake.y)
            let mirrored = match.mirror > 0 ? fighters : (fighters.1, fighters.0)
            FightArt.drawBrawl(brawl, time: CGFloat(cloud),
                               stage: FightArt.BrawlStage(center: center, radius: radius, fighters: mirrored), in: ctx)
            FightFlourish.drawBrawlExtras(brawl, time: CGFloat(cloud), center: center, radius: radius, in: ctx)
            ctx.restoreGState()
            return
        }
        for impact in script.impacts(at: time) {
            if script.report == nil && skills?.cues.contains(where: { $0.hit == impact.strike.time }) == true { continue }
            let target = head(of: impact.strike.attacker.other, in: match)
            // A new counter can begin while the previous impact is fading.
            // Resolve the label by original contact, never by the current frame.
            var label = impact.strike.label
            if let event = script.report?.events.first(where: { Double($0.contactMs)/1000 == impact.strike.time }),
               skills?.cues.contains(where: { $0.hit == impact.strike.time }) == true {
                if !event.miss && !event.parry { label = (event.crit ? "暴击 " : "") + "−\(event.damage)" }
            }
            FightFlourish.drawImpact(at: CGPoint(x: target.x, y: target.y + 14 * unit), age: CGFloat(impact.age),
                                     size: 56 * unit, heavy: impact.strike.heavy, label: label, in: ctx)
        }
        let count = script.strikeCount(at: time)
        if skill == nil, ArenaRise.shared == nil, count >= 3, let last = script.strikes.last(where: { $0.time <= time }) {
            FightFlourish.drawCombo(count, age: CGFloat(time - last.time),
                                    at: CGPoint(x: layout.center.x, y: 92 * unit), size: 24 * unit, in: ctx)
        }
    }
}

/// 最上层（盖在两只猫前面）
private final class ArenaFrontView: NSView {
    weak var arena: ArenaView?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        arena?.drawFront(in: ctx)
    }
}
