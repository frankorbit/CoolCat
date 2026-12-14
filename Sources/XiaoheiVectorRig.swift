import AppKit

/// One continuous four-limb skeleton. Yaw changes the projection and depth order,
/// never the animation state or the sign of the canvas transform.
enum XiaoheiRig {
    struct Limb {
        var root:XHPoint
        var knee:XHPoint
        var paw:XHPoint
        var front:Bool
        var side:CGFloat
    }
    /// All channels share the director clock. The pivot stays near the center of
    /// mass while the limbs, spine, head and tail move relative to it.
    struct Performance {
        var height: CGFloat = 0, rotation: CGFloat = 0, tuck: CGFloat = 0
        var squat: CGFloat = 0, spring: CGFloat = 0, arch: CGFloat = 0
        var bound: CGFloat = 0, hop: CGFloat = 0, reach: CGFloat = 0, butterfly: CGFloat = 0
        var rearLift: CGFloat = 0, landing: CGFloat = 0
        var wave: CGFloat = 0, sweep: CGFloat = 0, sit: CGFloat = 0
        var blink: CGFloat = 0, lookUp: CGFloat = 0

        init(_ p: CatRenderer.WalkerPose) {
            guard let (kind, t) = p.trick else { return }
            let ease = XiaoheiVolume.ease
            func pulse(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                ease((t-a)/(b-a)) * (1-ease((t-c)/(d-c)))
            }
            func leap(_ launch: CGFloat, _ duration: CGFloat, _ peak: CGFloat, flip: Bool) {
                let u = XiaoheiVolume.clamp((t-launch)/duration)
                let arc = 4*u*(1-u)
                height = peak*arc
                tuck = ease(arc) * (flip ? 1 : 0.55)
                spring = sin(u*2 * .pi)*arc
                if flip {
                    // Angular speed rises as the paws draw in and slows on extension.
                    rotation = -p.facing * 2 * .pi * ease(u)
                }
            }
            func absorb(_ contact: CGFloat) {
                rearLift += 7*pulse(contact-0.14,contact-0.02,contact,contact+0.095)
                landing += pulse(contact-0.09,contact+0.035,contact+0.055,contact+0.19)
            }
            switch kind {
            case .backflip:
                lookUp = pulse(0.08,0.20,0.28,0.44)
                squat = pulse(0.21,0.42,0.45,0.56)*0.90 + pulse(1.30,1.41,1.43,1.68)*0.78
                leap(0.56,0.74,51,flip:true)
                absorb(1.30)
                blink = pulse(0.46,0.52,0.55,0.65)
            case .wave:
                sit = pulse(0.06,0.46,1.58,2.02)
                wave = pulse(0.46,0.73,1.32,1.58)
                sweep = wave * sin((t-0.73)*5.5 * .pi)
                blink = pulse(0.87,0.97,1.08,1.22)
            case .doubleHop:
                squat = pulse(0.13,0.28,0.30,0.40)*0.58 + pulse(0.76,0.85,0.88,0.99)*0.78
                    + pulse(1.49,1.58,1.60,1.77)*0.62
                if t < 0.9 { leap(0.40,0.36,24,flip:false); hop = height/24 }
                else { leap(0.99,0.50,42,flip:false); bound = height/42 }
                absorb(0.76)
                absorb(1.49)
                lookUp = pulse(0.15,0.31,1.22,1.55)*0.8
            case .arch:
                arch = pulse(0.12,0.69,1.10,1.72)
            case .butterfly:
                butterfly = pulse(0,0.36,3.20,3.70)
                lookUp = pulse(0.13,0.50,1.92,2.47)
                reach = pulse(0.52,1.02,1.53,2.14)
                sweep = reach*sin((t-1.08)*10)
                blink = pulse(1.72,1.85,1.91,2.05)
            }
        }
    }
    struct State {
        var support: CGFloat
        var hipRise: CGFloat
        var arch: CGFloat
        var performance: Performance
        var headScale: CGFloat
        var gather: CGFloat
        var camera:XHCamera
        var body:XHPoint
        var radii:XHPoint
        var pitch:CGFloat
        var head:XHPoint
        var headYaw:CGFloat
        var headPitch:CGFloat
        var headRoll:CGFloat
        var blink:CGFloat
        var earFold:CGFloat
        var mouth:CGFloat
        var curl:CGFloat
        var seat:CGFloat
        var limbs:[Limb]
        var tail:[XHPoint]
        var headCenter:CGPoint { camera.project(head) }
        var mouthPoint:CGPoint {
            XiaoheiVolume.facePoint(CGPoint(x:0,y:61),center:headCenter,scale:headScale,yaw:headYaw,pitch:headPitch,roll:headRoll)
        }
        var bodyPath:CGPath {
            let rx=sqrt(pow(radii.x*cos(camera.yaw),2)+pow(radii.z*sin(camera.yaw),2))
            let ry=sqrt(radii.y*radii.y+pow(radii.z*cos(camera.yaw)*camera.elevation,2))
            return XiaoheiVolume.ellipse(camera.project(body),rx:rx,ry:ry,angle:-pitch*sin(camera.yaw))
        }
    }
    /// Fixed-length two-bone IK. Unreachable requests are clamped, never stretched.
    static func solve(root:XHPoint,paw target:XHPoint,front:Bool,side:CGFloat,
                      upper:CGFloat?=nil,lower:CGFloat?=nil,bendHint:XHPoint?=nil)->Limb {
        let a=upper ?? (front ? 20:19),b=lower ?? 20
        let delta=target-root,dir=delta*(1/max(0.0001,delta.length))
        let d=max(abs(a-b)+0.001,min(a+b-0.001,delta.length))
        let paw=root+dir*d
        let along=(a*a-b*b+d*d)/(2*d)
        let height=sqrt(max(0,a*a-along*along))
        var bend=bendHint ?? XHPoint(0,0,front ? -1:1)
        bend=bend-dir*bend.dot(dir)
        if bend.length<0.01 {bend=XHPoint(side,0,0)}
        bend=bend*(1/max(0.01,bend.length))
        return Limb(root:root,knee:root+dir*along+bend*height,paw:paw,front:front,side:side)
    }
    static func compression(_ p: CatRenderer.WalkerPose) -> CGFloat {
        switch p.pose {
        case .crouch: return XiaoheiVolume.ease(p.crouchProgress ?? 1)
        case .stalk, .wiggle: return 0.65
        case .air: return 1 - XiaoheiVolume.ease(p.air/0.20)
        case .land:
            let t = XiaoheiVolume.clamp(p.landProgress ?? 0.35)
            return sin(.pi*min(1,t*1.45))*(1-t*0.55)*0.8
        default: return 0
        }
    }
    // The two pairs land in sequence with a brief fully extended flight.
    // Stance duration also sets the stride amplitude and the contact lock.
    private static let gallopStance: CGFloat = 0.32
    static func state(_ p:CatRenderer.WalkerPose)->State {
        let clamp=XiaoheiVolume.clamp,ease=XiaoheiVolume.ease
        let phase=p.phase,time=p.time
        let moving:[RoamPose]=[.walk,.run,.stalk,.climb]
        let move=clamp(p.pose == .climb ? 1:(p.moveBlend ?? (moving.contains(p.pose) ? 1:0)))
        let run=clamp(p.runBlend ?? (p.pose == .run ? 1:0))*move
        let motion = p.xiaoheiMotion
        let act = Performance(p)
        let kick = p.pose == .kick ? ease(p.kickTime/0.57)*(1-ease((p.kickTime-1.08)/0.42)) : 0
        let seat = max(kick, act.sit, motion?.seat ?? (p.pose == .sit || p.pose == .sign ? 1 : 0))
        let tilt = motion?.tilt ?? 0, nose = motion?.sniff ?? 0, stretch = motion?.stretch ?? 0
        let curl=p.pose == .curl ? ease(p.curl):0
        let raw=motion?.heading ?? max(-1,min(1,p.turnScale ?? p.facing))
        let yaw=raw*0.98*(1-seat)*(1-act.hop)
        let turnLead = motion.map { ($0.look-raw)*0.20 }
            ?? (p.turnScale == nil ? 0 : sin((raw+1)*0.5 * .pi)*p.facing*0.10)
        var camera=XHCamera(yaw:yaw,origin:CatRenderer.walkerFeet)
        var body=XHPoint(0,-36+seat*9,-3-seat*4)
        var radii=XHPoint(20-seat,20+seat*5,34-seat*12)
        var head=XHPoint(0,-77.48-seat*1.52,35.52*(1-seat))
        var headYaw = (motion?.look ?? raw*(1-seat))*0.7644 + turnLead*(1-seat)
        var headPitch:CGFloat=0,headRoll:CGFloat=0,pitch:CGFloat=0
        var drop:CGFloat=0,headDrop:CGFloat=0,ear:CGFloat=0,jaw:CGFloat=0

        // Feet keep the director's distance clock. The shoulder follows the
        // paw, the head trails the shoulder, and the pelvis counters it.
        let walk = (1-run)*move
        let pursuit = motion?.pursuit ?? (p.pose == .stalk || p.pose == .wiggle ? 1 : 0)
        let quadruped = (1-seat)*(1-curl)
        let headScale = 0.46 - 0.032*quadruped
        // The nose leads the chest, but the eyes stay nearly level as the
        // shoulders rise and sink under it. Keep the seated portrait intact.
        head.z += quadruped*(5 - 8*run)
        let sway = sin(phase-0.4)*walk
        body.x += 1.65*sway
        head.x += 0.95*sin(phase-0.83)*walk
        drop = -(1-cos(2*phase-0.32))*0.95*walk - (1+sin(phase-0.22))*1.55*run
        headDrop = -(1-cos(2*phase-0.82))*0.58*walk - (1+sin(phase-0.62))*1.18*run
        pitch = 0.022*sin(2*phase-0.38)*walk - 0.064*sin(phase-0.3)*run
        headRoll = sway*0.026 + tilt*raw*0.31 - 0.04*raw*walk
        headDrop += quadruped*(1 - 4*(motion?.walking ?? walk) + 5*run)
        headPitch += 0.055*walk
        headYaw = max(-0.7644, min(0.7644, headYaw - tilt*raw*0.64 - nose*raw*0.57 - stretch*raw*0.28))
        head.x += tilt*raw*3.8
        headPitch -= tilt*0.08
        ear = run*0.18 + (motion?.twitch ?? 0)*0.44 + stretch*0.28
        // A bow starts in the forepaws. Keep the hind feet under the hips.
        pitch -= stretch*0.35 + nose*0.105
        drop += stretch*4 + nose*2
        headDrop += stretch*14 + nose*27 + seat*(1-seat)*10
        head.z += -stretch*6 - nose*3
        headPitch += stretch*0.22 + nose*0.21
        radii.z += stretch*4
        let crouch = max(act.squat, motion?.compression ?? compression(p))
        let support = (1-seat)*(1-curl)*(1-crouch)
        let hipRise = (6 + 1.6*sin(phase*2+0.55)*walk)*support + 6*act.arch
        let gather = (0.5-0.5*cos(phase+0.55))*run
        radii.z += 2.5*quadruped - 7*gather
        body.z -= 1.6*quadruped
        head.z -= 6*gather
        headYaw *= (1-act.sit)*(1-act.hop)*(1-kick*0.71)
        headYaw *= 1 - 0.95*act.tuck*(1-act.bound)*(1-act.hop)
        headYaw *= 1 - 0.14*act.reach
        head.z -= 14*act.hop + 15*act.reach
        headDrop -= 5*act.reach + 8*act.bound
        body.z -= 9*act.reach
        drop -= 11*act.reach
        pitch += 0.43*act.reach + 0.26*act.bound
        headRoll -= raw*(0.32*act.reach + 0.20*act.bound)
        headRoll += raw*0.19*kick
        if p.pose == .climb {headRoll = raw*0.82;head.z -= 5}
        headRoll += raw*(0.16*act.wave - 0.09*act.arch)
        headPitch += 0.06*act.tuck - 0.23*act.lookUp + 0.15*act.arch
        headDrop += 16*act.tuck + 21*act.arch - 3*act.lookUp + 2*support
        head.z += support*3 - 12*act.tuck - 9*act.arch
        body.x += raw*act.wave*3
        head.x += raw*act.wave*4
        radii.z += 4*support - 6*act.tuck - 3*act.arch
        pitch += 0.09*act.spring - 0.10*act.landing
        ear += 0.35*act.tuck + 0.22*act.arch
        var air: CGFloat = 0, foreReach: CGFloat = 0, hindTrail: CGFloat = 0
        ear += 0.25*pursuit
        headYaw *= 1-0.66*pursuit
        headDrop += 19*pursuit
        headPitch += 0.13*pursuit
        switch p.pose {
        case .stand,.sit,.sign:
            radii.y += sin(time*2.1)*0.5
            headDrop += sin(time*2.1)*0.35*(1-move)
        case .air:
            let progress=clamp(p.air)
            air=sin(.pi*progress)
            drop -= air*3;headDrop -= air*3
            // Open the forelimbs, let the hindquarters trail the push-off,
            // then swing them underneath while the chest pitches forward.
            foreReach = ease(progress/0.28)*(1-ease((progress-0.72)/0.28))
            hindTrail = ease(progress/0.30)*(1-ease((progress-0.52)/0.42))
            pitch = sin(progress*2 * .pi)*0.165
            headPitch -= pitch*0.52
            ear=0.18
            head.z -= air*5
            headRoll -= raw*air*0.22
        case .land:
            let progress=clamp(p.landProgress ?? 0.35)
            if p.skidding {pitch = -sin(.pi*progress)*0.14}
            else { pitch -= sin(.pi*min(1,progress*1.65))*0.12 }
        case .bodyShake:
            let envelope=sin(.pi*clamp(p.shake))
            camera.yaw += sin(time*32)*0.09*envelope
            headRoll=sin(time*32+0.5)*0.38*envelope
            headYaw *= 1-envelope
            ear += envelope*0.6
        case .pawShake, .knockTap:
            let amount = sin(.pi*clamp(p.pose == .pawShake ? p.shake : p.tap))
            headRoll += raw*amount*0.32
            headDrop += amount*7
            headPitch += amount*0.35
        case .kick:
            let motion=CatRenderer.kickBody(p.kickTime)
            pitch=motion.tilt*0.6;drop=motion.drop
        default:break
        }
        // Lower the whole silhouette as the spine extends. Leave room for
        // the planted paws and keep the ears clear of the top of the canvas.
        let extensionAmount = (0.5 + 0.5*cos(phase)) * run
        drop += crouch*14 + run*4 + extensionAmount*3
        headDrop += crouch*20 + run*6 + extensionAmount*2 - air*5
        headPitch += crouch*0.16
        head.z += -6*crouch + 2*extensionAmount + 4*air
        radii.y -= crouch*1.5 + run*3
        radii.z += extensionAmount*3 + air*4
        if p.pose == .wiggle {
            body.x = sin(time*18)*4.2
            pitch -= 0.29
            drop -= 7
            headDrop -= 15
            headYaw = raw*0.74
        }
        if p.injuries.contains(.limp) && moving.contains(p.pose) {
            drop += pow(max(0,sin(phase)),3)*3;headRoll += sin(phase)*0.025
        }
        if let beat=p.musicBeat, p.pose == .stand || p.pose == .sit {
            body.x += sin(beat)*1.3;headRoll += sin(beat)*0.055
            headDrop += (1-cos(beat*2))*1.2
        }
        if let age=p.feedAge {
            for bite:CGFloat in [1.25,1.95,2.65] {
                let t=(age-bite)/0.24
                if t>0 && t<1 {jaw=sin(.pi*t)*0.45;headPitch += jaw*0.1}
            }
        }
        body.y += drop;head.y += headDrop
        if curl>0 {
            body.y=XiaoheiVolume.mix(body.y,-34,curl)
            body.z = XiaoheiVolume.mix(body.z, 13, curl)
            radii=XHPoint(20+curl*10,20+curl*10,34+curl*10)
            head.y=XiaoheiVolume.mix(head.y,-45,curl)
            head.z=XiaoheiVolume.mix(head.z,-22,curl)
            headYaw *= 1-curl*1.18;headPitch += curl*0.21
            headRoll -= curl*0.17*raw
        }
        if p.asleep {radii.y += sin(time*1.8)*0.6;head.y += sin(time*1.8)*0.3}
        func articulate(_ q:XHPoint)->XHPoint {
            let v=q-body
            return XHPoint(q.x,body.y+v.y*cos(pitch)-v.z*sin(pitch),body.z+v.z*cos(pitch)+v.y*sin(pitch))
        }
        let stableY = head.y
        head=articulate(head)
        head.y = XiaoheiVolume.mix(head.y,stableY,0.68*move*(1-stretch))
        var limbs:[Limb]=[]
        for front in [false,true] {for side:CGFloat in [-1,1] {
            let bind=XiaoheiBodyMesh.restLimb(front:front,side:side)
            let folded = XHPoint(side*(front ? 11:15),front ? -42:-28,front ? 12:-13)
            var root = bind.root*(1-seat) + folded*seat + XHPoint(body.x,drop,0)
            if front {
                root.x -= side*9*quadruped
                root.z += 10*quadruped
            } else {
                root.y -= support*1.5
                root.z -= 2*quadruped
            }

            let counter: CGFloat = front ? 1 : -1
            root.z += counter*side*(sway*0.8 + run*sin(phase)*1.4)
            root.y += counter*side*cos(phase)*1.2*walk
            let tucked = XHPoint(side*(front ? 10:19),-2,front ? 16:-9)
            var foot = bind.paw*(1-seat) + tucked*seat
            // Keep the two hind paws apart, with the forepaws under the chest.
            foot.x += side*(front ? -11.6:6)*quadruped
            foot.z += (front ? 13 : -1)*quadruped
            if moving.contains(p.pose) || p.pose == .stand || p.pose == .land || p.pose == .sit {
                // RoamDirector already converts world travel to canvas units.
                // The viewer scale is applied only once, by RoamWindow.
                let phases = phases(phase, front:front, side:side)
                let distance: CGFloat = p.pose == .climb ? 48 : (p.pose == .stalk ? 28 : (motion?.stride ?? 44))
                let walk = step(phase:phases.walk,stance:0.60,amplitude:distance*0.30,lift:front ? 9:7)
                let gallop = step(phase:phases.run,stance:gallopStance,amplitude:(motion?.gallop ?? 88)*gallopStance/2,lift:front ? 16:14)
                let stride=(walk.x*(1-run)+gallop.x*run)*move
                // Swing along the animal's long axis. A reach comes from the
                // shoulder blade sliding forward, not a sideways splay.
                let reach = stride/sin(0.98)
                foot.z += reach
                root.z += reach*(front ? 0.46:0.35)
                root.y += abs(reach)*0.12
                foot.y += (walk.y*(1-run)+gallop.y*run)*move
            }
            let transfer = ease((seat - (side < 0 ? 0 : 0.42))/0.58)
            foot.y -= sin(.pi*transfer)*(front ? 5:3)
            if front {
                let reach = ease(min(1,stretch*1.38))
                foot.z += 58*reach + nose*3
                root.z += 27*reach
                foot.y -= sin(.pi*reach)*4
            }
            if p.pose == .air {
                // A small lead on one foreleg keeps both wrists readable.
                foot.z += front ? (46+side*4)*foreReach : -28*hindTrail+9*(1-hindTrail)*air
                root.z += front ? 13*foreReach : -8*hindTrail
                foot.y -= front ? 51*air*(1-ease((p.air-0.55)/0.42)) : 6*air+8*ease((p.air-0.55)/0.40)
            }
            if !front, p.pose == .land, !p.skidding {
                foot.y -= 8*(1-ease((p.landProgress ?? 1)/0.34))
            }
            foot.z += (front ? 3 : 4)*crouch
            foot.y -= (front ? 25 : 20)*act.tuck
            if !front { foot.y -= act.rearLift }
            // Push off on the trailing hind foot and reach with the leading wrist.
            let airbornePhase = phases(phase,front:front,side:side).run / (2 * .pi)
            let swing = (airbornePhase-floor(airbornePhase)-gallopStance)/(1-gallopStance)
            let flight = run * ease((cos(phase+0.69)-0.4)/0.6) * ease(min(swing,1-swing)*7)
            if front {
                foot.z += 26*flight
                root.z += 13*flight
                foot.y -= 16*flight
            } else {
                foot.z -= 26*flight
                root.z -= 14*flight
                foot.y -= 17*flight
            }
            foot.z += (front ? -11 : 18)*act.tuck + (front ? 7 : -8)*act.spring
            foot.z += (front ? -5 : 6)*act.arch + (front ? 26 : -17)*act.bound
            if front {
                foot.y -= 24*act.hop + 36*act.bound
                foot.z += 16*act.bound
                root.z += 12*act.bound
                foot.x += side*act.hop*3
            }
            if curl>0 {
                root.y=XiaoheiVolume.mix(root.y,-21,curl)
                root.z=XiaoheiVolume.mix(root.z,front ? -18:20,curl)
                foot.z=XiaoheiVolume.mix(foot.z,front ? -36:24,curl)
                foot.x *= 1-curl*0.18
            }
            let near = side*(p.facing>=0 ? 1:-1)<0
            if front {
                // Standing on the hind feet, reach from the shoulder blade.
                let swat = near ? act.reach : 0
                root.y -= 18*act.reach
                foot.y -= 61*act.reach + 36*swat + 4*act.sweep*act.reach
                foot.z += 29*swat
                root.z += 12*swat
                foot.x -= side*24*act.reach
                foot.y -= 40*kick
                foot.x += side*4*kick
            } else if near && kick > 0 {
                let strike = ease((p.kickTime-0.65)/0.15)*(1-ease((p.kickTime-1.1)/0.35))
                let dx = raw * (18 + 32*strike*cos(p.kickAngle))
                root.x += (dx*0.52-root.x)*kick
                foot.x += (dx-foot.x)*kick
                foot.y -= kick*(8+26*strike*sin(p.kickAngle))
            }
            if front && near {
                foot.x += side*(31*act.wave + 5*act.sweep)
                foot.y -= 58*act.wave - 5*act.sweep
                foot.z += act.wave*4
                if p.pose == .pawShake {
                    let env=sin(.pi*clamp(p.shake))
                    foot.y -= env*20;foot.z += env*(7+sin(time*42)*5)
                }
                if p.pose == .knockTap {
                    let t=clamp(p.tap)
                    foot.z += sin(.pi*t)*53;root.z += sin(.pi*t)*17;foot.y -= sin(.pi*t)*10
                }

                if p.injuries.contains(.limp),p.pose == .stand {foot.y -= 5}
            }
            root=articulate(root)
            // A desktop floor is a screen-space line. Feet remain on that line as
            // the body rotates in depth; swing height is carried by foot.y.
            foot.y -= camera.depth(foot)*camera.elevation
            if let contacts=p.xiaoheiContacts,contacts.count==4 {
                let target=contacts[limbs.count],depth=camera.depth(foot)
                foot=XHPoint(target.x*cos(camera.yaw)-depth*sin(camera.yaw),
                    target.y-depth*camera.elevation,target.x*sin(camera.yaw)+depth*cos(camera.yaw))
            }
            limbs.append(solve(root:root,paw:foot,front:front,side:side))
        }}
        // The tail base follows the pelvis. A slower independent arc keeps
        // the tip from snapping to each beat when the gait accelerates.
        let wave = sin(time*2.45) + 0.24*walk*sin(phase-0.2)
        let ripple = sin(time*2.45-1.1) + 0.21*walk*sin(phase-1.35)
        // The tail is attached to the moving pelvis. Its free end can lift
        // without taking the root off the haunch or going through the floor.
        let raised = max(crouch, run, air, stretch)
        var tail = [
            XHPoint(body.x,body.y+10,-25),
            XHPoint(wave*3,-10-raised*22,-46),
            XHPoint(wave*5,-15-raised*23+wave*4-stretch*13,-66),
            XHPoint(ripple*7,-16-raised*15+ripple*6-stretch*26,-76)
        ]
        // Carry the tail from the sacrum. The upper curve follows the hips
        // while the softer end lags, then hooks up during the arched stretch.
        let carry = max(support,0.60*act.squat)*(1-air)*(1-act.reach)
        let high = [XHPoint(body.x,body.y-7-hipRise,-34),
                    XHPoint(wave*3,-67+wave*4+25*run,-86),
                    XHPoint(wave*8,-145+wave*7+run*94,-75),
                    XHPoint(ripple*8,-104+ripple*6+run*62,-45-run*42)]
        let level = [XHPoint(0,-47,-29),XHPoint(wave*2,-74,-45),
                     XHPoint(wave*5,-81,-78),XHPoint(ripple*5,-57+wave*6,-92)]
        let flag = clamp(walk+stretch+run)
        let lift = [XHPoint(0,-48,-26),XHPoint(0,-56,-61),
                    XHPoint(wave*6,-105,-71),XHPoint(ripple*5,-100,-45)]
        let tuckedTail = [XHPoint(0,-43,-21),XHPoint(0,-63,-54),
                          XHPoint(0,-52,-80),XHPoint(0,-27,-81)]
        for i in tail.indices {
            tail[i] = tail[i]*(1-carry) + (level[i]*(1-flag)+high[i]*flag)*carry
            tail[i] = tail[i]*(1-act.arch) + lift[i]*act.arch
            let gather = act.tuck*(p.trick?.kind == .backflip ? 1 : 0.28)
            tail[i] = tail[i]*(1-gather) + tuckedTail[i]*gather
        }
        if p.pose == .climb {
            tail = [XHPoint(0,-30,-27),XHPoint(0,-20,-58),XHPoint(0,-52,-94),XHPoint(0,-65+6*wave,-74)]
        }
        if p.pose == .air {
            // Unfurl from the base. The tip trails takeoff, then rises as
            // the forepaws reach down. Keep the arc inside the walker panel.
            let sweep = sin(p.air * 2 * .pi)
            let flight = [
                articulate(XHPoint(body.x,body.y-7,-31)),
                XHPoint(wave*2,-47+5*sweep,-56),
                XHPoint(wave*4,-44+15*sweep,-76),
                XHPoint(ripple*6,-49+21*sweep,-93)
            ]
            for i in tail.indices {
                let v = ease(air*(2.3-0.22*CGFloat(i)))
                tail[i] = tail[i]*(1-v) + flight[i]*v
            }
        }
        // Keep the tip trailing a turn, then lay the tail beside the hips.
        let lag = raw - (motion?.tail ?? raw)
        let trail = motion?.tail ?? raw
        let rest = [XHPoint(0,-20,-17), XHPoint(-raw*25,-12,-25),
                    XHPoint(-trail*44,-8,-16), XHPoint(-trail*61,-9+ripple*2,-4)]
        for i in tail.indices {
            let u = CGFloat(i)/3
            tail[i].x += lag*32*u*u + (1-abs(raw))*32*u
            let weight = ease((seat-0.14*u)/(1-0.14*u))
            tail[i] = tail[i]*(1-weight) + rest[i]*weight
        }
        let wrap = max(curl, crouch*(1-0.57*act.squat))
        if wrap > 0 {
            let tucked = [XHPoint(0,-22,-22), XHPoint(-15,-9,-49),
                          XHPoint(-26,-36,-68), XHPoint(-21,-54,-42)]
            let curled = [XHPoint(0,-32,32), XHPoint(-8,-22,78),
                          XHPoint(-37,-14,65), XHPoint(-41,-15,26)]
            for i in tail.indices {
                let target = tucked[i]*(1-curl) + curled[i]*curl
                tail[i] = tail[i]*(1-wrap) + target*wrap
            }
        }
        return State(support:support,hipRise:hipRise,arch:act.arch*13+act.tuck*4,
            performance:act,headScale:headScale,gather:gather,camera:camera,body:body,radii:radii,pitch:pitch,head:head,headYaw:headYaw,
            headPitch:headPitch,headRoll:headRoll,blink:max(p.pose == .bodyShake ? sin(.pi*clamp(p.shake)) : 0,act.blink,motion?.blink ?? (p.blink ? 1:0),p.asleep ? 1:curl*0.96),earFold:ear,
            mouth:jaw,curl:curl,seat:seat,limbs:limbs,tail:tail)
    }
    private static func phases(_ phase: CGFloat, front: Bool, side: CGFloat) -> (walk: CGFloat, run: CGFloat) {
        let walk: CGFloat = front ? (side < 0 ? 1.5 * .pi : 0.5 * .pi) : (side < 0 ? 0 : .pi)
        // A stagger between the two paws leaves a brief suspended phase.
        return (phase + walk, phase + (front ? 0 : .pi) + (side < 0 ? 0 : 0.25))
    }

