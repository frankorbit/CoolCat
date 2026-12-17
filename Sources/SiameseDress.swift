import AppKit

/// One immutable look per pose. The rig supplies coordinates before the head,
/// shoulder and forearm transforms are restored. Never read local gear for a guest.
struct SiameseDress {
    var accessory: CatAccessory = .none
    var injuries: Set<FightInjury> = []
    var santa = false
    var cap: CGFloat = 0
    var crown: CGFloat = 0
    var headphones: CGFloat = 0
    var sway: CGFloat = 0
    var time: CGFloat = 0

    var active: Bool {
        accessory != .none || !injuries.isEmpty || cap > 0.02 || crown > 0.02 || headphones > 0.01
    }

    init(_ physics: CatPhysics) {
        accessory = CatSettings.shared.accessory
        injuries = MyInjuries.shared.state.current(at: Date())
        santa = physics.capIsSanta
        crown = physics.crownPop.value
        cap = crown < 0.3 ? physics.nightCap.value : 0
        headphones = physics.headphonesOn.value
        time = physics.time
        sway = max(-4, min(4, (physics.headTilt.value - physics.capSway.value) * 32))
    }

    init(_ p: CatRenderer.WalkerPose) {
        accessory = CatRenderer.walkerLook.accessory
        injuries = p.injuries
        santa = p.santaHat
        cap = santa ? 1 : 0
        headphones = p.headphones ? 1 : 0
        time = p.time
    }

    init?(_ card: CatProfile?, time: Double) {
        guard let card, VectorCatSkin.supports(ArenaLibrary.pet(card)) else { return nil }
        accessory = CatAccessory(rawValue: card.accessory) ?? .none
        injuries = Set((card.injuries ?? []).compactMap(FightInjury.init(rawValue:)))
        santa = card.siameseSanta == true
        cap = santa ? 1 : 0
        self.time = CGFloat(time)
        guard active else { return nil }
    }

    // Reuse the gesture rig: these changes move joints, not the keyboard,
    // input hit boxes, or the contact point of a simulated keystroke.
    func protect(typing: inout SiameseTyping.Pose, stretch: inout SiameseStretch.Pose,
                 knead: inout SiameseKnead.Pose) {
        if injuries.contains(.bodyWound) {
            stretch.bow *= 0.53
            stretch.hips *= 0.64
            stretch.press *= 0.38
            stretch.near *= 0.86
            stretch.far *= 0.86
            knead.rock *= 0.72
        }
        if injuries.contains(.limp) {
            typing.left.pressure *= 0.35
            stretch.near *= 0.75
            stretch.press *= 0.57
            knead.left.offset.y -= 23 * knead.left.pressure
            knead.left.pressure *= 0.22
            knead.left.glow *= 0.3
            knead.rock = 0.62 * knead.rock + 0.33 * knead.stand
        }
    }

    // Reserve different moments for each reflex so stacked injuries cannot
    // claim the same paw. Input and regular idle actions take precedence.
    func rest(at age: CGFloat, reaction r: inout SiameseIdle.Interaction,
              look: inout SiameseLookAround.Pose) {
        guard !injuries.isEmpty, age > 0, r.foot == nil else { return }
        let t = age.truncatingRemainder(dividingBy: 16)
        func pulse(_ start: CGFloat, _ length: CGFloat) -> CGFloat {
            let x = max(0, min(1, (t - start) / length))
            let a = min(1, min(x, 1 - x) * 3)
            return a * a * (3 - 2 * a)
        }
        if injuries.contains(.bodyWound) {
            let check = pulse(8.1, 3.8)
            let lick = pulse(9.4, 0.66) + pulse(10.2, 0.63)
            look.attention = check
            look.yaw = 0.86 * check
            look.pitch = 0.64 * check + 0.31 * lick
            look.roll = -0.24 * check + 0.19 * lick
            look.shoulder = 0.86 * check
            look.gazeX = 30 * check
            look.gazeY = 26 * check
            r.shift += 88 * check
            r.drop += 53 * check + 31 * lick
            r.tongue = lick
            r.eyes = 0.68 * lick
        }
        if injuries.contains(.headBandage) {
            let dizzy = pulse(12.8, 2.3)
            r.roll += 0.115 * dizzy * sin(6 * t)
            r.drop += 19 * dizzy
        }
        let feel = injuries.contains(.bump) ? pulse(1.7, 2.55) : 0
        let rub = injuries.contains(.blackEye) ? pulse(5.1, 2.1) : 0
        let reach = max(feel, rub)
        guard reach > 0 else { return }
        r.gaze = CGPoint(x: -7 * reach, y: -11 * feel)
        r.drop += (injuries.contains(.limp) ? 26 : 76) * reach
        r.roll -= 0.25 * reach
        r.eyes = 0.47 * rub
        // A tender wrist stays down. Keep the glance and head dip only.
        guard !injuries.contains(.limp) else { return }
        r.touchFace = true
        r.left = reach
        r.leftTarget = CGPoint(x: (feel > 0 ? 291 : 284) + 12 * sin(t * 9), y: feel > 0 ? 417 : 546)
    }

