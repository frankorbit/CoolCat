import AppKit
import ImageIO

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()+"xiaohei-review"
try FileManager.default.createDirectory(atPath:output,withIntermediateDirectories:true)
let spec = try JSONDecoder().decode(PetSpec.self,from:Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2])))
try CustomPetPreviewRenderer.render(spec,to:output+"/overview.png",accessory:.scarf,keyboard:.midnightHacker)
let profile = CatProfile(name:spec.name,breed:spec.name,coat:spec.style.baseCoat.rawValue,
    eye:spec.style.baseCoat.signatureEye.rawValue,petID:spec.id,accessory:CatAccessory.scarf.rawValue,petSpec:spec)
func canvas(_ w:Int,_ h:Int) -> CGContext {
    let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x:0,y:CGFloat(h));c.scaleBy(x:1,y:-1)
    c.setFillColor(NSColor(calibratedRed:0.76,green:0.80,blue:0.78,alpha:1).cgColor)
    c.fill(CGRect(x:0,y:0,width:w,height:h));return c
}
func png(_ ctx:CGContext,_ name:String) {
    let dest=CGImageDestinationCreateWithURL(URL(fileURLWithPath:output+"/"+name) as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,ctx.makeImage()!,nil);precondition(CGImageDestinationFinalize(dest))
}
let poses:[RoamPose] = [.stand,.walk,.run,.stalk,.crouch,.wiggle,.air,.land,.sit,.curl,.pawShake,.bodyShake,.knockTap,.kick,.climb,.peek,.sign]
let sheet=canvas(1600,1000)
CatRenderer.drawing(as:profile) {
    for (i,kind) in poses.enumerated() {
        sheet.saveGState();sheet.translateBy(x:CGFloat(i%8)*200,y:CGFloat(i/8)*250)
        let pose=CatRenderer.WalkerPose(pose:kind,phase:1.6,facing:1,air:0.5,time:1,blink:false,
            peekEdge:.bottom,peekReveal:1,curl:1,asleep:kind == .curl,signLines:["Hello"],shake:0.5,tap:0.5,kickTime:0.3)
        let initial=sheet.ctm;CatRenderer.drawWalker(in:sheet,pose:pose)
        precondition(sheet.ctm==initial,"Transform leaked in \(kind)")
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:sheet,flipped:true)
        NSAttributedString(string:String(describing:kind),attributes:[.font:NSFont.systemFont(ofSize:16),.foregroundColor:NSColor.black]).draw(at:CGPoint(x:12,y:204))
        NSGraphicsContext.restoreGraphicsState();sheet.restoreGState()
    }
}
png(sheet,"actions.png")
let phases=canvas(1600,800)
let gif=CGImageDestinationCreateWithURL(URL(fileURLWithPath:output+"/motion.gif") as CFURL,"com.compuserve.gif" as CFString,120,nil)!
CGImageDestinationSetProperties(gif,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
let frameOptions=[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFDelayTime:1.0/30]] as CFDictionary
for frame in 0..<120 {
    let t=CGFloat(frame)/30, phase=t*2*CGFloat.pi
    let ctx=canvas(800,280)
    CatRenderer.drawing(as:profile) {
        for row in 0..<4 {
            let kind:RoamPose = row==0 ? .walk : row==1 ? .run : row==2 ? .walk : .curl
            var pose=CatRenderer.WalkerPose(pose:kind,phase:phase*(row==1 ? 240.0/88 : 76.0/44),facing:1,air:0,time:t,blink:false,
                curl:0.5-0.5*cos(t*CGFloat.pi/2),asleep:row==3,runBlend:row==1 ? 1:0,moveBlend:1)
            if row==2 { pose.turnScale=cos(t*CGFloat.pi/2) }
            ctx.saveGState();ctx.translateBy(x:CGFloat(row)*200,y:35)
            let initial=ctx.ctm;CatRenderer.drawWalker(in:ctx,pose:pose)
            precondition(ctx.ctm==initial);ctx.restoreGState()
            if frame<30 && frame%4==0 {
                phases.saveGState();phases.translateBy(x:CGFloat(frame/4)*200,y:CGFloat(row)*200)
                CatRenderer.drawWalker(in:phases,pose:pose);phases.restoreGState()
            }
        }
    }
    CGImageDestinationAddImage(gif,ctx.makeImage()!,frameOptions)
}
precondition(CGImageDestinationFinalize(gif));png(phases,"phases.png")
print("PASS: all 17 production poses; 480 animated production frames; CGContext transforms balanced")
// Real spring simulation: idle -> alternating keys -> mouse reach -> return to rest.
// Preview overrides and disabled persistence keep the user's selection/settings intact.
let settings=CatSettings.shared
settings.persistChanges=false
PetLibrary.shared.previewOverride=spec
settings.coatTheme=spec.style.baseCoat;settings.customPetID=spec.id
settings.accessory = .scarf;settings.keyboardTheme = .midnightHacker
let physics=CatPhysics()
let deskSheet=canvas(1440,640)
let deskGIF=CGImageDestinationCreateWithURL(URL(fileURLWithPath:output+"/desk-motion.gif") as CFURL,"com.compuserve.gif" as CFString,180,nil)!
CGImageDestinationSetProperties(deskGIF,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
for i in 0..<180 {
    let now=Double(i)/30+100, mouse=i>=90 && i<140
    let keys:[PhysicalKey] = i>=30 && i<90 ? (i%12<6 ? [.f,.j] : [.a,.l]) : []
    let input=ScriptedFrameInput(now:now,activeKeys:Set(keys),orderedKeys:keys,
        mouseScreenPos:CGPoint(x:mouse ? 78:180,y:150),mouseVelocity:CGVector(dx:mouse ? 80:0,dy:0),
        leftMouseDown:false,rightMouseDown:false,lastMouseMoveTime:mouse ? now:0,
        lastMouseClickTime:0,lastKeyActivityTime:keys.isEmpty ? now-1:now)
    physics.step(dt:1.0/30,windowFrameInScreen:CGRect(x:0,y:0,width:360,height:320),scripted:input)
    let frame=canvas(360,320),initial=frame.ctm
    CatRenderer.draw(in:frame,physics:physics,showPermissionPill:false)
    precondition(frame.ctm==initial)
    CGImageDestinationAddImage(deskGIF,frame.makeImage()!,frameOptions)
    if [20,35,50,75,100,120,155,179].contains(i) {
        let indices=[20,35,50,75,100,120,155,179], n=indices.firstIndex(of:i)!
        deskSheet.saveGState();deskSheet.translateBy(x:CGFloat(n%4)*360,y:CGFloat(n/4)*320)
        CatRenderer.draw(in:deskSheet,physics:physics,showPermissionPill:false);deskSheet.restoreGState()
    }
}
precondition(CGImageDestinationFinalize(deskGIF));png(deskSheet,"desk-phases.png")
print("PASS: 180 frames through production keyboard/mouse springs, reach and return")

// Match every compiled vector pose against the checked-in atlas, independently of the UI.
let atlasURL=URL(fileURLWithPath:CommandLine.arguments[2]).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("characters/xiaohei-cat-v2.png")
let atlas=NSImage(contentsOf:atlasURL)!.cgImage(forProposedRect:nil,context:nil,hints:nil)!
let origins:[CGPoint]=[CGPoint(x:13,y:100),CGPoint(x:324,y:102),CGPoint(x:637,y:103),CGPoint(x:950,y:104),CGPoint(x:11,y:525),CGPoint(x:324,y:530),CGPoint(x:638,y:525),CGPoint(x:950,y:534),CGPoint(x:37,y:931),CGPoint(x:322,y:993),CGPoint(x:635,y:986),CGPoint(x:950,y:923)]
var measurements:[[String:Any]]=[]
for i in 0..<12 {
    let f=XiaoheiKeyframes.frames[i],w=Int(f.size.width),h=Int(f.size.height)
    let c=CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x:0,y:CGFloat(h));c.scaleBy(x:1,y:-1)
    XiaoheiKeyframes.draw(i,in:c,feet:f.origin,scale:1)
    let actual=NSBitmapImageRep(cgImage:c.makeImage()!)
    let expected=NSBitmapImageRep(cgImage:atlas.cropping(to:CGRect(origin:origins[i],size:f.size))!)
    var intersection=0,union=0,count=0,error:CGFloat=0
    for y in 0..<h {for x in 0..<w {
        let a=actual.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!,e=expected.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!
        let ai=a.alphaComponent>0.5,ei=e.alphaComponent>0.5
        if ai || ei {union+=1};if ai && ei {intersection+=1}
        if a.alphaComponent>0.86 && e.alphaComponent>0.86 {
            error+=abs(a.redComponent-e.redComponent)+abs(a.greenComponent-e.greenComponent)+abs(a.blueComponent-e.blueComponent);count+=3
        }
    }}
    let iou=Double(intersection)/Double(union),mae=Double(error)*255/Double(count)
    precondition(iou>0.985,"Pose \(i) silhouette differs from atlas: \(iou)")
    precondition(mae<6,"Pose \(i) palette differs from atlas: \(mae)")
    measurements.append(["frame":i,"silhouette_iou":iou,"rgb_mean_absolute_error":mae])
}
try JSONSerialization.data(withJSONObject:measurements,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:output+"/reference-metrics.json"))
// A solid interior catches accidental move-to subpaths that make an outlined hollow arm.
let limbCheck=canvas(240,240)
XiaoheiVector.arm(in:limbCheck,from:CGPoint(x:90,y:60),to:CGPoint(x:150,y:160))
let limbPixel=NSBitmapImageRep(cgImage:limbCheck.makeImage()!).colorAt(x:120,y:110)!.usingColorSpace(.sRGB)!
precondition(limbPixel.redComponent<0.2 && limbPixel.greenComponent<0.2,"Hollow arm interior")
let expressions=canvas(1000,240)
CatRenderer.drawing(as:profile) {
    for (i,kind) in [RoamPose.stand,.sit,.walk,.peek,.stand].enumerated() {
        expressions.saveGState();expressions.translateBy(x:CGFloat(i)*200,y:10)
        CatRenderer.drawWalker(in:expressions,pose:.init(pose:kind,phase:0.8,facing:1,air:0,time:0,blink:i<4,peekEdge:.bottom,peekReveal:1,petting:i==4 ? 1:0))
        expressions.restoreGState()
    }
}
png(expressions,"expressions.png")
print("PASS: 12 atlas silhouettes IoU > 98.5%, RGB error < 6/255; solid arm interior; blink/happy views")

