import CoreGraphics

/// Seated human form on a 512 pt artboard. All coordinates use a top-left origin.
/// The keyboard is supplied by the caller in its own canvas coordinates.
struct XiaoheiPortrait {
    private let ctx: CGContext
    private let ink = 0x191515
    private let hair = 0x302A29
    private let skin = 0xE9CFC1
    private let cloth = 0x626040
    private let bone = 0xE6DED4

    private let pose: XiaoheiDeskMotion

    private init(_ context: CGContext, _ pose: XiaoheiDeskMotion) {
        ctx = context
        self.pose = pose
    }

    static func drawDesk(in ctx: CGContext, motion: XiaoheiDeskMotion, keyboard: @escaping () -> Void) {
        draw(in: ctx, centerX: XiaoheiDeskMotion.center, top: XiaoheiDeskMotion.top,
             scale: XiaoheiDeskMotion.scale, motion: motion, keyboard: keyboard)
    }

    static func draw(in ctx: CGContext, centerX: CGFloat, top: CGFloat, scale: CGFloat,
                     motion: XiaoheiDeskMotion = .init(), keyboard: (() -> Void)? = nil) {
        let art = XiaoheiPortrait(ctx, motion)
        func layer(_ paint: () -> Void) {
            ctx.saveGState()
            defer { ctx.restoreGState() }
            ctx.translateBy(x: centerX, y: top)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -277.5, y: 0)
            ctx.setLineJoin(.round)
            ctx.setLineCap(.round)
            ctx.setShouldAntialias(true)
            paint()
        }
        layer {
            if keyboard != nil { ctx.clip(to: CGRect(x: 0, y: 0, width: 512, height: 415)) }
            art.trousers()
            ctx.saveGState()
            ctx.translateBy(x: motion.shoulder.x, y: motion.shoulder.y)
            art.hoodie()
            ctx.restoreGState()
            ctx.translateBy(x: 277.5 + motion.neck.x, y: 126 + motion.neck.y)
            ctx.rotate(by: motion.roll)
            ctx.translateBy(x: -277.5, y: -126)
            art.head()
        }
        if let keyboard {
            ctx.saveGState()
            keyboard()
            ctx.restoreGState()
        }
        layer {
            art.arm(right: false, overKeys: keyboard != nil)
            art.arm(right: true, overKeys: keyboard != nil)
        }
    }

    // Cubic outlines. Only paired details use reflection. Hair and hands are drawn separately.
    private final class Contour {
        let path = CGMutablePath()
        init(_ x: CGFloat, _ y: CGFloat) { path.move(to: CGPoint(x: x, y: y)) }
        func l(_ x: CGFloat, _ y: CGFloat) -> Contour {
            path.addLine(to: CGPoint(x: x, y: y))
            return self
        }
        func q(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat, _ y: CGFloat) -> Contour {
            path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: a, y: b))
            return self
        }
        func c(_ a: CGFloat, _ b: CGFloat, _ d: CGFloat, _ e: CGFloat, _ x: CGFloat, _ y: CGFloat) -> Contour {
            path.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: d, y: e))
            return self
        }
    }
    private typealias P = Contour

    private func bothSides(_ paint: () -> Void) {
        paint()
        ctx.saveGState()
        ctx.translateBy(x: 555, y: 0)
        ctx.scaleBy(x: -1, y: 1)
        paint()
        ctx.restoreGState()
    }

    private func rgb(_ n: Int, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
                blue: CGFloat(n & 255) / 255, alpha: alpha)
    }

    private func shape(_ p: Contour, _ fill: Int, _ width: CGFloat = 1.25,
                       line: Int? = nil, alpha: CGFloat = 1) {
        ctx.addPath(p.path)
        ctx.closePath()
        ctx.setFillColor(rgb(fill, alpha))
        ctx.setStrokeColor(rgb(line ?? ink))
        ctx.setLineWidth(width)
        ctx.drawPath(using: width == 0 ? .fill : .fillStroke)
    }

    private func detail(_ p: Contour, _ w: CGFloat = 1, _ color: Int? = nil, alpha: CGFloat = 1) {
        ctx.addPath(p.path)
        ctx.setStrokeColor(rgb(color ?? ink, alpha))
        ctx.setLineWidth(w)
        ctx.strokePath()
    }

    private func oval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat,
                      _ fill: Int, _ alpha: CGFloat = 1) {
        ctx.setFillColor(rgb(fill, alpha))
        ctx.fillEllipse(in: CGRect(x: x-rx, y: y-ry, width: rx*2, height: ry*2))
    }

    // Feathered colour washes stay inside the ink contour.
    private func wash(_ contour: CGPath, _ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
                      color: Int, strength: CGFloat) {
        let colors = [rgb(color, strength), rgb(color, 0)] as CFArray
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                        colors: colors, locations: nil) else { return }
        ctx.saveGState()
        ctx.addPath(contour)
        ctx.clip()
        let center = CGPoint(x: x, y: y)
        ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius, options: [])
        ctx.restoreGState()
    }

    private func head() {
        // Keep hair behind the parting as the fringe shifts relative to the ears.
        oval(277.5,111,81,58,hair)
        // Small nape curls sit behind the ears.
        shape(P(200,119).c(177,126,157,146,171,154).c(160,167,173,183,181,175)
            .c(171,191,189,204,201,196).l(354,195).c(371,203,382,188,374,175)
            .c(390,182,392,159,384,154).c(392,137,377,123,351,113), hair, 1.45)
        bothSides {
            ctx.saveGState()
            ctx.translateBy(x: 207, y: 103)
            ctx.rotate(by: pose.flutter * 0.024)
            ctx.translateBy(x: -207, y: -103)
            ear()
            ctx.restoreGState()
        }
        shape(P(204,133).c(187,164,191,212,213,213).c(221,213,225,211,228,205)
            .q(278,208,325,204).c(334,223,378,214,353,139).l(335,111), hair, 1.3)
        ctx.saveGState()
        ctx.translateBy(x: 277.5 + pose.yaw*21, y: pose.pitch*4)
        ctx.scaleBy(x: 1 - abs(pose.yaw)*0.10, y: 1)
        ctx.translateBy(x: -277.5, y: 0)
        let face = P(222,147).c(226,178,218,196,239,204).c(261,215,298,217,325,196)
            .q(330,158,331,143).l(325,89).l(229,82)
        shape(face, skin, 1.35)
        ctx.saveGState()
        ctx.addPath(face.path)
        ctx.clip()
        shape(P(222,156).l(221,99).l(338,96).l(330,157).q(316,152,309,120)
            .c(297,155,255,149,243,114).q(230,120,222,156), 0xDAB7AB, 0, alpha: 0.52)
        ctx.restoreGState()
        wash(face.path, 275, 212, 75, color: 0xFFF3E5, strength: 0.24)
        wash(face.path, 239, 177, 18, color: 0xDB877A, strength: 0.12)
        wash(face.path, 314, 177, 18, color: 0xDB877A, strength: 0.12)
        for right in [false, true] {
            ctx.saveGState()
            let far = max(0, pose.yaw * (right ? 1 : -1))
            ctx.translateBy(x: (right ? 304.7 : 247.7) + pose.yaw*3, y: 0)
            ctx.scaleBy(x: 1 - 0.22*far, y: 1)
            ctx.translateBy(x: -247.7, y: 0)
            eye(right: right)
            ctx.restoreGState()
        }
        ctx.translateBy(x: pose.yaw * 6, y: 0)
        oval(276,176.5,0.85,0.94,0x594438)
        if pose.mouth > 0.07 {
            oval(276,195,1.9+pose.mouth*5,1+pose.mouth*7,0x683A31)
        } else {
            detail(P(274.7,195).q(276.1,194.1,277.8,195.4), 0.95, 0x4D3027)
        }
        ctx.restoreGState()
        ctx.translateBy(x: pose.yaw*13, y: pose.pitch*2.5 + pose.flutter)
        fringe()
    }

    private func ear() {
        shape(P(205,146).c(175,146,149,91,162,77).c(178,63,196,64,223,69)
            .l(227,126), 0x090809, 1.3, line: 0x080607)
        shape(P(197,116).c(185,61,147,73,166,106).c(153,111,160,128,170,127)
            .c(156,138,172,151,181,145).c(174,157,194,167,201,145)
            .q(205,139,197,116), 0xB9D797, 1.15)
        detail(P(187,94).c(173,92,169,109,181,114), 1.05, 0x48593B)
        detail(P(179,116).q(175,129,185,132).q(186,143,195,143), 1, 0x48593B)
        detail(P(181,146).l(182,143), 0.9, 0x48593B)
    }

    private func eye(right: Bool = false) {
        ctx.saveGState()
        if right {
            ctx.translateBy(x: 495, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        let opening = P(228,157).c(227,147,234,135,244,135).c(255,134,262,145,261,159)
            .c(260,178,230,180,228,157)
        let closed = pose.blink
        if closed > 0.015 {
            let edge = P(228,157+5*closed).q(244,112+59*closed,261,157+5*closed)
            detail(edge, 1.45 + 1.75*closed)
            if closed > 0.95 {
                ctx.restoreGState()
                return
            }
            ctx.addPath(edge.l(264,181).l(224,181).path)
            ctx.clip()
        }
        shape(opening, 0xFFFBF8, 0)
        shape(P(227.4,157).c(226.1,142,234,134.5,244.3,134.5).q(254,134.5,259,145)
            .c(250,131,231,133,228.6,157), 0x241C1B, 0.25)
        detail(P(234,120).q(240,114,248,113), 0.95)
        if right {
            ctx.translateBy(x: 495, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        if pose.gaze != .zero {
            ctx.addPath(opening.path)
            ctx.clip()
            ctx.translateBy(x: pose.gaze.x*4, y: pose.gaze.y*3.4)
        }
        oval(247.7,156.4,11.35,15.1,0x35452E)
        oval(247.7,156.5,10.25,14,0x5C8257)
        oval(247.7,153.7,8.25,10.2,0x4C7048)
        oval(247.8,153.2,6.1,8.8,0x466842)
        oval(242.5,148.2,1.45,1.8,0xF0F0D3,0.85)
        oval(252.6,149.5,1.65,2.1,0xFAFAE5,0.95)
        ctx.restoreGState()
    }

    private func fringe() {
        let bangs = P(221,68).q(210,66,200,66).c(203,53,216,47,228,52)
            .c(211,34,235,10,244,23).c(243,46,267,36,285,30)
            .c(304,25,324,37,330,56).c(342,42,358,53,350,69).q(342,73,332,72)
            .c(352,86,370,89,372,103).q(375,116,362,120)
            .c(367,154,327,168,310,119).l(307,120)
            .c(297,150,253,149,243,109).q(230,120,225,145)
            .c(208,155,185,145,190,119).c(171,109,190,84,221,68)
        shape(bangs, hair, 1.35)
        wash(bangs.path, 282, 72, 75, color: 0x826E68, strength: 0.10)
        detail(P(243,110).q(242,89,250,78), 1.1)
        detail(P(309,120).q(312,100,304,87), 1.15)
        detail(P(190,119).q(192,111,197,106), 1.05)
        detail(P(362,120).l(356,110), 1.05)
        detail(P(259,97).c(250,97,250,111,259,111).c(268,111,267,97,259,97), 1.1)
        detail(P(295,106).c(286,101,281,117,291,118).q(299,119,299,111), 1.1)
        detail(P(330,56).l(331,61), 1)
    }

    private func trousers() {
        shape(P(151,398).c(170,332,383,332,407,392).q(413,427,372,456)
            .q(346,475,197,463).q(150,444,151,398), 0xA2AC49, 1.3)
        shape(P(173,373).q(276,357,383,372).c(425,394,380,464,337,462)
            .l(207,464).c(167,465,138,413,173,373), 0xEAE3DA, 1.15)
        bothSides {
            shape(P(162,400).q(165,426,191,460).l(202,463).l(197,447), 0xB8AF93, 0)
            shape(P(169,377).c(143,403,189,451,198,454).q(205,457,213,446)
                .l(263,449).q(275,451,277.5,421).q(255,389,240,381), 0xEFE7DE, 1.12)
            detail(P(229,418).l(240,426), 0.95, 0x554740)
            detail(P(269,432).l(275,445), 0.9, 0x473B34)
            shape(P(207,458).q(207,432,242,436).q(257,436,262,449)
                .q(275,448,274,465).l(275,484).q(273,498,230,497)
                .c(195,498,188,491,207,458), 0x201E1E, 1.2)
            shape(P(207,458).c(206,446,254,444,256,455).q(258,464,252,462)
                .q(234,454,210,461).q(207,462,207,458), 0xA6B23A, 1)
            shape(P(197,478).c(208,484,219,470,246,476).q(266,485,271,480)
                .l(275,475).c(282,498,249,497,210,495).q(194,495,197,478), bone, 1.1)
            shape(P(205,495).q(235,487,258,495).q(230,499,205,495), 0x100F0E, 0)
            detail(P(270,479).l(271,490), 0.95)
        }
        detail(P(261,397).q(270,401,274,402), 0.95, 0x6B5D52)
        detail(P(279,401).l(279,409), 0.95, 0x6B5D52)
        detail(P(277,397).l(269,390), 1, 0x6B5D52)
    }

    private func hoodie() {
        // Lined hood, with the dark T-shirt visible between the zipper halves.
        shape(P(215,235).l(216,205).q(274,184,340,205).l(336,235), bone, 1.2)
        shape(P(243,204).q(250,229,277,245).q(307,223,311,203), 0x23201E, 1)
        shape(P(254,198).l(252,217).q(279,232,301,217).l(298,198), 0xDCB9A8, 1.1)
        shape(P(244,219).q(277,234,311,217).l(298,265).l(306,384)
            .q(276,394,250,383).l(256,276), 0x171515, 1.15)
        detail(P(258,223).q(278,233,297,222), 1.1, 0x080707)
        shape(P(274,270).l(280,272).l(282,268).l(286,272).l(286,285)
            .l(279,284).l(277,294).l(272,294), 0xECE7DD, 0)
        detail(P(280,297).l(284,292), 2.8, bone)
        detail(P(270,310).q(281,307,284,301).l(281,308).l(285,310)
            .l(271,316).q(288,312,285,319).l(271,326).l(289,326), 3.2, bone)
        shape(P(259,331).l(295,330).l(297,334).l(259,334), 0xE8E4DA, 0)
        detail(P(264,370).q(273,375,283,372), 1.05, 0x100F0E)
        bothSides {
            shape(P(190,276).c(204,228,213,222,259,248).q(271,255,265,310)
                .q(259,365,265,383).q(240,392,189,368).l(192,336), cloth, 1.25)
            shape(P(232,280).q(231,307,243,311).l(249,332).l(257,361)
                .l(258,385).l(204,374).l(205,317), 0x514F38, 0)
            detail(P(233,314).q(244,318,254,319), 0.9)
            shape(P(231,204).q(267,229,264,250).q(213,223,199,244)
                .q(196,226,212,218).l(214,209), bone, 1.1)
            detail(P(212,218).q(219,218,226,221), 0.85, 0x564A40)
            shape(P(249,240).q(251,238,253,241).l(251,302)
                .q(250,308,246,304).l(247,246).q(247,241,249,240), 0xEBE4DA, 1)
            shape(P(246,302).l(251,302).l(251,308).q(247,311,246,307), 0xDFDACF, 0.9)
        }
        shape(P(263,252).q(277,250,276,260).q(274,312,267,348)
            .q(265,370,269,382).l(259,385).q(253,368,261,322)
            .q(266,271,263,252), 0xA4AB40, 1.05)
        detail(P(271,258).q(271,280,268,303), 0.8, 0xCAD16B)
        detail(P(291,264).q(285,299,293,349).q(296,373,292,383), 1.3)
        shape(P(309,272).q(316,270,325,270).q(328,276,326,281)
            .q(317,283,309,282), 0xACB547, 1, line: 0x48432E)
    }

    // Mirror the shoulder construction only. Each hand retains its own finger contours.
    private func arm(right: Bool, overKeys: Bool) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let hand = right ? pose.right : pose.left
        let sign: CGFloat = right ? -1 : 1
        if right {
            ctx.translateBy(x: 555, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        ctx.translateBy(x: sign * pose.shoulder.x, y: pose.shoulder.y)
        let dx = sign * (hand.x - pose.shoulder.x)
        let dy = hand.y - pose.shoulder.y
        let angle = sign * hand.roll
        // Bend both sections around a shared, full-width elbow. A horizontal
        // reach or a returning wrist must never invert the sleeve outline.
        let reach = max(0, -dx)
        let shoulder = CGPoint(x: 212, y: 260)
        let elbow = CGPoint(x: 190 + 0.46 * dx - 0.09 * reach + 0.14 * dy,
                            y: 340 + 0.38 * dy - 0.105 * reach)
        let wrist = CGPoint(x: 219 + dx, y: 360 + dy)
        let upper = LimbSpan(shoulder, 24, elbow, 37)
        let fore = LimbSpan(elbow, 37, wrist, 29)
        // Ink the outside only. Fabric and the elbow fold cover the join.
        for span in [upper, fore] {
            ctx.addPath(span.path)
            ctx.setStrokeColor(rgb(ink))
            ctx.setLineWidth(2.4)
            ctx.strokePath()
        }
        ctx.addPath(upper.path)
        ctx.setFillColor(rgb(cloth))
        ctx.fillPath()
        upper.paint(in: ctx) {
            let h = upper.length
            shape(P(-21,1).q(-16,-3,-10,0).l(-13,h*0.57)
                .l(-28,h*0.78).q(-27,h*0.31,-21,1),0x242327,1.05)
            detail(P(1,0).q(14,h*0.16,24,h*0.5),1.05)
            shape(P(25,h*0.24).q(14,h*0.63,22,h+10)
                .l(43,h+30).l(40,1),0x45432E,0,alpha:0.38)
        }
        ctx.addPath(fore.path)
        ctx.setFillColor(rgb(cloth))
        ctx.fillPath()
        wash(fore.path,elbow.x-10,elbow.y-12,53,color:0xA19B70,strength:0.25)
        wash(fore.path,elbow.x+5,elbow.y+41,39,color:0x282519,strength:0.42)
        // The crease belongs to the upper sleeve, not to the rotating cuff.
        upper.paint(in: ctx) {
            let y = upper.length - 26
            detail(P(-13,y).q(6,y-13,34,y+6),1)
            detail(P(-2,y-13).q(11,y-12,21,y-3),0.9)
        }
        ctx.translateBy(x: dx, y: dy)
        if overKeys && dy > -16 {
            oval(222, right ? 383 : 387,29,6,0x241C14,0.21*(1-hand.lift))
        }
        ctx.translateBy(x: 222, y: 360)
        ctx.rotate(by: angle)
        ctx.translateBy(x: -222, y: -360)
        shape(P(195,382).c(174,369,194,328,229,338).q(248,345,248,365)
            .l(230,375).q(205,388,195,382), 0x232124, 1.25)
        ctx.translateBy(x: 222, y: 360)
        ctx.scaleBy(x: 1 + hand.lift*0.045, y: 1 - hand.lift*0.09 + hand.curl*0.075)
        ctx.translateBy(x: -222, y: -360)
        if hand.lift > 0.36 {
            let both = min(pose.left.lift,pose.right.lift)
            raisedHand(curl: (hand.lift - 0.36)/0.64, palm: both)
            return
        }
        if right {
            ctx.translateBy(x: 555, y: 0)
            ctx.scaleBy(x: -1, y: 1)
            rightHand()
        } else {
            leftHand()
        }
    }

    // The upper cells show a curled wrist. When both hands lift, the pads turn
    // towards the viewer and the thumbs open, as in the lower-left cell.
    private func raisedHand(curl: CGFloat, palm: CGFloat) {
        let turn = curl * palm
        let base = 368 - 5*turn
        fillPalm(base, turn)
        let fingers: [(CGFloat,CGFloat,CGFloat)] = [(202,17,7),(214,21,0),(226,22,-2),(238,19,1)]
        for (index, finger) in fingers.enumerated() {
            let (x,length,stagger) = finger
            let y = base - 3 + stagger * turn
            let bottom = y + length - 13*curl - 8*turn
            let top = y - 3*curl - 11*turn
            let drift = (CGFloat(index) - 1.3) * 1.35 * curl
            let pad = P(x-6,y).q(x-6,top-4,x-1,top-4)
                .q(x+6,top-5,x+6,y).l(x+6+drift,bottom)
                .c(x+5+drift,bottom+7,x-4+drift,bottom+7,x-6+drift,bottom)
            shape(pad,skin,0)
            if turn > 0.03 {
                detail(P(x-6,y).q(x-7,top-4,x-1,top-4).q(x+6,top-5,x+6,y),1.1,ink,alpha:turn)
            }
            detail(P(x-6,y).l(x-6+drift,bottom)
                .c(x-4+drift,bottom+7,x+5+drift,bottom+7,x+6+drift,bottom).l(x+6,y),1.12)
        }
    }

    private func fillPalm(_ base: CGFloat, _ turn: CGFloat) {
        shape(P(196,base).c(195,341,233,338,245,356)
            .c(249,361,265+turn*3,376,254,378).q(250,379,242,373)
            .q(220,378+turn*7,199,371).q(194,370,196,base),skin,1.15)
    }

    private func leftHand() {
        shape(P(241,357).c(249,362,261,384,249,382).l(239,380), skin, 1.1)
        shape(P(195,369).c(193,345,234,337,245,361).q(248,367,246,385)
            .c(244,391,235,388,235,383).l(233,372).q(235,392,228,391)
            .q(223,391,222,386).q(219,394,213,390).q(210,388,208,382)
            .q(211,391,203,389).q(196,387,195,369), skin, 1.23)
        detail(P(206,369).l(209,383), 1.1)
        detail(P(218,365).q(220,372,222,386), 1.12)
        detail(P(231,363).q(233,367,233,372), 1.15)
    }

    private func rightHand() {
        shape(P(314,354).q(307,360,302,374).q(299,382,311,379), skin, 1.12)
        shape(P(308,378).q(305,345,333,344).c(356,340,373,361,357,380)
            .q(350,387,345,380).l(348,370).c(345,391,330,391,331,379)
            .q(326,390,319,382).q(308,388,308,378), skin, 1.23)
        detail(P(319,382).q(318,367,324,357), 1.1)
        detail(P(330,381).q(331,367,336,360), 1.13)
        detail(P(348,370).l(348.6,364), 1.12)
    }
}
