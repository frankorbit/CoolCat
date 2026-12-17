import CoreGraphics
import Foundation

/// Close frontal study for the peeking poses. The screen edge hides the
/// chest and lower face; the curved toes pass in front of that same edge.
struct SiamesePeekArt: SiameseInk {
    let g: CGContext
    let p: SiamesePeek
    var skin: VectorCatSkin = .siamese
    var leftLid: CGFloat = 0, rightLid: CGFloat = 0
    var earDetail: ((CGContext, CGPath) -> Void)?
    private let cocoa = 0x572619

    func draw(headDetail: ((CGContext) -> Void)? = nil, wristDetail: ((CGContext) -> Void)? = nil,
              chestDetail: ((CGContext) -> Void)? = nil) {
        let span: CGFloat = p.edge == .bottom ? 335 : 286
        g.saveGState()
        g.clip(to: CGRect(x: -385, y: -650, width: 770, height: 650))
        let chest = path(p.head.x - 99, p.head.y - 5)
            .c(-95, p.head.y + 59, -173, -69 * p.reveal, -217, 13)
            .l(214, 14).c(198, -43 * p.reveal, 114, p.head.y + 72, p.head.x + 80, p.head.y - 6)
        shade(chest, skin.ramp(skin.bib, [0xa85843, 0xffd6a8, 0xffecc5, 0xe79c78]), 0, p.head.y, 7, 5)
        stroke(chest, 0xb46842, 1.8)
        for sign: CGFloat in [-1, 1] {
            g.saveGState()
            g.scaleBy(x: sign, y: 1)
            g.translateBy(x: p.pawSpacing - 163, y: 0)
            let lift = (sign < 0 ? p.pawA : p.pawB) * p.reveal
            g.translateBy(x: 0, y: 102 * (1 - lift))
            let sleeve = path(124, 5).q(123, -76, 168, -94).l(160, -80)
                .q(185, -86, 206, -64).l(194, -66).q(225, -54, 236, -12)
                .l(220, -24).l(233, 9)
            shade(sleeve, skin.ramp(.coat, [0xb5664b, 0xffddab, 0xffe8bf, 0xbf7150]), 150, -89, 192, -5)
            stroke(sleeve, 0xb5663e, 1.5)
            g.restoreGState()
        }
        g.translateBy(x: p.head.x, y: p.head.y)
        g.rotate(by: p.tilt)
        chestDetail?(g)
        face()
        headDetail?(g)
        g.restoreGState()

        g.saveGState()
        g.setAlpha(p.rim)
        let ledge = CGPath(
            roundedRect: CGRect(x: -span, y: 0, width: span * 2, height: 23), cornerWidth: 9, cornerHeight: 9, transform: nil
        )
        shade(ledge, [0xfffcf0, 0xfffae5, 0xf3dfba, 0xcba886], 0, 0, 0, 23)
        stroke(ledge, 0xd3ac7e, 1.2)
        stroke(path(-span + 7, 3).l(span - 7, 3), 0xfffef5, 3.3)
        g.restoreGState()
        paw(-p.pawSpacing, p.pawA, detail: wristDetail)
        paw(p.pawSpacing, p.pawB)
    }

