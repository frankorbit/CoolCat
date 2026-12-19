import CoreGraphics
import Foundation

/// Geometry is drawn directly in the approved walk study's coordinate space.
/// Every frame is a set of filled curves, including the bent wrists and toes.
struct SiameseWalkArt: SiameseInk {
    let g: CGContext
    private let time: CGFloat
    private let p: SiameseWalk.Pose
    private var response = SiameseResponse()
    private var skin: VectorCatSkin { response.skin }
    private let outline = 0x974d39
    private let light = 0xffdf91

    static func draw(
        in g: CGContext, feet: CGPoint, scale: CGFloat, facing: CGFloat,
        time: CGFloat, pose: SiameseWalk.Pose, response: SiameseResponse = .init()
    ) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: feet.x, y: feet.y)
        let k = scale / SiameseWalk.artUnits
        g.scaleBy(x: facing < 0 ? k : -k, y: k)
        g.translateBy(x: -752, y: -905)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        var response = response
        response.mirrored = facing >= 0
        let art = Self(g: g, time: time, p: pose, response: response)
        art.shadows()
        art.tail()
        if art.pivot > 0 {
            // The neck pivots behind the jaw before the shoulder comes around.
            // Carry its base into the torso even at three-quarter view.
            let t = art.pivot
            let neck = art.oval(427 + 354*t, 394 + art.chest*0.4, 60 + 71*t, 98 + 12*t)
            art.shade(neck, response.skin.ramp(.coat, [0xa96454,0xffdfb7,0xffeac7]), 480,323,537,490)
        }
        g.saveGState()
        g.translateBy(x: 50 * art.pivot, y: 0)
        art.farLegs()
        let band = art.body()
        if response.bodyDetail != nil || response.snow > 0 {
            let feet = [art.fore, art.hind, art.backFore, art.backHind].map { CGPoint(x: $0.x, y: $0.y - 23) }
            response.coat(g, hip: CGPoint(x: 936 - 112 * art.pivot, y: 490 + art.hip), feet: feet, unit: 2,
                          wrist: band.center, joint: band.axis)
        }
        g.restoreGState()
        art.head()
    }

    // Project the two shoulder sockets and two hips separately. The head
    // leads, the tail follows, and the paw spans keep their original widths.
    private var pivot: CGFloat { response.frontal }
    private var breath: CGFloat { sin(time * 2.35) }
    // The scapula glides forward with the reaching paw. The hips lead
    // by a fraction of a stride while the head rides above the weight shift.
    private var shoulder: CGFloat { p.weight * 14 * cos(p.phase + 0.14) + 125 * pivot }
    private var chest: CGFloat { p.weight * (5.4 * cos(2 * p.phase + 0.50) - 5) - breath * 3 - 9 * p.unload }
    private var hip: CGFloat { p.weight * 6.4 * cos(2 * p.phase + 2.85) - breath * 2 }
    private var pelvis: CGFloat { p.weight * 11 * cos(p.phase + 1.32) - 108 * pivot }
    private var blade: CGFloat { p.weight * (6 - 9 * cos(p.phase - 0.60)) + 4 * p.unload }

    private func tail() {
        let h = hip
        let b = pelvis
        // Let the wave travel from pelvis to tip, including during deceleration.
        let sway = 1.41 * time
        let swing = 30 * sin(sway + 0.35) + 12 * p.weight * cos(p.phase + 0.47)
        let curl = 40 * sin(sway - 0.39) + 7 * p.weight * cos(p.phase - 0.72)
        let rise = 12 * cos(sway - 0.62) + 4 * p.weight * sin(p.phase - 1.50)
        let tip = 18 * sin(sway - 1.12) + 6 * p.weight * cos(p.phase - 1.60)
        // The tip curls back behind the skull as the body faces the viewer.
        func project(_ x: CGFloat, _ end: CGFloat) -> CGFloat { x + (end-x)*pivot }
        let tuck = 172*pivot*pivot
        let spine = path(project(912+b,742),354+h+70*pivot)
            .c(project(1048+b,802),405+h+60*pivot,project(1117+swing*0.5,711),309+tuck*0.4,
               project(1129+swing,703),191+rise+tuck)
            .c(project(1139+swing,698),75+rise+tuck,project(1205+swing,725),36+rise+tuck,
               project(1287+curl,752),42+rise+tuck)
        let tail = spine.mutableCopy()!
        tail.c(project(1382+curl,793),47+rise+tuck,project(1407+curl+tip,803),158+rise+tuck,
               project(1350+curl+tip,787),174+rise+tip*0.54+tuck)
            .q(project(1315+curl+tip,761),181+rise+tip*0.54+tuck,project(1323+curl+tip,759),155+rise+tip*0.54+tuck)
            .c(project(1336+curl+tip,761),102+rise+tip*0.54+tuck,project(1217+swing,748),83+rise+tuck,
               project(1195+swing,759),203+rise+tuck)
            .c(project(1179+swing*0.5,767),303+tuck*0.4,project(1154,843),394+h+60*pivot,project(1051+b,810),407+h+60*pivot)
            .l(project(1070+b,813),408+h+60*pivot).q(project(1023+b,795),426+h+60*pivot,project(959+b,752),394+h+60*pivot)
        shade(tail, skin.ramp(.tail, [0x885444, 0x64392e, 0x895145, 0x60342c]), project(1250,750),48+rise+tuck,project(1090,805),395+h)
        inside(tail) {
            if skin == .tiger {
                let axis = path(project(953+b,757),380+h+70*pivot)
                    .c(project(1092+b,822),414+h+60*pivot,project(1152+swing*0.5,742),304+tuck*0.4,project(1162+swing,731),197+rise+tuck)
                    .c(project(1181+swing,719),35+rise+tuck,project(1372+curl,790),44+rise+tuck,project(1344+curl+tip,776),151+rise+tip*0.54+tuck)
                skin.tailRings(g, line: axis, radius: 50)
            }
            stroke(spine, 0xffcb75, 12)
            fill(path(1155+swing,172+rise).c(1202+swing,71+rise,1354+curl,47+rise,1344+curl,184+rise)
                .l(1244+curl,200+rise).l(1163+swing,266+rise),0x491f29,0.17*(1-pivot))
            glow(project(987,770),398+h,130,76,0x311626,0.48)
        }
        stroke(tail, 0x54251e, 2.4)
        stroke(spine, 0xdd7539, 2.5)
    }

    /// The contact anchor is fixed while the supporting wrist rolls over it.
    /// Fold is eased independently of lift so the tips uncurl before landing.
    private struct Paw {
        let x, y, fold, offset, height: CGFloat
        init(_ foot: SiameseWalk.Foot, _ home: CGPoint) {
            offset = foot.offset * SiameseWalk.artUnits
            height = foot.lift * SiameseWalk.artUnits
            x = home.x + offset
            y = home.y - height
            fold = foot.flex
        }
    }
    private func plant(_ foot: SiameseWalk.Foot, _ home: CGPoint, x: CGFloat, lift: CGFloat = 0) -> Paw {
        let t = pivot
        let projected = SiameseWalk.Foot(offset: foot.offset * (1-t),
            lift: foot.lift * (1-t) + lift*t, flex: foot.flex * (1-t))
        return Paw(projected, point(home.x + (x-home.x)*t,home.y))
    }
    private var fore: Paw { plant(p.front, SiameseWalk.Contact.front, x: 640, lift: p.limp ? 11 : 0) }
    private var hind: Paw { plant(p.rear, SiameseWalk.Contact.rear, x: 795) }
    private var backFore: Paw { plant(p.farFront, SiameseWalk.Contact.farFront, x: 760) }
    private var backHind: Paw { plant(p.farRear, SiameseWalk.Contact.farRear, x: 601) }

    private func shadows() {
        glow(756, 884, 615, 25, 0x533136, 0.15)
        for paw in [fore, hind, backFore, backHind] {
            let a = 1 - min(1, paw.height / 63)
            glow(paw.x + 50 * pivot, paw.y + paw.height - 3, 145, 12, 0x3b2527, 0.31 * a)
            glow(paw.x + 50 * pivot, paw.y + paw.height - 3, 70, 6, 0x372022, 0.37 * a * a)
        }
    }

    /// Continue the outside of the limb around the toes to the inside.
    /// The left and right sides are controlled by the same bend and width.
    private func toes(_ edge: CGMutablePath, _ paw: Paw, _ fold: CGFloat) {
        let x = paw.x
        let y = paw.y
        let f = fold
        let lean = max(0, min(1, (paw.offset - 14) / 94)) * (1 - f)
        edge.c(x - 42 + 6 * f, y - 46 - 17 * f, x - 61 + 26 * f, y - 19 - 3 * f, x - 50 + 30 * f, y - 7 - 5 * f)
            .c(x - 42 + 33 * f, y + 3, x - 3 + 15 * f, y, x + 14, y - 1)
            .q(x + 42 - 11 * f, y - 2 - 4 * f, x + 46 - 13 * f, y - 26 - 3 * f)
            .q(x + 51 - 13 * f + 7 * lean, y - 43 - 7 * f, x + 55 - 28 * f - 3 * lean, y - 59 - 15 * f)
    }

    private func elbowX(_ paw: Paw, far: Bool) -> CGFloat {
        let joint = far ? 469 - 0.75 * shoulder + 431 * pivot : 589 + shoulder
        return joint + 0.24 * paw.offset + 23 * paw.fold
    }

    private struct Cuff {
        let center, axis: CGPoint
    }

    @discardableResult
    private func foreleg(_ edge: CGMutablePath, _ paw: Paw, far: Bool) -> Cuff {
        let x = paw.x
        let y = paw.y
        let f = paw.fold
        let elbow = elbowX(paw, far: far)
        let e = (far ? 613.0 : 632.0) + chest - 0.22 * paw.height
        // Tilt the cross-section perpendicular to the forearm. A constant
        // horizontal offset would pinch the limb at its longest reach.
        let reach = min(1, max(-0.35, (elbow - x - 43) / 167))
        let wrist = x + 0.13 * (elbow - x)
        let bend = min(1, max(0, reach))
        let a = point(elbow - 48 - 17 * bend, e + 57 - 30 * bend)
        if p.limp {
            // The supporting arm swings further back as the sore wrist rises.
            // Match the tangent on both sides of the chest-to-leg join.
            let root = point(elbow - (far ? 58 : 69), e + (far ? -7 : 9))
            let control = point(root.x - 0.52 * (a.x - root.x), root.y - 0.52 * (a.y - root.y))
            let neck = far ? point(388 + shoulder + 238 * pivot, 554 + chest) : point(500 + shoulder, 616 + chest)
            edge.addCurve(to: root, control1: neck, control2: control)
        } else if far {
            edge.q(391 + shoulder + 238 * pivot, 563 + chest, elbow - 58, e - 7)
        } else {
            edge.q(502 + shoulder, 625 + chest, elbow - 69, e)
        }
        let start = edge.currentPoint
        let b = point(wrist - 10 - 41 * f, y - 103 - 49 * f - 30 * reach)
        let c = point(x - 12 - 21 * f, y - 46 - 37 * f)
        edge.addCurve(to: c, control1: a, control2: b)
        toes(edge, paw, f)
        let end = edge.currentPoint
        let d = point(wrist + 63 - 48 * f - 24 * max(0, -reach), y - 111 - 20 * f + 12 * reach)
        let h = point(elbow + 60 + 10 * bend, e + 60 + 10 * bend)
        let j = point(elbow + 50, e + (p.limp && !far ? 14 : 0))
        edge.addCurve(to: j, control1: d, control2: h)

        if p.limp && !far {
            // Round the armpit into the belly instead of doubling back
            // around the elbow. The wrist anchor still uses the leg edges.
            edge.c(j.x + 0.58 * (j.x - h.x), j.y + 0.58 * (j.y - h.y),
                   elbow + 68, e - 17, elbow + 92, e - 11)
        }

        // Measure the centerline on the actual cubic edges. The inner edge
        // is drawn in reverse. Its tangent turns with the flexing carpus.
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { point((a.x+b.x)/2, (a.y+b.y)/2) }
        func lerp(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            point(a.x + 0.75 * (b.x - a.x), a.y + 0.75 * (b.y - a.y))
        }
        let m = mid(a, h), n = mid(b, d)
        let pivot = lerp(m, n)
        let from = lerp(lerp(mid(start, j), m), pivot)
        let to = lerp(pivot, lerp(n, mid(c, end)))
        return Cuff(center: lerp(from, to), axis: from)
    }

    private func stifle(_ paw: Paw, far: Bool) -> CGFloat {
        let joint = far ? 958 - 0.65 * pelvis - 382 * pivot + 0.33 * paw.offset : 930 + pelvis + 0.19 * paw.offset
        return joint - 28 * paw.fold
    }

    /// In a digitigrade hind leg the knee travels forward and the hock
    /// trails it. Its two flanks bend together, even when the foot passes under.
    private func hindleg(_ edge: CGMutablePath, _ paw: Paw, far: Bool) {
        let x = paw.x
        let y = paw.y
        let f = paw.fold
        let knee = stifle(paw, far: far)
        let hock = (far ? 1066.0 - 416 * pivot : 992.0 - 131 * pivot) + 0.49 * paw.offset + 20 * f
        let h = (far ? 696.0 : 712.0) + 0.30 * hip - 0.49 * paw.height
        let fwd = min(1, max(0, (hock - x) / 110))
        let push = min(1, max(0, (x - hock + 35) / 96))
        // Widen the projected ankle as the hock folds over the toes.
        // Keep the lower outline tangent to the pad on the forward swing.
        let heel = hock - 41 - 7 * fwd
        let toe = min(1, max(0, (x - hock + 10) / 68))
        let thighBend: CGFloat = far ? -6 : 43
        let back = far ? 1044 - 0.65 * pelvis - 382 * pivot + 0.16 * paw.offset : knee + 125
        let k = 597 + hip - 18 * f
        edge.c(knee - 64 + 42 * push, k + 50, heel - 11 - 17 * push, h - 51, heel, h - 12)
            .c(heel + 11 + 17 * push, h + 27, x - 9 + 32 * fwd + 18 * toe, y - 88 - 10 * fwd, x - 12 + 5 * toe, y - 46)
        toes(edge, paw, 0)
        edge.c(x + 55 + 47 * fwd - 24 * toe, y - 97 + 11 * fwd, hock + 51 + 11 * push, h + 35, hock + 40, h)
            .c(hock + 24 - 21 * push, h - 51, back - thighBend, k + 11 + 16 * push, back, k - 47)
    }

    private func nails(_ paw: Paw, fore: Bool, far: Bool) {
        let f = fore ? paw.fold : 0
        let x = paw.x
        let y = paw.y
        if skin == .tiger {
            glow(x, y - 20, 98, 99, 0xfff8de, 0.98)
            glow(x - 18, y - 8, 79, 80, 0xfffaef, 0.98)
        }
        for dx: CGFloat in [-36, -5] {
            let toe = x + dx + (dx < -10 ? 36 : 33) * f
            let tip = y - 2 - (dx < -10 ? 0 : 23) * f
            let crease = path(toe, tip).q(toe - 12, tip - 12 + 16 * f, toe + 8 - 42 * f, tip - 37 + 13 * f)
            stroke(crease, 0x371416, 2.2, 0.85)
        }
        if !far {
            stroke(
                path(x - 37 + 33 * f, y - 8 - 3 * f).q(x - 39 + 9 * f, y - 32, x - 14 - 14 * f, y - 44 - 19 * f), light, 3.7,
                0.94)
        }
    }

    private func farLegs() {
        let a = backHind
        let b = backFore
        let rear = path(stifle(a, far: true) - 62, 597 + hip - 18 * a.fold)
        hindleg(rear, a, far: true)
        rear.q(1061 + pelvis - 215 * pivot, 405 + hip, 908 + pelvis - 125 * pivot, 427 + hip).q(
            814 - 176 * pivot, 458, stifle(a, far: true) - 62, 597 + hip - 18 * a.fold)
        shade(rear, skin.ramp(.farLeg, [0x9d615a, 0xd59a7a, 0x90513d, 0x51291e]), a.x, 541 + hip, a.x, 883)
        inside(rear) {
            glow(894, 566 + hip, 213, 170, 0x703b49, 0.57)
            glow(a.x + 34, a.y - 160, 120, 132, 0xffc99d, 0.29)
            stroke(path(a.x - 36, a.y - 6).q(a.x - 34, a.y - 37, a.x - 10, a.y - 41), light, 3)

            nails(a, fore: false, far: true)
        }
        stroke(rear, 0x773322, 2.4)
        let arm = path(372 + shoulder + 242 * pivot, 508 + chest)
        let e = elbowX(b, far: true)
        foreleg(arm, b, far: true)
        arm.q(e + 45, 525 + chest, 459 + shoulder + 238 * pivot, 461 + chest)
        shade(arm, skin.ramp(.farLeg, [0xdb9d75, 0x995537, 0x70381f, 0x52281f]), b.x, 586 + chest, b.x, b.y)
        inside(arm) {
            glow(b.x + 28, b.y - 107, 96, 108, 0x49212b, 0.38)
            glow(e + 28, 670 + chest, 141, 93, 0xffb88a, 0.47)
            inside(CGPath(rect: CGRect(x: 0, y: 530, width: b.x - 23, height: 350), transform: nil)) {
                stroke(arm, 0xffdf93, 8, 0.8)
            }
            nails(b, fore: true, far: true)
        }
        stroke(arm, 0x8a3922, 2.5)
    }

    // The entire near side is a single filled outline. Gradients fade up
    // from the paws inside that outline, without a border at either joint.
    private func body() -> Cuff {
        let c = chest
        let s = shoulder
        let h = hip
        let b = pelvis
        let a = fore
        let r = hind
        let elbow = elbowX(a, far: false)
        let knee = stifle(r, far: false)
        let q = 632 + c - 0.22 * a.height
        let ridge = path(411 + 190 * pivot, 353 + c)
            .q(508 + s, 403 + c, 573 + s, 372 + c - blade).l(551 + s, 386 + c - blade)
            .c(686 + s, 357 + c - blade, 620, 453 + c, 786, 377 + h)
            .c(869 + b, 341 + h, 945 + b, 332 + h, 1033 + b, 423 + h)
        // Traverse from the neck down the chest, then back up to the hip.
        let cat = path(411 + 190 * pivot, 353 + c)
            .c(235 + 195 * pivot, 360 + c, 412 + s, 422 + c, 317 + s, 508 + c)
            .q(329 + s, 488 + c, 348 + s, 479 + c)
            .q(317 + s, 527 + c, 353 + s, 562 + c)
            .q(344 + s, 541 + c, 358 + s, 508 + c)
            .q(347 + s, 568 + c, 415 + s, 594 + c)
            .q(445 + s, 617 + c, 498 + s, 630 + c)
            .l(478 + s, 606 + c)
        let cuff = foreleg(cat, a, far: false)
        let belly: CGPoint
        if p.limp {
            belly = point(elbow + 116, q - 5)
        } else {
            cat.q(elbow + 57, q + 14, elbow + 52, q + 30)
                .q(elbow + 69, q + 4, elbow + 60, q - 12)
                .q(elbow + 69, q - 3, elbow + 93, q - 5)
                .l(elbow + 75, q - 11)
            belly = point(749, 626 + c)
        }
        cat.c(belly.x, belly.y, knee - 93, 550 + h, knee - 62, 597 + h - 18 * r.fold)
        hindleg(cat, r, far: false)
        cat.q(1078 + b, 500 + h, 1051 + b, 456 + h).l(1075 + b, 496 + h)
            .q(1075 + b, 458 + h, 1033 + b, 423 + h)
            .c(945 + b, 332 + h, 869 + b, 341 + h, 786, 377 + h)
            .c(620, 453 + c, 686 + s, 357 + c - blade, 551 + s, 386 + c - blade)
            .l(573 + s, 372 + c - blade).q(508 + s, 403 + c, 411 + 190 * pivot, 353 + c)
        cat.closeSubpath()
        shade(cat, skin.ramp(.coat, [0xffedc6, 0xffdab0, 0xf0bb91, 0xaf765e, 0x572b23]), 678, 354, 695, 904)
        inside(cat) {
            if skin != .siamese {
                glow(680, 600 + c, 246, 158, 0x984d55, 0.29)
                skin.flank(in: g, shoulder: point(530 + s, 498 + c), hip: point(936 + b, 490 + h), depth: 139)
                if skin == .tiger {
                    fill(path(elbow + 48, q + 32)
                        .c(elbow + 72, q - 102, 798, 589 + h, knee - 6, 496 + h)
                        .q(knee - 81, 588 + h, knee - 56, 630 + h)
                        .l(720, 648 + c), 0xfff3d6, 0.80)
                    fill(path(elbow - 68, q + 28)
                        .q(elbow - 17, q + 11, elbow + 29, q + 44)
                        .q(elbow - 26, q + 32, elbow - 76, q + 68), 0x39242a, 0.88)
                    fill(path(elbow - 48, q - 36)
                        .q(elbow + 16, q - 30, elbow + 45, q - 5)
                        .q(elbow - 20, q - 19, elbow - 48, q - 36), 0x39242a, 0.93)
                }
                stroke(ridge, 0xfff2bb, 7)
            } else {
                glow(680, 600 + c, 246, 158, 0x984d55, 0.52)
                glow(720, 410 + c, 205, 113, 0xd68965, 0.61)
                glow(893 + b, 488 + h, 206, 162, 0xffe2bc, 0.87)
                glow(578 + s, 474 + c, 126, 147, 0xffe3be, 0.77)
                stroke(ridge, 0xfff2bb, 19)
            }
            let loin = path(579 + s, 386 + c - blade)
                .c(702, 424 + c, 686, 459 + c, 853 + b, 367 + h)
                .q(777, 483 + c, 704, 487 + c).l(663, 472 + c)
                .q(685, 491 + c, 696, 496 + c).q(651, 484 + c, 634, 440 + c)
                .q(606, 405 + c, 579 + s, 386 + c - blade)
            fill(loin, 0xd78968, skin != .siamese ? 0.04 : 0.24)
            let flank = path(knee - 58, 598 + h)
                .q(knee - 62, 563 + h, 859 + b, 476 + h)
                .q(813 + b, 557 + h, 726, 571 + c)
                .q(748, 557 + c, 758, 527 + c)
                .q(698, 578 + c, 660, 545 + c)
                .q(679, 569 + c, 704, 570 + c)
                .q(636, 571 + c, 641 + s, 505 + c)
                .q(629 + s, 516 + c, 632 + s, 546 + c)
                .l(elbow + 52, q).l(knee - 75, 640 + h)
            fill(flank, 0xac665a, skin != .siamese ? 0.12 : 0.25)
            let thigh = path(1009 + b, 460 + h)
                .c(1039 + b, 566 + h, knee - 32, 585 + h, knee - 25, 649 + h)
                .q(knee + 20, 701 + h, r.x + 6, r.y - 121)
                .l(r.x + 82, r.y - 30).l(1173, 680).l(1100, 460 + h)
                .q(1019 + b, 426 + h, 980 + b, 397 + h)
                .q(1044 + b, 465 + h, 1011 + b, 545 + h)
                .q(1023 + b, 510 + h, 1009 + b, 460 + h)
            fill(thigh, 0xa86158, skin != .siamese ? 0.09 : 0.26)
            if skin == .siamese {
                fill(
                    path(875 + b, 473 + h).q(940 + b, 365 + h, 1010 + b, 421 + h)
                        .q(952 + b, 389 + h, 875 + b, 473 + h), 0xffebc7, 0.8)
            }
            if p.limp {
                glow(elbow + 50, q - 7, 88, 102, 0x854253, 0.39)
                glow(elbow - 19, q - 55, 85, 120, 0xffd29f, 0.42)
            } else {
                let arm = path(621 + s, 471 + c)
                    .q(615 + s, 550 + c, elbow + 27, q - 30)
                    .l(elbow + 5, q - 55).q(elbow + 23, q - 26, elbow + 25, q - 6)
                    .c(elbow - 14, q - 31, 495 + s, 595 + c, 515 + s, 534 + c)
                    .l(455 + s, 613 + c).l(a.x - 75, a.y)
                    .l(a.x + 58, a.y).l(elbow + 73, q)
                    .q(631 + s, 564 + c, 621 + s, 471 + c)
                fill(arm, 0xb36e55, skin != .siamese ? 0.12 : 0.24)
            }
            glow(a.x + 22, a.y - 48, 92, 135, 0x421c1c, skin != .siamese ? 0.19 : 0.56)
            glow(r.x + 39, r.y - 105, 125, 132, 0x55232b, skin != .siamese ? 0.17 : 0.46)
            glow(423 + s, 408 + c, 176, 124, 0x8d464c, 0.72)
            let light = SiameseLight(g)
            light.round(905 + b, 488 + h, 152, 161, skin != .siamese ? 0.49 : 0.90)
            // Keep the armpit in occlusion and carry the highlight along
            // the humerus as the paw folds, inside the same coat silhouette.
            light.shadow(622 + s, 550 + c, 67, 109, 0.19 + 0.09 * a.fold)
            light.round(517 + s, 504 + c, 133, 146, 0.76)
            light.limb(point(545 + s, 500 + c), point(elbow, q), radius: 63, power: 0.44)
            light.limb(point(elbow, q), point(a.x, a.y - 42), radius: 40, power: 0.83)
            light.limb(point(knee, 595 + h), point(r.x + 36, r.y - 101), radius: 51, power: 0.69)
            nails(a, fore: true, far: false)
            nails(r, fore: false, far: false)
        }
        stroke(cat, outline, 2.4)
        stroke(ridge, 0xe27838, 2.7)
        stroke(path(knee - 62, 597 + h - 18 * r.fold).q(knee - 66, 557 + h, 879 + b, 500 + h), 0xac6756, 2.4, 0.64)
        if p.limp {
            inside(cat) {
                stroke(path(elbow + 51, q - 7).c(elbow + 45, q - 26, 618 + s, 549 + c, 629 + s, 517 + c),
                       0x9d594d, 2, 0.54)
            }
        } else {
            stroke(path(elbow + 60, q - 12).q(621 + s, 567 + c, 629 + s, 517 + c), 0x9d594d, 2, 0.77)
        }
        ruff()
        return cuff
    }

    private func ruff() {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: shoulder + 100 * pivot, y: chest)
        // The last chest tuft follows the raised elbow; its root stays at the neck.
        let tuck = p.limp ? fore.fold : 0
        let mane = path(307, 388).q(376, 440, 321, 492).l(317, 508)
            .q(328, 490, 349, 478).q(318, 530, 353, 562)
            .q(341, 543, 359, 504).q(347, 575, 411, 590)
            .l(393, 571).q(420, 609, 497, 631)
            .l(473, 601).q(494, 622 - 8 * tuck, 529 + 9 * tuck, 635 - 15 * tuck)
            .c(426 + 12 * tuck, 515, 584, 493, 520, 426)
            .q(481, 376, 431, 361)
        shade(mane, skin.ramp(skin.bib, [0xab6c65, 0xf7c9a7, 0xffefcb, 0xffe5be, 0xd59070]), 444, 388, 413, 616)
        inside(mane) {
            fill(
                path(314, 402).l(451, 383).q(436, 437, 374, 514)
                    .q(394, 454, 314, 402), 0x9d575a, 0.20)
            fill(
                path(512, 425).q(562, 451, 488, 533)
                    .l(501, 495).q(457, 552, 460, 560)
                    .q(456, 534, 467, 508).q(425, 561, 473, 641)
                    .l(547, 656).l(578, 437), 0xb77566, 0.49)
            fill(
                path(411, 596).q(380, 561, 410, 497)
                    .q(390, 559, 441, 611), 0xce7859, 0.36)
            stroke(
                path(328, 412).q(369, 453, 317, 498).l(313, 528)
                    .q(327, 497, 348, 482).q(326, 533, 359, 569), 0xfff4c6, 9)
        }
        stroke(mane, 0xc56d4c, 2.3)
        stroke(path(487, 529).q(547, 477, 505, 435), 0xad6757, 2)
    }

    // The neck carries a damped version of the shoulder motion. A slight
    // counter-rotation keeps the eyes steady as weight changes sides.
    private func head() {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(
            x: 397 + 357 * pivot + 0.23 * shoulder + 6 * p.turn - 7 * p.weight, y: 374 + chest * 0.31 - 8 * p.turn - 10 * p.weight - 12 * p.unload)
        g.rotate(by: p.weight * (0.032 + 0.010 * sin(p.phase + 1.0)) + 0.097 * p.turn + 0.033 * p.unload)
        g.translateBy(x: -397, y: -374)
        response.face(g, time: time, glance: p.glance, turn: p.turn, blink: max(p.blink, pivot * pivot * 0.8), sweep: 0)
    }
}

