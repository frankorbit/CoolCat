import AppKit
import ImageIO

/// Original painted holds, indexed in reading order. Distances are in model-sheet
/// pixels. The anchor is the contact point, or centre of mass for airborne poses.
enum XiaoheiStudio {
    enum Pose: Int, CaseIterable {
        case walk, run, stalk, wiggle, sniff, arch
        case crouch, flip, land, leap, hop, catchButterfly
        case observe, sit, wave, sleep, stretch, peek
        case climb, sign, paw, shake, tap, kick
        case portrait, stand, watch

        var registration: (x:CGFloat,y:CGFloat,scale:CGFloat) {
            switch self {
            case .walk:           return (246,452,0.44)
            case .run:            return (242,422,0.39)
            case .stalk:          return (237,452,0.40)
            case .wiggle:         return (229,400,0.41)
            case .sniff:          return (228,392,0.40)
            case .arch:           return (264,392,0.39)
            case .crouch:         return (251,426,0.405)
            case .flip:           return (251,222,0.39)
            case .land:           return (231,425,0.405)
            case .leap:           return (278,271,0.395)
            case .hop:            return (269,212,0.37)
            case .catchButterfly: return (222,404,0.42)
            case .observe:        return (279,469,0.39)
            case .sit:            return (256,475,0.36)
            case .wave:           return (194,471,0.36)
            case .sleep:          return (275,393,0.39)
            case .stretch:        return (249,386,0.39)
            case .peek:           return (243,364,0.365)
            case .climb:          return (408,267,0.377)
            case .sign:           return (242,459,0.36)
            case .paw:            return (217,459,0.42)
            case .shake:          return (249,408,0.39)
            case .tap:            return (212,400,0.41)
            case .kick:           return (196,411,0.385)
            case .portrait:       return (215,467,0.35)
            case .stand:          return (255,406,0.382)
            case .watch:          return (245,487,0.33)
            }
        }
    }

    // Pin the user's bow to the ear in the same local space as the artwork.
    private static let earPins:[CGPoint] = [
        .init(x:299,y:185),.init(x:289,y:261),.init(x:244,y:246),
        .init(x:266,y:196),.init(x:238,y:169),.init(x:279,y:158),
        .init(x:235,y:256),.init(x:269,y:352),.init(x:239,y:212),
        .init(x:288,y:107),.init(x:192,y:88),.init(x:184,y:143),
        .init(x:258,y:203),.init(x:190,y:146),.init(x:137,y:140),
        .init(x:231,y:213),.init(x:240,y:225),.init(x:165,y:195),
        .init(x:202,y:151),.init(x:166,y:143),.init(x:239,y:168),
        .init(x:191,y:230),.init(x:252,y:164),.init(x:85,y:135),
        .init(x:122,y:141),.init(x:313,y:130),.init(x:211,y:259)
    ]

