import AppKit
import CoreGraphics

// MARK: - Ringside Bar

/// 围观小笼子下面的押注栏：两个筹码（押红方 / 押蓝方，写着赔率）、中间鱼干罐、底下一行状态和关掉的叉
struct RingsideBar: Equatable {
    struct Bet: Equatable {
        var side: ArenaScript.Side
        var stake: Int
    }

    /// 发起方（红，左）、被挑战方（蓝，右）的名字
    var names: (String, String)
    /// 两边的胜率
    var chances: (Double, Double)
    var jar: Int
    var bet: Bet?
    /// 还能押
    var open = false
    var status = ""

    static func == (lhs: RingsideBar, rhs: RingsideBar) -> Bool {
        lhs.names == rhs.names && lhs.chances == rhs.chances && lhs.jar == rhs.jar && lhs.bet == rhs.bet
            && lhs.open == rhs.open && lhs.status == rhs.status
    }

    /// 这个筹码现在点得动：还能押、罐里有鱼干、没押另一边、没押满
    func canBet(_ side: ArenaScript.Side) -> Bool {
        guard open, jar > 0 else { return false }
        guard let bet else { return true }
        return bet.side == side && bet.stake < Wager.maxStake
    }
}

// MARK: - Ringside Art

/// 押注栏的画法（y 朝下，单位和八角笼画布一样：整条 600×92 个 unit）
enum RingsideArt {
    static let size = CGSize(width: 600, height: 92)

    enum Target: Equatable {
        case chip(ArenaScript.Side)
        case dismiss
    }

    static let red = NSColor(calibratedRed: 0.86, green: 0.18, blue: 0.22, alpha: 1)
    static let blue = NSColor(calibratedRed: 0.20, green: 0.45, blue: 0.92, alpha: 1)
    private static let gold = NSColor(calibratedRed: 1, green: 0.84, blue: 0.22, alpha: 1)

    static func chipRect(_ side: ArenaScript.Side, unit: CGFloat) -> CGRect {
        let width = 214 * unit, height = 44 * unit, top = 8 * unit
        let left = side == .challenger ? 10 * unit : (size.width - 10) * unit - width
        return CGRect(x: left, y: top, width: width, height: height)
    }

    static func dismissRect(unit: CGFloat) -> CGRect {
        CGRect(x: (size.width - 36) * unit, y: 58 * unit, width: 26 * unit, height: 26 * unit)
    }

    /// 点到哪儿了（视图坐标，y 朝下）
    static func hit(_ point: CGPoint, bar: RingsideBar, unit: CGFloat) -> Target? {
        if dismissRect(unit: unit).insetBy(dx: -4 * unit, dy: -4 * unit).contains(point) { return .dismiss }
        for side in [ArenaScript.Side.challenger, .challenged]
            where chipRect(side, unit: unit).contains(point) && bar.canBet(side) {
            return .chip(side)
        }
        return nil
    }

