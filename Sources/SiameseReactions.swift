import AppKit

extension VectorCatRig {
    // The first visitor atlas contains neutral clips. Use the matching native
    // skeleton when a gesture needs joints, while leaving ordinary clips intact.
    static func needsLivePose(_ p: Walker) -> Bool {
        p.petting > 0 || p.feedAge != nil || p.headphones || p.musicBeat != nil ||
        p.hunting || p.santaHat || p.pawSnow > 0 || !p.injuries.isEmpty || p.skidding ||
        p.pose == .kick || p.pose == .land || p.pose == .climb || p.pose == .peek ||
        p.trick != nil || transitioning(p)
    }

    static func transitioning(_ p: Walker) -> Bool {
        guard p.pose == .walk || p.pose == .run || p.pose == .stand else { return false }
        if abs(p.turnScale ?? 1) < 1 { return true }
        if p.pose == .run { return (p.runBlend ?? 1) < 0.99 }
        return p.pose == .walk && ((p.runBlend ?? 0) > 0.01 ||
            (p.moveBlend ?? 1) < 0.99)
    }

    static func response(_ p: Walker, tigerStride: Bool = false) -> SiameseResponse {
        var r = SiameseResponse()
        if p.blink { r.happy = 1 }
        if transitioning(p) {
            let progress = 1 - min(1, abs(p.turnScale ?? 1))
            r.frontal = progress * progress * (3 - 2 * progress)
        }
        if tigerStride {
            // Camera-space yaw. The muzzle, ear dressing and eyes keep the
            // same left/right identity as the shoulders pass through zero.
            let yaw = max(-1, min(1, p.turnScale ?? p.facing))
            r.frontal = 1 + 0.78 * yaw
        }
        r.focus = p.hunting || p.pose == .stalk || p.pose == .wiggle ? 1 : 0
        r.snow = p.pawSnow
        if let beat = p.musicBeat, p.pose == .sit || p.pose == .stand {
            r.nod = 17 * cos(beat)
            r.sway = 16 * sin(beat / 2)
            r.tilt = 0.11 * sin(beat / 2)
        }
        if p.petting > 0 {
            r.tilt += p.petting * (0.13 + 0.08 * sin(p.time * 6))
            r.nod -= 18 * p.petting
            r.happy = max(r.happy, min(1, p.petting * 1.3))
        }
        if let t = p.feedAge {
            let hold = max(0, min(1, (t - 0.43) / 0.35, (3.5 - t) / 0.48))
            r.chew = hold * (0.5 + 0.5 * cos(2 * .pi * (t - 1.25) / 0.35))
            r.happy = max(r.happy, hold)
            r.nod += 19 * hold + 9 * r.chew
            r.tilt -= 0.13 * hold
        }
        if p.injuries.contains(.limp) && p.pose == .run {
            r.nod += 11 * sin(p.phase)
            r.tilt += 0.037 * cos(p.phase)
        }
        SiameseDress(p).side(&r, support: p.pose == .stand && p.trick == nil && !transitioning(p), cub: tigerStride)
        return r
    }

