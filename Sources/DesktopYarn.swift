import AppKit

final class YarnView: NSView {
    weak var toy: DesktopYarn?
    var hovered = false
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let toy, let w = window else { return }
        let p = w.convertPoint(toScreen: event.locationInWindow)
        guard toy.contains(p) else { return }
        toy.grab(p, at: event.timestamp)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let w = window else { return }
        toy?.move(w.convertPoint(toScreen: event.locationInWindow), at: event.timestamp, release: false)
    }
    override func mouseUp(with event: NSEvent) {
        guard let w = window else { return }
        toy?.move(w.convertPoint(toScreen: event.locationInWindow), at: event.timestamp, release: true)
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = toy?.rest.pond.pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let toy, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        defer { drawFurnitureDecor(ctx) }
        let highlight = hovered && !toy.ball.held
        DesktopHover.begin(ctx, active: highlight)
        defer { DesktopHover.end(ctx, active: highlight) }
        let ball = toy.ball
        let art = WaterArt(ctx, toy.rest.time)
        ctx.saveGState()
        ctx.translateBy(x: bounds.midX, y: bounds.midY)
        if ball.height < 17 {
            art.ellipse(oval(0, 21 + ball.height, 21 - ball.height * 0.4, 3), 0x2c123e, 0.26 * (1 - ball.height / 17))
        }
        if toy.paper {
            let colors = [0xf55076,0xffbe35,0x58cfbd,0x815bcd,0xff9054,0x58afff]
            ctx.rotate(by:ball.center.x/21)
            for (i,color) in colors.enumerated() {
                let theta = CGFloat(i) * .pi/3
                ctx.beginPath()
                ctx.move(to:.zero)
                for a in [theta,theta + .pi/3] { ctx.addLine(to:point(18*cos(a),18*sin(a))) }
                ctx.closePath()
                ctx.setFillColor(A.color(color).cgColor)
                ctx.fillPath()
            }
            art.ellipse(oval(-5,-6,5,3),0xffffff,0.55)
            ctx.restoreGState()
            return
        }
        // The strand is also a draggable part of the ball.
        ctx.saveGState()
        if toy.tailSide < 0 { ctx.scaleBy(x: -1, y: 1) }
        let fall = min(12, ball.height / 4)
        let wave = toy.rest.pond.reduced ? 0 : min(4, abs(ball.velocity.x) * 0.012) * sin(toy.rest.time * 15)
        func yarnTail(_ width: CGFloat, _ color: Int) {
            ctx.move(to: point(8, 14))
            ctx.addCurve(to: point(36, 17 + fall), control1: point(20, 28 + fall), control2: point(32, 9 + wave + fall))
            ctx.addCurve(
                to: point(49, 16 + fall + wave), control1: point(40, 25 + fall), control2: point(45, 20 + fall))
            ctx.setLineWidth(width)
            ctx.setStrokeColor(A.color(color).cgColor)
            ctx.strokePath()
        }
        yarnTail(3.6, 0x803151)
        yarnTail(1.9, 0xff8ca3)
        ctx.restoreGState()
        if let chase = toy.chase, chase.phase == .swat, chase.elapsed >= 0.19, !toy.rest.pond.reduced {
            let fade = (chase.elapsed - 0.19) / 0.24
            for j in 0..<3 {
                let angle = CGFloat(j) * 0.5 + 0.4
                let dx = -cos(angle) * chase.facing
                let dy = -sin(angle)
                let radius = 24 + 9 * fade
                let from = point(radius * dx, radius * dy)
                let to = point((radius + 6) * dx, (radius + 6) * dy)
                art.line(from, to, from, 0xab5530, 3.5, 1 - fade)
                art.line(from, to, from, 0xffdb61, 2, 1 - fade)
            }
        }
        ctx.rotate(by: ball.angle)
        if hovered || ball.held { ctx.setShadow(offset: .zero, blur: 5, color: A.accent.cgColor) }
        let circle = oval(0, 0, 21, 21)
        art.ellipse(circle, 0x8c3058)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.saveGState()
        ctx.addEllipse(in: circle.insetBy(dx: 1, dy: 1))
        ctx.clip()
        art.fill(circle, 0xff94ac, 0xc13b6c, 1)
        func strand(_ a: P, _ b: P, _ m: P, _ tint: Int) {
            art.line(a, b, m, 0x922553, 5.8, 0.86)
            art.line(a, b, m, tint, 4.4)
            art.line(point(a.x, a.y - 1), point(b.x, b.y - 1), point(m.x, m.y - 1), 0xffdec6, 1.1, 0.62)
        }
        for i in -3...3 {
            let y = CGFloat(i) * 5
            strand(point(-25, y + 8), point(25, y - 7), point(-1, y + 7), 0xe95582)
        }
        for i in 0..<5 {
            let x = CGFloat(i) * 4.7
            strand(point(x - 6, -25), point(x + 5, 24), point(x - 24, 2), 0xff7295)
        }
        for i in 0..<4 {
            let y = CGFloat(i) * 4.7
            strand(point(-23, y - 13), point(17, y + 18), point(-4, y + 8), 0xef5789)
        }
        for i in 0..<3 {
            let x = CGFloat(i) * 4.7
            strand(point(x + 3, 22), point(x + 20, -13), point(x - 1, -4), 0xd94474)
        }
        ctx.restoreGState()
        art.ring(circle, 0x712747, 1, 1.6)
        ctx.restoreGState()
        if !toy.rest.arranging && hovered && !ball.held && !ball.moving && !toy.active {
            let r = oval(bounds.midX, 17, 58, 12)
            A.round(r, 12, A.color(0xfff8e5, 0.98), true, A.color(0x693d21, 0.6))
            A.text("拖住我，甩出去", r, 11)
        }
    }
}