    private func paw(_ x: CGFloat, _ lift: CGFloat, detail: ((CGContext) -> Void)? = nil) {
        guard lift > 0 else { return }
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: x, y: 0)
        glow(0, 8, 86, 16, 0x61261c, 0.42 * lift)
        // The paw curls over the lip before the head rises.
        g.clip(to: CGRect(x: -84, y: -99, width: 168, height: 109))
        g.translateBy(x: 0, y: 62 * (1 - lift))
        g.scaleBy(x: 0.78 + 0.22 * lift, y: 0.92 + 0.08 * lift)
        let pad = path(-59, -1).c(-61, -34, -33, -57, -1, -55)
            .c(35, -56, 62, -29, 58, 0).q(54, 8, 38, 4)
            .q(26, 13, 12, 7).q(0, 14, -14, 7).q(-29, 12, -42, 5).q(-58, 6, -59, -1)
        shade(pad, skin.ramp(skin.bib, [0xe79a63, 0xb26340, 0x80412c, 0x542318]), -12, -57, 0, 12)
        inside(pad) {
            SiameseLight(g).round(0, -20, 64, 41, 0.77)
            glow(-17, -26, 52, 37, 0xf0a16f, 0.5)
            for x: CGFloat in [-34, -7, 21] {
                let k = x / 28
                let toe = path(x + 2, -41).c(x + 9 * k, -33, x + 8 * k, -2, x, 8)
                stroke(toe, 0x4b1d17, 1.9, 0.9)
                stroke(path(x + 5, -38).q(x + 6 + 5 * k, -30, x + 4 + 6 * k, -22), 0xffbb78, 1.6, 0.66)
            }
            stroke(path(-59, -1).c(-61, -34, -33, -57, -1, -55).q(40, -55, 53, -21), 0xffcd7f, 7, 0.83)
        }
        stroke(pad, 0x542119, 2.1)
        detail?(g)
    }

    private func ear(_ side: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        g.scaleBy(x: side, y: 1)
        g.translateBy(x: 123, y: -89)
        let swivel = (side > 0 ? 0.105 : -0.043) + 0.08 * p.turn * side + (side > 0 ? 0.145 : -0.064) * p.twitch
        g.rotate(by: side > 0 && earDetail != nil ? 0.78 + 0.24 * swivel : swivel)
        if skin == .tiger {
            skin.tigerEar(g, center: point(19, -25), radius: 89, angle: 0.58, detail: side > 0 ? earDetail : nil)
            return
        }
        let outer = path(-95, -27).c(-48, -82, 75, -174, 103, -165)
            .c(148, -150, 96, 52, 19, 82)
        shade(outer, skin.ramp(side < 0 ? .ginger : .charcoal, [0x9f553a, 0x52271c, 0x81432c, 0x492019]), 90, -171, 11, 56)
        stroke(outer, cocoa, 2.9)
        let pink = path(-52, -47).c(6, -98, 88, -157, 102, -143)
            .c(128, -113, 77, 20, 21, 55)
        shade(pink, [0x8e3c2e, 0xe48367, 0xf8a685, 0x9d493b], 33, -127, 78, 25)
        stroke(pink, 0x723022, 2.2)
        glow(65, -62, 55, 83, 0xffb383, 0.39)
        fill(
            path(-26, -37).q(29, -79, 63, -65).q(40, -61, 27, -42)
                .q(61, -48, 77, -32).q(37, -41, 14, -6).l(45, -19).q(16, 1, 7, 33), 0xffe6c4)
        fill(path(-18, -43).q(13, -69, 47, -66).q(16, -57, 3, -21), 0xffc98e)
        stroke(path(-68, -53).c(-9, -114, 82, -174, 103, -162).q(117, -155, 117, -125), 0xffd88e, 4.3)
        stroke(path(-37, -82).q(78, -179, 105, -166), 0xf38438, 1.8)
        if side > 0 { earDetail?(g, outer) }
    }

    private func face() {
        ear(-1)
        ear(1)
        let face = path(-208, 17).c(-154, 20, -183, -127, -31, -146)
            .q(-52, -163, -47, -196).q(-39, -172, -19, -163)
            .q(-15, -230, 49, -232).q(7, -217, 6, -162)
            .q(41, -207, 91, -178).q(48, -189, 32, -145)
            .c(186, -118, 152, 20, 208, 17)
            .q(196, 38, 169, 43).l(184, 44)
            .c(155, 89, 63, 129, -5, 130)
            .c(-76, 132, -164, 87, -184, 49).l(-166, 50)
            .q(-195, 40, -208, 17)
        shade(face, skin.ramp(.coat, [0xffdfa9, 0xfff2d1, 0xffe2b7, 0xffcd9e, 0xc5836f]), -15, -209, 16, 135)
        inside(face) {
            stroke(face, 0xfff2bc, 9, 0.9)
            glow(122, -57, 77, 151, 0xe49a6f, 0.42)
            fill(path(-13, -147).q(-15, -203, 25, -221).q(0, -195, -2, -157), 0xe59972, 0.73)
            fill(path(18, -151).q(54, -196, 80, -182).q(40, -181, 30, -144), 0xf3ad82)
            for side: CGFloat in [-1, 1] {
                g.saveGState()
                g.scaleBy(x: side, y: 1)
                fill(path(96, 83).q(146, 74, 191, 31).l(164, 59).l(181, 53).q(140, 90, 96, 83), 0xb8654f, 0.45)
                fill(path(152, -47).q(149, 2, 194, 18).q(157, 27, 125, 14), 0xe39871, 0.75)
                g.restoreGState()
            }
            g.saveGState()
            g.translateBy(x: 26 * p.turn, y: -2 * p.wink)
            if skin != .siamese {
                skin.face(in: g, left: point(-82, 0), right: point(82, 0))
            } else {
                mask()
            }
            let light = SiameseLight(g)
            light.round(0, -12, 184, 152, 0.61)
            light.shadow(0, 72, 205, 57, 0.17)
            eye(-1, leftLid + (1 - leftLid) * p.blink)
            eye(1, rightLid + (1 - rightLid) * max(p.blink, p.wink))
            let nose = path(-22, 46).c(-23, 35, 20, 35, 21, 45)
                .q(18, 55, 10, 56).q(0, 68, -10, 56).q(-21, 55, -22, 46)
            shade(nose, skin.ramp(.nose, [0xc77242, 0x8d4125, 0x582318]), 0, 39, 1, 61)
            stroke(nose, 0x411917, 2.3)
            stroke(path(-17, 45).q(-14, 40, -4, 41), 0xffbd74, 3.1)
            fill(oval(-12, 51, 3, 2.5), 0x411a14)
            fill(oval(12, 51, 3, 2.5), 0x411a14)
            stroke(path(0, 60).q(0, 70, 2, 73).q(-25, 96, -49, 68), 0x431a15, 2.2)
            stroke(path(2, 73).q(33, 95, 54, 65 - 8 * p.wink), 0x431a15, 2.4)
            g.restoreGState()
        }
        stroke(face, 0xb05c3e, 2.0)
        stroke(path(-207, 17).c(-154, 20, -183, -127, -31, -146), 0xffd69f, 3.8)
        for side: CGFloat in [-1, 1] {
            g.saveGState()
            g.scaleBy(x: side, y: 1)
            let x = 67 + side * 26 * p.turn
            for i: CGFloat in [0, 1, 2] {
                let line = path(x + 7 * i, 46 + 12 * i).q(169, 5 + 33 * i, 255 - 14 * i, 42 + 57 * i)
                stroke(line, 0x934831, 2.4, 0.22)
                stroke(line, 0xfff6da, 1.6, 0.99)
            }
            g.restoreGState()
        }
    }

    private func mask() {
        let mask = path(0, -119).q(36, -99, 39, -54).q(55, -82, 84, -75)
            .l(70, -65).q(123, -70, 143, -28).q(157, -3, 177, 6)
            .l(158, 7).q(139, 36, 101, 44).l(128, 46)
            .q(65, 104, 0, 101).q(-62, 102, -131, 46).l(-105, 45)
            .q(-145, 34, -158, 7).l(-176, 5)
            .q(-152, -6, -143, -26).q(-119, -67, -69, -65)
            .l(-81, -75).q(-56, -75, -37, -51).q(-33, -100, 0, -119)
        shade(mask, [0xab6342, 0x743b27, 0x562c20, 0x804530, 0xcd8a65, 0xedb588], 0, -115, 0, 102)
        inside(mask) {
            glow(0, 35, 61, 68, 0x3f1917, 0.43)
            glow(-81, 0, 78, 63, 0x321516, 0.65)
            glow(81, 0, 78, 63, 0x321516, 0.65)
            glow(0, 92, 91, 37, 0xf5b98d, 0.63)
        }
        for sign: CGFloat in [-1, 1] {
            g.saveGState()
            g.scaleBy(x: sign, y: 1)
            fill(
                path(42, -72).q(60, -93, 93, -86).l(80, -80).q(124, -80, 144, -52)
                    .q(113, -72, 92, -66).l(103, -72).q(70, -77, 52, -61), 0xdf936b, 0.69)
            g.restoreGState()
        }
    }

    private func eye(_ side: CGFloat, _ close: CGFloat) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: side * 82, y: 0)
        g.scaleBy(x: side * (1 - 0.085 * side * p.turn), y: 1)
        let arc = path(-50, 23).c(-34, -35, -1, -49, 45, -23)
        let lens = arc.mutableCopy()!
        lens.c(33, 24, -4, 45, -50, 23)
        let open = 1 - close
        if open > 0.15 {
            let lid = SiamesePeek.ease(open, 0.15, 0.45)
            g.saveGState()
            g.setAlpha(lid)
            g.translateBy(x: 0, y: 6 * close)
            g.scaleBy(x: 1, y: open)
            fill(
                path(-51, 23).c(-43, -27, -12, -61, 40, -33).q(57, -24, 70, -34)
                    .q(63, -20, 47, -17), 0x321510)
            shade(lens, skin.ramp(.iris, [0x423349, 0x94cdea, 0xedfffe]), 0, -32, 3, 32)
            inside(lens) {
                let yaw = p.tilt + p.orientation
                let dx = (p.gaze.x * cos(yaw) + p.gaze.y * sin(yaw)) * side
                let dy = -p.gaze.x * sin(yaw) + p.gaze.y * cos(yaw)
                let x = -2 + 17 * dx
                let y = -3 + 12 * dy
                let iris = oval(x, y, 32, 39)
                shade(iris, skin.ramp(.iris, [0x202038, 0x38426f, 0x3a76a7, 0x54d3ed, 0x9bffff]), x, y - 32, x, y + 33)
                stroke(iris, 0x282136, 1.7)
                fill(oval(x, y - 5, 16, 22), 0x271a25)
                glow(2, -23, 65, 33, 0x261825, 0.72)
                glow(x, 27, 28, 21, 0x90fffc, 0.4)
                fill(oval(x - side * 6, y - 13, 5.7, 5.7), 0xfffee4)
                fill(oval(x + side * 6, y + 13, 2.1, 2.1), 0xd3f8ff, 0.68)
            }
            stroke(lens, 0x331219, 2.0)
            stroke(arc, 0x291217, 4.6)
            g.restoreGState()
        }
        if close > 0.48 {
            fill(
                path(-50, 20).c(-26, -15, 14, -20, 50, -7).l(64, -13)
                    .q(56, -1, 44, 1).q(-4, -7, -50, 20), 0x311314, (close - 0.48) / 0.52)
        }
    }
}
extension CGMutablePath {
    @discardableResult fileprivate func l(_ x: CGFloat, _ y: CGFloat) -> CGMutablePath {
        addLine(to: CGPoint(x: x, y: y))
        return self
    }
    @discardableResult fileprivate func q(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) -> CGMutablePath {
        addQuadCurve(to: CGPoint(x: u, y: v), control: CGPoint(x: x, y: y))
        return self
    }
    @discardableResult fileprivate func c(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat, _ a: CGFloat, _ b: CGFloat)
        -> CGMutablePath
    {
        addCurve(to: CGPoint(x: a, y: b), control1: CGPoint(x: x, y: y), control2: CGPoint(x: u, y: v))
        return self
    }
}