    // Build the pivot from joint positions, keeping the thickness of the
    // legs and skull independent of the projected length of the spine.
    static func transition(_ p: Walker, cycles: CGFloat, scale: CGFloat,
                           skin: VectorCatSkin = .siamese) -> SiameseRun.Pose {
        let tiger = skin == .tiger
        let siamese = skin == .siamese
        let u = 1 - min(1, abs(p.turnScale ?? 1))
        let turn: CGFloat = (tiger || siamese) ? 0 : u * u * (3 - 2 * u)
        let speed = min(1, max(0, p.runBlend ?? (p.pose == .run ? 1 : 0)))
        let run = speed * speed * (3 - 2 * speed) * (1 - turn)
        let motion = tiger && p.pose == .stand ? 0 : min(1, max(0, p.moveBlend ?? 1))
        let runPhase = (cycles * RoamDirector.runStride / (scale * SiameseRun.strideLength)).truncatingRemainder(dividingBy: 1)
        let limp = p.injuries.contains(.limp)
        let sprint = SiameseRun(cycles: 4).pose(at: SiameseRun.launch + (1 + runPhase) * SiameseRun.period, limp: limp)
        let walkPhase = (cycles * RoamDirector.walkStride / (scale * SiameseWalk.strideLength)).truncatingRemainder(dividingBy: 1)
        let walk = SiameseWalk.stride(phase: walkPhase, limp: limp, amount: motion)
        var support = SiameseActionFrame.walkSupport
        if siamese {
            // Carry the shoulder roll and opposite hip motion of the walk
            // into the gallop. Pads stay in route coordinates during stance.
            let weight = walk.weight
            let chest = weight * (2.7 * cos(2 * walk.phase + 0.50) - 2.5) - 4.5 * walk.unload
            let shoulder = 7 * weight * cos(walk.phase + 0.14)
            let hip = 3.2 * weight * cos(2 * walk.phase + 2.85)
            support.shoulder = support.shoulder.shifted(shoulder, chest)
            support.hip = support.hip.shifted(5.5 * weight * cos(walk.phase + 1.32), hip)
            support.waist.y += (chest + hip) * 0.5
            support.head = support.head.shifted(0.23 * shoulder - 3.5 * weight,
                                                chest * 0.31 - 5 * weight - 6 * walk.unload)
        }
        let rest = support.pose
        func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
            CGPoint(x:a.x + (b.x-a.x)*t, y:a.y + (b.y-a.y)*t)
        }
        func body(_ a: CGPoint, _ b: CGPoint, _ pivot: CGPoint) -> CGPoint {
            mix(mix(a,b,run),pivot,turn)
        }
        let head = body(rest.head, sprint.head, CGPoint(x:13,y:184))
        let shoulder = body(rest.shoulder, sprint.shoulder, CGPoint(x:-4,y:262))
        let hip = body(rest.hip, sprint.hip, CGPoint(x:5,y:265))
        func leg(_ a: SiameseRun.Leg, _ b: SiameseRun.Leg, _ foot: SiameseWalk.Foot,
                 front: Bool, far: Bool) -> SiameseRun.Leg {
            let stride = foot.offset * SiameseRun.units
            let protect = limp && front && !far
            let lift = foot.lift * SiameseRun.units
            let side: CGFloat = far ? -1 : 1
            let root = front ? shoulder : hip
            let x = side * (front ? 33 : 60)
            let step: CGFloat = protect ? 35 : (front ? max(0, side * (p.turnScale ?? 1)) * 48 : 0)
            let toe = body(a.toe.shifted(stride,-lift), b.toe, CGPoint(x:x,y:(front ? 455 : 435)-step))
            var hand = a.wrist.shifted(stride * 0.81, -lift)
            var bend = a.joint.shifted(stride * 0.39, -lift * 0.5)
            if siamese {
                // Keep a separate hock above and behind the rear toes, even
                // when the stifle swings forward past the planted foot.
                let flex = foot.flex
                if front {
                    hand = a.toe.shifted(7 + 0.89 * stride - 9 * flex, -20 - lift - 10 * flex)
                    bend.x = a.joint.x + 0.24 * stride + 11 * flex
                } else {
                    hand = CGPoint(x: (far ? 157 : 120) + 0.49 * stride + 10 * flex,
                                   y: (far ? 365 : 373) - 0.49 * lift)
                    bend = CGPoint(x: (far ? 103 : 89) + (far ? 0.33 : 0.19) * stride - 14 * flex,
                                   y: 316 - 9 * flex)
                }
            }
            let wrist = body(hand, b.wrist, CGPoint(x:x,y:a.wrist.y-step))
            let joint = body(bend,b.joint,CGPoint(x:x+9,y:a.joint.y-step/2))
            let gather = siamese && far && !front ? run * min(1, max(0, (451 - toe.y) / 64)) : 0
            return .init(root:body(a.root,b.root,root.shifted(side*23,7)),
                         joint:joint.shifted(9*gather,12*gather),wrist:wrist.shifted(23*gather,16*gather),
                         toe:toe.shifted(15*gather,19*gather),
                         planted:run > 0.5 ? b.planted : lift < 1)
        }
        var stride = SiameseRun.Pose(distance:0,phase:runPhase,running:run,blink:turn*turn*0.8,
                     head:head,shoulder:shoulder,waist:body(rest.waist,sprint.waist,CGPoint(x:0,y:260)),hip:hip,
                     tailBend:body(rest.tailBend,sprint.tailBend,CGPoint(x:24,y:146)),
                     tailTip:body(rest.tailTip,sprint.tailTip,CGPoint(x:0,y:131)),
                     front:leg(rest.front,sprint.front,walk.front,front:true,far:false),
                     farFront:leg(rest.farFront,sprint.farFront,walk.farFront,front:true,far:true),
                     rear:leg(rest.rear,sprint.rear,walk.rear,front:false,far:false),
                     farRear:leg(rest.farRear,sprint.farRear,walk.farRear,front:false,far:true), limp: limp,
                     walkCurl: (1-run)*(1-turn))
        stride.siameseGait = siamese
        if siamese, let yaw = p.turnScale, abs(yaw) < 1 {
            return stride.pivot(yaw: yaw, destination: p.facing)
        }
        if !tiger { return stride }
        return stride.projectTiger(heading: p.turnScale ?? p.facing, time: p.time, walk: walk)
    }

    // Absorb impact first. Move the joints into walking coordinates only
    // during recovery, after the paws have taken the load.
    static func settle(_ step: SiameseRun.Pose, progress: CGFloat, pose: Walker) -> SiameseRun.Pose {
        guard progress > 0.48 else { return step }
        let u = min(1, (progress - 0.48) / 0.47)
        let t = u * u * (3 - 2 * u)
        let rest = SiameseActionFrame.walkSupport.pose
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            a.shifted((b.x-a.x)*t, (b.y-a.y)*t)
        }
        func leg(_ a: SiameseRun.Leg, _ b: SiameseRun.Leg, lift: CGFloat = 0) -> SiameseRun.Leg {
            .init(root: mix(a.root,b.root), joint: mix(a.joint,b.joint.shifted(0,-lift/2)),
                  wrist: mix(a.wrist,b.wrist.shifted(0,-lift)), toe: mix(a.toe,b.toe.shifted(0,-lift)),
                  planted: lift == 0)
        }
        let limp = pose.injuries.contains(.limp)
        return .init(distance: step.distance, phase: step.phase, running: step.running*(1-t), blink: step.blink,
                     head: mix(step.head,rest.head), shoulder: mix(step.shoulder,rest.shoulder),
                     waist: mix(step.waist,rest.waist), hip: mix(step.hip,rest.hip),
                     tailBend: mix(step.tailBend,rest.tailBend), tailTip: mix(step.tailTip,rest.tailTip),
                     front: leg(step.front,rest.front,lift: limp ? 36 : 0), farFront: leg(step.farFront,rest.farFront),
                     rear: leg(step.rear,rest.rear), farRear: leg(step.farRear,rest.farRear), limp: limp, walkCurl: t)
    }

    static func skid(_ progress: CGFloat, limp: Bool = false) -> SiameseRun.Pose {
        let rest = SiameseRun(cycles: 0).pose(at: 0)
        let t = min(1,max(0,progress))
        let brace = (1 - t*t*(3 - 2*t)) * (0.76 + 0.24 * sin(t * .pi))
        func planted(_ a: SiameseRun.Leg, fore: Bool, protect: Bool = false) -> SiameseRun.Leg {
            let lift: CGFloat = protect ? 34 + 16 * brace : 0
            let push = (fore ? -64 : -37) * brace
            return .init(root:a.root.shifted(28*brace,fore ? 43*brace : 77*brace),
                         joint:a.joint.shifted(34*brace,38*brace - lift*0.4),
                         wrist:a.wrist.shifted(push,4*brace - lift),toe:a.toe.shifted(push,-lift),planted:!protect)
        }
        return .init(distance:0,phase:0,running:0,blink:brace,
                     head:rest.head.shifted(54*brace,19*brace),shoulder:rest.shoulder.shifted(28*brace,43*brace),
                     waist:rest.waist.shifted(36*brace,62*brace),hip:rest.hip.shifted(28*brace,77*brace),
                     tailBend:rest.tailBend.shifted(0,58*brace),tailTip:rest.tailTip.shifted(-32*brace,84*brace),
                     front:planted(rest.front,fore:true,protect:limp), farFront:planted(rest.farFront,fore:true),
                     rear:planted(rest.rear,fore:false), farRear:planted(rest.farRear,fore:false))
    }
}

