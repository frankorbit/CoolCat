import CoreGraphics
import Foundation

/// Shared motion rig for the second-generation vector cats. The original
/// name and default skin remain valid for existing tools and preview scripts.
typealias SiamesePet = VectorCatRig

struct VectorCatRig {
    static let id = VectorCatSkin.siamese.rawValue
    static let desk = CGRect(x: 42, y: 23, width: 276, height: 276)
    var reach = ReachState()
    private var typing = SiameseTyping()
    private var petting = SiamesePetting()
    private var idle: IdleAction?
    private var actionTime: CGFloat = 0
    private var nuzzleStart: CGFloat?
    private var nuzzling = false
    private var lastBusy: CGFloat = 0

    // Wind down the interrupted gesture on its own clock over the incoming strike.
    private struct GestureRelease {
        let action: IdleAction?
        let phase: CGFloat
        let start: CGFloat
        let nuzzlePhase: CGFloat?

        // Only defer a strike while the near paw is away from the keys.
        var returnTime: CGFloat {
            if let nuzzlePhase, SiameseNuzzle().pose(at: nuzzlePhase).lift > 0 { return 0.27 }
            switch action {
            case .lickPaw: return SiameseLickPaw().pose(at: phase).lift > 0 ? 0.28 : 0
            case .patMouse:
                let paw = SiameseIdleMotion(.patMouse).pose(at: phase)
                return paw.reach > 0 || paw.lift > 0 ? 0.35 : 0
            default: return 0
            }
        }
    }
    private var gestureRelease: GestureRelease?

    mutating func press(_ key: PhysicalKey, at time: CGFloat) {
        lastBusy = time
        if idle != nil || nuzzleStart != nil {
            gestureRelease = GestureRelease(action: idle, phase: actionTime, start: time,
                                    nuzzlePhase: nuzzleStart.map { time - $0 })
        }
        typing.press(key, at: time)
        idle = nil
        nuzzleStart = nil
    }

    mutating func update(at time: CGFloat, idle: IdleAction?, age: CGFloat, nuzzle: Bool, stroke: CGPoint?, busy: Bool = false) {
        let point = stroke.map {
            CGPoint(x: ($0.x - Self.desk.minX) * 1254 / Self.desk.width,
                    y: ($0.y - Self.desk.minY) * 1254 / Self.desk.height)
        }
        if petting.sample(point, at: time) { nuzzleStart = nil }
        if nuzzle && !nuzzling { nuzzleStart = time }
        nuzzling = nuzzle
        if let start = nuzzleStart, time - start >= 6.28 { nuzzleStart = nil }
        self.idle = nuzzleStart == nil && point == nil ? idle : nil
        if let release = gestureRelease, time - release.start > 0.72 || self.idle != nil || nuzzleStart != nil || point != nil {
            gestureRelease = nil
        }
        if idle != nil || point != nil || nuzzleStart != nil || busy { lastBusy = time }
        if let idle { actionTime = age / idle.duration * 7.6 }
    }

    // Use the same neck offsets for hit testing and drawing. In particular,
    // a glance toward a scratch moves the head away from its idle centre.
    private func expression(_ physics: CatPhysics, dress: SiameseDress, look: inout SiameseLookAround.Pose)
        -> SiameseIdle.Interaction {
        var r = reactions(physics)
        dress.expression(&r)
        if idle == nil && nuzzleStart == nil && physics.sleepiness < 0.25 && physics.petHeadIntensity < 0.05
            && r.catchFish == nil && !r.drink && r.left <= 0.001 && r.right <= 0.001
            && typing.pose(at: physics.time).attention < 0.05 {
            dress.rest(at: physics.time - lastBusy, reaction: &r, look: &look)
        }
        return r
    }

    static func head(in physics: CatPhysics, skin: VectorCatSkin?, context: CGContext?) -> CGPoint {
        // Use the same transform for low stretches, turns and the return to typing.
        if let skin, skin == .siamese || skin == .tiger, let context,
           let center = physics.siamese.draw(in: context, physics: physics, skin: skin, measureHead: true) {
            return center
        }
        var look = SiameseLookAround.Pose()
        let reaction = physics.siamese.expression(physics, dress: SiameseDress(physics), look: &look)
        return CGPoint(x: 152 + 6 * physics.siamese.petting.current.lean + reaction.shift * pointsPerUnit,
                       y: 123 + 10 * physics.siamese.typing.pose(at: physics.time).attention + reaction.drop * pointsPerUnit)
    }

