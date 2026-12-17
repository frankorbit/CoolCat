import AppKit
@_silgen_name("WebPEncodeRGBA") func encode(_ src: UnsafePointer<UInt8>, _ width: Int32, _ height: Int32, _ stride: Int32, _ quality: Float, _ result: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>) -> Int
@_silgen_name("WebPFree") func release(_ p: UnsafeMutableRawPointer)

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let dataURL = out.appendingPathComponent("frames.bin")
FileManager.default.createFile(atPath: dataURL.path, contents: nil)
let stream = try FileHandle(forWritingTo:dataURL)
enum Capture {
    // Trigger only the motion. Pigment and accessories are composited at playback.
    static var reflex = Set<FightInjury>()
    // Share only byte-identical WebP frames across all clips, including keys and roaming.
    // Each logical frame still keeps its own slot, duration and rig marks.
    // Zero consumes new bytes, otherwise the index is one-based in order.
    static var reuse = [Int]()
    static var first = [Data:Int]()
    static func store(_ bytes:Data, _ file:FileHandle) {
        if let index = first[bytes] {
            reuse.append(index)
        } else {
            first[bytes] = reuse.count + 1
            reuse.append(0)
            file.write(bytes)
        }
    }
    static var anchors = [String:[CGFloat]]()
    static var base = CGAffineTransform.identity
    static var name = ""
    // Each tap contains one complete moving arm, from shoulder to toes.
    static var typingLeft: Bool?
    static var bodyOnly = false
    static var pawOnly = false
    static var clips = [String:[Int]]()
    static var marks = [String:[[String:[CGFloat]]]]()
    static func record(_ key:String,_ g:CGContext) {
        let m = g.ctm.concatenating(base.inverted())
        anchors[key] = [m.a,m.b,m.c,m.d,m.tx,m.ty].map { ($0*10000).rounded()/10000 }
    }
    static func write(_ g:CGContext,_ key:String) {
        let w=Int32(g.width), h=Int32(g.height), stride=Int32(g.bytesPerRow)
        let px=g.data!.assumingMemoryBound(to:UInt8.self)
        for i in Swift.stride(from:0,to:Int(stride*h),by:4) {
            let a=Int(px[i+3])
            if a != 0 && a != 255 {
                for j in i...i+2 { px[j]=UInt8(clamping:(Int(px[j])*255+a/2)/a) }
            }
        }
        var p:UnsafeMutablePointer<UInt8>?
        let n=encode(px,w,h,stride,88,&p)
        precondition(n>0)
        store(Data(bytes:p!,count:n),stream)
        release(p!)
        clips[key,default:[]].append(n)
        order.append(key)
        if !anchors.isEmpty { marks[key,default:[]].append(anchors) }
    }
    static var order:[String]=[]
    static func split(_ g:CGContext) {
        if !pawOnly { write(g,name+"-body") }
        memset(g.data!,0,g.height*g.bytesPerRow)
        anchors=[:]
    }
}
func frame(_ name:String,_ draw:(CGContext)->Void) {
    autoreleasepool {
        let g=CGContext(data:nil,width:540,height:480,bitsPerComponent:8,bytesPerRow:2160,
            space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        g.translateBy(x:0,y:480)
        g.scaleBy(x:1.5,y:-1.5)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:g,flipped:true)
        Capture.base=g.ctm
        Capture.name=name
        Capture.anchors=[:]
        draw(g)
        if !Capture.bodyOnly { Capture.write(g,name) }
        NSGraphicsContext.restoreGraphicsState()
    }
}
let prefs=CatSettings.shared
prefs.accessory = .none
prefs.idleAnimations=false
for (i,k) in KeyboardTheme.allCases.enumerated() {
    for legends in [0,1] {
        frame("desk-\(i)-\(legends)") { g in
            SiameseIdle.draw(in:g,bounds:SiamesePet.desk,time:0,deskOnly:true,keyboard:k,showLegends:legends==1)
        }
    }
}
for side in [false,true] {
    let prefix=side ? "side-" : "face-"
    for key in FightInjury.allCases.map({$0.rawValue})+["bell","scarf","bow","shades","crown","cap","santa","headphones"] {
        var look=SiameseDress(CatPhysics())
        if let injury=FightInjury(rawValue:key) { look.injuries=[injury] }
        if let gear=CatAccessory(rawValue:key) { look.accessory=gear }
        look.cap=(key=="cap" || key=="santa") ? 1:0
        look.santa=key=="santa"
        look.crown=key=="crown" ? 1:0
        look.headphones=key=="headphones" ? 1:0
        frame(prefix+key) { g in
            let art=SiameseGear(g:g,look:look)
            art.at(180,160,2) {
                switch key {
                case "bodyWound": art.wound()
                case "limp": art.wrap()
                case "bell","scarf": art.neck(side:side)
                default:
                    art.head(side ? CGPoint(x:-10.5,y:2.5):CGPoint(x:-15,y:0),
                             side ? CGPoint(x:22,y:-1.2):CGPoint(x:15,y:0),
                             near:side ? 13:10.5,far:side ? 8.5:10.5,side:side)
                }
            }
        }
    }
}
func sample(_ name:String,_ n:Int,_ loop:Bool=false,_ draw:(CGContext,CGFloat)->Void) {
    for i in 0..<n { frame(name) { draw($0,CGFloat(i)/CGFloat(loop ? n : n-1)) } }
}
func step(_ model:CatPhysics,_ i:Int,_ mouse:Bool=false) {
    let t=100+Double(i)/60
    let input=ScriptedFrameInput(now:t,activeKeys:[],orderedKeys:[],mouseScreenPos:CGPoint(x:480,y:500),
        mouseVelocity:mouse ? CGVector(dx:400,dy:70):.zero,leftMouseDown:mouse,rightMouseDown:false,
        lastMouseMoveTime:mouse ? t:0,lastMouseClickTime:mouse ? t:0,lastKeyActivityTime:90)
    model.step(dt:1/60,windowFrameInScreen:.zero,scripted:input)
}
// Ear geometry changes behind the face, so it belongs in the body pass.
// The keyboard, forearms and all other accessories remain independent.
for (hurt, ear) in [(false,false),(true,false),(false,true),(true,true)] {
    MyInjuries.shared.state=InjuryState()
    if hurt { MyInjuries.shared.state.add([.limp],at:Date()) }
    if ear { MyInjuries.shared.state.add([.tornEar],at:Date()) }
    Capture.bodyOnly=ear
    let pre=(ear ? "ear-" : "") + (hurt ? "hurt-" : "")
    func desk(_ name:String,_ count:Int,loop:Bool=false,_ setup:(CGFloat,CatPhysics)->Void) {
        let m=CatPhysics()
        sample(pre+name,count,loop) { g,u in
            m.time=u*8
            setup(u,m)
            m.siamese.draw(in:g,physics:m)
        }
    }
    desk("rest",64,loop:true){_,_ in}
    let reflexes: [(FightInjury, String, CGFloat, CGFloat, Int)] = [
        (.bump,"touch",1.7,2.55,40), (.blackEye,"rub",5.1,2.1,32),
        (.bodyWound,"lick",8.1,3.8,63), (.headBandage,"dizzy",12.8,2.3,37)
    ]
    for (wound, name, start, duration, count) in reflexes {
        Capture.reflex = [wound]
        desk("react-"+name,count) { u,m in m.time = start + u*duration }
    }
    Capture.reflex = []
    desk("pet",18){u,m in m.petHeadIntensity=u}
    desk("sleep",16,loop:true){u,m in m.sleepiness=1}
    desk("nuzzle",56){u,m in
        m.time=u*6.28
        m.siamese.update(at:m.time,idle:nil,age:0,nuzzle:true,stroke:nil)
    }
    for (i,action) in IdleAction.allCases.enumerated() {
        desk("idle-\(i)",42){u,m in
            m.time=u*action.duration
            m.siamese.update(at:m.time,idle:action,age:u*action.duration,nuzzle:false,stroke:nil)
        }
    }
    let meal=CatPhysics()
    meal.feed()
    let mouse=CatPhysics()
    for i in 0..<246 {
        step(meal,i)
        if i%4==0 { frame(pre+"eat"){meal.siamese.draw(in:$0,physics:meal)} }
        if i<26 {
            step(mouse,i,true)
            if i%2==0 { frame(pre+"mouse"){mouse.siamese.draw(in:$0,physics:mouse)} }
        }
    }
    for prop in [CatPhysics.HeldProp.coffee,.water,.milk] {
        let m=CatPhysics()
        m.offerProp(prop,duration:6)
        for i in 0..<360 {
            step(m,i)
            if i%8==0 {frame(pre+"drink-\(prop)"){m.siamese.draw(in:$0,physics:m)}}
        }
    }
    for key in PhysicalKey.allCases where !ear || key == .j {
        Capture.typingLeft=key.prefersLeftPaw
        let m=CatPhysics()
        m.siamese.press(key,at:0)
        Capture.pawOnly = key != .j
        sample(pre+"key-"+key.rawValue,11){g,u in
            m.time=u*0.4
            m.siamese.draw(in:g,physics:m)
        }
    }
    Capture.typingLeft=nil
    Capture.pawOnly=false
    Capture.bodyOnly=false
    typealias Pose=CatRenderer.WalkerPose
    func walker(_ name:String,_ count:Int,_ pose:RoamPose,_ loop:Bool=false,
        _ configure:(inout Pose,CGFloat)->Void={_,_ in}) {
        sample(pre+"roam-"+name,count,loop){g,u in
            var p=Pose(pose:pose,phase:0,facing:1,air:0,time:u*3.7,blink:false)
            p.poseAge=p.time
            if hurt {p.injuries.insert(.limp)}
            if ear {p.injuries.insert(.tornEar)}
            configure(&p,u)
            SiamesePet.drawWalker(in:g,pose:p)
        }
    }
    for trick in RoamDirector.Trick.allCases {
        walker(String(describing:trick),42,.stand) { p,u in
            p.trick=(trick, u*trick.duration)
            p.time=u*trick.duration
        }
    }
    // Separate the heading from gait phase. Reversing direction mirrors the
    // same half-turn, while the plant phase continues to follow travel.
    for slice in 1...12 {
        walker("turn-\(slice)",12,.walk,true) { p,u in
            p.turnScale=1-CGFloat(slice)/12
            p.phase=u*2 * .pi*59.28/44
            p.time=u*1.08
        }
    }
    for slice in 0...4 {
        walker("start-\(slice)",16,.walk,true) { p,u in
            p.moveBlend=CGFloat(slice)/5
            p.phase=u*2 * .pi*59.28/44
            p.time=u*1.08
        }
    }
    for slice in 1...5 {
        walker("blend-\(slice)",18,.walk,true) { p,u in
            p.runBlend=CGFloat(slice)/6
            p.phase=u*2 * .pi*(slice <= 2 ? 59.28/44 : 163.8/88)
        }
    }
    walker("skid",19,.land) { p,u in p.skidding=true; p.landProgress=u }
    walker("hunt",24,.stand,true) { p,_ in p.hunting=true }
    walker("snow",40,.walk,true) { p,u in p.phase=u*2 * .pi*59.28/44;p.time=u*1.08;p.pawSnow=1 }
    for (key,kind) in [("sit",RoamPose.sit),("stand",RoamPose.stand)] {
        walker(key+"-beat",32,kind,true) { p,u in p.poseAge=3.7;p.musicBeat=u*4 * .pi }
        walker(key+"-pet",12,kind) { p,u in p.poseAge=3.7;p.petting=u }
    }
    walker("walk",40,.walk,true){p,u in p.phase=u*2 * .pi*59.28/44;p.time=u*1.08}
    walker("run",36,.run,true){p,u in p.phase=u*2 * .pi*163.8/88;p.time=u*0.64}
    walker("stand",36,.stand,true){p,u in p.poseAge=4+u*3.7}
    walker("sit",40,.sit)
    walker("air",24,.air){$0.air=$1}
    walker("land",12,.land){$0.landProgress=$1}
    walker("crouch",12,.crouch){$0.crouchProgress=$1}
    walker("climb",32,.climb,true){$0.phase=$1*2 * .pi}
    walker("peek",16,.peek){$0.peekEdge = .bottom;$0.peekReveal=$1}
    walker("sidePeek",16,.peek){$0.peekEdge = .right;$0.peekReveal=$1}
    walker("stalk",32,.stalk)
    walker("wiggle",20,.wiggle){$0.poseAge=$1*1.6}
    walker("sign",18,.sign){$0.poseAge=$1*1.5}
    walker("curl",20,.curl){$0.curl=$1}
    walker("pawShake",20,.pawShake){$0.shake=$1}
    walker("bodyShake",20,.bodyShake){$0.shake=$1}
    walker("tap",16,.knockTap){$0.tap=$1}
    for (key,angle) in [("kick",0.0),("kick-mid",0.55),("kick-high",0.9)] {
        walker(key,24,.kick) { p,u in p.kickTime=u*RoamDirector.Kick.total;p.kickAngle=CGFloat(angle) }
    }
    walker("feed",48,.sit){$0.feedAge=$1*4.1}
}
try stream.close()
// Keep the renderer budget identical to AnimationPack.hpp.
precondition(Capture.order.count <= 12000 && Capture.clips.count <= 1024)
let header:[String:Any]=["format":3,"id":"siamese-v2","revision":3,"clips":Capture.clips,
    "order":Capture.order,"reuse":Capture.reuse,"marks":Capture.marks,"size":540,"height":480]
let metadata=try JSONSerialization.data(withJSONObject:header,options:[.sortedKeys])
var length=UInt32(metadata.count).bigEndian
var pack=Data(bytes:&length,count:4)
pack.append(metadata)
pack.append(try Data(contentsOf:dataURL))
try pack.write(to:out.appendingPathComponent("Siamese.ccpack"),options:.atomic)
try FileManager.default.removeItem(at:dataURL)
print("Exported",Capture.clips.count,"clips",Capture.order.count,"frames",pack.count,"bytes")