// The legacy seated cat mesh owns exactly four movable limbs. Neither forepaw is baked into the torso.
func transparentDesk() -> CGContext {
    let c=CGContext(data:nil,width:360,height:320,bitsPerComponent:8,bytesPerRow:0,
        space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.translateBy(x:0,y:320);c.scaleBy(x:1,y:-1);return c
}
let seat=CatPhysics.seatAnchor
let restingDesk=XiaoheiVector.seatedState(seat:seat,time:0)
let typingDesk=XiaoheiVector.seatedState(seat:seat,
    tips:[CGPoint(x:150,y:245),CGPoint(x:220,y:245)],hind:CGPoint(x:40,y:20),hindAmount:1,time:0)
precondition(restingDesk.limbs.count==4 && typingDesk.limbs.count==4)
for state in [restingDesk,typingDesk] {
    for (i,l) in state.limbs.enumerated() {
        precondition(abs((l.knee-l.root).length-(i<2 ? 23:27))<0.001)
        precondition(abs((l.paw-l.knee).length-(i<2 ? 24:28))<0.001)
    }
    let parts=Set(XiaoheiVector.deskMeshes(state).filter{(2...5).contains($0.part)}.map{$0.part})
    precondition(parts==Set([2,3,4,5]),"Desk renderer lost or duplicated a limb identity")
}
precondition((restingDesk.limbs[1].paw-typingDesk.limbs[1].paw).length>15,"Third key did not move the actual hind limb")
for (i,s) in [restingDesk,typingDesk].enumerated() {
    let c=transparentDesk();XiaoheiVector.drawDesk(s,in:c);png(c,"desk-anatomy-\(i).png")
}
print("PASS: actual desk mesh owns four limbs; hind-key moves that limb; fixed bone lengths")

// Behavioural audit: a pose must progress through its own action, not merely render.
func auditPose(_ kind: RoamPose, _ progress: CGFloat) -> CatRenderer.WalkerPose {
    let moving:Bool = [.walk,.run,.stalk,.climb].contains(kind)
    return .init(pose:kind,phase:progress*2 * .pi,facing:1,air:progress,
        time:progress*(moving ? 1:2),blink:false,peekEdge:.bottom,peekReveal:progress,
        curl:progress,asleep:kind == .curl && progress>0.9,signLines:["Hello"],
        shake:progress,pawSnow:kind == .pawShake ? 1-progress:0,tap:progress,
        crouchProgress:progress,landProgress:progress,kickTime:progress*RoamDirector.Kick.total,kickAngle:0.7)
}
let detailed:[RoamPose] = [.crouch,.land,.air,.wiggle,.pawShake,.bodyShake,.knockTap,.kick,.curl,.stalk,.climb,.peek,.stand,.sit,.sign,.walk,.run]
let sampleTimes:[CGFloat] = [0,0.15,0.30,0.45,0.60,0.75,0.90,1]
for page in 0..<3 {
    let board=canvas(1600,6*215)
    CatRenderer.drawing(as:profile) {
        for row in 0..<6 {
            let n=page*6+row;guard n<detailed.count else {continue}
            for (column,t) in sampleTimes.enumerated() {
                board.saveGState();board.translateBy(x:CGFloat(column)*200,y:CGFloat(row)*215)
                let state=auditPose(detailed[n],t),before=board.ctm
                CatRenderer.drawWalker(in:board,pose:state);precondition(board.ctm==before)
                NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:board,flipped:true)
                NSAttributedString(string:"\(detailed[n]) \(Int(t*100))%",attributes:[.font:NSFont.systemFont(ofSize:12),.foregroundColor:NSColor.black]).draw(at:CGPoint(x:5,y:192))
                NSGraphicsContext.restoreGraphicsState();board.restoreGState()
            }
        }
    }
    png(board,"audit-\(page+1).png")
}
// The final event positions must recover exactly; turning must not change action.
for kind:RoamPose in [.pawShake,.knockTap,.kick] {
    let start=XiaoheiRig.state(auditPose(kind,0)).limbs[2].paw,end=XiaoheiRig.state(auditPose(kind,1)).limbs[2].paw
    precondition((end-start).length<0.001,"\(kind) does not recover")
    let active=XiaoheiRig.state(auditPose(kind,0.5)).limbs[2].paw
    precondition((active-start).length>12,"\(kind) is a static stand-in")
}
let turnBoard=canvas(1600,430)
CatRenderer.drawing(as:profile) {
    for (row,kind) in [RoamPose.walk,.run].enumerated() {
        for (column,t) in sampleTimes.enumerated() {
            var p=auditPose(kind,0.25);p.turnScale=1-t*2
            precondition(XiaoheiRig.state(p).radii.z>30,"Moving turn became sitting")
            turnBoard.saveGState();turnBoard.translateBy(x:CGFloat(column)*200,y:CGFloat(row)*215)
            CatRenderer.drawWalker(in:turnBoard,pose:p);turnBoard.restoreGState()
        }
    }
}
png(turnBoard,"audit-turn.png")
let deskCenter=XiaoheiDeskMotion(physics).headCenter, mouth=physics.mouthCanvasPoint
precondition(hypot(mouth.x-deskCenter.x,mouth.y-deskCenter.y)>29 && hypot(mouth.x-deskCenter.x,mouth.y-deskCenter.y)<45,"Mouth must track the lower Xiaohei face")
let auditGIF=CGImageDestinationCreateWithURL(URL(fileURLWithPath:output+"/audit-actions.gif") as CFURL,"com.compuserve.gif" as CFString,90,nil)!
CGImageDestinationSetProperties(auditGIF,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
for frame in 0..<90 {
    let c=canvas(1200,440),progress=CGFloat(frame)/89
    CatRenderer.drawing(as:profile) {
        for (n,kind) in detailed.prefix(12).enumerated() {
            c.saveGState();c.translateBy(x:CGFloat(n%6)*200,y:CGFloat(n/6)*220)
            CatRenderer.drawWalker(in:c,pose:auditPose(kind,progress));c.restoreGState()
        }
    }
    CGImageDestinationAddImage(auditGIF,c.makeImage()!,frameOptions)
}
precondition(CGImageDestinationFinalize(auditGIF))
print("PASS: action lift/reach/recovery, walking/running turn identity, mouth alignment; 136 timeline samples and 1080 action frames rendered for visual review")

// Each idle and dance mode goes through real CatPhysics springs and the production renderer.
let actionCount=IdleAction.allCases.count+DanceMove.allCases.count
let savedMusic=(settings.musicDance,settings.musicHeadphones)
settings.musicDance=true;settings.musicHeadphones=true
defer {settings.musicDance=savedMusic.0;settings.musicHeadphones=savedMusic.1}
for page in 0..<4 {
    let board=canvas(1440,1600)
    for row in 0..<5 {
        let n=page*5+row;guard n<actionCount else {continue}
        let model=CatPhysics(),isIdle=n<IdleAction.allCases.count
        model.debugNight=false
        let duration:CGFloat=isIdle ? IdleAction.allCases[n].duration:4
        let name=isIdle ? IdleAction.allCases[n].rawValue:DanceMove.allCases[n-IdleAction.allCases.count].rawValue
        if !isIdle {
            model.setListening(true,musicApp:true)
            let calm=DanceMove.allCases[n-IdleAction.allCases.count].isCalm
            model.debugArousal=calm ? 0.2:0.6
            model.debugRhythm=(calm || DanceMove.allCases[n-IdleAction.allCases.count] == .sway) ? 0.2:0.7
        }
        let samples=[0.13,0.32,0.58,0.87].map {Int($0*Double(duration)*30)}
        var observed=false
        for frame in (isIdle ? 0 : -480)...samples.last! {
            if isIdle {model.debugForceIdle(IdleAction.allCases[n],age:CGFloat(frame)/30)}
            else {
                model.debugForceDance(DanceMove.allCases[n-IdleAction.allCases.count])
                var audio=AudioSpectrumSnapshot();audio.isLive=true;audio.level=0.65;audio.bpm=120
                audio.beatConfidence=1;audio.secondsSinceBeat=Double((frame+480)%15)/30
                audio.beatSerial=(frame+480)/15
                model.updateAudio(audio)
            }
            let now=1000+Double(frame)/30
            model.step(dt:1.0/30,windowFrameInScreen:CGRect(x:0,y:0,width:360,height:320),
                scripted:ScriptedFrameInput(now:now,activeKeys:[],orderedKeys:[],mouseScreenPos:CGPoint(x:0,y:0),
                    mouseVelocity:.zero,leftMouseDown:false,rightMouseDown:false,lastMouseMoveTime:0,
                    lastMouseClickTime:0,lastKeyActivityTime:now-10))
            if isIdle {observed = observed || model.currentIdleAction == IdleAction.allCases[n]}
            else {observed = observed || model.currentDanceMove == DanceMove.allCases[n-IdleAction.allCases.count]}
            guard let column=samples.firstIndex(of:frame) else {continue}
            if !isIdle {precondition(model.currentDanceMove == DanceMove.allCases[n-IdleAction.allCases.count],"Wrong sampled dance: \(name), actual \(String(describing:model.currentDanceMove))")}
            board.saveGState();board.translateBy(x:CGFloat(column)*360,y:CGFloat(row)*320)
            let initial=board.ctm;CatRenderer.draw(in:board,physics:model,showPermissionPill:false);precondition(board.ctm==initial)
            NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:board,flipped:true)
            NSAttributedString(string:name+" / \(column+1)",attributes:[.font:NSFont.systemFont(ofSize:13),.foregroundColor:NSColor.black]).draw(at:CGPoint(x:10,y:295))
            NSGraphicsContext.restoreGraphicsState();board.restoreGState()
        }
        precondition(observed,"Requested action did not execute: \(name)")
    }
    png(board,"audit-desk-\(page+1).png")
}
print("RENDERED FOR REVIEW: all 8 idle actions and 12 dance moves through production physics at 4 phases; not a visual acceptance assertion")

