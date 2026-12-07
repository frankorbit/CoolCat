import AppKit

// MARK: - Claw Window

/// 机械飞爪：顶着小螺旋桨的机器人，肚子下面两根钢爪。点击穿透的透明小窗口，盖在猫的窗口上面（爪子要包住后颈）
final class ClawWindow: NSPanel {
    private let clawView = ClawView()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        contentView = clawView
        applyWindowLevelAndBehavior()
    }

    /// 和小猫窗口同一套层级规则，再高一层：爪子画在猫前面
    func applyWindowLevelAndBehavior() {
        if CatSettings.shared.fullScreenOverlay {
            level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        } else {
            level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
            collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    /// 摆到这一帧：frame.tip 是爪尖（屏幕坐标），unit = 侧身小猫画布单位对应的屏幕点数
    func show(_ frame: ClawRig.Frame, unit: CGFloat, time: CGFloat) {
        let size = CGSize(width: ClawArt.canvas.width * unit, height: ClawArt.canvas.height * unit)
        let origin = CGPoint(x: frame.tip.x - ClawArt.tip.x * unit, y: frame.tip.y - ClawArt.tip.y * unit)
        let rect = CGRect(origin: origin, size: size).integral
        if rect != self.frame { setFrame(rect, display: false) }
        clawView.state = ClawArt.State(open: frame.open, sway: frame.sway, time: time)
        clawView.needsDisplay = true
        if !isVisible { orderFrontRegardless() }
    }
}

private final class ClawView: NSView {
    var state = ClawArt.State(open: 1, sway: 0, time: 0)
    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let unit = bounds.width / ClawArt.canvas.width
        ctx.scaleBy(x: unit, y: unit)
        ClawArt.draw(in: ctx, state: state)
    }
}
