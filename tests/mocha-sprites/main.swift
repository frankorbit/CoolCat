if CommandLine.arguments.contains("--mocha-qa") {
    let spec = try! JSONDecoder().decode(PetSpec.self, from: Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2])))
    precondition(try! JSONDecoder().decode(PetSpec.self, from: JSONEncoder().encode(spec)) == spec)
    CatSettings.shared.persistChanges = false
    CatSettings.shared.coatTheme = spec.style.baseCoat
    CatSettings.shared.accessory = .none
    PetLibrary.shared.previewOverride = spec
    let directory = CommandLine.arguments[3]
    try! FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
    precondition(MochaSprites.available, "Bundled movie sprite atlases must decode")
    precondition(spec.id == "siamese-mocha" && spec.validate().isEmpty)
    precondition(!ChiSprites.matches(spec) && !NailongSprites.matches(spec))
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
        spriteFrames.insert(ChiSprites.seatedFrame(physics))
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
    let sheet = CGContext(data:nil,width:1440,height:880,bitsPerComponent:8,bytesPerRow:0,
        space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    sheet.translateBy(x:0,y:880);sheet.scaleBy(x:1,y:-1)
    let poses: [RoamPose] = [.sit,.walk,.run,.curl,.crouch,.air,.pawShake,.knockTap]
    for (i, kind) in poses.enumerated() {
        for direction in 0..<2 {
            let slot = i*2+direction, col = slot%6, row = slot/6
            sheet.saveGState();sheet.translateBy(x:CGFloat(col)*240,y:CGFloat(row)*290)
            sheet.setFillColor((direction == 0 ? NSColor.white : NSColor.darkGray).cgColor)
            sheet.fill(CGRect(x:0,y:0,width:240,height:290))
            sheet.translateBy(x:10,y:30);sheet.scaleBy(x:1.15,y:1.15)
            CatRenderer.drawWalker(in:sheet,pose:CatRenderer.WalkerPose(pose:kind,phase:1.2,facing:direction == 0 ? 1 : -1,
                air:0.5,time:1,blink:false,curl:kind == .curl ? 1 : 0,asleep:kind == .curl,tap:0.5))
            sheet.restoreGState()
        }
    }
    try! NSBitmapImageRep(cgImage:sheet.makeImage()!).representation(using:.png,properties:[:])!
        .write(to:URL(fileURLWithPath:directory+"/pose-sheet.png"))
    precondition(handSamples.count > 10)
    precondition(spriteFrames.count >= 3, "Typing must advance real sprite frames")
    print("PASS: Mocha typing hands moved through \(handSamples.count) positions; departure/return stays in cat form; 120 real renderer frames; PetSpec roundtrip.")
    exit(0)
}