    static func hitTest(_ point: CGPoint, physics: CatPhysics) -> CatHitZone {
        let center = head(in: physics)
        if hypot((point.x - center.x) / 64, (point.y - center.y) / 56) <= 1 { return .head }
        if CatSettings.shared.customPetID == VectorCatSkin.tiger.rawValue,
           hypot((point.x - 223) / 69, (point.y - 173) / 75) <= 1 { return .body }
        if hypot((point.x - 177) / 65, (point.y - 194) / 63) <= 1 ||
            CGRect(x: 35, y: 238, width: 256, height: 48).contains(point) { return .body }
        return .none
    }

    // Hit tests have no canvas. A one-pixel context supplies the same
    // affine transform stack as the desktop pass, with no paint operations.
    static func head(in physics: CatPhysics) -> CGPoint {
        let skin = VectorCatSkin(petID: CatSettings.shared.customPetID)
        return head(in: physics, skin: skin, context: physics.siamese.headProbe)
    }

    private let headProbe = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)

    // Only used on a fresh, offscreen model. No OS input, keystroke stats or idle director.
    mutating func previewTurn(at time: CGFloat) {
        update(at: time, idle: .lookAround, age: IdleAction.lookAround.duration * 1.8 / 7.6,
               nuzzle: false, stroke: nil)
    }

    @discardableResult
    func draw(in ctx: CGContext, physics: CatPhysics, skin: VectorCatSkin = .siamese,
              paintWristWrap: Bool = true, measureHead: Bool = false) -> CGPoint? {
        let now = physics.time
        let release = skin == .siamese || skin == .tiger ? gestureRelease : nil
        let age = release.map { max(0, now - $0.start) } ?? 0
        let handoff = release?.action == .patMouse || release?.action == .lickPaw
        let elapsed = age * (handoff ? 1.6 : 1.08)
        let t = release.map { $0.phase + elapsed } ?? actionTime
        let gesture = release?.action ?? self.idle
        var glance = SiameseLookAround()
        var yawn = SiameseYawn()
        var stretching = SiameseStretch()
        var kneading = SiameseKnead()
        var licking = SiameseLickPaw()
        var rubbing = SiameseNuzzle()
        if let release {
            glance.interrupt(at: release.phase)
            yawn.interrupt(at: release.phase)
            stretching.interrupt(at: release.phase)
            kneading.interrupt(at: release.phase)
            licking.interrupt(at: release.phase)
            if let phase = release.nuzzlePhase { rubbing.interrupt(at: phase) }
        }
        let dress = SiameseDress(physics)
        var look = gesture == .lookAround ? glance.pose(at: t) : .init()
        var reaction = expression(physics, dress: dress, look: &look)
        dress.desk(&reaction)
        // A non-nil cuff callback also selects the protected forearm geometry.
        // The diagnostic pass can suppress the pigment without moving the arm.
        if !paintWristWrap, reaction.wristGear != nil { reaction.wristGear = { _,_,_ in } }
        let occupied = reaction.catchFish != nil || reaction.drink || reaction.left > 0.01 || reaction.right > 0.01
        let idle = occupied ? nil : gesture
        let motion: SiameseIdleMotion.Action?
        switch idle {
        case .lookAtTail: motion = .lookAtTail
        case .slowBlink: motion = .slowBlink
        case .patMouse: motion = .patMouse
        default: motion = nil
        }
        var pet = petting.current
        pet.eyes = max(pet.eyes, physics.sleepiness, physics.petHeadIntensity)
        if reaction.catchFish != nil || reaction.drink {
            let bites = reaction.bites
            let fish = reaction.catchFish != nil
            let grip = reaction.right
            reaction.prop = { g, point in
                g.saveGState()
                defer { g.restoreGState() }
                g.translateBy(x: point.x, y: point.y)
                let unit = 1 / Self.pointsPerUnit
                g.scaleBy(x: unit, y: unit)
                if fish {
                    CatRenderer.drawFish(in: g, at: .zero, bites: bites, scale: 1.33, angle: 0.05)
                } else {
                    g.setAlpha(grip)
                    g.scaleBy(x: 1.32, y: 1.32)
                    CatRenderer.drawHeldProp(in: g, physics: physics, grip: CGPoint(x: 1, y: 9))
                }
            }
        }
        var typingPose = typing.pose(at: now)
        // A paw already touching the muzzle or mouse must reach the desk
        // before it can strike. Keep key glow, eyes and the free paw live.
        if let release, handoff || release.nuzzlePhase != nil {
            let delay = release.returnTime
            if delay > 0 {
                typingPose.left = typing.returningPaw(at: now, available: release.start + delay)
            }
        }
        var stretch = idle == .stretch ? stretching.pose(at: t) : .init()
        var knead = idle == .knead ? kneading.pose(at: t) : .init()
        if occupied && gesture != nil { look = .init() }
        dress.protect(typing: &typingPose, stretch: &stretch, knead: &knead)
        // A live mouse gesture uses the same articulated leg as the idle mouse pat.
        // Keep the hand occupied for idle arbitration, but draw it only once.
        var pose = motion.map { kind in
            var movement = SiameseIdleMotion(kind)
            if let release { movement.interrupt(at: release.phase) }
            return movement.pose(at: t)
        } ?? SiameseIdleMotion.Pose()
        if reaction.mouseContact != nil {
            pose.reach = reaction.left
            pose.press = reaction.press * pose.reach
            reaction.left = 0
        }
        let rubTime = release?.nuzzlePhase.map { $0 + elapsed } ?? nuzzleStart.map { now - $0 }
        return SiameseIdle.draw(in: ctx, bounds: Self.desk, time: now, skin: skin,
                         typing: typingPose, pet: pet,
                         nuzzle: occupied ? .init() : rubTime.map { rubbing.pose(at: $0) } ?? .init(),
                         yawn: idle == .yawn ? yawn.pose(at: t) : .init(),
                         stretch: stretch,
                         lookAround: look,
                         knead: knead,
                         lick: idle == .lickPaw ? licking.pose(at: t) : .init(),
                         motion: pose,
                         measureHead: measureHead, reaction: reaction, keyboard: CatSettings.shared.keyboardTheme, showLegends: CatSettings.shared.showKeyLegends,
                         keyGlow: physics.keyGlow)
    }
}

