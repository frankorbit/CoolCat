import AppKit

/// Driven by the same monotonic clock as fishing. Only crossing touchdown emits a save.
struct DesktopMouse {
    var castle = false
    enum Stage { case idle, rustle, peek, hiding, leap, outcome, returning }
    private(set) var stage = Stage.idle
    private(set) var start: TimeInterval
    private(set) var nextVisit: TimeInterval
    private(set) var spontaneous = false
    private var retry = false
    private(set) var caught = false
    private(set) var side: CGFloat = 1
    private(set) var speed: Double = 1
    private static let landing = 0.94
    private static let rustle = 0.55
    var engaged: Bool { stage == .leap || stage == .outcome || stage == .returning }
    init(now: TimeInterval) {
        start = now
        nextVisit = now + .random(in: 6...11)
    }
    mutating func rest(_ now: TimeInterval) {
        stage = .idle
        start = now
        nextVisit = now + .random(in: 24...55)
    }
    mutating func lookForMouse(at now: Double) {
        guard stage == .idle else { return }
        invite(now, spontaneous: true)
    }
    private mutating func invite(_ now: TimeInterval, spontaneous: Bool) {
        stage = .rustle
        self.spontaneous = spontaneous
        start = now
        side = Bool.random() ? 1 : -1
        speed = .random(in: 0.86...1.14)
    }
    mutating func tap(at now: TimeInterval, first: Bool, roll: Int = .random(in: 0..<100)) {
        switch stage {
        case .idle, .hiding: invite(now, spontaneous: false)
        case .peek:
            stage = .leap
            start = now
            caught = first || retry || roll >= 20
        default: break
        }
    }
    mutating func step(at now: TimeInterval, allowVisit: Bool) -> Bool? {
        let age = now - start
        switch stage {
        case .idle:
            if allowVisit && now >= nextVisit { invite(now, spontaneous: true) }
        case .rustle:
            if age >= Self.rustle {
                stage = .peek
                start = now
            }
        case .peek:
            if age > (spontaneous ? 5.5 : 14) {
                stage = .hiding
                start = now
            }
        case .hiding:
            if age > 0.26 { rest(now) }
        case .leap:
            if age >= Self.landing {
                stage = .outcome
                start = now
                retry = !caught
                return caught
            }
        case .outcome:
            if age >= 1.42 {
                stage = .returning
                start = now
            }
        case .returning:
            if age >= 0.98 { rest(now) }
        }
        return nil
    }
    func reveal(_ now: Double, reduced: Bool) -> CGFloat {
        switch stage {
        case .rustle: return reduced ? 0 : ease((now - start - 0.26) / 0.29)
        case .peek: return 1
        case .hiding: return reduced ? 0 : 1 - ease((now - start) / 0.26)
        default: return 0
        }
    }
    func peekPoint(_ now: Double, reduced: Bool) -> P {
        let sway = reduced ? 0 : sin((now - start) * speed * 4) * 1.8
        return point(255 + side * 9, 156 - reveal(now, reduced: reduced) * (castle ? 58 : 36) + sway)
    }
    struct Cat {
        var x: CGFloat = 150
        var height: CGFloat = 0
        var pose: RoamPose = .sit
        var facing: CGFloat = 1
        var progress: CGFloat = 0
        func walker(_ t: CGFloat) -> CatRenderer.WalkerPose {
            CatRenderer.WalkerPose(
                pose: pose, phase: progress * 6 * .pi, facing: facing, air: progress, time: t,
                blink: false, hunting: true, tap: progress, crouchProgress: pose == .crouch ? progress : nil,
                landProgress: pose == .land ? progress : nil)
        }
    }
    func cat(_ now: Double, reduced: Bool) -> Cat {
        let age = max(0, now - start)
        if reduced { return Cat(x: stage == .outcome ? 346 : 150) }
        switch stage {
        case .peek: return Cat(pose: .crouch, progress: 0.36 + 0.06 * sin(age * 4))
        case .leap:
            if age < 0.28 { return Cat(pose: .crouch, progress: 0.36 + 0.64 * ease(age / 0.28)) }
            let u = min(1, (age - 0.28) / (Self.landing - 0.28))
            return Cat(x: 150 + 196 * u, height: 4 * (castle ? 108 : 88) * u * (1 - u), pose: .air, progress: u)
        case .outcome:
            if age < 0.22 { return Cat(x: 346, pose: .land, progress: age / 0.22) }
            if caught && age < 0.94 { return Cat(x: 346, pose: .knockTap, progress: (age - 0.22) / 0.72) }
            return Cat(x: 346)
        case .returning:
            let u = ease(age / 0.98)
            return Cat(x: 346 - 196 * u, pose: .run, facing: -1, progress: u)
        default: return Cat()
        }
    }
}