    static func swing(phase: CGFloat, limb: Limb) -> (walk: CGFloat, run: CGFloat) {
        let p = phases(phase,front:limb.front,side:limb.side)
        func progress(_ angle: CGFloat, stance: CGFloat) -> CGFloat {
            let t = angle / (2 * .pi)
            return max(0, (t-floor(t)-stance)/(1-stance))
        }
        return (progress(p.walk,stance:0.60),progress(p.run,stance:gallopStance))
    }

    static func inStance(phase: CGFloat, limb: Limb, run: CGFloat) -> Bool {
        let p = phases(phase, front: limb.front, side: limb.side)
        func cycle(_ a: CGFloat) -> CGFloat { let t = a / (2 * .pi); return t - floor(t) }
        return (run < 0.99 && cycle(p.walk) < 0.60) || (run > 0.01 && cycle(p.run) < gallopStance)
    }

    /// The stance portion moves backward at constant speed while the world moves forward.
    /// A Hermite swing preserves the endpoint velocity and has zero vertical velocity at contact.
    static func step(phase:CGFloat,stance:CGFloat,amplitude:CGFloat,lift:CGFloat)->CGPoint {
        let turns=phase/(2 * .pi),u=turns-floor(turns)
        if u<stance {return CGPoint(x:amplitude*(1-2*u/stance),y:0)}
        let t=(u-stance)/(1-stance),t2=t*t,t3=t2*t
        let slope = -2*amplitude/stance*(1-stance)
        let x=(2*t3-3*t2+1)*(-amplitude)+(t3-2*t2+t)*slope+(-2*t3+3*t2)*amplitude+(t3-t2)*slope
        // Break contact quickly, then settle the toes gently before loading.
        let swing = t + 0.16*t*(1-t)
        return CGPoint(x:x,y:-pow(sin(.pi*swing),2)*lift)
    }
    static func drawBody(_ s:State,pose p:CatRenderer.WalkerPose,in ctx:CGContext) {
        XiaoheiArtwork.body(s,pose:p,in:ctx)
    }
    static func drawForegroundPaws(_ s:State,pose p:CatRenderer.WalkerPose,in ctx:CGContext) {
        guard s.performance.wave > 0 || s.performance.reach > 0 || s.performance.hop > 0 || [.pawShake,.knockTap,.kick,.curl,.air].contains(p.pose) else {return}
        XiaoheiArtwork.body(s,pose:p,in:ctx,foregroundOnly:true)
    }
    static func drawHead(_ s:State,pose p:CatRenderer.WalkerPose,in ctx:CGContext) {
        XiaoheiArtwork.felineHead(in:ctx,center:s.headCenter,scale:s.headScale,yaw:s.headYaw,pitch:s.headPitch,
            roll:s.headRoll,blink:s.performance.wave > 0 ? (p.blink ? 1:0) : s.blink,
            wink:s.performance.wave*s.performance.blink,happy:p.petting,mouth:s.mouth,earFold:s.earFold,
            gaze:CGPoint(x:p.xiaoheiMotion?.gaze.x ?? 0,y:(p.xiaoheiMotion?.gaze.y ?? 0) - 0.45*s.performance.lookUp))
    }
}