/// Shared vector paint and face keep the head identical between gaits.
protocol SiameseInk {
    var g: CGContext { get }
}

private let siameseSpace = CGColorSpace(name: CGColorSpace.sRGB)!
// Reuse immutable paint resources during desktop play. The cache has a
// hard cap because tint/opacity can be animated. Other drawing contexts,
// including keyboard typing and background exports, stay on the normal path.
final class DesktopSiamesePaints {
    private static let pool = DesktopSiamesePaints()
    private static var painting = false
    static var current: DesktopSiamesePaints? {
        Thread.isMainThread && painting ? pool : nil
    }
    static func draw(_ body: () -> Void) {
        guard Thread.isMainThread else { body(); return }
        let saved = painting
        painting = true
        defer { painting = saved }
        body()
    }
    private var solids = [Int: CGColor]()
    private var linear = [[Int]: CGGradient]()
    private struct Glow: Hashable { let rgb: Int; let alpha: CGFloat }
    private var radial = [Glow: CGGradient]()
    func solid(_ rgb: Int, create: () -> CGColor) -> CGColor {
        if let value = solids[rgb] { return value }
        let value = create()
        if solids.count < 512 { solids[rgb] = value }
        return value
    }
    func gradient(_ colors: [Int], create: () -> CGGradient) -> CGGradient {
        if let value = linear[colors] { return value }
        let value = create()
        if linear.count < 192 { linear[colors] = value }
        return value
    }
    func glow(_ rgb: Int, _ a: CGFloat, create: () -> CGGradient) -> CGGradient {
        let key = Glow(rgb: rgb, alpha: a)
        if let value = radial[key] { return value }
        let value = create()
        if radial.count < 256 { radial[key] = value }
        return value
    }
}

