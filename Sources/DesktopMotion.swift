import AppKit

extension DesktopRest {
    // A fixed-size bowl and a resizable pet meet at the food/water surface.
    // Preserve the old approach distances for other rigs and the small demo.
    func feedingDistance(water: Bool) -> CGFloat {
        let id = CatSettings.shared.customPetID
        guard keyboard != nil, id == XiaoheiVector.petID || id == VectorCatSkin.siamese.rawValue else {
            return (water ? 46 : 43) * reach
        }
        return (water ? 24 : 8) + 59 * actorScale
    }

    // Only the active activity owns this frame. An outgoing session can remain
    // alive while its prop finishes animating or is being put away.
    func resolvePose() -> CatRenderer.WalkerPose {
        let t = time
        let reduced = pond.reduced
        // Furniture stays at its own size when the user resizes the cat.
        func target(_ view: NSView, _ point: P, _ facing: CGFloat) -> P? {
            guard let window = view.window else { return nil }
            let hit = window.convertPoint(toScreen: view.convert(point, to: nil))
            let scale = keyboard == nil ? 0.49 : actorScale
            return P(x: (hit.x - position.x) * facing / scale, y: (position.y - hit.y) / scale)
        }
        var action: CatRenderer.WalkerPose?
        switch phase {
        case .home: return pond.stationPose(t)
        case .inBed:
            var pose = CatRenderer.WalkerPose(pose: .curl, phase: 0, facing: -1, air: 0,
                time: t, blink: nap.asleep, curl: nap.curl, asleep: nap.asleep)
            if !reduced && nap.asleep && pond.store.profile.upgraded("bed") {
                let roll = max(-1, min(1, -4 * cos(nap.t * .pi / 6)))
                pose.turnScale = roll
                pose.facing = roll < 0 ? -1 : 1
            }
            return pose
        case .playing: action = activeToy?.chase?.pose(at: t, reduced: reduced)
        case .butterfly: action = garden?.visit?.pose(time: t, reduced: reduced)
        case .eating:
            action = dish?.pose
            if let dish, action?.pose != .pawShake {
                action?.muzzleTarget = target(dish.view, point(132 - 8*dish.facing, 203), dish.facing)
            }
        case .onTree: action = tree?.trip?.pose(t, reduced: tree?.reduced ?? reduced)
        case .teasing: action = wand?.chase?.pose(t, reduced: reduced)
        case .scratching: action = scratch?.visit?.pose(t)
        case .inTunnel: action = tunnel?.trip?.pose(t)
        case .drinking:
            action = fountain?.session?.pose(t)
            if let fountain {
                action?.muzzleTarget = target(fountain.view, point(108 - 24*fountain.facing, 127), fountain.facing)
            }
        case .inLitter: action = litter?.visit?.pose(t)
        case .toBed, .toDish, .toTree, .toScratch, .toTunnel, .toFountain, .toLitter, .returning:
            action = nil
        }
        return action ?? CatRenderer.WalkerPose(pose: running ? .run : .walk, phase: stride,
            facing: direction, air: 0, time: t, blink: false)
    }
}

// Foot planting is simulation state. Drawing a hover mask, taking a snapshot,
// or repainting a window must never advance it a second time.
struct DesktopMotion {
    private var contacts: XiaoheiContacts?
    private var lastPosition: P?
    private var previousTime: Double = 0
    private var cycles: CGFloat = 0
    private var gallop: CGFloat = 0
    private(set) var pose: CatRenderer.WalkerPose?
    mutating func update(_ rest: DesktopRest, attached: Bool) {
        var next = rest.resolvePose()
        let moving = !attached && !rest.pond.reduced && (next.pose == .walk || next.pose == .run)
        if moving && CatSettings.shared.customPetID == VectorCatSkin.siamese.rawValue {
            // Accumulate travel in the rig's own units, including chases.
            // Distances are independent of monitor density and window rounding.
            let dt = rest.pond.now - previousTime
            if let lastPosition, dt >= 0, dt < 0.25 {
                let d = hypot(rest.position.x-lastPosition.x, rest.position.y-lastPosition.y)
                if dt > 0 {
                    let target = ease((d/dt - 175)/230)
                    gallop += (target - gallop) * (1 - exp(-dt*15))
                    let stride = RoamDirector.walkStride + (RoamDirector.runStride-RoamDirector.walkStride)*gallop
                    cycles += d / (rest.actorScale*stride)
                }
            } else {
                cycles = 0
                gallop = next.pose == .run ? 1 : 0
            }
            lastPosition = rest.position
            previousTime = rest.pond.now
            next.phase = 2 * .pi * cycles
            next.pose = gallop > 0.125 ? .run : .walk
            next.runBlend = gallop
            next.moveBlend = 1
        } else {
            lastPosition = nil
        }
        if !attached, !rest.pond.reduced, CatSettings.shared.customPetID == XiaoheiVector.petID,
           next.pose == .walk || next.pose == .run {
            if contacts == nil { contacts = XiaoheiContacts() }
            pose = contacts?.update(next, origin: point(rest.position.x, -rest.position.y), scale: rest.actorScale)
        } else {
            contacts = nil
            pose = next
        }
    }
}

