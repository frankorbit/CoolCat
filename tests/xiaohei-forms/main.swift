private func checkWalkerMotion() {
    let strides: [(RoamPose, CGFloat)] = [
        (.walk, RoamDirector.walkStride), (.run, RoamDirector.runStride),
        (.stalk, RoamDirector.creepStride), (.climb, RoamDirector.climbStride)
    ]
    let samples = 100
    for (mode, distance) in strides {
        var previous = [CGFloat?](repeating: nil, count: 4)
        var peak = [CGFloat](repeating: 0, count: 4)
        var drift: CGFloat = 0, travel: CGFloat = 0, maxFloat: CGFloat = 0
        let cam = XCamera(origin: .zero)
        for frame in 0...samples {
            let t = CGFloat(frame) / CGFloat(samples)
            let pose = CatRenderer.WalkerPose(pose: mode, phase: 2 * .pi * t, facing: 1, air: 0, time: t, blink: false,
                                              runBlend: mode == .run ? 1 : 0, moveBlend: mode == .climb ? 0 : 1)
            let rig = XiaoheiCat.rig(for: pose, profile: 1, headYawLocal: 1)
            let ground = XFrame(origin: .zero, rot: XRot.x(XiaoheiCat.camPitch) * XRot.y(rig.yaw - .pi / 2))
            let built = XiaoheiCat.build(rig, origin: .zero)
            if mode == .walk {
                for side in 0...1 {
                    let fore = built.groups.first { $0.name == "front\(side)" }!.paths[0].boundingBoxOfPath
                    let hind = built.groups.first { $0.name == "hind\(side + 2)" }!.paths[0].boundingBoxOfPath
                    precondition(fore.minX > hind.maxX, "Same-side upper legs collide in the walk cycle")
                }
            }
            for i in 0..<4 {
                let p = rig.feet[i].p
                peak[i] = max(peak[i], p.y)
                guard p.y < 0.0001 else { previous[i] = nil; continue }
                // 取 IK 之后的爪子轮廓，而非只检查理想落点。加上窗口位移后应基本静止。
                let name = (i < 2 ? "front" : "hind") + String(i)
                let box = built.groups.first { $0.name == name }!.paths.last!.boundingBoxOfPath
                let center = cam.project(ground.point(p + X3(2.4, 3.2, 0)))
                maxFloat = max(maxFloat, abs(center.y - box.midY))
                let x = box.midX + distance * t
                if let last = previous[i] {
                    drift += abs(x - last)
                    travel += distance / CGFloat(samples)
                }
                previous[i] = x
            }
        }
        precondition(peak.allSatisfy { $0 > 3 }, "Each paw must leave the ground")
        precondition(travel > distance && drift / travel < (mode == .walk ? 0.001 : 0.03) && maxFloat < 0.1, "Foot contact drift")
        print("PASS", mode, "slip %", drift * 100 / travel, "max vertical error", maxFloat)
    }

    func sample(_ mode: RoamPose, _ t: CGFloat) -> XiaoheiCat.Rig {
        let pose = CatRenderer.WalkerPose(pose: mode, phase: 0, facing: 1, air: t, time: 1, blink: false,
                                          crouchProgress: t, landProgress: t)
        return XiaoheiCat.rig(for: pose, profile: 1, headYawLocal: 1)
    }
    for (outgoing, incoming) in [(RoamPose.crouch, RoamPose.air), (.air, .land), (.land, .stand)] {
        let a = sample(outgoing, 1), b = sample(incoming, 0)
        let h1 = XiaoheiCat.build(a, origin: .zero).anchors.head
        let h2 = XiaoheiCat.build(b, origin: .zero).anchors.head
        precondition(hypot(h1.x - h2.x, h1.y - h2.y) < 0.01 && abs(a.lift - b.lift) < 0.01)
        for i in 0..<4 {
            precondition(a.footFrame[i] == b.footFrame[i] && (a.feet[i].p - b.feet[i].p).length < 0.01)
        }
    }
    precondition(sample(.land, 0.26).torso.y < sample(.land, 0).torso.y)
    print("PASS crouch / air / land / stand continuity")
}
if CommandLine.arguments.contains("--motion-qa") {
    checkWalkerMotion()
    exit(0)
}