    private var lid: CGFloat { injuries.contains(.headBandage) ? 0.28 + 0.07 * sin(time * 2.4) : 0 }
    private var bruise: CGFloat { injuries.contains(.blackEye) ? 0.60 + 0.07 * sin(time * 3.7) : 0 }

    func expression(_ r: inout SiameseIdle.Interaction) {
        guard active else { return }
        r.leftLid = max(lid, bruise)
        r.rightLid = lid
        if injuries.contains(.headBandage) {
            r.drop += 16 + 5 * sin(time * 2.4)
            r.roll -= 0.074
        }
        if injuries.contains(.bodyWound) {
            r.squash += 0.035
            r.sway -= 9
        }
        if injuries.contains(.swollenFace) {
            r.cheek = 1
            r.roll -= 0.07 * r.chew
            r.rightLid = max(r.rightLid, 0.14 + 0.21 * r.chew)
        }
        if injuries.contains(.limp) {
            r.sway += 11
            r.press *= 0.45
        }
    }

    func desk(_ r: inout SiameseIdle.Interaction) {
        guard active else { return }
        r.earGear = earWrap(822, 405, 4.7, 1.27)
        r.headGear = { g, left, right, yaw in
            let art = SiameseGear(g: g, look: self)
            art.at(505, 460, 6.8, 0.318) {
                let l = g.convertToUserSpace(left), h = g.convertToUserSpace(right)
                art.head(l, h, near: 10.5, far: 10.5, yaw: yaw, earOnRig: true)
            }
        }
        r.bodyGear = { g, neck, hip in
            let art = SiameseGear(g: g, look: self)
            art.at(neck.x, neck.y, 7.6, -0.025) { art.neck(side: false) }
            art.at(hip.x, hip.y, 2.75) { art.wound() }
        }
        if injuries.contains(.limp) {
            r.wristGear = { g, center, angle in
                let art = SiameseGear(g: g, look: self)
                art.at(center.x, center.y, 2.95, angle) {
                    g.scaleBy(x: 1, y: 0.78)
                    art.wrap()
                }
            }
        }
    }

    // The wrap is clipped in the ear's moving coordinate space. A decoded
    // skill already contains the ear silhouette, so it uses the recorded head.
    private func earWrap(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat, _ angle: CGFloat)
        -> ((CGContext, CGPath) -> Void)? {
        guard injuries.contains(.tornEar) else { return nil }
        return { g, outline in
            let art = SiameseGear(g: g, look: self)
            art.inside(outline) { art.at(x, y, scale, angle) { art.wrap() } }
        }
    }

    func preparePeek(_ art: inout SiamesePeekArt) {
        art.leftLid = max(bruise, lid)
        art.rightLid = lid
        art.earDetail = earWrap(54, -67, 4.2, 0.61)
    }