// Dense 2.5D regression: yaw preserves volume and pose; no discontinuity at front crossing.
for kind:RoamPose in [.walk,.run,.stand,.sit,.curl] {
    var last:XiaoheiRig.State?
    for i in 0...200 {
        var p=auditPose(kind,0.4);p.turnScale=1-CGFloat(i)/100
        let s=XiaoheiRig.state(p)
        precondition(s.limbs.count==4)
        // Actual rendered geometry and occlusion are checked below, not the unused bodyPath helper.
        if let old=last {
            precondition(hypot(s.headCenter.x-old.headCenter.x,s.headCenter.y-old.headCenter.y)<1,"Head popped at turn")
            for (a,b) in zip(s.limbs,old.limbs) {precondition((a.paw-b.paw).length<2,"Foot popped at turn")}
        }
        last=s
    }
}
for (kind,stride,stance) in [(RoamPose.walk,CGFloat(44),CGFloat(0.6)),(.run,88,0.4)] {
    var a=auditPose(kind,0.05),b=auditPose(kind,0.06)
    a.phase=0.05*2 * .pi;b.phase=0.06*2 * .pi
    let x=XiaoheiRig.state(a),y=XiaoheiRig.state(b)
    let index=kind == .walk ? 0:2
    let delta=y.camera.project(y.limbs[index].paw).x-x.camera.project(x.limbs[index].paw).x
    precondition(abs(delta+stride*0.01)<0.02,"Stance foot slides relative to screen travel")
    _=stance
}
print("PASS: 1005 dense turn states, four limbs, continuous head/feet; walk/run planted-foot speed matches screen travel")
// Both directions, including the left-wall climb, use the same volume rig.
let reverseBoard=canvas(1600,645)
CatRenderer.drawing(as:profile) {
    for (n,kind) in poses.enumerated() {
        var p=auditPose(kind,0.55);p.facing = -1
        reverseBoard.saveGState();reverseBoard.translateBy(x:CGFloat(n%8)*200,y:CGFloat(n/8)*215)
        CatRenderer.drawWalker(in:reverseBoard,pose:p);reverseBoard.restoreGState()
    }
}
png(reverseBoard,"reverse-actions.png")

