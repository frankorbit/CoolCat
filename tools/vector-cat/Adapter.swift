// Window state arrives by value on the UI thread. Only the desk rig retains
// spring and gesture history. No Canvas or input pointer survives vc_draw.
enum KeyboardTheme:Int { case classicMilk, midnightHacker, retroCream }
enum CatAccessory:Int { case none, bell, scarf, bow, shades }
enum FightInjury:Int, CaseIterable { case bump, swollenFace, blackEye, tornEar, bodyWound, limp, headBandage }
enum RoamPose:Int {
    case stand, walk, run, crouch, air, land, sit, peek, stalk, wiggle, climb, sign, curl,
         pawShake, bodyShake, knockTap, kick
}
enum RoamEdge:Int { case left, right, bottom }
enum RoamDirector {
    static let walkStride = 44.0, runStride = 88.0, creepStride = 28.0
    enum Kick { static let contact = 0.76, total = 1.5 }
}
struct SiameseArenaArt {
    let g: CGContext
    let layout = (center:CGPoint.zero,unit:1.0)
    let facing = 1.0
}
enum FightArt {
    static func drawPlaster(center p:CGPoint,length:Double,width:Double,angle:Double,in g:CGContext) {
        g.send(.plaster,[p.x,p.y,length,width,angle])
    }
}
struct Glow {
    var keys: UnsafePointer<Double>? = nil
    subscript(key:PhysicalKey) -> Double? { keys?[key.rawValue] }
}
extension Double {
    var flag: Bool { self != 0 }
    var optional: Double? { isNaN ? nil : self }
    func paired(_ y:Double) -> CGPoint? { isNaN ? nil : .init(x:self,y:y) }
}
struct Overlay {
    let v: Input
    var bodyShiftX: Double { v.bodyShiftX }
    var bodyTilt: Double { v.bodyTilt }
    var headYaw: Double { v.headYaw }
    var headOffsetY: Double { v.danceOffset }
    var headPitch: Double { v.headPitch }
    var squash: Double { v.squash }
    var headTilt: Double { v.danceTilt }
    var mouthOpen: Double { v.mouthOpen }
    var eyeClosure: Double { v.eyeClosure }
    var tailBoost: Double { v.tailBoost }
    var leftPaw: CGPoint? { v.leftPawX.paired(v.leftPawY) }
    var rightPaw: CGPoint? { v.rightPawX.paired(v.rightPawY) }
    var leftPawWeight: Double { v.leftPawWeight }
    var rightPawWeight: Double { v.rightPawWeight }
}
struct CatPhysics {
    let v:Input
    init(v:Input) {
        self.v = v
        runBlend = v.runBlend.optional
        moveBlend = v.moveBlend.optional
        turnScale = v.turnScale.optional
    }
    var sitRemaining: Double? { v.sitRemaining.optional }
    static let peaceDuration = 2.2, groomDuration = 3.2
    var time: Double { v.time }
    var accessory: CatAccessory { .init(rawValue:Int(v.accessory))! }
    var injuries: [FightInjury] { FightInjury.allCases.filter { Int(v.injuries) & (1 << $0.rawValue) != 0 } }
    var capIsSanta: Bool { v.santaHat.flag }
    var keyboardTheme: KeyboardTheme { .init(rawValue:Int(v.keyboardTheme)) ?? .classicMilk }
    var showKeyLegends: Bool { v.showKeyLegends.flag }
    var keyGlow: Glow { Glow(keys:v.extra) }
    var fishBites: Int { Int(v.fishBites) }
    var swatStreak: (paw:CGPoint,extension:Double)? { v.swatX.paired(v.swatY).map { ($0,v.swatExtension) } }
    var giftPoint: CGPoint? { v.giftX.paired(v.giftY) }
    var currentIdleAction: IdleAction? { .init(rawValue:Int(v.idle)) }
    var overlay: Overlay { Overlay(v:v) }
    var mouseOffset: Spring2D { Spring2D(.init(x:v.mouseX,y:v.mouseY)) }
    var pose: RoamPose { .init(rawValue:Int(v.pose))! }
    var peekEdge: RoamEdge? { .init(rawValue:Int(v.peekEdge)) }
    var trinket: Int? { v.trinket.flag ? 1 : nil }
    var trick: (kind:RoamDirector.Trick,time:Double)? {
        RoamDirector.Trick(rawValue:Int(v.trickKind)).map { ($0,$0.duration*v.trickProgress) }
    }
    var phase: Double { v.phase }
    var facing: Double { v.facing }
    var air: Double { v.air }
    var poseAge: Double { v.poseAge }
    var peekReveal: Double { v.peekReveal }
    var sink: Double { v.sink }
    var curl: Double { v.curl }
    var shake: Double { v.shake }
    var pawSnow: Double { v.pawSnow }
    var tap: Double { v.tap }
    var kickTime: Double { v.kickTime }
    var kickAngle: Double { v.kickAngle }
    var petting: Double { v.petting }
    var sleepiness: Double { v.sleepiness }
    var petHeadIntensity: Double { v.petHeadIntensity }
    var shushTimer: Double { v.shushTimer }
    var groomTimer: Double { v.groomTimer }
    var peaceTimer: Double { v.peaceTimer }
    var giftPush: Double { v.giftPush }
    var danceAmount: Double { v.danceAmount }
    var beatPhase: Double { v.beatPhase }
    var playStalk: Double { v.playStalk }
    var playWiggle: Double { v.playWiggle }
    var feedAge: Double? { v.feedAge.optional }
    var feedRefuseAge: Double? { v.feedRefuseAge.optional }
    var saveStampAge: Double? { v.saveStampAge.optional }
    var runBlend: Double?
    var moveBlend: Double?
    var crouchProgress: Double? { v.crouchProgress.optional }
    var landProgress: Double? { v.landProgress.optional }
    var turnScale: Double?
    var musicBeat: Double? { v.musicBeat.optional }
    var santaHat: Bool { v.santaHat.flag }
    var blink: Bool { v.blink.flag }
    var hunting: Bool { v.hunting.flag }
    var skidding: Bool { v.skidding.flag }
    var headphones: Bool { v.headphones.flag }
    var leftPawOnMouse: Bool { v.leftPawOnMouse.flag }
    var isHoldingProp: Bool { v.isHoldingProp.flag }
    var isSipping: Bool { v.isSipping.flag }
    var swatLeft: Bool { v.swatLeft.flag }
    var leftPawTyping: Bool { v.leftPawTyping.flag }
    var rightPawTyping: Bool { v.rightPawTyping.flag }
    var crownPop: Spring1D { Spring1D(v.crownPop) }
    var nightCap: Spring1D { Spring1D(v.nightCap) }
    var headphonesOn: Spring1D { Spring1D(v.headphonesOn) }
    var headTilt: Spring1D { Spring1D(v.headTilt) }
    var capSway: Spring1D { Spring1D(v.capSway) }
    var hindFootActive: Spring1D { Spring1D(v.hindFootActive) }
    var mousePressLeft: Spring1D { Spring1D(v.mousePressLeft) }
    var mousePressRight: Spring1D { Spring1D(v.mousePressRight) }
    var headOffsetY: Spring1D { Spring1D(v.headOffsetY) }
}
enum CatRenderer {
    typealias WalkerPose = CatPhysics
    static let walkerFeet = CGPoint(x:95,y:180)
    static let walkerCanvas = CGSize(width:190,height:190)
    static func climbAnchor(wallOnRight:Bool) -> CGPoint { .init(x:wallOnRight ? 182 : 8,y:92) }
    static func drawTrinket(_ item:Int,in g:CGContext) { g.send(.trinket) }
    static func drawFish(in g:CGContext,at p:CGPoint,bites:Int,scale:Double,angle:Double) {
        g.send(.fish,[p.x,p.y,Double(bites),scale,angle])
    }
    static func drawHeldProp(in g:CGContext,physics:CatPhysics,grip:CGPoint) { g.send(.cup,[grip.x,grip.y]) }
}
private struct Desk {
    var rig = VectorCatRig()
    var last = -1.0, left = -10.0, right = -10.0
    mutating func render(_ g:CGContext,_ p:CatPhysics,_ skin:VectorCatSkin) {
        let v = p.v
        if v.time < last { self = Desk() }
        // Both paws may strike between paints. Preserve the order of the taps
        // so attention and the second paw start at the actual interpolated pose.
        let taps = [(v.leftTime,v.leftKey,left),(v.rightTime,v.rightKey,right)]
        for (time,code,previous) in taps.sorted(by: { $0.0 < $1.0 }) where time != previous && time >= 0 {
            if let key = PhysicalKey(rawValue:Int(code)) { rig.press(key,at:time) }
        }
        left = v.leftTime
        right = v.rightTime
        if last != v.time {
            rig.update(at:v.time,idle:p.currentIdleAction,age:v.idleAge,nuzzle:v.nuzzle.flag,
                       stroke:v.strokeX.paired(v.strokeY),busy:v.lastBusy == v.time)
            var remaining = min(0.25,v.time-last)
            while remaining > 0 {
                let dt = min(remaining,1.0/60)
                rig.reach.step(p,dt:dt,key:PhysicalKey(rawValue:Int(v.footKey)))
                remaining -= dt
            }
            last = v.time
        }
        if v.catAway.flag {
            SiameseIdle.draw(in:g,bounds:VectorCatRig.desk,time:v.time,skin:skin,deskOnly:true,
                             keyboard:p.keyboardTheme,showLegends:p.showKeyLegends,keyGlow:p.keyGlow)
        } else {
            let head = rig.head(in:p,skin:skin,context:g)
            g.send(.head,[head.x,head.y])
            _ = rig.draw(in:g,physics:p,skin:skin)
        }
    }
}
// A settings preview and the desktop may draw in the same event loop.
@_cdecl("vc_create")
public func createRig() -> UnsafeMutableRawPointer {
    let ptr = UnsafeMutablePointer<Desk>.allocate(capacity:1)
    ptr.initialize(to:Desk())
    return UnsafeMutableRawPointer(ptr)
}
@_cdecl("vc_destroy")
public func destroyRig(_ ptr:UnsafeMutableRawPointer) {
    ptr.assumingMemoryBound(to:Desk.self).deinitialize(count:1).deallocate()
}
@_cdecl("vc_draw")
public func draw(_ raw:UnsafeMutableRawPointer,_ values:UnsafePointer<Double>,_ state:UnsafeMutableRawPointer?) -> Int32 {
    let g = CGContext(raw), v = Input(data:values), p = CatPhysics(v:v)
    let skin: VectorCatSkin = v.skinIndex == 2 ? .tiger : (v.skinIndex == 1 ? .calico : .siamese)
    switch Int(v.mode) {
    case 0: state!.assumingMemoryBound(to:Desk.self).pointee.render(g,p,skin)
    case 1, 3:
        if v.mode == 3 && p.accessory == .none && !VectorCatRig.needsLivePose(p) { return 0 }
        if let mouth = VectorCatRig.drawWalker(in:g,pose:p,skin:skin) {
            g.send(.mouth,[mouth.x,mouth.y])
        }
    case 2:
        let dress = SiameseDress(walker:p)
        dress.drawPack((0..<10).map { Int(v.extra[$0]) },in:SiameseArenaArt(g:g))
    case 4:
        guard let move = SiameseArena.Move(rawValue: Int(v.extra[0])) else { return 0 }
        let cue = SiameseArena.Cue(move: move, start: v.extra[1], hit: v.extra[2], end: v.extra[3])
        let fighter = VectorArenaFighter(g: g, m: .init(cue: cue, time: v.time), facing: v.facing,
                                          dress: SiameseDress(walker: p), skin: skin)
        if v.extra[4].flag { fighter.behind() } else { fighter.fighter() }
    default: return 0
    }
    return 1
}