    func side(_ r: inout SiameseResponse, support: Bool = false, cub: Bool = false, packed: Bool = false) {
        guard active else { return }
        r.earDetail = earWrap(293, 141, 3.42, -0.16)
        r.nearLid = max(bruise, lid)
        r.farLid = max(lid, injuries.contains(.swollenFace) ? 0.19 : 0)
        if injuries.contains(.headBandage) {
            r.nod += 12 + 4 * sin(2.4 * time)
            r.tilt -= 0.055 + 0.035 * sin(time * 2)
        }
        if injuries.contains(.bodyWound) { r.nod += 6 }
        if injuries.contains(.swollenFace) { r.sway += 11 * r.chew }
        let frontal = r.frontal
        r.neckDetail = { g in
            let art = SiameseGear(g: g, look: self)
            art.at(405, 399, -4.1, -0.27, flipped: true) { art.neck(side: true) }
        }
        r.headDetail = { g in
            let art = SiameseGear(g: g, look: self)
            art.at(366, 283, -4.1, flipped: true) {
                let l = CGPoint(x: -10.5 - 6 * frontal, y: 2.5 - 1.4 * frontal)
                let h = CGPoint(x: 22 - 5.6 * frontal, y: -1.2 + 1.4 * frontal)
                art.head(l, h, near: 13 - frontal, far: 8.5 + 2 * frontal, side: true, earOnRig: !packed)
            }
        }
        if injuries.contains(.bodyWound) || injuries.contains(.limp) {
            r.bodyDetail = { g, hip, wrist, joint, unit in
                let art = SiameseGear(g: g, look: self)
                // The side-view thigh is narrower than the seated haunch.
                // Size the scratches and plaster together, independently of the wrist.
                art.at(hip.x, hip.y, unit * 0.66) { art.wound() }
                if injuries.contains(.limp) {
                    let angle = atan2(joint.x - wrist.x, wrist.y - joint.y)
                    art.at(wrist.x, wrist.y, unit, angle) { art.wrap() }
                    if support {
                        if cub { art.cubCrutch(at: wrist, facingRight: frontal > 1) }
                        else { art.crutch(at: wrist) }
                    }
                }
            }
        }
    }

    // Project the recorded rig into the same mirrored mat as the decoded frame.
    func drawPack(_ row: [Int], in art: SiameseArenaArt) {
        func point(_ i: Int) -> CGPoint {
            CGPoint(x: CGFloat(row[i]) / 10, y: CGFloat(row[i + 1]) / 10)
        }
        var response = SiameseResponse()
        side(&response, packed: true)
        let g = art.g, scale = CGFloat(row[8]) / 1000, head = point(0)
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: art.layout.center.x, y: art.layout.center.y)
        g.scaleBy(x: art.facing * art.layout.unit, y: art.layout.unit)
        response.bodyDetail?(g, point(2), point(4), point(6), scale)
        g.translateBy(x: head.x, y: head.y)
        g.scaleBy(x: -scale, y: scale)
        g.rotate(by: CGFloat(row[9]) / 1000)
        g.scaleBy(x: 0.5, y: 0.5)
        g.translateBy(x: -397, y: -374)
        response.neckDetail?(g)
        response.headDetail?(g)
    }

    func peekWrist(_ g: CGContext) {
        guard injuries.contains(.limp) else { return }
        let art = SiameseGear(g: g, look: self)
        art.at(0,-43,1.9) { art.wrap() }
    }

    func peekChest(_ g: CGContext) {
        let art = SiameseGear(g: g, look: self)
        art.at(0,124,5) { art.neck(side: false) }
    }

    func peek(_ g: CGContext, turn: CGFloat) {
        let art = SiameseGear(g: g, look: self)
        art.at(0, 0, 5.2) {
            let x = turn * 5
            art.head(.init(x: -15.8 + x, y: 0), .init(x: 15.8 + x, y: 0), near: 11, far: 11, earOnRig: true)
        }
    }
}

