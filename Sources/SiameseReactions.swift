import AppKit

extension SiamesePet {
    // The first visitor atlas contains neutral clips. Use the matching native
    // skeleton when a gesture needs joints, while leaving ordinary clips intact.
    static func needsLivePose(_ p: Walker) -> Bool {
        p.petting > 0 || p.feedAge != nil || p.headphones || p.musicBeat != nil ||
        p.hunting || p.santaHat || p.pawSnow > 0 || !p.injuries.isEmpty || p.skidding ||
        p.pose == .kick || transitioning(p)
    }

    static func transitioning(_ p: Walker) -> Bool {
        guard p.pose == .walk || p.pose == .run || p.pose == .stand else { return false }
        if abs(p.turnScale ?? 1) < 0.99 { return true }
        if p.pose == .run { return (p.runBlend ?? 1) < 0.99 }
        return p.pose == .walk && ((p.runBlend ?? 0) > 0.01 ||
            (!p.injuries.contains(.limp) && (p.moveBlend ?? 1) < 0.99))
    }

    static func response(_ p: Walker) -> SiameseResponse {
        var r = SiameseResponse()
        if p.blink { r.happy = 1 }
        if transitioning(p) {
            let progress = 1 - min(1, abs(p.turnScale ?? 1))
            r.frontal = progress * progress * (3 - 2 * progress)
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
        SiameseDress(p).side(&r, support: p.pose == .stand && p.trick == nil && !transitioning(p))
        return r
    }

    // Build the pivot from joint positions, keeping the thickness of the
    // legs and skull independent of the projected length of the spine.
    static func transition(_ p: Walker, cycles: CGFloat, scale: CGFloat) -> SiameseRun.Pose {
        let u = 1 - min(1, abs(p.turnScale ?? 1))
        let turn = u * u * (3 - 2 * u)
        let run = min(1, max(0, p.runBlend ?? (p.pose == .run ? 1 : 0))) * (1 - turn)
        let motion = min(1, max(0, p.moveBlend ?? 1))
        let runPhase = (cycles * RoamDirector.runStride / (scale * SiameseRun.strideLength)).truncatingRemainder(dividingBy: 1)
        let limp = p.injuries.contains(.limp)
        let sprint = SiameseRun(cycles: 4).pose(at: SiameseRun.launch + (1 + runPhase) * SiameseRun.period, limp: limp)
        let walkPhase = (cycles * RoamDirector.walkStride / (scale * SiameseWalk.strideLength)).truncatingRemainder(dividingBy: 1)
        let walk = SiameseWalk.stride(phase: walkPhase, limp: limp)
        let rest = SiameseRun(cycles: 0).pose(at: 0)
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
            let stride = foot.offset * SiameseRun.units * motion
            let protect = limp && front && !far
            let lift = foot.lift * SiameseRun.units * motion + (protect ? 34 * (1 - motion) : 0)
            let side: CGFloat = far ? -1 : 1
            let root = front ? shoulder : hip
            let x = side * (front ? 33 : 60)
            let step: CGFloat = protect ? 35 : (front ? max(0, side * (p.turnScale ?? 1)) * 48 : 0)
            let toe = body(a.toe.shifted(stride,-lift), b.toe, CGPoint(x:x,y:(front ? 455 : 435)-step))
            let wrist = body(a.wrist.shifted(stride*0.81,-lift), b.wrist, CGPoint(x:x,y:a.wrist.y-step))
            let joint = body(a.joint.shifted(stride*0.39,-lift*0.5),b.joint,CGPoint(x:x+9,y:a.joint.y-step/2))
            return .init(root:body(a.root,b.root,root.shifted(side*23,7)),joint:joint,wrist:wrist,toe:toe,
                         planted:run > 0.5 ? b.planted : lift < 1)
        }
        return .init(distance:0,phase:runPhase,running:run,blink:turn*turn*0.8,
                     head:head,shoulder:shoulder,waist:body(rest.waist,sprint.waist,CGPoint(x:0,y:260)),hip:hip,
                     tailBend:body(rest.tailBend,sprint.tailBend,CGPoint(x:24,y:146)),
                     tailTip:body(rest.tailTip,sprint.tailTip,CGPoint(x:0,y:131)),
                     front:leg(rest.front,sprint.front,walk.front,front:true,far:false),
                     farFront:leg(rest.farFront,sprint.farFront,walk.farFront,front:true,far:true),
                     rear:leg(rest.rear,sprint.rear,walk.rear,front:false,far:false),
                     farRear:leg(rest.farRear,sprint.farRear,walk.farRear,front:false,far:true), limp: limp)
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