extension SiameseRun.Pose {
    /// Project longitudinal stride and lateral stance independently. Keep
    /// anatomy in screen space through the turn, including the bandaged paw.
    func projectTiger(heading: CGFloat, time: CGFloat, walk: SiameseWalk.Pose) -> Self {
        let yaw = max(-1, min(1, -heading))
        let side = yaw * (1.24 - 0.24 * yaw * yaw)
        let depth = 1 - side * side
        let step = walk.weight * (1 - running)
        let breath = (1 - running) * sin(time * 2.35)
        let bob = 3 * step * cos(2 * walk.phase + 0.5) - 1.6 * breath
        let sway = 7 * step * cos(walk.phase + 0.14)
        func joint(_ a: CGPoint, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: a.x * side + x * depth, y: a.y + (y - a.y) * depth)
        }
        let s = joint(shoulder.shifted(sway, bob), 0, 261)
        // Keep the haunches behind the shoulders through the pivot.
        let h = joint(hip.shifted(-sway, -bob), 0, 250)
        func limb(_ leg: SiameseRun.Leg, _ fore: Bool, _ near: Bool) -> SiameseRun.Leg {
            let lane: CGFloat = near ? 1 : -1
            let x = lane * (fore ? 40 : 57)
            let raised: CGFloat = limp && fore && near ? 36 : 0
            let swing = max(0, lane * yaw * (fore ? 1 : -1))
            let lift = raised + (fore ? 68 : 42) * swing
            let floor: CGFloat = fore ? 455 : 426
            let root = fore ? s : h
            let socket = fore ? shoulder : hip
            let anchor = CGPoint(x: root.x + (leg.root.x-socket.x)*side + lane*(fore ? 32 : 37)*depth,
                                 y: root.y + leg.root.y-socket.y)
            return .init(root: anchor, joint: joint(leg.joint, x+lane*4, 339-lift*0.5),
                         wrist: joint(leg.wrist, x, floor-22-lift),
                         toe: joint(leg.toe, x, floor-lift), planted: leg.planted && lift*depth < 1)
        }
        return .init(distance: distance, phase: phase, running: running, blink: depth*depth*0.24,
                     head: joint(head.shifted(sway*0.5,bob*0.8), 12, 195), shoulder: s,
                     waist: joint(waist,0,251), hip: h,
                     tailBend: joint(tailBend, 24, 188), tailTip: joint(tailTip, 8, 191),
                     front: limb(front,true,true), farFront: limb(farFront,true,false),
                     rear: limb(rear,false,true), farRear: limb(farRear,false,false),
                     limp: limp, walkCurl: walkCurl*(1-depth), tigerAxis: side)
    }
}