/// Head space is centred between the eyes with a half-width of 38 units.
/// Leg space is relative to the rotating wrist, with +y towards the toes.
private struct SiameseGear: SiameseInk {
    let g: CGContext
    let look: SiameseDress
    func at(_ x: CGFloat, _ y: CGFloat, _ scale: CGFloat = 1, _ angle: CGFloat = 0,
            flipped: Bool = false, _ draw: () -> Void) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: x, y: y)
        g.rotate(by: angle)
        g.scaleBy(x: scale, y: flipped ? abs(scale) : scale)
        g.setLineCap(.round)
        g.setLineJoin(.round)
        draw()
    }

    func head(_ left: CGPoint, _ right: CGPoint, near: CGFloat, far: CGFloat,
              side: Bool = false, yaw: CGFloat = 0, earOnRig: Bool = false) {
        let hurt = look.injuries
        let brow = look.cap > 0.02 || look.crown > 0.02
        if hurt.contains(.blackEye) {
            // Keep the blue iris readable. The plum colour lives mostly on
            // the lid and the crescent underneath it.
            glow(left.x, left.y - 6, near * 1.55, 13, 0xae6abb, 0.72)
            glow(left.x, left.y + 7, near * 1.38, 6, 0x823c7a, 0.84)
            stroke(path(left.x - near, left.y + 4)
                .arcTo(left.x, left.y + 12, left.x + near * 0.8, left.y + 5), 0x682c5c, 1.25, 0.8)
        }
        if hurt.contains(.swollenFace) {
            let x = side ? right.x + 2 : 23 + yaw * 4
            let size: CGFloat = side ? 0.85 : 1 - 0.16 * max(0, yaw)
            at(x, max(13, right.y + 13), size) {
                let puff = path(-14, 3).curve(-12,-10,-2,-11,7,-10)
                    .curve(19,-8,17,8,6,11).curve(-4,14,-12,10,-14,3)
                glow(-4,2,19,14,0xdc7f68,0.73)
                inside(puff) {
                    let stops = [color(0xc57360, 0), color(0xf19979, 0.92),
                                 color(0xf8a986), color(0xd17a68), color(0x985058)]
                    let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                          colors: stops as CFArray, locations: [0,0.34,0.55,0.82,1])!
                    g.drawLinearGradient(ramp, start: CGPoint(x: -13,y: -4), end: CGPoint(x: 11,y: 10),
                                         options: [.drawsAfterEndLocation])
                }
                inside(puff) {
                    glow(4,2,12,10,0xe67578,0.68)
                    stroke(path(3,-8).arcTo(7,-9,10,-6),0xffd5a8,1.1)
                }
                stroke(path(12,-7).curve(20,3,9,16,-4,11),0x90444c,0.72)
                FightArt.drawPlaster(center: CGPoint(x: 2, y: 0), length: 16, width: 6, angle: -0.59, in: g)
            }
        }
        if !earOnRig && hurt.contains(.tornEar) {
            at(24, -35, 0.37, 0.38) { wrap() }
        }
        if hurt.contains(.headBandage) {
            at(0, brow ? -14 : -19, 1, -0.045) {
                let back = path(-34,4).curve(-28,-9,4,-16,31,-5)
                    .arcTo(36,-1,34,5).arcTo(0,-9,-34,10)
                let front = path(-34,-2).curve(-14,-12,15,-6,34,3)
                    .arcTo(36,7,32,10).curve(14,-1,-9,-6,-34,5)
                for strip in [back,front] {
                    shade(strip,[0xc18e77,0xfff1d6,0xfff9ea,0xf6ddc1,0xbe907e],-34,0,34,0)
                    stroke(strip,0x916555,0.57)
                }
                inside(front) {
                    stroke(path(-34,0).curve(-12,-8,12,-5,34,6),0xd8b99f,0.53)
                    stroke(path(-28,-2).arcTo(-9,-7,7,-3),0xffffff,0.82)
                }
            }
        }
        if hurt.contains(.bump) {
            let covered = brow || hurt.contains(.headBandage)
            let pulse = 0.42 * sin(4.6 * look.time)
            at(covered ? -22 : -9, covered ? -20 : -27, 1, -0.22) {
                glow(0,2,13,7,0xc35343,0.52)
                let swell = path(-9,2).curve(-8,-10-pulse,7,-11-pulse,9,1)
                    .arcTo(0,5,-9,2)
                shade(swell,[0xffbf94,0xf27b61,0xc55949],-5,-6,2,5)
                stroke(path(-8,-1).curve(-5,-9-pulse,3,-9-pulse,7,-4),0xad5948,0.56)
                fill(oval(-2,-4,2,0.85),0xffeee2)
                fill(path(-10,2).to(-5,0).to(-7,2).to(-1,3).to(-9,4),0xffd9b2)
            }
        }
        if look.accessory == .shades {
            glasses(left, right, near: near * (1 - 0.51 * max(0,-yaw)),
                    far: far * (1 - 0.51 * max(0,yaw)))
        }
        if look.headphones > 0.01 { earphones(side: side) }
        if look.crown > 0.02 { crown() }
        else if look.cap > 0.02 { hat() }
        if look.accessory == .bow {
            at(side ? -28 : -27 + 6 * max(0,-yaw), brow ? -25 : -23, 1, -0.45) { bow() }
        }
    }

    func glasses(_ a: CGPoint, _ b: CGPoint, near: CGFloat, far: CGFloat) {
        let frame = 0x281c24
        stroke(path(-36,-6).to(a.x,a.y).arcTo((a.x+b.x)/2,-6,b.x,b.y).to(34,-6),frame,2.1)
        for (p,w) in [(a,near),(b,far)] {
            at(p.x, p.y, 1, -0.055) {
                let lens = path(-w,-6).arcTo(-w-1,-10,0,-10).arcTo(w+1,-10,w,-6)
                    .curve(w,4,w-2,9,0,9).curve(-w+2,9,-w,4,-w,-6)
                glow(0,5,w*1.35,9,0x200e1b,0.54)
                shade(lens,[0x161628,0x475373,0x21243e,0x100f19],-4,-10,3,9)
                inside(lens) {
                    stroke(path(-w,4).to(1,-10),0xbce7ff,3,0.39)
                    stroke(path(-w+4,5).to(5,-10),0xf6ffff,0.9,0.32)
                }
                stroke(lens,frame,1.6)
                stroke(path(-w+1,-7).arcTo(-w+2,-10,w-2,-8),0xffda91,0.67,0.9)
                fill(oval(-w+2,-6,1,0.7),0xffe4ac)
            }
        }
    }

    func bow() {
        glow(0,2,13,9,0x43212b,0.6)
        for sign: CGFloat in [-1,1] {
            at(0,0,sign,flipped:true) {
                let wing = path(0,0).curve(9,-10,12,-6,10,4).arcTo(10,10,0,1)
                shade(wing,[0xffbdba,0xf36681,0xae264e],4,-5,6,6)
                stroke(wing,0x8b2948,0.8)
                stroke(path(2,0).arcTo(6,-2,7,-1),0xa83150,1)
                stroke(path(5,-3).to(8,-4),0xffdfbb,1.2)
            }
        }
        shade(oval(0,0,3.3,3.5),[0xffef9f,0xea8737],0,-2,1,3)
        stroke(oval(0,0,3.3,3.5),0xab4926,0.7)
    }

    func earphones(side: Bool) {
        let on = min(1, look.headphones)
        at(0, -14 * (1 - on)) {
            g.setAlpha(on)
            let arc = path(-36,0).curve(-38,-45,32,-46,35,0)
            stroke(arc,0x332039,4.6)
            stroke(arc,0xbaacc5,1.5)
            for x: CGFloat in (side ? [-34] : [-35,35]) {
                at(x,1,1,x/200) {
                    fill(oval(0,1,8.2,13),0x271e31)
                    shade(oval(0,0,7,11),[0xf5dedc,0x81738b,0x342942],-5,-8,4,10)
                    fill(oval(0,0,5,8.4),0x2c2747)
                    stroke(oval(0,0,4.5,7.4),0x7af9f1,1.3)
                    glow(-1,-4,4,5,0xb8d5ff,0.55)
                }
            }
        }
    }

    func hat() {
        let on = min(1,look.cap)
        at(0,-20 * (1 - on),1,-0.075) {
            g.setAlpha(on)
            glow(0,-18,27,8,0x4d1322,0.65)
            let x = 26 + look.sway + sin(look.time * 1.7) * 1.5
            let fabric = path(-19,-23).curve(-15,-49,7,-55,x,-35)
                .arcTo(19,-36,18,-20).to(-19,-23)
            let colors = look.santa ? [0xff8772,0xda3745,0x8b152c] : [0x8498e8,0x384f9c,0x19204c]
            shade(fabric,colors,-13,-45,10,-22)
            stroke(fabric,look.santa ? 0xa02d35 : 0x282b56,0.8)
            inside(fabric) {
                stroke(path(13,-22).arcTo(11,-35,20,-39),0x260f2c,1.5,0.32)
                if !look.santa {
                    for (a,b): (CGFloat,CGFloat) in [(-10,-32),(3,-40),(7,-30),(-4,-27)] {
                        fill(oval(a,b,1.2,1.2),0xffe497)
                        stroke(path(a,b-2).to(a,b+2),0xfff5cf,0.65)
                    }
                }
            }
            let brim = path(-20,-26).arcTo(-1,-21,18,-26).curve(22,-26,23,-19,19,-18)
                .arcTo(0,-13,-20,-18).curve(-23,-19,-23,-25,-20,-26)
            shade(brim,[0xc5a69b,0xfffbeb,0xfff6e3,0xd8bbac],-21,-25,19,-17)
            stroke(brim,0x9a6561,0.6)
            stroke(path(-17,-25).arcTo(0,-21,17,-25),0xfffef9,1.6)
            shade(oval(x,-35,5.7,5.7),[0xffffff,0xffeed3,0xc49d91],x-2,-39,x+3,-30)
        }
    }

    func crown() {
        let t = min(1.1,look.crown)
        at(0,-21 - 21 * (1 - t),t,0.08) {
            glow(0,1,20,6,0x612d14,0.55)
            let rim = path(-16,-16).to(-7,-8).to(0,-20).to(7,-8).to(16,-16)
                .to(13,0).arcTo(0,4,-13,0).to(-16,-16)
            shade(rim,[0xc36b13,0xffed85,0xf8a11d,0xffdf7a,0xb95116],-16,-14,16,-6)
            stroke(rim,0x924321,0.9)
            stroke(path(-13,-4).arcTo(0,0,13,-4),0xfff8bb,1.4)
            for i: CGFloat in [-1,0,1] {
                fill(oval(i * 16,i == 0 ? -20 : -16,2,2),0xffda5d)
                fill(oval(i*9,-6,2,2.5),i == 0 ? 0xe42f55 : 0x378bcc)
            }
        }
    }

    func neck(side: Bool) {
        let scarf = look.accessory == .scarf
        guard scarf || look.accessory == .bell else { return }
        let w: CGFloat = side ? 31 : 25
        let depth: CGFloat = scarf ? 10 : 5
        let x: CGFloat = side ? 14 : 0
        glow(0,depth+3,w*1.18,10,0x6e2f30,0.55)
        if scarf {
            at(x+4,5,1, -0.21 + 0.06*sin(look.time*3)) {
                let fold = path(-5,0).curve(-8,9,-2,15,-5,24).to(5,24).curve(9,14,2,8,6,0)
                shade(fold,[0x851d30,0xd23b46,0xff735b,0xb02539],-5,4,7,4)
                inside(fold) {
                    for y: CGFloat in [16,20] { stroke(path(-8,y).to(7,y+1),0xffdbaf,2) }
                }
                for i: CGFloat in [-4,-2,0,2,4] { stroke(path(i,23).to(i-1,28),0xbd3040,1.35) }
            }
        }
        let strip = path(-w,-4).arcTo(0,6,w,-4).arcTo(w+2,1,w,depth-4)
            .arcTo(0,depth+7,-w,depth-4).arcTo(-w-2,0,-w,-4)
        shade(strip,[0x762135,0xdd5148,0xff8170,0xd43d3b,0x802237],-w,-1,w,0)
        inside(strip) {
            if scarf {
                var i = -w
                while i < w {
                    stroke(path(i,-5).to(i+1,14),0x8d1e32,0.65,0.32)
                    i += 3.2
                }
            }
            stroke(path(-w,-3).arcTo(0,7,w,-3),0xffbaa0,1.1)
        }
        stroke(strip,0x842839,0.7)
        if !scarf {
            at(x,depth+1,1,0.08*sin(look.time*3)) {
                stroke(oval(0,2,2.1,3.3),0x9c561c,1.4)
                let bell = oval(0,8,5.7,5.8)
                shade(bell,[0xae4715,0xffc235,0xfffcb4,0xf6af1e,0xa54b13],-5,6,6,10)
                stroke(bell,0x9d4e1b,0.65)
                stroke(path(-5.6,7).arcTo(0,9,5.6,7),0xaf521e,1)
                fill(oval(0,10,1.3,1.3),0x542312)
                stroke(path(0,10).to(0,13),0x542312,0.8)
            }
        }
    }

    func wound() {
        guard look.injuries.contains(.bodyWound) else { return }
        glow(0,0,45,29,0xa8493d,0.38)
        for dy: CGFloat in [-24, -14] {
            fill(path(-26,dy+6).arcTo(-14,dy-4,0,dy-4)
                .arcTo(-13,dy+1,-26,dy+6),0xcd5451,0.91)
        }
        FightArt.drawPlaster(center: CGPoint(x: 2, y: 7),length:56,width:21,angle:-0.45,in:g)
    }

    func wrap() {
        // A short occlusion shadow seats the gauze against the fur.
        stroke(path(-18,14).arcTo(-1,20,18,16),0x471f29,3,0.36)
        for i: CGFloat in [-1,0,1] {
            at(0,i*8,1,i*0.095) {
                let layer = path(-21,-6).arcTo(0,-1,21,-6).arcTo(24,1,21,6)
                    .arcTo(0,11,-21,6).arcTo(-24,0,-21,-6)
                shade(layer,[0xb1988d,0xfff4d9,0xffffff,0xdecabb,0xa48578],-22,-1,22,1)
                stroke(layer,0xa37c6b,1)
            }
        }
    }

    // Standing cub uses the run rig, not the walk rig. Its feet are on
    // y = 470 and it turns in camera space without mirroring the context.
    func cubCrutch(at wrist: CGPoint, facingRight: Bool) {
        let side: CGFloat = facingRight ? 1 : -1
        let x = wrist.x + side * 35
        let y = wrist.y - 101
        let foot = x + side * 11
        let floor: CGFloat = 470
        glow(foot, floor - 1, 34, 6, 0x341527, 0.35)
        let shaft = path(x,y).to(foot,floor-8)
        stroke(shaft,0x5d3025,15)
        stroke(shaft,0xd69048,10)
        stroke(path(x-2,y).to(foot-2,floor-11),0xffdfa1,2.5)
        stroke(path(foot,floor-12).to(foot,floor-9),0x4e3331,18)
        let pad = path(x-27,y-6).arcTo(x,y+7,x+27,y-6)
        stroke(pad,0x4a2924,22)
        stroke(pad,0x995847,17)
        stroke(path(x-25,y-8).arcTo(x,y+4,x+25,y-8),0xf4b985,3)
        stroke(path(x+side*5,wrist.y+15).to(wrist.x,wrist.y+15),0x6e4026,11)
    }

    func crutch(at wrist: CGPoint) {
        let x = wrist.x - 40
        let top = wrist.y - 136
        glow(x-26,902,45,9,0x341527,0.38)
        let stick = path(x,top).to(x-26,896)
        stroke(stick,0x5d3025,23)
        stroke(stick,0xcb8341,16)
        stroke(path(x-5,top).to(x-31,890),0xffdfa1,4)
        stroke(path(x-26,886).to(x-28,896),0x4e3331,23)
        let pad = path(x-40,top-7).arcTo(x,top+13,x+40,top-7)
        stroke(pad,0x4a2924,33)
        stroke(pad,0x955946,25)
        stroke(path(x-38,top-12).arcTo(x,top+6,x+37,top-12),0xf4b985,5)
        stroke(path(x-13,wrist.y+26).to(wrist.x-12,wrist.y+24),0x6e4026,17)
    }
}
private extension CGMutablePath {
    func to(_ x: CGFloat,_ y: CGFloat) -> CGMutablePath { addLine(to:CGPoint(x:x,y:y)); return self }
    func arcTo(_ a: CGFloat,_ b: CGFloat,_ x: CGFloat,_ y: CGFloat) -> CGMutablePath {
        addQuadCurve(to:CGPoint(x:x,y:y),control:CGPoint(x:a,y:b)); return self
    }
    func curve(_ a: CGFloat,_ b: CGFloat,_ c: CGFloat,_ d: CGFloat,_ x: CGFloat,_ y: CGFloat) -> CGMutablePath {
        addCurve(to:CGPoint(x:x,y:y),control1:CGPoint(x:a,y:b),control2:CGPoint(x:c,y:d)); return self
    }
}