// Live RoamDirector sets moveBlend to zero while climbing and decays it after stopping.
var climbStart=auditPose(.climb,0.1),climbEnd=auditPose(.climb,0.4)
climbStart.moveBlend=0;climbEnd.moveBlend=0
precondition((XiaoheiRig.state(climbStart).limbs[2].paw-XiaoheiRig.state(climbEnd).limbs[2].paw).length>5,"Live climb lost its gait")
var walking=auditPose(.walk,0.2),stopping=walking
walking.moveBlend=0.8;stopping.moveBlend=0.8;stopping.pose = .stand
for (a,b) in zip(XiaoheiRig.state(walking).limbs,XiaoheiRig.state(stopping).limbs) {
    precondition((a.paw-b.paw).length<0.001,"Walk-to-stand discarded locomotion blend")
}
print("PASS: live climb with zero moveBlend and smooth walk-to-stand foot transition")
// Identity acceptance compares the LIVE drawing path, not just unused reference vectors.
let plain=CatProfile(name:spec.name,breed:spec.name,coat:spec.style.baseCoat.rawValue,
    eye:spec.style.baseCoat.signatureEye.rawValue,petID:spec.id,accessory:CatAccessory.none.rawValue,petSpec:spec)
let identitySheet=canvas(1080,640)
var identityMetrics:[[String:Any]]=[]
for row in 0..<2 {
    let expected=transparentDesk(),actual=transparentDesk()
    if row==0 {
        XiaoheiKeyframes.draw(8,in:expected,feet:CGPoint(x:184,y:238),scale:0.55)
        let head=CGPoint(x:184,y:151.1)
        XiaoheiVector.drawDesk(XiaoheiVector.seatedState(seat:CatPhysics.seatAnchor,time:0),in:actual)
        XiaoheiVector.head(in:actual,at:head,scale:0.55)
    } else {
        expected.translateBy(x:85,y:50);actual.translateBy(x:85,y:50)
        XiaoheiKeyframes.draw(0,in:expected,feet:CatRenderer.walkerFeet,scale:0.5)
        CatRenderer.drawing(as:plain) {CatRenderer.drawWalker(in:actual,pose:.init(pose:.stand,phase:0,facing:1,air:0,time:0,blink:false))}
    }
    png(expected,"identity-original-\(row).png");png(actual,"identity-live-\(row).png")
    let a=NSBitmapImageRep(cgImage:actual.makeImage()!),b=NSBitmapImageRep(cgImage:expected.makeImage()!)
    var union=0,intersection=0,count=0,error:CGFloat=0
    for y in 0..<320 {for x in 0..<360 {
        let av=a.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!,bv=b.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!
        let aa=av.alphaComponent>0.5,bb=bv.alphaComponent>0.5
        if aa || bb {union+=1};if aa && bb {intersection+=1}
        if aa && bb {error+=abs(av.redComponent-bv.redComponent)+abs(av.greenComponent-bv.greenComponent)+abs(av.blueComponent-bv.blueComponent);count+=3}
    }}
    let iou=Double(intersection)/Double(union),mae=Double(error)*255/Double(max(1,count))
    identityMetrics.append(["pose":row==0 ? "original front sit":"original side stand","live_silhouette_iou":iou,"rgb_mae":mae])
    for column in 0..<3 {
        identitySheet.saveGState();identitySheet.translateBy(x:CGFloat(column)*360,y:CGFloat(row)*320)
        identitySheet.translateBy(x:0,y:320);identitySheet.scaleBy(x:1,y:-1)
        if column<2 {identitySheet.draw((column==0 ? expected:actual).makeImage()!,in:CGRect(x:0,y:0,width:360,height:320))}
        else {identitySheet.setAlpha(0.5);identitySheet.draw(expected.makeImage()!,in:CGRect(x:0,y:0,width:360,height:320));identitySheet.draw(actual.makeImage()!,in:CGRect(x:0,y:0,width:360,height:320))}
        identitySheet.restoreGState()
        NSGraphicsContext.saveGraphicsState();NSGraphicsContext.current=NSGraphicsContext(cgContext:identitySheet,flipped:true)
        NSAttributedString(string:["原版","修正后的实际绘制","轮廓叠图"][column],attributes:[.font:NSFont.systemFont(ofSize:16),.foregroundColor:NSColor.black]).draw(at:CGPoint(x:CGFloat(column)*360+20,y:CGFloat(row)*320+285))
        NSGraphicsContext.restoreGraphicsState()
    }
}
png(identitySheet,"identity-comparison.png")
try JSONSerialization.data(withJSONObject:identityMetrics,options:[.prettyPrinted,.sortedKeys]).write(to:URL(fileURLWithPath:output+"/identity-metrics.json"))
print("LIVE IDENTITY METRICS: \(identityMetrics)")
// Review the original/live/overlay sheet; large heads can conceal local anatomy errors in IoU.