extension SiameseRun.Pose {
    // The paw lanes are in screen space. Changing the drawing basis must
    // never swap their identity. Lead with the chin, then the shoulder,
    // keeping the hips and hooked tip on the trailing side for longer.
    func pivot(yaw: CGFloat, destination: CGFloat) -> Self {
        let local: CGFloat = yaw < 0 ? 1 : -1
        let turn = local * destination
        let side = sin(abs(yaw) * .pi / 2)
        let depth = 1 - side * side
        let u = yaw * destination
        func project(_ a: CGPoint, _ lead: CGFloat, _ level: CGFloat) -> CGPoint {
            CGPoint(x: a.x * side + turn * lead * depth, y: a.y + (level - a.y) * depth)
        }
        let chest = project(shoulder, 9, 265)
        let rump = project(hip, 4, 248)
        func limb(_ a: SiameseRun.Leg, _ fore: Bool, _ near: Bool) -> SiameseRun.Leg {
            let lane: CGFloat = (near ? 1 : -1) * turn
            let width: CGFloat = fore ? 36 : 63
            let root = fore ? chest : rump
            let origin = fore ? shoulder : hip
            let x = (a.root.x - origin.x) * side + lane * (fore ? 29 : 34) * depth
            let socket = root.shifted(x, 7)
            let beat: CGFloat = (near == fore ? -0.38 : 0.38) + (fore ? -0.06 : 0.06)
            let swing = max(0, 1 - abs(u - beat) / 0.43)
            let protect = fore && near && limp
            let lift: CGFloat = protect ? 40 : (fore && limp ? 0 : (fore ? 47 : 32) * swing * swing * (3 - 2 * swing))
            let floor: CGFloat = (fore ? 455 : 426) - lift
            let pad = width * lane + (fore ? 10 : 2) * turn
            func place(_ v: CGPoint, _ target: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: side * v.x + target * depth, y: v.y + (y - v.y) * depth)
            }
            // Keep the load-bearing foot in its own lane until lift-off.
            // The opposite diagonal takes over as the shoulders pass centre.
            let stride = min(1, max(0, (abs(u) - 0.06) / 0.82))
            let blend = stride * stride * (3 - 2 * stride)
            let xPad = pad + (a.toe.x - pad) * blend
            let toe = CGPoint(x: xPad, y: floor + (a.toe.y - floor) * blend)
            let wrist = CGPoint(x: xPad + (a.wrist.x-a.toe.x) * side + lane * (fore ? 0 : 7) * depth,
                                y: toe.y + (a.wrist.y-a.toe.y)*side - (fore ? 24 : 56)*(1-side))
            let joint = place(a.joint, pad + lane * (fore ? 6 : -9), (fore ? 350 : 320) - lift * 0.44)
            return .init(root: socket, joint: joint, wrist: wrist, toe: toe, planted: toe.y >= 450)
        }
        var result = Self(distance: distance, phase: phase, running: running * side * side, blink: 0.10 * depth,
                          head: project(head, 25, 185), shoulder: chest, waist: project(waist, -5, 259), hip: rump,
                          tailBend: project(tailBend, 95, 209), tailTip: project(tailTip, 154, 145),
                          front: limb(front,true,true), farFront: limb(farFront,true,false),
                          rear: limb(rear,false,true), farRear: limb(farRear,false,false),
                          limp: limp, walkCurl: walkCurl * (1 - depth), siameseGait: true)
        result.chestDepth = depth
        return result
    }

    // Join the actual standing rig, including the wrists and hocks. The
    // contact polygon alone is insufficient when the leg folds back on itself.
    func supported(by rest: Self, weight t: CGFloat) -> Self {
        func mix(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
            a.shifted((b.x-a.x)*t, (b.y-a.y)*t)
        }
        func leg(_ a: SiameseRun.Leg, _ b: SiameseRun.Leg) -> SiameseRun.Leg {
            .init(root: mix(a.root,b.root), joint: mix(a.joint,b.joint), wrist: mix(a.wrist,b.wrist),
                  toe: mix(a.toe,b.toe), planted: t > 0.5 ? b.planted : a.planted)
        }
        return .init(distance: distance, phase: phase, running: running*(1-t), blink: blink*(1-t),
                     head: mix(head,rest.head), shoulder: mix(shoulder,rest.shoulder),
                     waist: mix(waist,rest.waist), hip: mix(hip,rest.hip),
                     tailBend: mix(tailBend,rest.tailBend), tailTip: mix(tailTip,rest.tailTip),
                     front: leg(front,rest.front), farFront: leg(farFront,rest.farFront),
                     rear: leg(rear,rest.rear), farRear: leg(farRear,rest.farRear),
                     limp: rest.limp, walkCurl: t, siameseGait: true, supportWeight: t)
    }
}