enum DesktopPetArt {
    static func draw(_ pose: CatRenderer.WalkerPose, feet: P, scale: CGFloat, in ctx: CGContext,
                     anchor: P = CatRenderer.walkerFeet) {
        // No notebook transparency group or luminous sticker outline on the desktop.
        ctx.saveGState()
        defer { ctx.restoreGState() }
        var pose = pose
        pose.desktopActor = true
        ctx.translateBy(x: feet.x - anchor.x * scale, y: feet.y - anchor.y * scale)
        ctx.scaleBy(x: scale, y: scale)
        CatRenderer.drawing(as: nil) {
            if CatSettings.shared.customPetID == VectorCatSkin.siamese.rawValue {
                DesktopSiamesePaints.draw {
                    if !SiameseFurniture.draw(pose, in: ctx) { CatRenderer.drawWalker(in: ctx, pose: pose) }
                }
            } else {
                CatRenderer.drawWalker(in: ctx, pose: pose)
            }
        }
    }
}

// The rod crosses two transparent windows. Its handle lives with the paws,
// while the flexible tip and line live in the pond's coordinate space.
struct FishingGrip {
    let base, join, tip, bend: P
    let reel, lift: CGFloat
    let scale: CGFloat
    init(_ cast: HomeCast, feet: P, scale: CGFloat, reduced: Bool) {
        self.scale = scale
        reel = reduced ? 0 : cast.progress
        let twitch: CGFloat
        if reduced { twitch = 0 }
        else {
            switch cast.phase {
            case .nibble: twitch = sin(cast.phaseTime * 28) * 0.32
            case .bite: twitch = -0.56 + sin(cast.phaseTime * 26) * 0.2
            default: twitch = sin(cast.elapsed * 2.3) * 0.09
            }
        }
        lift = ease(reel * 1.8) + twitch
        base = point(feet.x - 12 * scale, feet.y - (18 + 3 * lift) * scale)
        join = point(feet.x + (39 - 9 * lift) * scale, feet.y - (41 + 18 * lift) * scale)
        tip = point(307 - 54 * reel, 101 - 43 * reel - 12 * twitch)
        bend = point(join.x + (tip.x - join.x) * 0.55, min(join.y - 10, tip.y - 5) - 9 * lift)
    }

    func drawRod(_ art: WaterArt) {
        art.line(join, tip, bend, 0x573428, 4.2)
        art.line(join, tip, bend, 0xffca68, 2.2)
    }

