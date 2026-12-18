import AppKit
import QuartzCore

typealias A = HomeArt
typealias P = CGPoint
typealias R = CGRect
func point(_ x: CGFloat, _ y: CGFloat) -> P { P(x: x, y: y) }
func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> R {
    R(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry)
}
func ease(_ x: CGFloat) -> CGFloat {
    let a = min(1, max(0, x))
    return a * a * (3 - 2 * a)
}

final class WaterArt {
    let c: CGContext
    let t: CGFloat
    init(_ c: CGContext, _ t: CGFloat) {
        self.c = c
        self.t = t
        c.setLineCap(.round)
    }
    func ellipse(_ r: R, _ hex: Int, _ a: CGFloat = 1) {
        c.setFillColor(A.color(hex, a).cgColor)
        c.fillEllipse(in: r)
    }
    func ring(_ r: R, _ hex: Int, _ a: CGFloat = 1, _ width: CGFloat = 1) {
        c.setStrokeColor(A.color(hex, a).cgColor)
        c.setLineWidth(width)
        c.strokeEllipse(in: r)
    }
    func line(_ a: P, _ b: P, _ control: P, _ color: Int, _ width: CGFloat, _ alpha: CGFloat = 1) {
        c.move(to: a)
        c.addQuadCurve(to: b, control: control)
        c.setStrokeColor(A.color(color, alpha).cgColor)
        c.setLineWidth(width)
        c.strokePath()
    }
    func fill(_ r: R, _ top: Int, _ bottom: Int, _ alpha: CGFloat) {
        let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [A.color(top, alpha).cgColor, A.color(bottom, alpha).cgColor] as CFArray, locations: nil)!
        c.drawLinearGradient(
            gradient, start: point(r.midX, r.minY), end: point(r.midX, r.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }
    func leaf(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Int) {
        c.saveGState()
        c.translateBy(x: x, y: y)
        c.rotate(by: angle)
        ellipse(oval(0, -h / 2, w, h / 2), color)
        c.restoreGState()
    }
    func glass(_ residents: [HomeProfile.Fish], arrival: CGFloat, bubbles: Bool) {
        ellipse(oval(57, 189, 43, 5), 0x142f42, 0.28)
        A.round(R(x: 30, y: 182, width: 54, height: 8), 4, A.color(0xb86c38), false, A.color(0x603525))
        A.round(R(x: 28, y: 180, width: 58, height: 6), 3, A.color(0xffcc75))
        let bowl = oval(57, 149, 37, 35)
        c.saveGState()
        c.addEllipse(in: bowl)
        c.clip()
        fill(bowl, 0xffffff, 0x7ed9f0, 0.42)
        let surface = oval(57, 132, 35, 5)
        c.saveGState()
        c.clip(to: R(x: 19, y: 132, width: 76, height: 52))
        fill(R(x: 19, y: 132, width: 76, height: 52), 0x47dfed, 0x126094, 0.93)
        c.restoreGState()
        ellipse(surface, 0x91f8f2, 0.96)
        ring(surface, 0xeeffff, 0.85, 1.1)
        for i in 0..<6 {
            let v = CGFloat(i)
            leaf(
                36 + v, 177, 0.27 * v - 0.95 + sin(t * 1.7 + v) * 0.09, 3, 19 + 9 * cos(v * 3),
                [0x15a376, 0x7bdf79, 0x32cd96][i % 3])
        }
        for i in 0..<12 {
            let x: CGFloat = 24 + CGFloat(i) * 6
            ellipse(oval(x, 178 + sin(CGFloat(i) * 7) * 2, 5, 5), [0xffcb78, 0xfce0ab, 0xffa666, 0xffefa5][i % 4])
        }
        if bubbles {
            for i in 0..<17 {
                let v = CGFloat(i)
                let u = (v/17 + t*(0.24+0.03*cos(v))).truncatingRemainder(dividingBy:1)
                let x = 57 + 24*sin(v*11) + 2*sin(t*3+v)
                let y = 173 - u*40
                ring(oval(x,y,1+u*3,1+u*3),0xb6ffff,0.8)
                ellipse(oval(x-1,y-1,0.7,0.7),0xffffff)
            }
        }
        for i in 0..<4 {
            let u = (t * 0.24 + CGFloat(i) * 0.25).truncatingRemainder(dividingBy: 1)
            ring(oval(78 + sin(11 * u) * 2, 172 - 36 * u, 1 + u * 1.7, 1 + u * 1.7), 0xffffff, 0.68, 0.95)
        }
        // Draw actual fish by identity, newest in front. Keep the lower lanes apart.
        for (index, item) in residents.enumerated() {
            let age = residents.count - 1 - index
            let phase = t * (0.85 + 0.16 * CGFloat(age)) + CGFloat(age) * 2.7
            let lane: (x: CGFloat, y: CGFloat, travel: CGFloat, radius: CGFloat)
            switch (residents.count, age) {
            case (4...5,0): lane = (42,143,4,9)
            case (4...5,1): lane = (72,143,4,9)
            case (4...5,2): lane = (38,163,3,8)
            case (4...5,3): lane = (76,163,3,8)
            case (5,4): lane = (57,164,1,8)
            case (1, _): lane = (57, 152, 13, 18)
            case (2, 0): lane = (57, 145, 15, 13)
            case (2, _): lane = (57, 164, 13, 11)
            case (_, 0): lane = (57, 144, 14, 12.5)
            case (_, 1): lane = (71, 164, 3.5, 10)
            default: lane = (43, 164, 3.5, 10)
            }
            let u = age == 0 ? arrival : 1
            let gather: CGFloat = bubbles ? 0.72 + 0.10*sin(t*0.9) : 1
            let x = 57 + (lane.x - 57 + lane.travel * sin(phase)) * u * gather
            let y = 148 + (lane.y - 148 + 1.15 * sin(phase * 2.1)) * u
            let size = lane.radius + (1 - u) * (16 - lane.radius)
            A.sprite(item.species, oval(x, y, size, size), flip: cos(phase) < 0, special: item.special)
        }
        c.restoreGState()
        ring(bowl, 0x295c70, 0.75, 3)
        ring(bowl, 0xe6ffff, 0.96, 1.8)
        line(point(26, 150), point(35, 127), point(26, 135), 0xffffff, 3.3, 0.82)
        line(point(81, 170), point(89, 149), point(90, 161), 0xffffff, 2, 0.62)
        ellipse(oval(28, 157, 1.8, 2.4), 0xffffff, 0.84)
        let lip = oval(57, 117, 25, 5)
        ellipse(lip, 0x4888a2, 0.65)
        ring(lip, 0x325767, 0.74, 4)
        ring(lip, 0xf2ffff, 1, 2.3)
    }
    func pond(_ x: CGFloat, _ size: CGFloat) {
        c.saveGState()
        c.translateBy(x: x, y: 177)
        c.scaleBy(x: size, y: size)
        c.translateBy(x: -x, y: -177)
        let pool = oval(x, 177, 97, 24)
        ellipse(oval(x, 181, 98, 24), 0x132e4c, 0.32)
        c.saveGState()
        c.addEllipse(in: pool)
        c.clip()
        fill(pool, 0x14678f, 0x39dcd9, 0.96)
        for i in 0..<18 {
            let j = CGFloat(i)
            let q = x - 95 + CGFloat(i * 37 % 181) + 5 * sin(j + t)
            let y: CGFloat = 156 + CGFloat(i * 23 % 41)
            line(point(q, y), point(q + 12, y), point(q + 6, y + 2 * cos(t * 2 + j)), 0xcbfffc, 1.3, 0.36)
        }
        c.restoreGState()
        ring(pool, 0xcafff8, 0.88, 1.5)
        line(point(x - 54, 194), point(x + 48, 195), point(x, 204), 0xffffff, 1.7, 0.85)
        for j in 0..<5 {
            let i = CGFloat(j)
            leaf(
                x + 73 + i, 173, -0.45 + i * 0.28 + sin(t + i) * 0.06, 2, 21 + 10 * sin(i * 2),
                j % 2 == 0 ? 0x7fbc44 : 0x469351)
        }
        line(point(x + 77, 171), point(x + 86, 137), point(x + 78, 153), 0xa7913d, 1.6)
        line(point(x + 84, 143), point(x + 88, 133), point(x + 86, 137), 0xb96336, 4)
        for (xx, y, w) in [(x - 61, 174.0, 16.0), (x - 76, 182.0, 10.0), (x + 62, 184.0, 11.0)] {
            ellipse(oval(xx, y + 2, w, 5), 0x176752)
            ellipse(oval(xx, y, w, 5), 0x9ed952)
            line(point(xx, y), point(xx + w, y + 1), point(xx + 5, y), 0x398465, 1)
        }
        for j in -2...2 {
            leaf(x - 61, 174, CGFloat(j) * 0.56, 3, 11 - abs(CGFloat(j)), j % 2 == 0 ? 0xffe8ec : 0xff9cae)
        }
        ellipse(oval(x - 61, 172, 3, 2), 0xffbc33)
        c.restoreGState()
    }
}

final class PondView: NSView {
    enum Target { case cat, bowl, water, box, undoPlacement, finishPlacement }
    private(set) var reversed = false
    var feetX: CGFloat { reversed ? bounds.width - 150 : 150 }
    var poolRect: R { oval(reversed ? bounds.width - 318 : 318, 177, 100, 28) }
    var showsPet: Bool { rest?.away != true && (rest?.keyboard == nil || rest?.atStation == true) }
    func faceStation(_ station: DesktopStation, at goal: P, automatic: Bool) {
        rest?.atStation = rest?.keyboard != nil
        reversed = (!automatic || station.kind == .box) && station.reversed(forGame: true)
        window?.setFrameOrigin(point(goal.x - feetX, goal.y - 24))
    }
    func normalizeFacing() {
        guard reversed, !showing, mouse.stage == .idle, let window else { return }
        let feet = window.frame.minX + feetX
        reversed = false
        window.setFrameOrigin(point(feet - feetX, window.frame.minY))
    }
    private func mirror(_ ctx: CGContext) {
        ctx.translateBy(x: bounds.width, y: 0)
        ctx.scaleBy(x: -1, y: 1)
    }
    var now = CACurrentMediaTime()
    var welcome = CACurrentMediaTime() + 5
    weak var rest: DesktopRest?
    var cast: HomeCast?
    var mouse = DesktopMouse(now: CACurrentMediaTime())
    var mouseMessage = ""
    private var hunter: DesktopMouse.Cat { mouse.cat(now, reduced: reduced) }