/// Per-window contact history, never shared between pets or preview renderers.
/// Coordinates are screen points with Y down, before the window's display scale.
struct XiaoheiContacts {
    private var motion = XiaoheiMotion()
    private var anchors:[CGPoint?]=Array(repeating:nil,count:4)
    private var replantStart:[CGPoint?]=Array(repeating:nil,count:4)
    private var replantAge:[CGFloat]=Array(repeating:0,count:4)
    private var lastTime:CGFloat?
    private var lastOrigin:CGPoint?
    // Residual displacement when a planted foot enters swing. Releasing the
    // constraint must not teleport the paw to the unconstrained animation.
    private var releaseOffset = Array(repeating: CGPoint.zero, count: 4)
    private var releaseAge = Array(repeating: CGFloat(1), count: 4)
    private(set) var planted=[Bool](repeating:false,count:4)
    mutating func update(_ input:CatRenderer.WalkerPose,origin:CGPoint,scale:CGFloat,verticalScale:CGFloat? = nil)->CatRenderer.WalkerPose {
        let sy = verticalScale ?? scale
        var p=input;p.xiaoheiContacts=nil
        let eligible:[RoamPose]=[.stand,.walk,.run,.stalk,.crouch,.land,.sit]
        let dt=max(0,min(0.05,p.time-(lastTime ?? p.time)))
        if let t=lastTime,p.time<t || p.time-t>0.2 {self=Self()}
        if let lastOrigin,hypot(origin.x-lastOrigin.x,origin.y-lastOrigin.y)>80*scale {self=Self()}
        p.xiaoheiMotion = motion.sample(p)
        motion.rephase(&p)
        guard eligible.contains(p.pose), p.trick == nil || XiaoheiRig.Performance(p).height == 0, scale>0,sy>0 else {
            // A pause ends world-space foot locks, not the animation clock.
            if lastTime != nil { self = Self(motion: motion) }
            return p
        }
        let nominal=XiaoheiRig.state(p)
        lastTime=p.time;lastOrigin=origin
        let move = p.moveBlend ?? ([RoamPose.walk,.run,.stalk].contains(p.pose) ? 1:0)
        let run = (p.runBlend ?? (p.pose == .run ? 1:0)) * move
        var targets:[CGPoint]=[]
        for (i,l) in nominal.limbs.enumerated() {
            let q=nominal.camera.project(l.paw)
            let local=CGPoint(x:q.x-CatRenderer.walkerFeet.x,y:q.y-CatRenderer.walkerFeet.y)
            let world=CGPoint(x:origin.x+local.x*scale,y:origin.y+local.y*sy)
            // Follow the same blended paw trajectory as the rig. At a gait
            // transition neither the walk nor the gallop clock alone tells
            // us if a paw has touched down. Never lock a raised paw in air.
            let grounded = local.y >= -2.05
            let still = move < 0.03 || p.pose == .land || p.pose == .crouch || p.pose == .sit
            let support = grounded && (still || XiaoheiRig.inStance(phase:p.phase, limb:l, run:run))
            var target = world
            if support && releaseAge[i] >= 1 && replantStart[i] == nil {
                if anchors[i] == nil { anchors[i] = world }
                if let anchor = anchors[i] {
                    let root = nominal.camera.project(l.root)
                    let x = (anchor.x - origin.x) / scale
                    let y = (anchor.y - origin.y) / sy
                    let reach = hypot(x - (root.x - CatRenderer.walkerFeet.x),
                                      y - (root.y - CatRenderer.walkerFeet.y))
                    let drift = hypot(x - local.x, y - local.y)
                    if reach > (l.front ? 37 : 36) || drift > 10 {
                        replantStart[i] = anchor
                        replantAge[i] = 0
                        anchors[i] = nil
                    }
                    target = anchor
                }
            } else if let anchor = anchors[i] {
                anchors[i] = nil
                releaseOffset[i] = CGPoint(x:anchor.x-world.x, y:anchor.y-world.y)
                releaseAge[i] = 0
            }
            if releaseAge[i] < 1 {
                releaseAge[i] = min(1, releaseAge[i] + dt / 0.085)
                let weight = 1 - XiaoheiVolume.ease(releaseAge[i])
                target.x += releaseOffset[i].x * weight
                target.y += releaseOffset[i].y * weight
            }
            if let start=replantStart[i] {
                replantAge[i] += dt
                let t=min(1,replantAge[i]/0.12),e=XiaoheiVolume.ease(t)
                target=CGPoint(x:start.x+(world.x-start.x)*e,
                    y:start.y+(world.y-start.y)*e-sin(.pi*t)*7*sy)
                if t>=1 {replantStart[i]=nil;anchors[i]=support ? world:nil}
            }
            planted[i] = anchors[i] != nil
            targets.append(CGPoint(x:(target.x-origin.x)/scale,y:(target.y-origin.y)/sy))
        }
        p.xiaoheiContacts=targets
        return p
    }
}