extension WaterArt {
    private func fold(_ points: [P], _ fillColor: Int, _ edge: Int = 0x774123, _ width: CGFloat = 1.2) {
        c.addLines(between: points)
        c.closePath()
        c.setFillColor(A.color(fillColor).cgColor)
        c.setStrokeColor(A.color(edge).cgColor)
        c.setLineWidth(width)
        c.drawPath(using: .fillStroke)
    }
    func cardboard(_ game: DesktopMouse, now: Double, reduced: Bool, hover: Bool) {
        let age = max(0, now - game.start)
        let shaking = game.stage == .rustle && !reduced
        let angle = shaking ? sin(age * 44) * 0.048 * (1 - ease(age / 0.55)) : 0
        let lift = shaking ? abs(sin(age * 22)) * 5 : 0
        let open = game.reveal(now, reduced: reduced)
        ellipse(oval(258, 190, 50, 5), 0x201e33, 0.23)
        c.saveGState()
        c.setLineJoin(.round)
        c.translateBy(x: 258, y: 190)
        c.rotate(by: angle)
        c.translateBy(x: -258, y: -190)
        if hover { c.setShadow(offset: .zero, blur: 5, color: A.color(0xffdd75, 0.8).cgColor) }
        fold([point(240, 127), point(295, 129), point(301, 115 - lift), point(246, 112 - lift)], 0xe6a45d)
        fold([point(218, 133), point(238, 122), point(295, 123), point(280, 137)], 0x6b361d)
        fold([point(237, 122), point(295, 123), point(291, 134), point(239, 134)], 0x955026, 0x734220, 0.8)
        c.setShadow(offset: .zero, blur: 0, color: nil)
        if open > 0 {
            let p = game.peekPoint(now, reduced: reduced)
            c.saveGState()
            c.clip(to: R(x: 221, y: 72, width: 73, height: 63))
            A.sprite(7, oval(p.x, p.y, 25, 25), flip: true)
            c.restoreGState()
        }
        // Left wall, front panel, rolled edge and flaps of a well-loved shipping carton.
        fold([point(216, 132), point(235, 137), point(235, 191), point(216, 183)], 0xbd733e)
        fold([point(235, 136), point(296, 130), point(296, 185), point(235, 191)], 0xf0ad63)
        fold([point(216, 132), point(235, 136), point(246, 124), point(237, 122)], 0xbd7943)
        fold([point(216, 132), point(235, 136), point(222, 145 + lift), point(202, 139 + lift)], 0xf5bc76)
        fold([point(296, 130), point(295, 123), point(308, 129 - lift), point(311, 141 - lift)], 0xe59951)
        fold([point(235, 136), point(296, 130), point(290, 143 + lift), point(229, 150 + lift)], 0xffce8b)
        line(point(232, 148 + lift), point(288, 142 + lift), point(260, 145 + lift), 0xc6854b, 1)
        fold(
            [
                point(252, 135), point(265, 134), point(259, 146 + lift), point(256, 145 + lift),
                point(252, 148 + lift), point(246, 148 + lift),
            ], 0xffdfaa, 0xcf9159, 0.6)
        fold([point(239, 184), point(253, 183), point(253, 189), point(239, 190)], 0xffdc9a, 0xd79354, 0.5)
        A.symbol("pawprint.fill", oval(247, 162, 7, 7), A.color(0x934825))
        let hole = NSBezierPath()
        hole.move(to: point(259, 188))
        hole.line(to: point(259, 170))
        hole.curve(to: point(286, 168), controlPoint1: point(259, 151), controlPoint2: point(286, 149))
        hole.line(to: point(286, 186))
        hole.close()
        A.color(0x502d22).setFill()
        hole.fill()
        A.color(0x9f552e).setStroke()
        hole.lineWidth = 1.7
        hole.stroke()
        line(point(263, 185), point(265, 162), point(261, 167), 0x854527, 1.6)
        for x in [221.0, 227.0] {
            line(point(x, 174), point(x, 164), point(x, 167), 0x754027, 1.3)
            fold([point(x - 2, 165), point(x, 161), point(x + 2, 166)], 0x754027, 0x754027, 0.5)
        }
        if game.stage == .rustle && open < 0.3 {
            ellipse(oval(271, 175, 1.6, 2.4), 0xffea98)
            ellipse(oval(279, 174, 1.6, 2.4), 0xffea98)
        }
        c.restoreGState()
        if game.stage == .peek {
            for i in 0...2 {
                let j = CGFloat(i)
                let x = game.peekPoint(now, reduced: reduced).x + 24
                line(
                    point(x + j * 2, 94 + j * 5), point(x + 5 + j * 5, 86 + j * 8), point(x + 3 + j * 3, 90 + j * 6.5),
                    0x945325, 3.7)
                line(
                    point(x + j * 2, 94 + j * 5), point(x + 5 + j * 5, 86 + j * 8), point(x + 3 + j * 3, 90 + j * 6.5),
                    0xffcd55, 2.2)
            }
        }
    }
    func fleeingMouse(_ game: DesktopMouse, now: Double, reduced: Bool, inset: CGFloat = 0) {
        let age = max(0, now - game.start)
        if game.stage == .leap {
            let u = reduced ? 0 : min(1, age / 0.54)
            let dash = reduced ? 0 : ease((age - 0.54) / 0.4)
            let x = (255 + game.side * 9) * (1 - u) + (336 - inset) * u + (game.caught ? 45 : 100) * dash
            let y = 120 + 55 * u - 4 * 42 * u * (1 - u) - abs(sin(dash * 3 * .pi)) * 4
            c.saveGState()
            if !game.caught { c.setAlpha(1 - ease((dash - 0.55) / 0.45)) }
            if u > 0.76 { ellipse(oval(x, 189, 13, 3), 0x2f253c, 0.22) }
            A.sprite(7, oval(x, y, 20, 20))
            c.restoreGState()
        } else if game.stage == .outcome {
            c.saveGState()
            if game.caught {
                c.setAlpha(reduced ? 1 : 1 - ease((age - 0.82) / 0.28))
                A.sprite(7, oval(384 - inset, 175, 19, 19), flip: true)
                for i in 0..<3 {
                    let angle = CGFloat(i) * 2.094 + (reduced ? 0 : age * 5)
                    A.symbol("star.fill", oval(385 - inset + cos(angle) * 14, 150 + sin(angle) * 5, 4, 4), A.accent)
                }
            } else {
                for i in 0..<4 {
                    let x = 374 - inset + CGFloat(i) * 12
                    A.symbol(
                        "pawprint.fill", oval(x, i % 2 == 0 ? 185 : 175, 5, 5), A.color(0xe8a451, 1 - 0.15 * CGFloat(i))
                    )
                }
            }
            c.restoreGState()
        }
    }
}
