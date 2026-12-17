import CoreGraphics
import Foundation
import CoreText

/// Pose 01. The neck, chest, and tail share a clock but have independent pivots.
/// Coordinates are in a 1254-unit square, y down. No bitmap data or app state.
struct SiameseIdle {
    static let duration: CGFloat = 8
    private let g: CGContext
    private let skin: VectorCatSkin
    private let reaction: Interaction
    private let t: CGFloat
    private let typing: SiameseTyping.Pose
    private let pet: SiamesePetting.Pose
    private let nuzzle: SiameseNuzzle.Pose
    private let yawn: SiameseYawn.Pose
    private let lick: SiameseLickPaw.Pose
    private let knead: SiameseKnead.Pose
    private let motion: SiameseIdleMotion.Pose
    private let lookAround: SiameseLookAround.Pose
    private let stretch: SiameseStretch.Pose
    private var phase: CGFloat { t * (2 * .pi / Self.duration) }
    private let ink = 0x422126
    private let space = CGColorSpace(name: CGColorSpace.sRGB)!

    @discardableResult
    static func draw(
        in context: CGContext, bounds: CGRect, time: CGFloat, skin: VectorCatSkin = .siamese, typing: SiameseTyping.Pose = .init(),
        pet: SiamesePetting.Pose = .init(), nuzzle: SiameseNuzzle.Pose = .init(),
        yawn: SiameseYawn.Pose = .init(), stretch: SiameseStretch.Pose = .init(),
        lookAround: SiameseLookAround.Pose = .init(), knead: SiameseKnead.Pose = .init(),
        lick: SiameseLickPaw.Pose = .init(), motion: SiameseIdleMotion.Pose = .init(),
        cursor: CGPoint? = nil, deskOnly: Bool = false, measureHead: Bool = false, reaction: Interaction = .init(),
        keyboard: KeyboardTheme = .classicMilk, showLegends: Bool = false, keyGlow: [PhysicalKey: CGFloat] = [:]
    ) -> CGPoint? {
        let devicePoint = cursor.map { context.convertToDeviceSpace($0) }
        let scale = min(bounds.width, bounds.height) / 1254
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: bounds.midX - 627 * scale, y: bounds.midY - 627 * scale)
        context.scaleBy(x: scale, y: scale)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        let contact = devicePoint.map { context.convertToUserSpace($0) }
        let clock = time.truncatingRemainder(dividingBy: duration)
        let pose = Self(g: context, skin: skin, reaction: reaction, t: clock < 0 ? clock + duration : clock, typing: typing, pet: pet,
                        nuzzle: nuzzle, yawn: yawn, lick: lick, knead: knead, motion: motion,
                        lookAround: motion.look != .init() ? motion.look : lookAround, stretch: stretch)
        if measureHead {
            context.saveGState()
            pose.positionHead()
            let center = context.convertToDeviceSpace(CGPoint(x: 522, y: 454))
            context.restoreGState()
            let point = context.convertToUserSpace(center)
            return CGPoint(x: bounds.midX + (point.x - 627) * scale,
                           y: bounds.midY + (point.y - 627) * scale)
        }
        if deskOnly {
            pose.drawDesk(keyboard, showLegends: showLegends, keyGlow: keyGlow)
            return nil
        }
        if skin == .tiger { pose.cubBody() } else { pose.drawBody() }
        let (touched, lip) = pose.drawHead(devicePoint)
        pose.drawDesk(keyboard, showLegends: showLegends, keyGlow: keyGlow)
        pose.drawBackFoot()
        pose.drawPaws()
        if let lip {
            let contact = context.convertToUserSpace(lip)
            if lick.tongue > 0 { pose.drawLick(from: contact) }
            pose.drawInteraction(lip: contact)
        }
        if pet.heart > 0 { pose.drawHeart(pet.heart) }
        else if motion.heart > 0 { pose.drawHeart(motion.heart) }
        return touched ? contact : nil
    }

    // Timings in seconds. Zero velocity at the ends lets a short reflex
    // overlap a slower settling motion without a hitch at the loop boundary.
    private func pulse(_ start: CGFloat, _ peak: CGFloat, _ release: CGFloat, _ end: CGFloat) -> CGFloat {
        guard t > start && t < end else { return 0 }
        let u = min(1, (t - start) / (peak - start), (end - t) / (end - release))
        return u * u * (3 - 2 * u)
    }

    private var breath: CGFloat { sin(3 * phase + 0.27 * sin(phase)) + 0.10 * sin(6 * phase) }
    private var alert: CGFloat { pulse(0.64, 0.89, 1.75, 2.92) }
    private var perk: CGFloat { pulse(0.85, 1.40, 2.48, 3.35) }
    private var tilt: CGFloat { pulse(2.87, 3.49, 4.37, 5.55) }
    private var blink: CGFloat {
        pulse(2.64, 2.73, 2.77, 2.94) + pulse(5.61, 5.79, 5.86, 6.18)
    }

    // The eyes acquire a target first, then counter-rotate as the neck catches up.
    private var gaze: CGPoint {
        let left = pulse(0.61, 0.73, 2.65, 2.78)
        let right = pulse(2.73, 2.91, 4.21, 4.42)
        let x = -26 * left + 9 * perk + 23 * right - 6 * tilt
        let y = -3 * left + 6 * pulse(1.80, 1.96, 2.62, 2.76) + 10 * right
        let idleY = y + 9 * pulse(4.25, 4.42, 5.58, 5.86)
        let track = 4 * (typing.right.reach - typing.left.reach)
        let dx = x + (12 + track - x) * typing.eyes
        let dy = idleY + (23 - idleY) * typing.eyes
        let glance = max(0, nuzzle.lift - nuzzle.peek)
        let targetX = -4 - 14 * glance
        let targetY = 7 * nuzzle.lift - 14 * nuzzle.peek
        let lookX = dx + (targetX - dx) * nuzzle.attention
        let lookY = dy + (targetY - dy) * nuzzle.attention
        return pt(lookX + (-6 - lookX) * stretch.focus,
                  lookY + (18 - lookY) * stretch.focus - 18 * stretch.bow + 21 * stretch.eyes)
    }

    private var roll: CGFloat {
        let settle = pulse(1.09, 1.34, 1.34, 1.75) + pulse(2.07, 2.33, 2.33, 2.72)
        let idle = -0.245 * perk - 0.032 * settle + 0.092 * tilt + 0.013 * sin(phase * 2)
        let base = idle + (-0.20 - idle) * typing.attention + 0.014 * (typing.right.pressure - typing.left.pressure)
        let normal = base + (-0.21 - base) * pet.lift + 0.145 * pet.lean
        let resting = normal + (0.038 - normal) * nuzzle.attention - 0.47 * nuzzle.tuck
            - 0.18 * nuzzle.rub + 0.10 * nuzzle.peek
        let sleepy = -0.14 + 0.11 * yawn.nod - 0.215 * yawn.chin - 0.025 * yawn.flick
        let angle = resting + (sleepy - resting) * yawn.attention
        let normalRoll = angle * (1 - lookAround.attention) + lookAround.roll + (-0.10 - angle) * stretch.focus + 0.078 * stretch.bow
            + 0.025 * stretch.press + 0.075 * stretch.settle
        let baseRoll = normalRoll + (-0.235 - normalRoll) * knead.focus + 0.125 * knead.rock
        return baseRoll + (-0.24 - baseRoll) * lick.focus + 0.26 * lick.curl
            + 0.083 * lick.bow - 0.19 * lick.peek
    }

    private var lift: CGFloat {
        let idle = 15 * perk - 13 * tilt + 5 * pulse(0.97, 1.26, 1.26, 1.69)
        let base = 7 * breath - 9 * blink + idle - (idle + 40) * typing.attention - 6 * typing.impact
        let normal = base + (26 + 5 * breath - base) * pet.lift
        let lean = 60 * nuzzle.tuck + 29 * nuzzle.rub - 12 * nuzzle.peek
        let resting = normal + (-15 + 5 * breath - normal) * nuzzle.attention - lean - 9 * nuzzle.settle
        let rise = 37 * yawn.chin - 39 * yawn.nod + 3 * breath
        let leanDown = stretch.drop + 20 * stretch.near + 35 * stretch.bow
        let normalLift = resting + (rise - resting) * yawn.attention - leanDown + 7 * stretch.settle
        let height = normalLift * (1 - lookAround.attention) + (5 * breath - 12) * lookAround.attention - 34 * lookAround.pitch
        let level = height - 22 * motion.affection + (4 * breath - 24 - height) * knead.focus - 25 * knead.nod
        return level + (4 * breath - 14 - level) * lick.focus - 18 * lick.curl - 21 * lick.bow + 11 * lick.peek
    }

    private func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    private func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
        let v = [16, 8, 0].map { CGFloat((rgb >> $0) & 255) / 255 }
        return CGColor(colorSpace: space, components: v + [alpha])!
    }
    private func path(_ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        let p = CGMutablePath()
        p.move(to: pt(x, y))
        return p
    }
    private func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil)
    }
    private func fill(_ p: CGPath, _ rgb: Int, _ alpha: CGFloat = 1) {
        g.addPath(p)
        g.setFillColor(color(rgb, alpha))
        g.fillPath()
    }
    private func line(_ p: CGPath, _ rgb: Int, _ width: CGFloat) {
        g.addPath(p)
        g.setLineWidth(width)
        g.setStrokeColor(color(rgb))
        g.strokePath()
    }
    private func clip(_ p: CGPath, _ draw: () -> Void) {
        g.saveGState()
        g.addPath(p)
        g.clip()
        draw()
        g.restoreGState()
    }
    private func shade(_ p: CGPath, _ colors: [Int], _ a: CGPoint, _ b: CGPoint) {
        let ramp = CGGradient(colorsSpace: space, colors: colors.map { color($0) } as CFArray, locations: nil)!
        clip(p) {
            g.drawLinearGradient(
                ramp, start: a, end: b, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }

    // The shoulder rotates forward as the elbow leaves the desk. The cheek
    // pushes the ruff a little farther back on each stroke.
    private var shoulderRoll: CGFloat {
        let reach = reaction.touchFace ? 1.8 * reaction.left : 0
        let v = min(1, max(reach, nuzzle.lift * 1.65, motion.reach * 2.75, motion.lift * 1.42))
        return v * v * (3 - 2 * v)
    }

    // Sweep a rounded, tapered tail along a moving spine. The middle key
    // straightens the tip before its curl changes direction.
    private func drawStretchTail() {
        let h = stretch.hips
        let lift = stretch.tail
        let bend = stretch.curl
        let sweep = stretch.sweep
        let dx = (34 * sin(phase * 2) - 39 * pulse(1.19, 1.72, 1.87, 2.89)) * (1 - lift)
        let dy = (23 * (1 - cos(phase)) + 9 * sin(phase * 3) - 50 * pulse(1.38, 1.83, 1.83, 2.57)) * (1 - lift)
        func key(_ rising: CGPoint, _ up: CGPoint, _ hook: CGPoint) -> CGPoint {
            let first = min(1, bend * 2), last = max(0, bend * 2 - 1)
            let a = first * first * (3 - 2 * first), b = last * last * (3 - 2 * last)
            return pt(rising.x + (up.x - rising.x) * a + (hook.x - up.x) * b + 19 * sweep,
                      rising.y + (up.y - rising.y) * a + (hook.y - up.y) * b + 8 * sweep)
        }
        let p0 = pt(944, 952 - 370 * h)
        // On the way down the base folds first, leaving the tip to follow.
        let fold = max(0, lift - h)
        let p1 = pt(1138 - 27 * h + 19 * fold, 912 - 403 * h + 62 * fold)
        let p2 = key(pt(1197 + dx * 0.3 - 65 * lift, 773 + dy * 0.3 - 348 * lift + 210 * fold), pt(1148, 347), pt(1081, 378))
        let p3 = key(pt(1055 + dx * 0.75 - 62 * fold, 626 + dy * 0.65 - 271 * lift + 32 * fold), pt(1110, 243), pt(1057, 256))
        let p4 = key(pt(951 + dx - 92 * fold, 518 + dy - 268 * lift), pt(1083, 166), pt(1035, 144))
        let p5 = key(pt(1044 + dx - 55 * fold, 426 + dy - 262 * lift), pt(1040, 133), pt(943, 65))
        let p6 = key(pt(1113 + dx - 29 * fold, 477 + dy - 264 * lift), pt(1020, 106), pt(865, 98))
        let p7 = key(pt(1139 + dx, 496 + dy - 258 * lift), pt(1012, 96), pt(837, 110))
        let p8 = key(pt(1146 + dx, 519 + dy - 251 * lift), pt(1005, 99), pt(820, 148))
        let p9 = key(pt(1146 + dx, 539 + dy - 248 * lift), pt(1000, 95), pt(831, 175))
        sweepTail(p0, p1, p2, p3, p4, p5, p6, p7, p8, p9, lift: lift, bend: bend)
    }

    private func drawWatchedTail(x: CGFloat, y: CGFloat, curl: CGFloat) {
        let up = motion.rise, hook = motion.hook, dip = motion.dip
        let flick = motion.twitch
        func key(_ resting: CGPoint, _ high: CGPoint, _ bent: CGPoint) -> CGPoint {
            pt(resting.x + (high.x - resting.x) * up + (bent.x - high.x) * hook,
               resting.y + (high.y - resting.y) * up + (bent.y - high.y) * hook)
        }
        let tip = motion.tip
        let end = pt(1146 + x - curl, 539 + y)
        let last = pt(end.x + (tip.x - end.x) * up, end.y + (tip.y - end.y) * up)
        let p0 = pt(944, 952)
        let p1 = pt(1138 - 7 * up, 912 - 27 * up)
        let p2 = key(pt(1197 + x * 0.3, 773 + y * 0.3), pt(1173, 742), pt(1177, 734))
        let p3 = key(pt(1055 + x * 0.75, 626 + y * 0.65), pt(1130, 590), pt(1156, 562))
        let p4 = key(pt(951 + x, 518 + y), pt(1105, 501), pt(1141, 399))
        let p5 = key(pt(1044 + x, 426 + y), pt(1131, 408), pt(1093, 295))
        let p6 = key(pt(1113 + x, 477 + y), pt(1128, 343), pt(1001, 339))
        let p7 = pt(p6.x + 0.40 * (p6.x - p5.x), p6.y + 0.40 * (p6.y - p5.y))
        let p8 = key(pt(1146 + x - curl, 519 + y), pt(1118, 270), pt(951, 391))
        func lower(_ p: CGPoint, _ dx: CGFloat, _ dy: CGFloat) -> CGPoint {
            pt(p.x + dx * dip - 8 * flick, p.y + dy * dip + 8 * flick)
        }
        sweepTail(p0, p1, p2, lower(p3, 22, 69), lower(p4, 27, 103),
                  lower(p5, 60, 139), lower(p6, 72, 138), lower(p7, 78, 141),
                  lower(p8, 85, 142), last, lift: up, bend: hook)
    }

    private func sweepTail(
        _ p0: CGPoint, _ p1: CGPoint, _ p2: CGPoint, _ p3: CGPoint, _ p4: CGPoint,
        _ p5: CGPoint, _ p6: CGPoint, _ p7: CGPoint, _ p8: CGPoint, _ p9: CGPoint,
        lift: CGFloat, bend: CGFloat
    ) {
        var inner = [CGPoint](), outer = [CGPoint]()
        func section(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ from: CGFloat, _ to: CGFloat) {
            for n in 0...24 where n > 0 || inner.isEmpty {
                let t = CGFloat(n) / 24, v = 1 - t
                let u = v * v, w = t * t
                let x = u * v * a.x + 3 * u * t * b.x + 3 * v * w * c.x + w * t * d.x
                let y = u * v * a.y + 3 * u * t * b.y + 3 * v * w * c.y + w * t * d.y
                let tx = u * (b.x - a.x) + 2 * v * t * (c.x - b.x) + w * (d.x - c.x)
                let ty = u * (b.y - a.y) + 2 * v * t * (c.y - b.y) + w * (d.y - c.y)
                let scale = (from * v + to * t) / max(1, hypot(tx, ty))
                inner.append(pt(x + ty * scale, y - tx * scale))
                outer.append(pt(x - ty * scale, y + tx * scale))
            }
        }
        let middle = motion.rise > 0 ? 43 + lift + 4 * bend : 35 + 9 * lift + 14 * bend
        let radius = motion.rise > 0 ? 20 + 25 * lift + bend : 20 + 25 * lift + 13 * bend
        section(p0, p1, p2, p3, 60, 39 + 14 * lift)
        section(p3, p4, p5, p6, 39 + 14 * lift, middle)
        section(p6, p7, p8, p9, middle, radius)
        let shape = CGMutablePath()
        shape.addLines(between: inner)
        for dot in outer.reversed() { shape.addLine(to: dot) }
        shape.closeSubpath()
        // Near a reversal the inner edge can fold back over itself. Sweep
        // round cross-sections over the tip so it keeps its volume even if
        // the tangent vanishes. Use the same winding as the outline.
        for index in 44..<inner.count {
            let a = inner[index], b = outer[index]
            let center = pt((a.x + b.x) / 2, (a.y + b.y) / 2)
            let t = CGFloat(index - 48) / 24
            let width = t < 0 ? hypot(b.x - a.x, b.y - a.y) / 2
                : middle * (1 - t) + radius * t
            shape.move(to: pt(center.x + width, center.y))
            shape.addArc(center: center, radius: width, startAngle: 0, endAngle: .pi * 2, clockwise: false)
            shape.closeSubpath()
        }
        let top = min(inner.map(\.y).min()!, outer.map(\.y).min()!)
        // Outline behind the fill keeps the inside of a tight curl seamless.
        line(shape, ink, 6)
        shade(shape, skin.ramp(.tail, [0x673b36, 0x43252b, 0x5f3536, 0x381c28]), pt(1022, top), pt(995, p0.y))
        clip(shape) {
            if skin == .tiger {
                let spine = CGMutablePath()
                spine.move(to: p0)
                spine.addCurve(to: p3, control1: p1, control2: p2)
                spine.addCurve(to: p6, control1: p4, control2: p5)
                spine.addCurve(to: p9, control1: p7, control2: p8)
                skin.tailRings(g, line: spine, radius: 65)
            }
            let edge = CGMutablePath()
            edge.addLines(between: bend < 0.5 ? Array(inner[26...49]) : Array(outer[32...64]))
            g.saveGState()
            g.setAlpha(abs(2 * bend - 1))
            line(edge, 0xffce77, 18)
            g.restoreGState()
        }
    }

    // The two back feet are close in perspective. The nearer paw is exposed
    // by the rising thigh while the other peeks out from behind it.
    private func drawPlantedFoot(_ h: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 115 * (h - 1), y: 18 * h)
        let ankle = path(823, 920).q(918, 823, 936, 689).l(1073, 738)
            .c(1077, 792, 1055, 804, 1065, 895).q(1086, 933, 1051, 957)
            .q(1039, 971, 1019, 969).q(1002, 981, 979, 971).q(929, 975, 925, 953)
            .q(846, 961, 823, 920).z
        shade(ankle, skin.ramp(.coat, [0xb46c53, 0x683732, 0x341e26]), pt(1016, 757), pt(1009, 951))
        if skin == .tiger {
            clip(ankle) {
                fill(path(880, 919).q(981, 816, 1097, 910).l(1100, 990).l(880, 990), 0xfff9e5)
            }
        }
        line(ankle, ink, 4)
        line(path(917, 951).q(922, 891, 974, 894).q(1033, 873, 1067, 911), 0x301720, 3)
        fill(path(934, 944).q(931, 890, 989, 891).q(1045, 884, 1055, 946)
            .q(982, 985, 934, 944), 0x7b4037, 0.38)
        line(path(977, 971).q(956, 939, 972, 912), 0x301620, 4)
        line(path(1018, 969).q(1033, 944, 1017, 909), 0x301620, 4)
    }

    private func drawRestingTail() {
        // Tail flex increases towards its free end, keeping the root under the haunch.
        let flick = pulse(1.38, 1.83, 1.83, 2.57) + 0.63 * pulse(4.19, 4.50, 4.50, 5.10)
        let x = reaction.tail * 19 + 34 * sin(phase * 2) - 39 * pulse(1.19, 1.72, 1.87, 2.89)
        let y = 23 * (1 - cos(phase)) + 9 * sin(phase * 3) - 50 * flick - pet.lift * 31
        let curl = 17 * lick.peek + 19 * nuzzle.follow + 22 * pet.lift + 34 * flick - 16 * pulse(1.85, 2.27, 2.27, 2.98)
        // Blend the hand-inked rim into the swept tail only at the idle key.
        if motion.rise > 0 {
            let weight = min(1, motion.rise * 24)
            g.saveGState()
            if weight < 1 {
                g.setAlpha(min(1, 2 * weight))
                g.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            drawWatchedTail(x: x, y: y, curl: curl)
            if weight < 1 { g.endTransparencyLayer() }
            g.restoreGState()
            if weight == 1 { return }
        }
        g.saveGState()
        defer { g.restoreGState() }
        let remaining = min(1, 2 - motion.rise * 48)
        if remaining < 1 {
            g.setAlpha(remaining)
            g.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        defer { if remaining < 1 { g.endTransparencyLayer() } }
        let tip = path(949, 934)
            .c(1127, 849, 1116 + x * 0.28, 721 + y * 0.3, 1024 + x * 0.7, 636 + y * 0.62)
            .c(893 + x, 514 + y, 1019 + x, 380 + y, 1125 + x, 441 + y)
            .c(1170 + x, 464 + y, 1194 + x - curl, 532 + y, 1164 + x - curl, 552 + y)
            .c(1155 + x - curl, 560 + y, 1137 + x - curl, 564 + y, 1130 + x - curl, 553 + y)
            .c(1127 + x - curl, 517 + y, 1073 + x, 505 + y, 1057 + x, 541 + y)
            .c(1047 + x, 567 + y, 1064 + x, 596 + y, 1095 + x * 0.8, 627 + y * 0.7)
            .c(1247 + x * 0.3, 772 + y * 0.3, 1191, 987, 1000, 1007).z
        shade(tip, skin.ramp(.tail, [0x663b35, 0x42262b, 0x603535, 0x37212b]), pt(1110, 437 + y), pt(1014, 978))
        clip(tip) {
            if skin == .tiger {
                let spine = path(944, 952)
                    .c(1138,912,1197 + x*0.3,773 + y*0.3,1055 + x*0.75,626 + y*0.65)
                    .c(951 + x,518 + y,1044 + x,426 + y,1113 + x,477 + y)
                    .c(1139 + x,496 + y,1146 + x - curl,519 + y,1146 + x - curl,539 + y)
                skin.tailRings(g, line: spine, radius: 64)
            }
            fill(
                path(1026 + x, 450 + y).l(1210 + x, 396 + y).l(1160 + x, 465 + y)
                    .c(1141 + x, 449 + y, 1094 + x, 456 + y, 1083 + x, 478 + y)
                    .c(1037 + x, 502 + y, 1012 + x, 568 + y, 1093 + x, 633 + y)
                    .c(1010 + x, 583 + y, 978 + x, 500 + y, 1026 + x, 450 + y), 0x391e29, 0.32)
            fill(
                path(1018, 881).c(1112, 900, 1176, 777, 1162, 740)
                    .c(1223, 910, 1090, 1013, 1020, 1015), 0x311c29, 0.32)
            line(path(966 + x, 560 + y).c(960 + x, 470 + y, 1050 + x, 410 + y, 1124 + x, 441 + y), 0xffcf76, 10)
        }
        line(tip, ink, 3)
    }

    private func drawBody() {
        let light = SiameseLight(g)
        light.shadow(722, 998, 462, 44, 0.35)
        light.shadow(885, 984, 206, 29, 0.41 * (1 - stretch.hips))
        if stretch.tail > 0 || stretch.hips > 0 { drawStretchTail() }
        else { drawRestingTail() }

        // Expand the ribcage around the planted forelegs.
        g.saveGState()
        g.translateBy(x: 0, y: 992)
        g.concatenate(
            CGAffineTransform(
                a: 1, b: 0, c: (0.026 * perk - 0.016 * tilt) * (1 - lookAround.attention) + 0.034 * nuzzle.tuck - 0.074 * lookAround.shoulder,
                d: 1 + 0.017 * breath - 0.078 * nuzzle.tuck - 0.054 * nuzzle.follow + 0.057 * yawn.inhale,
                tx: 0, ty: 0))
        g.translateBy(x: 0, y: -992)
        if reaction.sway != 0 || reaction.squash != 0 {
            g.translateBy(x: 0, y: 992)
            g.concatenate(CGAffineTransform(a: 1, b: 0, c: -reaction.sway / 420,
                                            d: 1 - reaction.squash, tx: 0, ty: 0))
            g.translateBy(x: 0, y: -992)
        }
        let reach = shoulderRoll
        let bunch = reach + 0.22 * nuzzle.follow
        let h = stretch.hips
        let bow = stretch.bow
        let left = stretch.leg(leading: true), right = stretch.leg(leading: false)
        let a = stretch.near, b = stretch.far
        let lx = left.wrist.x - 410, ly = left.wrist.y - 988
        let rx = right.wrist.x - 618, ry = right.wrist.y - 970
        let drop = stretch.drop - 25 * knead.stand + 21 * knead.nod + 17 * lick.bow
        let lead = left.shoulder.x - 339 + 24 * knead.rock - 22 * lick.lift
        let neck = 43 * max(0, lookAround.yaw)
        let elbow = left.elbow
        let arch = 145 * h + 94 * bow + 10 * stretch.press
        func hip(_ start: CGFloat, _ end: CGFloat) -> CGFloat { start + h * (end - start) }
        if h > 0 { drawPlantedFoot(h) }
        let groom = lick.lift
        let torso = path(312 + lead + neck, 525 + drop)
            .c(434 + lead, 503 + drop, 665 + 39 * bow, 554 - 103 * h - 7 * bow,
               hip(762, 793), 536 - 0.86 * arch)
            .c(hip(878, 894), 516 - 1.33 * arch, hip(949, 1152), 603 - 1.33 * arch,
               hip(995, 1159), 713 - 0.69 * arch)
            .c(hip(1089, 1170), hip(784, 743), hip(1077, 1043), hip(955, 807), hip(976, 931), hip(985, 862))
            .c(hip(845, 873), hip(1003, 943), hip(688, 747), hip(972, 987), 524, 1006)
        if groom > 0 {
            // The line under the arm bends around the elbow and returns
            // into the ruff instead of crossing the wrist.
            torso.l(239 + 102 * groom, 1017)
                .q(239 + 78 * groom, 1017 - 13 * groom, 239 + 79 * groom, 1017 - 70 * groom)
                .c(206 + 5 * groom, 973 - 27 * groom, 229 - 16 * groom, 899 - 75 * groom,
                   264 + lead, 853 - 80 * groom)
        } else {
            torso.l(239 + 83 * reach - 38 * a, 1017 + ly - 22 * a)
                .c(206 + 70 * reach - 28 * a, 973 + ly - 12 * a,
                   229 + 24 * reach + (elbow.x - 301) * a, 899 - 33 * bunch - 91 * knead.left.lift + (elbow.y - 955) * a,
                   264 - 5 * reach + lead - 6 * a, 853 - 28 * bunch - 5 * a - 61 * knead.left.lift)
        }
        torso
            .c(269 - 9 * reach + lead - 7 * a, 830 - 18 * bunch - 6 * a - 47 * knead.left.lift - 76 * groom,
               250 + lead + 6 * a, 819 - 12 * bunch - 6 * a - 60 * groom, 266 + lead, 755 + 0.09 * drop)
            .q(249 + lead, 767 + 0.09 * drop, 245 + lead, 789 + 0.09 * drop)
            .q(241 + lead, 739 + 0.09 * drop, 271 + lead, 716 + 0.09 * drop)
            .q(251 + lead, 723 + 0.09 * drop, 242 + lead, 711 + 0.09 * drop)
            .c(289 + lead, 719 + 0.09 * drop, 325 + lead + neck, 582 + drop, 312 + lead + neck, 525 + drop).closeSubpath()
        shade(torso, skin.ramp(.coat, [0xffe3c0, 0xe9b991, 0xc28b79, 0x9a6770]), pt(426, 607), pt(628, 1060))
        clip(torso) {
            fill(
                path(600 - 70 * h, 590 + drop * 0.80).c(813, 455 - 0.98 * arch, 959 + 83 * h, 582 - arch, 1006 + 55 * h, 748 - arch)
                    .q(900, 596, 837, 669).l(866, 623)
                    .q(797, 662, 771, 750).q(746, 798, 703, 779)
                    .q(628, 711, 600 - 70 * h, 590 + 0.80 * drop), 0xd79a79, skin != .siamese ? 0.05 : 0.59)
            skin.flank(in: g, shoulder: pt(484 + lead, 694 + drop), hip: pt(hip(932, 997), 688 - arch), depth: 162)
            // Straighten the haunch about its planted hock as the spine rises.
            g.saveGState()
            g.translateBy(x: 0, y: 984)
            g.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.13 * h, d: 1 + 0.33 * h + 0.16 * bow, tx: 49 * h, ty: -97 * h))
            g.translateBy(x: 0, y: -984)
            let thigh = path(783, 829).q(780, 702, 863, 628).l(837, 668)
                .c(889, 613, 968, 675, 998, 748).q(1077, 810, 1050, 905)
                .q(1046, 823, 1022, 793).q(1056, 910, 959, 972)
                .q(837, 1043, 803, 942).q(842, 894, 855, 874).q(792, 884, 789, 923)
                .q(767, 853, 831, 765).q(796, 784, 783, 829)
            if skin != .siamese {
                // The thigh is part of the same coat. Model its volume without
                // repainting the fur across the flexing hip.
                light.shadow(916, 972, 185, 112, 0.19)
            } else {
                shade(thigh, skin.ramp(.coat, [0xffe3bd, 0xf5c9a4, 0xc99282]), pt(836, 683), pt(989, 951))
            }
            fill(
                path(813, 1012).q(818, 929, 900, 875).l(882, 903)
                    .c(966, 829, 1011, 807, 981, 706).c(1035, 793, 986, 921, 875, 943)
                    .q(970, 946, 998, 902).l(950, 1010), 0x845268, skin != .siamese ? 0.10 : 0.34)
            fill(
                path(819, 900).q(801, 856, 837, 762).q(805, 787, 783, 822)
                    .q(785, 782, 793, 746).q(723, 849, 651, 723 + 133 * h).l(572, 1012).l(839, 1018)
                    .q(807, 942, 880, 866).q(827, 900, 818, 932), 0x855569, skin != .siamese ? 0.17 : 0.36)
            g.restoreGState()

            // A single turn from the neck around the trailing elbow to the
            // wrist. Only the underside is outlined; the shoulder opens
            // into the ruff and shares its lighting.
            let sx = right.shoulder.x - 615 + 24 * knead.rock, sy = right.shoulder.y - 650 + 8 * knead.nod
            let ex = right.elbow.x - SiameseStretch.Foreleg.restingElbow.x + 14 * knead.right.lift
            let ey = right.elbow.y - SiameseStretch.Foreleg.restingElbow.y - 89 * knead.right.lift
            let edge = path(612 + sx, 630 + sy - 62 * b)
                .c(661 + sx + 148 * b, 798 + sy - 280 * b,
                   777 + ex + 187 * b, 776 + ey - 97 * b,
                   805 + ex + 45 * b, 923 + ey - 109 * b)
                .q(818 + ex - 72 * b, 973 + ey - 33 * b,
                   864 - 380 * b, 989 + 8 * b)
            // Follow the same patch of coat from the tucked elbow out
            // to the wrist. Only its shading changes with foreshortening.
            func extend(_ tucked: CGFloat, _ open: CGFloat) -> CGFloat {
                tucked + (open - tucked) * b
            }
            let arm = path(600 + sx + 12 * b, 651 + sy - 83 * b)
                .c(641 + sx + 168 * b, 736 + sy - 218 * b, 728 + ex + 236 * b,
                   791 + ey - 112 * b, 765 + ex + 85 * b, 841 + ey - 27 * b)
                .q(798 + ex - 52 * b, 875 + ey + 65 * b, 804 - 320 * b, 924 + 73 * b)
                .q(extend(784 + ex, 460), extend(892 + ey, 1016), 757 - 330 * b, 885 + 132 * b)
                .q(717 - 315 * b, 840 + 172 * b, 635 + rx - 47 * b, 896 + 104 * b)
                .l(653 + rx - 67 * b, 872 + 89 * b)
                .q(613 + rx + 17 * b, 909 - 64 * b, 588 + sx, 908 - 91 * b)
                .l(591 + sx, 878 - 60 * b)
                .q(566 + sx + 84 * b, 928 - 112 * b, 545 + sx + 114 * b, 943 - 211 * b)
                .l(523 + sx + 109 * b, 789 - 130 * b)
            line(edge, 0x603334, 4)
            shade(arm, skin.ramp(.coat, [0xd4997d, 0xffdcb9, 0xe4aa8c]),
                  pt(586 + sx, 690 - 85 * b), pt(705 + ex, 912 + ey + 54 * b))
            if b > 0 {
                clip(arm) {
                    fill(path(424, 964).q(557 + sx, 855, 684 + ex, 913)
                        .l(642 + ex, 867).q(758 + ex, 921, 878 + ex, 763)
                        .l(929, 1044).l(421, 1090), 0x804958, 0.28 * b)
                }
            }
            // Form the two rounded shoulders inside the shared body contour.
            if knead.stand > 0 {
                for left in [true, false] {
                    let paw = left ? knead.left : knead.right
                    let sign: CGFloat = left ? 1 : -1
                    let cx: CGFloat = left ? 349 : 690
                    g.saveGState()
                    g.translateBy(x: cx + 16 * knead.rock, y: 838 - 84 * paw.lift + 22 * paw.pressure)
                    g.scaleBy(x: sign, y: 1)
                    let shoulder = path(-20, -115)
                        .c(-99, -77, -129, 4, -94, 79)
                        .q(-71, 120, 26, 142).l(117, 123)
                        .q(96, 16, 63, -34).q(75, -14, 81, -10)
                        .q(37, -54, 35, -106).q(15, -124, -20, -115)
                    g.setAlpha(knead.stand)
                    shade(shoulder, skin.ramp(.coat, [0xf8cea6, 0xffd7af, 0xe2a787, 0xbf8673]),
                          pt(18, -116), pt(-4, 112))
                    line(path(-66, -81).q(-144, 16, -70, 102), 0x8c5246, 2.6)
                    line(path(38, -57).q(101, 14, 111, 105), 0x955b50, 2.9)
                    g.restoreGState()
                }
            }
            g.saveGState()
            g.translateBy(x: lead + 12 * a - 35 * b, y: 0.25 * drop - 130 * b - 48 * knead.stand)
            let chest = path(273, 809).q(265, 731, 361, 652).l(574, 579)
                .q(575, 659, 614, 698).q(671, 756, 598, 835)
                .q(607, 803, 577, 770).q(610, 857, 532, 891)
                .q(565, 866, 548, 826).q(552, 869, 505, 950)
                .q(467, 915 - 18 * bunch, 455 + 18 * bunch, 892 - 31 * bunch)
                .l(469 + 9 * bunch, 945 - 16 * bunch)
                .q(393 + 31 * bunch, 884 - 16 * bunch, 392 + 36 * bunch, 824 - 16 * bunch)
                .q(386 + 34 * bunch, 851 - 26 * bunch, 401 + 39 * bunch, 881 - 26 * bunch)
                .q(345 + 21 * bunch, 833 - 18 * bunch, 360 + 15 * bunch, 792 - 8 * bunch)
                .l(355 + 22 * bunch, 834 - 21 * bunch)
                .q(302, 791 - 18 * bunch, 339, 747).q(272, 765, 273, 809)
            shade(chest, skin.ramp(skin.bib, [0xffefcf, 0xffddb5, 0xe8b699]), pt(550, 670), pt(500, 955))
            fill(path(558, 807).q(597, 832, 542, 888).q(570, 847, 558, 807), 0xa76958, 0.56)
            line(path(614, 698).q(662, 756, 600, 832).q(610, 805, 591, 784), 0x8d5045, 2.3)
            line(path(589, 811).q(585, 855, 542, 888), 0x8d5045, 1.9)
            g.restoreGState()
            // Keep the cast shadow beneath the chin as the head lifts.
            g.saveGState()
            g.translateBy(
                x: 517 + 19 * knead.rock - 13 * lick.curl + 22 * pet.lean - 26 * nuzzle.tuck + 86 * lookAround.yaw,
                y: 627 + 49 * knead.stand + 16 * lick.curl + 13 * lick.bow + 1.01 * drop - 9 * perk + 10 * tilt + 34 * typing.attention - 22 * pet.lift + 38 * nuzzle.tuck
                    - 24 * yawn.chin + 30 * yawn.nod + 30 * lookAround.pitch)
            g.rotate(by: roll * 0.67)
            g.translateBy(x: -517, y: -627)
            fill(
                path(294, 478).l(724, 503).l(647, 644)
                    .q(548, 686, 530, 737).l(504, 698).q(467, 739, 488, 772)
                    .q(435, 748, 427, 709).q(429, 740, 449, 777)
                    .q(397, 739, 395, 694).l(398, 714).q(340, 663, 302, 550), 0x986577, 0.50 - 0.38 * bow)
            g.restoreGState()
            g.saveGState()
            g.translateBy(x: lead, y: 0.09 * drop)
            fill(
                path(217, 808).l(274, 511).l(327, 529).q(344, 655, 269, 717)
                    .l(302, 698).q(254, 746, 252, 786), 0xffefbd)
            g.setAlpha(1 - knead.left.lift - groom)
            fill(
                path(224, 965).q(240, 881, 294, 833).l(268, 844)
                    .q(235, 850, 214, 911), 0xffeeab)
            g.restoreGState()
            fill(path(749 + 47 * h, 532 - 0.87 * arch)
                .q(860 + 49 * h, 532 - 1.18 * arch, 932 + 93 * h, 618 - 1.32 * arch)
                .q(860 + 49 * h, 548 - 1.18 * arch, 749 + 47 * h, 543 - 0.87 * arch), 0xffdf95)
            g.saveGState()
            g.setAlpha((1 - reach) * (1 - 0.8 * bow) * (1 - min(1, 2 * typing.left.reach)))
            g.translateBy(x: lead + 12 * a - 35 * b, y: 0.25 * drop - 130 * b - 48 * knead.stand)
            drawChestTufts(bunch)
            g.restoreGState()
            // The points travel with the wrists. Their proximal boundaries
            // follow the elbows and remain inside the chest silhouette.
            g.saveGState()
            g.setAlpha((1 - reach) * (1 - reaction.left) * (1 - min(1, 1.40 * typing.left.reach)))
            func foldPoint(_ x: CGFloat, _ paw: SiameseKnead.Paw) {
                let scale = 1 - (skin == .tiger ? 0.65 : 0.94) * min(1, knead.stand * 1.44)
                g.translateBy(x: x + paw.offset.x, y: 966 + paw.offset.y)
                g.scaleBy(x: scale, y: scale)
                g.translateBy(x: -x, y: -966)
            }
            if groom > 0 {
                drawGroomingForearm()
            } else {
                foldPoint(410, knead.left)
                drawNearPoint(a, lx, ly)
            }
            g.restoreGState()
            g.saveGState()
            g.setAlpha((1 - reaction.right) * (1 - min(1, 1.40 * typing.right.reach)))
            foldPoint(618, knead.right)
            drawFarPoint(b, rx, ry)
            g.restoreGState()
            fill(path(385 + lx, 1011).q(447 + lx, 976, 424 + lx, 902)
                    .q(467 + lx, 960, 522 + rx, 956)
                    .q(560 + rx, 962, 581 + rx, 900).l(626 + rx, 1007), 0x86566a, 0.42 * (1 - a))
        }
        clip(torso) {
            light.round(916 + 66 * h, 809 - 0.85 * arch, 164, 198, skin != .siamese ? 0.55 : 0.9)
            light.shadow(557 + lead, 641 + drop, 295, 145, 0.47)
            light.round(405 + lead, 803 + drop * 0.55, 192, 166, 0.60)
        }
        reaction.bodyGear?(g, pt(498 + lead * 0.5 + 12 * neck / 43, 633 + drop * 0.8),
                           pt(870 + 77 * h, 763 - arch * 0.81))
        line(torso, ink, 4)
        line(path(242 + lead, 711 + 0.09 * drop).c(289 + lead, 719 + 0.09 * drop, 325 + lead + neck, 582 + drop, 312 + lead + neck, 525 + drop), 0xffc267, 4)
        g.restoreGState()
    }

    // Give the chin and forehead tuft some parallax. Leave the sides of
    // the skull round while projecting the coat markings over the cheeks.
    private func projected(_ source: CGPath, silhouette: Bool = false) -> CGPath {
        let pose = lookAround
        guard pose.yaw != 0 || pose.pitch != 0 else { return source }
        let result = CGMutablePath()
        source.applyWithBlock { element in
            let e = element.pointee
            func point(_ index: Int) -> CGPoint {
                let p = e.points[index]
                if !silhouette { return pose.project(p, depth: 146) }
                let chin = max(0, 1 - abs(p.x - 465) / 235) * max(0, min(1, (p.y - 560) / 85))
                let tuft = max(0, 1 - abs(p.x - 576) / 164) * max(0, min(1, (330 - p.y) / 55))
                let offset = pose.yaw * (90 * chin + 43 * tuft)
                let flare = max(0, 1 - abs(p.y - 424) / 130) * max(0, (401 - p.x) / 125)
                let cheek = max(0, -pose.yaw) * flare
                let jaw = max(0, 1 - abs(p.x - 524) / 250) * max(0, min(1, (p.y - 535) / 90))
                return CGPoint(x: p.x + offset - 21 * cheek,
                               y: p.y + 0.32 * offset - 22 * pose.yaw * pose.yaw * chin + 30 * max(0, pose.pitch) * jaw)
            }
            switch e.type {
            case .moveToPoint: result.move(to: point(0))
            case .addLineToPoint: result.addLine(to: point(0))
            case .addQuadCurveToPoint: result.addQuadCurve(to: point(1), control: point(0))
            case .addCurveToPoint: result.addCurve(to: point(2), control1: point(0), control2: point(1))
            case .closeSubpath: result.closeSubpath()
            @unknown default: break
            }
        }
        return result
    }

    private func positionHead() {
        // The resting pose rotates about the neck.
        g.translateBy(x: reaction.shift, y: reaction.drop)
        let yaw = lookAround.yaw
        let pivot = 162 * lookAround.attention
        let neckX = 517 + 38 * knead.rock - 19 * lick.curl - 5 * lick.bow + (-14 * perk + 10 * tilt) * (1 - lookAround.attention) * (1 - lick.focus) + 35 * typing.attention
        let leanX = -23 * nuzzle.tuck - 8 * nuzzle.rub + 5 * nuzzle.peek + 31 * yawn.chin - 9 * yawn.nod
        g.translateBy(x: neckX + 28 * pet.lean + leanX + stretch.shift + 18 * stretch.bow + 28 * stretch.settle, y: 627 - lift)
        // Pivot a curious turn inside the skull while the neck leans with it.
        g.translateBy(x: 54 * yaw + 24 * yaw * yaw + 19 * lookAround.shoulder, y: -pivot)
        g.rotate(by: roll + reaction.roll)
        g.translateBy(x: 0, y: pivot)
        g.scaleBy(x: 1 - 0.06 * stretch.near, y: 1 - 0.04 * stretch.near - 0.17 * stretch.bow)
        g.translateBy(x: -517, y: -627)
        if skin == .tiger {
            let offset = cubOffset
            let scale = 1.20 - 0.09 * cubRise
            g.translateBy(x: 522 + offset.x, y: 454 + offset.y)
            g.rotate(by: -0.13 * (1 - cubRise))
            g.scaleBy(x: scale, y: scale)
            g.translateBy(x: -522, y: -454)
        }
    }

    private func drawHead(_ devicePoint: CGPoint?) -> (Bool, CGPoint?) {
        g.saveGState()
        defer { g.restoreGState() }
        positionHead()
        let yaw = lookAround.yaw
        drawEars()
        let jaw = yawn.jaw
        let profile = max(0, -yaw)
        let head = skin == .tiger ? cubHead(profile, jaw) : catHead(profile, jaw)
        let touched = devicePoint.map { head.contains(g.convertToUserSpace($0)) } ?? false
        // Shift the muzzle slightly farther than the eye sockets on a turn.
        let turn = (7 * tilt - 9 * perk) * (1 - lookAround.attention) * (1 - lick.focus) + 7 * pet.lean - 8 * nuzzle.rub
        g.saveGState()
        g.translateBy(x: turn, y: (3 * tilt - 2 * perk) * (1 - lick.focus) + 12 * typing.attention - 12 * pet.lift - 7 * nuzzle.peek - 16 * yawn.chin + 7 * stretch.bow)
        drawEyes()
        let leftSocket = g.convertToDeviceSpace(socket(left: true))
        let rightSocket = g.convertToDeviceSpace(socket(left: false))
        let blush = max(motion.affection, 0.47 * lick.eyes, 0.74 * knead.eyes, pet.lift, 0.71 * stretch.eyes, 0.67 * jaw, 0.80 * nuzzle.tuck + 0.18 * nuzzle.rub)
        if blush > 0 {
            g.saveGState()
            g.setAlpha(0.55 * blush + 0.18 * motion.affection)
            for (x, y) in [(365, 488), (645, 569)] {
                g.saveGState()
                g.translateBy(x: CGFloat(x), y: CGFloat(y))
                g.rotate(by: 0.29)
                fill(oval(0, 0, 34, 12), 0xe98278, 0.62)
                for d: CGFloat in [-13, 0, 13] { line(path(d - 2, 4).l(d + 2, -4), 0xffc79f, 3.5) }
                g.restoreGState()
            }
            g.restoreGState()
        }
        g.translateBy(x: turn * 0.55 + 10 * yawn.chin, y: -3 * alert - 13 * pet.lift - 15 * yawn.chin)
        if yaw != 0 || lookAround.pitch != 0 {
            var nose = lookAround.project(pt(503, 542), depth: 166)
            let tuck = 21 * max(0, lookAround.pitch) + 5 * max(0, yaw) - 11 * max(0, -yaw)
            nose.x += 0.312 * tuck
            nose.y -= 0.95 * tuck
            g.translateBy(x: nose.x, y: nose.y)
            g.rotate(by: 0.318)
            g.scaleBy(x: 1 - 0.32 * yaw * yaw, y: 1)
            g.rotate(by: -0.318)
            g.translateBy(x: -503, y: -542)
        }
        // Keep the bite and the prop contact on the undamaged cheek.
        g.translateBy(x: -(11 + 18 * reaction.chew) * reaction.cheek, y: 0)
        let nose = path(476, 524).q(486, 515, 516, 530)
            .q(530, 534, 532, 542).q(532, 551, 517, 552)
            .q(506, 552, 500, 563).q(490, 568, 487, 555)
            .q(485, 542, 478, 538).q(472, 533, 476, 524).z
        shade(nose, skin.ramp(.nose, [0x8c4941, 0x3d2224]), pt(495, 523), pt(493, 558))
        line(nose, 0x2a1519, 3)
        fill(
            path(477, 528).q(495, 512, 531, 541).q(514, 533, 503, 533)
                .q(489, 524, 477, 528), 0xf18a50)
        fill(oval(488, 542, 5, 6), 0x27151a)
        fill(oval(516, 551, 6, 3.8), 0x27151a)
        if jaw > 0 {
            drawYawnMouth()
        } else {
            line(path(496, 564).l(487, 581).q(462, 589 + 8 * blush, 449, 583 - 10 * blush), 0x2e1719, 3.6)
            let pout = 16 * reaction.cheek
            line(path(487, 581).q(502, 603 + 7 * blush - pout, 514 + 9 * blush, 605 - 10 * blush + pout), 0x2e1719, 3.6)
        }
        if reaction.chew > 0 || reaction.tongue > 0 {
            let amount = max(reaction.chew * 0.56, reaction.tongue)
            let x = 485 + 19 * reaction.tongue
            let y = 586 + 21 * amount
            fill(oval(485, 587, 17 * amount, 14 * amount), 0x40131d)
            let tongue = path(474,585).q(x-15,y+9,x,y+8).q(x+22,y+4,497,589).z
            fill(tongue, 0xe97877, amount)
        }
        fill(path(405, 526).q(293, 489, 185, 566 - 58 * jaw).q(290, 496, 405, 526), 0xffefd1)
        fill(path(403, 547).q(297, 535, 228, 612 - 34 * jaw).q(300, 541, 403, 547), 0xffefd1)
        fill(path(565, 590).q(675, 609, 745, 693 - 57 * jaw).q(675, 615, 565, 590), 0xffefd1)
        fill(path(561, 602).q(641, 643, 706, 732 - 36 * jaw).q(642, 652, 561, 602), 0xffefd1)
        let lip = g.convertToDeviceSpace(pt(485, 588))
        g.restoreGState()
        reaction.headGear?(g, leftSocket, rightSocket, yaw)
        return (touched, lip)
    }

    private func catHead(_ profile: CGFloat, _ jaw: CGFloat) -> CGPath {
        let yaw = lookAround.yaw
        let outline = path(235 + 43 * profile, 419).q(265 + 17 * profile, 437, 286, 383)
            .c(320, 316, 427, 268, 533, 269)
            .q(528, 261, 540, 240).q(534, 255, 549, 271)
            .q(568, 225, 622, 222).q(595, 230, 576, 260)
            .q(623, 238, 660, 271).q(616, 253, 589, 278)
            .c(702, 317, 756, 433, 735, 522)
            .q(731, 578, 756, 585).q(740, 602, 701, 604)
            .l(726, 608).q(682, 631, 603, 647 + 4 * jaw)
            .l(630, 648 + 4 * jaw).q(548, 662 + 14 * jaw, 481 - 8 * jaw, 655 + 43 * jaw)
        if jaw == 0 {
            outline.l(454, 662).c(332, 588, 266 + 9 * profile, 505, 244 + 29 * profile, 461)
        } else {
            outline.q(467 - 11 * jaw, 659 + 50 * jaw, 454 - 10 * jaw, 662 + 40 * jaw)
                .c(332 - 7 * jaw, 588 + 26 * jaw, 266 + 9 * profile, 505, 244 + 29 * profile, 461)
        }
        outline.l(267 + 10 * profile, 485).q(239 + 31 * profile, 448, 235 + 43 * profile, 419).closeSubpath()
        let head = projected(outline, silhouette: true)
        shade(head, skin.ramp(.coat, [0xfff2d5, 0xffdab6, 0xeeb997, 0xc28b77]), pt(397, 280), pt(605, 650))
        clip(head) {
            skin.face(in: g, left: pt(411, 417), right: pt(633, 491)) { lookAround.project($0, depth: 146) }
            // The lower cheek is in cool reflected light.
            fill(
                path(246, 478).q(344, 603 + 13 * jaw, 454 - 10 * jaw, 644 + 39 * jaw)
                    .q(537, 675 + 28 * jaw, 737, 573).l(768, 710).l(266, 709), 0x96687b, 0.57)
            fill(
                path(605, 265).q(668, 294, 696, 396)
                    .q(785, 525, 677, 601).l(787, 621).l(829, 262), 0xba7770, skin != .siamese ? 0.10 : 0.51)
            if skin == .siamese {
                fill(projected(
                    path(274 + 42 * max(0, yaw), 410).q(376, 294, 455, 331).l(420, 315)
                        .q(488, 324, 519, 375).l(500, 321).q(549, 374, 529, 435)
                        .l(338 + 58 * max(0, yaw), 483)), 0xc4856a, 0.70)
                fill(projected(
                    path(558, 432).q(577, 385, 638, 372).l(617, 392)
                        .q(672, 373, 708, 451).l(686, 435).q(725, 491, 705, 557)), 0xc58a73)
                let markings = path(290, 440).q(312, 416, 336, 423)
                    .l(320, 413).q(324, 383, 354, 367)
                    .q(431, 306, 493, 377).l(482, 351).q(510, 373, 513, 412)
                    .l(568, 334).q(576, 361, 579, 415)
                    .q(592, 392, 646, 401).l(628, 411)
                    .q(683, 396, 707, 487).q(718, 566, 671, 584)
                    .l(693, 585).q(609, 626, 539, 629 + 22 * jaw).l(565, 637 + 13 * jaw)
                    .q(504, 657 + 39 * jaw, 468 - 8 * jaw, 653 + 41 * jaw).q(351, 577 + 24 * jaw, 321, 461)
                    .l(332, 497).q(300, 468, 307, 439).z
                let mask = projected(markings)
                shade(mask, [0x9b6248, 0x60372c, 0x512c27, 0x6b3f34, 0xb17663], pt(457, 307), pt(527, 667))
                clip(mask) {
                    fill(projected(
                        path(306, 380).q(407, 309, 488, 383)
                            .q(556, 443, 491, 502).q(413, 599, 306, 486)), 0x331e27, 0.17)
                    fill(projected(
                        path(571, 545).q(670, 537, 700, 566)
                            .l(687, 546).q(726, 560, 716, 599)
                            .l(509, 665).q(511, 593, 571, 545)), 0x885349, 0.18)
                    fill(projected(path(522, 506).q(536, 438, 566, 399).q(560, 465, 539, 533)), 0x321b27, 0.16)
                }
            }
            g.saveGState()
            g.setAlpha(1 - profile)
            fill(
                path(248, 423).q(363, 307, 456, 327)
                    .q(421, 301, 394, 311).q(322, 332, 266, 408), 0xffedbf)
            fill(
                path(225, 422).q(295, 442, 332, 385)
                    .q(289, 438, 257, 435).l(281, 456).q(251, 445, 225, 422), 0xfff7cf)
            fill(
                path(241, 452).q(305, 536, 388, 585)
                    .q(302, 552, 241, 452), 0xffe5ac)
            g.restoreGState()
            fill(projected(path(424, 616 + 36 * jaw).q(451, 655 + 39 * jaw, 504, 645 + 33 * jaw).l(456 - 10 * jaw, 660 + 39 * jaw), silhouette: true), 0xffebc9)
            fill(
                projected(path(550, 268).q(574, 220, 633, 219)
                    .q(598, 231, 550, 268), silhouette: true), 0xfff5d3)
        }
        clip(head) {
            let light = SiameseLight(g)
            light.round(490 + 32 * yaw, 451 + 10 * jaw, 285, 229, 0.62)
            light.shadow(523 + 70 * yaw, 444, 188, 114, 0.21)
        }
        line(head, 0x522b28, 3.4)
        g.saveGState()
        g.setAlpha(1 - profile)
        line(path(245, 421).q(277, 419, 286, 383).q(324, 316, 424, 288), 0xffdc90, 5)
        g.restoreGState()
        line(projected(path(595, 280).q(635, 290, 654, 312), silhouette: true), 0xffda88, 4)
        return head
    }

    // Mouth coordinates follow the slant of the muzzle. The upper lip
    // stays attached to the nose as the mandible opens underneath it.
    private func drawYawnMouth() {
        let open = yawn.jaw
        let tongue = yawn.tongue
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 487, y: 581)
        g.rotate(by: 0.32)
        line(path(3, -19).l(0, 0), 0x2e1719, 3.6)
        let w = 36 + 14 * open
        let corner = 14 + 3 * open
        let depth = 112 * open
        let lip = path(-w, corner)
            .q(-21 - 13 * open, 14 + 14 * open, 0, 0)
            .q(21 + 13 * open, 14 + 14 * open, w, corner)
        let mouth = lip.mutableCopy()!
        // The two lower curves coincide with the closed lips at zero gape.
        // As the corners rise, the chin drops and rounds out below them.
        mouth.c(26 + 26 * open, 14 + 60 * open, 14 + 24 * open, 9 + 103 * open, 0, depth)
            .c(-14 - 24 * open, 9 + 103 * open, -26 - 26 * open, 14 + 60 * open, -w, corner)
            .closeSubpath()
        shade(mouth, [0x210f19, 0x49172b, 0x9f3b49], pt(0, 4), pt(0, max(5, depth)))
        clip(mouth) {
            let throat = CGGradient(colorsSpace: space,
                colors: [color(0x1d0e18, 0.86), color(0x1d0e18, 0)] as CFArray, locations: nil)!
            g.drawRadialGradient(throat, startCenter: pt(0, 34), startRadius: 8,
                                 endCenter: pt(0, 34), endRadius: 48, options: [.drawsBeforeStartLocation])
            let tip = depth + 13 - 35 * open - 23 * tongue
            let pink = path(-40, depth + 6)
                .c(-39, tip + 12, -27, tip - 9, -2, tip + 1)
                .c(24, tip - 9, 37, tip + 8, 39, depth + 6).z
            shade(pink, [0xff9a92, 0xe66171, 0xb73e54], pt(0, tip), pt(0, depth + 6))
            fill(path(-6, tip).q(1, tip + 4, 0, tip + 20)
                .q(2, tip + 4, 6, tip).z, 0xbb425a, 0.64)
            fill(oval(-16, tip + 7, 8, 3), 0xffcdc0, 0.78)
            guard open > 0.14 else { return }
            g.setAlpha(min(1, (open - 0.14) * 4))
            for side: CGFloat in [-1, 1] {
                g.saveGState()
                g.scaleBy(x: side, y: 1)
                let tooth = path(w - 23, 7).q(w - 18, 23 + 19 * open, w - 14, 23 + 18 * open)
                    .q(w - 9, 22 + 18 * open, w - 4, 10).z
                shade(tooth, [0xd69b84, 0xfff3d7], pt(w - 10, 10), pt(w - 10, 25))
                line(tooth, 0x4f2529, 2)
                g.restoreGState()
            }
        }
        line(mouth, 0x2e1719, 3.6 + 0.9 * open)
    }

    private func drawHeart(_ u: CGFloat) {
        let rise = 1 - (1 - u) * (1 - u)
        let size = min(1, u * 7) * (1 + 0.13 * sin(4 * .pi * u))
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 969 + 58 * sin(u * .pi), y: 292 - 196 * rise)
        g.rotate(by: 0.22 - 0.32 * u)
        g.scaleBy(x: size, y: size)
        g.setAlpha(min(1, (1 - u) * 4))
        let heart = path(0, 51).c(-30, 31, -79, -4, -51, -38)
            .q(-29, -62, 0, -30).q(29, -62, 51, -38).c(79, -4, 30, 31, 0, 51).z
        shade(heart, [0xffad86, 0xf05d62, 0xbf3a58], pt(-7, -48), pt(12, 51))
        line(heart, 0xffedc7, 5)
        line(path(-39, -17).q(-35, -30, -24, -29), 0xfff3cc, 7)
    }

    private func drawEars() {
        g.saveGState()
        let yaw = lookAround.yaw
        let farLeft = max(0, -yaw), farRight = max(0, yaw)
        g.translateBy(x: 379 + 46 * farLeft + 19 * farRight, y: 333 + 18 * farLeft + 10 * farRight)
        g.rotate(by: -0.11 * lick.bow - 0.085 * knead.stand + 0.06 * knead.rock + lookAround.leftEar + 0.18 * farLeft)
        g.scaleBy(x: 1 - 0.34 * farLeft, y: 1 - 0.055 * farLeft)
        g.rotate(
            by: -0.17 * pulse(0.71, 0.84, 0.84, 1.10) + 0.058 * perk - 0.055 * typing.left.lift - 0.24 * pet.ears
                - 0.075 * nuzzle.attention + 0.185 * nuzzle.follow - 0.31 * yawn.ears - 0.19 * yawn.flick - 0.025 * stretch.bow - 0.017 * stretch.press
                + 0.058 * pet.lean
                - 0.105 * pulse(6.51, 6.63, 6.63, 6.91) + 0.033 * pulse(6.76, 6.94, 6.94, 7.24))
        g.translateBy(x: -379, y: -333)
        if skin == .tiger {
            skin.tigerEar(g, center: pt(332, 292), radius: 103, angle: -0.39)
        } else {
            let left = path(282, 400).c(230, 312, 320, 62, 377, 31)
                .c(416, 7, 489, 149, 545, 285 + 48 * stretch.bow).z
            shade(left, skin.ramp(.ginger, [0x361d24, 0x764034, 0x3e2026]), pt(277, 242), pt(466, 283))
            line(left, ink, 5)
            line(path(276, 361).c(238, 279, 343, 14, 396, 32), 0xffcf6d, 5)
            let inside = path(315, 336).q(276, 197, 371, 61)
                .q(391, 24, 414, 62).q(499, 205, 461, 294).z
            shade(inside, [0xa04e48, 0xc36e58, 0x7e383d], pt(326, 188), pt(463, 212))
            line(inside, ink, 3)
            fill(path(315, 322).q(322, 178, 427, 125).q(423, 232, 331, 308), 0x762e40, 0.30)
            let tuft = path(386, 299).q(371, 274, 349, 277)
                .q(381, 252, 416, 270).q(389, 240, 348, 249)
                .q(377, 213, 415, 225).q(392, 200, 375, 193)
                .q(418, 186, 449, 222).q(431, 176, 415, 156)
                .q(479, 189, 459, 302).z
            shade(tuft, skin.ramp(skin.bib, [0xffe6c5, 0xfbcfae, 0xb78076]), pt(402, 204), pt(427, 293))
            line(tuft, 0x682e28, 2.5)
        }
        g.restoreGState()

        g.saveGState()
        g.translateBy(x: 722 - 40 * farRight - 29 * farLeft, y: 430 - 9 * farRight - 9 * farLeft)
        let earMotion: CGFloat = reaction.earGear == nil ? 1 : 0.22
        let earTilt = 0.094 * lick.bow - 0.16 * lick.peek + 0.075 * knead.stand + 0.05 * knead.rock
        g.rotate(by: earMotion * (earTilt + lookAround.rightEar) - 0.27 * farRight + (1 - earMotion) * 0.99)
        g.scaleBy(x: 1 - 0.22 * farRight, y: 1)
        g.rotate(
            by: earMotion * (-0.14 * pulse(0.79, 1.04, 1.96, 2.77) - 0.17 * pulse(2.79, 2.94, 2.94, 3.32)
                + 0.07 * pulse(3.16, 3.45, 3.55, 4.28) + 0.044 * typing.right.lift + 0.15 * pet.ears + 0.048
                * pet.lean + 0.08 * nuzzle.tuck + 0.09 * nuzzle.rub + 0.31 * yawn.ears + 0.055 * yawn.flick + 0.01 * stretch.bow + 0.02 * stretch.press))
        g.translateBy(x: -722, y: -430)
        if reaction.earGear != nil { g.translateBy(x: -28, y: 20) }
        if skin == .tiger {
            skin.tigerEar(g, center: pt(741, 400), radius: 106, angle: 0.81, detail: reaction.earGear)
        } else {
            let right = reaction.earGear == nil
                ? path(630, 309 + 39 * stretch.bow).q(794, 320, 932, 340)
                    .q(965, 346, 949, 373).c(899, 444, 783, 546, 717, 569).z
                : path(596, 377).c(726, 286, 902, 289, 950, 355)
                    .q(980, 413, 969, 456).c(918, 424, 847, 508, 707, 550).z
            shade(right, skin.ramp(.charcoal, [0x4b2728, 0x391d24, 0x6c3734]), pt(704, 350), pt(866, 507))
            line(right, ink, 5)
            if reaction.earGear == nil {
                line(path(632, 310 + 39 * stretch.bow).q(749, 315, 854, 331), 0xffcf69, 5)
            } else {
                line(path(650,347).q(785,281,899,321), 0xffcf69, 4)
            }
            let concha = reaction.earGear == nil
                ? path(728, 398).c(810, 402, 899, 330, 939, 356).q(876, 465, 737, 527).z
                : path(725,404).c(849,350,936,344,958,441).q(918,404,736,518).z
            shade(concha, [0x7e3b40, 0xbe6357, 0x914345], pt(761, 458), pt(911, 386))
            line(concha, ink, 3.2)
            let inner = path(690, 389).q(770, 418, 826, 401)
                .q(799, 416, 779, 413).q(803, 429, 807, 455)
                .l(773, 435).q(797, 464, 760, 493).q(764, 463, 741, 442)
                .q(764, 476, 737, 509).z
            shade(inner, [0xffdfb9, 0xc88974], pt(772, 407), pt(748, 481))
            line(inner, 0x652f2f, 2.6)
            reaction.earGear?(g, right)
        }
        g.restoreGState()
    }

    private func socket(left: Bool) -> CGPoint {
        let yaw = lookAround.yaw
        let eye = left ? pt(411, 417) : pt(633, 491)
        var socket = lookAround.project(eye, depth: 140)
        let far = max(0, left ? -yaw : yaw)
        socket.x += (left ? 27 : -14) * far * far
        socket.y += (left ? 14 : -14) * far * far - 10 * max(0, lookAround.pitch)
        return socket
    }

    private func drawEyes() {
        // The eyelids move over the iris instead of scaling the whole eye.
        let blinkAmount = max(reaction.eyes, lick.eyes, knead.eyes, blink * (1 - lookAround.attention) * (1 - lick.focus) + lookAround.blink, min(1, pet.eyes * 1.12), nuzzle.eyes, yawn.lids, stretch.eyes)
        let smile = max(46 * reaction.eyes, 43 * lick.eyes, 51 * knead.eyes, 47 * pet.lift, 37 * stretch.eyes, 42 * yawn.jaw, 33 * nuzzle.eyes + 8 * nuzzle.rub) * blinkAmount
        let wide = (14 * lookAround.attention + 14 * alert * (1 - lookAround.attention) + 6 * tilt + 5 * nuzzle.attention + 13 * nuzzle.peek - 26 * stretch.focus) * (1 - blinkAmount)
        let idleGaze = reaction.gaze ?? gaze
        let rest = pt(idleGaze.x + (-8 - idleGaze.x) * lick.focus, idleGaze.y + (26 - idleGaze.y) * lick.focus)
        let target = pt(rest.x * (1 - lookAround.attention) + lookAround.gazeX,
                        rest.y * (1 - lookAround.attention) + lookAround.gazeY)
        let look = pt(target.x * (1 - yawn.attention) * (1 - knead.focus),
                      target.y * (1 - yawn.attention) * (1 - knead.focus) + 21 * knead.focus + 39 * yawn.lids + 7 * yawn.nod)
        let dilation =
            1 + reaction.dilation + 0.08 * nuzzle.attention + 0.11 * nuzzle.peek + 0.19 * pulse(0.73, 1.14, 1.96, 3.33) + 0.07 * tilt - 0.42 * stretch.eyes
        for left in [true, false] {
            let restLid = left ? reaction.leftLid : reaction.rightLid
            let lid = restLid + (1 - restLid) * blinkAmount
            g.saveGState()
            defer { g.restoreGState() }
            let yaw = lookAround.yaw
            if yaw != 0 || lookAround.pitch != 0 {
                let eye = left ? pt(411, 417) : pt(633, 491)
                let socket = socket(left: left)
                let far = max(0, left ? -yaw : yaw)
                g.translateBy(x: socket.x, y: socket.y)
                g.rotate(by: 0.318)
                g.scaleBy(x: 1 - 0.64 * far * far, y: 1 - 0.22 * far)
                g.rotate(by: -0.318)
                g.translateBy(x: -eye.x, y: -eye.y)
            }
            let outer: CGPoint
            let inner: CGPoint
            let upper: CGMutablePath
            let lower: (CGPoint, CGPoint)
            let upperRim: CGMutablePath
            if left {
                outer = pt(350 + 6 * lid, 387 + 40 * lid)
                inner = pt(459, 484 - 6 * lid)
                upper = path(outer.x, outer.y)
                    .c(
                        400 - 16 * lid, 340 + 118 * lid - wide - smile, 505 - 73 * lid, 384 + 95 * lid - wide - smile,
                        inner.x,
                        inner.y)
                lower = (pt(400 + 32 * lid, 482 - 3 * lid - smile), pt(347 + 37 * lid, 452 + 6 * lid - smile))
                upperRim = upper.mutableCopy()!
                upperRim.c(
                    499 - 67 * lid, 357 + 114 * lid - wide - smile, 397 - 9 * lid, 331 + 116 * lid - wide - smile,
                    350, 370 + 50 * lid
                )
                .q(328 + 19 * lid, 379 + 41 * lid, 312 + 33 * lid, 368 + 51 * lid)
                .q(335 + 18 * lid, 386 + 41 * lid, outer.x, outer.y).closeSubpath()
            } else {
                outer = pt(701 - 9 * lid, 504 + 22 * lid)
                inner = pt(560 + 8 * lid, 523 + 5 * lid)
                upper = path(outer.x, outer.y)
                    .c(
                        675 - 20 * lid, 422 + 128 * lid - wide - smile, 596 + 9 * lid, 445 + 104 * lid - wide - smile,
                        inner.x,
                        inner.y)
                lower = (pt(609 - 4 * lid, 560 - 11 * lid - smile), pt(675 - 20 * lid, 556 - 6 * lid - smile))
                upperRim = upper.mutableCopy()!
                upperRim.c(
                    582 + 24 * lid, 442 + 100 * lid - wide - smile, 668 - 13 * lid, 407 + 136 * lid - wide - smile,
                    700,
                    483 + 36 * lid
                )
                .q(709 - 15 * lid, 505 + 17 * lid, 729 - 30 * lid, 514 + 8 * lid)
                .q(708 - 15 * lid, 514 + 11 * lid, outer.x, outer.y).closeSubpath()
            }
            if lid < 0.999 {
                let lens = upper.mutableCopy()!
                lens.addCurve(to: outer, control1: lower.0, control2: lower.1)
                lens.closeSubpath()
                let top = left ? pt(425, 376) : pt(653, 449)
                let bottom = left ? pt(386, 470) : pt(625, 540)
                shade(lens, skin.ramp(.iris, [0x363467, 0x4880c6, 0x82f7ee]), top, bottom)
                clip(lens) {
                    let crescent =
                        left
                        ? path(370, 381).c(357, 433, 415, 464, 473, 479).l(493, 356).l(360, 345)
                        : path(590, 455).c(560, 508, 646, 555, 667, 525).l(721, 442)
                    fill(crescent, skin == .calico ? 0x964321 : 0x384580, 0.36)
                    let shadow =
                        left
                        ? path(336, 404).q(404, 375, 475, 446).l(498, 353).l(331, 337)
                        : path(571, 482).q(646, 461, 691, 522).l(736, 440).l(591, 418)
                    fill(shadow, 0x2a1f4f, 0.43)
                    g.saveGState()
                    let focus = min(1, abs(look.x) / 15 + 0.54 * nuzzle.attention + 0.23 * nuzzle.peek)
                    let dx = look.x + (left ? -10 : 10) * focus + (left ? -18 : 13) * yawn.lids - 5 * stretch.eyes
                    let follow = lid * (1 - smile / 58)
                    let pupilY = (left ? 412 : 479) + look.y * (1 - 0.80 * lid) + follow * (left ? 44 : 51)
                    g.translateBy(x: (left ? 429 : 621) + dx * (1 - 0.4 * lid), y: pupilY)
                    g.rotate(by: left ? 0.20 : 0.40)
                    shade(oval(0, 0, 31 * dilation, 41 * dilation), [0x21131c, 0x381d25], pt(0, -38), pt(0, 40))
                    g.restoreGState()
                    // Corneal reflections travel a fraction of the pupil displacement.
                    let glintX = (left ? 445 : 615) + 0.72 * dx
                    let glintY = pupilY - (left ? 6 : 10) - 0.35 * look.y * (1 - lid) + 12 * stretch.eyes
                        + (left ? 0 : 7) * lookAround.attention
                    fill(oval(glintX, glintY, 8, 8), 0xfff6d5, max(0, 1 - lid * lid * 1.6))
                    // Shade the exposed lower iris as the upper lid descends.
                    fill(lens, 0x2c1824, min(1, 1.23 * pow(lid, 1.55)))
                }
                line(lens, 0x301922, 2.6)
            }
            fill(upperRim, 0x29151e)
            line(upper, 0x29151e, 3.2 + 4 * max(pet.eyes, nuzzle.eyes, yawn.jaw, stretch.eyes, lick.eyes))
        }
    }

    private func drawRaisedLeg(elbow: CGPoint, wrist: CGPoint, unfold: CGFloat) {
        let reach = shoulderRoll
        let radius = 26 + 44 * unfold + 10 * reach
        let fore = LimbSpan(elbow, radius, wrist, 26 + 21 * unfold, bend: reaction.touchFace ? -0.51 * unfold : -0.30 * nuzzle.lift)
        let x = elbow.x, y = elbow.y
        let bottom = y + radius
        // Extend the elbow into the upper arm. The two shapes have the same
        // winding, so their overlap takes a single uninterrupted coat gradient.
        let shoulder = path(x, bottom)
            .l(x - 12 * reach, y)
            .q(x + 10 * reach, y - 100 * reach, x + 78 * reach, y - 104 * reach)
            .c(x + 125 * reach, y - 90 * reach, x + 156 * reach, y - 52 * reach,
               x + 143 * reach, y + 6 * reach)
            .q(x + 127 * reach, bottom, x, bottom).z
        let leg = CGMutablePath()
        leg.addPath(fore.path)
        leg.addPath(shoulder)
        // The shared coat covers the elbow outline where it enters the shoulder.
        g.saveGState()
        g.translateBy(x: 3 * unfold, y: 8 * unfold)
        fill(leg, 0x572331, 0.24 * unfold)
        g.restoreGState()
        let mouse = motion.reach > 0 || motion.lift > 0
        if mouse {
            // Do not close a dark ring around the elbow inside the chest.
            g.saveGState()
            g.addPath(fore.path)
            g.setLineWidth(6)
            g.replacePathWithStrokedPath()
            g.clip()
            let rim = CGGradient(colorsSpace: space, colors: [color(ink, 0), color(ink)] as CFArray,
                                 locations: nil)!
            g.drawLinearGradient(rim, start: pt(x + 26, y - 38), end: pt(x - 84, y + 43),
                                 options: .drawsAfterEndLocation)
            g.restoreGState()
        } else { line(fore.path, ink, 7) }
        clip(leg) {
            if mouse {
                mouseCoat(wrist, length: fore.length, open: unfold)
            } else {
                let ramp = CGGradient(colorsSpace: space,
                    colors: skin.ramp(.foldedLeg, [0x3b1d23, 0x67342c, 0xa55b40, 0xf0b982, 0xffdfb2]).map { color($0) } as CFArray,
                    locations: [0, 0.32, 0.55, 0.85, 1])!
                g.drawRadialGradient(ramp, startCenter: wrist, startRadius: 28, endCenter: wrist,
                    endRadius: max(140, fore.length + 64), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            SiameseLight(g).limb(elbow, wrist, radius: 52, power: 0.86 * unfold)
            let warm = CGGradient(colorsSpace: space,
                colors: [color(0xffdfb5, 0.82 * reach), color(0xffdcac, 0)] as CFArray, locations: nil)!
            let cap = mouse ? pt(x + 76, y - 82) : pt(x + 126, y - 83)
            g.drawRadialGradient(warm, startCenter: cap, startRadius: 30, endCenter: cap,
                                 endRadius: mouse ? 162 : 126, options: [.drawsBeforeStartLocation])
            let rim = CGGradient(colorsSpace: space,
                colors: [color(0x77343c, 0), color(0x77343c, 0.59)] as CFArray, locations: nil)!
            g.drawLinearGradient(rim, start: pt(x, y - 18), end: pt(x + 25, bottom),
                                 options: [.drawsAfterEndLocation])
            fill(path(x - 92, y + 30).q(x - 26, bottom, x + 33, y + 42)
                .l(x + 17, y + 61).q(x + 82, y + 51, x + 115, y - 14)
                .l(x + 100, y + 19).q(x + 145, y - 12, x + 152, y - 67)
                .l(x + 179, bottom + 12).l(x - 95, bottom + 12).z, 0x7b3f46, (mouse ? 0.13 : 0.34) * reach)
        }
        // The ruff crosses the top of the shoulder. The short dark crease
        // only follows the inside of the bending wrist.
        if reach > 0 {
            let inside = path(wrist.x + 46, wrist.y + 9)
                .c(wrist.x + 66 + 10 * nuzzle.follow, wrist.y + 76, x + 69, y - 48, x + 75, y + 3)
            var ruff = inside.mutableCopy()!
            ruff.l(x + 165, y + 12).l(x + 165, y - 145)
            // Keep the tuft whole when the live wrist folds back across the elbow.
            if reaction.touchFace {
                // A single continuous chest tuft over the inner elbow.
                ruff = CGMutablePath()
                ruff.addRect(CGRect(x: x + 65, y: y - 145, width: 110, height: 150))
            } else if reaction.mouseContact != nil {
                ruff.l(x - 10, y - 145).l(x - 10, y - 8)
            } else {
                ruff.l(wrist.x + 46, y - 145)
            }
            ruff.closeSubpath()
            g.saveGState()
            g.setAlpha(reach * reach)
            clip(ruff) {
                let tuft = path(x + 8, y - 108)
                    .q(x + 27, y - 82, x + 72, y - 67)
                    .q(x + 62, y - 82, x + 63, y - 94)
                    .q(x + 78, y - 61, x + 126, y - 44)
                    .q(x + 110, y - 61, x + 113, y - 89)
                    .q(x + 70, y - 124, x + 8, y - 108).z
                fill(path(x, y - 105)
                    .q(x + 22, y - 69, x + 81, y - 51).l(x + 75, y - 67)
                    .q(x + 96, y - 41, x + 138, y - 35).q(x + 129, y - 49, x + 112, y - 79)
                    .q(x + 76, y - 106, x, y - 105).z, 0x98555a, 0.36)
                shade(tuft, skin.ramp(skin.bib, [0xffdfb7, 0xf2c39e]), pt(x + 57, y - 116), pt(x + 104, y - 36))
                line(path(x + 63, y - 94)
                    .q(x + 78, y - 61, x + 126, y - 44)
                    .q(x + 110, y - 61, x + 113, y - 84), 0x975549, 2.3)
            }
            g.restoreGState()
            clip(leg) {
                g.setAlpha((reaction.touchFace ? 0.56 * reaction.left : nuzzle.lift) * reach)
                let crease = inside.mutableCopy()!
                crease.q(x + 76, y - 40, x + 37, y - 74).l(wrist.x + 48, wrist.y + 3).closeSubpath()
                fill(crease, 0x77353a, 0.45)
                line(inside, 0x753b33, 2.8)
            }
        }
        fore.paint(in: g) {
            let h = fore.length
            fill(path(68, -31).q(91, h * 0.38, 44, h).q(67, h * 0.35, 68, -31),
                 0xffc377, (mouse ? 0.18 : 0.65) * reach)
        }
    }

    private func mouseCoat(_ wrist: CGPoint, length: CGFloat, open: CGFloat) {
        let ramp = CGGradient(colorsSpace: space,
            colors: skin.ramp(.foldedLeg, [0x482328, 0x63322d, 0x97523b, 0xd79b74, 0xffdbb2]).map { color($0) } as CFArray,
            locations: [0, 0.26, 0.62, 0.84, 1])!
        g.drawRadialGradient(ramp, startCenter: wrist, startRadius: 24 * open, endCenter: wrist,
                             endRadius: max(205, length + 88), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    // The elbow leads the arc, keeping the shoulder under the chest.
    // The mouse compresses only after the toes have made contact.
    private func drawMousePat(_ outline: CGPath, details: () -> Void) {
        let up = motion.lift, reach = motion.reach, press = motion.press
        let open = min(1, 3 * up + 3 * reach)
        let rest = 1 - open
        var x = motion.paw.x + rest * typing.left.dx
        var y = motion.paw.y + rest * typing.left.dy
        var joint = motion.elbow
        if let target = reaction.mouseContact {
            // Start and finish at the current key, including a keystroke during retraction.
            let arc = 4 * reach * (1 - reach)
            x = (410 + typing.left.dx) * (1 - reach) + target.x * reach - 18 * arc
            y = (988 + typing.left.dy) * (1 - reach) + target.y * reach - 58 * arc
            joint.x += 0.27 * reaction.mouse.x * reach
            joint.y += 0.24 * reaction.mouse.y * reach
            // Transfer support to the typing forearm before the wrist lands on the key.
            let unfold = min(1, typing.left.reach * 2) * rest
            if skin != .tiger && unfold > 0 {
                let elbow = TypingForearm.elbow(for: typing.left, near: true)
                drawTypingArm(elbow: elbow, tip: pt(x, y), near: true, unfold: unfold)
            }
        }
        if skin == .tiger { x += cubWrist(true) }
        let elbow = pt(x + (joint.x - x) * open, y + (joint.y - y) * open)
        let wrist = pt(x + 25 * reach, y - 8 * reach)
        if skin == .tiger {
            cubReach(from: pt(325,826), to: wrist, open: min(1, 1.48 * reach + 0.76 * up))
        } else {
            drawRaisedLeg(elbow: elbow, wrist: wrist, unfold: open)
        }
        g.saveGState()
        defer { g.restoreGState() }
        let key = reaction.mouseContact == nil ? 0 : rest
        let turn = -0.28 * reach - 0.12 * up + key * (-0.00084 * typing.left.dx + 0.10 * typing.left.lift)
        let scale = CGAffineTransform(translationX: x, y: y).rotated(by: turn)
            .scaledBy(x: 1 - 0.10 * reach + 0.06 * press + key * 0.08 * typing.left.pressure,
                      y: 1 + 0.06 * up - 0.11 * press - key * 0.12 * typing.left.pressure)
            .translatedBy(x: -410, y: -988)
        var transform = scale
        let paw = outline.copy(using: &transform)!
        g.saveGState()
        g.translateBy(x: 2, y: 6 + key * 42 * typing.left.lift)
        fill(paw, 0x3e2028, 0.24 * (rest + press) - key * 0.15 * typing.left.lift)
        g.restoreGState()
        // Render in the arm's coordinates so there is no cuff across the wrist.
        if skin == .tiger {
            shade(paw,skin.ramp(.foldedLeg,[]),pt(x,y-42),pt(x,y+56))
        } else {
            clip(paw) { mouseCoat(wrist, length: hypot(wrist.x - elbow.x, wrist.y - elbow.y), open: open) }
        }
        g.saveGState()
        g.concatenate(scale)
        g.saveGState()
        g.setAlpha(rest)
        shade(outline, skin.ramp(skin.bib, [0x754033, 0x57312c, 0x3a2225]), pt(494, 932), pt(503, 1036))
        line(outline, 0x2b171d, 3.7)
        g.restoreGState()
        g.saveGState()
        g.setAlpha(open)
        line(path(477, 1014).q(470, 1024, 455, 1021).q(442, 1043, 411, 1034)
            .q(392, 1048, 371, 1035).q(320, 1035, 332, 984).q(339, 959, 367, 958), 0x2b171d, 3.7)
        g.restoreGState()
        details()
        g.restoreGState()
        // The mouse paw turns independently. Follow the forearm, never
        // the toe transform. A foreshortened elbow has no reliable axis.
        if let cuff = reaction.wristGear {
            let dx = elbow.x - wrist.x, dy = wrist.y - elbow.y
            let length = hypot(dx, dy)
            let follow = min(1, length / 90) * open
            let turn = atan2(dx, max(58, dy))
            let angle = -0.53 + (turn + 0.53) * follow
            let radius = 52 + min(24, max(0, length - 94) * 0.25) * follow
            let center = pt(wrist.x + radius * sin(angle), wrist.y - radius * cos(angle))
            cuff(g, center, angle)
        }
    }

    // The wrist turns around the side of the paw as the pads rotate from
    // desk to cheek. Keep the gauze in forearm space, outside the toe clip.
    private func rollingCuff(at center: CGPoint, lift: CGFloat, inward: Bool) {
        guard let cuff = reaction.wristGear else { return }
        let u = lift * lift * (3 - 2 * lift)
        let finish: CGFloat = inward ? 2.89 : -2.64
        let angle = -0.53 + (finish + 0.53) * u
        let radius = 52 + (inward ? 15 : 22) * u
        let at = pt(center.x + radius * sin(angle), center.y - radius * cos(angle))
        cuff(g, at, angle)
    }

    // The elbow stays low against the chest. The knuckles roll inward,
    // exposing the back of the paw and keeping the pads against the cheek.
    private func drawNuzzlePaw(_ outline: CGPath, details: () -> Void) {
        let up = nuzzle.lift
        let fold = nuzzle.tuck
        let pressure = nuzzle.follow
        let arc = 4 * up * (1 - up)
        let landing = 1 - up
        let shift = skin == .tiger ? cubWrist(true) : 0
        let x = 410 + shift - 135 * up - 71 * arc - 21 * pressure + landing * typing.left.dx
        let y = 988 - 256 * up + 26 * pressure - 11 * nuzzle.peek * up + 5 * nuzzle.settle + landing * typing.left.dy
        let roll = -0.42 * arc + 0.49 * fold - 0.16 * pressure
        if up > 0 {
            // Unfold from behind the resting paw. Grow the visible outline
            // rather than fading the arm over the fur and keyboard.
            let unfold = min(1, up * 4)
            let reach = shoulderRoll
            let elbow = pt(410 - (75 + 27 * reach + 19 * arc) * unfold,
                           988 - (49 + 22 * reach - 4 * pressure) * unfold)
            let wrist = pt(x - 9 * fold, y + 15 * fold)
            drawRaisedLeg(elbow: elbow, wrist: wrist, unfold: unfold)
        }
        defer { rollingCuff(at: pt(x, y), lift: up, inward: true) }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: x, y: y)
        g.rotate(by: roll)
        g.scaleBy(
            x: 1 - 0.15 * up + 0.055 * pressure + 0.065 * nuzzle.settle,
            y: 1 + 0.09 * up - 0.12 * pressure - 0.12 * nuzzle.settle)
        g.translateBy(x: -410, y: -988)
        if up < 0.45 {
            g.saveGState()
            g.translateBy(x: 2, y: 6 + 65 * up)
            fill(outline, 0x3e2028, 0.24 * (1 - up / 0.45))
            g.restoreGState()
        }
        if fold == 0 {
            shade(outline, skin.ramp(skin.bib, [0x754033, 0x57312c, 0x3a2225]), pt(494, 932), pt(503, 1036))
            line(outline, 0x2b171d, 3.7)
            details()
            return
        }
        g.translateBy(x: 410, y: 988)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * fold }
        let paw = path(mix(-78, -69), mix(-4, -2))
            .q(mix(-71, -77), mix(-29, -42), mix(-43, -43), mix(-30, -46))
            .q(mix(-19, -21), mix(-58, -78), mix(0, 7), mix(-54, -55))
            .c(mix(32, 34), mix(-58, -68), mix(60, 54), mix(-48, -53), mix(70, 53), mix(-25, -32))
            .q(mix(88, 85), mix(6, -17), mix(67, 65), mix(26, 13))
            .q(mix(60, 58), mix(36, 31), mix(45, 34), mix(33, 35))
            .q(mix(32, 16), mix(55, 51), mix(1, -8), mix(46, 47))
            .q(mix(-18, -34), mix(60, 53), mix(-39, -52), mix(47, 32))
            .q(mix(-90, -69), mix(47, 17), mix(-78, -69), mix(-4, -2)).z
        g.saveGState()
        g.translateBy(x: 9 * fold, y: -5 * fold)
        fill(paw, 0x4e2025, 0.20 * fold)
        g.restoreGState()
        shade(paw, skin.ramp(skin.bib, [0x904d38, 0x60312b, 0x392025]), pt(-24, -56), pt(9, 49))
        line(paw, 0x2b171d, 3.8)
        clip(paw) {
            if fold < 0.70 {
                g.saveGState()
                g.setAlpha(1 - fold / 0.70)
                g.translateBy(x: -410, y: -988 + 49 * fold)
                details()
                g.restoreGState()
            }
            g.setAlpha(fold)
            fill(path(-43, -47).q(-30, -35, -37, -6).q(-36, -29, -50, -49), 0x31171c)
            fill(path(6, -56).q(21, -32, 6, -13).q(13, -37, -1, -55), 0x31171c)
            fill(path(54, -34).q(49, -16, 37, -6).q(46, -21, 48, -36), 0x31171c)
            fill(
                path(-69, 3).q(-66, -37, -43, -41).q(-27, -60, -6, -60)
                    .l(-32, -73).l(-83, -48).z, 0xffba68)
        }
    }

    // The elbows roll under the ruff. Both the point and the toes share
    // this outline, so the wrist can fold without opening a seam.
    private func drawKneadingPaw(_ paw: SiameseKnead.Paw, left: Bool, center: CGPoint, open: CGFloat) {
        let press = min(paw.pressure, open)
        let up = min(paw.lift, open)
        let sign: CGFloat = left ? 1 : -1
        let elbowX = (-62 + 52 * up + sign * 9 * knead.rock) * open
        let elbowY = -open * (113 + 20 * paw.reach - 91 * up) + 3 * (1 - open)
        let span = 76 + 23 * press + 6 * up
        let tip = 46 - 5 * press + 5 * up
        let gap = 3 + 25 * press
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: center.x, y: center.y)
        // Emerge from behind the resting paw without a second set of toes.
        let emerge = min(1, open / 0.42)
        g.scaleBy(x: sign * (0.95 + 0.05 * emerge), y: (left ? 0.93 : 0.81) + (left ? 0.07 : 0.19) * emerge)
        g.rotate(by: 0.10 * up - 0.035 * press)

        let outerX = elbowX - 70
        let outerY = elbowY + 3
        let outside = path(-span, 2)
            .c(-63 - 20 * up, -27 + 22 * up, outerX - 9 * open, outerY + 56 * open - 47 * up, outerX, outerY)
        func toes(_ p: CGMutablePath) {
            p.c(elbowX + 86, elbowY - 11 + 43 * open - 31 * up, 50 + 30 * up, -46 + 37 * up, span, 1)
                .c(span + 18, 36, 56 + 23 * press, tip + 5, 41 + 10 * press, tip - 9 - gap)
                .c(45 + 22 * press, tip + 7, 7, tip + 15, 0, tip - gap)
                .c(-7, tip + 15, -43 - 24 * press, tip + 8, -39 - 12 * press, tip - gap)
                .c(-59 - 24 * press, tip + 5, -span - 18, tip - 6, -span, 2)
        }
        let arm = outside.mutableCopy()!
        arm.c(outerX + 7, elbowY - 75, elbowX + 39, elbowY - 81, elbowX + 67, elbowY - 11)
        toes(arm)
        arm.closeSubpath()
        let inside = path(elbowX + 67, elbowY - 11)
        toes(inside)
        g.saveGState()
        g.translateBy(x: 3, y: 7 + 18 * up)
        fill(arm, 0x42212b, (skin == .tiger ? 0.06 : 0.19) * open)
        g.restoreGState()
        shade(arm, skin.ramp(.coat, [0x9c604b, 0x733d33, 0x512b29, 0x371d23]),
              pt(elbowX - 14, elbowY - 60), pt(0, tip))
        // Keep the pale toes in palm coordinates as they spread and flex.
        if skin == .tiger {
            // Move the coat boundary with the flexing carpus. The upper
            // part of the band is painted in the same space on the arm.
            clip(arm) { cubWristCoat(elbowX, paw, open, foreground: true) }
        }
        line(outside, 0x442029, 3.3)
        line(inside, 0x391a20, 3.5)
        clip(arm) {
            fill(path(elbowX + 22, elbowY - 50)
                .q(elbowX + 48, elbowY - 7, 40, -27)
                .q(66, -15, 65, 39).l(135, 63).l(111, elbowY - 59),
                 0x311725, skin == .tiger ? 0.08 + 0.05 * up : 0.15 + 0.14 * up)
            for toe in -1...1 {
                let i = CGFloat(toe)
                let x = i * (40 + 11 * press)
                let end = tip - gap - (toe == 1 ? 9 : 0)
                let root = i * (32 - 10 * press) - 12 + 11 * up
                fill(path(root, -16 - 12 * up)
                    .q(x + 8, 10, x + 3, end + 4)
                    .l(x - 4, end + 4).q(x, 10, root, -16 - 12 * up), 0x32161d)
            }
            if left && (skin == .tiger || open >= 0.42) { reaction.wristGear?(g, pt(0,-36), -0.1) }
            if press > 0 {
                for i in [-1.5, -0.5, 0.5, 1.5] as [CGFloat] {
                    let y = tip - (i == 1.5 ? 28 : (i == -1.5 ? 21 : 11))
                    fill(oval(i * 50, y, 4.2, 6.6), 0xffc96c, 0.57 * press)
                }
            }
        }
    }

    // The forearm is behind the chin, the toes in front. Both passes
    // sample the same coat in body coordinates as the wrist rolls over.
    private func groomingCoat(_ shape: CGPath, origin: CGPoint = .zero) {
        let up = lick.lift
        let start = pt(260 + 23 * up - origin.x, 907 - 195 * up - origin.y)
        let end = pt(308 + 109 * up - origin.x, 1004 - 78 * up - origin.y)
        if skin == .tiger {
            // At lift zero match drawNearPoint. Rotate the white sock with
            // the wrist while the upper arm retains its own coat.
            shade(shape, skin.ramp(.foldedLeg, []), start, end)
        } else {
            shade(shape, skin.ramp(.coat, [0x8c5544, 0x603532, 0x40202a]), start, end)
        }
    }

    // Keep the elbow under the ruff as the wrist rolls up toward the muzzle.
    // The near point stays on the torso, even when the paw foreshortens it.
    private func drawGroomingForearm() {
        let up = lick.lift
        let x = lick.paw.x, y = lick.paw.y
        let bottom = 1017 - 70 * up
        let outer = 218 + 26 * up
        let edge = path(outer, 953 - 60 * up)
            .c(308 - 70 * up, 837 - 34 * up, x + 1 - 106 * up, y - 88 + 46 * up,
               x + 61 - 82 * up, y - 12 - 36 * up)
        let wrist = pt(x + 61 - 62 * up, y - 12 + 44 * up)
        func innerEdge(_ p: CGMutablePath) {
            p.c(x + 59 - 91 * up, y + 52 + 14 * up,
                458 - 57 * up, bottom + 16 - 22 * up, 319, bottom + 26 - 27 * up)
        }
        let fore = edge.mutableCopy()!
        fore.addLine(to: wrist)
        innerEdge(fore)
        fore.c(236 + 28 * up, bottom + 29 - 25 * up, 206 + 38 * up, bottom + 29 - 28 * up, outer, 953 - 60 * up).closeSubpath()
        groomingCoat(fore)
        clip(fore) {
            let rim = CGGradient(colorsSpace: space,
                                 colors: [color(0xedaa78, 0), color(0xedaa78, 0.54 * up)] as CFArray, locations: nil)!
            g.drawLinearGradient(rim, start: pt(320, bottom - 54), end: pt(255, bottom + 20),
                                 options: [.drawsAfterEndLocation])
            fill(path(outer, bottom - 11).q(outer, bottom - 156, x - 90, y + 18)
                .q(outer + 11, bottom - 148, outer, bottom - 11), 0xffc781, 0.61 * up)
        }
        let inside = path(wrist.x, wrist.y)
        innerEdge(inside)
        fill(path(258, 936).q(326, 845, 436, 937).q(318, 884, 276, 976), 0x48232d, (skin == .tiger ? 0.12 : 0.65) * max(0, 1 - 4 * up))
        g.saveGState()
        g.setAlpha(up)
        g.saveGState()
        g.translateBy(x: 7, y: 5)
        line(inside, 0xdba17e, 9)
        g.restoreGState()
        line(inside, 0x472126, 3.4)
        line(edge, 0x633431, 2.7)
        g.restoreGState()
    }

    private func drawGroomingPaw(at center: CGPoint, details: () -> Void) {
        let up = lick.lift
        let turn = up * up * (3 - 2 * up)
        let x = center.x, y = center.y
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: x, y: y)
        g.scaleBy(x: 1 + 0.06 * lick.settle, y: 1 - 0.10 * lick.settle)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * turn }
        let outer = path(-78, -4)
            .q(mix(-71, -57), mix(-29, -40), mix(-43, -25), mix(-30, -49))
        func fingers(_ p: CGMutablePath) {
            p.q(mix(-19, 5), mix(-58, -61), mix(24, 41), mix(-54, -46))
                .c(mix(68, 76), mix(-57, -32), mix(98, 89), mix(2, 4), mix(67, 58), mix(26, 15))
                .q(mix(60, 53), mix(36, 35), mix(45, 32), mix(33, 37))
                .q(mix(32, 22), mix(55, 57), mix(1, -7), mix(46, 53))
        }
        let front = path(mix(-43, -25), mix(-30, -49))
        fingers(front)
        func heel(_ p: CGMutablePath) {
            p.q(mix(-18, -47), mix(60, 56), mix(-39, -52), mix(47, 35))
                .q(mix(-90, -83), mix(47, 39), -78, -4)
        }
        let back = path(mix(1, -7), mix(46, 53))
        heel(back)
        let paw = outer.mutableCopy()!
        fingers(paw)
        heel(paw)
        paw.closeSubpath()
        let fold = min(1, 1.6 * turn)
        g.saveGState()
        g.translateBy(x: 2 + 8 * up, y: 6 + 6 * up)
        fill(paw, 0x3e2028, 0.24 * (1 - fold))
        g.restoreGState()
        if skin == .tiger {
            shade(paw, skin.ramp(.foldedLeg, []), pt(6 - 24 * turn, -50), pt(20, 55))
        } else {
            groomingCoat(paw, origin: pt(x, y))
        }
        g.saveGState()
        g.setAlpha(1 - fold)
        shade(paw, skin.ramp(skin.bib, [0x754033, 0x57312c, 0x3a2225]), pt(84, -56), pt(93, 48))
        line(outer, 0x2b171d, 3.7)
        line(back, 0x2b171d, 3.7)
        g.restoreGState()
        line(front, 0x2b171d, 3.7)
        clip(paw) {
            if turn < 1 {
                g.saveGState()
                g.setAlpha(1 - turn)
                g.translateBy(x: -410, y: -988 + 23 * turn)
                details()
                g.restoreGState()
            }
            g.setAlpha(turn)
            fill(path(-41, 16).q(-28, 53, 39, 12).l(69, -1).l(65, 59)
                .q(-42, 73, -41, 16), 0x341320, 0.34)
            fill(path(-11, 50).q(-38, 46, -38, 21)
                .q(-24, 61, 29, 35).q(24, 56, -11, 50), 0x30181e)
            fill(path(32, 39).q(38, 3, 3, -6).q(42, -5, 36, 39), 0x2b151b)
            fill(path(57, 18).q(62, -13, 35, -24).q(68, -16, 61, 23), 0x2b151b)
        }
        rollingCuff(at: .zero, lift: up, inward: false)
    }

    // Draw last so the tip passes over the fur. The lip travels with the
    // muzzle transform while the tip follows the independently moving paw.
    private func drawLick(from lip: CGPoint) {
        let out = lick.tongue
        let contact = lick.contact
        let dx = contact.x - lip.x, dy = contact.y - lip.y
        let length = hypot(dx, dy)
        let reach = out * length
        let radius = min(25 * out, reach * 0.48)
        let w = 21 * out
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: lip.x, y: lip.y)
        g.rotate(by: atan2(-dx, dy))
        let tongue = path(-w, 0)
            .c(-w - 5 * out, reach * 0.22, -radius, reach * 0.40, -radius, reach - radius)
            .c(-radius, reach + 0.36 * radius, radius, reach + 0.36 * radius, radius, reach - radius)
            .q(radius, reach * 0.45, w, 0)
            .q(0, -7 * out, -w, 0).z
        g.saveGState()
        g.translateBy(x: 2 * out, y: 4 * out)
        fill(tongue, 0x401b27, 0.37 * out)
        g.restoreGState()
        shade(tongue, [0xb54e58, 0xef7678, 0xffaaa0], .zero, pt(0, max(1, reach)))
        line(tongue, 0x57212a, 3.3 * out)
        fill(path(-3 * out, 0).q(-3 * out, reach * 0.29, 2 * out, reach * 0.65)
            .q(0, reach * 0.31, 3 * out, 0), 0xaa3c50, 0.60)
        fill(oval(-0.48 * radius, reach * 0.68, 2.7 * out, 5.7 * out), 0xffddbe, 0.76)
    }

    struct Interaction {
        var left: CGFloat = 0, right: CGFloat = 0
        var leftTarget = CGPoint(x: 410, y: 988)
        var rightTarget = CGPoint(x: 618, y: 970)
        var relativeToLip = false
        var shift: CGFloat = 0, drop: CGFloat = 0, roll: CGFloat = 0
        var sway: CGFloat = 0, squash: CGFloat = 0, tail: CGFloat = 0
        var eyes: CGFloat = 0, dilation: CGFloat = 0
        var gaze: CGPoint?
        var chew: CGFloat = 0, tongue: CGFloat = 0
        var mouse = CGPoint.zero
        var mouseContact: CGPoint?
        var press: CGFloat = 0
        var foot: CGPoint?
        var footLift: CGFloat = 0
        var catchFish: CGFloat?
        var bites = 0
        var drink = false
        var peace: CGFloat = 0
        var toMouth: CGFloat = 0
        var prop: ((CGContext, CGPoint) -> Void)?
        var leftLid: CGFloat = 0, rightLid: CGFloat = 0
        var cheek: CGFloat = 0
        var touchFace = false
        var earGear: ((CGContext, CGPath) -> Void)?
        var headGear: ((CGContext, CGPoint, CGPoint, CGFloat) -> Void)?
        var bodyGear: ((CGContext, CGPoint, CGPoint) -> Void)?
        var wristGear: ((CGContext, CGPoint, CGFloat) -> Void)?
    }

    // Resolve both arms from a single contact, after the head transform.
    // All coordinates here stay in the same space as the coat and keyboard.
    private func drawInteraction(lip: CGPoint) {
        let r = reaction
        func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            pt(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        }
        var left = r.leftTarget, right = r.rightTarget
        var item: CGPoint?
        if let caught = r.catchFish {
            let hold = mix(pt(503, 797), pt(lip.x + 19, lip.y + 53 - 30 * r.chew), r.toMouth)
            let middle = min(2, CGFloat(r.bites)) * 24
            item = pt(hold.x - middle, -38 + (hold.y + 38) * caught)
            left = pt(hold.x - 94 + middle * 0.49, hold.y + 65)
            right = pt(hold.x + 94 - middle * 0.49, hold.y + 65)
        } else if r.drink {
            let hold = mix(pt(594, 802), pt(lip.x + 18, lip.y + 49), r.toMouth)
            right = pt(hold.x + 41, hold.y + 55)
            item = mix(pt(574, 932), hold, r.right)
        } else if r.relativeToLip {
            right = pt(lip.x + right.x, lip.y + right.y)
        }
        var grips: [(CGPoint, CGFloat, Bool)] = []
        func arm(_ near: Bool, _ goal: CGPoint, _ weight: CGFloat) {
            guard weight > 0.001 else { return }
            let start = near ? pt(410, 988) : pt(618, 970)
            let sign: CGFloat = near ? -1 : 1
            let base = pt((near ? 338 : 694) + r.sway * 0.22, 908)
            let reach = min(1, hypot(goal.x - base.x, goal.y - base.y) / 450)
            let arc = 4 * weight * (1 - weight)
            var wrist = mix(start, goal, weight)
            wrist.y -= 49 * arc
            wrist.x += sign * 21 * arc
            let delta = hypot(wrist.x - base.x, wrist.y - base.y)
            let limit: CGFloat = r.touchFace ? 532 : 456
            if delta > limit {
                wrist = mix(base, wrist, limit / delta)
            }
            let rise = min(1, max(0, (954 - wrist.y) / 203))
            let elbow = pt(base.x + sign * (21 * rise + 10 * arc) + (wrist.x - base.x) * 0.29,
                           base.y - 48 * rise - 0.27 * max(0, 745 - wrist.y) + 19 * (1 - rise))
            if r.touchFace {
                let bend = mix(start, pt(220 - 39 * arc, 824 + 32 * arc), weight)
                drawRaisedLeg(elbow: bend, wrist: wrist, unfold: min(1, 4 * weight))
                grips.append((wrist, -0.66 * weight, true))
                return
            }
            let span = LimbSpan(elbow, 80, wrist, 58, bend: sign * 0.16)
            let shadow = LimbSpan(pt(elbow.x + 6, elbow.y + 11), 82, pt(wrist.x + 6, wrist.y + 11), 62)
            fill(shadow.path, 0x582431, min(0.19, weight * 0.24))
            // Feather the shoulder into the cream fur, keeping a solid forearm
            // even when the wrist crosses back over the elbow.
            let join = LimbSpan(pt(base.x, 806), 84, elbow, 80)
            clip(join.path) {
                let stops = [color(0xffddb2, 0), color(0xf4be95, 0.54), color(skin != .siamese ? 0xeecebc : 0x935540)]
                if let gradient = CGGradient(colorsSpace: space, colors: stops as CFArray, locations: [0, 0.58, 1]) {
                    g.drawLinearGradient(gradient, start: pt(base.x, 730), end: pt(elbow.x, max(800, elbow.y + 35)),
                                         options: .drawsAfterEndLocation)
                }
            }
            shade(span.path, skin.ramp(.coat, [0x9f604b, 0x65362f, 0x3b2029]),
                  pt(elbow.x - 97, elbow.y - 46), pt(elbow.x + 93, elbow.y + 46))
            clip(span.path) {
                let light = SiameseLight(g)
                light.limb(elbow, wrist, radius: 65, power: 0.60)
                light.round(elbow.x, elbow.y, 83, 79, 0.47)
                light.shadow(wrist.x, wrist.y + 13, 94, 69, 0.51)
            }
            let angle = sign * (rise * 0.54 + 0.22 * reach * weight)
            if near {
                let axis = atan2(elbow.x - wrist.x, wrist.y - elbow.y)
                let length = max(1, hypot(elbow.x - wrist.x, elbow.y - wrist.y))
                reaction.wristGear?(g, mix(wrist, elbow, min(0.72, 82 / length)), axis)
            }
            grips.append((wrist, angle, near))
        }
        arm(false, right, r.right)
        arm(true, left, r.left)
        if let center = item { r.prop?(g, center) }
        for (wrist, angle, near) in grips {
            g.saveGState()
            g.translateBy(x: wrist.x, y: wrist.y)
            g.rotate(by: angle)
            g.scaleBy(x: near ? 1 : -1, y: 1)
            if !near && r.peace > 0 {
                for side: CGFloat in [-1,1] {
                    let toe = LimbSpan(pt(side*23,-16), 31, pt(side*43,-83*r.peace), 24)
                    shade(toe.path, skin.ramp(.coat, [0x91523c,0x4b2427]), pt(-32,-79), pt(42,-37))
                    line(toe.path, ink, 3.4)
                    fill(oval(side*42, -78*r.peace, 12, 17),0xf2a490)
                }
            }
            let pad = path(-76, 5).c(-73,-44,-39,-55,-5,-55)
                .q(46,-56,54,-32).c(84,-14,76,26,55,35)
                .q(36,55,7,47).q(-22,57,-45,42).q(-74,39,-76,5).z
            shade(pad, skin.ramp(skin.bib, [0x8c4f3a, 0x59302e, 0x361d23]), pt(-20,-61), pt(15,49))
            line(path(-74,-5).q(-66,-52,-4,-54).q(34,-55,50,-36),0xffbf71,3.8)
            line(path(57,-29).q(92,2,55,35).q(36,55,7,47).q(-22,57,-45,42),0x321a20,3.4)
            for x: CGFloat in [-24, 13, 43] {
                line(path(x,44).q(x + 9,-2,x - 9,-24),0x321a20,3.7)
            }
            g.restoreGState()
        }
    }

    private func drawBackFoot() {
        guard let tip = reaction.foot else { return }
        let weight = reaction.footLift
        let ankle = pt(931 + (tip.x - 931) * 0.46, 924 + 79 * weight)
        let lower = LimbSpan(ankle, 60, tip, 46, bend: -0.26)
        let upper = LimbSpan(pt(934, 849), 82, ankle, 59)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 934, y: 849)
        g.scaleBy(x: weight, y: weight)
        g.translateBy(x: -934, y: -849)
        shade(upper.path, skin.ramp(.coat, [0xffdcac, 0xcb876d, 0x734136]), pt(926, 815), ankle)
        shade(lower.path, skin.ramp(.coat, [0xa9634a, 0x592e2c, 0x341b24]), ankle, tip)
        let paw = oval(tip.x, tip.y, 57, 40)
        shade(paw, skin.ramp(skin.bib, [0x8b4b38, 0x391e26]), pt(tip.x,tip.y-40), pt(tip.x,tip.y+36))
        line(paw, ink, 3)
        for x: CGFloat in [-20, 8] {
            line(path(tip.x+x,tip.y+36).q(tip.x+x-7,tip.y+15,tip.x+x,tip.y-14), ink, 4)
        }
    }

    // The elbow stays below the ruff. Project the dressing on the curved
    // forearm, independently of the fingertip rotation and key compression.
    private struct TypingForearm {
        static let bend: CGFloat = 0.20
        let elbow, center: CGPoint
        let angle, projection: CGFloat

        static func elbow(for motion: SiameseTyping.Paw, near: Bool) -> CGPoint {
            CGPoint(x: near ? 324 + 0.15 * motion.dx : 691 + 0.12 * motion.dx,
                    y: 926 - 47 * motion.lift)
        }

        init(tip: CGPoint, motion: SiameseTyping.Paw) {
            let reach = min(1, motion.reach * 2)
            let roll = reach * reach * (3 - 2 * reach)
            elbow = Self.elbow(for: motion, near: true)
            let dx = tip.x - elbow.x, dy = tip.y - elbow.y
            let length = hypot(dx, dy)
            // Keep the band on the visible side when the shortened wrist
            // points out of the screen, especially during the return stroke.
            let exposed = min(1, max(0, (length - 62) / 78))
            let amount = roll * exposed
            let axis = atan2(-dx, max(4, dy))
            let radius = 52 + 22 * amount
            let t = min(0.84, radius / max(1, length))
            let bend = Self.bend * amount
            angle = -0.53 + (axis + 0.53) * roll - bend * (1 - 2 * t)
            let radial = -0.53 + (axis + 0.53) * roll - bend * (1 - t)
            center = CGPoint(x: tip.x + sin(radial) * radius, y: tip.y - cos(radial) * radius)
            projection = 1 - 0.23 * roll * (1 - exposed)
        }
    }

    private func drawChestTufts(_ bunch: CGFloat) {
        line(path(328, 762).q(321, 795 - 14 * bunch, 355 + 22 * bunch, 835 - 21 * bunch)
            .q(347 + 21 * bunch, 812 - 18 * bunch, 361 + 15 * bunch, 788 - 8 * bunch), 0x78423a, 2.5)
        line(path(360 + 15 * bunch, 809 - 10 * bunch)
            .q(364 + 22 * bunch, 856 - 20 * bunch, 404 + 36 * bunch, 878 - 23 * bunch)
            .q(385 + 35 * bunch, 856 - 23 * bunch, 395 + 33 * bunch, 819 - 11 * bunch), 0x805049, 2.5)
    }

    // Reuse the very same coat markings at rest and when the wrist folds back.
    private func drawNearPoint(_ a: CGFloat, _ lx: CGFloat, _ ly: CGFloat) {
        let leftPoint = path(218 - 64 * a, 953 + 32 * a)
            .c(308 - 99 * a, 837 + 39 * a, 411 - 85 * a, 900 - 34 * a, 471 - 86 * a, 976 - 16 * a)
        leftPoint.l(469 - 110 * a, 1040).l(206 - 63 * a, 1046)
        shade(leftPoint, skin.ramp(skin.bib, [0x8c5544, 0x603532, 0x40202a]), pt(260 - 51 * a, 907 - 38 * a), pt(308 + lx, 1004 + ly))
        fill(path(258 - 71 * a, 936).q(326 - 65 * a, 845, 436 - 89 * a, 937)
            .q(318 - 88 * a, 884, 276 - 94 * a, 976), 0x48232d, (skin != .siamese ? 0.12 : 0.65) * (1 - a))
    }

    private func drawFarPoint(_ b: CGFloat, _ rx: CGFloat, _ ry: CGFloat) {
        let rightPoint = path(577 + rx - 33 * b, 992 + ry)
            .c(606 + rx - 4 * b, 908 + ry - 6 * b, 719 + rx - 25 * b, 844 + ry, 785 + rx - 29 * b, 912 + ry)
            .q(807 + rx, 983 + ry, 748 + rx, 1007 + ry).l(621 + rx, 1038 + ry)
        shade(rightPoint, skin.ramp(skin.bib, [0x865242, 0x613633, 0x39202a]), pt(681 + rx, 879 + ry), pt(717 + rx, 989 + ry))
        fill(path(578 + rx, 954 + ry).q(694 + rx, 835 + ry, 769 + rx, 926 + ry)
            .q(729 + rx, 862 + ry, 620 + rx, 929 + ry), 0x4d2330, (skin != .siamese ? 0.13 : 0.72) * (1 - b))
    }

    private func drawTypingArm(elbow: CGPoint, tip: CGPoint, near: Bool, unfold: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        let sign: CGFloat = near ? 1 : -1
        g.translateBy(x: elbow.x, y: elbow.y)
        g.scaleBy(x: sign, y: 1)
        let x = (tip.x - elbow.x) * sign, y = tip.y - elbow.y
        // Work in elbow space with positive x toward the chest. The two
        // cubics share a tangent at the elbow, including outward reaches.
        let length = hypot(x, y)
        let turn = atan2(x, max(40, y))
        let out = min(1, max(0, -x / 105))
        let sx = 56 * cos(turn), sy = 56 * sin(turn)
        let top = 786 - elbow.y
        let outside = near ? 275 - elbow.x : elbow.x - 685
        let bend = pt((near ? -84 : -80) + 8 * out, -2 - 30 * out)
        let tangent = pt(-38 * out, 47 - 14 * out)
        let fold = 1 + 0.9 * (1 - unfold)
        let sweep = x * (x < 0 ? 0.24 : 0.60 + 0.26 * (1 - unfold))
        let edge = path(outside, top)
            .c(outside - 8, top + 44, bend.x - tangent.x, bend.y - tangent.y, bend.x, bend.y)
            .c(bend.x + tangent.x * fold, bend.y + tangent.y * fold,
               x - sx - sweep, 0.68 * y + sy, x - sx, y + sy)
            .q(x + sy, y + sx, x + sx, y - sy)
            .c(0.64 * x + sx, 0.72 * y - sy, 76, 1 + 54 * out, 67, -38)
            .q(54, top + 38, 29, top)
            .q(0, top - 7, outside, top).z
        clip(edge) {
            // Composite the lit coat once so its dark base never outlines the cream fur.
            g.beginTransparencyLayer(auxiliaryInfo: nil)
            defer { g.endTransparencyLayer() }
            // Start the opaque coat inside the solid cream band of the
            // chest gradient. Only the highlight above it blends into fur.
            let join = top + 0.29 * (25 - top)
            let bounds = edge.boundingBox
            g.saveGState()
            g.clip(to: CGRect(x: bounds.minX, y: join, width: bounds.width, height: bounds.maxY - join))
            let coat = CGGradient(colorsSpace: space,
                colors: skin.ramp(.foldedLeg, [0x432128, 0x5b2d2b, 0x66332f, 0x804036, 0x9b5948]).map { color($0) } as CFArray,
                locations: [0, 0.28, 0.55, 0.8, 1])!
            g.drawRadialGradient(coat, startCenter: pt(x, y), startRadius: 18,
                                 endCenter: pt(x, y), endRadius: max(166, length + 66),
                                 options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            let light = SiameseLight(g)
            light.limb(.zero, pt(x, y), radius: 61, power: 0.56 * unfold)
            light.shadow(20, 16, 114, 69, 0.26 * (1 - unfold))
            g.restoreGState()
            let warmTones = skin != .siamese
                ? [color(0xfff9ed, 0), color(0xfff9ed), color(0xfff9ed), color(0xf6e6d9),
                   color(0xceafab, 0.56), color(0xceafab, 0)]
                : [color(0xffdbb2, 0), color(0xffdbb2), color(0xffdbb2), color(0xf1bd96),
                   color(0xd59873, 0.56), color(0xbf6a54, 0)]
            let warm = CGGradient(colorsSpace: space, colors: warmTones as CFArray,
                locations: [0, 0.18, 0.36, 0.52, 0.74, 1])!
            g.drawLinearGradient(warm, start: pt(0, top), end: pt(near ? -11 : 10, 25), options: [])
            if unfold < 1 {
                g.scaleBy(x: sign, y: 1)
                g.translateBy(x: -elbow.x, y: -elbow.y)
                g.setAlpha(1 - unfold)
                if near { drawNearPoint(0, 0, 0) }
                else { drawFarPoint(0, 0, 0) }
            }
        }
        if near {
            g.setAlpha(unfold)
            let drift = (926 - elbow.y) * 0.26
            g.translateBy(x: -elbow.x, y: -elbow.y - drift)
            let fringe = path(324, 764).q(320, 799, 355, 835).q(350, 816, 360, 793)
                .q(360, 847, 404, 880).q(388, 843, 405, 791).l(390, 756).z
            clip(fringe) {
                let tips = CGGradient(colorsSpace: space,
                    colors: [color(0xffdfb7, 0), color(0xffdbb3), color(0xe9b48e)] as CFArray,
                    locations: [0, 0.44, 1])!
                g.drawLinearGradient(tips, start: pt(365, 775), end: pt(379, 889), options: .drawsAfterEndLocation)
            }
            g.setAlpha(1)
            drawChestTufts(0)
        }
    }

    private func drawPaws() {
        let far = path(550, 959).q(551, 940, 576, 936)
            .q(613, 920, 642, 937).q(704, 939, 690, 981)
            .q(682, 1002, 658, 1004).q(648, 1020, 616, 1010)
            .q(590, 1019, 568, 1001).q(528, 996, 550, 959).z
        let near = path(332, 984).q(339, 959, 367, 958)
            .q(391, 930, 434, 934).c(478, 931, 508, 990, 477, 1014)
            .q(470, 1024, 455, 1021).q(442, 1043, 411, 1034)
            .q(392, 1048, 371, 1035).q(320, 1035, 332, 984).z
        // Anchor each foreleg at the shoulder and bend it to the travelling wrist.
        func wrist(_ motion: SiameseTyping.Paw, near: Bool, outline: CGPath, details: () -> Void) {
            let x: CGFloat = near ? 410 : 618
            let y: CGFloat = near ? 988 : 970
            let extensionAmount = near ? stretch.near : stretch.far
            let weight = extensionAmount * (0.5 + 0.5 * stretch.press)
            let paw = near ? knead.left : knead.right
            let grooming = near && (lick.lift > 0 || lick.settle > 0)
            let wrist = grooming ? lick.paw : stretch.leg(leading: near).wrist
            let travel = 1 - (grooming ? lick.lift : extensionAmount)
            let endX = wrist.x + motion.dx * travel + paw.offset.x * (1 - motion.reach)
                + (skin == .tiger ? cubWrist(near) : 0)
            let endY = wrist.y + motion.dy * travel + paw.offset.y * (1 - motion.reach)
            let hold = knead.stand * (1 - motion.reach)
            if hold > 0 {
                drawKneadingPaw(paw, left: near, center: pt(endX, endY), open: hold)
                if skin == .tiger || hold >= 0.42 { return }
            }
            // Transfer support to the typing arm as the raised wrist returns.
            let reach = grooming ? motion.reach * travel * travel : motion.reach
            let tip = pt(endX, endY)
            if skin == .tiger && reach > 0 && !grooming {
                let anchor = pt((near ? 337 : 724) + 0.49 * motion.dx, 923 - 42 * motion.lift)
                cubReach(from: anchor, to: tip, open: reach)
            }
            let arm = near && !grooming && reaction.wristGear != nil && extensionAmount == 0 && hold == 0
                ? TypingForearm(tip: tip, motion: motion) : nil
            if skin != .tiger && reach > 0 && extensionAmount < 0.45 {
                let unfold = min(1, reach * 2)
                let elbow = arm?.elbow ?? TypingForearm.elbow(for: motion, near: near)
                drawTypingArm(elbow: elbow, tip: tip, near: near, unfold: unfold)
            }
            if grooming {
                drawGroomingPaw(at: pt(endX, endY), details: details)
                return
            }
            defer {
                if let arm, let cuff = reaction.wristGear {
                    g.saveGState()
                    g.translateBy(x: arm.center.x, y: arm.center.y)
                    g.rotate(by: arm.angle)
                    g.scaleBy(x: 1 - 0.06 * motion.reach, y: arm.projection)
                    cuff(g, .zero, 0)
                    g.restoreGState()
                }
            }
            g.saveGState()
            defer { g.restoreGState() }
            g.translateBy(x: endX, y: endY)
            if hold > 0 {
                // Fade the resting markings only after the solid new wrist is underneath.
                g.setAlpha(1 - hold / 0.42)
                g.beginTransparencyLayer(auxiliaryInfo: nil)
            }
            defer { if hold > 0 { g.endTransparencyLayer() } }
            g.rotate(by: -0.00084 * motion.dx + (near ? 0.10 : -0.09) * motion.lift)
            g.scaleBy(x: 1 + 0.08 * motion.pressure, y: 1 - 0.12 * motion.pressure)
            if extensionAmount > 0 {
                g.rotate(by: (near ? 0.05 : 0.08) * extensionAmount)
                g.scaleBy(x: 1 + 0.18 * weight, y: 1 + 0.12 * weight)
            }
            g.translateBy(x: -x, y: -y)
            if skin == .tiger {
                let pad = (1 - reach) * (1 - extensionAmount)
                g.translateBy(x: x, y: y)
                g.scaleBy(x: 1 + 0.19 * pad, y: 1 + 0.17 * pad)
                g.translateBy(x: -x, y: -y)
            }
            let p = outline
            g.saveGState()
            g.translateBy(x: 2, y: 6 + 42 * motion.lift)
            fill(p, 0x3e2028, 0.24 - 0.15 * motion.lift)
            g.restoreGState()
            shade(p, skin.ramp(skin.bib, [0x754033, 0x57312c, 0x3a2225]), pt(494, 932), pt(503, 1036))
            if skin != .tiger && reach > 0 && extensionAmount < 0.45 {
                // The upper rim belongs to the forearm, not a closed paw.
                g.saveGState()
                g.clip(to: CGRect(x: x - 100, y: y - 75 + min(1, reach * 2) * 69, width: 200, height: 166))
                line(p, 0x2b171d, 3.7)
                g.restoreGState()
            } else {
                line(p, 0x2b171d, 3.7)
            }
            details()
            if near && arm == nil { reaction.wristGear?(g, pt(384, 943), -0.53) }
        }
        func rightPaw() {
            guard reaction.right <= 0.001 else { return }
            wrist(typing.right, near: false, outline: far) {
                fill(path(558, 992).q(550, 957, 584, 943).q(561, 963, 562, 997), 0x2f161c)
                fill(path(592, 1008).q(580, 976, 615, 947).q(589, 980, 596, 1010), 0x2f161c)
                fill(path(630, 1013).q(630, 965, 654, 951).q(635, 979, 634, 1013), 0x2f161c)
                fill(path(576, 938).q(597, 920, 638, 936).q(602, 928, 576, 938), 0xf4a75b)
            }
        }
        if stretch.far == 0 { rightPaw() }
        func nearDetails() {
            fill(path(374, 1037).q(382, 1007, 363, 973).q(389, 993, 378, 1037), 0x2f161c)
            fill(path(408, 1037).q(426, 1004, 403, 957).q(431, 993, 413, 1036), 0x2f161c)
            fill(path(453, 1024).q(467, 987, 438, 949).q(474, 979, 457, 1024), 0x2f161c)
            fill(
                path(329, 995).q(329, 958, 365, 955).q(391, 930, 439, 935)
                    .q(404, 938, 394, 947).l(388, 943).q(364, 958, 365, 966)
                    .q(346, 958, 329, 995), 0xffbb63)
        }
        if reaction.left <= 0.001 {
            if motion.reach > 0 || motion.lift > 0 {
                drawMousePat(near, details: nearDetails)
            } else if nuzzle.lift > 0 || nuzzle.settle > 0 {
                drawNuzzlePaw(near, details: nearDetails)
            } else {
                wrist(typing.left, near: true, outline: near, details: nearDetails)
            }
        }
        if stretch.far > 0 { rightPaw() }
    }

    // Desk is a separate pass. Feet stay behind the case, toes overlap the far key row.
    private struct DeskColors {
        let chassis: [Int]
        let rim, deck, well, side, edge: Int
        let cap, accent, mouse: [Int]
        let accentSide, wheel, legend, highlight: Int

        static let milk = DeskColors(
            chassis: [0x966b56, 0xffdfbd, 0xc89478], rim: 0x422126, deck: 0xffdfbe, well: 0x543830,
            side: 0xc49b7e, edge: 0x986a51, cap: [0xfffbeb, 0xffe6c4], accent: [0xffe186, 0xf7ac3a],
            mouse: [0xffffe5, 0xffdfbd, 0xc4907b], accentSide: 0xb67733, wheel: 0xf4ae29,
            legend: 0x543527, highlight: 0xffab44)
        static let midnight = DeskColors(
            chassis: [0x10121b, 0x414650, 0x1e2029], rim: 0x12131b, deck: 0x2e323e, well: 0x101118,
            side: 0x242634, edge: 0x151722, cap: [0x565a68, 0x343742], accent: [0xe2ff8d, 0xa8db36],
            mouse: [0x585d6a, 0x363946, 0x20212b], accentSide: 0x648627, wheel: 0xc5f044,
            legend: 0xf0f3fa, highlight: 0xc2f054)
        static let retro = DeskColors(
            chassis: [0x5f5b52, 0xc6bfb1, 0x928b7e], rim: 0x423c37, deck: 0xaaa393, well: 0x57534c,
            side: 0x9d9689, edge: 0x736d65, cap: [0xf6f2e5, 0xd1cab8], accent: [0xffab7d, 0xe16e41],
            mouse: [0xf5f1e6, 0xd7cdb9, 0x928879], accentSide: 0x9e4e2d, wheel: 0xe47541,
            legend: 0x34312f, highlight: 0xff925f)
    }

    // Cache the glyphs, not their color, position or depth. The keyboard faces the cat.
    private static let legends = Dictionary(uniqueKeysWithValues: KeyboardLayout.keycaps.map { key in
        let font = CTFontCreateWithName("HelveticaNeue-Bold" as CFString, key.legend.count > 1 ? 17 : 21, nil)
        let text = NSAttributedString(string: key.legend, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true
        ])
        let line = CTLineCreateWithAttributedString(text)
        return (key.key, (line, CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)))
    })

    private func drawLegend(_ key: PhysicalKey, center: CGPoint, ink: CGColor) {
        guard let (line, bounds) = Self.legends[key] else { return }
        g.saveGState()
        let matrix = g.textMatrix
        g.translateBy(x: center.x, y: center.y)
        g.rotate(by: -0.052)
        g.scaleBy(x: -1, y: 1)
        g.textMatrix = .identity
        g.textPosition = pt(-bounds.midX, -bounds.midY)
        g.setFillColor(ink)
        CTLineDraw(line, g)
        g.textMatrix = matrix
        g.restoreGState()
    }

    private func drawDesk(_ theme: KeyboardTheme, showLegends: Bool, keyGlow: [PhysicalKey: CGFloat]) {
        let palette: DeskColors
        switch theme {
        case .classicMilk: palette = .milk
        case .midnightHacker: palette = .midnight
        case .retroCream: palette = .retro
        }
        let base = path(240, 1013).l(934, 980).q(978, 976, 991, 999)
            .l(1096, 1127).l(1099, 1141).q(1103, 1153, 1084, 1157)
            .l(281, 1208).q(256, 1210, 252, 1190).l(226, 1031).q(224, 1015, 240, 1013).z
        g.saveGState()
        g.translateBy(x: 8, y: 11)
        fill(base, 0x462a4d, 0.54)
        g.restoreGState()
        shade(base, palette.chassis, pt(276, 1001), pt(300, 1214))
        line(base, palette.rim, 4)
        let top = path(242, 1012).l(960, 979).q(978, 978, 988, 992)
            .l(1095, 1117).q(1108, 1130, 1089, 1133).l(276, 1185)
            .q(249, 1187, 247, 1169).l(225, 1032).q(223, 1015, 242, 1012).z
        fill(top, palette.deck)
        line(top, palette.rim, 3)
        // Project a five-row switch grid into the same perspective as the design.
        func keyPoint(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            SiameseTyping.keyPoint(x, y)
        }
        func cap(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ lift: CGFloat) -> CGPath {
            let corners = [keyPoint(x, y), keyPoint(x + w, y), keyPoint(x + w, y + h), keyPoint(x, y + h)]
                .map { pt($0.x, $0.y - lift) }
            let p = path((corners[0].x + corners[1].x) / 2, (corners[0].y + corners[1].y) / 2)
            for k in 1...4 {
                p.addArc(tangent1End: corners[k % 4], tangent2End: corners[(k + 1) % 4], radius: 5)
            }
            return p.z
        }
        fill(cap(0, 0, 15, 5, 0), palette.well)
        let normalInk = color(palette.legend)
        let accentInk = color(0x31271c)
        for keycap in KeyboardLayout.keycaps.reversed() {
            let width = keycap.widthUnits * 15
            let x = (1 - keycap.xUnits - keycap.widthUnits) * 15
            let y = CGFloat(4 - keycap.row)
            let accent = keycap.isAmberAccent
            let side = cap(x + 0.02, y + 0.05, width - 0.04, 0.92, 0)
            fill(side, accent ? palette.accentSide : palette.side)
            line(side, palette.rim, 1.8)
            let hit = side.contains(typing.left.target) ? typing.left : typing.right
            let active = side.contains(hit.target)
            let foot = knead.left.glow > 0 && side.contains(knead.left.target) ? knead.left : knead.right
            let contact = foot.glow > 0 && side.contains(foot.target)
            let depth = 6 * (active ? hit.pressure : (contact ? foot.pressure : 0))
            let pressed = keyGlow[keycap.key] ?? 0
            let glow = max(pressed, active ? hit.glow : (contact ? foot.glow : 0))
            let face = cap(x + 0.047, y + 0.08, width - 0.095, 0.79, 8 - depth)
            shade(face, accent ? palette.accent : palette.cap, keyPoint(x, y - 0.15), keyPoint(x, y + 0.6))
            line(face, palette.edge, 1.35)
            if glow > 0 {
                g.saveGState()
                g.setAlpha(glow)
                g.setShadow(offset: .zero, blur: contact ? 14 : 6, color: color(palette.highlight))
                if contact {
                    let point = foot.target
                    fill(oval(point.x, point.y + 4, 64, 15), palette.highlight, 0.83)
                }
                fill(face, palette.highlight)
                line(face, 0xfff7ca, 3.5)
                // Keep a live press visible at the front lip, even under the paw.
                if pressed > 0 {
                    g.setAlpha(pressed)
                    line(side, palette.highlight, 3.2)
                }
                g.restoreGState()
            }
            if showLegends {
                var center = keyPoint(x + width * (keycap.key == .space ? 0.82 : 0.5), y + 0.475)
                center.y += depth - 8
                drawLegend(keycap.key, center: center, ink: accent || glow > 0.5 ? accentInk : normalInk)
            }
        }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: reaction.mouse.x, y: 1150 + reaction.mouse.y)
        g.scaleBy(x: 1, y: 1 - 0.055 * max(motion.press, reaction.press))
        g.translateBy(x: 0, y: -1150)
        let mouse = path(34, 1091).c(75, 989, 178, 989, 200, 1046)
            .q(220, 1086, 169, 1124).q(123, 1172, 62, 1146).q(19, 1129, 34, 1091).z
        g.saveGState()
        g.translateBy(x: 9, y: 10)
        fill(mouse, 0x523853, 0.49)
        g.restoreGState()
        shade(mouse, palette.mouse, pt(66, 1031), pt(149, 1135))
        clip(mouse) {
            fill(
                path(26, 1109).q(69, 1166, 144, 1093)
                    .q(190, 1035, 221, 1052).l(224, 1189).l(31, 1171), palette.side, 0.56)
            line(path(70, 1135).q(87, 1062, 159, 1014), palette.rim, 2.4)
        }
        line(mouse, palette.rim, 3.5)
        let wheel = path(79, 1085).q(93, 1044, 114, 1057).q(119, 1064, 99, 1092)
            .q(89, 1097, 79, 1085).z
        fill(wheel, palette.wheel)
        if motion.press > 0 { fill(wheel, 0xffbd68, motion.press) }
        line(wheel, palette.rim, 2.8)
    }
}