    let store: HomeStore
    private(set) var residents: [HomeProfile.Fish]
    private var fishingZone = HomeProfile.Zone.shallow
    private var speciesRoll = 0
    private var next = 0
    private var failedSave = false
    private var tailRoll = 99
    var onProfileChange: (() -> Void)?

    init(store: HomeStore) {
        self.store = store
        residents = store.profile.residents
        super.init(frame: R(x: 0, y: 0, width: 430, height: 212))
    }
    required init?(coder: NSCoder) { fatalError("Programmatic view") }
    func refreshTank() {
        residents = store.profile.residents
        onProfileChange?()
        needsDisplay = true
    }
    func chooseFish(zone: HomeProfile.Zone, roll: Int, tail: Int) {
        fishingZone = zone
        speciesRoll = roll
        tailRoll = tail
        next = store.profile.nextSpecies(in: zone, roll: roll).index
    }
    var retry = false, landed = false
    var pet = -100.0, result = -100.0
    var pointer: Target?
    var down: (P, P, Target)?
    var moved = false
    var pondMenu: NSMenu?
    var reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    var showing: Bool { cast != nil }
    // The mouse starts at the actual carton. Shorten the landing near the
    // screen edge, leaving room for its tail, the paws and the result bubble.
    private var visibleRange: ClosedRange<CGFloat> {
        guard rest?.layout != nil, let window, let screen = window.screen else { return 0...bounds.width }
        let f = screen.visibleFrame
        let l = reversed ? window.frame.maxX - f.maxX : f.minX - window.frame.minX
        let r = reversed ? window.frame.maxX - f.minX : f.maxX - window.frame.minX
        let lo = max(0, min(bounds.width, l))
        return lo...max(lo, min(bounds.width, r))
    }
    private var chaseInset: CGFloat { max(0, min(88, 408 - visibleRange.upperBound)) }
    var catX: CGFloat {
        guard mouse.stage != .idle else { return 150 + 28 * approach }
        let x = hunter.x
        return x - chaseInset * (x - 150) / 196
    }
    var approach: CGFloat {
        if reduced { return showing ? 1 : 0 }
        if let cast { return ease(cast.elapsed / 0.46) }
        return 1 - ease((now - result) / 0.42)
    }
    func propTarget(_ p: P) -> Target? {
        if NSBezierPath(ovalIn: oval(57, 150, 40, 40)).contains(p) || oval(57, 117, 30, 8).contains(p) { return .bowl }
        if !showing {
            if mouse.stage == .peek {
                let head = mouse.peekPoint(now, reduced: reduced)
                if NSBezierPath(ovalIn: oval(head.x, head.y, 25, 24)).contains(p) { return .box }
            }
            if R(x: 214, y: 127, width: 85, height: 65).contains(p)
                || R(x: 238, y: 111, width: 64, height: 23).contains(p)
                || R(x: 202, y: 129, width: 110, height: 16).contains(p)
            {
                return .box
            }
        }
        return nil
    }
    func target(_ raw: P) -> Target? {
        if let layout = rest?.layout, layout.arranging, rest?.away == false {
            let bar = placementBar
            if bar.done.contains(raw) { return .finishPlacement }
            if bar.undo.contains(raw) && layout.canUndo { return .undoPlacement }
        }
        let p = reversed ? point(bounds.width - raw.x, raw.y) : raw
        if rest?.layout == nil, let prop = propTarget(p) { return prop }
        let unit = rest?.keyboard == nil ? 0.49 : (rest?.actorScale ?? 1)
        if rest?.keyboard == nil && showsPet && !mouse.engaged && NSBezierPath(ovalIn: oval(catX + 4, 188 - 63 * unit, 52 * unit, 68 * unit)).contains(p) {
            return .cat
        }
        if cast?.phase == .bite && NSBezierPath(ovalIn: oval(318, 141, 11, 11)).contains(p) { return .water }
        if showing && (reduced || (cast?.elapsed ?? 0) > 0.38)
            && (NSBezierPath(ovalIn: oval(318, 177, 100, 27)).contains(p)
                || NSBezierPath(ovalIn: oval(397, 156, 12, 26)).contains(p))
        {
            return .water
        }
        return nil
    }
    func updateCapture(_ p: P) {
        let next = target(p)
        if pointer != next { pointer = next; needsDisplay = true }
        let ignore = down == nil && pointer == nil
        if window?.ignoresMouseEvents != ignore { window?.ignoresMouseEvents = ignore }
    }
    override func mouseDown(with event: NSEvent) {
        guard let w = window, let obj = target(convert(event.locationInWindow, from: nil)) else { return }
        down = (w.convertPoint(toScreen: event.locationInWindow), w.frame.origin, obj)
        moved = false
    }
    override func mouseDragged(with event: NSEvent) {
        guard let (p, origin, obj) = down, let w = window else { return }
        let cursor = w.convertPoint(toScreen: event.locationInWindow)
        let dx = cursor.x - p.x
        let dy = cursor.y - p.y
        guard moved || hypot(dx, dy) > 4 else { return }
        moved = true
        let movable = rest?.layout == nil ? obj != .water : obj == .cat && !showing && mouse.stage == .idle
        guard movable,
              let display = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? w.screen
        else { return }
        place(point(origin.x + dx, origin.y + dy), display)
    }
    func place(_ origin: P, _ screen: NSScreen) {
        let v = screen.visibleFrame.insetBy(dx: 2, dy: 2)
        if rest?.layout != nil && !showing && mouse.stage == .idle {
            // Transparent game margins must not prevent placing the pet near an edge.
            let x = max(v.minX + 44, min(origin.x + feetX, v.maxX - 44))
            let y = max(v.minY, min(origin.y, v.maxY - 156))
            window?.setFrameOrigin(point((x - feetX).rounded(), y.rounded()))
            return
        }
        let x = max(v.minX, min(origin.x, v.maxX - ((showing || mouse.engaged) ? bounds.width : 320)))
        let y = max(v.minY, min(origin.y, v.maxY - bounds.height))
        window?.setFrameOrigin(point(x.rounded(), y.rounded()))
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            if moved, let (_, origin, obj) = down, obj == .cat, origin != window?.frame.origin {
                rest?.layout?.rememberCat()
            }
            down = nil
        }
        guard let (_, _, obj) = down, !moved, target(convert(event.locationInWindow, from: nil)) == obj else { return }
        action(obj)
    }
    override func rightMouseDown(with event: NSEvent) {
        if let menu = pondMenu { NSMenu.popUpContextMenu(menu, with: event, for: self) }
    }
    private func fitActivity() {
        if rest?.layout != nil { window?.orderFrontRegardless(); return }
        guard let w = window else { return }
        let bowl = w.convertPoint(toScreen: convert(point(57, 150), to: nil))
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(bowl) }) ?? w.screen {
            place(w.frame.origin, screen)
        }
    }
    func action(_ obj: Target) {
        if obj == .undoPlacement { rest?.layout?.undoPlacement(); return }
        if obj == .finishPlacement {
            if rest?.arranging == true { rest?.layout?.toggleMode() }
            return
        }
        if obj == .bowl || obj == .box, rest?.route(to: obj, automatic: false) == true { return }
        if let rest, rest.away {
            if obj == .bowl || obj == .box { rest.wake(for: obj) }
            return
        }
        guard !mouse.engaged else { return }
        if obj == .box {
            guard !showing else { return }
            welcome = 0
            pet = -100
            landed = false
            failedSave = false
            mouse.tap(at: now, first: store.profile.miceCaught == 0)
            if mouse.engaged { fitActivity() }
            return
        }
        welcome = 0
        if obj == .cat {
            pet = now
            return
        }
        if cast == nil || cast?.phase == .escaped {
            landed = false
            failedSave = false
            if !retry {
                chooseFish(
                    zone: HomeProfile.Zone.allCases.randomElement()!, roll: .random(in: 0...1),
                    tail: .random(in: 0..<100))
            }
            cast = HomeCast(start: now, beginner: store.profile.fish.isEmpty, retry: retry)
            mouse.rest(now)
            fitActivity()
        } else if obj == .water {
            cast?.pull(at: now)
        } else if cast?.phase != .reeling {
            result = now
            cast = nil
            retry = false
            normalizeFacing()
        }
    }
    func tick(_ time: Double) {
        now = time
        normalizeFacing()
        rest?.tick()
        if rest?.away == true {
            if let w = window { updateCapture(convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)) }
            return
        }
        let fishing = showing
        cast?.advance(to: now)
        if cast?.phase == .landed {
            do {
                try store.apply(
                    .stockPond(fishingZone, speciesRoll: speciesRoll, tailRoll: tailRoll),
                    revision: store.profile.revision)
                landed = true
                refreshTank()
                rest?.newFish()
            } catch {
                failedSave = true
                landed = false
            }
            result = now
            cast = nil
            retry = false
        } else if cast?.phase == .escaped {
            retry = true
            if let c = cast, c.phaseTime > 2.5 {
                cast = nil
                result = now
            }
        }
        if fishing && !showing {
            rest?.played(22)
            mouse.rest(now)
        }
        mouse.castle = store.profile.upgraded("box")
        if !showing,
            let caught = mouse.step(
                at: now, allowVisit: rest == nil && down == nil && !reduced && now - pet > 1.0)
        {
            rest?.played(35)
            let before = store.profile
            do {
                try store.apply(.mouse(caught: caught, discardOverflow: true), revision: before.revision)
                let gain = store.profile.balance - before.balance
                let board =
                    store.profile.inventory[.board, default: 0] > before.inventory[.board, default: 0]
                    ? "纸板 +1" : "纸板已满"
                mouseMessage = (caught ? "抓到啦！" : "溜走了！") + board + (gain > 0 ? " · 爪币 +\(gain)" : "")
                onProfileChange?()
            } catch { mouseMessage = "捕鼠结果保存失败" }
        }
        if let w = window { updateCapture(convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)) }
        if showsPet || rest?.arranging == true { needsDisplay = true }
    }
    func hint(_ text: String, _ x: CGFloat, _ y: CGFloat) {
        let width =
            ceil(
                (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
            ) + 24
        let visible = visibleRange
        let mid = min(visible.upperBound - width / 2 - 9, max(visible.lowerBound + width / 2 + 9, x))
        let r = oval(mid, y, width / 2, 13)
        A.round(r, 13, A.color(0xfff8e5, 0.97), true, A.color(0x693d21, 0.64))
        if reversed, let ctx = NSGraphicsContext.current?.cgContext {
            ctx.saveGState()
            ctx.translateBy(x: 2 * r.midX, y: 0)
            ctx.scaleBy(x: -1, y: 1)
            A.text(text, r, 12)
            ctx.restoreGState()
        } else { A.text(text, r, 12) }
    }
    func drawTank(_ a: WaterArt) {
        let arrival = landed && !reduced ? ease((now - result) / 0.45) : 1
        let wide = store.profile.tankCapacity == 5
        if wide {
            a.c.saveGState()
            a.c.translateBy(x:57,y:149)
            a.c.scaleBy(x:1.32,y:1.16)
            a.c.translateBy(x:-57,y:-149)
        }
        a.glass(residents, arrival: arrival, bubbles:(store.profile.wallet.bubblesUntil ?? .distantPast) > Date())
        if wide { a.c.restoreGState() }
        if arrival < 1 {
            a.ring(oval(57, 132, 6 + 20 * arrival, 2 + 3 * arrival), 0xffffff, 1 - arrival, 1.5)
        }
    }
    var actorFeet: P { point(reversed ? bounds.width - catX : catX, 188 - hunter.height) }

    func drawActor(_ pose: CatRenderer.WalkerPose, in ctx: CGContext, scale: CGFloat) {
        if reversed { mirror(ctx) }
        paintCat(pose, in: ctx, scale: scale)
    }

    func stationPose(_ t: CGFloat) -> CatRenderer.WalkerPose {
        let stepping = approach > 0 && approach < 1
        let petting = now - pet < 0.95
        let pose =
            mouse.stage != .idle
            ? hunter.walker(t)
            : CatRenderer.WalkerPose(
                pose: stepping ? .walk : .sit,
                phase: approach * 5, facing: showing ? 1 : -1, air: 0, time: t,
                blink: petting || t.truncatingRemainder(dividingBy: 4.7) < 0.13, hunting: showing,
                petting: petting ? 0.8 : 0)
        var displayPose = pose
        if let rest, rest.watchingFish, !showing, mouse.stage == .idle, !petting {
            // Follow the front fish as it swims toward the near glass.
            let lean = reduced ? 0.48 : 0.48 + 0.21 * sin(t * 0.85)
            let tankX = rest.layout?.tank.window.frame.midX ?? (rest.home.x - 93)
            displayPose = CatRenderer.WalkerPose(
                pose: .crouch, phase: 0, facing: tankX > rest.home.x ? 1 : -1,
                air: 0, time: t, blink: false, hunting: true, crouchProgress: lean)
        }
        if let yarn = rest?.yarn, yarn.ball.held, !showing, mouse.stage == .idle {
            let right = yarn.ball.center.x >= yarn.rest.home.x
            displayPose = CatRenderer.WalkerPose(
                pose: .crouch, phase: 0, facing: right ? 1 : -1, air: 0, time: t, blink: false, hunting: true,
                crouchProgress: 0.67)
        }
        if approach >= 1, let cast, cast.phase != .escaped {
            displayPose.contact = .fishing
            displayPose.tap = FishingGrip(cast, feet: .zero, scale: 1, reduced: reduced).lift
        }
        if rest?.keyboard != nil && CatSettings.shared.customPetID == XiaoheiVector.petID && petting {
            // Keep the painted coat while reacting to a stroke.
            displayPose.petting = 0
            displayPose.blink = true
        }
        return displayPose
    }
    private func paintCat(_ pose: CatRenderer.WalkerPose, in ctx: CGContext, scale: CGFloat) {
        let a = WaterArt(ctx, pose.time)
        let height = hunter.height
        a.ellipse(oval(catX, 189, 31 - height * 0.13, 4.5), 0x11243c, 0.27 - height * 0.002)
        let feet = point(catX, 188 - height)
        DesktopPetArt.draw(pose, feet: feet, scale: scale, in: ctx)
        if pose.contact == .fishing, let cast {
            FishingGrip(cast, feet: feet, scale: scale, reduced: reduced).drawPaws(a)
        }
        if now - pet < 0.95 {
            A.symbol("heart.fill", oval(catX, 188 - 155 * scale - (reduced ? 0 : (now - pet) * 17), 10, 10), A.color(0xff6a79))
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        let t = reduced ? 0 : now.truncatingRemainder(dividingBy: 3600)
        let a = WaterArt(ctx, t)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if reversed { mirror(ctx) }
        if rest?.layout == nil { drawTank(a) }
        if !showing {
            if rest?.layout == nil {
                a.cardboard(mouse, now: now, reduced: reduced, hover: pointer == .box && !mouse.engaged)
            }
            if mouse.engaged { a.fleeingMouse(mouse, now: now, reduced: reduced, inset: chaseInset) }
        }
        if !showsPet {
            if rest?.away == false, let layout = rest?.layout, layout.arranging {
                placementBar.draw(layout, hover: pointer)
            }
            return
        }
        if rest?.keyboard == nil { paintCat(stationPose(t), in: ctx, scale: 0.49) }
        guard let c = cast else {
            if let layout = rest?.layout, layout.arranging {
                placementBar.draw(layout, hover: pointer)
            } else if mouse.stage == .outcome {
                hint(mouseMessage, 298, 88)
            } else if mouse.stage == .peek {
                if !mouse.spontaneous || pointer == .box { hint("点一下，扑过去！", 259, 68) }
            } else if mouse.stage != .idle {
                return
            } else if pointer == .box {
                hint("敲敲纸箱", 257, 88)
            } else if failedSave && now - result < 3 {
                hint("保存失败，鱼缸未变", 85, 91)
            } else if landed && now - result < 1.8, let item = residents.last {
                hint(item.name + " 入缸啦", 83, 91)
            } else if now < welcome && rest?.placed(.tank) != false && rest?.placed(.dish) != false {
                hint("点鱼缸钓鱼 · 点猫碗放鱼", 158, 84)
            } else if pointer == .bowl {
                hint(retry ? "再钓一次" : "点鱼缸钓鱼 · 拖动可挪窝", 99, 91)
            }
            return
        }
        let bite = c.phase == .bite
        let nibble = c.phase == .nibble
        let x: CGFloat = 318
        DesktopHover.begin(ctx, active: pointer == .water)
        a.pond(x, reduced ? 1 : max(0.01, ease(c.elapsed / 0.4)))
        DesktopHover.end(ctx, active: pointer == .water)
        if !reduced && approach < 1 { return }
        if c.phase == .escaped {
            let u = reduced ? 1 : min(1, c.phaseTime * 1.6)
            ctx.saveGState()
            ctx.setAlpha(1 - u)
            A.sprite(next, oval(313 + u * 65, 171, 18, 18))
            ctx.restoreGState()
            hint("溜走啦，点水面再试试", 318, 108)
            return
        }
        let scale = rest?.keyboard == nil ? 0.49 : (rest?.actorScale ?? 0.49)
        let grip = FishingGrip(c, feet: point(catX, 188 - hunter.height), scale: scale, reduced: reduced)
        grip.drawRod(a)
        let tip = grip.tip, reel = grip.reel
        let y: CGFloat = bite || c.phase == .reeling ? 176 : (nibble ? 172 : 165 + 1.5 * sin(t * 4))
        // A movable tank no longer sits at the left end of this panel. Lift
        // the catch clear of the face, then let the tank show its arrival.
        let landing = rest?.layout == nil ? point(44, 141) : point(max(260, tip.x + 7), 116)
        let arc: CGFloat = rest?.layout == nil ? 90 : 48
        let q = point(x + (landing.x - x) * reel, y + (landing.y - y) * reel - arc * sin(reel * .pi))
        a.line(tip, q, point((tip.x + q.x) / 2 + 5, (tip.y + q.y) / 2), 0x18354c, 2, 0.6)
        a.line(tip, q, point((tip.x + q.x) / 2 + 5, (tip.y + q.y) / 2), 0xfbffff, 1.1)
        let gap = reduced ? 0 : min(42, max(0, c.biteAt - now - 0.4) * 16)
        ctx.saveGState()
        ctx.setAlpha(bite || c.phase == .reeling ? 1 : 0.64)
        A.sprite(next, oval(q.x + 13 + gap, c.phase == .reeling ? q.y + 7 : 184, 17, 17), flip: true)
        ctx.restoreGState()
        if reel < 0.12 {
            for j in 0..<2 {
                let f = (t * 0.88 + Double(j) / 2).truncatingRemainder(dividingBy: 1)
                a.ring(oval(x, 177, 6 + f * 25, 2 + f * 6), 0xffffff, 1 - f, 1.2)
            }
            A.round(oval(q.x, q.y, 4, 8), 4, .white, false, A.color(0x214767))
            A.round(oval(q.x, q.y - 4, 4, 4.6), 4, A.color(0xff5e39))
        }
        if bite {
            hint("咬钩了！点水面", 333, 72)
            a.ellipse(oval(318, 141, 10, 10), 0xffcd51)
            A.text("!", oval(318, 141, 10, 10), 15, .heavy)
        } else if nibble {
            hint("在试饵…", 340, 72)
        } else if pointer == .bowl {
            hint("收起池塘", 61, 91)
        }
    }
}

final class PondPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    let pond: PondView
    init(display: NSScreen, store: HomeStore) {
        pond = PondView(store: store)
        super.init(
            contentRect: pond.bounds, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isMovable = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = pond
        pond.place(point(display.visibleFrame.minX + 18, display.visibleFrame.minY + 1), display)
    }
}
class DesktopHomeController: NSObject, NSMenuDelegate {
    let activity = NSMenuItem(title: "猫咪在做什么", action: nil, keyEquivalent: "")
    let autonomy = NSMenuItem(title: "自主活动", action: #selector(toggleAutonomy), keyEquivalent: "")
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard let rest else { return }
        rest.layout?.updateMenu(menu)
        activity.title = rest.descriptionOfDay
        let profile = rest.pond.store.profile
        if let item = menu.items.first(where: { $0.action == #selector(shop) }) {
            item.title = "小窝商店 · \(profile.balance) 爪币" + (profile.wishText.map { " · " + $0 } ?? "")
        }
        autonomy.state = rest.routine.enabled ? .on : .off
    }
    @objc func toggleAutonomy() { rest.toggleAutonomy() }
    var panel: PondPanel!
    var rest: DesktopRest!
    weak var keyboard: OverlayWindow?
    var onClose: (() -> Void)?
    private var globalMoves: Any?
    private var localMoves: Any?
    private var lastTick = -Double.infinity
    private var ownsCat = false
    var menu: NSMenu { panel.pond.pondMenu! }

    func open(store: HomeStore, keyboard: OverlayWindow, close: @escaping () -> Void) throws {
        guard let screen = keyboard.screen ?? NSScreen.main else { throw CocoaError(.fileNoSuchFile) }
        try store.apply(.open, revision: store.profile.revision)
        self.keyboard = keyboard
        keyboard.catView.physics.desktopHomeActive = true
        keyboard.catView.needsDisplay = true
        onClose = close
        panel = PondPanel(display: screen, store: store)
        let root = makeMenu()
        install(on: screen, menu: root)
        // Only the desktop actor and furniture use deferred rasterization.
        // Keep geometry, event routing and the seated keyboard on the main loop.
        let items = Furniture.allCases.compactMap { rest.layout?.panel($0) }
        for window in [rest.walkWindow] + items {
            guard let view = window.contentView else { continue }
            view.wantsLayer = true
            view.layerContentsRedrawPolicy = .onSetNeedsDisplay
            view.layer?.drawsAsynchronously = true
        }
    }

    @objc private func shop() { panel.pond.store.showShop?(0) }
    func makeMenu() -> NSMenu {
        let pond = panel.pond
        let menu = NSMenu()
        let catches = menu.addItem(withTitle: "渔获", action: nil, keyEquivalent: "")
        let hunts = menu.addItem(withTitle: "捕鼠", action: nil, keyEquivalent: "")
        pond.onProfileChange = { [weak pond, weak catches, weak hunts] in
            guard let pond, let catches else { return }
            let profile = pond.store.profile
            hunts?.title =
                "捉到 \(profile.miceCaught) 只 · 纸板 \(profile.inventory[.board,default:0])/6 · 爪币 \(profile.balance)"
            let all = profile.fish
            catches.title = "缸里 \(pond.residents.count)/\(profile.tankCapacity) 条 · 累计钓到 \(all.count) 条"
            let list = NSMenu()
            for (species, name) in HomeProfile.Fish.names.enumerated() {
                let matches = all.filter { $0.species == species }
                guard !matches.isEmpty else { continue }
                let stars = matches.filter(\.special).count
                let detail = stars > 0 ? "（星尾 \(stars)）" : ""
                list.addItem(withTitle: "\(name) × \(matches.count)" + detail, action: nil, keyEquivalent: "")
            }
            catches.submenu = all.isEmpty ? nil : list
        }
        pond.onProfileChange?()
        menu.addItem(.separator())
        for (title, action) in [
            ("回窝睡觉 / 叫醒", #selector(nap)), ("敲纸箱 / 扑老鼠", #selector(hunt)), ("钓鱼 / 收起池塘", #selector(toggle)),
            ("去爬架玩 / 下来", #selector(climb)), ("去爬架睡觉 / 叫醒", #selector(treeNap)),
            ("去猫砂盆", #selector(useLitter)), ("去喝水 / 停止喝水", #selector(drink)),
            ("钻隧道 / 叫出来", #selector(tunnel)), ("去磨爪 / 停止磨爪", #selector(scratch)), ("找回逗猫棒", #selector(recallWand)),
            ("给花盆浇水", #selector(water)), ("找回毛线球", #selector(recallYarn)), ("移回屏幕左下角", #selector(reset)),
            (keyboard == nil ? "退出桌面小家" : "收起桌面小家", #selector(quit)),
        ] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        menu.insertItem(withTitle:"小窝商店…",action:#selector(shop),keyEquivalent:"",at:0).target = self
        menu.insertItem(activity, at: 0)
        menu.insertItem(autonomy, at: 1)
        autonomy.target = self
        menu.delegate = self
        return menu
    }
    func install(on screen: NSScreen, menu: NSMenu) {
        let pond = panel.pond
        pond.pondMenu = menu
        panel.orderFrontRegardless()
        rest = DesktopRest(pond)
        rest.installFurniture(on: screen)
        rest.keyboard = keyboard
        if let keyboard { rest.layout?.prepareKeyboardLayout(on: screen, keyboard: keyboard.frame) }
        rest.layout?.install(in: menu)
        // The idle animation clock can be 50ms behind a quick move-and-click.
        // Observe motion only. Keep the timer for objects moving under a still pointer.
        globalMoves = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            self?.refreshPointer(at: NSEvent.mouseLocation)
        }
        localMoves = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            self?.refreshPointer(at: NSEvent.mouseLocation)
            return event
        }
        refreshPointer(at: NSEvent.mouseLocation)
        NotificationCenter.default.addObserver(
            self, selector: #selector(reposition), name: NSApplication.didChangeScreenParametersNotification,
            object: nil)
    }

    func refreshPointer(at cursor: P) {
        guard let layout = rest?.layout else { return }
        // Only revisit the old target and windows containing the new point.
        // A held item keeps its capture even when dragged past its bounds.
        for id in Furniture.allCases where layout.visible(id) {
            guard let w = layout.panel(id), w.isVisible,
                  !w.ignoresMouseEvents || w.frame.contains(cursor) else { continue }
            switch id {
            case .bed: rest.cushion.updateCapture(cursor)
            case .tank: layout.tank.view.capture(cursor)
            case .box: layout.box.view.capture(cursor)
            case .garden: rest.garden?.view.updateCapture(cursor)
            case .dish: rest.dish?.view.updateCapture(cursor)
            case .fountain: rest.fountain?.view.capture(cursor)
            case .litter: rest.litter?.view.capture(cursor)
            case .tree: rest.tree?.view.capture(cursor)
            case .scratch: rest.scratch?.view.capture(cursor)
            case .tunnel: rest.tunnel?.view.capture(cursor)
            case .yarn: rest.yarn?.capture(cursor)
            case .wand: rest.wand?.capture(cursor)
            }
            if layout.moving == id { w.ignoresMouseEvents = false }
        }
        if !panel.ignoresMouseEvents || panel.frame.contains(cursor) {
            let p = panel.pond
            p.updateCapture(p.convert(panel.convertPoint(fromScreen: cursor), from: nil))
        }
        if rest.walkWindow.isVisible && (!rest.walkWindow.ignoresMouseEvents || rest.walkWindow.frame.contains(cursor)) {
            rest.captureActor(cursor)
        }
        if let keyboard, !keyboard.ignoresMouseEvents || keyboard.frame.contains(cursor) {
            keyboard.catView.updateHoverAndClickThrough(at: cursor)
        }
    }

    private var animating: Bool {
        let moving = rest.away && !(rest.phase == .inBed && rest.nap.asleep)
        return moving || rest.atStation || rest.arranging || rest.yarn?.ball.moving == true
            || rest.wand?.interested == true || rest.garden?.visit != nil
    }

    // Use the existing app tick for the whole interaction. Drawing the actor
    // in this transaction avoids a second callback lagging behind its position.
    func tick(_ now: Double) {
        guard now > lastTick, animating || now - lastTick >= 1.0 / 24 - 0.001 else { return }
        lastTick = now
        panel.pond.tick(now)
        guard let keyboard else { return }
        rest.syncActor()
        if rest.walkWindow.isVisible { rest.walkWindow.contentView?.displayIfNeeded() }
        let outside = rest.away || rest.atStation
        if outside != ownsCat {
            ownsCat = outside
            if outside { keyboard.catView.physics.catAway = true }
            else { keyboard.catView.physics.landBackInSeat() }
            keyboard.catView.needsDisplay = true
        }
    }

    func close() {
        if let globalMoves { NSEvent.removeMonitor(globalMoves); self.globalMoves = nil }
        if let localMoves { NSEvent.removeMonitor(localMoves); self.localMoves = nil }
        keyboard?.catView.resetDesktopHover()
        NotificationCenter.default.removeObserver(self)
        for id in Furniture.allCases { rest.layout?.panel(id)?.orderOut(nil) }
        rest.paperToy?.window.orderOut(nil)
        rest.garden?.butterflyWindow.orderOut(nil)
        rest.wand?.shadowWindow.orderOut(nil)
        rest.walkWindow.orderOut(nil)
        panel.orderOut(nil)
        keyboard?.catView.physics.desktopHomeActive = false
        keyboard?.catView.needsDisplay = true
        if ownsCat { keyboard?.catView.physics.landBackInSeat() }
        ownsCat = false
        panel.pond.pondMenu = nil
        onClose = nil
    }
    @objc func useLitter() { rest.callLitter() }
    @objc func drink() { rest.callFountain() }
    @objc func tunnel() { rest.callTunnel() }
    @objc func scratch() { rest.callScratch() }
    @objc func climb() { rest.callTree(sleep: false) }
    @objc func treeNap() { rest.callTree(sleep: true) }
    @objc func recallWand() { rest.wand?.reset(); rest.layout?.remember(.wand) }
    @objc func water() { rest.garden?.water() }
    @objc func recallYarn() { rest.yarn?.reset(); rest.layout?.remember(.yarn) }
    @objc func nap() { rest.toggle() }
    @objc func reposition() {
        rest.layout?.displaysChanged()
        rest.yarn?.updateScreen()
        rest.wand?.updateScreen()
        if let screen = panel.screen ?? NSScreen.main { panel.pond.place(panel.frame.origin, screen) }
    }
    @objc func hunt() { panel.pond.action(.box) }
    @objc func toggle() { panel.pond.action(.bowl) }
    @objc func reset() {
        for id in Furniture.allCases { rest.detach(id) }
        if let v = NSScreen.main?.visibleFrame { panel.setFrameOrigin(point(v.minX + 18, v.minY + 1)) }
        rest.reset()
        rest.yarn?.reset()
        rest.garden?.reset()
        rest.dish?.reset()
        rest.tree?.reset()
        rest.scratch?.reset()
        rest.tunnel?.reset()
        rest.fountain?.reset()
        rest.litter?.reset()
        rest.wand?.reset()
        rest.layout?.resetPositions()
    }
    @objc func quit() {
        if let onClose { onClose() }
        else if keyboard == nil { NSApp.terminate(nil) }
    }
}