    static let cells: [CGImage] = {
        let executable = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent()
        let roots = [Bundle.main.resourceURL, executable.appendingPathComponent("Resources")].compactMap { $0 }
        for root in roots {
            let url = root.appendingPathComponent("characters/xiaohei-studio.png")
            guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
                  let atlas = CGImageSourceCreateImageAtIndex(source,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary),
                  atlas.width == 1536, atlas.height == 4608 else { continue }
            let cells = Pose.allCases.compactMap { pose -> CGImage? in
                let i = pose.rawValue
                guard let cell = atlas.cropping(to: CGRect(x:i%3*512,y:i/3*512,width:512,height:512)) else { return nil }
                // A CGImage crop still references the whole, color-managed atlas.
                // Materialize a display-ready plate once instead of converting on every repaint.
                guard let bitmap = CGContext(data:nil, width:512, height:512, bitsPerComponent:8,
                    bytesPerRow:0, space:CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else { return cell }
                bitmap.draw(cell, in:CGRect(x:0,y:0,width:512,height:512))
                return bitmap.makeImage() ?? cell
            }
            if cells.count == Pose.allCases.count {return cells}
        }
        return []
    }()

    static func select(_ p: CatRenderer.WalkerPose, _ state: XiaoheiRig.State) -> Pose? {
        let act=state.performance
        // A trick has its own clock. Residual gait/turn springs from the
        // preceding walk must not replace a hold with the procedural model.
        if let (kind,t) = p.trick {
            switch kind {
            case .backflip:
                if act.height>0 {return .flip}
                if act.squat>0.30 || act.landing>0.02 {return t<1 ? .crouch : .land}
            case .wave:
                if act.wave>0.34 {return .wave}
                if act.sit>0.70 {return .portrait}
                if act.sit>0.24 {return .sit}
            case .doubleHop:
                if act.hop>0 {return .hop}
                if act.bound>0 {return .leap}
                if act.landing>0.08 {return .land}
                if act.squat>0.28 {return .crouch}
            case .arch: if act.arch>0.40 {return .arch}
            case .butterfly:
                if act.reach>0.34 {return .catchButterfly}
                if t>2.10 && t<3.48 {return .watch}
            }
            return .stand
        }
        let m=p.xiaoheiMotion
        let heading = abs(m?.heading ?? p.turnScale ?? p.facing)
        switch p.pose {
        case .stand, .walk, .run, .sit:
            if let m {
                if m.stretch>0.55 {return .stretch}
                if m.sniff>0.42 {return .sniff}
                if m.tilt>0.44 {return .observe}
            }
            // Seat and heading are damped on the desktop. Preview stills
            // often arrive with both already settled.
            if state.seat>0.74 {return .portrait}
            if state.seat>0.27 {return .sit}
            if heading < 0.999 || (p.moveBlend ?? (p.pose == .walk || p.pose == .run ? 1:0))>0.01 {
                return (p.runBlend ?? (p.pose == .run ? 1:0))>0.55 ? .run : .walk
            }
            return .stand
        case .curl:
            return p.curl > 0 ? .sleep : .stand
        case .air: return p.air<0.11 ? .crouch : p.air>0.78 ? .land : .leap
        case .land: return (p.landProgress ?? 0)<0.62 ? .land : .stand
        case .stalk: return .stalk
        case .wiggle: return .wiggle
        case .crouch: return (p.crouchProgress ?? 1)>0.36 ? .crouch : .stand
        case .peek: return p.peekEdge == .bottom ? .peek : nil
        case .climb: return .climb
        case .sign: return p.signLines.count<=1 && (p.signLines.first?.count ?? 0)<=5 ? .sign : nil
        case .pawShake: return (0.1...0.88).contains(p.shake) ? .paw : .stand
        case .bodyShake: return (0.1...0.88).contains(p.shake) ? .shake : .stand
        case .knockTap: return (0.21...0.82).contains(p.tap) ? .tap : .stand
        case .kick:
            if (RoamDirector.Kick.windupEnd...1.25).contains(p.kickTime) {return .kick}
            return p.kickTime < 0.16 || p.kickTime > 1.42 ? .stand : .sit
        }
    }

    static func paint(_ pose:Pose, in c:CGContext) {
        XiaoheiSprites.draw(cells[pose.rawValue],in:c,rect:CGRect(x:0,y:0,width:512,height:512))
    }

    // All offsets are in model-sheet pixels. At a walk the pelvis crests
    // between the two shoulder beats. In a gallop, the front and rear
    // supports alternate, with a rounded spine in the gathered flight.
    struct Spine {
        let hip, shoulder: CGPoint
        let arch: CGFloat
        let head: CGAffineTransform
        let run, move: CGFloat
        var registration: (x:CGFloat,y:CGFloat,scale:CGFloat) {
            let a = Pose.walk.registration, b = Pose.run.registration
            let mix = XiaoheiVolume.mix
            return (mix(a.x,b.x,run),mix(a.y,b.y,run),mix(a.scale,b.scale,run))
        }

        init(pose: Pose, phase t: CGFloat, run: CGFloat, move: CGFloat) {
            self.run = run
            self.move = move
            let pelvis = sin(2*t - 0.42)
            let load = sin(t + 0.55)
            let flight = cos(2*t + 1.38)
            let gather = 0.5 - 0.5*cos(t + 0.69)
            func blend(_ walk: CGFloat, _ gallop: CGFloat) -> CGFloat {
                XiaoheiVolume.mix(walk,gallop,run)*move
            }
            hip = CGPoint(x: blend(-4*cos(2*t),33*gather - 5),
                          y: blend(-6 - 6*pelvis,-11 - 13*load - 8*flight)+16*(1-move))
            shoulder = CGPoint(x: blend(4*cos(2*t - 0.5),5 - 16*gather),
                               y: blend(-4 + 6*pelvis,-9 + 13*load - 8*flight)+16*(1-move))
            arch = blend(3 + 3*sin(2*t - 1.1),32*gather - 4)

            // Register both paintings at the same eye during acceleration.
            // The ear pose changes as the head lowers into the gallop.
            let eye = pose == .walk ? CGPoint(x:396,y:251) : CGPoint(x:412,y:286)
            let dx = blend(3*cos(2*t - 1.12),4 - 19*(0.5 - 0.5*cos(t + 0.35)))
            let dy = blend(-4 + 4*sin(2*t - 1.06),-10 + 9*sin(t + 0.18) - 5*cos(2*t + 0.79))
            let nod = blend(0.034*sin(2*t - 1.56),0.078*sin(t - 0.15))
            head = CGAffineTransform(translationX:396+16*run+dx+3*(1-move),y:251+35*run+dy+17*(1-move))
                .rotated(by:nod).scaledBy(x:1+0.05*(1-move),y:1+0.04*(1-move))
                .translatedBy(x:-eye.x,y:-eye.y)
        }
    }

    /// Ankle and toe orientation share the solver's contact clock. In
    /// particular a paw can remain locked past its nominal toe-off on a turn.
    struct Pad {
        let center: CGPoint
        let roll, flex: CGFloat
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x:center.x+x*cos(roll)-y*sin(roll),
                    y:center.y+x*sin(roll)+y*cos(roll))
        }
    }

    struct Stride {
        let phase, extensionWeight: CGFloat
        let spine: Spine
        let state: XiaoheiRig.State
        let facing: CGFloat
        let profile, turn, trail: CGFloat
        let runningPlate: Bool

        init(_ pose: Pose, state: XiaoheiRig.State, facing: CGFloat, input p: CatRenderer.WalkerPose) {
            runningPlate = pose == .run
            self.state = state
            self.facing = facing
            phase = p.phase.truncatingRemainder(dividingBy: 2 * .pi)
            let direction = p.xiaoheiMotion?.heading ?? p.turnScale ?? p.facing
            profile = min(1,abs(direction))
            turn = 1 - XiaoheiVolume.ease(profile)
            trail = (p.xiaoheiMotion?.tail ?? direction)*facing
            let speed = p.moveBlend ?? (p.pose == .walk || p.pose == .run ? 1 : 0)
            let move = XiaoheiVolume.ease(speed)
            let run = XiaoheiVolume.clamp(p.runBlend ?? (pose == .run ? 1 : 0))
            spine = Spine(pose:pose,phase:phase,run:run,move:move)
            extensionWeight = run * XiaoheiVolume.ease((cos(phase + 0.69) - 0.10) / 0.90)
        }

        func pad(_ limb: XiaoheiRig.Limb) -> Pad {
            let a = spine.registration
            let q = state.camera.project(limb.paw)
            let floor = CatRenderer.walkerFeet
            let lift = max(0, floor.y - q.y - 2)
            let raised = XiaoheiVolume.ease(lift / (8 + 4*spine.run))
            let near = limb.side*facing < 0
            let mix = XiaoheiVolume.mix
            let swing = XiaoheiRig.swing(phase:phase,limb:limb)
            // The front paw reaches only during swing. Offsetting it during
            // stance would put the hind paw beside the previous footprint.
            var x = a.x + (q.x-floor.x)*facing/a.scale
            var y = a.y - lift/a.scale
            let walk = (1-spine.run)*profile
            if limb.front { x += 17*walk*raised*sin(.pi*swing.walk) }
            let reach = extensionWeight*XiaoheiVolume.ease(lift / 10)*profile
            if reach > 0 {
                let targetX: CGFloat = limb.front ? (near ? 391 : 427) : (near ? 111 : 97)
                let targetY: CGFloat = limb.front ? (near ? 403 : 387) : (near ? 399 : 378)
                x = mix(x,targetX,reach)
                y = mix(y,targetY,reach)
            }
            let flex = raised*profile
            let stride = mix(swing.walk,swing.run,spine.run)
            let release = 0.25 + 0.48*cos(.pi*stride)
            let toe = flex*release + reach*(limb.front ? -0.52 : 0.68)
            // Keep the front feet apart as the chest comes into view.
            let lane: CGFloat = limb.front ? 27 : 35
            let side = limb.side*facing
            x = mix(x,a.x+side*lane,turn*0.80)
            let depth: CGFloat = limb.front ? 0 : 9
            y -= turn*depth
            return Pad(center:CGPoint(x:x,y:y-19-5*abs(sin(toe))),roll:toe,flex:flex)
        }

        // Project each shoulder and hip into its own lane. Paths stay in
        // sheet space, with the same pad and a sliding root for every view.
        func leg(_ limb: XiaoheiRig.Limb, in c: CGContext) {
            let foot = pad(limb)
            let near = limb.side*facing < 0
            let front = limb.front
            let side = limb.side*facing
            let mix = XiaoheiVolume.mix
            let x = foot.center.x, y = foot.center.y
            let rest: CGFloat = front ? 314 : 186
            let far: CGFloat = near ? 0 : 14
            let offset = front ? spine.shoulder : spine.hip
            let travel = x-rest-offset.x
            let dx = offset.x + travel*(front ? 0.21 : 0.12)
            let dy = offset.y - min(6,abs(travel)*0.07)
            let w = 23 - 3*foot.flex - (near ? 0 : profile)
            let lane = spine.registration.x + side*(front ? 26 : 32)
            let elbow = front ? (280+far+0.20*(travel-dx)-17*state.gather) : 137+far
            let rootY: CGFloat = front ? 350 : 328+turn*15
            let elbowY: CGFloat = front ? 386-14*state.gather : 363
            let root = CGPoint(x:mix((front ? 283 : 163)+far+dx,lane-16,turn),y:rootY+dy)
            let outside = CGPoint(x:mix(elbow+dx,lane-24,turn),y:elbowY+dy)
            let blade = 337 + far + 0.20*(x-dx-310)
            let knee = 227 + 0.17*(x-dx-155) + 11*state.gather
            let inner = CGPoint(x:mix((front ? 328+far : knee)+dx,lane+16,turn),y:(front ? 359:363)+dy)
            let inside = CGPoint(x:mix((front ? blade : knee-8)+dx,lane+24,turn),
                                 y:front ? 375+dy-12*state.gather : min(y+5,418+dy))
            let ankle = front ? -6*foot.flex-16*extensionWeight : min(0,146+far+dx-x+w)-10*foot.flex+27*extensionWeight
            let heel = foot.point(-w,0), toe = foot.point(w,0)
            let wrist = foot.point(-w+ankle*profile,front ? -13 : -20)
            let fold = foot.point(w+(front ? ankle-2:23*extensionWeight)*profile,
                                  front ? -17+6*extensionWeight : -20+15*extensionWeight)
            let outline = CGMutablePath()
            outline.move(to:root)
            outline.addCurve(to:heel,control1:outside,control2:wrist)
            outline.addCurve(to:foot.point(2*profile,19),control1:foot.point(-w,14),control2:foot.point(-13,19))
            outline.addCurve(to:toe,control1:foot.point(20,19),control2:foot.point(w+4,11))
            outline.addCurve(to:inner,control1:fold,control2:inside)
            outline.closeSubpath()
            // Lighten both crossing limbs as they pass behind the
            // torso, so a change of depth order never flashes a dark seam.
            let exposure = near == front ? (near ? CGFloat(1):0) :
                (near ? 1-XiaoheiVolume.ease((turn-0.5)*2) : XiaoheiVolume.ease(turn*2))
            c.setFillColor((Self.farInk.blended(withFraction:exposure,of:Self.nearInk) ?? Self.nearInk).cgColor)
            c.addPath(outline)
            c.fillPath()
            if near {
                c.saveGState()
                c.setAlpha(1-XiaoheiVolume.ease(turn*2))
                c.setStrokeColor(XiaoheiArtwork.crease)
                c.setLineWidth(2)
                c.move(to:toe)
                c.addCurve(to:inner,control1:fold,control2:inside)
                c.strokePath()
                c.restoreGState()
            }
        }

        static let nearInk = NSColor(srgbRed:0.214,green:0.19,blue:0.165,alpha:1)
        static let farInk = NSColor(srgbRed:0.169,green:0.149,blue:0.134,alpha:1)

        func draw(_ pose: Pose, in c: CGContext) {
            c.saveGState()
            defer { c.restoreGState() }
            c.setLineCap(.round)
            c.setLineJoin(.round)
            tail(in:c)
            // As the chest faces the viewer both forelegs pass in front
            // of the belly. Retain the same four limbs across the midline.
            for foreground in [false,true] {
                if foreground { torso(in:c) }
                for limb in state.limbs {
                    let near = limb.side*facing < 0
                    let inFront = turn > 0.50 ? limb.front : near
                    if inFront == foreground { leg(limb,in:c) }
                }
            }
            // A single face is visible at any instant. Project the existing
            // three-quarter view only when the far cheek comes into view.
            if rotatedFace {
                c.translateBy(x:headCenter.x,y:headCenter.y)
                c.rotate(by:state.headRoll*facing)
                c.scaleBy(x:1,y:1+0.07*abs(state.headYaw)/0.7644)
                XiaoheiArtwork.felineHead(in:c,center:.zero,scale:0.91,yaw:state.headYaw*facing,
                    pitch:state.headPitch,roll:0,blink:state.blink,earFold:state.earFold)
            } else {
                c.concatenate(headTransform)
                head(pose,in:c)
                blink(pose,in:c,amount:state.blink)
            }
        }

        var rotatedFace: Bool { abs(state.headYaw) < 0.7644*0.90 }
        var headCenter: CGPoint {
            let a = spine.registration
            let x = a.x + (skull.x-a.x)*profile
            return CGPoint(x:x,y:XiaoheiVolume.mix(skull.y,a.y-181,turn))
        }

        // The original side plate and the existing rotating head share
        // the same cranium anchor. The eyes can lead the shoulders.
        var skull: CGPoint {
            let local = runningPlate ? CGPoint(x:369,y:296) : CGPoint(x:356,y:269)
            return local.applying(spine.head)
        }
        var headTransform: CGAffineTransform {
            let dx = headCenter.x-skull.x
            let dy = headCenter.y-skull.y
            return spine.head.concatenating(CGAffineTransform(translationX:dx,y:dy))
        }

        func tail(in c: CGContext) {
            let h = spine.hip, t = phase
            // The bend moves out along the tail. Ease the hook down behind
            // the hips as the cat accelerates or comes to a standstill.
            let low = 1 - spine.move*(1-spine.run)*(1-turn)*(1-XiaoheiVolume.clamp(abs(profile-trail)*0.85))
            let wave = spine.move
            func joint(_ x:CGFloat,_ y:CGFloat,_ u:CGFloat,_ v:CGFloat) -> CGPoint {
                let a = spine.registration
                let px = XiaoheiVolume.mix(x,u,low)
                let distance = XiaoheiVolume.clamp((193-px)/132)
                let aim = XiaoheiVolume.mix(profile,trail,distance*0.38)
                return CGPoint(x:a.x+(px-a.x)*aim,y:XiaoheiVolume.mix(y,v,low)+turn*(14+35*distance))
            }
            c.setLineWidth(35 - 4*low)
            c.setStrokeColor(Self.nearInk.cgColor)
            // Split one long gallop arc into two equal Bezier segments.
            // Both poses then have matching handles at their common bend.
            func halfway(_ a:CGPoint,_ b:CGPoint) -> CGPoint {
                CGPoint(x:(a.x+b.x)*0.5,y:(a.y+b.y)*0.5)
            }
            let base = CGPoint(x:196+h.x,y:312+h.y)
            let root = CGPoint(x:145+h.x,y:289+h.y-15*sin(t-0.3)*wave)
            let end = CGPoint(x:99+9*sin(t-1)*wave,y:243+36*(1-wave)-40*sin(t-1)*wave)
            let tip = CGPoint(x:59+10*sin(t-1.5)*wave,y:305+22*(1-wave)-37*sin(t-1.5)*wave)
            let l = halfway(base,root), m = halfway(root,end), r = halfway(end,tip)
            let u = halfway(l,m), v = halfway(m,r), mid = halfway(u,v)
            c.move(to:joint(184+h.x,322+h.y,base.x,base.y))
            let bend = joint(176+13*sin(t-0.8),194+8*cos(t-0.8),mid.x,mid.y)
            let tangent = CGPoint(x:XiaoheiVolume.mix(-6,v.x-mid.x,low)*profile,
                                  y:XiaoheiVolume.mix(-39,v.y-mid.y,low))
            c.addCurve(to:bend,control1:joint(101+h.x,276+h.y,l.x,l.y),
                       control2:CGPoint(x:bend.x-tangent.x,y:bend.y-tangent.y))
            let hook = joint(108+19*sin(t-1.6),195+14*cos(t-1.6),tip.x,tip.y)
            c.addCurve(to:hook,control1:CGPoint(x:bend.x+tangent.x,y:bend.y+tangent.y),
                       control2:joint(127+18*sin(t-1.4),161+12*cos(t-1.4),r.x,r.y))
            c.strokePath()
        }

        func torso(in c: CGContext) {
            let h = spine.hip, s = spine.shoulder
            let arch = spine.arch
            let back = CGPoint(x:215+h.x, y:287+h.y-arch*0.63)
            let chest = CGPoint(x:355+s.x, y:339+s.y)
            let base = CGPoint(x:149+h.x, y:369+h.y)
            let body = CGMutablePath()
            body.move(to:base)
            body.addCurve(to:back,control1:CGPoint(x:147+h.x,y:319+h.y-arch*0.4),
                       control2:CGPoint(x:176+h.x,y:back.y))
            body.addCurve(to:chest,control1:CGPoint(x:back.x+48,y:back.y-arch*0.35),
                       control2:CGPoint(x:343+s.x,y:297+s.y-arch*0.55))
            // Tuck the flank under the rising lumbar spine. The ribs keep
            // their depth even as the distance between the girdles shortens.
            body.addCurve(to:CGPoint(x:276+s.x,y:405+s.y-arch*0.32),
                       control1:CGPoint(x:358+s.x,y:380+s.y),
                       control2:CGPoint(x:321+s.x,y:405+s.y))
            body.addCurve(to:base,control1:CGPoint(x:221+h.x,y:405+h.y-arch*0.62),
                       control2:CGPoint(x:150+h.x,y:397+h.y))
            body.closeSubpath()
            let center = spine.registration.x
            let projected = XiaoheiArtwork.map(body) { q in
                let height = XiaoheiVolume.clamp((q.y-283)/123)
                let width = 1-0.42*turn
                return CGPoint(x:center+(q.x-center-7*turn)*width, y:q.y+turn*height*6)
            }
            c.setFillColor(Self.nearInk.cgColor)
            c.addPath(projected)
            c.fillPath()
        }

        // Keep the painted eyes, ears and cheeks intact. The neck contour
        // separates the head from the shoulder on each of the two plates.
        func head(_ pose: Pose, in c: CGContext) {
            c.saveGState()
            defer { c.restoreGState() }
            if pose == .walk {
                c.move(to:CGPoint(x:271,y:276))
                c.addCurve(to:CGPoint(x:356,y:357),control1:CGPoint(x:273,y:324),control2:CGPoint(x:310,y:352))
                c.addLine(to:CGPoint(x:478,y:357))
                c.addLine(to:CGPoint(x:478,y:116))
                c.addLine(to:CGPoint(x:240,y:116))
                c.addLine(to:CGPoint(x:240,y:276))
            } else {
                c.move(to:CGPoint(x:282,y:300))
                c.addCurve(to:CGPoint(x:343,y:364),control1:CGPoint(x:284,y:332),control2:CGPoint(x:307,y:350))
                c.addCurve(to:CGPoint(x:457,y:307),control1:CGPoint(x:386,y:389),control2:CGPoint(x:445,y:368))
                c.addLine(to:CGPoint(x:477,y:307))
                c.addLine(to:CGPoint(x:477,y:161))
                c.addLine(to:CGPoint(x:219,y:161))
                c.addLine(to:CGPoint(x:219,y:263))
            }
            c.closePath()
            c.clip()
            paint(pose,in:c)
        }
    }

    // The resting rig uses the sleeping plate's ground at y=393. The paws
    // tuck under the ribs first, followed by the chin and finally the tail.
    // Reversing the same progress lets a wake-up interrupt the descent.
    struct Rest {
        let fold, tuck, chin, wrap, close: CGFloat
        init(_ amount: CGFloat) {
            let ease = XiaoheiVolume.ease
            fold = ease(amount/0.62)
            tuck = ease((amount-0.18)/0.78)
            chin = ease((amount-0.29)/0.61)
            wrap = ease((amount-0.24)/0.73)
            close = ease((amount-0.30)/0.29)
        }

        func draw(in c: CGContext, blink: CGFloat) -> CGPoint {
            let mix = XiaoheiVolume.mix
            let ink = Stride.nearInk.cgColor
            let farInk = Stride.farInk.cgColor
            c.setLineCap(.round)
            c.setLineJoin(.round)
            let hip = CGPoint(x:214+18*tuck,y:291-33*tuck+21*fold)
            let back = CGRect(x:hip.x-77-43*tuck,y:hip.y-64-66*tuck,
                              width:156+86*tuck,height:122+112*tuck)
            let chest = CGPoint(x:316+6*tuck,y:294+42*fold)
            // A trailing arc passes down behind the hind paw before
            // reappearing on the near side and curling along the belly.
            let down = XiaoheiVolume.ease(wrap*1.85)
            let around = XiaoheiVolume.ease((wrap-0.22)/0.78)
            func tail(_ front: Bool) {
                if front != (wrap > 0.30) {return}
                let end = CGPoint(x:mix(60,132,down)+191*around, y:mix(255,353,down)+16*around)
                let path = CGMutablePath()
                path.move(to:CGPoint(x:hip.x-36-42*down,y:hip.y-33+44*down))
                path.addCurve(to:end,control1:CGPoint(x:mix(133,140,down),y:mix(211,352,down)),
                              control2:CGPoint(x:mix(88,128,down)+86*around,y:mix(204,361,down)+24*around))
                if front {
                    c.setLineWidth(39)
                    c.setStrokeColor(XiaoheiArtwork.crease)
                    c.addPath(path)
                    c.strokePath()
                }
                c.setLineWidth(32+4*down)
                c.setStrokeColor(ink)
                c.addPath(path)
                c.strokePath()
            }
            tail(false)
            // Let the front pads carry the weight until the flank and
            // the returning tail meet the ground.
            func contact(front: Bool, near: Bool) -> CGPoint {
                let home: CGFloat = front ? (near ? 326:369) : (near ? 183:228)
                let rest: CGFloat = front ? (near ? 356:405) : (near ? 226:248)
                let release = XiaoheiVolume.ease((wrap-0.73)/0.27)
                let y = 372 - (near ? 0:5) - (front ? 18*release:19*tuck)
                return CGPoint(x:mix(home,rest,fold),y:y)
            }
            func forepad(_ near: Bool) {
                let q = contact(front:true,near:near)
                let pad = CGRect(x:q.x-23-5*tuck,y:q.y-22-5*tuck,width:46+10*tuck,height:43+5*tuck)
                c.setFillColor(near ? ink:farInk)
                c.fillEllipse(in:pad)
                c.saveGState()
                c.setLineWidth(2)
                c.setAlpha(tuck)
                c.setStrokeColor(XiaoheiArtwork.crease)
                c.strokeEllipse(in:pad)
                c.restoreGState()
            }
            func paw(front: Bool, near: Bool) {
                let start = front ? chest : hip
                let q = contact(front:front,near:near)
                let root = CGPoint(x:start.x+(near ? -6:22),y:start.y+4)
                c.setLineWidth(42)
                c.setStrokeColor(near ? ink:farInk)
                c.move(to:root)
                c.addQuadCurve(to:q,control:CGPoint(x:q.x-7,y:q.y-25))
                c.strokePath()
                if front && chin < 0.86 { forepad(near) }
            }
            paw(front:false,near:false)
            paw(front:true,near:false)
            c.setFillColor(ink)
            c.fillEllipse(in:back)
            c.move(to:CGPoint(x:hip.x,y:back.minY))
            c.addCurve(to:CGPoint(x:chest.x+53,y:chest.y),
                       control1:CGPoint(x:hip.x+86,y:back.minY),control2:CGPoint(x:chest.x+51,y:chest.y-66))
            c.addCurve(to:CGPoint(x:hip.x-27,y:back.maxY-4),
                       control1:CGPoint(x:chest.x+47,y:chest.y+73-29*fold),
                       control2:CGPoint(x:hip.x-8,y:back.maxY+10))
            c.closePath()
            c.fillPath()
            paw(front:false,near:true)
            paw(front:true,near:true)

            let center = CGPoint(x:396-52*tuck,y:207+28*fold+26*chin)
            let angle = -0.27*chin
            let pin: CGPoint
            c.saveGState()
            c.translateBy(x:center.x,y:center.y)
            if close < 0.97 {
                // Use the exact standing cheek until the eye is shut.
                let size = Pose.stand.registration.scale/Pose.sleep.registration.scale
                c.scaleBy(x:size,y:size)
                XiaoheiStudio.standingHead(in: c, blink: max(blink, close))
                pin = CGPoint(x:center.x-66*size,y:center.y-83*size)
            } else if chin < 0.86 {
                c.rotate(by:angle)
                let scale = 1.06+0.06*tuck
                XiaoheiArtwork.felineHead(in:c,center:.zero,scale:scale,
                    yaw:0.7644*(1-0.95*chin),pitch:0.11*chin,
                    roll:0,blink:max(blink,close))
                pin = CGPoint(x:center.x-scale*(72*cos(angle)-76*sin(angle)),
                              y:center.y-scale*(72*sin(angle)+76*cos(angle)))
            } else {
                // Keep the exact ears, closed lids and cheek from the hold.
                c.translateBy(x:-344,y:-261)
                c.move(to:CGPoint(x:194,y:201))
                c.addQuadCurve(to:CGPoint(x:234,y:272),control:CGPoint(x:187,y:247))
                c.addCurve(to:CGPoint(x:330,y:352),control1:CGPoint(x:249,y:328),control2:CGPoint(x:295,y:356))
                c.addLine(to:CGPoint(x:457,y:326))
                c.addLine(to:CGPoint(x:457,y:62))
                c.addLine(to:CGPoint(x:309,y:62))
                c.addLine(to:CGPoint(x:309,y:167))
                c.addQuadCurve(to:CGPoint(x:258,y:196),control:CGPoint(x:276,y:174))
                c.addQuadCurve(to:CGPoint(x:194,y:201),control:CGPoint(x:192,y:175))
                c.closePath()
                c.clip()
                paint(.sleep,in:c)
                pin = CGPoint(x:center.x-113,y:center.y-48)
            }
            c.restoreGState()
            if chin >= 0.86 {
                forepad(false)
                forepad(true)
            }
            tail(true)
            return pin
        }
    }

    private static let lidPaint: CGGradient = {
        let ink = NSColor(srgbRed:0.20,green:0.177,blue:0.157,alpha:1)
        let rim = NSColor(srgbRed:0.192,green:0.169,blue:0.15,alpha:1)
        return CGGradient(colorsSpace:CGColorSpace(name:CGColorSpace.sRGB),
                          colors:[ink.cgColor,rim.cgColor,rim.withAlphaComponent(0).cgColor] as CFArray,
                          locations:[0,0.90,1])!
    }()

    static func blink(_ pose:Pose,in c:CGContext,amount:CGFloat) {
        guard amount>0.01 else {return}
        // A spring approaches 1 asymptotically. Close the aperture completely
        // before revealing the lid, including at the desktop's redraw rate.
        let closure = XiaoheiVolume.ease(amount/0.84)
        func eye(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ tilt:CGFloat) {
            c.saveGState()
            defer {c.restoreGState()}
            // In profile the eye almost touches the cheek. Confine the eyelid
            // to actual fur, even on a transparent window over a dark desktop.
            c.translateBy(x:0,y:512)
            c.scaleBy(x:1,y:-1)
            c.clip(to:CGRect(x:0,y:0,width:512,height:512),mask:cells[pose.rawValue])
            c.scaleBy(x:1,y:-1)
            c.translateBy(x:0,y:-512)
            c.translateBy(x:x,y:y)
            c.rotate(by:tilt)
            c.saveGState()
            c.scaleBy(x:w,y:h)
            let cover = CGRect(x:-1.10,y:-1.10,width:2.2,height:2.2)
            let lid = CGMutablePath()
            lid.addEllipse(in:cover)
            if closure < 0.98 {
                let gap = 1.12*(1-closure)
                let curve = 0.20*closure
                let span = sqrt(1-closure*closure)
                lid.move(to:CGPoint(x:-span,y:0))
                lid.addCurve(to:CGPoint(x:span,y:0),control1:CGPoint(x:-span,y:curve-1.35*gap),
                             control2:CGPoint(x:span,y:curve-1.35*gap))
                lid.addCurve(to:CGPoint(x:-span,y:0),control1:CGPoint(x:span,y:curve+1.35*gap),
                             control2:CGPoint(x:-span,y:curve+1.35*gap))
                lid.closeSubpath()
            }
            c.addPath(lid)
            c.clip(using:.evenOdd)
            c.drawRadialGradient(lidPaint,startCenter:.zero,startRadius:0,endCenter:.zero,endRadius:1.1,options:[])
            c.restoreGState()
            if closure >= 0.98 {
                c.setAlpha(XiaoheiVolume.ease((amount-0.74)/0.11))
                c.setStrokeColor(XiaoheiArtwork.lid)
                c.setLineWidth(w*0.115)
                c.setLineCap(.round)
                c.move(to:CGPoint(x:-0.70*w,y:0))
                c.addQuadCurve(to:CGPoint(x:w*0.70,y:0),control:CGPoint(x:0,y:w*0.40))
                c.strokePath()
            }
        }
        switch pose {
        case .walk: eye(396,251,38,64,-0.42)
        case .run: eye(412,286,39,64,-0.43)
        case .portrait: eye(159,223,58,76,0.07); eye(273,223,58,76,-0.07)
        case .stand: eye(432,194,47,75,-0.34)
        case .tap: eye(318,264,47,67,0.49)
        case .sit: eye(243,228,62,75,0.06); eye(340,220,42,68,-0.19)
        default:break
        }
    }

    // Eye anchors are in the same 512-point plates as the ear pins. Transform
    // the glasses with the skull, including the brief front view during a turn.
    private static func shades(_ pose: Pose, stride: Stride?, in c: CGContext) {
        c.saveGState()
        defer { c.restoreGState() }
        let ink = CatRenderer.rgb(0x181820).cgColor
        func frame(_ x: CGFloat, _ y: CGFloat, _ angle: CGFloat, _ span: CGFloat, _ width: CGFloat) {
            c.translateBy(x: x, y: y)
            c.rotate(by: angle)
            c.setLineCap(.round)
            c.setStrokeColor(ink)
            c.setLineWidth(10)
            c.move(to: CGPoint(x: span > 0 ? -span/2 : -width * 1.38, y: -26))
            c.addLine(to: CGPoint(x: span/2, y: -15))
            c.strokePath()
            for mid in (span > 0 ? [-span/2, span/2] : [0]) {
                let box = CGRect(x: mid - width/2, y: -47, width: width, height: 98)
                let lens = CGPath(roundedRect: box, cornerWidth: 31, cornerHeight: 34, transform: nil)
                c.setFillColor(CatRenderer.rgb(0x292c3a).cgColor)
                c.setStrokeColor(ink)
                c.setLineWidth(8)
                c.addPath(lens)
                c.drawPath(using: .fillStroke)
                c.setStrokeColor(CatRenderer.rgb(0xbbd8f4, 0.78).cgColor)
                c.setLineWidth(7)
                c.move(to: CGPoint(x: mid - width * 0.27, y: -4))
                c.addLine(to: CGPoint(x: mid - width * 0.06, y: -28))
                c.strokePath()
            }
        }
        if let stride {
            if stride.rotatedFace {
                let yaw = stride.state.headYaw * stride.facing
                frame(stride.headCenter.x + yaw * 52, stride.headCenter.y - 4,
                      stride.state.headRoll * stride.facing, 92, 83)
                return
            }
            c.concatenate(stride.headTransform)
        }
        switch pose {
        case .portrait: frame(216, 223, 0, 115, 106)
        case .walk: frame(396, 250, -0.42, 0, 84)
        case .run: frame(411, 285, -0.43, 0, 84)
        case .stand: frame(431, 194, -0.34, 0, 95)
        case .sit: frame(294, 224, -0.08, 99, 89)
        case .stalk: frame(330, 338, 0.1, 93, 84)
        case .wiggle: frame(370, 285, -0.22, 0, 82)
        case .sniff: frame(321, 278, 0.02, 99, 90)
        case .arch: frame(305, 244, 0.35, 0, 92)
        case .crouch: frame(372, 257, -0.55, 0, 94)
        case .flip: frame(330, 285, -0.14, 90, 80)
        case .land: frame(299, 307, -0.06, 91, 84)
        case .leap: frame(396, 130, -0.65, 0, 85)
        case .hop: frame(269, 127, 0, 87, 79)
        case .catchButterfly: frame(305, 134, -0.73, 0, 84)
        case .observe: frame(379, 238, -0.45, 98, 90)
        case .wave: frame(195, 216, -0.15, 99, 89)
        case .peek: frame(229, 283, 0.16, 100, 90)
        case .climb: frame(323, 141, -0.57, 0, 91)
        case .sign: frame(263, 205, 0, 103, 93)
        case .paw: frame(329, 266, 0.51, 0, 92)
        case .tap: frame(324, 269, 0.49, 0, 91)
        case .kick: frame(184, 185, -0.31, 88, 79)
        case .watch: frame(345, 274, -0.58, 93, 83)
        case .sleep, .stretch, .shake:
            // The closed-eye holds leave the glasses off while resting.
            break
        }
    }

    private static func standingHead(in c: CGContext, blink: CGFloat) {
        c.translateBy(x:-379,y:-213)
        c.move(to:CGPoint(x:271,y:217))
        c.addCurve(to:CGPoint(x:373,y:315),control1:CGPoint(x:282,y:272),control2:CGPoint(x:307,y:310))
        c.addLine(to:CGPoint(x:508,y:319))
        c.addLine(to:CGPoint(x:508,y:45))
        c.addLine(to:CGPoint(x:250,y:45))
        c.addLine(to:CGPoint(x:250,y:217))
        c.closePath()
        c.clip()
        paint(.stand,in:c)
        XiaoheiStudio.blink(.stand,in:c,amount:blink)
    }

    private static func drawBow(at pin: CGPoint, scale: CGFloat, in c: CGContext) {
        let bow=NSAttributedString(string:"🎀",attributes:[.font:NSFont.systemFont(ofSize:12/scale)])
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:true)
        bow.draw(at:CGPoint(x:pin.x-bow.size().width/2,y:pin.y-bow.size().height/2))
        NSGraphicsContext.restoreGraphicsState()
    }

    // Coordinates in the same foot space as the walk cycle. In the first
    // half of its cycle a paw bears weight and pulls. In the second it clears
    // the board, folds at the wrist, then reaches forward for the next pull.
    struct Stroke {
        let x, lift, load, extent: CGFloat
        init(_ phase: CGFloat, near: Bool, sand: Bool = false) {
            let a = phase / (2 * .pi) + (near ? 0 : 0.5)
            let u = a - floor(a)
            let ease = XiaoheiVolume.ease
            let draw = ease(u/0.49) - ease((u-0.55)/0.41)
            lift = ease((u-0.49)/0.22) * (1-ease((u-0.74)/0.24))
            load = (1-ease((u-0.42)/0.08)) * ease(u/0.07)
            extent = (near ? 0 : 4) + (sand ? 31 : 37)
            x = extent - (sand ? 23 : 19)*draw
        }
    }

    private static let coatGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: [CatRenderer.rgb(0x443a32).cgColor, Stride.nearInk.cgColor, CatRenderer.rgb(0x302923).cgColor] as CFArray,
        locations: [0, 0.54, 1])!

    private struct ContactRig {
        let p: CatRenderer.WalkerPose
        let hip, chest, head: CGPoint
        let angle, reach, sit, weight, breath: CGFloat
        let digging, drinking: Bool
        let near, far: Stroke
        let size: CGFloat = 0.43
        // Contact point on the chin of the original lowered-head painting.
        let lip = CGPoint(x: 33, y: 84)

        init(_ pose: CatRenderer.WalkerPose) {
            p = pose
            let b = pose.beat
            drinking = pose.contact == .drinking
            digging = pose.contact == .burying
            reach = pose.scratchStretch
            sit = pose.squat
            near = Stroke(pose.phase, near: true, sand: digging)
            far = Stroke(pose.phase, near: false, sand: digging)
            breath = sin(pose.time * 2.55) * 0.85
            // The shoulder rolls over the supporting leg. The pelvis counters
            // the pull, while the two rear feet stay at their planted anchors.
            weight = (near.load - far.load) * reach
            let pull = (near.load + far.load) * reach
            let rock = sin(2*pose.phase - 0.7) * reach
            hip = CGPoint(x: -21 - 7*sit - 3*reach + 1.6*rock + 2*b.lean,
                          y: -40 + 19*sit - 10*reach + 0.6*breath + 1.6*pull)
            chest = CGPoint(x: 15 + 3*b.lean + 3*reach - 5*sit + 2.2*rock,
                            y: -41 + 7*b.lean + 17*reach + 3*sit + 2.0*pull + breath - 2*b.swallow)
            let feed = pose.contact == .eating || drinking
            let dip = b.dip
            let aim: CGFloat = drinking ? -0.025 : -0.08
            let neutral: CGFloat = -0.56 - 0.12*b.rest - 0.11*b.swallow + 0.055*b.chew
            angle = neutral + (aim-neutral)*dip + (digging ? 0.49 : 0.27)*reach + 0.045*weight
            var h = CGPoint(x: 45 - 5*sit + 2.8*rock + 2*b.lean - 3*b.swallow,
                            y: -74 + 4*sit + (digging ? 22 : 14)*reach + 2*pull + 1.6*weight)
            h.y += breath - 5*b.rest - 6*b.swallow + 2.8*b.chew
            if feed {
                // Settle onto the front paws before reaching for the next bite.
                h.x -= 8*b.lean + 4*b.rest
                let target = pose.muzzleTarget ?? CGPoint(x: 50, y: -23)
                let jaw = lip.applying(CGAffineTransform(rotationAngle: aim))
                let x = max(23, min(52, target.x - jaw.x*size - (drinking ? 3 : 0)))
                let y = max(-70, min(-48, target.y - jaw.y*size - (drinking ? 10 : 0)))
                h.x += (x - h.x)*dip
                h.y += (y - h.y)*dip
                // A lap barely nods the head. Most of the travel is the tongue.
                if drinking { h.y -= 1.5 * (1 - pose.lap) * dip }
            }
            head = h
        }

        func draw(in c: CGContext) {
            c.saveGState()
            defer { c.restoreGState() }
            c.translateBy(x: CatRenderer.walkerFeet.x, y: CatRenderer.walkerFeet.y)
            c.scaleBy(x: p.facing, y: 1)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            let ink = Stride.nearInk.cgColor
            let dark = Stride.farInk.cgColor
            let crease = XiaoheiArtwork.crease
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            func curve(_ start: CGPoint, _ mid: CGPoint, _ end: CGPoint, _ color: CGColor, _ width: CGFloat) {
                c.setStrokeColor(color)
                c.setLineWidth(width)
                c.move(to: start)
                c.addQuadCurve(to: end, control: mid)
                c.strokePath()
            }
            let hx = hip.x, hy = hip.y, sx = chest.x, sy = chest.y
            // The base follows the pelvis. The tail tip lags the turn, with
            // a curl up on a stretch and a relaxed drop during a swallow.
            if p.contact == .eating || drinking {
                c.setFillColor(CatRenderer.rgb(0x211c26,0.13).cgColor)
                c.fillEllipse(in: CGRect(x: -46, y: -6, width: 80, height: 9))
                c.fillEllipse(in: CGRect(x: -42, y: -4, width: 26, height: 6))
                c.fillEllipse(in: CGRect(x: 7, y: -4, width: 25, height: 6))
            }
            let t = p.time*1.78
            let curl = reach * (digging ? 0.62 : 1)
            let wave = sin(t-0.6)
            let knot = pt(-78 + 11*curl + 3*wave, -60 - 18*curl + 21*sit + 5*wave)
            let tip = pt(knot.x - 11 + 26*curl + 3*sin(t-1.4),
                         knot.y + 19 - 46*curl + 6*sin(t-1.25))
            c.move(to: pt(hx-9,hy-8))
            c.addCurve(to: knot, control1: pt(hx-31,hy-31+20*curl+4*sin(t)),
                       control2: pt(knot.x+11,knot.y-9+24*curl))
            c.addCurve(to: tip, control1: pt(knot.x-11,knot.y+9-24*curl),
                       control2: pt(tip.x-1-22*curl,tip.y-8-3*curl))
            c.setStrokeColor(ink)
            c.setLineWidth(11.8)
            c.strokePath()

            // Continue the same coat shading across shoulder and haunch.
            func fillCoat(_ foreground: Bool) {
                if !foreground {
                    c.setFillColor(dark)
                    c.fillPath()
                    return
                }
                c.saveGState()
                c.clip()
                c.drawLinearGradient(coatGradient, start: pt(hx,hy-24), end: pt(hx-6,hy+42),
                                     options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
                c.restoreGState()
            }
            func rear(_ front: Bool) {
                let offset: CGFloat = front ? 0 : 14
                let x = -35 + offset + 6*sit + 5*reach
                let floor: CGFloat = front ? 0 : -3
                let knee = hx + 10 + offset
                c.move(to: pt(hx - 17 + offset, hy - 6))
                c.addCurve(to: pt(x-8,floor-8), control1: pt(hx-22+offset,hy+11),
                           control2: pt(x-9,floor-22))
                c.addCurve(to: pt(x+9,floor-5), control1: pt(x-9,floor+3), control2: pt(x+8,floor+2))
                c.addCurve(to: pt(knee,hy+4), control1: pt(x+5,floor-19), control2: pt(knee,hy+18))
                c.closePath()
                fillCoat(front)
                if front {
                    c.setLineWidth(0.74)
                    c.setStrokeColor(crease)
                    c.move(to: pt(knee,hy+4))
                    c.addCurve(to: pt(x+8,floor-11), control1: pt(knee,hy+16), control2: pt(x+9,floor-19))
                    c.strokePath()
                }
            }
            func fore(_ isNear: Bool) {
                let step = isNear ? near : far
                let lane: CGFloat = isNear ? 0 : 10
                let lift = step.lift * reach
                let clean = isNear && p.pose == .pawShake ? p.beat.dip : 0
                let x = XiaoheiVolume.mix(17+lane, step.x, reach) + 26*clean
                let floor = (isNear ? CGFloat(0) : -4) - (digging ? 11 : 6)*lift - 18*clean
                let shoulder = pt(sx - 10 + lane, sy - (isNear ? weight : -weight)*2)
                let elbow = pt(sx - 11 + lane - 4*reach - 4*lift, sy + 14 - 4*lift)
                let wrist = pt(x-9-6*reach, floor-12+4*reach)
                let toe = pt(x+10, floor-5)
                let limb = CGMutablePath()
                limb.move(to: shoulder)
                limb.addCurve(to: pt(x-9, floor-6), control1: elbow, control2: wrist)
                limb.addCurve(to: toe, control1: pt(x-8,floor+2), control2: pt(x+9,floor+2))
                limb.addCurve(to: pt(x+6,floor-12), control1: pt(x+11,floor-8), control2: pt(x+10,floor-11))
                limb.addCurve(to: pt(sx+11+lane,sy-1), control1: pt(x+3,floor-15-2*lift),
                              control2: pt(sx+10+lane,sy+13))
                limb.closeSubpath()
                c.addPath(limb)
                fillCoat(isNear)
                if isNear {
                    c.move(to: pt(shoulder.x,shoulder.y+6))
                    c.addCurve(to: pt(x-8, floor-4), control1: elbow, control2: wrist)
                    c.setStrokeColor(crease)
                    c.setLineWidth(0.75)
                    c.strokePath()
                    if reach > 0.01 {
                        c.saveGState()
                        c.setAlpha(reach)
                        curve(pt(x+8,floor-10),pt(x+2,floor-15),pt(sx+6,sy+3),crease,0.76)
                        c.restoreGState()
                    }
                    curve(pt(x+5,floor-1),pt(x+6,floor-3),pt(x+4,floor-5),crease,0.7)
                }
                if reach * step.load > 0.05 {
                    c.saveGState()
                    c.setAlpha(reach * step.load)
                    for d: CGFloat in [0, 3.2] {
                        curve(pt(x+5+d,floor-4), pt(x+10+d,floor-4), pt(x+9+d,floor+0.4),
                              CatRenderer.rgb(0xffe4b3).cgColor, 1.1)
                    }
                    c.restoreGState()
                }
            }
            rear(false)
            fore(false)
            // A single back and belly contour spans the hips and shoulder.
            // The chest sinks past the elbow, without scaling the hind legs.
            c.move(to: pt(hx-20,hy))
            c.addCurve(to: pt(hx+7,hy-24), control1: pt(hx-20,hy-17), control2: pt(hx-8,hy-27))
            c.addCurve(to: pt(sx+6,sy-21), control1: pt(hx+22,hy-22), control2: pt(sx-6,sy-23))
            c.addLine(to: head)
            c.addCurve(to: pt(sx-1,sy+19-6*reach), control1: pt(head.x-1,head.y+25),
                       control2: pt(sx+23,sy+16-5*reach))
            c.addCurve(to: pt(hx-16,hy+14), control1: pt(sx-21,sy+26-11*reach),
                       control2: pt(hx-9,hy+20))
            c.closePath()
            fillCoat(true)
            rear(true)
            fore(true)
            face(in: c)
        }

        func face(in c: CGContext) {
            c.translateBy(x: head.x, y: head.y)
            c.rotate(by: angle)
            c.scaleBy(x: size, y: size)
            let b = p.beat
            // Clip only the painted cheek, leaving the original tapping paw
            // behind. The neck and both paws now follow independent joints.
            c.saveGState()
            c.translateBy(x: -287, y: -246)
            c.move(to: CGPoint(x: 196, y: 228))
            c.addCurve(to: CGPoint(x: 310, y: 335), control1: CGPoint(x: 195,y: 300),
                       control2: CGPoint(x: 254,y: 345))
            c.addLine(to: CGPoint(x: 381,y: 310))
            c.addLine(to: CGPoint(x: 390,y: 108))
            c.addLine(to: CGPoint(x: 193,y: 108))
            c.closePath()
            c.clip()
            paint(.tap, in: c)
            let accessory = CatRenderer.walkerLook.accessory
            if accessory == .shades {
                c.translateBy(x: -2, y: -6)
                shades(.tap, stride: nil, in: c)
            }
            else { blink(.tap, in: c, amount: b.blink) }
            c.restoreGState()
            if accessory == .bow { drawBow(at: CGPoint(x: -58, y: -103), scale: size, in: c) }
            guard p.contact == .eating || drinking else { return }
            c.translateBy(x: lip.x, y: lip.y)
            let ink = Stride.nearInk.cgColor
            let pink = CatRenderer.rgb(0xff9394).cgColor
            if drinking && p.lap > 0.015 {
                let tip = CGPoint(x: 7*p.lap, y: 24*p.lap)
                c.move(to: CGPoint(x: -8, y: -5))
                c.addQuadCurve(to: tip, control: CGPoint(x: -6, y: tip.y+3))
                c.addQuadCurve(to: CGPoint(x: 6, y: -5), control: CGPoint(x: 15,y: tip.y+4))
                c.closePath()
                c.setFillColor(pink)
                c.fillPath()
            } else if !drinking {
                // Draw a tucked lower jaw and a small flake held between bites.
                let height = 7 + 7*b.morsel - 4*b.chew
                c.setFillColor(ink)
                c.fillEllipse(in: CGRect(x: -21, y: height-17, width: 27, height: 17))
                if b.morsel > 0.02 {
                    let w = 20*b.morsel*(1-0.5*b.chew)
                    c.setFillColor(CatRenderer.rgb(0xffae59).cgColor)
                    c.fillEllipse(in: CGRect(x: -0.45*w,y: 0,width: w,height: w*0.57))
                }
                c.setStrokeColor(XiaoheiArtwork.crease)
                c.setLineWidth(1.8)
                c.move(to: CGPoint(x: -15, y: 0))
                c.addQuadCurve(to: CGPoint(x: 6, y: -2), control: CGPoint(x: -6,y: height*0.74))
                c.strokePath()
            }
        }
    }

    static func draw(_ p:CatRenderer.WalkerPose, state s:XiaoheiRig.State, in c:CGContext) -> Bool {
        guard !cells.isEmpty, let pose=select(p,s) else {return false}
        if p.desktopActor, p.contact != .none, p.contact != .fishing {
            ContactRig(p).draw(in: c)
            return true
        }
        let feet=CatRenderer.walkerFeet, act=s.performance
        let direction = p.trick == nil ? (p.xiaoheiMotion?.heading ?? p.turnScale ?? p.facing) : p.facing
        let facing:CGFloat = direction < 0 ? -1:1
        let stride = pose == .walk || pose == .run ? Stride(pose,state:s,facing:facing,input:p) : nil
        let settling = p.pose == .curl && p.trick == nil && p.curl > 0 && p.curl < 1
        let rest = settling ? Rest(p.curl) : nil
        let a = stride?.spine.registration ?? (settling ? Pose.sleep : pose).registration
        let air=act.height>0 || p.pose == .air
        c.saveGState()
        defer {c.restoreGState()}
        if pose != .watch && p.pose != .climb && p.pose != .peek && p.pose != .air {
            let baseWidth: CGFloat = stride.map {146 - 33*$0.spine.run - 45*$0.turn} ?? (pose == .stand ? 136 : 113)
            let width = (rest.map {136 - 23*$0.tuck} ?? baseWidth) - act.height*0.79
            c.setFillColor(NSColor(srgbRed:0.44,green:0.48,blue:0.27,alpha:0.23-0.002*act.height).cgColor)
            c.fillEllipse(in:CGRect(x:feet.x-width/2,y:feet.y-5,width:width,height:9))
        }
        var anchor=feet, angle:CGFloat=0
        if pose == .sleep || pose == .watch { anchor.y -= (rest?.tuck ?? 1)*(0.6+0.6*sin(p.time*1.8)) }
        if air {
            anchor.y -= 51+act.height
            if p.pose == .air && pose != .leap { anchor.y=feet.y }
            if pose == .flip {
                angle=act.rotation+facing * .pi
                anchor.y -= 15*(1-act.height/51)
            }
            if pose == .leap {angle=facing*(p.pose == .air ? (p.air-0.43)*0.89 : -0.26*act.spring)}
        }
        switch pose {
        case .land:
            // Feet stay at the same baseline during the recovery.
            if p.pose == .land { angle = facing*0.042*sin(.pi*(p.landProgress ?? 0)/0.62) }
        case .climb:
            anchor=CatRenderer.climbAnchor(wallOnRight:facing>0)
            anchor.y += 3*sin(p.phase)
        case .peek:
            c.clip(to:CGRect(x:0,y:0,width:190,height:feet.y))
            anchor.y += (1-p.peekReveal)*86
            anchor.x += sin(p.time*1.7)*4
        case .stalk: anchor.y -= 1.2*(1-cos(p.phase*2))
        case .wiggle: angle = facing*0.052*sin(p.time*18)
        case .shake: angle = 0.075*sin(p.time*32)*sin(.pi*p.shake)
        case .paw: angle = 0.038*sin(p.time*34)
        case .wave: angle = facing*act.sweep*0.037
        case .catchButterfly: angle = facing*act.sweep*0.064
        case .sniff: angle = facing*0.045*sin(p.time*17)
        case .tap: angle = facing*0.06*cos(.pi*p.tap)
        case .kick: angle = facing*(0.7-p.kickAngle)*0.21
        default: break
        }
        c.translateBy(x:anchor.x,y:anchor.y)
        c.rotate(by:angle)
        c.scaleBy(x:facing*a.scale,y:a.scale)
        c.translateBy(x:-a.x,y:-a.y)
        var pin = earPins[pose.rawValue]
        if let rest {
            pin = rest.draw(in:c,blink:p.blink ? 1 : 0)
        } else if let stride {
            stride.draw(pose,in:c)
            pin = pin.applying(stride.headTransform)
            if stride.rotatedFace {
                // Keep the ribbon on its anatomical ear across the midline.
                // Hide it briefly when that ear passes behind the skull.
                let yaw = s.headYaw / 0.7644
                let side: CGFloat = yaw < -0.60 ? 1 : -1
                pin.x = stride.headCenter.x + side*facing*69
                pin.y = stride.headCenter.y - 69
                c.setAlpha(XiaoheiVolume.ease(abs(yaw+0.60)/0.24))
            }
        } else {
            paint(pose,in:c)
            if pose == .portrait && p.contact == .fishing {
                // Cover the two planted forelegs before drawing the raised pair.
                c.setFillColor(Stride.nearInk.cgColor)
                c.fillEllipse(in: CGRect(x: 145, y: 322, width: 140, height: 145))
            }
            blink(pose,in:c,amount:s.blink)
        }
        if p.desktopActor && CatRenderer.walkerLook.accessory == .shades && rest == nil {
            shades(pose, stride: stride, in: c)
        }
        if CatRenderer.walkerLook.accessory == .bow {
            drawBow(at: pin, scale: a.scale, in: c)
        }
        if pose == .sign, let text=p.signLines.first {
            let line=NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:26,weight:.semibold),.foregroundColor:NSColor.black])
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current=NSGraphicsContext(cgContext:c,flipped:true)
            c.translateBy(x:257,y:359)
            c.scaleBy(x:facing,y:1)
            line.draw(at:CGPoint(x:-line.size().width/2,y:-line.size().height/2))
            NSGraphicsContext.restoreGraphicsState()
        }
        return true
    }
}