// The cub rests with its chin between the carpals. Lifting the chest frees
// the same two wrists for typing, grooming and reaching for toys.
private extension SiameseIdle {
    var cubRise: CGFloat {
        let paws = max(lick.focus, knead.focus, nuzzle.attention, reaction.left, reaction.right)
        let sense = max(0.28 * pet.lift, 0.48 * lookAround.attention, 0.56 * typing.attention)
        let clear = max(yawn.attention, motion.rise, stretch.focus, sense, paws)
        return min(1, max(clear, 0.12 * perk, 0.72 * motion.reach))
    }

    var cubOffset: CGPoint {
        let low = 1 - cubRise
        let x = 48 * low - 34 * stretch.near
        let y = 306 * low - 23 * yawn.jaw - 13 * tilt - 12 * motion.affection
        return pt(x, y)
    }

    func cubHead(_ profile: CGFloat, _ jaw: CGFloat) -> CGPath {
        let end = 646 + 55 * jaw
        let edge = path(229 + 42 * profile, 366)
            .q(265 + 34 * profile, 382, 299 + 16 * profile, 333)
            .c(363, 246, 446, 232, 533, 246)
            .q(518, 222, 476, 210).q(516, 202, 546, 234)
            .q(542, 206, 517, 191).q(557, 193, 571, 229)
            .q(581, 211, 604, 215).q(586, 223, 590, 248)
            .c(704, 282, 746, 381, 755, 459)
            .q(762, 504, 800, 515).q(777, 524, 751, 513)
            .q(755, 537, 779, 544).q(743, 574, 678, 581)
            .l(699, 584).q(649, 613, 564, 616 + 20 * jaw)
            .q(490, end + 12, 440 - 9 * jaw, end - 8)
            .q(382, 609 + 43 * jaw, 335, 550 + 20 * jaw)
            .l(337, 568).q(259 + 28 * profile, 498, 233 + 38 * profile, 425)
            .q(253 + 34 * profile, 440, 276 + 27 * profile, 441)
            .q(244 + 40 * profile, 421, 229 + 42 * profile, 366).z
        let head = projected(edge, silhouette: true)
        shade(head, [0xffd592, 0xffb368, 0xf48d49, 0xd86e41], pt(454,238), pt(538,580))
        clip(head) {
            skin.face(in: g, left: pt(411,417), right: pt(633,491)) {
                lookAround.project($0, depth: 146)
            }
            let light = SiameseLight(g)
            light.round(511 + 29 * lookAround.yaw,435,305,227,0.63)
            light.shadow(531,444,180,110,0.16)
            fill(path(230,427).q(366,594,463,end-19).q(603,620,797,523)
                .l(771,733).l(209,738),0x966179,0.33)
            fill(path(256,377).q(344,230,493,239).q(352,272,302,367),0xffe7ad,0.73)
        }
        line(head, ink, 3)
        if profile < 0.25 {
            let rim = path(236,369).q(270,375,299,333).q(353,254,459,244)
            clip(head) { line(rim,0xffdb87,4) }
        }
        return head
    }

