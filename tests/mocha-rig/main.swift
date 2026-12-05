if CommandLine.arguments.contains("--mocha-rig-qa") {
    let spec=try! JSONDecoder().decode(PetSpec.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))
    let output=URL(fileURLWithPath:CommandLine.arguments[3]);try! FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
    CatSettings.shared.persistChanges=false;CatSettings.shared.coatTheme=spec.style.baseCoat;CatSettings.shared.accessory = .none
    CatSettings.shared.keyboardTheme = .classicMilk;PetLibrary.shared.previewOverride=spec
    precondition(MochaRig.available)
    let p=CatPhysics()
    func label(_ text:String,_ ctx:CGContext,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat=13){
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:ctx,flipped:true)
        NSAttributedString(string:text,attributes:[.font:NSFont.systemFont(ofSize:size,weight:.semibold),.foregroundColor:NSColor(calibratedWhite:0.18,alpha:1)]).draw(at:CGPoint(x:x,y:y))
        NSGraphicsContext.restoreGraphicsState()
    }
    func bitmap(_ width:Int,_ height:Int)->CGContext {
        let c=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.translateBy(x:0,y:CGFloat(height));c.scaleBy(x:2,y:-2);return c
    }
    var pawPositions=Set<String>(),gazePositions=Set<String>(),blinkStates=Set<Int>()
    let patterns:[[PhysicalKey]] = [[.a,.j],[.f,.l],[.e,.o],[.a,.l]]
    for frame in 0..<360 {
        let t=Double(frame)/30,now=100+t
        let typing=frame>=90 && frame<225
        let keys: [PhysicalKey] = typing ? patterns[(frame/9)%patterns.count] : []
        let movingMouse=frame<90 || (frame>=225 && frame<315)
        let mouse=CGPoint(x:184+sin(t*1.45)*280,y:195+cos(t*1.1)*180)
        let lastMouse=movingMouse ? now:100
        p.step(dt:1.0/30,windowFrameInScreen:CGRect(x:0,y:0,width:360,height:320),scripted:ScriptedFrameInput(now:now,activeKeys:Set(keys),orderedKeys:keys,mouseScreenPos:mouse,mouseVelocity:movingMouse ? CGVector(dx:cos(t*1.45)*400,dy:-sin(t*1.1)*198):.zero,leftMouseDown:frame>=255 && frame<267,rightMouseDown:false,lastMouseMoveTime:lastMouse,lastMouseClickTime:frame>=255 && frame<267 ? now:0,lastKeyActivityTime:typing ? now:0))
        let targets=MochaRig.pawTargets(p)
        pawPositions.insert(String(format:"%.2f,%.2f",targets[0].x,targets[0].y))
        gazePositions.insert(String(format:"%.2f,%.2f",p.eyeGaze.point.x,p.eyeGaze.point.y));blinkStates.insert(Int(p.effectiveEyeClosure*20))
        let ctx=bitmap(1440,720)
        ctx.setFillColor(NSColor(calibratedRed:0.82,green:0.83,blue:0.81,alpha:1).cgColor);ctx.fill(CGRect(x:0,y:0,width:720,height:360))
        for column in 0..<2 {
            ctx.saveGState();ctx.translateBy(x:CGFloat(column)*360,y:24)
            MochaRig.enabled=column==1;CatRenderer.draw(in:ctx,physics:p,showPermissionPill:false);ctx.restoreGState()
            label(column==0 ? "原版 · 整图切帧":"精修版 · 原画肢体与关节",ctx,CGFloat(column)*360+16,9)
        }
        ctx.setStrokeColor(NSColor(calibratedWhite:0.5,alpha:0.3).cgColor);ctx.setLineWidth(1);ctx.move(to:CGPoint(x:360,y:8));ctx.addLine(to:CGPoint(x:360,y:335));ctx.strokePath()
        let stage=typing ? "同一输入：轮流敲击不同按键" : movingMouse ? "同一输入：鼠标移动与点击" : "同一输入：停下，观察眨眼与缓动"
        label(stage,ctx,16,340,11)
        let png=NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!
        try! png.write(to:output.appendingPathComponent(String(format:"frame-%03d.png",frame)))
    }
    precondition(pawPositions.count>150 && gazePositions.count>150 && blinkStates.count>4)
    // Freeze the physics state: only gaze changes. Old bitmap eyes must remain identical,
    // and the rig must respond continuously instead of selecting a small fixed set of frames.
    var oldEyes=Set<Data>(),newEyes=Set<Data>()
    p.headYaw.value=0;p.headPitch.value=0;p.headTilt.value=0;p.eyeGaze.y.value=0
    for i in 0..<21 {
        p.eyeGaze.x.value=CGFloat(i-10)/10
        for enabled in [false,true] {
            MochaRig.enabled=enabled;let ctx=bitmap(720,640)
            CatRenderer.draw(in:ctx,physics:p,showPermissionPill:false)
            let region=ctx.makeImage()!.cropping(to:CGRect(x:210,y:190,width:280,height:130))!
            let data=NSBitmapImageRep(cgImage:region).representation(using:.png,properties:[:])!
            if enabled {newEyes.insert(data)} else {oldEyes.insert(data)}
        }
    }
    precondition(oldEyes.count==1 && newEyes.count>=18,"Gaze must visibly move original eye pixels continuously")
    MochaRig.enabled=true
    let ctx=bitmap(720,640);let start=CFAbsoluteTimeGetCurrent()
    for _ in 0..<120 {ctx.clear(CGRect(x:0,y:0,width:360,height:320));CatRenderer.draw(in:ctx,physics:p,showPermissionPill:false)}
    let ms=(CFAbsoluteTimeGetCurrent()-start)/120*1000
    print("PASS: 360 synchronized comparison frames; \(pawPositions.count) paw positions; \(gazePositions.count) gaze positions; \(blinkStates.count) blink levels; old/new distinct gaze renders \(oldEyes.count)/\(newEyes.count); warm offscreen rendering \(String(format:"%.2f",ms)) ms/frame.")
    exit(0)
}