    func drawPaws(_ art: WaterArt) {
        let c = art.c
        if CatSettings.shared.customPetID == VectorCatSkin.siamese.rawValue {
            // The Siamese rig already supplies both forelegs and wrist gear.
            // The handle passes behind the toes at each grip.
            func at(_ u: CGFloat) -> P { point(base.x + (join.x-base.x)*u, base.y + (join.y-base.y)*u) }
            for (a,b): (CGFloat,CGFloat) in [(0,0.17),(0.35,0.60),(0.78,1)] {
                art.line(at(a), at(b), at((a+b)/2), 0x573428, 4.4 * scale)
                art.line(at(a), at(b), at((a+b)/2), 0xffc864, 2.3 * scale)
            }
            return
        }
        let look = CatRenderer.walkerLook
        let palette = CatRenderer.walkerPalette(coat: look.coat, eyeTheme: look.eye)
        let black = CatSettings.shared.customPetID == XiaoheiVector.petID
        let fur = black ? XiaoheiStudio.Stride.nearInk : palette.legs
        let paw = black ? fur : palette.paws
        let edge = black ? A.color(0x746151) : palette.outline
        func grip(_ u: CGFloat) -> P {
            point(base.x + (join.x - base.x) * u, base.y + (join.y - base.y) * u)
        }
        c.saveGState()
        defer { c.restoreGState() }
        c.setLineCap(.round)
        for side: CGFloat in [1, -1] {
            let wrist = grip(side > 0 ? 0.69 : 0.26)
            for outline in [true, false] {
                c.setStrokeColor((outline ? edge : fur).cgColor)
                c.setLineWidth((outline ? 14 : 12.4) * scale)
                c.move(to: point(base.x + (12 + side * 10) * scale, base.y - 22 * scale))
                c.addQuadCurve(to: wrist, control: point(wrist.x - 6 * scale, wrist.y + 6 * scale))
                c.strokePath()
            }
        }
        art.line(base, join, grip(0.5), 0x573428, 6 * scale)
        art.line(base, join, grip(0.5), 0xffc864, 3.4 * scale)
        for u: CGFloat in [0.26, 0.69] {
            let p = grip(u)
            c.setStrokeColor(edge.cgColor)
            c.setFillColor(paw.cgColor)
            c.setLineWidth(0.9 * scale)
            c.addEllipse(in: oval(p.x, p.y, 8 * scale, 7.6 * scale))
            c.drawPath(using: .fillStroke)
            c.move(to: point(p.x + 2 * scale, p.y + 7 * scale))
            c.addLine(to: point(p.x + scale, p.y + 4 * scale))
            c.strokePath()
        }
    }
}

// Furniture poses use the side-view joints and dress of the walking cat.
// This adapter runs only in DesktopPetArt, never on the keyboard or in visits.
enum SiameseFurniture {
    static let padScale: CGFloat = 0.59
    static let unit = VectorCatRig.walkerScale / SiameseRun.units
    typealias Pose = CatRenderer.WalkerPose