    func cubTail(_ top: CGFloat) {
        // A single swept spine. The bands are measured along the bent tail.
        let swing = 37 * sin(2 * phase) + 16 * reaction.tail + 29 * stretch.sweep
        let turn = motion.rise
        let hook = motion.hook + 0.4 * stretch.curl
        let x = 863 + swing + 24 * turn - 39 * hook + 13 * motion.twitch
        let y = 144 + 12 * sin(phase * 3) + 29 * turn + 49 * hook + 48 * motion.dip
        let bend = 1047 + swing + 12 * turn
        let mid = 218 + 47 * turn + 27 * hook
        let axis = path(835, top + 118)
            .c(848, top + 20, bend, mid + 132, bend, mid)
            .c(bend, mid - 131, x + 18, y - 104, x, y)
        let outline = axis.copy(strokingWithWidth: 112, lineCap: .round, lineJoin: .round, miterLimit: 1)
        shade(outline, skin.ramp(.tail, []), pt(x,70), pt(1030,441))
        clip(outline) {
            skin.tailRings(g, line: axis, radius: 63, bow: 15)
            SiameseLight(g).round(967 + swing,220,158,168,0.58)
        }
        line(outline,ink,3.4)
    }

    func cubBody() {
        let light = SiameseLight(g)
        let rise = cubRise
        let top = 360 + 83 * rise - 8 * breath - 117 * stretch.hips + 34 * reaction.squash
        let shoulder = 640 - 214 * rise + 0.46 * stretch.drop - 7 * breath
        let shift = 24 * knead.rock + stretch.shift + reaction.sway - 25 * nuzzle.tuck
        light.shadow(698,997,488,39,0.32)
        cubTail(top)
        // Back paw and hock stay planted under the weight of the bent thigh.
        g.saveGState()
        g.translateBy(x: -104 * reaction.footLift, y: -126 * reaction.footLift)
        let foot = path(922,737).l(1111,649).q(1117,798,1141,903)
            .c(1204,966,1167,1030,1102,1011)
            .q(1063,1023,1048,1010).q(984,1025,980,969).z
        shade(foot,[0xac5039,0xe88346,0xf8a864],pt(1038,771),pt(1126,962))
        clip(foot) {
            let toes = path(953,947).q(1068,873,1171,916).l(1202,1031).l(957,1035)
            shade(toes,skin.ramp(.foldedLeg,[]),pt(1147,918),pt(1108,1023))
            line(path(1047,1016).q(1025,959,1055,935),ink,3)
            line(path(1102,1018).q(1126,969,1093,922),ink,3)
        }
        line(foot,ink,3.7)
        g.restoreGState()
        let chest = 344 + shift
        let spine = path(chest,shoulder)
            .c(530 + shift,shoulder-13,584,top,807,top)
            .c(1017,top,1136,top+169,1131,661)
            .c(1126,905,992,977,834,982)
            .q(561,1019,316,1006)
            .c(226+shift,928,249+shift,shoulder+80,chest,shoulder).z
        shade(spine,skin.ramp(.coat,[]),pt(716,top-19),pt(811,960))
        clip(spine) {
            g.saveGState()
            g.translateBy(x: 0,y: top)
            g.scaleBy(x: 1,y: (983-top)/623)
            let brown = 0x50242a
            fill(path(457,122).q(750,-68,960,90).q(775,-2,463,177),brown)
            fill(path(474,237).c(682,80,825,43,941,191)
                .q(772,92,641,199).l(481,256),brown)
            fill(path(899,-46).q(1061,31,1046,224).q(1039,49,824,-17),brown)
            fill(path(1142,112).q(1127,274,1012,367).q(1076,245,1086,81),brown)
            fill(path(1161,240).q(1101,499,934,496).q(1083,432,1159,328),brown)
            fill(path(1136,410).q(1081,564,910,559).q(1059,518,1147,493),brown)
            fill(path(572,64).q(818,-67,944,44).q(765,-29,573,95),0xffe5a2,0.63)
            g.restoreGState()
            let bib = path(chest-62,shoulder+194)
                .q(chest+96,shoulder-58,698+shift,shoulder+76)
                .q(688+shift,shoulder+181,755+shift,shoulder+249)
                .l(712+shift,shoulder+233).q(798,866,801,1022).l(250,1037)
            shade(bib,skin.ramp(.foldedLeg,[]),pt(548,shoulder+98),pt(560,1021))
            light.round(852,top+256,293,293,0.65)
            light.shadow(598+shift,shoulder+207,353,196,0.49)
        }
        line(spine,ink,4)
        reaction.bodyGear?(g,pt(524+shift,shoulder+174),pt(1005,top+230))
        for near in [true,false] {
            let sign: CGFloat = near ? 1 : -1
            let wrist = stretch.leg(leading: near).wrist
            let key = near ? typing.left : typing.right
            let paw = near ? knead.left : knead.right
            let dx = cubWrist(near)
            let x = wrist.x + dx + paw.offset.x * 0.82 + key.dx * 0.54
            let curl = near ? max(lick.lift, nuzzle.lift, motion.reach, reaction.left) : reaction.right
            let retract = min(1, curl * 1.4)
            let y = wrist.y - 18 - 108 * paw.lift - 97 * retract - (near ? 48 * lick.lift : 0)
            let shoulderX = (near ? 374 : 651) + shift
            let shoulderY = shoulder + (near ? 117 : 143) + 27 * stretch.near
            if near && lick.lift > 0 {
                cubGroom(shoulder: pt(shoulderX, shoulderY))
                continue
            }
            let elbow = x - sign * (132 - 45 * rise - 26 * retract)
            let edge = path(shoulderX,shoulderY)
                .c(shoulderX-sign*86,shoulderY+32,elbow-sign*62,y-116,elbow,y-21)
                .q(elbow+sign*26,y+43,x+sign*(37 - 45 * retract),y+23 - 45 * retract)
                .q(x+sign*100,y+14,shoulderX+sign*45,shoulderY+73)
            shade(edge,skin.ramp(.coat,[]),pt(x-sign*92,y-143),pt(x+sign*4,y+40))
            clip(edge) {
                let bands = path(elbow-sign*36,y-76)
                    .q(elbow+sign*53,y-137,x+sign*43,y-33)
                    .q(elbow+sign*31,y-97,elbow-sign*35,y-40)
                let bend = knead.stand * (1 - key.reach)
                fill(bands,0x572832,1 - bend)
                if bend > 0 {
                    let cx = wrist.x + dx + paw.offset.x * (1 - key.reach) + key.dx
                    let cy = wrist.y + paw.offset.y * (1 - key.reach) + key.dy
                    g.saveGState()
                    g.translateBy(x: cx, y: cy)
                    let emerge = min(1, bend / 0.42)
                    let up = min(paw.lift, bend)
                    g.scaleBy(x: sign * (0.95 + 0.05 * emerge), y: (near ? 0.93 : 0.81) + (near ? 0.07 : 0.19) * emerge)
                    g.rotate(by: 0.10 * up - 0.035 * min(paw.pressure,bend))
                    let elbowX = (-62 + 52 * up + sign * 9 * knead.rock) * bend
                    cubWristCoat(elbowX, paw, bend)
                    g.restoreGState()
                }
                light.shadow(shoulderX+sign*47,shoulderY+80,141,154,0.38)
            }
            line(edge,0x5c302e,3.6)
        }
    }