extension VectorCatRig {
    typealias Walker = CatRenderer.WalkerPose
    static let walkerScale: CGFloat = 0.78
    // The side rig is ~104 units tall vs ~216 pt at the keyboard. Enlarge the
    // local and visitor panels equally. Keep the 190-unit artwork unchanged.
    static let desktopMagnification: CGFloat = 1.65

    /// Reuse the route's existing displacement and floor. Only the joints are
    /// animated here, never the preview's independent trajectory or scenery.
    @discardableResult
    static func drawWalker(in ctx: CGContext, pose p: Walker, skin: VectorCatSkin = .siamese, holdingBoard: Bool = false) -> CGPoint? {
        let tigerStride = skin == .tiger && p.trick == nil &&
            (p.pose == .stand || p.pose == .walk || p.pose == .run)
        var reaction = response(p, tigerStride: tigerStride)
        reaction.skin = skin
        var lip: CGPoint?
        if p.feedAge != nil || p.trinket != nil {
            let detail = reaction.headDetail
            let frontal = reaction.frontal
            reaction.headDetail = { g in
                detail?(g)
                lip = g.convertToDeviceSpace(CGPoint(x: 304 + 65 * frontal, y: 364 - 3 * frontal))
            }
        }
        let feet = CatRenderer.walkerFeet
        let scale = walkerScale
        let unit = scale / SiameseRun.units
        let direction: CGFloat = p.facing < 0 ? 1 : -1
        let cycles = p.phase / (2 * .pi)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        if p.sink > 0 {
            ctx.clip(to: CGRect(x: 0, y: 0, width: CatRenderer.walkerCanvas.width, height: feet.y))
            ctx.translateBy(x: 0, y: p.sink * 110)
        }
        if p.pose == .peek, let edge = p.peekEdge {
            let start: CGFloat = edge == .bottom ? 0 : (edge == .left ? 3.8 : 6.8)
            let peek = SiamesePeek(at: start + 1.5 + 0.42 * sin(p.time * 1.7), shy: 1 - p.peekReveal)
            ctx.translateBy(x: feet.x, y: edge == .bottom ? feet.y : feet.y - 70)
            ctx.scaleBy(x: 0.185, y: 0.185)
            ctx.rotate(by: peek.orientation)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            let dress = SiameseDress(p)
            var art = SiamesePeekArt(g: ctx, p: peek, skin: skin)
            dress.preparePeek(&art)
            art.draw(
                headDetail: { dress.peek($0, turn: peek.turn) },
                wristDetail: { dress.peekWrist($0) },
                chestDetail: { dress.peekChest($0) })
            return nil
        }
        if p.pose == .climb {
            let wall = CatRenderer.climbAnchor(wallOnRight: p.facing > 0)
            ctx.translateBy(x: wall.x, y: wall.y)
            var frame = SiameseAction.climb.frame(at: 1.15 + cycles.truncatingRemainder(dividingBy: 1) * 1.72)
            // Undo the preview stage fit once. Keep the wall contact as pivot.
            let wallUnit = unit / frame.size
            ctx.scaleBy(x: direction * wallUnit, y: wallUnit)
            // The far pad is at -136 in the unscaled rig. Both pads
            // straddle the wall, with room for the toes inside the panel.
            ctx.translateBy(x: 130 * frame.size, y: -320)
            frame.height = 0
            if skin == .siamese {
                // Stagger the hocks without displacing the gripping pads.
                frame.rear.joint.x += 14
                frame.rear.joint.y -= 12
                frame.farRear.joint.x -= 10
                frame.farRear.joint.y += 9
                frame.waist.x += 6
            }
            protect(&frame, pose: p)
            reaction.mirrored = direction < 0
            frame.drawLive(in: ctx, response: reaction)
            return nil
        }
        var mouth = CGPoint(x: feet.x - direction * 48, y: feet.y - 54)
        let transfer = p.trick.map { min($0.time, $0.kind.duration - $0.time) }
        let landing = p.pose == .land ? (p.landProgress ?? 0.5) : 0
        let supported = (transfer ?? 1) < 0.05 || landing >= 0.95
        if skin == .siamese && (supported || (p.trick == nil &&
            (p.pose == .walk || p.pose == .run || p.pose == .stand))) {
            // One articulated silhouette across the full speed range, including
            // the planted pose at the two ends of a trick or landing.
            var gait = p
            if supported || p.pose == .stand {
                gait.runBlend = 0
                gait.moveBlend = 0
            }
            let step = transition(gait, cycles: cycles, scale: scale, skin: skin)
            let heading = p.turnScale ?? p.facing
            // Both ink passes share the same projected joints. Only the
            // handedness of the facial markings and rim light changes.
            let edge = min(1, abs(heading) / 0.125)
            let opposite = edge < 0.005 ? 0.5 : 0.5 * (1 - edge * edge * (3 - 2 * edge))
            ctx.mixSiameseInk(opposite, first: {
                SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: heading,
                                   time: p.time, pose: step, response: reaction)
            }, second: {
                SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: heading < 0 ? 1 : -1,
                                   time: p.time, pose: step.reflected(), response: reaction)
            })
            mouth = CGPoint(x: feet.x + direction * (step.head.x - 25) * unit,
                            y: feet.y + (step.head.y - 400) * unit)
        } else if skin == .siamese && p.trick == nil && [.crouch, .air, .land].contains(p.pose) {
            let preparation = p.crouchProgress ?? 0.5
            let t: CGFloat
            if p.pose == .air {
                t = SiameseJump.takeoff + p.air * (SiameseJump.touchdown - SiameseJump.takeoff)
            } else if p.pose == .crouch {
                t = 0.25 + preparation * (SiameseJump.takeoff - 0.25)
            } else {
                t = SiameseJump.touchdown + 0.6 * landing
            }
            let jump = SiameseJump(at: t, limp: p.injuries.contains(.limp))
            let braking = p.pose == .land && p.skidding
            let source = braking ? skid(landing, limp: p.injuries.contains(.limp)) : jump.pose
            let u = min(1, max(0, p.pose == .crouch ? 1 - preparation / 0.56 : (landing - 0.43) / 0.52))
            let weight = u * u * (3 - 2 * u)
            let step = source.supported(by: support(p), weight: weight)
            let detail = SiameseRunArt.JumpDetail(pitch: jump.detail.pitch * (1 - weight), curl: jump.detail.curl,
                                                   shadow: jump.detail.shadow * (1 - weight) + weight)
            SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: p.facing,
                               time: p.time, pose: step, jump: braking || weight == 1 ? nil : detail, response: reaction)
        } else if supported {
            // Start and finish on the same support polygon as the first step.
            let rest = SiameseWalk.stride(phase: 0, limp: p.injuries.contains(.limp), amount: 0)
            SiameseWalkArt.draw(in: ctx, feet: feet, scale: scale, facing: p.facing,
                                time: p.time, pose: rest, response: reaction)
        } else if var frame = actionFrame(p, skin: skin) {
            if let transfer { frame.gather(at: transfer) }
            if skin == .tiger && p.pose == .sign && holdingBoard {
                // The foreground grip is painted with the board. Fold both
                // wrists behind it so no second pair hangs below the sign.
                frame.front = SiameseChain(0, 289, 44, 292, 68, 288)
                frame.farFront = SiameseChain(-110, 285, -106, 293, -80, 289)
            }
            protect(&frame, pose: p)
            ctx.saveGState()
            ctx.translateBy(x: feet.x, y: feet.y)
            // The kick is a hind-leg strike. Point the heel at the file.
            let strike: CGFloat = p.pose == .kick ? -direction : direction
            ctx.scaleBy(x: strike * unit, y: unit)
            ctx.translateBy(x: 0, y: -470)
            reaction.mirrored = strike < 0
            if skin == .siamese {
                // Keep the action skeleton but let its resting joints and
                // paint converge on the very same gait as the next step.
                if let transfer {
                    frame.joinSupport(support(p), at: transfer, clock: p.time)
                } else if p.pose == .curl {
                    frame.joinSupport(support(p), at: 0.05 + 0.72 * p.curl, clock: p.time)
                }
            }
            frame.drawLive(in: ctx, response: reaction)
            ctx.restoreGState()
            let head = frame.head.applying(frame.transform)
            mouth = CGPoint(x: feet.x + direction * (head.x - 25) * unit, y: feet.y + (head.y - 400) * unit)
        } else if p.pose == .land && p.skidding {
            let braking = skid(p.landProgress ?? 0.5, limp: p.injuries.contains(.limp))
            SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: p.facing,
                               time: p.time, pose: settle(braking, progress: landing, pose: p), response: reaction)
        } else if tigerStride {
            // One set of bones spans rest, acceleration, full gallop and reversal.
            let step = transition(p, cycles: cycles, scale: scale, skin: skin)
            SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: -1,
                                time: p.time, pose: step, response: reaction)
            mouth = CGPoint(x: feet.x + (step.head.x - 46 + 32.5 * reaction.frontal) * unit,
                            y: feet.y + (step.head.y - 492) * unit)
        } else if transitioning(p) && (p.runBlend ?? (p.pose == .run ? 1 : 0)) > 0.125 {
            let step = transition(p, cycles: cycles, scale: scale, skin: skin)
            let facing: CGFloat = (p.turnScale ?? p.facing) < 0 ? -1 : 1
            SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: facing,
                               time: p.time, pose: step, response: reaction)
        } else {
            switch p.pose {
            case .sit:
                let live = skin == .siamese
                let rise = max(0, (p.sitRemaining ?? 10) - 1.0/60) * 3.05
                let age = live ? min(p.poseAge, rise) : p.poseAge
                let s = SiameseSit(at: age, limp: p.injuries.contains(.limp), live: live, clock: p.time)
                let size = CGSize(width: SiameseSit.stage.width * unit, height: SiameseSit.stage.height * unit)
                let rect = CGRect(x: feet.x - size.width / 2, y: feet.y - 500 * unit, width: size.width, height: size.height)
                if live {
                    let step = s.approach(standing: support(p))
                    SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: p.facing,
                                       time: p.time, pose: step, response: reaction)
                } else {
                    s.draw(in: ctx, bounds: rect, facing: p.facing, response: reaction)
                }
                mouth = CGPoint(x: feet.x + direction * (s.head.x - 409) * unit, y: feet.y + (s.head.y - 410) * unit)
            case .crouch, .air, .land:
                let t: CGFloat
                if p.pose == .air {
                    t = SiameseJump.takeoff + p.air * (SiameseJump.touchdown - SiameseJump.takeoff)
                } else if p.pose == .crouch {
                    t = 0.25 + (p.crouchProgress ?? 0.5) * (SiameseJump.takeoff - 0.25)
                } else {
                    t = SiameseJump.touchdown + 0.6 * (p.landProgress ?? 0.5)
                }
                let jump = SiameseJump(at: t, limp: p.injuries.contains(.limp))
                SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: p.facing,
                                    time: p.time, pose: settle(jump.pose, progress: landing, pose: p),
                                    jump: jump.detail, response: reaction)
            case .run where (p.runBlend ?? 1) > 0.125:
                let phase = (cycles * RoamDirector.runStride / (scale * SiameseRun.strideLength)).truncatingRemainder(dividingBy: 1)
                let t = SiameseRun.launch + (1 + phase) * SiameseRun.period
                let step = SiameseRun(cycles: 4).pose(at: t, limp: p.injuries.contains(.limp))
                SiameseRunArt.draw(in: ctx, feet: feet, scale: scale, facing: p.facing, time: p.time, pose: step, response: reaction)
                mouth = CGPoint(x: feet.x + direction * (step.head.x - 25) * unit, y: feet.y + (step.head.y - 400) * unit)
            default:
                let phase = (cycles * RoamDirector.walkStride / (scale * SiameseWalk.strideLength)).truncatingRemainder(dividingBy: 1)
                let limp = p.injuries.contains(.limp)
                let step = p.pose == .walk || p.pose == .run
                    ? SiameseWalk.stride(phase: phase, limp: limp, amount: p.moveBlend ?? 1)
                    : SiameseWalk(cycles: 0).pose(at: p.poseAge + 2, limp: limp)
                // A walk keeps its own skeleton throughout the turn. The target
                // heading can flip several ticks before the shoulders cross.
                let heading = p.turnScale ?? p.facing
                SiameseWalkArt.draw(in: ctx, feet: feet, scale: scale, facing: heading, time: p.time, pose: step, response: reaction)
            }
        }
        if let lip { mouth = ctx.convertToUserSpace(lip) }
        if let trinket = p.trinket {
            ctx.translateBy(x: mouth.x, y: mouth.y)
            CatRenderer.drawTrinket(trinket, in: ctx)
        }
        return mouth
    }

    // Keep the timing and contact points for deliberate reaches, climbing
    // and kicks. Move only the loaded elbow or an unoccupied supporting paw.
    private static func protect(_ frame: inout SiameseActionFrame, pose p: Walker) {
        if p.injuries.contains(.bodyWound) {
            let rest = frame.curl
            frame.waist.y -= 8 * (1 - rest)
            frame.head.y += 5 * (1 - rest)
        }
        guard p.injuries.contains(.limp), frame.curl < 0.1 else { return }
        if frame.action == .climb {
            frame.front.joint.x += 9
            frame.shoulder.x += 4
            return
        }
        let load = min(1, max(0, (frame.front.toe.y - 400) / 55))
        let lift: CGFloat = min(32, max(0, (frame.front.toe.y - frame.front.joint.y) * 0.3)) * load
        frame.front.toe.y -= lift
        frame.front.wrist.y -= lift
        frame.front.joint.y -= 0.45 * lift
        frame.front.joint.x += 6 * load
    }

    static func support(_ p: Walker) -> SiameseRun.Pose {
        var planted = p
        planted.turnScale = nil
        planted.runBlend = 0
        planted.moveBlend = 0
        return transition(planted, cycles: 0, scale: walkerScale)
    }

    private static func actionFrame(_ p: Walker, skin: VectorCatSkin) -> SiameseActionFrame? {
        if let trick = p.trick {
            let action: SiameseAction
            switch trick.kind {
            case .backflip: action = .flip
            case .wave: action = .wave
            case .doubleHop: action = .hops
            case .arch: action = .arch
            case .butterfly: action = .butterfly
            }
            var frame = action.frame(at: trick.time / trick.kind.duration * action.duration)
            if action == .butterfly {
                // Keep the reach and paw-to-butterfly distance. Shorten only
                // the horizontal travel of the preview inside the live panel.
                let dx = -frame.offset * 0.52
                frame.offset += dx
                frame.prop.x += dx
            }
            return frame
        }
        switch p.pose {
        case .stalk:
            if skin == .siamese {
                let distance = p.phase / (2 * .pi) * RoamDirector.creepStride * SiameseRun.units / walkerScale
                return .prowl(distance: distance, age: p.poseAge)
            }
            var frame = SiameseAction.stalk.frame(at: min(3.7, p.poseAge))
            frame.offset = 0
            return frame
        case .wiggle:
            var f = SiameseAction.wiggle.frame(at: 0.8 + min(1.6, p.poseAge))
            if skin == .siamese {
                // Lower the sternum between two visible, planted forepaws.
                f.head.y -= 23
                f.shoulder.y -= 14
                f.front.toe.x -= 38
                f.front.wrist.x -= 24
                f.farFront.toe.x -= 51
                f.farFront.wrist.x -= 35
                f.farRear.toe.x += 17
                f.farRear.joint.y -= 8
                // Transfer from the last creeping step before loading the
                // hind legs for the pounce. No restart of the paw cycle.
                if p.poseAge < 0.25 {
                    let d = p.phase / (2 * .pi) * RoamDirector.creepStride * SiameseRun.units / walkerScale
                    let last = SiameseActionFrame.prowl(distance: d, age: 1.55)
                    let u = max(0, p.poseAge / 0.25)
                    let hold = 1 - u * u * (3 - 2 * u)
                    f.spine(hold, last.head, last.shoulder, last.waist, last.hip, last.pitch)
                    f.tail(hold, last.tail1, last.tail2, last.tip)
                    f.front.toward(last.front, hold)
                    f.farFront.toward(last.farFront, hold)
                    f.rear.toward(last.rear, hold)
                    f.farRear.toward(last.farRear, hold)
                }
            }
            return f
        case .sign: return SiameseAction.sign.frame(at: min(1.5, p.poseAge))
        case .curl: return SiameseAction.sleep.frame(at: p.curl * (2.55 + 0.74 * sin(p.time * 0.6)))
        case .pawShake: return SiameseAction.pawSnow.frame(at: p.shake * SiameseAction.pawSnow.duration)
        case .bodyShake: return SiameseAction.snow.frame(at: p.shake * SiameseAction.snow.duration)
        case .knockTap: return SiameseAction.tap.frame(at: p.tap * SiameseAction.tap.duration)
        case .kick:
            let contact = RoamDirector.Kick.contact
            let elapsed = p.kickTime < contact ? 1.05 * p.kickTime / contact
                : 1.05 + 1.95 * (p.kickTime - contact) / (RoamDirector.Kick.total - contact)
            var kick = SiameseAction.kick.frame(at: elapsed)
            let strike = kick.hold(0.74, 1.05, 1.09, 1.58)
            let angle = max(-0.42, min(0.42, 0.68 - p.kickAngle)) * strike
            let root = kick.hip
            func rotate(_ point: CGPoint) -> CGPoint {
                let x = point.x - root.x, y = point.y - root.y
                return CGPoint(x: root.x + x * cos(angle) - y * sin(angle), y: root.y + x * sin(angle) + y * cos(angle))
            }
            kick.rear.joint = rotate(kick.rear.joint)
            kick.rear.wrist = rotate(kick.rear.wrist)
            kick.rear.toe = rotate(kick.rear.toe)
            return kick
        default: return nil
        }
    }
}