/// Per-window animation channels. Sampling is independent of how often AppKit
/// redraws a frame. Short pauses keep the cat on its feet.
struct XiaoheiMotion {
    struct Sample {
        var stride: CGFloat = 60, gallop: CGFloat = 112
        var seat: CGFloat = 0, heading: CGFloat = 0, look: CGFloat = 0, tail: CGFloat = 0
        var tilt: CGFloat = 0, sniff: CGFloat = 0, stretch: CGFloat = 0
        var blink: CGFloat = 0, twitch: CGFloat = 0, compression: CGFloat = 0
        var gaze = CGPoint.zero
        var pursuit: CGFloat = 0, walking: CGFloat = 0
    }

    // Analytic critically damped response. Retain velocity when interrupted.
    private struct Channel {
        var value: CGFloat = 0, velocity: CGFloat = 0
        mutating func follow(_ target: CGFloat, _ rate: CGFloat, _ dt: CGFloat) -> CGFloat {
            let offset = value - target, slope = velocity + rate * offset
            let decay = exp(-rate * dt)
            value = target + (offset + slope * dt) * decay
            velocity = (velocity - slope * rate * dt) * decay
            return value
        }
    }

    private enum Rest: CaseIterable { case observe, sniff, stretch }
    private var sourcePhase: CGFloat?
    private var gait: CGFloat = 0
    private var pause: CGFloat = 0
    private var rest = Rest.observe
    private var nextRest = 0
    private var time: CGFloat?
    private var seat = Channel(), heading = Channel(), look = Channel(), tail = Channel()
    private var tilt = Channel(), sniff = Channel(), stretch = Channel(), eyelid = Channel()
    private var stalking = Channel(), walking = Channel()
    private var glance = Channel(), twitch = Channel(), compression = Channel()