    func cubWristCoat(_ elbowX: CGFloat, _ paw: SiameseKnead.Paw, _ opacity: CGFloat, foreground: Bool = false) {
        let x = elbowX * 0.53
        let y = -74 - 20 * paw.reach + 24 * min(paw.lift,opacity)
        let tones = [0xffdb96,0xffc479,0xffac58,0xffbb72,0xfff1d5,0xfffbeb,0xf2d2b8]
        let ramp = CGGradient(colorsSpace: space, colors: tones.map { color($0, foreground ? 1 : opacity) } as CFArray,
                              locations: [0,0.31,0.51,0.62,0.78,0.9,1])!
        g.drawLinearGradient(ramp, start: pt(elbowX,y-170), end: pt(0,54),
                             options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
        fill(path(x-125,y-30).q(x-30,y-70,x+67,y+12)
            .q(x-13,y-18,x-119,y+27).z,0x572832,opacity)
    }

    // Fold the arm as one closed silhouette behind the muzzle. The wrist
    // and the foreground toes use the same anchor throughout the lick.
    func cubGroom(shoulder: CGPoint) {
        let u = lick.lift
        let w = lick.paw
        let dx = cubWrist(true)
        // Match the resting elbow, outline and stripe at zero lift. Keep
        // the inside edge behind the paw as the elbow rolls outwards.
        let ex = 323 + dx - 15 * u
        let ey = 949 - 69 * u
        let edge = path(shoulder.x,shoulder.y)
            .c(shoulder.x-86,shoulder.y+32,ex-62-35*u,ey-95,ex-64*u,ey)
            .q(ex+26,ey+64+30*u,ex+124-45*u,ey+44-66*u)
            .c(ex+166-36*u,ey+38-93*u,
               w.x+111-126*u,w.y-80+32*u,shoulder.x+45,shoulder.y+73)
        shade(edge,skin.ramp(.coat,[]),pt(ex-5,ey-122),pt(ex+91,ey+61))
        clip(edge) {
            g.saveGState()
            g.setAlpha(min(1, u*1.8))
            shade(edge,[0xffdb96,0xffb560,0xf4964c,0xf5a35a],shoulder,pt(ex,ey+45))
            let fore = path(ex-83,ey+8)
                .q(ex-60,ey-88,w.x-53,w.y-34).l(w.x+89,w.y-44)
                .l(w.x+98,ey+100).l(ex-90,ey+80).z
            shade(fore,[0xf5a35a,0xffbd76,0xffe7c7,0xfff5df],pt(ex,ey+24),pt(w.x,w.y+14))
            g.restoreGState()
            let y = ey-55-6*u
            fill(path(ex-36-58*u,y).q(ex+53-30*u,y-61,ex+130-35*u,y+43)
                .q(ex+118-80*u,y-21,ex-35-58*u,y+36).z,0x572832)
            SiameseLight(g).shadow(shoulder.x+47,shoulder.y+80,141,154,0.38)
        }
        line(edge,0x5c302e,3.6)
    }

    // The shoulder stays behind the cheek. Only the travelling section
    // crosses the keyboard, with both ends bound to this frame's joints.
    func cubReach(from elbow: CGPoint, to wrist: CGPoint, open: CGFloat) {
        let dx = wrist.x - elbow.x, dy = wrist.y - elbow.y
        // Hide the short end inside the opaque pad as the elbow folds.
        // A dissolve here would show the cheek through a retracting wrist.
        let u = min(1, max(0,open))
        let d = u * u * (3 - 2 * u)
        let length = hypot(dx,dy) * d
        guard length > 1 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: wrist.x - dx * d, y: wrist.y - dy * d)
        g.rotate(by: atan2(-dx,dy))
        let w = 37 + 35 * d
        let reach = min(1, length / 85)
        let side = w + 5 * reach
        let pad = 37 + 19 * d
        let arm = path(-w,0).q(0,-97 * reach,w,0).q(side,length*0.56,pad,length)
            .q(0,length+35,-pad,length).q(-side,length*0.61,-w,0)
        shade(arm,[0xf6934c,0xffb567,0xffdbac,0xffefd5],pt(0,-23),pt(0,length-10))
        clip(arm) {
            fill(path(-90,12).q(-12,3,27,55).q(-38,30,-87,53),0x5b2c31)
            SiameseLight(g).limb(.zero,pt(0,length),radius: 70,power:0.52)
        }
        line(path(-w,0).q(-side,length*0.61,-pad,length),ink,3)
        line(path(w,0).q(side,length*0.56,pad,length),ink,3)
    }

    func cubWrist(_ near: Bool) -> CGFloat {
        let key = near ? typing.left : typing.right
        let release = max(lick.focus, nuzzle.attention, knead.focus, stretch.focus, key.reach)
        let lift = near ? max(motion.reach, motion.lift, reaction.left) : reaction.right
        return (near ? -72 : 132) * (1 - min(1,max(release, lift)))
    }
}

extension CGMutablePath {
    @discardableResult
    fileprivate func l(_ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        addLine(to: CGPoint(x: x, y: y))
        return self
    }
    @discardableResult
    fileprivate func q(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: a, y: b))
        return self
    }
    @discardableResult
    fileprivate func c(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat, _ e: CGFloat, _ x: CGFloat, _ y: CGFloat)
        -> CGMutablePath
    {
        addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: d, y: e))
        return self
    }
    fileprivate var z: CGMutablePath {
        closeSubpath()
        return self
    }
}