extension SiameseInk {
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func path(_ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        let curve = CGMutablePath()
        curve.move(to: point(x, y))
        return curve
    }
    func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil)
    }
    func color(_ rgb: Int, _ opacity: CGFloat = 1) -> CGColor {
        func make() -> CGColor {
            CGColor(colorSpace: siameseSpace, components: [CGFloat((rgb >> 16) & 255)/255,
                CGFloat((rgb >> 8) & 255)/255, CGFloat(rgb & 255)/255, opacity])!
        }
        if opacity == 1, let paints = DesktopSiamesePaints.current { return paints.solid(rgb, create: make) }
        return make()
    }
    func fill(_ curve: CGPath, _ rgb: Int, _ opacity: CGFloat = 1) {
        g.setFillColor(color(rgb, opacity))
        g.addPath(curve)
        g.fillPath()
    }
    func stroke(_ curve: CGPath, _ rgb: Int, _ width: CGFloat = 2, _ opacity: CGFloat = 1) {
        g.setStrokeColor(color(rgb, opacity))
        g.setLineWidth(width)
        g.addPath(curve)
        g.strokePath()
    }
    func inside(_ curve: CGPath, _ draw: () -> Void) {
        g.saveGState()
        g.addPath(curve)
        g.clip()
        draw()
        g.restoreGState()
    }
    func shade(
        _ curve: CGPath, _ colors: [Int], _ x: CGFloat, _ y: CGFloat,
        _ u: CGFloat, _ v: CGFloat
    ) {
        func make() -> CGGradient {
            CGGradient(colorsSpace: siameseSpace, colors: colors.map { color($0) } as CFArray, locations: nil)!
        }
        let ramp = DesktopSiamesePaints.current?.gradient(colors, create: make) ?? make()
        inside(curve) {
            g.drawLinearGradient(
                ramp, start: point(x, y), end: point(u, v),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
    }
    func glow(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ rgb: Int, _ a: CGFloat) {
        g.saveGState()
        g.translateBy(x: x, y: y)
        g.scaleBy(x: rx, y: ry)
        func make() -> CGGradient {
            CGGradient(colorsSpace: siameseSpace, colors: [color(rgb, a), color(rgb, 0)] as CFArray, locations: nil)!
        }
        let ramp = DesktopSiamesePaints.current?.glow(rgb, a, create: make) ?? make()
        g.drawRadialGradient(ramp, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: [])
        g.restoreGState()
    }

}

/// Reactions are sampled per frame. Pass joints in the current art space so
/// overlays rotate with the head and track planted/lifted paws on either side.
struct SiameseResponse {
    var skin: VectorCatSkin = .siamese
    var mirrored = false
    var tilt: CGFloat = 0
    var frontal: CGFloat = 0
    var nod: CGFloat = 0
    var sway: CGFloat = 0
    var happy: CGFloat = 0
    var focus: CGFloat = 0
    var chew: CGFloat = 0
    var snow: CGFloat = 0
    var nearLid: CGFloat = 0
    var farLid: CGFloat = 0
    var earDetail: ((CGContext, CGPath) -> Void)?
    var neckDetail: ((CGContext) -> Void)?
    var headDetail: ((CGContext) -> Void)?
    var bodyDetail: ((CGContext, CGPoint, CGPoint, CGPoint, CGFloat) -> Void)?

    func face(_ g: CGContext, time: CGFloat, glance: CGFloat, turn: CGFloat, blink: CGFloat, sweep: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 397 + sway, y: 374 + nod)
        g.rotate(by: tilt)
        g.translateBy(x: -397, y: -374)
        neckDetail?(g)
        SiameseFace(skin: skin, mirrored: mirrored, g: g, time: time, glance: glance, turn: turn, blink: max(blink, happy),
                    sweep: sweep, focus: focus, chew: chew, frontal: frontal,
                    nearLid: nearLid, farLid: farLid, earDetail: earDetail).draw()
        headDetail?(g)
    }

    func coat(_ g: CGContext, hip: CGPoint, feet: [CGPoint], unit: CGFloat, wrist: CGPoint, joint: CGPoint) {
        bodyDetail?(g, hip, wrist, joint, unit)
        guard snow > 0 else { return }
        for foot in feet {
            g.saveGState()
            g.translateBy(x: foot.x, y: foot.y)
            g.scaleBy(x: unit, y: unit)
            g.setAlpha(min(1,snow))
            g.setFillColor(CGColor(red: 0.77, green: 0.88, blue: 1, alpha: 0.85))
            g.fillEllipse(in: CGRect(x: -22, y: -7, width: 40, height: 16))
            g.setFillColor(CGColor(gray: 1, alpha: 0.96))
            for x in [-17, -5, 6] {
                g.fillEllipse(in: CGRect(x: CGFloat(x), y: -8, width: 11, height: 9))
            }
            g.restoreGState()
        }
    }
}