    // Integrate travel deltas, never rescale an accumulated phase when
    // switching gaits. Other pets retain the director's original clock.
    mutating func rephase(_ p: inout CatRenderer.WalkerPose) {
        let previous = sourcePhase ?? p.phase
        sourcePhase = p.phase
        let ratio: CGFloat
        switch p.pose {
        case .run: ratio = 88 / (p.xiaoheiMotion?.gallop ?? 88)
        case .walk: ratio = 44 / (p.xiaoheiMotion?.stride ?? 44)
        default: ratio = 1
        }
        gait += (p.phase-previous)*ratio
        p.phase = gait
    }

    mutating func sample(_ p: CatRenderer.WalkerPose) -> Sample {
        let raw = max(-1, min(1, p.turnScale ?? p.facing))
        let elapsed = p.time - (time ?? p.time)
        if time == nil || elapsed < 0 || elapsed > 0.25 {
            self = Self()
            heading.value = raw
            look.value = raw
            tail.value = raw
            compression.value = XiaoheiRig.compression(p)
        }
        let dt = time == nil ? 0 : elapsed
        time = p.time
        let quiet = p.pose == .sit && p.feedAge == nil && p.musicBeat == nil &&
            !p.hunting && p.petting == 0 && p.trinket == nil && p.injuries.isEmpty
        let previous = pause
        pause = quiet ? pause + dt : 0
        if previous < 0.28 && pause >= 0.28 {
            rest = Rest.allCases[nextRest]
            nextRest = (nextRest + 1) % Rest.allCases.count
        }

        func pulse(_ start: CGFloat, _ rise: CGFloat, _ hold: CGFloat, _ fall: CGFloat) -> CGFloat {
            let t = pause - start
            return XiaoheiVolume.ease(t / rise) * (1 - XiaoheiVolume.ease((t - rise - hold) / fall))
        }
        var settle: CGFloat = 0.28
        var tip: CGFloat = 0, nose: CGFloat = 0, reach: CGFloat = 0, eyes: CGFloat = 0
        var ear: CGFloat = 0, slowBlink: CGFloat = 0
        switch rest {
        case .observe:
            eyes = pulse(0.43, 0.10, 0.65, 0.23)
            tip = pulse(0.54, 0.28, 0.44, 0.39)
            ear = pulse(0.88, 0.06, 0, 0.15)
            slowBlink = pulse(1.32, 0.14, 0.06, 0.23)
        case .sniff:
            settle = 1.53
            nose = 0.74 * pulse(0.28, 0.31, 0.53, 0.36)
            nose += 0.26 * (pulse(0.54, 0.11, 0, 0.14) + pulse(0.86, 0.11, 0, 0.14))
            ear = pulse(1.13, 0.07, 0, 0.14)
        case .stretch:
            settle = 2.05
            reach = pulse(0.3, 0.56, 0.48, 0.55)
            slowBlink = pulse(0.69, 0.24, 0.26, 0.32)
        }
        let seated = p.pose == .sit && (!quiet || pause >= settle)
        let locked = p.pose == .climb || p.pose == .peek || p.pose == .sign
        if locked {
            compression = Channel()
            heading = Channel(value: p.facing)
            look = heading
            tail = heading
            seat = Channel(value: p.pose == .sign ? 1 : 0)
            return Sample(seat: seat.value, heading: p.facing, look: p.facing, tail: p.facing,
                          blink: p.blink ? 1 : 0)
        }
        var s = Sample()
        s.seat = seat.follow(seated ? 1 : 0, seated ? 13 : 20, dt)
        s.pursuit = stalking.follow(p.pose == .stalk || p.pose == .wiggle ? 1:0,22,dt)
        s.walking = walking.follow(p.moveBlend ?? (p.pose == .walk ? 1 : 0),25,dt)
        s.compression = compression.follow(XiaoheiRig.compression(p), p.pose == .land ? 58 : 30, dt)
        // Let the gaze lead the chest, then let the tail clear the pivot.
        // The desktop director turns faster than a full four-foot step.
        s.heading = heading.follow(raw, 14, dt)
        s.look = look.follow(seated ? 0 : raw, seated ? 33 : 19, dt)
        s.tail = tail.follow(s.heading, 16, dt)
        s.tilt = tilt.follow(tip, 27, dt)
        s.sniff = sniff.follow(nose, 34, dt)
        s.stretch = stretch.follow(reach, quiet ? 25 : 21, dt)
        s.twitch = twitch.follow(ear, 52, dt)
        s.blink = eyelid.follow(p.blink ? 1 : slowBlink, p.blink ? 61 : 35, dt)
        s.gaze.x = glance.follow(eyes * raw, 39, dt) + (raw - s.heading) * 0.48
        s.gaze.y = s.sniff + 0.55 * s.stretch - 0.38 * s.tilt + 0.32*(p.moveBlend ?? 0)
        return s
    }
}