if CommandLine.arguments.contains("--human-qa") {
    checkWalkerMotion()
    let spec = try! JSONDecoder().decode(PetSpec.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
    precondition(try! JSONDecoder().decode(PetSpec.self, from: JSONEncoder().encode(spec)) == spec)
    CatSettings.shared.persistChanges = false
    CatSettings.shared.coatTheme = spec.style.baseCoat
    CatSettings.shared.accessory = .none
    PetLibrary.shared.previewOverride = spec
    let directory = CommandLine.arguments[3]
    try! FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    precondition(XiaoheiSprites.available, "Bundled movie sprite atlases must decode")
    var spriteFrames = Set<Int>()
    let physics = CatPhysics()
    precondition(physics.formChangeProgress == nil)
    var handSamples = Set<String>()
    for frame in 0..<120 {
        let now = 100.0 + Double(frame) / 30
        let keys: [PhysicalKey] = frame < 35 || frame >= 90 ? (frame % 12 < 6 ? [.a,.j] : [.f,.l]) : []
        if frame == 36 { physics.catAway = true; precondition(physics.formChangeProgress == 0) }
        if frame == 84 { physics.landBackInSeat(); precondition(physics.formChangeProgress == 0) }
        let input = ScriptedFrameInput(now: now, activeKeys: Set(keys), orderedKeys: keys,
            mouseScreenPos: CGPoint(x:180,y:180), mouseVelocity: .zero, leftMouseDown: false, rightMouseDown: false,
            lastMouseMoveTime: now, lastMouseClickTime: 0, lastKeyActivityTime: now)
        physics.step(dt: 1.0/30, windowFrameInScreen: CGRect(x:0,y:0,width:360,height:320),scripted: input)
        if frame == 60 || frame == 115 { precondition(physics.formChangeProgress == nil) }
        spriteFrames.insert(XiaoheiSprites.humanFrame(physics))
        if !keys.isEmpty { handSamples.insert(String(format:"%.1f,%.1f",physics.leftPaw.point.x,physics.leftPaw.point.y)) }
        let ctx = CGContext(data:nil,width:720,height:640,bitsPerComponent:8,bytesPerRow:0,
            space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.translateBy(x:0,y:640);ctx.scaleBy(x:2,y:-2)
        ctx.setFillColor(NSColor(calibratedRed:0.66,green:0.70,blue:0.68,alpha:1).cgColor)
        ctx.fill(CGRect(x:0,y:0,width:360,height:320))
        CatRenderer.draw(in:ctx,physics:physics,showPermissionPill:false)
        if physics.catAway {
            ctx.saveGState()
            let t = CGFloat(frame-36)/48
            ctx.translateBy(x: 112 + sin(t * .pi)*75,y:90)
            let pose = CatRenderer.WalkerPose(pose: frame < 60 ? .run : .walk,phase:CGFloat(frame)*0.6,
                facing:frame < 60 ? 1 : -1,air:0,time:CGFloat(frame)/30,blink:frame%23==0,
                runBlend:frame < 60 ? 1 : 0,moveBlend:1)
            CatRenderer.drawWalker(in:ctx,pose:pose)
            ctx.restoreGState()
        }
        let png = NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!
        try! png.write(to:URL(fileURLWithPath:directory+String(format:"/frame-%03d.png",frame)))
    }
    precondition(handSamples.count > 10)
    precondition(spriteFrames.count >= 4, "Typing must advance real sprite frames")
    print("PASS: human typing hands moved through \(handSamples.count) positions; departure/return effects start and expire; 120 real renderer frames; PetSpec roundtrip.")
    exit(0)
}