// Bridge from the shared animation timelines to the 1254-unit portrait rig.
// No second feeding counter, timer, beat detector or keyboard map.
extension VectorCatRig {
    static let pointsPerUnit = desk.width / 1254
    static func local(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - desk.minX) / pointsPerUnit, y: (p.y - desk.minY) / pointsPerUnit)
    }

    struct ReachState {
        var mouse: CGFloat = 0
        var cup: CGFloat = 0
        var sip: CGFloat = 0
        var foot = Spring2D(CGPoint(x: 921, y: 931))

        mutating func step(_ p: CatPhysics, dt: CGFloat, key: PhysicalKey?) {
            let ease = 1 - exp(-17 * dt)
            mouse += ((p.leftPawOnMouse ? 1 : 0) - mouse) * ease
            cup += ((p.isHoldingProp ? 1 : 0) - cup) * ease
            sip += ((p.isHoldingProp && p.isSipping ? 1 : 0) - sip) * (1 - exp(-10 * dt))
            if let key, let c = KeyboardLayout.lookup[key.visualKey]?.normalizedCenter {
                foot.target = SiameseTyping.keyPoint((1 - c.x) * 15, (1 - c.y) * 5)
            } else {
                foot.target = CGPoint(x: 921, y: 931)
            }
            foot.step(dt: dt, stiffness: 310, damping: 31)
        }
    }

    func reactions(_ p: CatPhysics) -> SiameseIdle.Interaction {
        var r = SiameseIdle.Interaction()
        func ease(_ x: CGFloat) -> CGFloat {
            let v = min(1, max(0, x))
            return v * v * (3 - 2 * v)
        }
        func envelope(_ remaining: CGFloat, _ total: CGFloat) -> CGFloat {
            ease((total - remaining) / 0.32) * ease(remaining / 0.34)
        }
        let foot = min(1, max(0, p.hindFootActive.value))
        if foot > 0.01 {
            r.foot = reach.foot.point
            r.footLift = foot
        }
        if let t = p.feedAge {
            let lift = ease((t - 0.10) / 0.46) * ease((3.62 - t) / 0.72)
            let gather = ease((t - 0.65) / 0.63) * ease((3.15 - t) / 0.40)
            let bite = [CGFloat(1.4), 2.1, 2.8].map { ease(1 - abs(t - $0) / 0.22) }.max() ?? 0
            r.left = lift
            r.right = lift
            r.catchFish = ease(t / 0.55)
            r.bites = p.fishBites
            r.toMouth = gather
            r.drop = 27 * lift + 16 * bite
            r.roll = -0.24 * lift
            r.gaze = CGPoint(x: 0, y: -25 + 48 * ease(t / 0.55))
            r.eyes = ease((t - 1.05) / 0.25) * ease((3.88 - t) / 0.5)
            r.chew = bite
            r.tongue = ease((t - 3.15) / 0.24) * ease((3.97 - t) / 0.32)
        } else if let t = p.feedRefuseAge {
            let shake = sin(t * 15) * sin(t / 1.4 * .pi)
            r.shift = 27 * shake
            r.roll = 0.14 * shake
            r.eyes = 0.84 * sin(t / 1.4 * .pi)
        } else if p.shushTimer > 0 {
            r.right = envelope(p.shushTimer, 2.4)
            r.rightTarget = CGPoint(x: 9, y: 40)
            r.relativeToLip = true
            r.roll = -0.14 * r.right
            r.eyes = 0.36 * r.right
        } else if p.groomTimer > 0 {
            r.right = envelope(p.groomTimer, CatPhysics.groomDuration)
            let rub = sin(7 * p.time)
            r.rightTarget = CGPoint(x: 112 + 29 * rub, y: -67 + 58 * cos(7 * p.time))
            r.relativeToLip = true
            r.roll = (-0.16 + 0.07 * rub) * r.right
            r.eyes = r.right
        } else if p.peaceTimer > 0 {
            r.right = envelope(p.peaceTimer, CatPhysics.peaceDuration)
            r.peace = r.right
            r.rightTarget = CGPoint(x: 798 + 20 * sin(p.time * 8), y: 540)
            r.eyes = r.right
            r.roll = 0.09 * r.right
        } else if reach.cup > 0.01 {
            r.right = reach.cup
            r.drink = true
            r.toMouth = reach.sip
            r.drop = 19 * reach.sip
            r.roll = -0.20 * reach.cup
            r.gaze = CGPoint(x: 9, y: 21)
            r.eyes = reach.sip
        } else if let swat = p.swatStreak {
            let point = Self.local(swat.paw)
            let w = min(1, max(0, swat.extension * 1.4))
            if p.swatLeft { r.left = w; r.leftTarget = point }
            else { r.right = w; r.rightTarget = point }
            r.gaze = CGPoint(x: point.x < 510 ? -23 : 23, y: point.y < 500 ? -19 : 19)
        } else if let gift = p.giftPoint, p.giftPush > 0 {
            r.left = ease(p.giftPush * 1.55)
            r.leftTarget = Self.local(CGPoint(x: gift.x + 15, y: gift.y + 3))
            r.gaze = CGPoint(x: -20, y: 21)
            r.roll = -0.19 * r.left
        } else if p.danceAmount > 0.01 && p.currentIdleAction == nil {
            let dance = p.overlay
            r.sway = max(-59, min(59, dance.bodyShiftX * 3.8 + dance.bodyTilt * 128))
            r.shift = r.sway + dance.headYaw * 20
            r.drop = max(-58, min(58, dance.headOffsetY * 3.6 + dance.headPitch * 18))
            r.squash = max(-0.075, min(0.08, dance.squash))
            r.roll = dance.headTilt * 0.85
            r.chew = dance.mouthOpen
            r.eyes = 0.78 * dance.eyeClosure
            r.tail = dance.tailBoost * sin(p.beatPhase)
            if let paw = dance.leftPaw, !p.leftPawTyping {
                r.left = ease(dance.leftPawWeight)
                let y = 988 + (paw.y - 235) * 4
                let clearFace = ease((778 - y) / 229)
                let x = 410 + (paw.x - 164) * 4
                r.leftTarget = CGPoint(x: x + (min(x, 194 + r.shift) - x) * clearFace, y: y)
            }
            if let paw = dance.rightPaw, !p.rightPawTyping {
                r.right = ease(dance.rightPawWeight)
                let y = 970 + (paw.y - 235) * 4
                let clearFace = ease((778 - y) / 229)
                let x = 618 + (paw.x - 204) * 4
                r.rightTarget = CGPoint(x: x + (max(x, 808 + r.shift) - x) * clearFace, y: y)
            }
        } else if reach.mouse > 0.01 && idle == nil && nuzzleStart == nil {
            r.left = ease(reach.mouse)
            r.mouse = CGPoint(x: p.mouseOffset.point.x * 3.3, y: p.mouseOffset.point.y * 3.3)
            r.press = min(1, max(0, p.mousePressLeft.value, p.mousePressRight.value))
            r.mouseContact = CGPoint(x: 136 + r.mouse.x, y: 1043 + r.mouse.y + 13 * r.press)
            r.gaze = CGPoint(x: -18 * r.left, y: 15 * r.left)
            r.roll = -0.13 * r.left
        }
        if p.saveStampAge != nil && p.currentIdleAction == nil {
            r.drop += min(19, max(-13, p.headOffsetY.value * 3.5))
        }
        if p.playStalk > 0 {
            r.drop += 34 * p.playStalk
            r.sway += 13 * p.playWiggle * sin(p.time * 24)
            r.dilation = p.playStalk * 0.30
        }
        return r
    }
}