    static func frame(_ p: Pose) -> SiameseActionFrame {
        var f = SiameseActionFrame.walkSupport
        let b = p.beat
        let sway = sin(p.time * 2.1)
        f.glance = 0.83
        f.blink = b.blink
        f.head.y += 3*sway
        f.tail(1, point(206,270), point(253,89+14*sway), point(316,132+25*sin(p.time*2.1-0.6)))
        switch p.contact {
        case .eating, .drinking:
            let water = p.contact == .drinking
            let target = p.muzzleTarget ?? point(59,-14)
            // In head art space the mouth is at (306,364), with the neck
            // pivot at (397,374). Solve the contact in the feet coordinate
            // system, accounting for the 1/2 scale used by SiameseRunArt.
            let angle: CGFloat = water ? -0.74 : -0.64
            let lip = point(-45.5,-5).applying(CGAffineTransform(rotationAngle: angle))
            let x = -min(66,max(45,target.x))/unit - lip.x + (water ? 5 : 0)
            let y = 470 + max(-36, min(-6, target.y))/unit - lip.y - (water ? 27 : 4)
            let lower = b.dip
            f.spine(b.lean, point(-179,234), point(-117,312), point(-2,293), point(84,270), -0.28)
            f.head.x += (x - f.head.x)*lower
            f.head.y += (y - f.head.y)*lower
            f.head.y += 9*b.chew - 23*b.swallow - 12*b.rest
            if water { f.head.y -= lower * 4 * (1-p.lap) }
            f.pitch += (angle-f.pitch)*lower + 0.065*b.chew + 0.15*b.swallow
            f.front.toward(.init(-64,384,-99,433,-113,455),b.lean)
            if p.pose == .pawShake {
                let pad = point(f.head.x + lip.x - 4, f.head.y + lip.y + 30)
                f.front.toward(.init(-68,392,pad.x+60,pad.y+48,pad.x,pad.y),lower)
            }
            f.farFront.toward(.init(-118,377,-132,435,-142,448),b.lean)
            f.tail(b.lean, point(192,251), point(279,211+16*sway), point(315,289+24*sway))
        case .scratching, .burying:
            let sand = p.contact == .burying
            let near = XiaoheiStudio.Stroke(p.phase, near: true, sand: sand)
            let far = XiaoheiStudio.Stroke(p.phase, near: false, sand: sand)
            let rock = sin(2*p.phase-0.7)
            let load = near.load-far.load
            let stretch = p.scratchStretch
            f.spine(stretch, point(-164+11*rock, (sand ? 310 : 279)+7*load),
                    point(-86+13*rock,340+9*load),point(6,285+5*rock),
                    point(86+5*rock,222), sand ? -0.61 : -0.39)
            f.tail(stretch, point(208,214), point(146,36+20*sway), point(249,77+18*sway))
            // Clamp the rear pads on the board; alternate extension and
            // recovery of the forefeet. The visible claw marks use this clock.
            func rake(_ step: XiaoheiStudio.Stroke, far: Bool) -> SiameseChain {
                let toe = -step.x*padScale/unit
                let floor: CGFloat = (far ? 445 : 455) - (sand ? 38 : 26)*step.lift
                return .init((far ? -79 : -38)+13*rock, 384-15*step.lift,
                             toe+25, floor-15-10*step.lift, toe, floor)
            }
            f.front.toward(rake(near,far:false),stretch)
            f.farFront.toward(rake(far,far:true),stretch)
            f.rear.toward(.init(56,320,99,401,86,455),stretch)
            f.farRear.toward(.init(41,314,66,398,57,446),stretch)
        case .squatting:
            f.spine(p.squat, point(-161,239),point(-94,302),point(0,335),point(76,373),-0.10)
            f.rear.toward(.init(29,394,104,438,53,455),p.squat)
            f.farRear.toward(.init(8,387,55,429,11,445),p.squat)
            f.tail(p.squat, point(180,366),point(232,403),point(296,370+9*sway))
            f.blink = p.blink ? 1 : 0
        case .fishing:
            let lift = p.tap
            f.spine(1,point(-66+12*lift,184-17*lift+3*sway),point(-36,264),
                    point(18,326),point(79,379),-0.18+0.32*lift)
            f.rear = .init(45,403,125,440,38,455)
            f.farRear = .init(-2,402,67,440,-9,449)
            f.tail(1,point(194,438),point(241,420),point(265,373+16*sway))
            func hold(_ u: CGFloat, far: Bool) -> SiameseChain {
                let x = (12-(51-9*lift)*u)/unit
                let y = 470-(18+3*lift+(23+15*lift)*u)/unit
                return .init(far ? -86 : 24, 318-19*lift, x+24, y-18, x, y)
            }
            f.front = hold(0.26,far:false)
            f.farFront = hold(0.69,far:true)
        case .none: break
        }
        return f
    }

    static func draw(_ p: Pose, in c: CGContext) -> Bool {
        guard p.contact != .none else { return false }
        let f = frame(p)
        var response = VectorCatRig.response(p)
        response.mirrored = p.facing > 0
        if p.contact == .eating || p.contact == .drinking {
            response.happy = p.beat.blink
            response.chew = max(p.beat.chew, p.lap*0.7)
            let dressed = response.headDetail
            response.headDetail = { g in
                dressed?(g)
                g.saveGState()
                defer { g.restoreGState() }
                g.translateBy(x:306,y:364)
                g.rotate(by:-f.pitch)
                if p.lap > 0.02 {
                    let end = point(-10*p.lap,54*p.lap)
                    g.setLineCap(.round)
                    for (color,width) in [(0xab4549,21.0),(0xff9899,16.0)] {
                        g.setStrokeColor(CatRenderer.rgb(color).cgColor)
                        g.setLineWidth(width*min(1,p.lap*3))
                        g.move(to:.zero)
                        g.addQuadCurve(to:end, control:point(-20,end.y*0.73))
                        g.strokePath()
                    }
                } else if p.beat.morsel > 0.02 {
                    let radius = p.beat.morsel*(18-7*p.beat.chew)
                    g.setFillColor(CatRenderer.rgb(0xffa44d).cgColor)
                    g.fillEllipse(in: oval(-8,9,radius,radius*0.64))
                }
            }
        }
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: CatRenderer.walkerFeet.x, y: CatRenderer.walkerFeet.y)
        c.scaleBy(x:-p.facing*unit, y:unit)
        c.translateBy(x:0,y:-470)
        f.drawLive(in:c,response:response)
        return true
    }
}
