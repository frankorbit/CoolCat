import AppKit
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

/// 八角笼窗口：摆在主屏幕底部正中，点击穿透。笼子从天而降、两只猫跳进去打、打完笼子升走
final class ArenaWindow: NSPanel {
    let arenaView = ArenaView()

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
        let size = CGSize(width: ArenaArt.canvas.width * unit, height: ArenaArt.canvas.height * unit)
        let visible = screen.visibleFrame
        let frame = CGRect(x: visible.midX - size.width / 2, y: visible.minY, width: size.width,
                           height: size.height).integral
        if frame != self.frame { setFrame(frame, display: false) }
        guard onScreen else {
            if isVisible { orderOut(nil) }
            return
        }
        arenaView.update(match, time: time, unit: unit)
        if !isVisible { orderFrontRegardless() }
    }

    /// 自家猫散场时站在哪（屏幕坐标）：从这儿跳出笼子、自己走回座位。time 含准备时间
    func myFeetOnScreen(_ match: ArenaMatch, time: Double) -> CGPoint {
        let local = arenaView.feet(of: match.mySide, in: match, time: match.script.scriptTime(time))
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
        if self.match?.script != match.script || self.match?.leftCat != match.leftCat {
            brawl = BrawlFX(seed: UInt64(truncatingIfNeeded: match.script.seed),
                            duration: CGFloat(ArenaScript.cloudDuration))
            fighters = (CatRenderer.fighterColors(for: match.leftCat), CatRenderer.fighterColors(for: match.opponent))
            myCat.visitor = match.leftCat
            theirCat.visitor = match.opponent
        }
        self.match = match
        rawTime = time
        self.time = match.script.scriptTime(time)
        self.unit = unit
        front.frame = bounds
        place(myCat, side: match.mySide, match: match)
        place(theirCat, side: match.mySide.other, match: match)
        needsDisplay = true
        front.needsDisplay = true
    }

    /// 笼子从天而降、散场升走：整体往上挪多少
    var cageOffset: CGFloat {
        let height = bounds.height
        if time < ArenaScript.descendEnd {
            let progress = CGFloat(time / ArenaScript.descendEnd)
            // 砸下来、弹一下
            let fall = progress < 0.75 ? 1 - pow(progress / 0.75, 2) : 0
            let bounce = progress >= 0.75 ? sin((progress - 0.75) / 0.25 * .pi) * 0.04 : 0
            return -height * (fall + bounce)
        }
        if time > ArenaScript.resultEnd {
            return -height * FightFlourish.easeOut(CGFloat((time - ArenaScript.resultEnd) / 0.8))
        }
        return 0
    }

    var layout: ArenaArt.Layout {
        var layout = ArenaArt.Layout(unit: unit, size: bounds.size)
        layout.center.y += cageOffset
        return layout
    }

    /// 这只猫的脚底（视图坐标）
    func feet(of side: ArenaScript.Side, in match: ArenaMatch, time: Double) -> CGPoint {
        let fighter = match.script.fighter(side, at: time)
        return layout.feet(x: fighter.x * match.mirror, lift: fighter.lift)
    }

    /// 脑袋大概在哪（视图坐标）
    func head(of side: ArenaScript.Side, in match: ArenaMatch) -> CGPoint {
        let fighter = match.script.fighter(side, at: time)
        let feet = feet(of: side, in: match, time: time)
        return CGPoint(x: feet.x + fighter.facing * match.mirror * 24 * unit, y: feet.y - 72 * unit)
    }

    private func place(_ view: RoamView, side: ArenaScript.Side, match: ArenaMatch) {
        let fighter = match.script.fighter(side, at: time)
        let phase = match.script.phase(at: time)
        view.isHidden = fighter.hidden || phase == .over
        guard !view.isHidden else { return }
        let feet = feet(of: side, in: match, time: time)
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
        guard match != nil else { return }
        ctx.saveGState()
        ctx.setAlpha(fade)
        ArenaArt.drawBack(layout, in: ctx)
        ctx.restoreGState()
    }

    /// 散场最后 0.3 秒整体淡掉
    var fade: CGFloat { CGFloat(min(1, max(0, (ArenaScript.duration - time) / 0.3))) }

    /// 最上层：前半圈笼子、血条、回合牌、出拳特效、K.O.、结果牌
    fileprivate func drawFront(in ctx: CGContext) {
        guard let match else { return }
        let script = match.script
        let layout = layout
        let phase = script.phase(at: time)
        ctx.saveGState()
        ctx.setAlpha(fade)
        ArenaArt.drawFront(layout, in: ctx)
        let mine = match.mySide, them = match.mySide.other
        if phase >= .intro && phase < .lift {
            let plateAlpha = CGFloat(min(1, (time - ArenaScript.entranceEnd) / 0.3))
            let plates = (plate(mine, name: match.myName, power: match.myPower.before, red: mine == .challenger),
                          plate(them, name: match.opponent.displayName, power: match.theirPower.before,
                                red: them == .challenger))
            ArenaArt.drawPlates(plates, layout: layout, alpha: plateAlpha, in: ctx)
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
            FightArt.drawTension(time: CGFloat(time - ArenaScript.introEnd), from: head(of: mine, in: match),
                                 to: head(of: them, in: match), in: ctx)
        case .rounds:
            drawRounds(match, layout: layout, in: ctx)
        case .knockout:
            let age = CGFloat(time - ArenaScript.roundsEnd)
            // 最后一拳：整个笼子白光一闪
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.55 * exp(-age * 8)).cgColor)
            ctx.fill(bounds)
            FightFlourish.drawKnockout(time: age, loserHead: head(of: script.loser, in: match),
                                       winnerHead: head(of: script.winner, in: match), size: 64 * unit, in: ctx)
        case .result:
            FightFlourish.drawConfetti(time: CGFloat(time - ArenaScript.knockoutEnd),
                                       from: head(of: script.winner, in: match), size: 64 * unit, in: ctx)
            let title = match.spectatorResult.map { ($0.title, $0.good) }
                ?? (match.iWon ? "你赢了！" : "你输了…", match.iWon)
            ArenaArt.drawResult(title: title.0, good: title.1, lines: match.resultLines,
                                age: time - ArenaScript.knockoutEnd, layout: layout, in: ctx)
        case .descend, .entrance, .lift, .over:
            break
        }
        ctx.restoreGState()
    }

    private func plate(_ side: ArenaScript.Side, name: String, power: Int, red: Bool) -> ArenaArt.Plate {
        let script = match?.script
        return ArenaArt.Plate(name: name, power: power, health: script?.health(of: side, at: time) ?? 100,
                              trailing: script?.health(of: side, at: time - 0.5) ?? 100, red: red)
    }

    /// 回合里：回合牌、看得见的每一拳、连击数；烟尘回合整团滚来滚去
    private func drawRounds(_ match: ArenaMatch, layout: ArenaArt.Layout, in ctx: CGContext) {
        let script = match.script
        if let round = script.round(at: time) {
            let titles = ["第 1 回合", "第 2 回合", "决胜回合"]
            ArenaArt.drawRoundBanner(titles[min(round.index, titles.count - 1)], age: round.age, layout: layout,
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
            let target = head(of: impact.strike.attacker.other, in: match)
            FightFlourish.drawImpact(at: CGPoint(x: target.x, y: target.y + 14 * unit), age: CGFloat(impact.age),
                                     size: 56 * unit, heavy: impact.strike.heavy, label: impact.strike.label, in: ctx)
        }
        let count = script.strikeCount(at: time)
        if count >= 3, let last = script.strikes.last(where: { $0.time <= time }) {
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