    static func draw(_ bar: RingsideBar, unit: CGFloat, in ctx: CGContext) {
        let panel = CGRect(x: 0, y: 0, width: size.width * unit, height: size.height * unit)
        ctx.addPath(CGPath(roundedRect: panel, cornerWidth: 14 * unit, cornerHeight: 14 * unit, transform: nil))
        ctx.setFillColor(NSColor(calibratedWhite: 0.07, alpha: 0.9).cgColor)
        ctx.fillPath()
        for side in [ArenaScript.Side.challenger, .challenged] {
            drawChip(side, bar: bar, unit: unit, in: ctx)
        }
        // 中间：鱼干罐
        let jarCenter = CGPoint(x: panel.midX, y: 22 * unit)
        let jarFont = NSFont.systemFont(ofSize: 18 * unit, weight: .heavy)
        drawText("🐟 \(bar.jar)", centeredAt: jarCenter, font: jarFont, color: .white)
        drawText("鱼干罐", centeredAt: CGPoint(x: panel.midX, y: 42 * unit),
                 font: .systemFont(ofSize: 10 * unit, weight: .medium), color: NSColor(calibratedWhite: 0.7, alpha: 1))
        // 底下一行状态
        let statusFont = NSFont.systemFont(ofSize: 12.5 * unit, weight: .semibold)
        let status = PaperArt.attributed(string: bar.status, attributes: [.font: statusFont,
                                                                         .foregroundColor: NSColor.white])
        status.draw(at: CGPoint(x: 16 * unit, y: 71 * unit - status.size().height / 2))
        // 叉
        let dismiss = dismissRect(unit: unit)
        ctx.addEllipse(in: dismiss)
        ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.14).cgColor)
        ctx.fillPath()
        let inset = dismiss.insetBy(dx: 8.5 * unit, dy: 8.5 * unit)
        ctx.move(to: CGPoint(x: inset.minX, y: inset.minY))
        ctx.addLine(to: CGPoint(x: inset.maxX, y: inset.maxY))
        ctx.move(to: CGPoint(x: inset.maxX, y: inset.minY))
        ctx.addLine(to: CGPoint(x: inset.minX, y: inset.maxY))
        ctx.setStrokeColor(NSColor(calibratedWhite: 0.9, alpha: 1).cgColor)
        ctx.setLineWidth(2 * unit)
        ctx.setLineCap(.round)
        ctx.strokePath()
    }

    /// 一个筹码：「押「阿橘」 ×1.9」，下面一行写押了几条 / 押中能拿回几条；押了的那边描金边，点不动的变暗
    private static func drawChip(_ side: ArenaScript.Side, bar: RingsideBar, unit: CGFloat, in ctx: CGContext) {
        let rect = chipRect(side, unit: unit)
        let chosen = bar.bet?.side == side
        let active = bar.canBet(side) || chosen
        let base = side == .challenger ? red : blue
        let path = CGPath(roundedRect: rect, cornerWidth: 10 * unit, cornerHeight: 10 * unit, transform: nil)
        ctx.saveGState()
        ctx.setAlpha(active ? 1 : 0.38)
        ctx.addPath(path)
        ctx.setFillColor(base.withAlphaComponent(chosen ? 0.95 : 0.72).cgColor)
        ctx.fillPath()
        if chosen {
            ctx.addPath(path)
            ctx.setStrokeColor(gold.cgColor)
            ctx.setLineWidth(2.5 * unit)
            ctx.strokePath()
        }
        let name = side == .challenger ? bar.names.0 : bar.names.1
        let chance = side == .challenger ? bar.chances.0 : bar.chances.1
        let title = "押「\(clip(name))」 \(Wager.describe(chance: chance))"
        drawText(title, centeredAt: CGPoint(x: rect.midX, y: rect.minY + 15 * unit),
                 font: .systemFont(ofSize: 14 * unit, weight: .heavy), color: .white)
        let sub: String
        if chosen, let bet = bar.bet {
            sub = "已押 \(bet.stake) 条 · 押中拿回 \(Wager.payout(stake: bet.stake, chance: chance)) 条"
        } else {
            sub = "胜率 \(Int((chance * 100).rounded()))% · 点一下押 1 条"
        }
        drawText(sub, centeredAt: CGPoint(x: rect.midX, y: rect.minY + 33 * unit),
                 font: .systemFont(ofSize: 10.5 * unit, weight: .medium),
                 color: NSColor(calibratedWhite: 1, alpha: 0.88))
        ctx.restoreGState()
    }

    /// 名字太长截成 6 个字
    private static func clip(_ name: String) -> String {
        name.count > 6 ? String(name.prefix(5)) + "…" : name
    }

    private static func drawText(_ string: String, centeredAt point: CGPoint, font: NSFont, color: NSColor) {
        let text = PaperArt.attributed(string: string, attributes: [.font: font, .foregroundColor: color])
        let size = text.size()
        text.draw(at: CGPoint(x: point.x - size.width / 2, y: point.y - size.height / 2))
    }
}

// MARK: - Window

/// 围观小笼子：摆在屏幕右下角，上面是缩小的八角笼（两只都是同事的猫），下面是押注栏。点得到（筹码、叉）
final class RingsideWindow: NSPanel {
    private let container = RingsideContainerView()
    private let arenaView = ArenaView()
    private let barView = RingsideBarView()
    var onBet: ((ArenaScript.Side) -> Void)?
    var onDismiss: (() -> Void)?

    override var canBecomeKey: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = false
        container.addSubview(arenaView)
        container.addSubview(barView)
        contentView = container
        barView.onTarget = { [weak self] target in
            switch target {
            case .chip(let side): self?.onBet?(side)
            case .dismiss: self?.onDismiss?()
            }
        }
        if CatSettings.shared.fullScreenOverlay {
            level = .statusBar
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        } else {
            level = .floating
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    /// 摆到这块屏幕底部偏左，画这一场第 time 秒（含准备时间）；unit：小笼子的画布单位
    func show(match: ArenaMatch, time: Double, bar: RingsideBar, on screen: NSScreen, unit: CGFloat) {
        let cage = CGSize(width: ArenaArt.canvas.width * unit, height: ArenaArt.canvas.height * unit)
        let barHeight = RingsideArt.size.height * unit
        let margin: CGFloat = 12
        let visible = screen.visibleFrame
        let left = max(visible.minX,visible.midX - 2*cage.width - margin)
        let frame = CGRect(x: left, y: visible.minY + margin, width: cage.width,
                           height: cage.height + barHeight).integral
        if frame != self.frame { setFrame(frame, display: false) }
        // 容器 y 朝上：押注栏在底下，笼子在上面
        arenaView.frame = CGRect(x: 0, y: barHeight, width: cage.width, height: cage.height)
        barView.frame = CGRect(x: 0, y: 0, width: cage.width, height: barHeight)
        arenaView.update(match, time: time, unit: unit)
        barView.update(bar, unit: unit)
        if !isVisible { orderFrontRegardless() }
    }
}

private final class RingsideContainerView: NSView {
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// 笼子那块点了也不干嘛：只让押注栏接鼠标，别的地方的点击当没点
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit is RingsideBarView ? hit : self
    }
}

private final class RingsideBarView: NSView {
    private var bar: RingsideBar?
    private var unit: CGFloat = 1
    var onTarget: ((RingsideArt.Target) -> Void)?

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(_ bar: RingsideBar, unit: CGFloat) {
        guard bar != self.bar || unit != self.unit else { return }
        self.bar = bar
        self.unit = unit
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        guard let bar else { return }
        let point = convert(event.locationInWindow, from: nil)
        if let target = RingsideArt.hit(point, bar: bar, unit: unit) { onTarget?(target) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let bar else { return }
        ctx.clear(bounds)
        RingsideArt.draw(bar, unit: unit, in: ctx)
    }
}