extension SiameseRun.Pose {
    func reflected() -> Self {
        func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: -p.x, y: p.y) }
        func limb(_ a: SiameseRun.Leg) -> SiameseRun.Leg {
            .init(root: flip(a.root), joint: flip(a.joint), wrist: flip(a.wrist), toe: flip(a.toe), planted: a.planted)
        }
        return .init(distance: distance, phase: phase, running: running, blink: blink,
                     head: flip(head), shoulder: flip(shoulder), waist: flip(waist), hip: flip(hip),
                     tailBend: flip(tailBend), tailTip: flip(tailTip), front: limb(front), farFront: limb(farFront),
                     rear: limb(rear), farRear: limb(farRear), limp: limp, walkCurl: walkCurl,
                     siameseGait: true, chestDepth: chestDepth)
    }
}

extension SiameseSit {
    func approach(standing: SiameseRun.Pose) -> SiameseRun.Pose {
        func local(_ p: CGPoint) -> CGPoint { p.shifted(-384,-10) }
        let u = min(1, time / 0.46)
        let a = u * u * (3 - 2 * u)
        if a == 0 { return standing }
        func mix(_ b: CGPoint, _ c: CGPoint) -> CGPoint { b.shifted((c.x-b.x)*a,(c.y-b.y)*a) }
        let s = local(shoulder), h = local(hip)
        func back(_ leg: HindLeg, _ rest: SiameseRun.Leg, _ far: Bool) -> SiameseRun.Leg {
            .init(root: h.shifted(far ? -12 : 6, far ? 18 : 10),
                  joint: mix(rest.joint,local(leg.knee)), wrist: mix(rest.wrist,local(leg.hock)),
                  toe: local(leg.paw), planted: leg.planted)
        }
        func arm(_ toe: CGPoint, _ rest: SiameseRun.Leg, _ far: Bool) -> SiameseRun.Leg {
            let pad = local(toe)
            return .init(root: s.shifted(far ? -29 : 8,7),
                         joint: mix(rest.joint, s.shifted(far ? -39 : 7, 93)),
                         wrist: mix(rest.wrist,pad.shifted(8,-22)), toe: mix(rest.toe,pad), planted: pad.y >= 450)
        }
        let waist = CGPoint(x: (s.x+h.x)*0.5, y: (s.y+h.y)*0.5 + 11 - 24*fold)
        return .init(distance: 0, phase: 0, running: 0, blink: blink,
                     head: local(head), shoulder: s, waist: waist, hip: h,
                     tailBend: local(tail[3]), tailTip: local(tail[6]),
                     front: arm(front,standing.front,false), farFront: arm(farFront,standing.farFront,true),
                     rear: back(rear,standing.rear,false), farRear: back(farRear,standing.farRear,true),
                     limp: standing.limp, walkCurl: 1 - a, siameseGait: true,
                     seatedTail: tail.map(local), fold: fold, headTilt: 0.175 * tilt - 0.025 * lower)
    }
}