final class DesktopYarn {
    unowned let rest: DesktopRest
    let view = YarnView(frame: R(x: 0, y: 0, width: 136, height: 138))
    let window: NSPanel
    private(set) var ball: YarnBall
    private(set) var chase: YarnChase?
    private(set) var requested = false
    private(set) var tailSide: CGFloat = -1
    var active: Bool { chase != nil }
    let paper: Bool
    init(_ rest: DesktopRest, frame: R, paper: Bool = false) {
        self.paper = paper
        self.rest = rest
        ball = YarnBall(frame: frame, x: rest.home.x + 466)
        window = DesktopItemPanel(view)
        view.toy = self
        if paper { window.ignoresMouseEvents = true }
        render()
        window.orderFrontRegardless()
    }
    func contains(_ p: P) -> Bool {
        let x = (p.x - ball.center.x) * tailSide
        let y = ball.center.y - p.y
        if hypot(x, y) <= YarnBall.radius + 4 { return true }
        guard (16...53).contains(x) else { return false }
        let fall = min(12, ball.height / 4)
        return abs(y - (18 + fall)) <= 7
    }
    func capture(_ p: P) {
        let over = contains(p)
        let ignore = !over && !ball.held
        if window.ignoresMouseEvents != ignore { window.ignoresMouseEvents = ignore }
        if view.hovered != over {
            view.hovered = over
            view.needsDisplay = true
        }
    }
    func grab(_ p: P, at time: Double) {
        requested = false
        ball.grab(p, at: time)
        capture(p)
        window.orderFrontRegardless()
        render()
    }
    func move(_ p: P, at time: Double, release: Bool) {
        guard ball.held else { return }
        if let display = NSScreen.screens.first(where: { $0.frame.contains(p) }) {
            ball.changeDisplay(display.visibleFrame)
        }
        if release {
            ball.release(p, at: time)
            if !ball.dragged {
                let sign: CGFloat = ball.center.x > ball.bounds.midX ? -1 : 1
                ball.bat(direction: sign, power: 445, lift: 285)
            }
            requested = true
        } else {
            ball.drag(p, at: time)
        }
        render()
    }
    func place(_ center: P, on frame: R) {
        ball.changeDisplay(frame)
        ball.park(center)
        render()
    }
    func reset() {
        guard let screen = rest.pond.window?.screen ?? NSScreen.main else { return }
        requested = false
        ball = YarnBall(frame: screen.visibleFrame, x: rest.home.x + 466)
        render()
    }
    func updateScreen() {
        guard let display = NSScreen.screens.first(where: { $0.frame.contains(ball.center) }) ?? NSScreen.main else {
            return
        }
        ball.changeDisplay(display.visibleFrame)
        render()
    }
    func start(at p: P) {
        ball.unpark()
        requested = false
        chase = YarnChase(from: p, hug: !paper && rest.pond.store.profile.upgraded("yarn"))
    }
    func cancel() {
        requested = false
        chase = nil
    }
    func tick(_ delta: Double) {
        let running = ball.moving
        let reduced = rest.pond.reduced
        // Small time slices keep bounces and paw contact stable across frame rates.
        var left = min(delta, 0.25)
        while left > 0 {
            let dt = min(left, 1.0 / 120)
            ball.step(dt, reduced: reduced)
            if !requested { chase?.step(dt, ball: &ball, reduced: reduced) }
            left -= dt
        }
        if running || ball.moving { render() }
        if chase?.phase == .swat || chase?.phase == .watching { view.needsDisplay = true }
        if !paper { capture(NSEvent.mouseLocation) }
    }
    private func render() {
        if abs(ball.velocity.x) > 8 { tailSide = ball.velocity.x > 0 ? -1 : 1 }
        window.setFrameOrigin(
            point((ball.center.x - view.bounds.midX).rounded(), (ball.center.y - view.bounds.midY).rounded()))
        view.needsDisplay = true
    }
}