struct SiameseFace: SiameseInk {
    var skin: VectorCatSkin = .siamese
    var mirrored = false
    let g: CGContext
    let time, glance, turn, blink, sweep: CGFloat
    var focus: CGFloat = 0
    var chew: CGFloat = 0
    var frontal: CGFloat = 0
    var nearLid: CGFloat = 0
    var farLid: CGFloat = 0
    var earDetail: ((CGContext, CGPath) -> Void)?
    private let light = 0xffdf91

    func draw() {
        ears()
        let facing = skin == .siamese ? frontal : 0
        let face = path(192, 290 + 33 * facing)
            .c(249, 305, 215, 195, 355, 170)
            .q(343, 150, 366, 117).q(351, 151, 374, 164)
            .q(364, 99, 444, 101).q(389, 112, 393, 161)
            .q(411, 124, 458, 145).q(414, 137, 408, 172)
            .c(526, 209, 489, 342, 563 - 15*facing, 349 - 26*facing)
            .q(536-20*facing, 369-11*facing, 504, 371-13*facing).l(528-13*facing, 375-10*facing)
            .q(328, 433, 294, 401)
            .q(216, 349, 202, 322).l(222, 330)
            .q(198, 311+22*facing, 192, 290+33*facing)
        shade(face, skin.ramp(.coat, [0xffe4b7, 0xfff3d1, 0xffe0b7, 0xffceaa, 0xc08574]), 311, 102, 386, 420)
        inside(face) {
            glow(473, 254, 105, 159, 0xe48d69, 0.44)
            fill(
                path(414, 170).q(487, 210, 503, 314).q(509, 341, 561, 351)
                    .l(574, 307).l(501, 174), 0xc27865, 0.52)
            fill(
                path(366, 390).q(460, 337, 548, 358).q(518, 368, 467, 371)
                    .l(512, 378).l(362, 435), 0xbc7e6a, 0.45)
            fill(path(369, 167).q(378, 110, 432, 104).q(384, 118, 390, 169), 0xf6ac83, 0.7)
            fill(path(399, 172).q(401, 140, 449, 142).q(414, 145, 406, 172), 0xe39271, 0.6)
            stroke(path(202, 298).c(244, 302, 233, 195, 355, 171), 0xfff9dc, 11)
            if skin != .siamese {
                let shift = 24 * frontal
                skin.face(in: g, left: point(280 + shift, 282), right: point(411 + shift, 294), mirrored: mirrored)
                SiameseLight(g).round(357 + 12 * turn, 286, 156, 134, 0.64)
            } else {
                let mask = path(221, 300).q(246, 282, 242, 252)
                    .q(259, 217, 295, 226).l(288, 215)
                    .q(305, 219, 316, 249)
                    .q(329, 222, 352, 199).l(351, 252)
                    .q(374, 228, 402, 233).l(386, 245)
                    .q(432, 220, 472, 290).q(482, 312, 496, 323)
                    .l(484, 320).q(459, 343, 435, 344)
                    .l(465, 346).q(372, 425, 286, 395)
                    .q(217, 356, 229, 298)
                shade(
                    mask, [0x956045, 0x75432f, 0x62382b, 0x774332, 0xb97b59, 0xe9aa83],
                    356, 205, 364, 401)
                inside(mask) {
                    let light = SiameseLight(g)
                    light.round(357 + 12 * turn, 286, 156, 134, 0.64)
                    light.shadow(378, 278, 94, 58, 0.18)
                    glow(312, 319, 65, 85, 0x48201c, 0.42)
                    glow(340, 377, 73, 35, 0x9e5d45, 0.46)
                    glow(289, 286, 63, 98, 0x371b20, 0.47)
                    glow(400, 301, 96, 92, 0x3a1821, 0.38)
                    fill(
                        path(457, 310).q(462, 335, 411, 346)
                            .q(466, 344, 488, 312), 0x4b241f, 0.29)
                }
                fill(
                    path(274, 217).q(297, 208, 308, 226).l(305, 206)
                        .q(321, 226, 316, 249).q(303, 221, 274, 217), 0xe29c76, 0.61)
                fill(
                    path(352, 250).q(373, 220, 400, 217).l(382, 229)
                        .q(420, 221, 456, 254).q(397, 216, 352, 250), 0xe99d76, 0.66)
            }
        }
        stroke(face, 0x9f523b, 2.1)
        stroke(path(352, 171).q(300, 176, 263, 211), 0xfff9d9, 3.1)
        stroke(path(201, 306).q(226, 351, 292, 396), 0xffefb0, 3.2)
        stroke(path(192, 290).c(249, 305, 215, 195, 355, 170), 0xf28538, 2.7)
        eye(far: true)
        eye(far: false)
        // Bring the muzzle forward faster than the back of the skull.
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 65 * frontal, y: -3 * frontal)
        let nose = path(288, 330).c(286, 319, 319, 321, 322, 330)
            .q(323, 336, 310, 338).q(302, 355, 294, 340).q(291, 333, 288, 330).z
        shade(nose, skin.ramp(.nose, [0xbf6332, 0x753124, 0x4c1c1a]), 303, 322, 306, 344)
        stroke(nose, 0x2e1110, 2)
        stroke(path(288, 326).q(290, 319, 301, 314).l(296, 321).l(310, 323), 0xffb85e, 2.4)
        fill(oval(293, 333, 2.2, 2.6), 0x3e130f)
        fill(oval(312, 335, 4.6, 1.6), 0x3e130f)
        stroke(path(300, 346).q(299, 353, 302, 359).q(280, 376, 268, 351), 0x351612, 2.1)
        if chew > 0 {
            fill(oval(306, 364, 16, 15 * chew), 0x361613)
            fill(oval(307, 365 + 6 * chew, 11, 8 * chew), 0xfb9493)
        }
        stroke(path(302, 359).q(334, 384, 360, 364), 0x361613, 2.3)
        // The muzzle advances farther than the cheek fur in a right turn.
        if skin == .tiger { g.translateBy(x: -43 * frontal, y: 3 * frontal) }
        let whiskers = [
            path(264, 337).q(193, 313, 121, 353), path(266, 344).q(175, 343, 120, 399),
            path(265, 351).q(195, 363, 159, 432), path(362, 346).q(457, 343, 560, 407),
            path(363, 358).q(438, 370, 527, 451), path(373, 363).q(444, 397, 466, 460),
        ]
        for w in whiskers {
            stroke(w, 0xb46a48, 2, 0.31)
            stroke(w, 0xfff5dc, 1.6, 0.97)
        }
    }

    // Use one ear silhouette in the frontal plane. Both ear bases stay
    // behind the forehead as they fan out, even with an ear dressing.
    private func pivotEars() {
        let u = frontal
        let upright = min(1, u * 1.18)
        for right in [false,true] {
            g.saveGState()
            defer { g.restoreGState() }
            func mix(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGPoint {
                let tx = right ? 740-a : a
                return point(x + (tx-x)*upright, y + (b-y)*upright)
            }
            let root = right ? point(489,241) : point(295,201)
            let roll = right ? 0.031*sin(time*2.8+1)+0.17*sweep : 0.027*sin(time*3.1)+0.14*sweep
            g.translateBy(x: root.x,y: root.y)
            g.rotate(by: roll*(1-upright))
            g.translateBy(x: -root.x,y: -root.y)
            let a = right ? mix(525,341,225,302) : mix(236,258,225,302)
            let b = right ? mix(591,320,171,260) : mix(197,219,171,260)
            let c = right ? mix(658,112,148,104) : mix(225,92,148,104)
            let tip = right ? mix(608,119,181,80) : mix(261,54,181,80)
            let d = right ? mix(593,117,208,57) : mix(277,35,208,57)
            let e = right ? mix(500,157,308,137) : mix(304,65,308,137)
            let base = right ? mix(415,197,358,185) : mix(394,180,358,185)
            let ear = path(a.x,a.y)
            ear.addCurve(to: tip,control1:b,control2:c)
            ear.addCurve(to: base,control1:d,control2:e)
            shade(ear,[0x8c493c,0x522620,0x793b30],tip.x,tip.y,a.x,a.y)
            stroke(ear,0x53231d,2.8)
            g.saveGState()
            g.translateBy(x: tip.x,y: tip.y+14)
            g.scaleBy(x:0.74,y:0.86)
            g.translateBy(x:-tip.x,y:-tip.y)
            shade(ear,[0xe99176,0xae564a,0x693029],tip.x,tip.y,a.x,a.y)
            stroke(ear,0x713128,2.5)
            g.restoreGState()
            let tx = (a.x+base.x)*0.5
            let ty = (a.y+base.y)*0.5
            g.saveGState()
            let cx = tx + (tip.x-tx)*0.32
            let cy = ty + (tip.y-ty)*0.32
            g.translateBy(x:cx,y:cy)
            g.rotate(by: atan2(tip.y-ty,tip.x-tx) + .pi/2)
            g.scaleBy(x:right ? -1:1,y:1)
            glow(0,-14,46,53,0xffb487,0.34)
            stroke(path(-42,5).q(-43,-47,-8,-83),0xffc288,2.7,0.85)
            fill(path(-34,3).q(-27,-38,-3,-44).l(-18,-23)
                 .q(-13,-27,10,-29).l(-5,-15).q(10,-20,24,-5).l(16,23),0xffdfb7)
            g.restoreGState()
            if !right { earDetail?(g,ear) }
        }
    }

    private func ears() {
        if skin == .siamese && frontal > 0 {
            pivotEars()
            return
        }
        g.saveGState()
        g.translateBy(x: 295, y: 201)
        let swivel = 0.027 * sin(time * 3.1) - 0.06 * turn + 0.14 * sweep
        let tilt = earDetail == nil ? swivel : 0.22 * swivel - 0.82
        g.rotate(by: tilt - 0.57 * frontal)
        g.translateBy(x: -295, y: -201)
        if skin == .tiger {
            skin.tigerEar(g, center: point(285, 184), radius: 72, angle: -0.42, detail: earDetail)
        } else {
            let left = path(236, 258).c(197, 219, 225, 92, 261, 54)
                .q(277, 35, 304, 65).q(327, 93, 394, 180)
            shade(left, skin.ramp(mirrored ? .charcoal : .ginger, [0x925440, 0x562d20, 0x874d36]), 236, 141, 357, 121)
            stroke(left, 0x592319, 2.4)
            let pink = path(248, 248).c(219, 204, 236, 96, 268, 61)
                .c(281, 46, 322, 112, 320, 191)
            shade(pink, [0xba614f, 0xeb8e74, 0x9b4940, 0x77372c], 260, 66, 300, 221)
            stroke(pink, 0x662d1c, 2)
            glow(268, 139, 39, 95, 0xffac89, 0.37)
            fill(
                path(252, 195).q(266, 166, 291, 172).q(271, 150, 253, 157)
                    .q(274, 137, 304, 157).l(280, 119).q(316, 145, 320, 178), 0xffdfb7)
            stroke(path(224, 219).c(209, 177, 247, 16, 289, 55), light, 3.8)
            earDetail?(g, left)
        }
        g.restoreGState()
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 489, y: 241)
        g.rotate(by: 0.031 * sin(time * 2.8 + 1) + 0.13 * turn + 0.17 * sweep - 0.34 * frontal)
        g.translateBy(x: -489, y: -241)
        if skin == .tiger {
            skin.tigerEar(g, center: point(494, 211), radius: 87, angle: 0.56)
        } else {
            let right = path(415, 197).c(500, 157, 593, 117, 608, 119)
                .c(658, 112, 591, 320, 525, 341)
            shade(right, skin.ramp(mirrored ? .ginger : .charcoal, [0x98533a, 0x552d22, 0x784132]), 470, 185, 596, 277)
            stroke(right, 0x54241a, 2.7)
            let inner = path(468, 229).c(512, 223, 593, 119, 611, 133)
                .c(631, 157, 576, 318, 504, 313)
            shade(inner, [0xa45248, 0xe58367, 0xad554c, 0x813f38], 563, 144, 530, 308)
            stroke(inner, 0x6c2c21, 2)
            glow(550, 215, 58, 57, 0xffbf9c, 0.36)
            fill(
                path(476, 229).q(542, 210, 562, 192).l(524, 218)
                    .q(553, 211, 565, 243).q(546, 232, 520, 237)
                    .q(545, 249, 541, 280).q(535, 260, 515, 248)
                    .q(534, 277, 522, 293).l(509, 270).l(508, 301), 0xffdebc)
            stroke(path(440, 188).q(517, 154, 573, 130), 0xffdb85, 4.4)
        }
    }

    private func eye(far: Bool) {
        let droop = far ? farLid : nearLid
        let blink = droop + (1 - droop) * self.blink
        let x: CGFloat = far ? 280 : 411
        let y: CGFloat = far ? 282 : 294
        let rx: CGFloat = far ? 21 : 34
        let ry: CGFloat = far ? 35 : 37
        let shadeEdge =
            far
            ? path(239, 246).q(247, 250, 258, 243).c(284, 224, 305, 249, 299, 311)
            : path(356, 320).c(371, 244, 415, 243, 461, 280).q(466, 288, 481, 286)
        let edge =
            far
            ? path(251, 251).c(274, 228, 305, 251, 297, 310)
            : path(359, 318).q(387, 240, 451, 291)
        let lens = edge.mutableCopy()!
        if far { lens.c(268, 315, 243, 294, 251, 251) } else { lens.q(435, 349, 359, 318) }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: x + (far ? 23 : 26) * frontal, y: y + 7 * blink + (far ? 6 : -6) * frontal)
        let perspective = skin == .tiger ? (far ? 0.24 : -0.115) : (far ? 0.34 : -0.12)
        g.scaleBy(x: 1 + perspective * frontal, y: max(0.03, 1 - 0.97 * blink))
        g.translateBy(x: -x, y: -y)
        fill(shadeEdge, 0x331512)
        shade(lens, skin.ramp(.iris, [0x432945, 0x88a9cf, 0xabfff5]), x, y - 29, x, y + 34)
        inside(lens) {
            let focus = x + 4 - glance * 9 + 3 * turn
            let iris = oval(focus, y, rx, ry)
            shade(iris, skin.ramp(.iris, [0x27203b, 0x374774, 0x61c4e3, 0x9bfff8]), x, y - 26, x, y + 34)
            stroke(iris, 0x35233a, 1.3, 0.5)
            let pupil = oval(focus + (far ? 6 : 0), y - 3, rx * (0.48 + 0.44 * self.focus), ry * (0.55 + 0.32 * self.focus))
            shade(pupil, [0x26111b, 0x4a2423], x, y - 18, x, y + 16)
            glow(x, y - 27, 58, 37, 0x241326, 0.64)
            glow(x + 3, y + 15, 29, 18, 0xc7fffb, 0.11)
            fill(oval(focus - 3, y - 13, far ? 3 : 4.8, 4), 0xfff9d9)
        }
        fill(lens, 0x2c1824, min(1, 1.23 * pow(blink, 1.55)))
        stroke(lens, 0x321817, 1.9)
        stroke(edge, 0x301614, 3.6)
        if far {
            fill(path(252, 262).l(238, 245).q(246, 249, 257, 243).l(273, 242), 0x351711)
        } else {
            fill(path(431, 276).q(467, 293, 482, 285).l(449, 300), 0x321512)
        }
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