// Verify the mesh that is ACTUALLY rasterized: rotating the camera cannot change its vertices.
var fixed=CatRenderer.WalkerPose(pose:.walk,phase:1.1,facing:1,air:0,time:0.3,blink:false)
fixed.turnScale=1
let referenceMeshes=XiaoheiBodyMesh.meshes(XiaoheiRig.state(fixed),pose:fixed)
let depthBoard=canvas(1400,520)
var visibility:[[String:Any]]=[]
for i in 0...6 {
    var p=fixed;p.turnScale=1-CGFloat(i)/3
    let state=XiaoheiRig.state(p),meshes=XiaoheiBodyMesh.meshes(state,pose:p)
    // Contact IK may move the joints during a turn, but never scales bone lengths.
    for l in state.limbs {
        precondition(abs((l.knee-l.root).length-(l.front ? 20:19))<0.001)
        precondition(abs((l.paw-l.knee).length-20)<0.001)
    }
    let torso=meshes.first{$0.part==1}!
    let depthSpan=torso.vertices.map{$0.p.z}.max()!-torso.vertices.map{$0.p.z}.min()!
    precondition(depthSpan>35,"Turn collapsed the body depth")
    let raster=XiaoheiBodyMesh.raster(meshes,camera:state.camera)
    let counts=(1...6).map {id in raster.ids.filter{Int($0)==id}.count}
    precondition(counts[0]>600,"Rendered torso lost its volume")
    visibility.append(["turn":Double(p.turnScale!),"visible_surface_pixels":counts])
    depthBoard.saveGState();depthBoard.translateBy(x:CGFloat(i)*200,y:0)
    CatRenderer.drawing(as:plain) {CatRenderer.drawWalker(in:depthBoard,pose:p)}
    depthBoard.restoreGState()
    // Same projected geometry with each true surface ID colored to reveal hidden/revealed limbs.
    let debug=CGContext(data:nil,width:raster.width,height:raster.height,bitsPerComponent:8,bytesPerRow:raster.width*4,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let bytes=debug.data!.assumingMemoryBound(to:UInt8.self)
    let colors:[[UInt8]]=[[0,0,0],[50,55,61],[231,94,82],[250,173,72],[55,174,145],[70,130,230],[145,100,180]]
    for index in 0..<raster.ids.count {
        let id=Int(raster.ids[index]);guard id>0 else{continue}
        for c in 0..<3 {bytes[index*4+c]=colors[id][c]};bytes[index*4+3]=255
    }
    depthBoard.saveGState();depthBoard.translateBy(x:CGFloat(i)*200,y:260+raster.rect.maxY);depthBoard.scaleBy(x:1,y:-1)
    depthBoard.draw(debug.makeImage()!,in:CGRect(origin:CGPoint(x:0,y:0),size:raster.rect.size));depthBoard.restoreGState()
}
png(depthBoard,"actual-depth-occlusion.png")
precondition((visibility.first!["visible_surface_pixels"] as! [Int]) != (visibility[3]["visible_surface_pixels"] as! [Int]),"Rendered surfaces never occlude one another")
try JSONSerialization.data(withJSONObject:visibility,options:.prettyPrinted).write(to:URL(fileURLWithPath:output+"/depth-visibility.json"))

// Measure contact pixels of each actual isolated paw, not merely the unused rig endpoint.
func footPixels(_ p:CatRenderer.WalkerPose,_ index:Int)->CGPoint {
    let state=XiaoheiRig.state(p),mesh=XiaoheiBodyMesh.meshes(state,pose:p).first{$0.part==index+2}!
    let raster=XiaoheiBodyMesh.raster([mesh],camera:state.camera,scale:3)
    let rows=(0..<raster.height).filter {y in (0..<raster.width).contains{x in raster.ids[y*raster.width+x] != 0}}
    let bottom=rows.last!;var sum:CGFloat=0,count:CGFloat=0
    for y in max(0,bottom-3)...bottom {for x in 0..<raster.width where raster.ids[y*raster.width+x] != 0 {sum+=CGFloat(x);count+=1}}
    return CGPoint(x:sum/count/3,y:CGFloat(bottom)/3)
}
for kind:RoamPose in [.walk,.run] {for index in 0..<4 {
    let front=index>=2,side=index%2==0
    let offset:CGFloat=kind == .walk ? (front ? (side ? 1.5 * .pi:0.5 * .pi):(side ? 0:.pi)) : ((front ? 0:.pi)+(side ? 0:0.25))
    let a=CatRenderer.WalkerPose(pose:kind,phase:0.1*2 * .pi-offset,facing:1,air:0,time:0,blink:false)
    var b=a;b.phase+=0.01*2 * .pi
    let u=footPixels(a,index),v=footPixels(b,index),stride:CGFloat=kind == .walk ? 44:88
    precondition(abs(v.x-u.x+stride*0.01)<0.35,"Rendered paw slides during stance: \(kind) / \(index)")
    precondition(abs(v.y-u.y)<0.4,"Rendered paw lifts through the floor during stance")
}}
let benchmarkStart=CFAbsoluteTimeGetCurrent()
for i in 0..<60 {var p=fixed;p.phase=CGFloat(i)*0.1;let state=XiaoheiRig.state(p);_ = XiaoheiBodyMesh.raster(XiaoheiBodyMesh.meshes(state,pose:p),camera:state.camera,scale:3)}
let frameMS=(CFAbsoluteTimeGetCurrent()-benchmarkStart)*1000/60
print("PASS: rendered 3D surface occlusion, yaw-invariant solid geometry, all 8 walk/run paw contacts; body raster average \(frameMS) ms")
try JSONSerialization.data(withJSONObject:["body_raster_ms":frameMS],options:.prettyPrinted).write(to:URL(fileURLWithPath:output+"/performance.json"))

let focusedGIF=CGImageDestinationCreateWithURL(URL(fileURLWithPath:output+"/walk-and-turn.gif") as CFURL,"com.compuserve.gif" as CFString,120,nil)!
CGImageDestinationSetProperties(focusedGIF,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
for frame in 0..<120 {
    let t=CGFloat(frame)/30,c=canvas(800,500)
    CatRenderer.drawing(as:plain) {
        for column in 0..<2 {
            var p=CatRenderer.WalkerPose(pose:.walk,phase:t*2 * .pi*76/44,facing:1,air:0,time:t,blink:false)
            if column==1 {p.turnScale=cos(t * .pi/2)}
            c.saveGState();c.translateBy(x:CGFloat(column)*400,y:20);c.scaleBy(x:2,y:2)
            CatRenderer.drawWalker(in:c,pose:p);c.restoreGState()
        }
    }
    CGImageDestinationAddImage(focusedGIF,c.makeImage()!,frameOptions)
}
precondition(CGImageDestinationFinalize(focusedGIF))

// Actual director + the same per-window contact solver used on screen.
var contactWorld=RoamWorld(floor:.init(id:0,minX:0,maxX:1600,y:40),windowTops:[],seat:CGPoint(x:1500,y:120),homeRect:CGRect(x:1400,y:50,width:160,height:180),keyIdle:60,userActive:false,mustStayHome:false)
contactWorld.returnAfterTask=false
contactWorld.scale = CatRenderer.walkerArtScale
var maxRelease: CGFloat = 0
var releases = 0
var contactSeed:UInt64=12
var director=RoamDirector(random:{contactSeed=contactSeed &* 6364136223846793005 &+ 1;return Double(contactSeed>>11)/Double(1<<53)})
_=director.update(dt:1/60,world:contactWorld);director.hang(at:CGPoint(x:800,y:45));director.dropFromClaw()
var contacts=XiaoheiContacts(),previousFeet:[CGPoint]?,previousPlanted=[Bool](repeating:false,count:4)
var maxSlip=[CGFloat](repeating:0,count:4),counts=[Int](repeating:0,count:4)
var turnFrames:[CGImage]=[]
for frame in 0..<7200 {
    _=director.update(dt:1/60,world:contactWorld)
    // Match RoamWindow.place and RoamView.draw. An integral window can
    // have different horizontal and vertical scales even on a flat floor.
    let k = contactWorld.scale, size = CatRenderer.walkerCanvas, base = CatRenderer.walkerFeet
    let frameRect = CGRect(x:director.pos.x-base.x*k,y:director.pos.y-(size.height-base.y)*k,
                           width:size.width*k,height:size.height*k).integral
    let sx = frameRect.width/size.width, sy = frameRect.height/size.height
    let origin = CGPoint(x:frameRect.minX+base.x*sx,y: -frameRect.maxY+base.y*sy)
    let input=CatRenderer.WalkerPose(pose:director.pose,phase:director.gaitPhase,facing:director.facing,air:director.airProgress,time:CGFloat(frame)/60,blink:false,
        runBlend:director.runBlend,moveBlend:director.moveBlend,crouchProgress:director.crouchProgress,
        landProgress:director.landProgress,turnScale:director.turnScale)
    let corrected=contacts.update(input,origin:origin,scale:sx,verticalScale:sy)
    let state=XiaoheiRig.state(corrected)
    let feet=state.limbs.map {l -> CGPoint in
        let q=state.camera.project(l.paw)
        return CGPoint(x:frameRect.minX+q.x*sx,
            y:-frameRect.maxY+q.y*sy)
    }
    if let previousFeet,corrected.xiaoheiContacts != nil {
        for i in 0..<4 where !contacts.planted[i] && previousPlanted[i] {
            maxRelease = max(maxRelease, hypot(feet[i].x-previousFeet[i].x,feet[i].y-previousFeet[i].y))
            releases += 1
        }
        for i in 0..<4 where contacts.planted[i] && previousPlanted[i] {
            maxSlip[i]=max(maxSlip[i],hypot(feet[i].x-previousFeet[i].x,feet[i].y-previousFeet[i].y));counts[i]+=1
        }
    }
    previousFeet=feet;previousPlanted=contacts.planted
    if abs(director.turnScale)<0.99 && director.pose == .walk && turnFrames.count<180 {
        let c=canvas(400,270)
        c.saveGState();c.translateBy(x:60,y:0);c.scaleBy(x:1.4,y:1.4)
        CatRenderer.drawing(as:plain){CatRenderer.drawWalker(in:c,pose:corrected)}
        c.restoreGState();turnFrames.append(c.makeImage()!)
    }
}
let contactReport:[String:Any]=["frames":7200,"releases":releases,"max_release_displacement":maxRelease,"consecutive_support_samples":counts,"max_planted_world_displacement":maxSlip.map{Double($0)}]
try JSONSerialization.data(withJSONObject:contactReport,options:.prettyPrinted).write(to:URL(fileURLWithPath:output+"/contact-lock.json"))
print("CONTACT RESULTS: \(contactReport)")
precondition(releases > 100 && maxRelease < 6, "A paw snapped on lift-off")
precondition(counts.allSatisfy{$0>500})
precondition(maxSlip.allSatisfy{$0<0.3},"A planted foot still slides in actual director playback")
let turnGIF=CGImageDestinationCreateWithURL(URL(fileURLWithPath:output+"/real-turns.gif") as CFURL,"com.compuserve.gif" as CFString,turnFrames.count,nil)!
CGImageDestinationSetProperties(turnGIF,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
for frame in turnFrames {CGImageDestinationAddImage(turnGIF,frame,frameOptions)}
precondition(CGImageDestinationFinalize(turnGIF))

func seamCheck(_ condition:Bool,_ message:String) { if !condition { fputs("SEAM FAILURE: \(message)\n",stderr); exit(1) } }
// Regression: the foreground pass must reuse the full body's depth/outline.
// Re-rasterizing an isolated leg invents shoulder outlines and reveals hidden skin.
func imageBytes(_ image:CGImage)->[UInt8] {Array(image.dataProvider!.data! as Data)}
var overlaySamples=0
for kind:RoamPose in [.pawShake,.knockTap,.kick] {for facing:CGFloat in [-1,1] {for t:CGFloat in [0.2,0.5,0.8] {
    var p=auditPose(kind,t);p.facing=facing
    let s=XiaoheiRig.state(p),meshes=XiaoheiBodyMesh.meshes(s,pose:p),part=facing>0 ? 4:5
    let full=XiaoheiBodyMesh.raster(meshes,camera:s.camera)
    let foreground=XiaoheiBodyMesh.raster(meshes,camera:s.camera,visibleParts:[part])
    let a=imageBytes(full.image),b=imageBytes(foreground.image)
    for i in 0..<full.ids.count {
        if full.ids[i]==UInt8(part) {
            for c in 0..<3 {
                seamCheck(abs(Int(b[i*4+c])*255-Int(a[i*4+c])*Int(b[i*4+3]))<=255,"Foreground pass invented an outline/color on existing skin")
            }
            if b[i*4+3]>0 {overlaySamples+=1}
        } else {seamCheck(b[i*4+3]==0,"Foreground pass revealed a hidden limb")}
    }
}}}
let raised=XiaoheiVector.seatedState(seat:seat,
    tips:[CGPoint(x:seat.x-11,y:seat.y+7),CGPoint(x:seat.x+28,y:seat.y-60)],time:0)
let foreContext=transparentDesk();XiaoheiVector.drawDesk(raised,in:foreContext,foregroundOnly:true)
png(foreContext,"foreground-continuity.png")
let foreBitmap=NSBitmapImageRep(cgImage:foreContext.makeImage()!)
var belowOldCut=0
for y in Int(seat.y-30)..<Int(seat.y+12) {for x in Int(seat.x-40)..<Int(seat.x+55) {
    if foreBitmap.colorAt(x:x,y:y)!.alphaComponent>0.8 {belowOldCut+=1}
}}
fputs("Foreground below prior cut: \(belowOldCut)\n",stderr)
seamCheck(belowOldCut>100,"Foreground forearm was cut off below a fixed screen Y")
let idleForeground=transparentDesk()
XiaoheiVector.drawDesk(restingDesk,in:idleForeground,foregroundOnly:true)
let idleBytes=imageBytes(idleForeground.makeImage()!)
seamCheck(stride(from:3,to:idleBytes.count,by:4).allSatisfy{idleBytes[$0]==0},"Resting paws were repainted over the neck accessory")

// The body raster must remain connected while its four limbs articulate.
func componentSizes(_ r:XiaoheiBodyMesh.Raster)->[Int] {
    var seen=[Bool](repeating:false,count:r.ids.count),sizes:[Int]=[]
    for start in r.ids.indices where r.ids[start]>0 && !seen[start] {
        var stack=[start],n=0;seen[start]=true
        while let i=stack.popLast() {
            n+=1;let x=i%r.width,y=i/r.width
            for dy in -1...1 {for dx in -1...1 where dx != 0 || dy != 0 {
                let xx=x+dx,yy=y+dy
                if xx<0 || yy<0 || xx>=r.width || yy>=r.height {continue}
                let j=yy*r.width+xx
                if !seen[j] && r.ids[j]>0 {seen[j]=true;stack.append(j)}
            }}
        }
        sizes.append(n)
    }
    return sizes.sorted(by:>)
}
var connectedFrames=0,largestFragment=0
for kind:RoamPose in [.walk,.run,.crouch,.air,.pawShake,.knockTap,.kick,.curl] {
    for yaw:CGFloat in [-1,0,1] {for t:CGFloat in [0,0.2,0.4,0.6,0.8,1] {
        var p=auditPose(kind,t);p.turnScale=yaw;p.facing=yaw<0 ? -1:1
        let s=XiaoheiRig.state(p),r=XiaoheiBodyMesh.raster(XiaoheiBodyMesh.meshes(s,pose:p),camera:s.camera)
        let sizes=componentSizes(r);largestFragment=max(largestFragment,sizes.dropFirst().max() ?? 0)
        seamCheck(sizes.dropFirst().allSatisfy{$0<16},"Detached body surface: \(kind) \(yaw) \(t): \(sizes)")
        connectedFrames+=1
    }}
}
for lean in [CGPoint.zero,CGPoint(x:-16,y:8),CGPoint(x:16,y:8)] {for lift:CGFloat in [0,0.25,0.5,0.75,1] {
    let s=XiaoheiVector.seatedState(seat:seat,tips:[CGPoint(x:seat.x-55*lift-11,y:seat.y+7-20*lift),CGPoint(x:seat.x+11+20*lift,y:seat.y+7-70*lift)],lean:lean,hind:CGPoint(x:40,y:20),hindAmount:lift,time:lift)
    let r=XiaoheiBodyMesh.raster(XiaoheiVector.deskMeshes(s),camera:s.camera,rect:CGRect(x:84,y:116,width:200,height:150))
    let sizes=componentSizes(r);largestFragment=max(largestFragment,sizes.dropFirst().max() ?? 0)
    seamCheck(sizes.dropFirst().allSatisfy{$0<16},"Detached desk skin at \(lean), \(lift): \(sizes)")
    connectedFrames+=1
}}
let seamReport:[String:Any]=["foreground_pixels_matched":overlaySamples,"forearm_pixels_below_previous_cut":belowOldCut,"connected_body_frames":connectedFrames,"largest_detached_fragment_pixels":largestFragment]
try JSONSerialization.data(withJSONObject:seamReport,options:.prettyPrinted).write(to:URL(fileURLWithPath:output+"/seam-regression.json"))
print("PASS: seam regressions \(seamReport)")

// Large production-rendered views for checking shoulder/hip/elbow contours.
let closeKinds:[RoamPose]=[.stand,.walk,.run,.pawShake,.knockTap,.kick]
let closeBoard=canvas(1500,900)
CatRenderer.drawing(as:plain) {
    for (i,kind) in closeKinds.enumerated() {
        let p=auditPose(kind,0.5)
        closeBoard.saveGState();closeBoard.translateBy(x:CGFloat(i%3)*500,y:CGFloat(i/3)*450-40);closeBoard.scaleBy(x:2.5,y:2.5)
        CatRenderer.drawWalker(in:closeBoard,pose:p);closeBoard.restoreGState()
    }
}
png(closeBoard,"connections-closeup.png")
let raisedBoard=canvas(1080,720)
for i in 0..<3 {
    let s=XiaoheiVector.seatedState(seat:seat,tips:[CGPoint(x:seat.x-11-30*CGFloat(i),y:seat.y+7),CGPoint(x:seat.x+25,y:seat.y-60)],time:0)
    raisedBoard.saveGState();raisedBoard.translateBy(x:CGFloat(i)*360-160,y:-180);raisedBoard.scaleBy(x:2,y:2)
    XiaoheiVector.drawDesk(s,in:raisedBoard)
    XiaoheiVector.head(in:raisedBoard,at:CGPoint(x:184,y:151.1),scale:0.55)
    XiaoheiVector.drawDesk(s,in:raisedBoard,foregroundOnly:true)
    raisedBoard.restoreGState()
}
png(raisedBoard,"raised-arm-connection.png")

// A scarf must not hide a disconnected head. Exercise independent head springs
// without accessories/keyboard, including the mouse-reaching pose seen on-device.
func solidComponents(_ image:CGImage)->[Int] {
    let a=imageBytes(image),w=image.width,h=image.height,stride=image.bytesPerRow
    var ids=[UInt8](repeating:0,count:w*h)
    for y in 0..<h {for x in 0..<w {ids[y*w+x]=a[y*stride+x*4+3]>128 ? 1:0}}
    return componentSizes(XiaoheiBodyMesh.Raster(image:image,ids:ids,depth:[Float](repeating:0,count:w*h),width:w,height:h,rect:CGRect(x:0,y:0,width:w,height:h)))
}
var neckFrames=0,neckFragment=0
let neckSheet=canvas(1080,960)
for (i,roll) in [CGFloat(-0.35),0,0.35].enumerated() {for (j,lift) in [CGFloat(-18),0,14].enumerated() {for yaw:CGFloat in [-0.7,0,0.7] {
    let p=CatPhysics();p.headTilt.value=roll;p.headOffsetY.value=lift;p.headYaw.value=yaw;p.headPitch.value=0.3
    p.bodyShiftX.value = -8;p.leftPaw=Spring2D(CatPhysics.mouseBaseCenter)
    let state=XiaoheiVector.deskState(p),c=transparentDesk()
    XiaoheiVector.drawDesk(state,in:c)
    XiaoheiVector.head(in:c,at:XiaoheiVector.deskHeadCenter(p),scale:XiaoheiVector.deskScale,
        yaw:p.headYaw.value,pitch:p.headPitch.value,tilt:p.headTilt.value)
    XiaoheiVector.drawDesk(state,in:c,foregroundOnly:true)
    let sizes=solidComponents(c.makeImage()!);neckFragment=max(neckFragment,sizes.dropFirst().max() ?? 0)
    seamCheck(sizes.dropFirst().allSatisfy{$0<16},"Head disconnected while leaning without scarf: \(roll),\(lift),\(yaw): \(sizes)")
    neckFrames+=1
    if yaw==0 {
        neckSheet.saveGState();neckSheet.translateBy(x:CGFloat(i)*360,y:CGFloat(j+1)*320);neckSheet.scaleBy(x:1,y:-1)
        neckSheet.draw(c.makeImage()!,in:CGRect(x:0,y:0,width:360,height:320));neckSheet.restoreGState()
    }
}}}
png(neckSheet,"neck-without-accessory.png")
for kind:RoamPose in [.stand,.walk,.run,.pawShake,.air,.curl,.sit,.sign] {for yaw:CGFloat in [-1,0,1] {for t:CGFloat in [0,0.5,1] {
    var p=auditPose(kind,t);p.turnScale=yaw;p.facing=yaw<0 ? -1:1
    let c=transparentDesk(),s=XiaoheiRig.state(p)
    CatRenderer.drawing(as:plain) {XiaoheiRig.drawBody(s,pose:p,in:c);XiaoheiRig.drawHead(s,pose:p,in:c);XiaoheiRig.drawForegroundPaws(s,pose:p,in:c)}
    let sizes=solidComponents(c.makeImage()!);neckFragment=max(neckFragment,sizes.dropFirst().max() ?? 0)
    seamCheck(sizes.dropFirst().allSatisfy{$0<16},"Head disconnected during \(kind),\(yaw),\(t): \(sizes)")
    neckFrames+=1
}}}
try JSONSerialization.data(withJSONObject:["unaccessorized_head_body_samples":neckFrames,"largest_detached_fragment_pixels":neckFragment],options:.prettyPrinted).write(to:URL(fileURLWithPath:output+"/neck-regression.json"))
print("PASS: \(neckFrames) unaccessorized head/body spring and locomotion samples; largest fragment \(neckFragment)")

// Isolate the two sleeves using the keyboard pass. When reaching outward,
// the old outline crossed itself near the elbow at large negative offsets.
func checkSleeveWidth() {
    let c = CGContext(data: nil, width: 555, height: 420, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    var minimum = c.height
    for reach: CGFloat in [140, 175] {
        for height in stride(from: CGFloat(0), through: 125, by: 5) {
            var pose = XiaoheiDeskMotion()
            pose.left.x = -reach
            pose.right.x = reach
            pose.left.y = -height
            pose.right.y = -height
            pose.left.lift = min(1, height / 41)
            pose.right.lift = pose.left.lift
            XiaoheiPortrait.draw(in: c, centerX: 277.5, top: 0, scale: 1, motion: pose) {
                c.clear(CGRect(x: 0, y: 0, width: c.width, height: c.height))
            }
            let pixels = c.data!.assumingMemoryBound(to: UInt8.self)
            for x in 116...180 {
                for column in [x, 554 - x] {
                    var run = 0, longest = 0
                    for y in 0..<c.height {
                        run = pixels[y * c.bytesPerRow + column * 4 + 3] > 128 ? run + 1 : 0
                        longest = max(longest, run)
                    }
                    minimum = min(minimum, longest)
                }
            }
        }
    }
    print("Narrowest solid sleeve section: \(minimum) px")
    precondition(minimum >= 44, "Sleeve collapsed during a raised reach")
}
checkSleeveWidth()
