import AppKit
import CoreGraphics

/// 满屏漫游时的侧身小猫：站、走、跑、蹲、腾空、落地、坐。配色沿用当前选中的猫（经典 4 只 + PetSpec）。
/// 画在独立的小画布上（翻转坐标，y 向下），脚底中点固定在 walkerFeet。
extension CatRenderer {
    static let walkerCanvas = CGSize(width: 190, height: 190)
    static let walkerFeet = CGPoint(x: 95, y: 180)
    /// 侧身小猫在屏幕上放大多少倍：让它和坐在键盘前的大头小猫一样大（画布坐标照旧）
    static let walkerArtScale: CGFloat = 1.25

    static func desktopMagnification(for petID: String?) -> CGFloat {
        VectorCatSkin.supports(petID) ? VectorCatRig.desktopMagnification : 1
    }

    // The keyboard can be parked partly beyond the display. Constrain just
    // the roaming launch/return point, leaving its saved position untouched.
    static func roamingSeat(_ point: CGPoint, on display: CGRect, scale: CGFloat) -> CGPoint {
        let margin = min(display.width/2, CatRenderer.walkerCanvas.width/2 * CatRenderer.walkerArtScale * scale + 1)
        return CGPoint(x:min(display.maxX-margin,max(display.minX+margin,point.x)),y:point.y)
    }

    struct WalkerPose {
        var pose: RoamPose
        var poseAge: CGFloat = 0
        var sitRemaining: CGFloat?
        var desktopActor = false
        // A contact tells the renderer how to interpret the existing motion
        // channels, including at zero extension between two strokes.
        enum Contact { case none, eating, drinking, scratching, burying, squatting, fishing }
        var contact: Contact = .none
        /// Target in forward-facing walker coordinates, relative to the planted feet.
        var muzzleTarget: CGPoint?
        // Contact and release have different timing. Never derive the jaw,
        // throat and weight shift from a single head angle.
        struct ContactBeat {
            var lean: CGFloat = 0
            var dip: CGFloat = 0
            var chew: CGFloat = 0
            var morsel: CGFloat = 0
            var swallow: CGFloat = 0
            var blink: CGFloat = 0
            var rest: CGFloat = 0
        }
        var beat = ContactBeat()
        /// 步态相位（弧度）
        var phase: CGFloat
        /// 1 = 朝右，-1 = 朝左
        var facing: CGFloat
        /// 跳跃进度 0...1
        var air: CGFloat
        var time: CGFloat
        var blink: Bool
        /// 偷看：扒着哪条屏幕边、脑袋露出来多少
        var peekEdge: RoamEdge? = nil
        var peekReveal: CGFloat = 0
        /// 底边偷看前往下沉的程度 0...1
        var sink: CGFloat = 0
        /// 打盹：0 = 刚趴下，1 = 完全蜷成一团
        var curl: CGFloat = 0
        /// 睡着了：闭眼、呼吸起伏、冒 Zzz
        var asleep = false
        /// 盯上光标：瞳孔放大成圆圆的大黑眼
        var hunting = false
        /// 圣诞季：戴圣诞帽
        var santaHat = false
        /// 举牌提醒：牌子上的字（第一行粗体，第二行小字）
        var signLines: [String] = []
        /// 抖雪的进度 0...1（抖爪子 / 甩身子）
        var shake: CGFloat = 0
        /// 0...1：爪子上沾的雪（爪子发白）
        var pawSnow: CGFloat = 0
        /// 拨爪（把东西拨下桌）的进度 0...1
        var tap: CGFloat = 0
        /// Extension of the front paws during a targeted airborne pounce.
        var pounceReach: CGFloat = 0
        /// 在抓板上伸展的幅度。phase 表示左右前爪交替的一整轮。
        var scratchStretch: CGFloat = 0
        /// 踩稳前爪，后腿收拢，身体向后坐低。
        var squat: CGFloat = 0
        /// 喝水时舌尖伸出的进度。
        var lap: CGFloat = 0
        /// 嘴里叼着的东西
        var trinket: Trinket?
        /// 平滑跑动融合 0...1、移动融合 0...1、蹲跳进度 0...1、落地/急刹进度 0...1、急刹滑行、转身缩放 (-1...1)
        var runBlend: CGFloat? = nil
        var moveBlend: CGFloat? = nil
        var crouchProgress: CGFloat? = nil
        var landProgress: CGFloat? = nil
        var skidding: Bool = false
        var turnScale: CGFloat? = nil
        /// Render-space contact targets supplied by the owning window's foot solver.
        var xiaoheiContacts: [CGPoint]? = nil
        var xiaoheiMotion: XiaoheiMotion.Sample? = nil
        var trick: (kind: RoamDirector.Trick, time: CGFloat)? = nil
        /// 番茄钟陪你专注：身边摆着番茄计时器，表盘上是还剩的比例（1 = 刚开始）
        var focusLeft: CGFloat?
        /// 踢文件：开始了多久（秒）、往多高踢（弧度）
        var kickTime: CGFloat = 0
        var kickAngle: CGFloat = 0
        /// 吃小鱼干的进度（nil = 没在吃）
        var feedAge: CGFloat? = nil
        /// 打架打输了身上的伤（脑袋上的画进头里，身上的另外叠）
        var injuries: Set<FightInjury> = []
        /// 被摸头时的开心程度 0...1
        var petting: CGFloat = 0
        /// 听歌跟拍摇摆的相位（nil = 没在跳）
        var musicBeat: CGFloat? = nil
        /// 飘出音符 ♪ / ♫
        var musicNotes = false
        /// 戴小耳机
        var headphones = false
    }

    /// 侧身小猫的配色：从主画面的取色工具里推出来，保证和坐着时是同一只猫
    struct WalkerPalette {
        var body: NSColor
        /// 肚皮（虎斑、双色）
        var belly: NSColor?
        /// 背上和头顶的色块（双色）
        var back: NSColor?
        /// 背上的条纹（虎斑）
        var stripe: NSColor?
        /// 三花的黑色块
        var calico: NSColor?
        /// 重点色的脸（暹罗、布偶）
        var mask: NSColor?
        var legs: NSColor
        var paws: NSColor
        var ears: NSColor
        var tail: NSColor
        var outline: NSColor
        var eye: NSColor
        var earInner: NSColor?
        var cute: Bool
        /// 尾巴上的两道环纹（和键盘前正脸猫同色；只有美短、橘白系有）
        var tailBand: NSColor? = nil
    }

    static func walkerPalette(coat: CatCoatTheme, eyeTheme: EyeColorTheme) -> WalkerPalette {
        let eye = pet?.eyeColor ?? eyeTheme.primaryColor
        let cute = isCute(coat)
        let inner = pet?.innerEarColor ?? (cute ? HexColor.mix(rgb(0xF4ABAE), earTailColor(coat), 0.22) : nil)
        switch coat {
        case .siamese:
            return WalkerPalette(body: siameseCream, belly: nil, back: nil, stripe: nil, calico: nil, mask: siamesePoint,
                                 legs: siamesePoint, paws: siamesePoint, ears: siamesePoint, tail: siamesePoint,
                                 outline: siameseOutline, eye: eye, earInner: siameseInnerEar, cute: false)
        case .shorthair:
            let belly = coatRGB(0xF2EEE4)
            return WalkerPalette(body: bodyColor(coat), belly: belly, back: nil, stripe: coatRGB(0x363536, 0.8), calico: nil,
                                 mask: nil, legs: bodyColor(coat), paws: belly, ears: earTailColor(coat), tail: earTailColor(coat),
                                 outline: cuteOutline(coat), eye: eye, earInner: inner, cute: cute,
                                 tailBand: coatRGB(0x55595A, 0.5))
        case .orangeWhite:
            let patch = limbColor(coat)
            let white = bodyColor(coat)
            let legs = pet?.whiteLegs == true ? white : patch
            return WalkerPalette(body: white, belly: nil, back: patch, stripe: coatRGB(0xA57543, 0.55),
                                 calico: pet?.tricolor == true ? pet?.accentColor : nil, mask: nil,
                                 legs: legs, paws: pawColor(coat), ears: earTailColor(coat), tail: earTailColor(coat),
                                 outline: cuteOutline(coat), eye: eye, earInner: inner, cute: cute,
                                 tailBand: coatRGB(0xA57543, 0.5))
        case .classicBlack:
            if pet != nil {
                return WalkerPalette(body: bodyColor(coat), belly: nil, back: nil, stripe: nil, calico: nil, mask: nil,
                                     legs: bodyColor(coat), paws: pawColor(coat), ears: earTailColor(coat), tail: earTailColor(coat),
                                     outline: cuteOutline(coat), eye: eye, earInner: inner, cute: cute)
            }
            return WalkerPalette(body: catBlack, belly: nil, back: nil, stripe: nil, calico: nil, mask: nil,
                                 legs: catBlack, paws: catBlack, ears: catBlack, tail: catBlack,
                                 outline: contourMint.withAlphaComponent(0.55), eye: eye, earInner: nil, cute: false)
        }
    }

    /// 小黑（罗小黑形象）的漫游猫形态：纯代码 3D 人偶（Sources/XiaoheiCat.swift），漫游状态机照旧驱动动作；
    /// 这里只负责地面投影和把帽子、耳机、伤口、叼着的东西挂到人偶算出来的真实头部位置上
    private static func drawXiaoheiCatSprite(in ctx: CGContext, pose: WalkerPose, profile: CGFloat = 1,
                                             headYaw: CGFloat = 1) -> Bool {
        guard pet?.seatedForm == .xiaoheiHuman else { return false }
        let shake: CGFloat = pose.pose == .bodyShake ? sin(pose.time * 32) * 1.2 * sin(.pi * pose.shake) : 0
        // 坐姿、举牌和蜷睡已有外层投影。移动时直接使用骨架离地高度。
        let rig = XiaoheiCat.rig(for: pose, profile: profile, headYawLocal: headYaw)
        if pose.pose != .climb && pose.pose != .sit && pose.pose != .sign && pose.pose != .curl {
            drawGroundShadow(in: ctx, centerX: walkerFeet.x - 4, feetY: walkerFeet.y, width: 76, airLift: rig.lift,
                             alpha: 0.14 * max(0, 1 - pose.sink))
        }
        let a = XiaoheiCat.draw(in: ctx, rig: rig, feet: CGPoint(x: walkerFeet.x + shake, y: walkerFeet.y))
        let head = a.head, r = a.headRadius
        if walkerLook.accessory == .bell || walkerLook.accessory == .scarf {
            let back = a.neckBack, front = a.neckFront
            drawWalkerNeckAccessory(in: ctx, back: back, front: front,
                control: CGPoint(x: (back.x + front.x) / 2, y: max(back.y, front.y) + 5), bellT: 0.65,
                tailEnd: CGPoint(x: back.x - 4, y: back.y + 14), tailControl: CGPoint(x: back.x - 6, y: back.y + 4),
                pose: pose, rBlend: pose.runBlend ?? 0, mBlend: pose.moveBlend ?? 0)
        }
        ctx.saveGState(); ctx.translateBy(x: head.x, y: head.y)
        if pose.santaHat { drawSideSantaHat(in: ctx, r: r * 0.68, time: pose.time) }
        if walkerLook.accessory == .bow {
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13)]
            NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
            PaperArt.attributed(string: "🎀", attributes: attrs).draw(at: CGPoint(x: -r * 0.86, y: -r))
            NSGraphicsContext.restoreGraphicsState()
        } else if walkerLook.accessory == .shades {
            ctx.setFillColor(rgb(0x22252B).cgColor)
            for x in [-r * 0.76, r * 0.1] { ctx.fill(CGRect(x: x, y: -r * 0.42, width: r * 0.68, height: r * 0.56)) }
            ctx.setStrokeColor(rgb(0x22252B).cgColor); ctx.setLineWidth(3)
            ctx.move(to: CGPoint(x: -r * 0.1, y: -r * 0.28)); ctx.addLine(to: CGPoint(x: r * 0.12, y: -r * 0.28)); ctx.strokePath()
        }
        ctx.restoreGState()
        if let trinket = pose.trinket {
            ctx.saveGState(); ctx.translateBy(x: a.mouth.x, y: a.mouth.y + 4); drawTrinket(trinket, in: ctx); ctx.restoreGState()
        }
        if !pose.injuries.isEmpty {
            ctx.saveGState(); ctx.translateBy(x: head.x, y: head.y)
            let face = CGPath(ellipseIn: CGRect(x: -r, y: -r * 0.9, width: r * 2, height: r * 1.8), transform: nil)
            drawInjuryTints(in: ctx, rad: r, faceX: 0, injuries: pose.injuries)
            drawHeadDressings(in: ctx, for: InjuredHead(rad: r, faceX: 0, yaw: profile, injuries: pose.injuries),
                              head: [face], farEar: face, outline: rgb(0x3A2A21))
            ctx.restoreGState()
        }
        if pose.pose == .kick {
            drawKickSwoosh(in: ctx, shoulder: a.nearShoulder, groundY: walkerFeet.y, time: pose.kickTime, angle: pose.kickAngle)
        }
        if pose.pose == .sign {
            let geo = makeSignGeometry(pose: pose, feet: walkerFeet, wk: 1, limb: 1, breathe: 0)
            let black = XiaoheiCat.Palette().body, outline = XiaoheiCat.Palette().outline
            drawSignStick(in: ctx, geo: geo, pal: walkerPalette(coat: walkerLook.coat, eyeTheme: walkerLook.eye), limb: 1,
                fillLimb: { path, _, _ in
                    XRender.stroke(ctx, path, outline, 2.9); XRender.fill(ctx, path, black) },
                fillPaw: { path in XRender.stroke(ctx, path, outline, 2.9); XRender.fill(ctx, path, black) })
        }
        return true
    }

    private static func drawXiaoheiPeekSprite(in ctx: CGContext, center: CGPoint, r: CGFloat, tilt: CGFloat,
                                              blink: Bool, look: CGPoint) -> Bool {
        if pet?.id == XiaoheiVector.petID {
            XiaoheiArtwork.felineHead(in:ctx,center:center,scale:r/96,yaw:0,pitch:0,roll:tilt,blink:blink ? 1 : 0,gaze:look)
            return true
        }
        guard pet?.seatedForm == .xiaoheiHuman else { return false }
        XiaoheiCat.drawHead(in: ctx, center: center, radius: r * 1.02, tilt: tilt, blink: blink, look: look)
        return true
    }

    // MARK: Draw

    /// 爬窗框时的画布锚点（窗框上爪子贴着的那一点）：小猫转 90 度后横着占画布，锚点挪到靠窗框的那一侧
    static func climbAnchor(wallOnRight: Bool) -> CGPoint {
        CGPoint(x: wallOnRight ? 182 : 8, y: 92)
    }

    static func drawWalker(in ctx: CGContext, pose: WalkerPose, visitPack: VisitPack? = nil) {
        let look = walkerLook
        let coat = look.coat
        refreshWalkerPet(coat: coat)
        let pal = walkerPalette(coat: coat, eyeTheme: look.eye)
        if let visitorLook, let visitPack, (visitorLook.petSpec?.id ?? visitorLook.petID) == visitPack.id,
           !(VectorCatSkin.supports(pet?.id) && (VectorCatRig.needsLivePose(pose) || look.accessory != .none)),
           visitPack.drawVisitor(in: ctx, pose: pose) {
            drawWalkerOverlays(in: ctx, pose: pose, pal: pal)
            return
        }
        if pet?.id == XiaoheiVector.petID {
            drawXiaoheiContinuousWalker(in:ctx,pose:pose,pal:pal)
            return
        }
        if let skin = VectorCatSkin(petID: pet?.id) {
            let mouth = VectorCatRig.drawWalker(in: ctx, pose: pose, skin: skin, holdingBoard: !pose.signLines.isEmpty)
            drawWalkerOverlays(in: ctx, pose: pose, pal: pal, mouth: mouth)
            return
        }
        if pose.pose == .climb {
            // 爬窗框：把走路的侧身小猫转 90 度，头朝上、爪子贴着窗框（facing > 0 = 窗框在右边）
            let wallRight = pose.facing > 0
            let anchor = climbAnchor(wallOnRight: wallRight)
            ctx.saveGState()
            ctx.translateBy(x: anchor.x, y: anchor.y)
            if wallRight {
                ctx.rotate(by: -.pi / 2)
            } else {
                ctx.rotate(by: .pi / 2)
                ctx.scaleBy(x: -1, y: 1)
            }
            ctx.translateBy(x: -walkerFeet.x, y: -walkerFeet.y)
            var climbing = pose
            climbing.facing = 1
            drawMovingWalker(in: ctx, pose: climbing, pal: pal)
            ctx.restoreGState()
            return
        }
        if pose.pose == .peek, let edge = pose.peekEdge {
            drawPeek(in: ctx, edge: edge, reveal: pose.peekReveal, pose: pose, pal: pal)
            return
        }
        ctx.saveGState()
        // 底边偷看前：整只猫往下沉，屏幕底边以下不画
        if pose.sink > 0 {
            ctx.clip(to: CGRect(x: 0, y: 0, width: walkerCanvas.width, height: walkerFeet.y))
            ctx.translateBy(x: 0, y: pose.sink * 110)
        }
        switch pose.pose {
        case .sit:
            let turn = turnMetrics(for: pose)
            let isTurning = abs(pose.turnScale ?? pose.facing) < 0.99
            ctx.translateBy(x: walkerFeet.x, y: 0)
            ctx.scaleBy(x: isTurning ? turn.bodyDir : (pose.facing < 0 ? -1 : 1), y: 1)
            ctx.translateBy(x: -walkerFeet.x, y: 0)
            drawGroundShadow(in: ctx, centerX: walkerFeet.x - 6, feetY: walkerFeet.y, width: 68, airLift: 0,
                             alpha: 0.14 * max(0, 1 - pose.sink))
            drawSittingWalker(in: ctx, pose: pose, pal: pal, headYaw: isTurning ? turn.localHeadYaw : 1)
        case .sign:
            if pose.facing < 0 {
                ctx.translateBy(x: walkerCanvas.width, y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            drawGroundShadow(in: ctx, centerX: walkerFeet.x - 6, feetY: walkerFeet.y, width: 68, airLift: 0,
                             alpha: 0.14 * max(0, 1 - pose.sink))
            drawSittingWalker(in: ctx, pose: pose, pal: pal)
        case .curl:
            if pose.facing < 0 {
                ctx.translateBy(x: walkerCanvas.width, y: 0)
                ctx.scaleBy(x: -1, y: 1)
            }
            drawGroundShadow(in: ctx, centerX: walkerFeet.x - 4, feetY: walkerFeet.y, width: 88, airLift: 0,
                             alpha: 0.14 * max(0, 1 - pose.sink))
            drawCurledWalker(in: ctx, pose: pose, pal: pal)
        default:
            // 2.5D 立体转身：脑袋先转过正面、身子在透视缩短中保持圆润饱满，不再像纸片一样压扁
            let turn = turnMetrics(for: pose)
            ctx.translateBy(x: walkerFeet.x, y: 0)
            ctx.scaleBy(x: turn.bodyDir, y: 1)
            ctx.translateBy(x: -walkerFeet.x, y: 0)
            drawMovingWalker(in: ctx, pose: pose, pal: pal, profile: turn.bodyProfile, headYaw: turn.localHeadYaw)
        }
        ctx.restoreGState()
        drawWalkerOverlays(in: ctx, pose: pose, pal: pal)
    }

    private static func drawWalkerOverlays(in ctx: CGContext, pose: WalkerPose, pal: WalkerPalette, mouth: CGPoint? = nil) {
        // 牌子上的字不跟着朝向翻转
        if pose.pose == .sign {
            drawSignBoard(in: ctx, pose: pose)
        }
        // 番茄计时器摆在鼻尖前面；不跟着朝向翻转（表盘总是顺时针走）
        if pose.pose == .curl, let left = pose.focusLeft {
            let tomatoX = pose.facing < 0 ? walkerCanvas.width - focusTomatoX : focusTomatoX
            drawFocusTomato(in: ctx, centerX: tomatoX, groundY: walkerFeet.y, left: left, appear: pose.curl)
        }
        // Zzz 不跟着朝向翻转（字母不能镜像）
        if pose.pose == .curl && pose.asleep {
            let head = curledHeadCenter(curl: pose.curl)
            let x = pose.facing < 0 ? walkerCanvas.width - head.x : head.x
            // 从头顶前上方飘出来，躲开耳朵
            drawSleepZs(in: ctx, from: CGPoint(x: x + pose.facing * 18, y: head.y - 44), facing: pose.facing, time: pose.time)
        }
        // 小鱼干、碎渣、被摸爱心、听歌音符都不跟着朝向翻转
        if let feedAge = pose.feedAge, pose.pose != .climb, pose.pose != .peek {
            drawVisitorFishOverlay(in: ctx, pose: pose, age: feedAge, contact: mouth)
        }
        if pose.petting > 0.05, pose.pose != .climb, pose.pose != .peek {
            drawVisitorPetHearts(in: ctx, pose: pose)
        }
        if pose.musicBeat != nil, pose.musicNotes, pose.pose == .stand || pose.pose == .sit {
            drawVisitorMusicNotes(in: ctx, pose: pose, color: pal.eye)
        }
    }

    private static func drawButterfly(in c: CGContext, pose: WalkerPose, amount: CGFloat) {
        guard let (_, t) = pose.trick, amount > 0 else {return}
        c.saveGState()
        defer {c.restoreGState()}
        let x = 71 + 6*sin(t*2.8) - 13*XiaoheiVolume.ease((t-2)/0.48)
        let y = 27 + 8*sin(t*3.5-2.5) + 28*XiaoheiVolume.ease((t-2)/0.48)
        c.translateBy(x: walkerFeet.x + pose.facing*x, y:y)
        c.rotate(by:pose.facing*0.28*cos(t*5))
        c.setAlpha(amount)
        c.setShadow(offset:.zero,blur:9,color:rgb(0xE7CE77).withAlphaComponent(0.7).cgColor)
        c.setFillColor(NSColor.white.cgColor)
        c.setStrokeColor(rgb(0xDACF9D).withAlphaComponent(0.65).cgColor)
        c.setLineWidth(0.45)
        c.fillEllipse(in:CGRect(x:-1.3,y:-4,width:2.6,height:8))
        for side:CGFloat in [-1,1] {
            c.saveGState()
            c.scaleBy(x:side*(0.64+0.35*cos(t*31)),y:1)
            c.move(to:.zero)
            c.addCurve(to:CGPoint(x:3,y:1),control1:CGPoint(x:9,y:-18),control2:CGPoint(x:14,y:-4))
            c.addCurve(to:.zero,control1:CGPoint(x:9,y:8),control2:CGPoint(x:2,y:9))
            c.drawPath(using:.fillStroke)
            c.restoreGState()
        }
    }

    private static func drawXiaoheiContinuousWalker(in ctx:CGContext,pose:WalkerPose,pal:WalkerPalette) {
        let accessory = walkerLook.accessory
        let painted = accessory == .none || accessory == .bow || (pose.desktopActor && accessory == .shades)
        if painted && pose.injuries.isEmpty && !pose.santaHat && !pose.headphones &&
            pose.trinket == nil && pose.feedAge == nil && pose.petting == 0 && pose.sink == 0 {
            let rig = XiaoheiRig.state(pose)
            if XiaoheiStudio.draw(pose,state:rig,in:ctx) {
                drawButterfly(in:ctx,pose:pose,amount:rig.performance.butterfly)
                if pose.pose == .curl {
                    if let left = pose.focusLeft {
                        drawFocusTomato(in:ctx,centerX:pose.facing<0 ? walkerCanvas.width-focusTomatoX:focusTomatoX,
                            groundY:walkerFeet.y,left:left,appear:pose.curl)
                    }
                    if pose.asleep {
                        drawSleepZs(in:ctx,from:CGPoint(x:walkerFeet.x+pose.facing*34,y:walkerFeet.y-112),
                                    facing:pose.facing,time:pose.time)
                    }
                }
                if pose.musicBeat != nil && pose.musicNotes && (pose.pose == .stand || pose.pose == .sit) {
                    drawVisitorMusicNotes(in:ctx,pose:pose,color:pal.eye)
                }
                return
            }
        }
        if pose.pose == .peek,let edge=pose.peekEdge {
            drawPeek(in:ctx,edge:edge,reveal:pose.peekReveal,pose:pose,pal:pal);return
        }
        ctx.saveGState()
        var p=pose
        if pose.pose == .climb {
            let right=pose.facing>0,a=climbAnchor(wallOnRight:right)
            ctx.translateBy(x:a.x,y:a.y);ctx.rotate(by:right ? -.pi/2:.pi/2)
            ctx.translateBy(x:-walkerFeet.x,y:-walkerFeet.y)
            p.facing=right ? 1:-1;p.turnScale=p.facing
        }
        if p.sink>0 {
            ctx.clip(to:CGRect(x:0,y:0,width:walkerCanvas.width,height:walkerFeet.y))
            ctx.translateBy(x:0,y:p.sink*110)
        }
        let state=XiaoheiRig.state(p),head=state.headCenter
        let act = state.performance
        if act.height > 0 {
            // Shadow stays on the desk while the body follows a ballistic arc.
            let shrink = act.height/51
            let width = 96-32*shrink
            ctx.setFillColor(NSColor(white:0,alpha:0.11-0.06*shrink).cgColor)
            ctx.fillEllipse(in:CGRect(x:walkerFeet.x-width/2,y:walkerFeet.y-3,width:width,height:7))
            let pivot = CGPoint(x:walkerFeet.x,y:walkerFeet.y-51)
            ctx.translateBy(x:pivot.x,y:pivot.y-act.height)
            ctx.rotate(by:act.rotation)
            ctx.translateBy(x:-pivot.x,y:-pivot.y)
        }
        XiaoheiRig.drawBody(state,pose:p,in:ctx)
        // Anchor the collar between the projected shoulders and chin. As
        // the head tucks in, the loose end folds behind it above the floor.
        let yaw = state.camera.yaw / 0.98
        let neckX = head.x - 11 * yaw * (1-state.curl)
        let neckY = min(head.y + 76*state.headScale, walkerFeet.y - 19) - 9 * state.curl
        let endY = min(neckY + 20, walkerFeet.y - 6) - 14 * state.curl
        let trail = 13 * yaw + 5 * (1-abs(yaw))
        drawWalkerNeckAccessory(in:ctx,back:CGPoint(x:neckX-15,y:neckY-2*yaw),
            front:CGPoint(x:neckX+15,y:neckY+2*yaw),
            control:CGPoint(x:neckX,y:neckY+8),bellT:0.5+0.15*yaw,tailT:0.5-0.28*yaw,
            tailEnd:CGPoint(x:neckX-trail+sin(p.time*5)*2,y:endY),
            tailControl:CGPoint(x:neckX-trail*1.25,y:neckY+(endY-neckY)*0.48),
            pose:p,rBlend:p.runBlend ?? 0,mBlend:p.moveBlend ?? 0)
        XiaoheiRig.drawHead(state,pose:p,in:ctx)
        XiaoheiRig.drawForegroundPaws(state,pose:p,in:ctx)
        ctx.saveGState();ctx.translateBy(x:head.x,y:head.y);ctx.rotate(by:state.headRoll)
        ctx.scaleBy(x:state.headScale*2,y:state.headScale*2)
        if !p.injuries.isEmpty {
            let face=CGPath(ellipseIn:CGRect(x:-46,y:-32,width:92,height:70),transform:nil)
            drawInjuryTints(in:ctx,rad:37,faceX:state.headYaw*7,injuries:p.injuries)
            drawHeadDressings(in:ctx,for:InjuredHead(rad:37,faceX:state.headYaw*7,yaw:state.headYaw,injuries:p.injuries),
                head:[face],farEar:face,outline:rgb(0x4A352B))
        }
        if p.santaHat {drawSideSantaHat(in:ctx,r:25,time:p.time)}
        else if p.headphones {drawSideHeadphones(in:ctx,r:37,accent:pal.eye,yaw:state.headYaw)}
        if walkerLook.accessory == .bow {
            XiaoheiArtwork.drawEarBow(in:ctx,yaw:state.headYaw,fold:state.earFold)
        } else if walkerLook.accessory == .shades {
            ctx.setFillColor(rgb(0x22252B).cgColor)
            for x:CGFloat in [-28,4] {ctx.fill(CGRect(x:x,y:-17,width:26,height:21))}
            ctx.setStrokeColor(rgb(0x22252B).cgColor);ctx.setLineWidth(3);ctx.move(to:CGPoint(x:-2,y:-11));ctx.addLine(to:CGPoint(x:4,y:-11));ctx.strokePath()
        }
        if let trinket=p.trinket {ctx.saveGState();ctx.translateBy(x:5,y:27);drawTrinket(trinket,in:ctx);ctx.restoreGState()}
        ctx.restoreGState()
        drawButterfly(in:ctx,pose:p,amount:act.butterfly)
        ctx.restoreGState()
        if p.pose == .climb {return}
        if p.pose == .sign {drawSignBoard(in:ctx,pose:p)}
        if p.pose == .curl,let left=p.focusLeft {
            drawFocusTomato(in:ctx,centerX:p.facing<0 ? walkerCanvas.width-focusTomatoX:focusTomatoX,
                groundY:walkerFeet.y,left:left,appear:p.curl)
        }
        if p.pose == .curl && p.asleep {
            drawSleepZs(in:ctx,from:CGPoint(x:head.x+p.facing*18,y:head.y-44),facing:p.facing,time:p.time)
        }
        if let age=p.feedAge {drawVisitorFishOverlay(in:ctx,pose:p,age:age)}
        if p.petting>0.05 {drawVisitorPetHearts(in:ctx,pose:p)}
        if p.musicBeat != nil && p.musicNotes && (p.pose == .stand || p.pose == .sit) {
            drawVisitorMusicNotes(in:ctx,pose:p,color:pal.eye)
        }
    }

    /// 尾巴上两道环纹：和键盘前正脸猫一样落在尾巴一半和四分之三处，沿三次曲线的中线横着画，裁在尾巴里
    private static func drawTailBands(in ctx: CGContext, tail: CGPath, from p0: CGPoint, _ c1: CGPoint, _ c2: CGPoint,
                                      to p3: CGPoint, color: NSColor?) {
        guard let color else { return }
        ctx.saveGState()
        ctx.addPath(tail); ctx.clip()
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(3)
        ctx.setLineCap(.butt)
        for t: CGFloat in [0.50, 0.78] {
            let u = 1 - t
            let p = CGPoint(x: u * u * u * p0.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * p3.x,
                            y: u * u * u * p0.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * p3.y)
            let dx = 3 * u * u * (c1.x - p0.x) + 6 * u * t * (c2.x - c1.x) + 3 * t * t * (p3.x - c2.x)
            let dy = 3 * u * u * (c1.y - p0.y) + 6 * u * t * (c2.y - c1.y) + 3 * t * t * (p3.y - c2.y)
            let len = max(0.001, hypot(dx, dy)), nx = -dy / len * 8, ny = dx / len * 8
            ctx.move(to: CGPoint(x: p.x + nx, y: p.y + ny))
            ctx.addLine(to: CGPoint(x: p.x - nx, y: p.y - ny))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// 地面接触影：腾空时变窄变淡，增加跃动纵深感
    private static func drawGroundShadow(in ctx: CGContext, centerX: CGFloat, feetY: CGFloat, width: CGFloat,
                                         airLift: CGFloat, alpha: CGFloat) {
        guard alpha > 0.005 else { return }
        let w = width * max(0.45, 1 - airLift * 0.016)
        let h: CGFloat = 9.5 * max(0.55, 1 - airLift * 0.02)
        let a = alpha * max(0.35, 1 - airLift * 0.035)
        ctx.saveGState()
        ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: a).cgColor)
        ctx.fillEllipse(in: CGRect(x: centerX - w / 2, y: feetY - h * 0.55, width: w, height: h))
        ctx.restoreGState()
    }

    /// 算转身朝向：身体以缓动曲线过正面，脑袋比身子先领半步转过去
    private static func turnMetrics(for pose: WalkerPose) -> (bodyDir: CGFloat, bodyProfile: CGFloat, localHeadYaw: CGFloat) {
        let rawTurn = max(-1, min(1, pose.turnScale ?? pose.facing))
        let u = (rawTurn + 1) * 0.5
        let bodyYaw = (u * u * (3 - 2 * u)) * 2 - 1
        let lead = (pose.facing >= 0 ? 0.12 : -0.12) * sin(.pi * u)
        let hu = max(0, min(1, u + lead))
        let headYaw = (hu * hu * (3 - 2 * hu)) * 2 - 1
        let bodyDir: CGFloat = bodyYaw >= 0 ? 1 : -1
        return (bodyDir, abs(bodyYaw), headYaw * bodyDir)
    }

    private static func drawMovingWalker(in ctx: CGContext, pose: WalkerPose, pal: WalkerPalette,
                                         profile: CGFloat = 1, headYaw: CGFloat = 1) {
        if drawXiaoheiCatSprite(in: ctx, pose: pose, profile: profile, headYaw: headYaw) { return }
        let pTurn = max(0, min(1, profile))
        let front = 1 - pTurn
        let feet = walkerFeet
        let ground = feet.y
        let widthK = CGFloat(pet?.shape.bodyWidth ?? 1).squareRoot()
        let bodyLen: CGFloat = 27.5 * widthK
        let baseH: CGFloat = 22.0
        let baseLift: CGFloat = 38.0
        let p = pose.phase
        let t = pose.time

        let rBlend = max(0, min(1, pose.runBlend ?? (pose.pose == .run ? 1 : 0)))
        let mBlend = max(0, min(1, pose.moveBlend ?? ([.walk, .run, .stalk].contains(pose.pose) ? 1 : 0)))
        let cProg = max(0, min(1, pose.crouchProgress ?? (pose.pose == .crouch ? 1 : 0)))
        let lProg = max(0, min(1, pose.landProgress ?? (pose.pose == .land ? 0.35 : 0)))

        let cycle = p / (2 * .pi)
        let u = cycle - floor(cycle)

        var lift = baseLift
        var tilt: CGFloat = 0
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
        var arch: CGFloat = 0
        var airLift: CGFloat = 0
        var earPin: CGFloat = 0

        let walkLift = baseLift + abs(sin(p)) * 2.6 * mBlend
        let walkTilt = sin(p * 2) * 0.03 * mBlend
        let walkSX = 1 - cos(p * 2) * 0.02 * mBlend
        let walkSY = 1 + cos(p * 2) * 0.025 * mBlend

        let runAir = pow(max(0, sin(2 * .pi * u + 0.08)), 1.15) * 13.5
        let stretchWave = cos(2 * .pi * (u - 0.22))
        let runSX = 1 + 0.11 * stretchWave
        let runSY = 1 - 0.075 * stretchWave
        let runTilt = -0.14 * cos(2 * .pi * (u - 0.02))
        let runArch = max(0, -stretchWave) * 5.5
        let runLift = 37.5 + runAir - max(0, -stretchWave) * 3.5
        switch pose.pose {
        case .stand, .sit, .peek, .curl, .sign:
            let breath = sin(t * 2.2)
            lift = baseLift + breath * 0.6
            scaleY = 1 + breath * 0.02
            scaleX = 1 - breath * 0.015
        case .walk, .run:
            lift = walkLift + (runLift - walkLift) * rBlend
            tilt = walkTilt + (runTilt - walkTilt) * rBlend
            scaleX = walkSX + (runSX - walkSX) * rBlend
            scaleY = walkSY + (runSY - walkSY) * rBlend
            arch = runArch * rBlend
            airLift = runAir * rBlend
            earPin = (0.26 + 0.06 * stretchWave) * rBlend
        case .crouch:
            let e = cProg * cProg * (3 - 2 * cProg)
            lift = baseLift - 9.0 * e
            scaleX = 1 + 0.11 * e
            scaleY = 1 - 0.15 * e
            tilt = 0.06 * e
            if pose.squat > 0 {
                let k = pose.squat
                tilt -= 0.30 * k
                scaleX -= 0.22 * k
                scaleY += 0.14 * k
                arch = (9 + 1.5 * sin(t * 3)) * k
            }
            if pose.scratchStretch > 0 {
                let bow = pose.scratchStretch
                lift += (5 + 1.5 * cos(2 * p)) * bow
                tilt += (0.18 + 0.035 * sin(2 * p)) * bow
                scaleX += 0.13 * bow
            }
        case .air:
            tilt = (pose.air - 0.45) * 0.62
            scaleX = 1.12
            scaleY = 0.90
            lift = 42.0
            earPin = 0.18
        case .land:
            if pose.skidding {
                let e = sin(.pi * pow(lProg, 0.75))
                tilt = -0.18 * e
                lift = baseLift - 6.5 * e
                scaleX = 1 + 0.08 * e
                scaleY = 1 - 0.10 * e
                earPin = 0.22 * e
            } else {
                let sq = sin(.pi * min(1, lProg * 1.45)) * (1 - lProg * 0.55)
                lift = baseLift - 7.5 * sq
                scaleX = 1 + 0.12 * sq
                scaleY = 1 - 0.13 * sq
            }
        case .stalk:
            lift = 29.0 + sin(p * 2) * 0.7
            scaleX = 1.07
            scaleY = 0.93
            tilt = 0.05
            earPin = 0.22
        case .wiggle:
            lift = 28.0
            scaleX = 1.04
            scaleY = 0.95
            tilt = 0.09
            earPin = 0.24
        case .climb:
            lift = 28.0 + sin(p * 2) * 1.1
            scaleX = 1.08
            scaleY = 0.94
        case .pawShake:
            tilt = -0.04 * sin(.pi * pose.shake)
        case .bodyShake:
            let env = sin(.pi * pose.shake)
            tilt = sin(t * 34) * 0.07 * env
            lift += abs(sin(t * 34)) * 1.6 * env
        case .knockTap:
            tilt = 0.05 * sin(.pi * pose.tap)
        case .kick:
            let body = kickBody(pose.kickTime)
            tilt = body.tilt
            lift = baseLift - body.drop
            scaleX = 1 - 0.03 * body.drop
            earPin = 0.15 * body.drop / 3
        }
        // 腿瘸了：走起来一颠一颠——轮到伤腿那一步不敢踩实，身子往前一栽、往下一沉
        if pose.injuries.contains(.limp) && (pose.pose == .walk || pose.pose == .run) {
            let hitch = pow(max(0, sin(p)), 3)
            lift -= hitch * 5 * mBlend
            tilt += hitch * 0.10 * mBlend
        }
        if pose.pose != .air && pose.pose != .climb {
            drawGroundShadow(in: ctx, centerX: feet.x - 4 * pTurn, feetY: ground,
                             width: (42 + 22 * pTurn) * widthK * scaleX,
                             airLift: airLift, alpha: 0.15 * max(0, 1 - pose.sink))
        }
        drawRunEffects(in: ctx, feet: feet, centerY: ground - lift, u: u, runBlend: rBlend,
                       skidding: pose.skidding, landProgress: lProg, isClimb: pose.pose == .climb)

        let bodyH = baseH * scaleY
        let halfLen = bodyLen * scaleX
        let torsoHalf = halfLen * pTurn + bodyH * 0.86 * widthK * front
        let center = CGPoint(x: feet.x - 4 * pTurn, y: ground - lift)

        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: tilt * pTurn)

        // 圆润饱满 Q 版豆豆躯干：转身时沿纵轴缩短并保留胸腔宽度，绝不压扁
        let torso: CGPath
        if arch > 0.1 {
            let spine = CGMutablePath()
            spine.move(to: CGPoint(x: -torsoHalf, y: 0))
            spine.addCurve(to: CGPoint(x: torsoHalf, y: 0),
                           control1: CGPoint(x: -torsoHalf, y: -bodyH * 1.32 - arch),
                           control2: CGPoint(x: torsoHalf, y: -bodyH * 1.32 - arch))
            spine.addCurve(to: CGPoint(x: -torsoHalf, y: 0),
                           control1: CGPoint(x: torsoHalf, y: bodyH * 1.28 - arch * 0.65),
                           control2: CGPoint(x: -torsoHalf, y: bodyH * 1.28 - arch * 0.65))
            spine.closeSubpath()
            torso = spine
        } else {
            torso = CGPath(roundedRect: CGRect(x: -torsoHalf, y: -bodyH, width: torsoHalf * 2, height: bodyH * 2),
                           cornerWidth: min(bodyH, torsoHalf), cornerHeight: min(bodyH, torsoHalf), transform: nil)
        }
        let spread = rBlend * stretchWave * 2.5
        let chestW = halfLen * 0.92 * pTurn + bodyH * 1.72 * widthK * front
        let chestMidX = (halfLen * 0.70 + spread) * pTurn
        let chestRect = CGRect(x: chestMidX - chestW / 2, y: -bodyH * 0.94, width: chestW, height: bodyH * 1.88)
        let chest = CGPath(ellipseIn: chestRect, transform: nil)
        let wiggleX = pose.pose == .wiggle ? sin(t * 16) * 3.5 : 0
        let wiggleUp: CGFloat = pose.pose == .wiggle ? 6.5 : 0
        let haunchW = halfLen * 1.02 * pTurn + bodyH * 1.82 * widthK * front
        let haunchMidX = (-halfLen * 0.55 - spread + wiggleX) * pTurn
        let haunchRect = CGRect(x: haunchMidX - haunchW / 2, y: -bodyH * 0.90 - arch * 0.4 - wiggleUp,
                                width: haunchW, height: bodyH * 1.94)
        let haunch = CGPath(ellipseIn: haunchRect, transform: nil)
        let bodyParts = [torso, chest, haunch]

        // 关节藏在身体内部，保证接缝自然融合（转身过正面时左右对称撑开）
        let shoulder = CGPoint(x: chestRect.midX + 1.5 * pTurn, y: chestRect.midY + 3)
        let hip = CGPoint(x: haunchRect.midX + 1.5 * pTurn, y: haunchRect.midY + 2)
        let groundY = lift / max(0.6, cos(tilt * pTurn))
        let limb = CGFloat(pet?.shape.limbWidth ?? 1).squareRoot()

        /// 4 拍不滑步步态：支撑期脚掌贴地从 +amp 线性后推到 -amp，摆动期自然抬起前摆
        func walkStep(_ joint: CGPoint, phaseOffset: CGFloat, front: Bool, strideAmp: CGFloat,
                      liftH: CGFloat) -> (end: CGPoint, fold: CGFloat) {
            let cyc = (p + phaseOffset) / (2 * .pi)
            let c = cyc - floor(cyc)
            let baseX = joint.x + (front ? 2 : -1)
            if c < 0.60 {
                let s = c / 0.60
                let dx = strideAmp * (1 - 2 * s)
                return (CGPoint(x: baseX + dx, y: groundY), 0)
            } else {
                let s = (c - 0.60) / 0.40
                let dx = -strideAmp + 2 * strideAmp * (0.5 - 0.5 * cos(.pi * s))
                let liftY = sin(.pi * s) * liftH
                return (CGPoint(x: baseX + dx, y: groundY - liftY), sin(.pi * s) * 0.45)
            }
        }

        /// 轻快跃动飞奔腿：前腿往前探再蹬后，后腿往后踢再收回肚子底下，前后分区绝不打结交叉
        func runStep(_ joint: CGPoint, front: Bool, near: Bool) -> (end: CGPoint, fold: CGFloat) {
            let vRaw = u + (near ? 0 : 0.06)
            let v = vRaw - floor(vRaw)
            if front {
                let dx: CGFloat
                let liftY: CGFloat
                let fold: CGFloat
                if v < 0.48 {
                    let s = v / 0.48
                    dx = 5 + 12 * sin(.pi * min(1, s * 0.72))
                    liftY = sin(.pi * s) * 14
                    fold = sin(.pi * s) * 0.35
                } else if v < 0.84 {
                    let s = (v - 0.48) / 0.36
                    dx = 13 - 16 * s
                    liftY = 0
                    fold = 0
                } else {
                    let s = (v - 0.84) / 0.16
                    dx = -3 + 8 * s
                    liftY = sin(.pi * 0.5 * s) * 8
                    fold = 0.5 * s
                }
                return (CGPoint(x: joint.x + dx, y: groundY - liftY), fold)
            } else {
                let dx: CGFloat
                let liftY: CGFloat
                let fold: CGFloat
                if v < 0.14 {
                    let s = v / 0.14
                    dx = -8 - 9 * s
                    liftY = s * 6
                    fold = 0.1 * s
                } else if v < 0.52 {
                    let s = (v - 0.14) / 0.38
                    dx = -17 + 7 * s
                    liftY = 6 + sin(.pi * s) * 10
                    fold = 0.25 * sin(.pi * s)
                } else if v < 0.68 {
                    let s = (v - 0.52) / 0.16
                    dx = -10 + 15 * s
                    liftY = 6 * (1 - s)
                    fold = 0.55 * (1 - s)
                } else {
                    let s = (v - 0.68) / 0.32
                    dx = 5 - 13 * s
                    liftY = 0
                    fold = 0
                }
                return (CGPoint(x: joint.x + dx, y: groundY - liftY), fold)
            }
        }

        func legEndAndFold(_ joint: CGPoint, offset: CGFloat, front: Bool, near: Bool) -> (end: CGPoint, fold: CGFloat) {
            switch pose.pose {
            case .air:
                let dx: CGFloat = front ? (near ? 14 : 10) : (near ? -14 : -10)
                let reach = front ? pose.pounceReach : 0
                let x = joint.x + dx + (near ? 21 : 17) * reach
                let y = groundY - 6 - (near ? 23 : 15) * reach
                return (CGPoint(x: x, y: y), 0.15)
            case .crouch where pose.squat > 0:
                let k = pose.squat
                let x = joint.x + k * (front ? 4 : 7)
                let y = groundY - x * tan(tilt * pTurn) - (near ? 0 : 3 * k)
                return (CGPoint(x: x, y: y), front ? 0.1 : 0.98 * k)
            case .crouch where pose.scratchStretch > 0:
                // 抬爪前伸，落下时往回勾，后腿补偿躯干的倾斜保持着地。
                let bow = pose.scratchStretch
                let cycle = p + (near ? 0 : .pi)
                let reach = front ? 32 + 16 * cos(cycle) : -3
                let liftOff = front ? max(0, -sin(cycle)) * 9 : 0
                let x = joint.x + bow * reach
                let depth: CGFloat = near ? 1 : -5
                let y = groundY - x * tan(tilt * pTurn) + bow * (depth - liftOff)
                return (CGPoint(x: x, y: y), liftOff / 16)
            case .land where pose.skidding:
                let dx: CGFloat = front ? (near ? 15 : 11) : (near ? 7 : 4)
                return (CGPoint(x: joint.x + dx, y: groundY), front ? 0 : 0.2)
            case .climb:
                let c = sin(p + offset)
                if front {
                    let reach = 0.5 + 0.5 * c
                    let lift = max(0, cos(p + offset)) * 5
                    return (CGPoint(x: joint.x + 10 + reach * 28, y: groundY - lift), 0)
                }
                return (CGPoint(x: joint.x - 2 + c * 9, y: groundY), 0.8)
            case .stalk:
                let phaseOff: CGFloat = front ? (near ? 0 : .pi) : (near ? 1.5 * .pi : 0.5 * .pi)
                return walkStep(joint, phaseOffset: phaseOff, front: front, strideAmp: 5.5, liftH: 3.0)
            case .walk where front && near && pose.injuries.contains(.limp),
                 .run where front && near && pose.injuries.contains(.limp):
                // 伤腿缩着悬在半空跟着晃，每走一步只用脚尖轻轻点一下地
                let tap = pow(max(0, sin(p)), 6)
                return (CGPoint(x: joint.x + 4 + sin(p) * 3, y: groundY - 9 + tap * 7), 0.55 * (1 - tap))
            case .walk, .run:
                let phaseOff: CGFloat = front ? (near ? 0 : .pi) : (near ? 1.5 * .pi : 0.5 * .pi)
                let w = walkStep(joint, phaseOffset: phaseOff, front: front, strideAmp: 9.5 * mBlend, liftH: 7.5 * mBlend)
                if rBlend < 0.01 { return w }
                let r = runStep(joint, front: front, near: near)
                let ex = w.end.x + (r.end.x - w.end.x) * rBlend
                let ey = w.end.y + (r.end.y - w.end.y) * rBlend
                return (CGPoint(x: ex, y: ey), w.fold + (r.fold - w.fold) * rBlend)
            case .stand where front && near && pose.injuries.contains(.limp):
                // 站着也不敢踩实：伤腿微微抬着
                return (CGPoint(x: joint.x + 6, y: groundY - 5), 0.4)
            case .kick where front && near:
                return kickLegEnd(joint, groundY: groundY, time: pose.kickTime, angle: pose.kickAngle)
            case .knockTap where front && near:
                let reach = sin(.pi * pose.tap)
                let raise = max(0, sin(.pi * min(1, pose.tap * 2)))
                return (CGPoint(x: joint.x + 5 + 32 * reach, y: groundY - 9 * raise), 0.5 * raise)
            case .pawShake where front && near:
                if pose.contact == .drinking {
                    let lift = pose.beat.dip
                    return (CGPoint(x: joint.x + 24*lift, y: groundY - 28*lift), 0.78*lift)
                }
                let env = sin(.pi * min(1, pose.shake * 1.15))
                let flick = sin(t * 42) * env
                return (CGPoint(x: joint.x + 9 + flick * 4, y: groundY - 20 * env + cos(t * 42) * 2 * env), 0.75 * env)
            default:
                let dx: CGFloat = front ? (near ? 3.5 : 0.5) : (near ? -1.5 : -4.5)
                return (CGPoint(x: joint.x + dx, y: groundY), 0)
            }
        }

        /// Q 版圆润小短腿 + 无接缝小面包爪
        func leg(_ joint: CGPoint, _ end: CGPoint, front isFront: Bool, fold: CGFloat = 0) -> (limb: CGPath, paw: CGPath) {
            let mid = CGPoint(x: (joint.x + end.x) / 2, y: (joint.y + end.y) / 2)
            let bend: CGFloat = (isFront ? 2.5 + 8 * fold : -6 - 7 * fold) * pTurn
            let control = CGPoint(x: mid.x + bend, y: mid.y)
            let w0 = (isFront ? 14.5 : 16.5) * limb, w1 = 10.2 * limb
            let path = taperedLimb(from: joint, control: control, to: CGPoint(x: end.x, y: end.y - 3.2),
                                   startWidth: w0, endWidth: w1)
            let pw = 13.0 * limb
            let paw = CGPath(ellipseIn: CGRect(x: end.x - pw * (0.50 - 0.10 * pTurn), y: end.y - 7.5,
                                               width: pw, height: 8.2), transform: nil)
            return (path, paw)
        }

        func fillLeg(_ l: (limb: CGPath, paw: CGPath), shade: CGFloat) {
            ctx.setFillColor(HexColor.mix(pal.legs, .black, shade).cgColor)
            ctx.addPath(l.limb); ctx.fillPath()
            let paws = pose.pawSnow > 0.01 ? HexColor.mix(pal.paws, .white, pose.pawSnow * 0.75) : pal.paws
            ctx.setFillColor(HexColor.mix(paws, .black, shade).cgColor)
            ctx.addPath(l.paw); ctx.fillPath()
        }

        func makeLeg(_ joint: CGPoint, top: CGPoint, offset: CGFloat, isFront: Bool, near: Bool,
                     depthLift: CGFloat = 0) -> (limb: CGPath, paw: CGPath) {
            let target = legEndAndFold(joint, offset: offset, front: isFront, near: near)
            let endX = joint.x + (target.end.x - joint.x) * pTurn
            return leg(top, CGPoint(x: endX, y: target.end.y - depthLift), front: isFront, fold: target.fold)
        }
        let nearFrontJoint = CGPoint(x: shoulder.x * pTurn + 9.5 * widthK * front, y: shoulder.y)
        let farFrontJoint = CGPoint(x: (shoulder.x - 4) * pTurn - 9.5 * widthK * front, y: shoulder.y)
        let nearHindJoint = CGPoint(x: hip.x * pTurn + 14.0 * widthK * front, y: hip.y)
        let farHindJoint = CGPoint(x: (hip.x + 4) * pTurn - 14.0 * widthK * front, y: hip.y)

        let farFront = makeLeg(farFrontJoint, top: CGPoint(x: farFrontJoint.x, y: farFrontJoint.y - 2 * pTurn),
                               offset: .pi, isFront: true, near: false)
        let farHind = makeLeg(farHindJoint, top: CGPoint(x: farHindJoint.x, y: farHindJoint.y - 2 * pTurn),
                              offset: 0, isFront: false, near: false, depthLift: 2.5 * front)
        fillLeg(farHind, shade: 0.16 * pTurn + 0.12 * front)
        strokeOuterOutline(in: ctx, [farHind.limb, farHind.paw], color: pal.outline, width: 1.4, alsoOutside: bodyParts)
        fillLeg(farFront, shade: 0.16 * pTurn)
        strokeOuterOutline(in: ctx, [farFront.limb, farFront.paw], color: pal.outline, width: 1.4, alsoOutside: bodyParts)

        // 流动 S 形小尾巴：走路翘起轻摆，跑步往后拉出柔和波浪，转身过正面时对称躲在身后
        let hunting = pose.pose == .stalk || pose.pose == .wiggle
        let shakeEnv = pose.pose == .bodyShake ? sin(.pi * pose.shake) : 0
        let sway = hunting ? sin(t * 18) * 6.5
            : sin(t * 3.0 + p * 0.45) * 5.5 + sin(t * 34 - 1.2) * 8.5 * shakeEnv
        let tailRoot = CGPoint(x: (-halfLen * 0.90 + wiggleX) * pTurn, y: -bodyH * 0.28 - wiggleUp)
        let tailUp: CGFloat = pose.pose == .air ? 0.45 : (hunting ? 0.25 : (pose.pose == .climb ? 0.1 : 1))
        let w1 = sin(p - 0.5) * 6.0
        let w2 = sin(p - 1.6) * 8.0
        let standTip = CGPoint(x: (-halfLen - 17) * pTurn + sway * (0.18 + 0.17 * pTurn),
                               y: -bodyH - (27 + 4 * front) * tailUp + sway * 0.3)
        let standC1 = CGPoint(x: tailRoot.x - 16 * pTurn, y: tailRoot.y + 4)
        let standC2 = CGPoint(x: standTip.x - 9 * pTurn + sway * pTurn, y: standTip.y + 14)
        let runTip = CGPoint(x: (-halfLen - 34) * pTurn, y: -bodyH * (0.72 + 0.55 * front) + w2)
        let runC1 = CGPoint(x: tailRoot.x - 13 * pTurn, y: tailRoot.y - 5 - w1 * 0.5)
        let runC2 = CGPoint(x: runTip.x + 15 * pTurn, y: runTip.y - w2 * 0.65)
        func lerpPt(_ a: CGPoint, _ b: CGPoint, _ k: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k)
        }
        var tailTip = lerpPt(standTip, runTip, rBlend)
        if pose.squat > 0 {
            tailTip.x -= 19 * pose.squat
            tailTip.y += (18 + sin(t * 4) * 3) * pose.squat
        }
        let tailC1 = lerpPt(standC1, runC1, rBlend), tailC2 = lerpPt(standC2, runC2, rBlend)
        let tail = CGMutablePath()
        tail.move(to: tailRoot)
        tail.addCurve(to: tailTip, control1: tailC1, control2: tailC2)
        let tailW = 9.0 * CGFloat(pet?.shape.tailWidth ?? 1)
        let tailShape = tail.copy(strokingWithWidth: tailW, lineCap: .round, lineJoin: .round, miterLimit: 10)
        ctx.setFillColor(pal.tail.cgColor)
        ctx.addPath(tailShape); ctx.fillPath()
        drawTailBands(in: ctx, tail: tailShape, from: tailRoot, tailC1, tailC2, to: tailTip, color: pal.tailBand)

        // 近侧两条腿：先画，身体盖住腿的上端，接缝融进身体
        if pose.pose == .kick {
            drawKickSwoosh(in: ctx, shoulder: shoulder, groundY: groundY, time: pose.kickTime,
                           angle: pose.kickAngle)
        }
        let nearHind = makeLeg(nearHindJoint, top: nearHindJoint, offset: .pi, isFront: false, near: true,
                               depthLift: 2.5 * front)
        let nearFront = makeLeg(nearFrontJoint, top: nearFrontJoint, offset: 0, isFront: true, near: true,
                                depthLift: 3.0 * front)
        fillLeg(nearHind, shade: 0.12 * front)
        fillLeg(nearFront, shade: 0)

        // 身体（三块合起来填色，花纹裁在里面）
        let body = CGMutablePath()
        for part in bodyParts { body.addPath(part) }
        ctx.setFillColor(pal.body.cgColor)
        ctx.addPath(body); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(body); ctx.clip()
        if let back = pal.back {
            // 双色：背上一大块，胸口和肚皮留白
            ctx.setFillColor(back.cgColor)
            let backW = halfLen * 2.0 * pTurn + torsoHalf * 2.1 * front
            let backMidX = -halfLen * 0.25 * pTurn
            ctx.fillEllipse(in: CGRect(x: backMidX - backW / 2, y: -bodyH * 1.6, width: backW, height: bodyH * 2.15))
        }
        if let calico = pal.calico {
            ctx.setFillColor(calico.cgColor)
            let calW = halfLen * 0.8 * pTurn + torsoHalf * 0.72 * front
            let calMidX = halfLen * 0.2 * pTurn
            ctx.fillEllipse(in: CGRect(x: calMidX - calW / 2, y: -bodyH * 1.3, width: calW, height: bodyH * 1.2))
        }
        if let belly = pal.belly {
            ctx.setFillColor(belly.cgColor)
            let belW = halfLen * 1.9 * pTurn + torsoHalf * 1.55 * front
            let belMidX = halfLen * 0.20 * pTurn
            ctx.fillEllipse(in: CGRect(x: belMidX - belW / 2, y: bodyH * 0.15, width: belW, height: bodyH * 1.4))
            // 胸口白围兜：和下巴的白连成一片，同键盘前正脸猫的奶白胸口
            let bibW = chestW * 0.78
            let bibMidX = (chestRect.midX + chestW * 0.30) * pTurn
            ctx.fillEllipse(in: CGRect(x: bibMidX - bibW / 2, y: -bodyH * 0.70, width: bibW, height: bodyH * 1.9))
        }
        if let stripe = pal.stripe {
            ctx.setStrokeColor(stripe.cgColor)
            ctx.setLineWidth(3)
            ctx.setLineCap(.round)
            for i in 0..<4 {
                let sideX = -halfLen * 0.55 + CGFloat(i) * halfLen * 0.36
                let frontX = (-0.60 + CGFloat(i) * 0.40) * torsoHalf
                let x = sideX * pTurn + frontX * front
                ctx.move(to: CGPoint(x: x - 2 * pTurn, y: -bodyH - 1))
                ctx.addQuadCurve(to: CGPoint(x: x + 3 * pTurn, y: -bodyH * 0.15),
                                 control: CGPoint(x: x + 4 * pTurn, y: -bodyH * 0.7))
            }
            ctx.strokePath()
        }
        if pet?.shape.wavyCoat == true {
            ctx.setStrokeColor(pal.outline.withAlphaComponent(0.3).cgColor)
            ctx.setLineWidth(1.1)
            for (x, y) in [(-0.5, -0.3), (-0.1, 0.1), (0.3, -0.4), (0.45, 0.25), (-0.4, 0.35)] as [(CGFloat, CGFloat)] {
                let c = CGPoint(x: x * torsoHalf, y: y * bodyH)
                ctx.move(to: CGPoint(x: c.x - 5, y: c.y))
                ctx.addQuadCurve(to: c, control: CGPoint(x: c.x - 2.5, y: c.y - 2.6))
                ctx.addQuadCurve(to: CGPoint(x: c.x + 5, y: c.y), control: CGPoint(x: c.x + 2.5, y: c.y + 2.6))
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
        // 只描身体 + 近侧腿合起来的外轮廓：腿和身体之间没有接缝线
        strokeOuterOutline(in: ctx, bodyParts + [tailShape, nearHind.limb, nearHind.paw, nearFront.limb, nearFront.paw],
                           color: pal.outline, width: 1.5)
        // 爪子上的两道趾缝
        ctx.setStrokeColor(pal.outline.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(0.9)
        for l in [nearHind, nearFront] {
            let r = l.paw.boundingBox
            for dx: CGFloat in [0.38 + 0.02 * front, 0.62 - 0.02 * front] {
                ctx.move(to: CGPoint(x: r.minX + r.width * dx + 1 * pTurn, y: r.maxY - 0.5))
                ctx.addLine(to: CGPoint(x: r.minX + r.width * dx + 1 * pTurn, y: r.maxY - 3.5))
            }
        }
        ctx.strokePath()
        if pose.injuries.contains(.limp) { drawLegBandage(on: nearFront, outline: pal.outline, in: ctx) }

        // 头：Q 版 3/4 大头，转身时头领着身子先转过正面
        let nod = (pose.pose == .walk ? -sin(p * 2) * 1.1 * mBlend : 0) + rBlend * (-sin(2 * .pi * u) * 1.8)
        let baseHeadCenter: CGPoint
        if hunting || pose.pose == .climb {
            baseHeadCenter = CGPoint(x: halfLen * 0.72 + 12, y: -bodyH - 8)
        } else {
            let baseHead = CGPoint(x: halfLen * 0.68 + 8, y: -bodyH - 16 + nod)
            let runHead = CGPoint(x: halfLen * 0.74 + 10, y: -bodyH - 13 - arch * 0.25 + nod)
            baseHeadCenter = lerpPt(baseHead, runHead, rBlend)
        }
        let headCenter = CGPoint(x: baseHeadCenter.x * pTurn, y: baseHeadCenter.y - 1.5 * front)
        let r = walkerHeadRadius()
        let chinY = headCenter.y + walkerChinDrop(r: r) + (pose.pose == .crouch ? 2.0 : 0)
        let frontY = min(chestRect.maxY - 9.0, chinY + 3.5)
        let ny = max(-0.92, min(0.92, (frontY - chestRect.midY) / (chestRect.height * 0.5)))
        let frontX = chestRect.midX + (chestRect.width * 0.5) * sqrt(1 - ny * ny) - 0.5 * pTurn
        let backY = frontY - (frontY - max(chestRect.minY + 2.5, frontY - 12.5)) * pTurn
        let neckBack = CGPoint(x: chestRect.minX - 0.5 * pTurn, y: backY)
        let neckFront = CGPoint(x: frontX, y: frontY)
        let neckControl = CGPoint(x: neckBack.x * (0.5 - 0.08 * pTurn) + neckFront.x * (0.5 + 0.08 * pTurn),
                                  y: neckFront.y + 4.5 + 2.5 * front)
        let flutter = sin(t * (5 + rBlend * 8)) * (2 + rBlend * 4)
        let tailXOffset = (-12 - rBlend * 14) * pTurn
        let tailCtrlXOffset = (-6 - rBlend * 5) * pTurn
        let tailAnchorX = neckBack.x * pTurn
        let scarfTailEnd = CGPoint(x: tailAnchorX + tailXOffset, y: neckBack.y + 14 - rBlend * 7 + flutter)
        let scarfTailControl = CGPoint(x: tailAnchorX + tailCtrlXOffset, y: neckBack.y + 9)
        drawWalkerNeckAccessory(in: ctx, back: neckBack, front: neckFront, control: neckControl,
                                bellT: 0.50 + 0.34 * pTurn, tailT: 0.50 - 0.28 * pTurn,
                                tailEnd: scarfTailEnd, tailControl: scarfTailControl,
                                pose: pose, rBlend: rBlend, mBlend: mBlend,
                                bellAngleBias: pose.pose == .climb ? 0.55 : 0)
        let bodyCTM = ctx.ctm
        let isStanding = pose.pose == .stand
        let danceBob = isStanding ? (pose.musicBeat.map { abs(sin($0)) * 2.2 } ?? 0) : 0
        let danceTilt = isStanding ? (pose.musicBeat.map { sin($0) * 0.13 } ?? 0) : 0
        let petTilt = isStanding && pose.petting > 0.05 ? sin(pose.time * 7) * 0.08 * pose.petting : 0
        ctx.saveGState()
        ctx.translateBy(x: headCenter.x, y: headCenter.y - danceBob)
        let headCounter = (rBlend > 0.05 || hunting || pose.skidding) ? -tilt * 0.72 * pTurn : 0
        ctx.rotate(by: headCounter + sin(t * 34 + 0.7) * 0.28 * shakeEnv + danceTilt + petTilt)
        drawWalkerHead(in: ctx, center: .zero, pose: pose, pal: pal, lookDown: pose.pose == .crouch,
                       earPin: earPin,
                       squint: pose.skidding || (pose.pose == .kick && kickFocused(pose.kickTime)) || pose.petting > 0.1,
                       yaw: headYaw,
                       fuse: bodyParts, fuseCTM: bodyCTM)
        ctx.restoreGState()
        if shakeEnv > 0.05 {
            drawShakeLines(in: ctx, head: headCenter, body: CGSize(width: halfLen, height: bodyH), env: shakeEnv,
                           color: pal.outline)
        }
        if pose.pose == .kick {
            drawKickImpact(in: ctx, shoulder: shoulder, groundY: groundY, time: pose.kickTime,
                           angle: pose.kickAngle)
        }
        ctx.restoreGState()
    }

    /// 奔跑烟尘、速度微风线与急刹滑行小烟团
    private static func drawRunEffects(in ctx: CGContext, feet: CGPoint, centerY: CGFloat, u: CGFloat,
                                       runBlend: CGFloat, skidding: Bool, landProgress: CGFloat, isClimb: Bool) {
        guard !isClimb else { return }
        ctx.saveGState()
        if runBlend > 0.35 {
            let alpha = min(1, (runBlend - 0.35) / 0.65)
            for i in 0..<3 {
                let local = (u + CGFloat(i) * 0.33).truncatingRemainder(dividingBy: 1)
                let a = sin(local * .pi) * 0.55 * alpha
                guard a > 0.03 else { continue }
                let x = feet.x - 26 - local * 28
                let y = feet.y - 4 - local * 10 - CGFloat(i % 2) * 3
                let r = 3.2 + local * 3.8
                ctx.setFillColor(NSColor(calibratedWhite: 0.99, alpha: a).cgColor)
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r * 0.85, width: r * 2, height: r * 1.7))
                ctx.setStrokeColor(rgb(0xB8C0CE, a * 0.45).cgColor)
                ctx.setLineWidth(0.9)
                ctx.strokeEllipse(in: CGRect(x: x - r, y: y - r * 0.85, width: r * 2, height: r * 1.7))
            }
            if runBlend > 0.60 {
                let wAlpha = min(1, (runBlend - 0.60) / 0.40) * 0.42
                ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: wAlpha).cgColor)
                ctx.setLineWidth(1.6)
                ctx.setLineCap(.round)
                for (dy, len, phaseOff) in [(-34.0, 22.0, 0.0), (-14.0, 17.0, 0.4)] as [(CGFloat, CGFloat, CGFloat)] {
                    let s = (u + phaseOff).truncatingRemainder(dividingBy: 1)
                    let x0 = feet.x - 42 - s * 16
                    let y0 = centerY + dy
                    ctx.move(to: CGPoint(x: x0, y: y0))
                    ctx.addLine(to: CGPoint(x: x0 - len, y: y0))
                }
                ctx.strokePath()
            }
        }
        if skidding && landProgress > 0.02 {
            let fade = sin(.pi * min(1, landProgress))
            for i in 0..<4 {
                let fi = CGFloat(i)
                let x = feet.x + 20 + fi * 6 + landProgress * (8 + fi * 3)
                let y = feet.y - 3 - fi * 3.5 - landProgress * 6
                let r = (3.5 + fi * 0.8) * (0.7 + landProgress * 0.7)
                ctx.setFillColor(NSColor(calibratedWhite: 0.99, alpha: 0.65 * fade).cgColor)
                ctx.fillEllipse(in: CGRect(x: x - r, y: y - r * 0.85, width: r * 2, height: r * 1.7))
                ctx.setStrokeColor(rgb(0xB8C0CE, 0.35 * fade).cgColor)
                ctx.setLineWidth(0.9)
                ctx.strokeEllipse(in: CGRect(x: x - r, y: y - r * 0.85, width: r * 2, height: r * 1.7))
            }
        }
        ctx.restoreGState()
    }

    /// 甩身子的漫画速度线：头两侧、背上几道短弧，表示甩得很快
    /// - Parameter body: 半身长 × 身体半高（身体坐标）
    private static func drawShakeLines(in ctx: CGContext, head: CGPoint, body: CGSize, env: CGFloat, color: NSColor) {
        ctx.saveGState()
        ctx.setStrokeColor(color.withAlphaComponent(0.6 * env).cgColor)
        ctx.setLineWidth(1.6)
        ctx.setLineCap(.round)
        func arc(_ center: CGPoint, _ radius: CGFloat, _ angles: ClosedRange<CGFloat>) {
            ctx.addArc(center: center, radius: radius, startAngle: angles.lowerBound, endAngle: angles.upperBound,
                       clockwise: false)
            ctx.strokePath()
        }
        arc(head, 36, -0.5...0.2)                 // 头前面
        arc(head, 43, -0.4...0.1)
        arc(head, 38, (.pi + 0.45)...(.pi + 0.95))  // 头后上方
        arc(CGPoint(x: -body.width * 0.3, y: 0), body.height + 11, (-.pi * 0.74)...(-.pi * 0.54))   // 背上
        ctx.restoreGState()
    }

    private static func walkerHeadRadius() -> CGFloat {
        let hs = CGFloat(pet?.shape.headSize ?? 1)
        return 30.5 * hs * CGFloat(pet?.shape.headWidth ?? 1).squareRoot()
    }

    // 头形对齐键盘前的正脸猫：宽扁的大饼脸，两颊在眼睛下方最宽（单位 r）
    private static let walkerHeadHalfWidth: CGFloat = 1.13
    private static let walkerHeadHalfHeight: CGFloat = 0.80
    /// 正脸猫头上的坐标（半脸宽 42.5）换算到漫游猫的 r
    private static let deskToWalkerHead: CGFloat = walkerHeadHalfWidth / 42.5

    /// 宽扁圆头（侧脸的德文楔形头另画）
    private static func walkerSkullPath(r: CGFloat) -> CGPath {
        let w = r * walkerHeadHalfWidth, top = -r * walkerHeadHalfHeight, chin = r * walkerHeadHalfHeight
        let cheekY = r * 0.10
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: top))
        p.addCurve(to: CGPoint(x: w, y: cheekY), control1: CGPoint(x: r * 0.66, y: top), control2: CGPoint(x: w, y: -r * 0.46))
        p.addCurve(to: CGPoint(x: 0, y: chin), control1: CGPoint(x: w, y: r * 0.52), control2: CGPoint(x: r * 0.60, y: chin))
        p.addCurve(to: CGPoint(x: -w, y: cheekY), control1: CGPoint(x: -r * 0.60, y: chin), control2: CGPoint(x: -w, y: r * 0.52))
        p.addCurve(to: CGPoint(x: 0, y: top), control1: CGPoint(x: -w, y: -r * 0.46), control2: CGPoint(x: -r * 0.66, y: top))
        p.closeSubpath()
        return p
    }

    /// 头心到下巴的距离：项圈 / 围巾贴着下巴画
    private static func walkerChinDrop(r: CGFloat) -> CGFloat {
        r * (pet?.shape.headShape == .wedge ? 0.94 : walkerHeadHalfHeight)
    }

    /// 白嘴套：用正脸猫同一块白斑（额头一道细白线往下张开到嘴和下巴），3/4 侧脸时远侧压窄
    private static func walkerMuzzlePath(r: CGFloat, faceX: CGFloat = 0, yaw: CGFloat = 0) -> CGPath {
        let k = r * deskToWalkerHead
        let p = CGMutablePath()
        for (i, pt) in (pet?.whiteFace == true ? whiteFaceMask : cuteMuzzle).enumerated() {
            let squeeze = pt.x * yaw > 0 ? 1 - 0.25 * abs(yaw) : 1
            let q = CGPoint(x: faceX + pt.x * k * squeeze, y: pt.y * k)
            if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
        }
        p.closeSubpath()
        return p
    }

    /// 长毛猫两颊的蓬毛（同正脸猫的 drawCheekFluff）：填身体色，并进头的外轮廓一起描边。
    /// 楔形头脸颊往下收得急，蓬毛贴不住，不加
    private static func walkerCheekFluff(r: CGFloat) -> [CGPath] {
        guard pet?.shape.fluffy == true, pet?.shape.headShape != .wedge else { return [] }
        let k = r * deskToWalkerHead, w = r * walkerHeadHalfWidth, cheekY = r * 0.10
        let edge = [CGPoint(x: -3, y: -9), CGPoint(x: 6, y: -3), CGPoint(x: 1, y: 1), CGPoint(x: 8, y: 6),
                    CGPoint(x: 1, y: 9), CGPoint(x: 5, y: 15), CGPoint(x: -5, y: 16), CGPoint(x: -9, y: 4)]
        return [-1, 1].map { (side: CGFloat) -> CGPath in
            let p = CGMutablePath()
            p.addLines(between: edge.map { CGPoint(x: side * (w + $0.x * k), y: cheekY + $0.y * k) })
            p.closeSubpath()
            return p
        }
    }

    /// 漫游小猫脖子上的项圈 / 围巾：在身体坐标系下绕过脖子与上胸，画在头之前让圆脸自然压住上沿，铃铛垂在胸前
    private static func drawWalkerNeckAccessory(in ctx: CGContext, back: CGPoint, front: CGPoint, control: CGPoint,
                                                bellT: CGFloat, tailT: CGFloat = 0.22,
                                                tailEnd: CGPoint, tailControl: CGPoint,
                                                pose: WalkerPose, rBlend: CGFloat, mBlend: CGFloat,
                                                bellAngleBias: CGFloat = 0) {
        let accessory = walkerLook.accessory
        guard accessory == .bell || accessory == .scarf else { return }
        let scale = max(0.84, min(1.06, CGFloat(pet?.shape.headSize ?? 1)))

        func quadPt(_ t: CGFloat) -> CGPoint {
            let u = 1 - t
            return CGPoint(x: u * u * back.x + 2 * u * t * control.x + t * t * front.x,
                           y: u * u * back.y + 2 * u * t * control.y + t * t * front.y)
        }

        ctx.saveGState()
        ctx.setLineCap(.round)

        if accessory == .scarf {
            let tailStart = quadPt(tailT)
            ctx.setStrokeColor(rgb(0xA83232).cgColor)
            ctx.setLineWidth(7.4 * scale)
            ctx.move(to: tailStart)
            ctx.addQuadCurve(to: tailEnd, control: tailControl)
            ctx.strokePath()

            ctx.setStrokeColor(rgb(0xD94848).cgColor)
            ctx.setLineWidth(6.2 * scale)
            ctx.move(to: tailStart)
            ctx.addQuadCurve(to: tailEnd, control: tailControl)
            ctx.strokePath()

            let dx = tailEnd.x - tailControl.x
            let dy = tailEnd.y - tailControl.y
            let len = max(0.001, hypot(dx, dy))
            let tx = dx / len, ty = dy / len
            let nx = -ty * 2.4 * scale, ny = tx * 2.4 * scale
            ctx.setStrokeColor(rgb(0xF6EBDD).cgColor)
            ctx.setLineWidth(1.9 * scale)
            ctx.setLineCap(.butt)
            for backOff: CGFloat in [2.5 * scale, 6.0 * scale] {
                let c = CGPoint(x: tailEnd.x - tx * backOff, y: tailEnd.y - ty * backOff)
                ctx.move(to: CGPoint(x: c.x - nx, y: c.y - ny))
                ctx.addLine(to: CGPoint(x: c.x + nx, y: c.y + ny))
            }
            ctx.strokePath()
            ctx.setLineCap(.round)

            ctx.setStrokeColor(rgb(0xA83232).cgColor)
            ctx.setLineWidth(7.2 * scale)
            ctx.move(to: back)
            ctx.addQuadCurve(to: front, control: control)
            ctx.strokePath()

            ctx.setStrokeColor(rgb(0xD94848).cgColor)
            ctx.setLineWidth(5.8 * scale)
            ctx.move(to: back)
            ctx.addQuadCurve(to: front, control: control)
            ctx.strokePath()
        } else {
            ctx.setStrokeColor(rgb(0x8E2333).cgColor)
            ctx.setLineWidth(4.4 * scale)
            ctx.move(to: back)
            ctx.addQuadCurve(to: front, control: control)
            ctx.strokePath()

            ctx.setStrokeColor(rgb(0xC0394B).cgColor)
            ctx.setLineWidth(3.2 * scale)
            ctx.move(to: back)
            ctx.addQuadCurve(to: front, control: control)
            ctx.strokePath()

            let anchor = quadPt(bellT)
            let pivot = CGPoint(x: anchor.x, y: anchor.y + 1.2 * scale)
            let walkSwing = sin(pose.phase * 2 - 0.5) * 0.12 * mBlend * (1 - rBlend)
            let runSwing = (-0.26 + sin(pose.phase - 0.4) * 0.16) * rBlend
            let skidSwing: CGFloat = pose.skidding ? 0.24 : 0
            let shakeSwing: CGFloat = pose.pose == .bodyShake ? sin(pose.time * 34) * 0.32 * sin(.pi * pose.shake) : 0
            let swing = max(-0.75, min(0.75, walkSwing + runSwing + skidSwing + shakeSwing + bellAngleBias))

            ctx.translateBy(x: pivot.x, y: pivot.y)
            ctx.rotate(by: swing)

            ctx.setStrokeColor(rgb(0xB7811A).cgColor)
            ctx.setLineWidth(0.9 * scale)
            ctx.strokeEllipse(in: CGRect(x: -1.1 * scale, y: -0.7 * scale, width: 2.2 * scale, height: 2.2 * scale))

            let br = 3.3 * scale
            let bell = CGRect(x: -br, y: 1.0 * scale, width: br * 2, height: br * 2)
            let colors = [rgb(0xFFE89A).cgColor, rgb(0xF2B630).cgColor, rgb(0xB7811A).cgColor] as CFArray
            ctx.saveGState()
            ctx.addEllipse(in: bell)
            ctx.clip()
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.55, 1]) {
                ctx.drawRadialGradient(grad,
                                       startCenter: CGPoint(x: -0.35 * br, y: 1.0 * scale + 0.65 * br),
                                       startRadius: 0.3 * scale,
                                       endCenter: CGPoint(x: 0, y: 1.0 * scale + br),
                                       endRadius: br + 0.8 * scale,
                                       options: [])
            }
            ctx.restoreGState()

            ctx.setStrokeColor(rgb(0x8E6312).cgColor)
            ctx.setLineWidth(0.75 * scale)
            ctx.strokeEllipse(in: bell)

            let slitY = 1.0 * scale + br * 1.28
            ctx.setStrokeColor(rgb(0x6E4A0C).cgColor)
            ctx.setLineWidth(0.95 * scale)
            ctx.move(to: CGPoint(x: -1.65 * scale, y: slitY))
            ctx.addLine(to: CGPoint(x: 1.65 * scale, y: slitY))
            ctx.strokePath()
            ctx.setFillColor(rgb(0x6E4A0C).cgColor)
            ctx.fillEllipse(in: CGRect(x: -0.75 * scale, y: slitY - 0.1 * scale, width: 1.5 * scale, height: 1.5 * scale))
        }
        ctx.restoreGState()
    }

    /// 3/4 视角 Q 版大头：圆润饱满无凸出嘴筒，看得见两只大眼睛、粉鼻子、ω 嘴与两只耳朵
    /// - Parameters:
    ///   - fuse: 头要和哪些身体部件融为一体（在 fuseCTM 那个坐标系下）：头的轮廓线不画在它们上面
    private static func drawWalkerHead(in ctx: CGContext, center: CGPoint, pose: WalkerPose, pal: WalkerPalette, lookDown: Bool,
                                       earPin: CGFloat = 0, squint: Bool = false, yaw: CGFloat = 1,
                                       chewOpen: CGFloat = 0,
                                       fuse: [CGPath] = [], fuseCTM: CGAffineTransform = .identity) {
        let s = max(-1, min(1, yaw))
        let a = abs(s)
        let r = walkerHeadRadius()
        let faceX = r * 0.28 * s
        let earSize = CGFloat(pet?.shape.earSize ?? 1)
        let flare = CGFloat(pet?.shape.earFlare ?? 0)
        let earStyle = pet?.shape.earStyle ?? .pointed
        let folded = earStyle == .folded
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: lookDown ? 0.22 : 0)
        var toLocal = fuseCTM.concatenating(ctx.ctm.inverted())
        let fuseLocal = fuse.compactMap { $0.copy(using: &toLocal) }

        /// 连续 2.5D 耳朵：从正脸对称双耳平滑过渡到 3/4 近大远小双耳
        func ear(side: CGFloat) -> CGPath {
            let tFar = max(0, side * s)
            let tNear = max(0, -side * s)
            let frontWeight = 1 - a
            let frontLen = r * 0.85 * earSize * (folded ? 0.45 : (earStyle == .round ? 0.78 : 1))
            let sideLen = r * 0.88 * earSize * (folded ? 0.48 : (earStyle == .round ? 0.78 : 1))
            let len = frontLen * frontWeight + sideLen * a

            let frontAng = side * (0.40 + flare * 0.80) + (folded ? side * 0.75 : 0)
            let farAng = side * (0.28 + flare * 0.55) - s * earPin * 0.85 + (folded ? side * 0.55 : 0)
            let nearAng = side * (0.28 + flare * 0.65) - s * earPin * 0.95 + (folded ? side * 0.55 : 0)
            let ang = frontAng * frontWeight + farAng * tFar + nearAng * tNear

            let swFar = earSize.squareRoot() * 0.86
            let swNear = earSize.squareRoot()
            let fb1 = CGPoint(x: side * r * 0.82, y: -r * 0.38)
            let fb2 = CGPoint(x: side * r * 0.20, y: -r * 0.79)
            let farB2 = CGPoint(x: side * r * 0.08, y: -r * 0.72)
            let farB1 = CGPoint(x: farB2.x + side * r * 0.62 * swFar, y: -r * 0.54)
            let nearB1 = CGPoint(x: side * r * 0.80, y: -r * 0.42)
            let nearB2 = CGPoint(x: nearB1.x - side * r * 0.66 * swNear, y: -r * 0.77)

            let b1 = CGPoint(x: fb1.x * frontWeight + farB1.x * tFar + nearB1.x * tNear,
                             y: fb1.y * frontWeight + farB1.y * tFar + nearB1.y * tNear)
            let b2 = CGPoint(x: fb2.x * frontWeight + farB2.x * tFar + nearB2.x * tNear,
                             y: fb2.y * frontWeight + farB2.y * tFar + nearB2.y * tNear)
            let mid = CGPoint(x: (b1.x + b2.x) / 2, y: (b1.y + b2.y) / 2)
            let tip = CGPoint(x: mid.x + sin(ang) * len, y: mid.y - cos(ang) * len)
            let path = CGMutablePath()
            path.move(to: b1)
            let roundness: CGFloat = earStyle == .round ? 5 : 2
            path.addQuadCurve(to: tip, control: CGPoint(x: (b1.x + tip.x) / 2 + roundness * side,
                                                        y: (b1.y + tip.y) / 2))
            path.addQuadCurve(to: b2, control: CGPoint(x: (b2.x + tip.x) / 2 - (roundness + 1) * side,
                                                        y: (b2.y + tip.y) / 2))
            path.closeSubpath()
            let shade = 0.14 * tFar
            let color = shade > 0.005 ? HexColor.mix(pal.ears, .black, shade) : pal.ears
            ctx.setFillColor(color.cgColor)
            ctx.addPath(path); ctx.fillPath()
            if let inner = pal.earInner, !folded {
                let i1 = CGPoint(x: b1.x + (tip.x - b1.x) * 0.22 - 2 * side, y: b1.y + (tip.y - b1.y) * 0.22)
                let i2 = CGPoint(x: b2.x + (tip.x - b2.x) * 0.22 + 2 * side, y: b2.y + (tip.y - b2.y) * 0.22)
                let it = CGPoint(x: mid.x + (tip.x - mid.x) * 0.78, y: mid.y + (tip.y - mid.y) * 0.78)
                let innerShade = 0.10 * tFar
                ctx.setFillColor((innerShade > 0.005 ? HexColor.mix(inner, .black, innerShade) : inner).cgColor)
                ctx.move(to: i1); ctx.addLine(to: it); ctx.addLine(to: i2); ctx.closePath(); ctx.fillPath()
            }
            return path
        }
        let farEar = ear(side: s >= 0 ? 1 : -1)
        let nearEar = ear(side: s >= 0 ? -1 : 1)

        // 脑袋：圆润饱满微扁椭圆（德文微楔形下巴），去掉突兀侧脸嘴筒
        let skull: CGPath
        if pet?.shape.headShape == .wedge {
            let p = CGMutablePath()
            let rightX = r * (1.05 + 0.01 * s)
            let leftX = -r * (1.05 - 0.01 * s)
            p.move(to: CGPoint(x: 0, y: -r * 0.90))
            p.addCurve(to: CGPoint(x: rightX, y: -r * 0.08),
                       control1: CGPoint(x: r * 0.62, y: -r * 0.90), control2: CGPoint(x: rightX, y: -r * 0.56))
            p.addCurve(to: CGPoint(x: faceX * 0.25, y: r * 0.94),
                       control1: CGPoint(x: rightX - r * 0.01, y: r * 0.45),
                       control2: CGPoint(x: r * (0.54 + 0.02 * s), y: r * 0.94))
            p.addCurve(to: CGPoint(x: leftX, y: -r * 0.08),
                       control1: CGPoint(x: -r * (0.54 - 0.02 * s), y: r * 0.94),
                       control2: CGPoint(x: leftX, y: r * 0.45))
            p.addCurve(to: CGPoint(x: 0, y: -r * 0.90),
                       control1: CGPoint(x: leftX, y: -r * 0.56), control2: CGPoint(x: -r * 0.62, y: -r * 0.90))
            p.closeSubpath()
            skull = p
        } else {
            skull = walkerSkullPath(r: r)
        }
        // 打架落下的包、肿脸颊：和脑袋一起填色、一起裁剪、一起描外轮廓
        let lobes = injuryLobes(rad: r, faceX: faceX, injuries: pose.injuries)
        let headShape = [skull] + lobes
        ctx.setFillColor(pal.body.cgColor)
        headShape.forEach { ctx.addPath($0) }; ctx.fillPath()
        ctx.saveGState()
        headShape.forEach { ctx.addPath($0) }; ctx.clip()
        if let back = pal.back {
            ctx.setFillColor(back.cgColor)
            ctx.fill(CGRect(x: -r * 1.2, y: -r * 1.2, width: r * 2.4, height: r * 2.4))
            ctx.setFillColor(pal.body.cgColor)
            if pet?.whiteFace == true {
                let m = CGMutablePath()
                m.move(to: CGPoint(x: faceX, y: -r * 0.92))
                m.addLine(to: CGPoint(x: faceX + r * 0.14, y: -r * 0.30))
                m.addQuadCurve(to: CGPoint(x: r * 1.15, y: r * 0.46),
                               control: CGPoint(x: faceX + r * (0.55 - 0.03 * s), y: -r * 0.04))
                m.addLine(to: CGPoint(x: r * 1.15, y: r * 1.15)); m.addLine(to: CGPoint(x: -r * 1.15, y: r * 1.15))
                m.addLine(to: CGPoint(x: -r * 1.15, y: r * 0.46))
                m.addQuadCurve(to: CGPoint(x: faceX - r * 0.14, y: -r * 0.30),
                               control: CGPoint(x: faceX - r * (0.55 + 0.03 * s), y: -r * 0.04))
                m.closeSubpath()
                ctx.addPath(m); ctx.fillPath()
            } else {
                ctx.fillEllipse(in: CGRect(x: faceX - r * 0.56, y: r * 0.04, width: r * 1.12, height: r * 0.88))
                ctx.fill(CGRect(x: faceX - r * 0.07, y: -r * 0.88, width: r * 0.14, height: r * 1.0))
            }
        }
        if let calico = pal.calico {
            ctx.setFillColor(calico.cgColor)
            ctx.fillEllipse(in: CGRect(x: -r * 0.62 * s - r * 0.525, y: -r * 1.1, width: r * 1.05, height: r * 1.1))
        }
        if let mask = pal.mask {
            let cols = [mask.cgColor, mask.withAlphaComponent(0.78).cgColor, mask.withAlphaComponent(0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 0.44, 1]) {
                let c = CGPoint(x: faceX, y: r * 0.10)
                ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: r * 0.96, options: [])
            }
        }
        if let stripe = pal.stripe, pal.back == nil {
            ctx.setStrokeColor(stripe.cgColor); ctx.setLineWidth(2.2); ctx.setLineCap(.round)
            for dx in [-0.26, 0, 0.26] as [CGFloat] {
                let x = faceX + dx * r
                ctx.move(to: CGPoint(x: x, y: -r * 0.90)); ctx.addLine(to: CGPoint(x: x - dx * 0.12 * r, y: -r * 0.56))
            }
            ctx.strokePath()
            if a > 0.15 {
                ctx.setStrokeColor(stripe.withAlphaComponent(a).cgColor)
                let cheekSign: CGFloat = s >= 0 ? -1 : 1
                for dy in [0.10, 0.24] as [CGFloat] {
                    ctx.move(to: CGPoint(x: cheekSign * r * 0.86, y: r * dy))
                    ctx.addLine(to: CGPoint(x: cheekSign * r * 0.52, y: r * (dy + 0.04)))
                }
                ctx.strokePath()
            }
        }
        if let belly = pal.belly {
            ctx.setFillColor(belly.cgColor)
            ctx.addPath(walkerMuzzlePath(r: r, faceX: faceX, yaw: s)); ctx.fillPath()
        }
        drawInjuryTints(in: ctx, rad: r, faceX: faceX, injuries: pose.injuries)
        ctx.restoreGState()
        let fluff = walkerCheekFluff(r: r)
        ctx.setFillColor(pal.body.cgColor)
        for tuft in fluff { ctx.addPath(tuft); ctx.fillPath() }
        strokeOuterOutline(in: ctx, headShape + [nearEar] + fluff, color: pal.outline, width: 1.45, alsoOutside: fuseLocal)
        strokeOuterOutline(in: ctx, [farEar], color: pal.outline, width: 1.35,
                           alsoOutside: headShape + [nearEar] + fuseLocal)

        // 两只眼睛：大小、间距、瞳孔和高光按键盘前正脸猫的比例；在正脸对称和 3/4 微透视之间连续插值，
        // 支持鸳鸯眼、眨眼、急刹眯眼 ^ ^。eyeScale 超过 1.3 两眼会叠在一起
        let es = min(CGFloat(pet?.shape.eyeScale ?? 1), 1.3)
        let f = r / 20
        let eyes: [(c: CGPoint, rx: CGFloat, ry: CGFloat, near: Bool)] = [
            (CGPoint(x: faceX - r * (0.40 + 0.03 * s), y: -r * (0.01 - 0.005 * s)),
             r * (0.300 + 0.025 * s) * es, r * (0.300 + 0.008 * s) * es, s >= 0),
            (CGPoint(x: faceX + r * (0.40 - 0.03 * s), y: -r * (0.01 + 0.005 * s)),
             r * (0.300 - 0.025 * s) * es, r * (0.300 - 0.008 * s) * es, s < 0)
        ]
        let closedEye = pose.blink || pose.pose == .land || (pose.pose == .curl && (pose.asleep || pose.curl > 0.35))
        let dilated = pose.hunting || pose.pose == .stalk || pose.pose == .wiggle
        // 熊猫眼：脸朝的那一侧眼睛，淤青垫在眼睛下面
        let bruised = pose.injuries.contains(.blackEye) ? eyes[s >= 0 ? 1 : 0] : nil
        let bruisedEye = bruised.map { EyeShape(center: $0.c, radiusX: $0.rx, radiusY: $0.ry) }
        if let bruisedEye { drawBruise(around: bruisedEye, clip: headShape, in: ctx) }
        for e in eyes {
            if squint {
                ctx.setStrokeColor((pal.cute && !hasMinimalFace ? HexColor.mix(pal.body, .black, 0.65) : pal.eye).cgColor)
                ctx.setLineWidth(1.8); ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: e.c.x - e.rx * 0.85, y: e.c.y + e.ry * 0.2))
                ctx.addQuadCurve(to: CGPoint(x: e.c.x + e.rx * 0.85, y: e.c.y + e.ry * 0.2),
                                 control: CGPoint(x: e.c.x, y: e.c.y - e.ry * 0.85))
                ctx.strokePath()
                continue
            }
            if closedEye {
                ctx.setStrokeColor((pal.cute && !hasMinimalFace ? HexColor.mix(pal.body, .black, 0.6) : pal.eye).cgColor)
                ctx.setLineWidth(1.6); ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: e.c.x - e.rx * 0.88, y: e.c.y + 1))
                ctx.addQuadCurve(to: CGPoint(x: e.c.x + e.rx * 0.88, y: e.c.y + 1),
                                 control: CGPoint(x: e.c.x, y: e.c.y + e.ry * 0.55))
                ctx.strokePath()
                continue
            }
            let eyeColor = (e.near ? pet?.secondEyeColor : nil) ?? pal.eye
            ctx.setFillColor(eyeColor.cgColor)
            ctx.fillEllipse(in: CGRect(x: e.c.x - e.rx, y: e.c.y - e.ry, width: e.rx * 2, height: e.ry * 2))
            ctx.setFillColor(catBlack.cgColor)
            if hasMinimalFace {
                let diameter = e.rx * (dilated ? 0.72 : 0.38)
                let px = e.c.x + e.rx * 0.14 * s
                ctx.fillEllipse(in: CGRect(x: px - diameter / 2, y: e.c.y - diameter / 2,
                                           width: diameter, height: diameter))
                continue
            }
            let pw = dilated ? e.rx * 1.32 : (pal.cute ? e.rx * 0.84 : e.rx * 0.42)
            let ph = dilated ? e.ry * 1.48 : (pal.cute ? e.ry * 1.07 : e.ry * 1.25)
            let px = e.c.x + e.rx * 0.14 * s
            ctx.fillEllipse(in: CGRect(x: px - pw * 0.5, y: e.c.y - ph * 0.5, width: pw, height: ph))
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.95).cgColor)
            ctx.fillEllipse(in: CGRect(x: px - e.rx * 0.44, y: e.c.y - e.ry * 0.52, width: e.rx * 0.41, height: e.rx * 0.41))
            if pal.cute || dilated {
                ctx.fillEllipse(in: CGRect(x: px + e.rx * 0.13, y: e.c.y + e.ry * 0.18, width: e.rx * 0.19, height: e.rx * 0.19))
            }
        }
        if let bruisedEye, !squint, !closedEye {
            drawSwollenLid(over: bruisedEye, fur: pal.body, outline: pal.outline, in: ctx)
        }
        // 小粉鼻 + ω 微笑嘴 + 双颊腮红 + 左右胡须
        let nose = CGPoint(x: faceX, y: r * 0.23)
        ctx.setFillColor((pet?.noseColor ?? rgb(pal.cute || pal.mask != nil ? 0xE9808F : 0x3A2A2C)).cgColor)
        ctx.move(to: CGPoint(x: nose.x - r * (0.08 + 0.005 * s), y: nose.y - r * 0.045))
        ctx.addLine(to: CGPoint(x: nose.x + r * (0.08 - 0.005 * s), y: nose.y - r * 0.045))
        ctx.addLine(to: CGPoint(x: nose.x, y: nose.y + r * 0.06))
        ctx.closePath(); ctx.fillPath()
        if !hasMinimalFace {
            let muzzleBase = pal.belly ?? pal.body
            let lineColor = HexColor.luminance(muzzleBase) < 0.3
                ? HexColor.mix(pal.body, .white, 0.52)
                : pal.outline.withAlphaComponent(0.85)
            ctx.setStrokeColor(lineColor.cgColor); ctx.setLineWidth(1.1); ctx.setLineCap(.round)
            let mouthL = r * (0.13 + 0.02 * s)
            let mouthR = r * (0.13 - 0.02 * s)
            ctx.move(to: CGPoint(x: nose.x - mouthL, y: r * 0.36))
            ctx.addQuadCurve(to: CGPoint(x: nose.x, y: r * 0.29), control: CGPoint(x: nose.x - mouthL * 0.5, y: r * 0.42))
            ctx.addQuadCurve(to: CGPoint(x: nose.x + mouthR, y: r * 0.36), control: CGPoint(x: nose.x + mouthR * 0.5, y: r * 0.42))
            ctx.strokePath()
            if pose.lap > 0.05 {
                let tip = CGPoint(x: nose.x + 10 * pose.lap, y: r * 0.36 + 9 * pose.lap)
                ctx.move(to: CGPoint(x: nose.x, y: r * 0.36))
                ctx.addQuadCurve(to: tip, control: CGPoint(x: nose.x + pose.lap, y: tip.y))
                ctx.setStrokeColor(rgb(0xFC8097).cgColor)
                ctx.setLineWidth(6.5 * min(1, pose.lap * 3))
                ctx.strokePath()
            }
            if chewOpen > 0.12 {
                let mw = r * (0.14 + 0.06 * chewOpen)
                let mh = r * (0.07 + 0.10 * chewOpen)
                let mRect = CGRect(x: nose.x - mw / 2, y: r * 0.36, width: mw, height: mh)
                ctx.setFillColor(rgb(0xE87A8E).cgColor)
                ctx.fillEllipse(in: mRect)
                ctx.setStrokeColor(lineColor.cgColor)
                ctx.setLineWidth(0.9)
                ctx.strokeEllipse(in: mRect)
            }
            if pal.cute {
                ctx.setFillColor(rgb(0xF58C9E, 0.32).cgColor)
                let lw = (6.35 + 0.85 * s) * f
                let lh = (3.8 + 0.2 * s) * f
                let rw = (6.35 - 0.85 * s) * f
                let rh = (3.8 - 0.2 * s) * f
                ctx.fillEllipse(in: CGRect(x: faceX - r * (0.44 + 0.14 * s), y: r * 0.19, width: lw, height: lh))
                ctx.fillEllipse(in: CGRect(x: faceX + r * (0.44 + 0.14 * s) - rw, y: r * 0.19, width: rw, height: rh))
            }
            ctx.setStrokeColor(pal.outline.withAlphaComponent(0.7).cgColor); ctx.setLineWidth(0.9)
            let curly = pet?.shape.curlyWhiskers == true
            let sweep = earPin * 3.5 * s
            for dy: CGFloat in [0.24, 0.36] {
                let l0 = CGPoint(x: faceX - r * (0.30 + 0.02 * s), y: r * dy)
                let l1 = CGPoint(x: faceX - r * (1.00 + 0.08 * s) - sweep, y: r * (dy + (dy - 0.30) * 0.8))
                ctx.move(to: l0); ctx.addQuadCurve(to: l1, control: CGPoint(x: (l0.x + l1.x) / 2, y: l0.y + (curly ? -3.5 : -1)))
                let r0 = CGPoint(x: faceX + r * (0.30 - 0.02 * s), y: r * dy)
                let r1 = CGPoint(x: faceX + r * (1.00 - 0.08 * s) - sweep, y: r * (dy + (dy - 0.30) * 0.8))
                ctx.move(to: r0); ctx.addQuadCurve(to: r1, control: CGPoint(x: (r0.x + r1.x) / 2, y: r0.y + (curly ? -3.5 : -1)))
            }
            ctx.strokePath()

        }
        // 装扮：蝴蝶结在近侧耳根、墨镜盖住双眼（项圈/围巾画在脖子上）
        switch walkerLook.accessory {
        case .bow:
            ctx.setFillColor(rgb(0xF27BA5).cgColor)
            let b = CGPoint(x: -r * 0.42 * s, y: -r * 0.68)
            ctx.fillEllipse(in: CGRect(x: b.x - 7, y: b.y - 3.5, width: 7, height: 7))
            ctx.fillEllipse(in: CGRect(x: b.x, y: b.y - 3.5, width: 7, height: 7))
            ctx.setFillColor(rgb(0xC94C7C).cgColor)
            ctx.fillEllipse(in: CGRect(x: b.x - 2, y: b.y - 2, width: 4, height: 4))
        case .shades:
            if a > 0.3 {
                ctx.setStrokeColor(rgb(0x15161A).withAlphaComponent((a - 0.3) / 0.7).cgColor)
                ctx.setLineWidth(1.6)
                if s >= 0 {
                    ctx.move(to: CGPoint(x: eyes[0].c.x - eyes[0].rx, y: eyes[0].c.y - eyes[0].ry * 0.3))
                    ctx.addLine(to: CGPoint(x: -r * 0.75, y: -r * 0.18))
                } else {
                    ctx.move(to: CGPoint(x: eyes[1].c.x + eyes[1].rx, y: eyes[1].c.y - eyes[1].ry * 0.3))
                    ctx.addLine(to: CGPoint(x: r * 0.75, y: -r * 0.18))
                }
                ctx.strokePath()
            }
            for e in eyes {
                let w = e.rx * 2.55, h = e.ry * 1.95
                let rect = CGRect(x: e.c.x - w * 0.5, y: e.c.y - h * 0.45, width: w, height: h)
                let lens = CGPath(roundedRect: rect, cornerWidth: 4.5, cornerHeight: 4.5, transform: nil)
                ctx.setFillColor(rgb(0x15161A).cgColor)
                ctx.addPath(lens); ctx.fillPath()
                ctx.saveGState()
                ctx.addPath(lens); ctx.clip()
                ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.24).cgColor)
                let g = CGMutablePath()
                g.move(to: CGPoint(x: rect.minX + w * 0.15, y: rect.maxY))
                g.addLine(to: CGPoint(x: rect.minX + w * 0.46, y: rect.minY))
                g.addLine(to: CGPoint(x: rect.minX + w * 0.64, y: rect.minY))
                g.addLine(to: CGPoint(x: rect.minX + w * 0.33, y: rect.maxY))
                g.closeSubpath()
                ctx.addPath(g); ctx.fillPath()
                ctx.restoreGState()
                ctx.setStrokeColor(pal.outline.withAlphaComponent(0.55).cgColor)
                ctx.setLineWidth(1.0)
                ctx.addPath(lens); ctx.strokePath()
            }
            ctx.setStrokeColor(rgb(0x15161A).cgColor); ctx.setLineWidth(1.8)
            ctx.move(to: CGPoint(x: eyes[0].c.x + eyes[0].rx * 0.9, y: eyes[0].c.y - eyes[0].ry * 0.2))
            ctx.addLine(to: CGPoint(x: eyes[1].c.x - eyes[1].rx * 0.9, y: eyes[1].c.y - eyes[1].ry * 0.2))
            ctx.strokePath()
        case .none, .bell, .scarf:
            break
        }
        // 圣诞季：两耳之间斜戴小圣诞帽（跑步时微向后仰）；平时听歌戴小耳机
        if pose.santaHat {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: -r * 0.44)
            ctx.rotate(by: -earPin * 0.25 * s)
            drawSideSantaHat(in: ctx, r: r * 0.62, time: pose.time)
            ctx.restoreGState()
        } else if pose.headphones {
            drawSideHeadphones(in: ctx, r: r, accent: pal.eye, yaw: s)
        }
        // 叼着的东西：横咬在嘴边
        if let trinket = pose.trinket {
            ctx.saveGState()
            ctx.translateBy(x: faceX + r * 0.24 * s, y: r * 0.46)
            ctx.rotate(by: 0.08 * s)
            drawTrinket(trinket, in: ctx)
            ctx.restoreGState()
        }
        if !pose.injuries.isEmpty {
            drawHeadDressings(in: ctx, for: InjuredHead(rad: r, faceX: faceX, yaw: s, injuries: pose.injuries),
                              head: headShape, farEar: farEar, outline: pal.outline)
        }
        ctx.restoreGState()
    }

    // MARK: Peek

    /// 扒着屏幕边偷看：正脸大头 + 两只扒边的爪子，身体在屏幕外。锚点（walkerFeet）就是屏幕边上的那一点
    private static func drawPeek(in ctx: CGContext, edge: RoamEdge, reveal: CGFloat, pose: WalkerPose, pal: WalkerPalette) {
        let a = walkerFeet
        let hs = CGFloat(pet?.shape.headSize ?? 1)
        let r: CGFloat = (pet?.id == XiaoheiVector.petID ? 40 : 30) * hs * CGFloat(pet?.shape.headWidth ?? 1).squareRoot()
        let t = pose.time
        ctx.saveGState()
        // 屏幕外的部分不画
        switch edge {
        case .bottom: ctx.clip(to: CGRect(x: 0, y: 0, width: walkerCanvas.width, height: a.y))
        case .right: ctx.clip(to: CGRect(x: 0, y: 0, width: a.x, height: walkerCanvas.height))
        case .left: ctx.clip(to: CGRect(x: a.x, y: 0, width: walkerCanvas.width - a.x, height: walkerCanvas.height))
        }

        var head: CGPoint
        var tilt: CGFloat
        var look: CGPoint
        var paws: [(CGPoint, CGSize)]
        switch edge {
        case .bottom:
            // 从底边冒出来：脑袋露出大半，左右张望
            head = CGPoint(x: a.x + sin(t * 0.6) * 4, y: a.y + r * 0.95 - reveal * r * 1.6)
            tilt = sin(t * 0.8) * 0.12
            look = CGPoint(x: sin(t * 0.7) * 0.8, y: -0.2)
            let pawY = a.y - 3 + (1 - reveal) * r * 0.9
            paws = [(CGPoint(x: a.x - r * 0.8, y: pawY), CGSize(width: r * 0.62, height: r * 0.4)),
                    (CGPoint(x: a.x + r * 0.8, y: pawY), CGSize(width: r * 0.62, height: r * 0.4))]
        case .left, .right:
            // 从侧边探进来：脑袋歪着，眼睛往屏幕里看
            let inward: CGFloat = edge == .right ? -1 : 1
            // 完全探出时也只露七成脑袋
            head = CGPoint(x: a.x - inward * (r * 0.95 - reveal * r * 1.35), y: a.y - 70 + sin(t * 0.9) * 2)
            tilt = -inward * 0.32 + sin(t * 0.8) * 0.06
            look = CGPoint(x: inward * 0.9, y: sin(t * 0.6) * 0.3)
            // 爪子整只露在屏幕里，贴着屏幕边扒住
            let pawX = a.x + inward * (reveal * r * 0.24 - r * 0.06)
            paws = [(CGPoint(x: pawX, y: head.y - r * 0.55), CGSize(width: r * 0.4, height: r * 0.6)),
                    (CGPoint(x: pawX, y: head.y + r * 0.78), CGSize(width: r * 0.4, height: r * 0.6))]
        }
        drawFrontHead(in: ctx, center: head, r: r, tilt: tilt, look: look, blink: pose.blink, pal: pal, santaHat: pose.santaHat)
        // 爪子盖在脑袋前面，扒着屏幕边
        for (c, size) in paws {
            let rect = CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
            if pet?.id == XiaoheiVector.petID {
                ctx.setFillColor(XiaoheiArtwork.coat)
                ctx.setStrokeColor(XiaoheiArtwork.crease)
                ctx.setLineWidth(0.9)
                ctx.addEllipse(in:rect)
                ctx.drawPath(using:.fillStroke)
                continue
            }
            ctx.setFillColor(pal.paws.cgColor)
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor(pal.outline.cgColor)
            ctx.setLineWidth(1.4)
            ctx.strokeEllipse(in: rect)
            // 趾缝
            ctx.setStrokeColor(pal.outline.withAlphaComponent(0.6).cgColor)
            ctx.setLineWidth(1)
            let vertical = size.height > size.width
            for f: CGFloat in [-0.18, 0.18] {
                if vertical {
                    let y = c.y + f * size.height
                    let x0 = edge == .right ? rect.minX : rect.maxX
                    ctx.move(to: CGPoint(x: x0, y: y)); ctx.addLine(to: CGPoint(x: x0 + (edge == .right ? 4 : -4), y: y))
                } else {
                    let x = c.x + f * size.width
                    ctx.move(to: CGPoint(x: x, y: rect.minY)); ctx.addLine(to: CGPoint(x: x, y: rect.minY + 4))
                }
            }
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    /// 正脸大头：耳朵、花纹、圆眼高光、粉鼻子、ω 嘴、腮红、胡须
    private static func drawFrontHead(in ctx: CGContext, center: CGPoint, r: CGFloat, tilt: CGFloat,
                                      look: CGPoint, blink: Bool, pal: WalkerPalette, santaHat: Bool = false) {
        if drawXiaoheiPeekSprite(in: ctx, center: center, r: r, tilt: tilt, blink: blink, look: look) { return }
        let earSize = CGFloat(pet?.shape.earSize ?? 1)
        let flare = CGFloat(pet?.shape.earFlare ?? 0)
        let folded = pet?.shape.earStyle == .folded
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: tilt)

        // 耳朵（先画，耳根被脸盖住；描边和脸一起做）
        var earPaths: [CGPath] = []
        for sign: CGFloat in [-1, 1] {
            let b1 = CGPoint(x: sign * r * 0.86, y: -r * 0.38)
            let b2 = CGPoint(x: sign * r * 0.20, y: -r * 0.79)
            let len = r * 0.85 * earSize * (folded ? 0.45 : 1)
            let ang = sign * (0.42 + flare * 0.9) + (folded ? sign * 0.8 : 0)
            let mid = CGPoint(x: (b1.x + b2.x) / 2, y: (b1.y + b2.y) / 2)
            let tip = CGPoint(x: mid.x + sin(ang) * len, y: mid.y - cos(ang) * len)
            let ear = CGMutablePath()
            ear.move(to: b1)
            ear.addQuadCurve(to: tip, control: CGPoint(x: (b1.x + tip.x) / 2 + sign * 2, y: (b1.y + tip.y) / 2))
            ear.addQuadCurve(to: b2, control: CGPoint(x: (b2.x + tip.x) / 2 - sign * 2, y: (b2.y + tip.y) / 2))
            ear.closeSubpath()
            ctx.setFillColor(pal.ears.cgColor)
            ctx.addPath(ear); ctx.fillPath()
            earPaths.append(ear)
            if let inner = pal.earInner, !folded {
                let i1 = CGPoint(x: b1.x + (tip.x - b1.x) * 0.22 - sign * 2, y: b1.y + (tip.y - b1.y) * 0.22)
                let i2 = CGPoint(x: b2.x + (tip.x - b2.x) * 0.22 + sign * 2, y: b2.y + (tip.y - b2.y) * 0.22)
                let it = CGPoint(x: mid.x + (tip.x - mid.x) * 0.8, y: mid.y + (tip.y - mid.y) * 0.8)
                ctx.setFillColor(inner.cgColor)
                ctx.move(to: i1); ctx.addLine(to: it); ctx.addLine(to: i2); ctx.closePath(); ctx.fillPath()
            }
        }

        // 脑袋 + 花纹
        let face = walkerSkullPath(r: r)
        ctx.setFillColor(pal.body.cgColor)
        ctx.addPath(face); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(face); ctx.clip()
        if let back = pal.back {
            ctx.setFillColor(back.cgColor)
            ctx.fill(CGRect(x: -r * 1.2, y: -r * 1.2, width: r * 2.4, height: r * 2.4))
            ctx.setFillColor(pal.body.cgColor)
            if pet?.whiteFace == true {
                // 大白脸：额头一道细线往下张开
                let m = CGMutablePath()
                m.move(to: CGPoint(x: 0, y: -r * 0.9))
                m.addLine(to: CGPoint(x: r * 0.12, y: -r * 0.3))
                m.addQuadCurve(to: CGPoint(x: r * 1.1, y: r * 0.5), control: CGPoint(x: r * 0.55, y: -r * 0.05))
                m.addLine(to: CGPoint(x: r * 1.1, y: r * 1.2)); m.addLine(to: CGPoint(x: -r * 1.1, y: r * 1.2))
                m.addLine(to: CGPoint(x: -r * 1.1, y: r * 0.5))
                m.addQuadCurve(to: CGPoint(x: -r * 0.12, y: -r * 0.3), control: CGPoint(x: -r * 0.55, y: -r * 0.05))
                m.closeSubpath()
                ctx.addPath(m); ctx.fillPath()
            } else {
                ctx.fillEllipse(in: CGRect(x: -r * 0.5, y: r * 0.05, width: r, height: r * 0.8))
                ctx.fill(CGRect(x: -r * 0.07, y: -r * 0.85, width: r * 0.14, height: r))
            }
        }
        if let calico = pal.calico {
            ctx.setFillColor(calico.cgColor)
            ctx.fillEllipse(in: CGRect(x: -r * 1.2, y: -r * 1.0, width: r * 0.95, height: r * 1.0))
        }
        if let mask = pal.mask {
            let cols = [mask.cgColor, mask.withAlphaComponent(0.8).cgColor, mask.withAlphaComponent(0).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cols, locations: [0, 0.45, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: 0, y: r * 0.15), startRadius: 0,
                                       endCenter: CGPoint(x: 0, y: r * 0.15), endRadius: r * 0.95, options: [])
            }
        }
        if let stripe = pal.stripe, pal.back == nil {
            ctx.setStrokeColor(stripe.cgColor); ctx.setLineWidth(2.4); ctx.setLineCap(.round)
            for x in [-0.3, 0, 0.3] as [CGFloat] {
                ctx.move(to: CGPoint(x: x * r, y: -r * 0.88)); ctx.addLine(to: CGPoint(x: x * r * 0.8, y: -r * 0.55))
            }
            ctx.strokePath()
        }
        if let belly = pal.belly {
            ctx.setFillColor(belly.cgColor)
            ctx.addPath(walkerMuzzlePath(r: r)); ctx.fillPath()
        }
        ctx.restoreGState()
        let fluff = walkerCheekFluff(r: r)
        ctx.setFillColor(pal.body.cgColor)
        for tuft in fluff { ctx.addPath(tuft); ctx.fillPath() }
        strokeOuterOutline(in: ctx, [face] + earPaths + fluff, color: pal.outline, width: 1.5)

        // 眼睛：大小、瞳孔和高光按键盘前正脸猫的比例，瞳孔往 look 方向看；墨镜按眼睛大小配
        let es = min(CGFloat(pet?.shape.eyeScale ?? 1), 1.3)
        let eyeX = r * 0.44, eyeY = -r * 0.02, rx = r * 0.31 * es, ry = r * 0.30 * es
        for sign: CGFloat in [-1, 1] {
            let c = CGPoint(x: sign * eyeX, y: eyeY)
            if blink {
                ctx.setStrokeColor(HexColor.mix(pal.body, .black, 0.6).cgColor)
                if HexColor.luminance(pal.body) < 0.25 { ctx.setStrokeColor(pal.eye.cgColor) }
                ctx.setLineWidth(1.8); ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: c.x - rx, y: c.y + 1))
                ctx.addQuadCurve(to: CGPoint(x: c.x + rx, y: c.y + 1), control: CGPoint(x: c.x, y: c.y + ry * 0.6))
                ctx.strokePath()
                continue
            }
            let eyeColor = (sign < 0 ? pet?.secondEyeColor : nil) ?? pal.eye
            ctx.setFillColor(eyeColor.cgColor)
            ctx.fillEllipse(in: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2))
            let p = CGPoint(x: c.x + look.x * rx * 0.35, y: c.y + look.y * ry * 0.3)
            ctx.setFillColor(catBlack.cgColor)
            if hasMinimalFace {
                let diameter = rx * 0.38
                ctx.fillEllipse(in: CGRect(x: p.x - diameter / 2, y: p.y - diameter / 2,
                                           width: diameter, height: diameter))
                continue
            }
            let pw = rx * (pal.cute ? 0.84 : 0.42), ph = ry * (pal.cute ? 1.07 : 1.25)
            ctx.fillEllipse(in: CGRect(x: p.x - pw / 2, y: p.y - ph / 2, width: pw, height: ph))
            ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.95).cgColor)
            ctx.fillEllipse(in: CGRect(x: p.x - rx * 0.44, y: p.y - ry * 0.52, width: rx * 0.41, height: rx * 0.41))
            ctx.fillEllipse(in: CGRect(x: p.x + rx * 0.13, y: p.y + ry * 0.18, width: rx * 0.19, height: rx * 0.19))
        }
        // 鼻子、嘴、腮红、胡须
        let nose = CGPoint(x: 0, y: r * 0.26)
        ctx.setFillColor((pet?.noseColor ?? rgb(0xE9808F)).cgColor)
        ctx.move(to: CGPoint(x: nose.x - r * 0.09, y: nose.y - r * 0.05))
        ctx.addLine(to: CGPoint(x: nose.x + r * 0.09, y: nose.y - r * 0.05))
        ctx.addLine(to: CGPoint(x: nose.x, y: nose.y + r * 0.06))
        ctx.closePath(); ctx.fillPath()
        if !hasMinimalFace {
            let lineColor = HexColor.luminance(pal.belly ?? pal.body) < 0.3 ? HexColor.mix(pal.body, .white, 0.5) : HexColor.mix(pal.belly ?? pal.body, .black, 0.5)
            ctx.setStrokeColor(lineColor.cgColor); ctx.setLineWidth(1.1); ctx.setLineCap(.round)
            ctx.move(to: CGPoint(x: -r * 0.14, y: r * 0.4))
            ctx.addQuadCurve(to: CGPoint(x: 0, y: r * 0.33), control: CGPoint(x: -r * 0.07, y: r * 0.45))
            ctx.addQuadCurve(to: CGPoint(x: r * 0.14, y: r * 0.4), control: CGPoint(x: r * 0.07, y: r * 0.45))
            ctx.strokePath()
            if pal.cute {
                ctx.setFillColor(rgb(0xF58C9E, 0.3).cgColor)
                for sign: CGFloat in [-1, 1] {
                    ctx.fillEllipse(in: CGRect(x: sign * r * 0.62 - r * 0.14, y: r * 0.22, width: r * 0.28, height: r * 0.15))
                }
            }
            ctx.setStrokeColor(pal.outline.withAlphaComponent(0.7).cgColor); ctx.setLineWidth(0.9)
            let curly = pet?.shape.curlyWhiskers == true
            for sign: CGFloat in [-1, 1] {
                for dy: CGFloat in [0.28, 0.4] {
                    let from = CGPoint(x: sign * r * 0.32, y: r * dy)
                    let to = CGPoint(x: sign * r * 1.15, y: r * (dy + (dy - 0.34) * 0.8))
                    ctx.move(to: from)
                    ctx.addQuadCurve(to: to, control: CGPoint(x: (from.x + to.x) / 2, y: from.y + (curly ? -4 : -1)))
                }
            }
            ctx.strokePath()
        }
        // 装扮：蝴蝶结在耳根，墨镜盖住眼睛
        switch walkerLook.accessory {
        case .bow:
            let b = CGPoint(x: -r * 0.5, y: -r * 0.72)
            ctx.setFillColor(rgb(0xF27BA5).cgColor)
            ctx.fillEllipse(in: CGRect(x: b.x - 8, y: b.y - 4, width: 8, height: 8))
            ctx.fillEllipse(in: CGRect(x: b.x, y: b.y - 4, width: 8, height: 8))
            ctx.setFillColor(rgb(0xC94C7C).cgColor)
            ctx.fillEllipse(in: CGRect(x: b.x - 2.5, y: b.y - 2.5, width: 5, height: 5))
        case .shades:
            ctx.setFillColor(rgb(0x15161A).cgColor)
            let lensW = rx * 2.5, lensH = ry * 2.15
            for sign: CGFloat in [-1, 1] {
                ctx.addPath(CGPath(roundedRect: CGRect(x: sign * eyeX - lensW / 2, y: eyeY - lensH / 2,
                                                       width: lensW, height: lensH),
                                   cornerWidth: 6, cornerHeight: 6, transform: nil))
            }
            ctx.fillPath()
        default:
            break
        }
        // 圣诞季：正脸两耳之间戴小圣诞帽
        if santaHat {
            ctx.saveGState()
            ctx.translateBy(x: 0, y: -r * 0.44)
            drawSideSantaHat(in: ctx, r: r * 0.65, time: 0)
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    /// 几块叠在一起的形状只描外轮廓：每块只描落在其他块外面的那段，重叠处不留线。
    /// alsoOutside：只用来裁剪、自己不描的形状（例如远侧腿只描露在身体外面的部分）
    private static func strokeOuterOutline(in ctx: CGContext, _ shapes: [CGPath], color: NSColor, width: CGFloat,
                                           alsoOutside: [CGPath] = []) {
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(width)
        ctx.setLineJoin(.round)
        for (i, shape) in shapes.enumerated() {
            ctx.saveGState()
            let others = shapes.enumerated().filter { $0.offset != i }.map(\.element) + alsoOutside
            for other in others {
                ctx.addRect(CGRect(x: -2000, y: -2000, width: 4000, height: 4000))
                ctx.addPath(other)
                ctx.clip(using: .evenOdd)
            }
            ctx.addPath(shape)
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    /// 沿二次曲线的渐细肢体：起点宽、终点窄，两端圆头
    static func taperedLimb(from start: CGPoint, control: CGPoint, to end: CGPoint,
                            startWidth: CGFloat, endWidth: CGFloat) -> CGPath {
        let steps = 12
        var left: [CGPoint] = [], right: [CGPoint] = []
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let u = 1 - t
            let p = CGPoint(x: u * u * start.x + 2 * u * t * control.x + t * t * end.x,
                            y: u * u * start.y + 2 * u * t * control.y + t * t * end.y)
            let d = CGPoint(x: 2 * u * (control.x - start.x) + 2 * t * (end.x - control.x),
                            y: 2 * u * (control.y - start.y) + 2 * t * (end.y - control.y))
            let len = max(0.001, hypot(d.x, d.y))
            let n = CGPoint(x: -d.y / len, y: d.x / len)
            // 大腿/上臂部分收得慢，到小腿才明显变细
            let w = (startWidth + (endWidth - startWidth) * pow(t, 0.75)) / 2
            left.append(CGPoint(x: p.x + n.x * w, y: p.y + n.y * w))
            right.append(CGPoint(x: p.x - n.x * w, y: p.y - n.y * w))
        }
        let path = CGMutablePath()
        path.addLines(between: left)
        // 末端圆头
        path.addQuadCurve(to: right[steps], control: CGPoint(x: end.x + (end.x - control.x) * 0.15, y: end.y + endWidth * 0.55))
        for pt in right.reversed().dropFirst() { path.addLine(to: pt) }
        path.closeSubpath()
        return path
    }

    /// 侧身优雅坐姿：流畅水滴形猫背与圆屁股、优雅上扬 S 形尾巴、双前爪并排撑地（举牌时仅留远侧支撑腿）
    private static func drawSittingWalker(in ctx: CGContext, pose: WalkerPose, pal: WalkerPalette,
                                          headYaw: CGFloat = 1) {
        if drawXiaoheiCatSprite(in: ctx, pose: pose, profile: 1, headYaw: headYaw) { return }
        let feet = walkerFeet
        let breathe = sin(pose.time * 2.1) * 0.7
        let wk = CGFloat(pet?.shape.bodyWidth ?? 1).squareRoot()
        let limb = CGFloat(pet?.shape.limbWidth ?? 1).squareRoot()

        let nape = CGPoint(x: feet.x - 16 * wk, y: feet.y - 68 + breathe)
        let throat = CGPoint(x: feet.x + 15 * wk, y: feet.y - 66 + breathe)
        let chestMid = CGPoint(x: feet.x + 14 * wk, y: feet.y - 24)
        let frontBase = CGPoint(x: feet.x + 6 * wk, y: feet.y - 1)
        let backBase = CGPoint(x: feet.x - 16 * wk, y: feet.y)
        let haunchMid = CGPoint(x: feet.x - 36 * wk, y: feet.y - 22)

        let bodyPath = CGMutablePath()
        bodyPath.move(to: nape)
        bodyPath.addLine(to: throat)
        bodyPath.addCurve(to: chestMid,
                          control1: CGPoint(x: feet.x + 18 * wk, y: feet.y - 50 + breathe),
                          control2: CGPoint(x: feet.x + 17 * wk, y: feet.y - 36))
        bodyPath.addCurve(to: frontBase,
                          control1: CGPoint(x: feet.x + 13 * wk, y: feet.y - 12),
                          control2: CGPoint(x: feet.x + 10 * wk, y: feet.y - 2))
        bodyPath.addLine(to: backBase)
        bodyPath.addCurve(to: haunchMid,
                          control1: CGPoint(x: feet.x - 29 * wk, y: feet.y),
                          control2: CGPoint(x: feet.x - 37 * wk, y: feet.y - 8))
        bodyPath.addCurve(to: nape,
                          control1: CGPoint(x: feet.x - 35 * wk, y: feet.y - 38),
                          control2: CGPoint(x: feet.x - 22 * wk, y: feet.y - 52 + breathe))
        bodyPath.closeSubpath()

        func sitFrontLeg(top: CGPoint, control: CGPoint, end: CGPoint,
                         w0: CGFloat, w1: CGFloat, pw: CGFloat, ph: CGFloat) -> (limb: CGPath, paw: CGPath) {
            let path = taperedLimb(from: top, control: control, to: CGPoint(x: end.x, y: end.y - 2.5),
                                   startWidth: w0 * limb, endWidth: w1 * limb)
            let paw = CGPath(ellipseIn: CGRect(x: end.x - pw * limb * 0.36, y: feet.y - ph,
                                               width: pw * limb, height: ph), transform: nil)
            return (path, paw)
        }

        let farLeg = sitFrontLeg(
            top: CGPoint(x: feet.x + 11 * wk, y: feet.y - 44 + breathe),
            control: CGPoint(x: feet.x + 14.5 * wk, y: feet.y - 23),
            end: CGPoint(x: feet.x + 15.5 * wk, y: feet.y - 1.5),
            w0: 11.5, w1: 7.4, pw: 11.5, ph: 7.0
        )
        let hasNearLeg = pose.pose != .sign && pose.contact != .fishing
        let nearTop = CGPoint(x: feet.x + 0.5 * wk, y: feet.y - 44 + breathe)
        let nearLeg = sitFrontLeg(
            top: nearTop,
            control: CGPoint(x: feet.x + 3.5 * wk, y: feet.y - 23),
            end: CGPoint(x: feet.x + 4.0 * wk, y: feet.y - 0.5),
            w0: 12.0, w1: 7.8, pw: 12.2, ph: 7.4
        )
        let nearLegPaths = hasNearLeg ? [nearLeg.limb, nearLeg.paw] : []

        // 1. 优雅 S 形翘尾：从圆屁股后方优雅向左上扬起
        let sway = sin(pose.time * 2.0) * 5.0
        let tailRoot = CGPoint(x: feet.x - 28 * wk, y: feet.y - 12)
        let tailTip = CGPoint(x: feet.x - 51 * wk + sway * 0.45, y: feet.y - 45 + sway * 0.3)
        let tailC1 = CGPoint(x: tailRoot.x - 16, y: tailRoot.y + 8)
        let tailC2 = CGPoint(x: tailTip.x - 8 + sway * 0.5, y: tailTip.y + 18)
        let tail = CGMutablePath()
        tail.move(to: tailRoot)
        tail.addCurve(to: tailTip, control1: tailC1, control2: tailC2)
        let tailW = 8.0 * CGFloat(pet?.shape.tailWidth ?? 1)
        let tailShape = tail.copy(strokingWithWidth: tailW, lineCap: .round, lineJoin: .round, miterLimit: 10)
        ctx.setFillColor(pal.tail.cgColor)
        ctx.addPath(tailShape); ctx.fillPath()
        drawTailBands(in: ctx, tail: tailShape, from: tailRoot, tailC1, tailC2, to: tailTip, color: pal.tailBand)
        strokeOuterOutline(in: ctx, [tailShape], color: pal.outline, width: 1.45, alsoOutside: [bodyPath])

        // 2. 远侧前腿：在身体后面探出前胸与地上
        let farTop = CGPoint(x: feet.x + 11 * wk, y: feet.y - 44 + breathe)
        let farEnd = CGPoint(x: feet.x + 15.5 * wk, y: feet.y - 1.5)
        let nearEnd = CGPoint(x: feet.x + 4.0 * wk, y: feet.y - 0.5)
        func fillSitLimb(_ limbPath: CGPath, from start: CGPoint, to end: CGPoint, shade: CGFloat, blendShoulder: Bool) {
            let tip = HexColor.mix(pal.legs, .black, shade)
            guard pal.mask != nil || blendShoulder else {
                ctx.setFillColor(tip.cgColor)
                ctx.addPath(limbPath); ctx.fillPath()
                return
            }
            ctx.saveGState()
            ctx.addPath(limbPath); ctx.clip()
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors: CFArray
            let locs: [CGFloat]
            if pal.mask != nil {
                let base = HexColor.mix(pal.body, .black, shade)
                let mid = HexColor.mix(HexColor.mix(pal.body, pal.legs, 0.52), .black, shade)
                if blendShoulder {
                    colors = [base.cgColor, base.cgColor, mid.cgColor, tip.cgColor] as CFArray
                    locs = [0.0, 0.20, 0.54, 0.86]
                } else {
                    colors = [base.cgColor, mid.cgColor, tip.cgColor] as CFArray
                    locs = [0.0, 0.45, 0.82]
                }
            } else {
                colors = [tip.withAlphaComponent(0).cgColor, tip.cgColor] as CFArray
                locs = [0.0, 0.24]
            }
            if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locs) {
                ctx.drawLinearGradient(grad, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            }
            ctx.restoreGState()
        }
        func fillSitPaw(_ pawPath: CGPath, shade: CGFloat) {
            let snowed = pose.pawSnow > 0.01 ? HexColor.mix(pal.paws, .white, pose.pawSnow * 0.75) : pal.paws
            ctx.setFillColor(HexColor.mix(snowed, .black, shade).cgColor)
            ctx.addPath(pawPath); ctx.fillPath()
        }
        func drawToeLines(for paw: CGPath) {
            ctx.setStrokeColor(pal.outline.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(0.9)
            let box = paw.boundingBox
            for dx: CGFloat in [0.42, 0.66] {
                ctx.move(to: CGPoint(x: box.minX + box.width * dx, y: box.maxY - 0.5))
                ctx.addLine(to: CGPoint(x: box.minX + box.width * dx, y: box.maxY - 3.4))
            }
            ctx.strokePath()
        }

        if pose.contact != .fishing {
            fillSitLimb(farLeg.limb, from: farTop, to: farEnd, shade: 0.12, blendShoulder: false)
            fillSitPaw(farLeg.paw, shade: 0.12)
            strokeOuterOutline(in: ctx, [farLeg.limb, farLeg.paw], color: pal.outline, width: 1.4,
                               alsoOutside: nearLegPaths + [bodyPath])
            drawToeLines(for: farLeg.paw)
        }

        // 3. 身体主轮廓 + 花纹 + 收拢的大腿柔弧
        ctx.setFillColor(pal.body.cgColor)
        ctx.addPath(bodyPath); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(bodyPath); ctx.clip()
        if let back = pal.back {
            ctx.setFillColor(back.cgColor)
            let backW = (pet?.whiteLegs == true ? 39 : 49) * wk
            ctx.fillEllipse(in: CGRect(x: feet.x - 42 * wk, y: feet.y - 72, width: backW, height: 68))
        }
        if let calico = pal.calico {
            ctx.setFillColor(calico.cgColor)
            ctx.fillEllipse(in: CGRect(x: feet.x - 30 * wk, y: feet.y - 44, width: 20 * wk, height: 18))
        }
        if let belly = pal.belly {
            ctx.setFillColor(belly.cgColor)
            ctx.fillEllipse(in: CGRect(x: feet.x + 4 * wk, y: feet.y - 58, width: 17 * wk, height: 56))
        }
        if let stripe = pal.stripe {
            ctx.setStrokeColor(stripe.cgColor); ctx.setLineWidth(3); ctx.setLineCap(.round)
            for i in 0..<3 {
                let y = feet.y - 36 + CGFloat(i) * 9
                ctx.move(to: CGPoint(x: feet.x - 35 * wk, y: y))
                ctx.addQuadCurve(to: CGPoint(x: feet.x - 19 * wk, y: y - 3),
                                 control: CGPoint(x: feet.x - 27 * wk, y: y + 3))
            }
            ctx.strokePath()
        }
        if pet?.shape.wavyCoat == true {
            ctx.setStrokeColor(pal.outline.withAlphaComponent(0.3).cgColor)
            ctx.setLineWidth(1.1)
            for (x, y) in [(-24.0, -24.0), (-14.0, -34.0), (-20.0, -14.0)] as [(CGFloat, CGFloat)] {
                let c = CGPoint(x: feet.x + x * wk, y: feet.y + y)
                ctx.move(to: CGPoint(x: c.x - 5, y: c.y))
                ctx.addQuadCurve(to: c, control: CGPoint(x: c.x - 2.5, y: c.y - 2.6))
                ctx.addQuadCurve(to: CGPoint(x: c.x + 5, y: c.y), control: CGPoint(x: c.x + 2.5, y: c.y + 2.6))
            }
            ctx.strokePath()
        }
        // 收拢的后大腿柔弧
        ctx.setStrokeColor(pal.outline.withAlphaComponent(0.32).cgColor)
        ctx.setLineWidth(1.1)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: feet.x - 24 * wk, y: feet.y - 30))
        ctx.addQuadCurve(to: CGPoint(x: feet.x - 6 * wk, y: feet.y - 4),
                         control: CGPoint(x: feet.x - 8 * wk, y: feet.y - 24))
        ctx.strokePath()
        ctx.restoreGState()

        let signGeo = pose.pose == .sign ? makeSignGeometry(pose: pose, feet: feet, wk: wk, limb: limb, breathe: breathe) : nil
        let signArmPaths = signGeo.map { [$0.arm, $0.paw] } ?? []
        strokeOuterOutline(in: ctx, [bodyPath], color: pal.outline, width: 1.5, alsoOutside: signArmPaths)

        // 4. 举牌时抬起前臂 / 普通坐姿画近侧前腿（都在项圈与脑袋下方，肩部自然融入胸口）
        if let signGeo {
            drawSignStick(in: ctx, geo: signGeo, pal: pal, limb: limb,
                          fillLimb: { fillSitLimb($0, from: $1, to: $2, shade: 0, blendShoulder: true) },
                          fillPaw: { fillSitPaw($0, shade: 0) })
        } else if hasNearLeg {
            fillSitLimb(nearLeg.limb, from: nearTop, to: nearEnd, shade: 0, blendShoulder: true)
            fillSitPaw(nearLeg.paw, shade: 0)
            let shoulderBlend = CGPath(ellipseIn: CGRect(x: nearTop.x - 10 * limb, y: nearTop.y - 12 * limb,
                                                         width: 20 * limb, height: 18 * limb), transform: nil)
            strokeOuterOutline(in: ctx, [nearLeg.limb, nearLeg.paw], color: pal.outline, width: 1.45,
                               alsoOutside: [shoulderBlend])
            drawToeLines(for: nearLeg.paw)
        }

        // 5. 项圈 / 围巾 + 头：在胸口上方，偶尔歪一下（吃鱼、听歌、被摸时跟着动）
        let chewWave: CGFloat = {
            guard let age = pose.feedAge, age >= 0.45, age < 2.75 else { return 0 }
            return sin((age - 0.45) * 14)
        }()
        let chewBob = abs(chewWave) * 2.5
        let chewTilt = chewWave * 0.055
        let chewOpen = max(0, chewWave)
        let danceBob = pose.pose == .sit ? (pose.musicBeat.map { abs(sin($0)) * 2.4 } ?? 0) : 0
        let danceTilt = pose.pose == .sit ? (pose.musicBeat.map { sin($0) * 0.14 } ?? 0) : 0
        let petTilt = pose.petting > 0.05 ? sin(pose.time * 7) * 0.08 * pose.petting : 0
        let happySquint = pose.petting > 0.1 || (pose.feedAge.map { $0 >= 0.85 && $0 < 3.45 } ?? false)
        let tilt = sin(pose.time * 0.7) * 0.055 + danceTilt + petTilt + chewTilt
        let headY = feet.y - 80 + breathe + chewBob - danceBob
        let headR = walkerHeadRadius()
        let chinY = headY + walkerChinDrop(r: headR)
        let neckBack = CGPoint(x: feet.x - 15 * wk, y: chinY - 2.5)
        let neckFront = CGPoint(x: feet.x + 15 * wk, y: chinY - 1.0)
        let neckControl = CGPoint(x: feet.x + 4 * wk, y: chinY + 7.5)
        let scarfTailEnd = CGPoint(x: neckBack.x - 7 + sin(pose.time * 2.5) * 1.2, y: chinY + 14)
        let scarfTailControl = CGPoint(x: neckBack.x - 3, y: chinY + 6)
        drawWalkerNeckAccessory(in: ctx, back: neckBack, front: neckFront, control: neckControl,
                                bellT: 0.68, tailEnd: scarfTailEnd, tailControl: scarfTailControl,
                                pose: pose, rBlend: 0, mBlend: 0)
        let bodyCTM = ctx.ctm
        ctx.saveGState()
        ctx.translateBy(x: feet.x + 2, y: headY)
        ctx.rotate(by: tilt)
        drawWalkerHead(in: ctx, center: .zero, pose: pose, pal: pal, lookDown: pose.feedAge != nil,
                       squint: happySquint, yaw: headYaw, chewOpen: chewOpen, fuse: [bodyPath], fuseCTM: bodyCTM)
        ctx.restoreGState()
    }

    // MARK: Nap

    /// 蜷着睡时头的位置：刚趴下时抬着头，睡着后头埋下来、下巴搁在前爪上（下巴高度和头大小无关）
    private static func curledHeadCenter(curl: CGFloat) -> CGPoint {
        let feet = walkerFeet
        let chinY = feet.y - 26 + curl * 19
        return CGPoint(x: feet.x + 34 - curl * 15, y: chinY - walkerChinDrop(r: walkerHeadRadius()))
    }

    /// 香箱趴着睡：胖乎乎的面包身子，屁股那头高、胸口低，前爪收在胸口底下露出两个爪尖，后腿折在肚子边。
    /// curl 从 0（刚趴下、抬着头、尾巴拖在身后）过渡到 1（头埋下来枕在前爪上、背拱起来、尾巴绕到身前盖住爪子），
    /// 睡着时身子随呼吸一起一伏。头始终和身子连成一块，不描接缝
    private static func drawCurledWalker(in ctx: CGContext, pose: WalkerPose, pal: WalkerPalette) {
        if drawXiaoheiCatSprite(in: ctx, pose: pose) { return }
        let feet = walkerFeet
        let x0 = feet.x, g = feet.y
        let c = max(0, min(1, pose.curl))
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * c }
        func mixPt(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: mix(a.x, b.x), y: mix(a.y, b.y)) }
        let breathe = pose.asleep ? sin(pose.time * 1.8) : 0
        let k = CGFloat(pet?.shape.bodyWidth ?? 1).squareRoot()

        // 身子：底边贴地，从胸口往后一路拱到屁股；睡着时背拱得更高、胸口更低
        let h = mix(44, 50) * k + breathe * 1.4
        let shoulder = CGPoint(x: x0 + mix(24, 20) * k, y: g - h * mix(0.86, 0.72))
        let backTop = CGPoint(x: x0 - mix(20, 16) * k, y: g - h)
        let rear = CGPoint(x: x0 - 50 * k, y: g - h * 0.42)
        let body = CGMutablePath()
        body.move(to: CGPoint(x: x0 + 30 * k, y: g))
        body.addCurve(to: shoulder, control1: CGPoint(x: x0 + 39 * k, y: g - 1), control2: CGPoint(x: x0 + 38 * k, y: g - h * 0.72))
        body.addCurve(to: backTop, control1: CGPoint(x: x0 + 6 * k, y: g - h), control2: CGPoint(x: backTop.x + 12 * k, y: g - h))
        body.addCurve(to: rear, control1: CGPoint(x: x0 - 40 * k, y: g - h), control2: CGPoint(x: x0 - 51 * k, y: g - h * 0.80))
        body.addCurve(to: CGPoint(x: x0 - 38 * k, y: g), control1: CGPoint(x: x0 - 50 * k, y: g - h * 0.12),
                      control2: CGPoint(x: x0 - 46 * k, y: g))
        body.closeSubpath()
        let box = body.boundingBox

        // 前腿：从胸口底下往前平伸、爪子搭在地上；睡着时往回收到下巴底下（远侧那条错后一点、颜色暗一点）
        let limb = CGFloat(pet?.shape.limbWidth ?? 1).squareRoot()
        let pawW = 13 * limb
        func foreleg(offset: CGFloat) -> (limb: CGPath, paw: CGPath) {
            let top = CGPoint(x: x0 + (16 + offset) * k, y: g - 13)
            let end = CGPoint(x: x0 + (mix(42, 32) + offset) * k, y: g - 4.5)
            let leg = taperedLimb(from: top, control: CGPoint(x: (top.x + end.x) / 2, y: g - 5), to: end,
                                  startWidth: 13 * limb, endWidth: 9 * limb)
            let paw = CGPath(ellipseIn: CGRect(x: end.x - pawW * 0.45, y: g - 8, width: pawW, height: 8), transform: nil)
            return (leg, paw)
        }
        let farLeg = foreleg(offset: 7), nearLeg = foreleg(offset: 0)
        // 后腿折在肚子边：一道大腿弧线 + 底下露出的后脚
        let hindPaw = CGRect(x: x0 - 20 * k, y: g - 7, width: pawW * 1.1, height: 7.5)

        // 尾巴从屁股后面长出来：刚趴下时拖在身后、尾尖微翘；蜷到一半顺着屁股垂下来往前收；
        // 睡着时贴着地面绕到身前，尾尖搭在前爪上。尾尖分三段插值，中间往下垂一点，转过来的途中不会打圈；
        // 尾巴下沿不低于地面，不然看着像身子底下的一道边
        let tailRoot = CGPoint(x: x0 - 46 * k, y: g - 14)
        let flick = pose.asleep ? sin(pose.time * 0.9) * 1.5 : sin(pose.time * 2.4) * 3
        let behind = CGPoint(x: x0 - 84, y: g - 14 + flick), tucked = CGPoint(x: x0 - 8 * k, y: g - 6)
        let wrapped = CGPoint(x: x0 + 31 * k, y: g - 10 + flick * 0.5)
        let half = min(1, c * 2), rest = max(0, c * 2 - 1)
        let tailEnd = rest > 0
            ? CGPoint(x: tucked.x + (wrapped.x - tucked.x) * rest, y: tucked.y + (wrapped.y - tucked.y) * rest)
            : CGPoint(x: behind.x + (tucked.x - behind.x) * half, y: behind.y + (tucked.y - behind.y) * half)
        let sag: CGFloat = 8
        let tailC1 = CGPoint(x: tailRoot.x + (tailEnd.x - tailRoot.x) * 0.3, y: tailRoot.y + (tailEnd.y - tailRoot.y) * 0.3 + sag)
        let tailC2 = CGPoint(x: tailRoot.x + (tailEnd.x - tailRoot.x) * 0.7, y: tailRoot.y + (tailEnd.y - tailRoot.y) * 0.7 + sag)
        let tail = CGMutablePath()
        tail.move(to: tailRoot)
        tail.addCurve(to: tailEnd, control1: tailC1, control2: tailC2)
        let tailShape = tail.copy(strokingWithWidth: 9 * CGFloat(pet?.shape.tailWidth ?? 1),
                                  lineCap: .round, lineJoin: .round, miterLimit: 10)

        ctx.setFillColor(HexColor.mix(pal.legs, .black, 0.16).cgColor)
        ctx.addPath(farLeg.limb); ctx.fillPath()
        ctx.setFillColor(HexColor.mix(pal.paws, .black, 0.16).cgColor)
        ctx.addPath(farLeg.paw); ctx.fillPath()
        strokeOuterOutline(in: ctx, [farLeg.limb, farLeg.paw], color: pal.outline, width: 1.2,
                           alsoOutside: [body, nearLeg.limb, nearLeg.paw])

        // 身子 + 花纹
        ctx.setFillColor(pal.body.cgColor)
        ctx.addPath(body); ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(body); ctx.clip()
        if let back = pal.back {
            // 双色：背上一大块色斑，胸口和肚子是白的
            ctx.setFillColor(back.cgColor)
            ctx.fillEllipse(in: CGRect(x: box.minX - 8, y: box.minY - 10, width: box.width * 0.9, height: h * 0.86))
        }
        if let calico = pal.calico {
            ctx.setFillColor(calico.cgColor)
            ctx.fillEllipse(in: CGRect(x: x0 - 16 * k, y: box.minY - 2, width: 22, height: 17))
        }
        if let belly = pal.belly {
            ctx.setFillColor(belly.cgColor)
            ctx.fillEllipse(in: CGRect(x: x0 - 8 * k, y: g - h * 0.46, width: 50 * k, height: h * 0.7))
        }
        if let stripe = pal.stripe {
            // 背上一道道弧形条纹，跟着身子的弧度
            ctx.setStrokeColor(stripe.cgColor); ctx.setLineWidth(3); ctx.setLineCap(.round)
            for i in 0..<4 {
                let x = x0 + (-36 + CGFloat(i) * 13) * k
                ctx.move(to: CGPoint(x: x - 3, y: g - h - 2))
                ctx.addQuadCurve(to: CGPoint(x: x + 1, y: g - h * 0.62), control: CGPoint(x: x + 4, y: g - h * 0.86))
            }
            ctx.strokePath()
        }
        // 折起来的后大腿：一道淡淡的弧线
        ctx.setStrokeColor(pal.outline.withAlphaComponent(0.35).cgColor)
        ctx.setLineWidth(1.1)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: x0 - 36 * k, y: g - h * 0.60))
        ctx.addQuadCurve(to: CGPoint(x: x0 - 10 * k, y: g - 2), control: CGPoint(x: x0 - 12 * k, y: g - h * 0.66))
        ctx.strokePath()
        ctx.restoreGState()

        // 后脚、近侧前腿；身子和前腿合起来只描外轮廓，前爪上两道趾缝
        ctx.setFillColor(pal.paws.cgColor)
        ctx.fillEllipse(in: hindPaw)
        ctx.setFillColor(pal.legs.cgColor)
        ctx.addPath(nearLeg.limb); ctx.fillPath()
        ctx.setFillColor(pal.paws.cgColor)
        ctx.addPath(nearLeg.paw); ctx.fillPath()
        ctx.setStrokeColor(pal.outline.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(1.1)
        ctx.addArc(center: CGPoint(x: hindPaw.midX, y: hindPaw.maxY), radius: hindPaw.width * 0.5,
                   startAngle: .pi * 1.08, endAngle: .pi * 1.92, clockwise: false)
        ctx.strokePath()
        strokeOuterOutline(in: ctx, [body, nearLeg.limb, nearLeg.paw], color: pal.outline, width: 1.5, alsoOutside: [tailShape])
        let toes = nearLeg.paw.boundingBox
        ctx.setStrokeColor(pal.outline.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(0.9)
        for dx: CGFloat in [0.45, 0.7] {
            ctx.move(to: CGPoint(x: toes.minX + toes.width * dx, y: toes.maxY - 0.5))
            ctx.addLine(to: CGPoint(x: toes.minX + toes.width * dx, y: toes.maxY - 3.4))
        }
        ctx.strokePath()

        // 项圈 / 围巾：从脑后绕到下巴底下，头画在上面压住上沿
        let head = curledHeadCenter(curl: c)
        let r = walkerHeadRadius()
        let headY = head.y + breathe * 0.8
        let chinY = headY + walkerChinDrop(r: r)
        let neckBack = CGPoint(x: head.x - r * mix(0.80, 0.72), y: chinY - r * mix(0.50, 0.36))
        let neckFront = CGPoint(x: head.x + r * 0.22, y: min(g - 9, chinY + 2))
        let neckControl = CGPoint(x: (neckBack.x + neckFront.x) / 2, y: min(g - 6, max(neckBack.y, neckFront.y) + 5))
        let scarfTailEnd = CGPoint(x: neckBack.x - 10, y: min(g - 8, neckBack.y + 13))
        let scarfTailControl = CGPoint(x: neckBack.x - 5, y: neckBack.y + 7)
        drawWalkerNeckAccessory(in: ctx, back: neckBack, front: neckFront, control: neckControl,
                                bellT: 0.82, tailEnd: scarfTailEnd, tailControl: scarfTailControl,
                                pose: pose, rBlend: 0, mBlend: 0)
        let bodyCTM = ctx.ctm
        ctx.saveGState()
        ctx.translateBy(x: head.x, y: headY)
        ctx.rotate(by: mix(0.04, 0.16))
        drawWalkerHead(in: ctx, center: .zero, pose: pose, pal: pal, lookDown: false, fuse: [body], fuseCTM: bodyCTM)
        ctx.restoreGState()

        // 尾巴最后画：睡着时绕到身前盖住后脚和前爪；尾巴根和身子之间不描线
        ctx.setFillColor(pal.tail.cgColor)
        ctx.addPath(tailShape); ctx.fillPath()
        drawTailBands(in: ctx, tail: tailShape, from: tailRoot, tailC1, tailC2, to: tailEnd, color: pal.tailBand)
        ctx.saveGState()
        ctx.addRect(CGRect(x: -500, y: -500, width: 1200, height: 1200))
        ctx.addEllipse(in: CGRect(x: tailRoot.x - 11, y: tailRoot.y - 11, width: 22, height: 22))
        ctx.clip(using: .evenOdd)
        ctx.setStrokeColor(pal.outline.cgColor)
        ctx.setLineWidth(1.4)
        ctx.addPath(tailShape); ctx.strokePath()
        ctx.restoreGState()
    }

    /// 睡着时从头顶飘出来的 z：一个接一个往上飘、慢慢变大再淡掉
    private static func drawSleepZs(in ctx: CGContext, from origin: CGPoint, facing: CGFloat, time: CGFloat) {
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        for i in 0..<3 {
            let phase = (time * 0.32 + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
            let size = 5 + phase * 6
            let center = CGPoint(x: origin.x + facing * (4 + phase * 22), y: origin.y - phase * 40)
            let alpha = sin(phase * .pi)
            let z = CGMutablePath()
            z.move(to: CGPoint(x: center.x - size / 2, y: center.y - size / 2))
            z.addLine(to: CGPoint(x: center.x + size / 2, y: center.y - size / 2))
            z.addLine(to: CGPoint(x: center.x - size / 2, y: center.y + size / 2))
            z.addLine(to: CGPoint(x: center.x + size / 2, y: center.y + size / 2))
            // 白边 + 蓝灰字：浅色、深色桌面上都看得清
            ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.85 * alpha).cgColor)
            ctx.setLineWidth(3.6)
            ctx.addPath(z); ctx.strokePath()
            ctx.setStrokeColor(rgb(0x5B6E93, alpha).cgColor)
            ctx.setLineWidth(1.7)
            ctx.addPath(z); ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // MARK: Focus Tomato

    /// 番茄计时器的中心 x（画布坐标，朝右时在鼻尖前面）
    static let focusTomatoX: CGFloat = 157

    /// 番茄形状的厨房计时器：红番茄 + 绿叶蒂，正面一个小表盘，红色扇形是还剩的时间（从 12 点顺时针）。
    /// appear 0...1：小猫趴下时番茄从地上「冒」出来（缩放），醒来时收回去
    private static func drawFocusTomato(in ctx: CGContext, centerX: CGFloat, groundY: CGFloat, left: CGFloat,
                                        appear: CGFloat) {
        let grow = max(0, min(1, appear))
        guard grow > 0.02 else { return }
        ctx.saveGState()
        // 以番茄底边中点为原点
        ctx.translateBy(x: centerX, y: groundY)
        ctx.scaleBy(x: grow, y: grow)
        ctx.setFillColor(NSColor(calibratedWhite: 0, alpha: 0.14).cgColor)
        ctx.fillEllipse(in: CGRect(x: -14, y: -3, width: 28, height: 6))
        drawTomatoBody(in: ctx)
        drawTomatoLeaves(in: ctx)
        drawTomatoDial(in: ctx, center: CGPoint(x: 0, y: -11), radius: 6.4, left: left)
        ctx.restoreGState()
    }

    /// 番茄身子：扁圆，底下暗一点，左上一抹高光
    private static func drawTomatoBody(in ctx: CGContext) {
        let bodyPath = CGPath(ellipseIn: CGRect(x: -13, y: -22, width: 26, height: 21), transform: nil)
        ctx.setFillColor(rgb(0xE5483B).cgColor)
        ctx.addPath(bodyPath)
        ctx.fillPath()
        ctx.saveGState()
        ctx.addPath(bodyPath)
        ctx.clip()
        ctx.setFillColor(rgb(0xB92F25, 0.55).cgColor)
        ctx.fillEllipse(in: CGRect(x: -16, y: -9, width: 32, height: 14))
        ctx.restoreGState()
        ctx.setFillColor(NSColor(calibratedWhite: 1, alpha: 0.45).cgColor)
        ctx.fillEllipse(in: CGRect(x: -10, y: -19, width: 7, height: 4))
        ctx.setStrokeColor(rgb(0x8E2A22).cgColor)
        ctx.setLineWidth(1.1)
        ctx.addPath(bodyPath)
        ctx.strokePath()
    }

    /// 叶蒂：五片小叶子 + 一根短梗
    private static func drawTomatoLeaves(in ctx: CGContext) {
        ctx.setFillColor(rgb(0x4E9A3A).cgColor)
        for index in 0..<5 {
            let angle = -CGFloat.pi / 2 + CGFloat(index - 2) * 0.62
            let tip = CGPoint(x: cos(angle) * 7, y: -22 + sin(angle) * 3.2 + 2.4)
            let leaf = CGMutablePath()
            leaf.move(to: CGPoint(x: -1.6, y: -21.5))
            leaf.addQuadCurve(to: tip, control: CGPoint(x: tip.x * 0.4 - 1.5, y: tip.y - 2))
            leaf.addQuadCurve(to: CGPoint(x: 1.6, y: -21.5), control: CGPoint(x: tip.x * 0.4 + 1.5, y: tip.y + 1))
            ctx.addPath(leaf)
        }
        ctx.fillPath()
        ctx.setStrokeColor(rgb(0x3D7A2C).cgColor)
        ctx.setLineWidth(1.6)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 0, y: -22))
        ctx.addLine(to: CGPoint(x: 0.8, y: -26))
        ctx.strokePath()
    }

    /// 表盘：米白底 + 红色扇形（还剩多少）
    private static func drawTomatoDial(in ctx: CGContext, center: CGPoint, radius: CGFloat, left: CGFloat) {
        let face = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        ctx.setFillColor(rgb(0xFFF6E8).cgColor)
        ctx.fillEllipse(in: face)
        let fraction = max(0, min(1, left))
        if fraction > 0.005 {
            // 画布 y 向下：从 12 点（-π/2）往顺时针走就是角度增大
            let start = -CGFloat.pi / 2
            ctx.move(to: center)
            ctx.addArc(center: center, radius: radius - 1.2, startAngle: start, endAngle: start + fraction * 2 * .pi,
                       clockwise: false)
            ctx.closePath()
            ctx.setFillColor(rgb(0xF07A6E).cgColor)
            ctx.fillPath()
        }
        ctx.setStrokeColor(rgb(0x8E2A22).cgColor)
        ctx.setLineWidth(0.9)
        ctx.strokeEllipse(in: face)
    }

    // MARK: Sign

    /// 举牌：木棍立在鼻尖前面，前臂从肩膀自然弯曲向前抬起攥着（在项圈与脑袋下方，朝右）
    static let signStickX: CGFloat = 135
    static let signBoardBottom: CGFloat = 40

    private struct SignArmGeometry {
        let stickBottomY: CGFloat
        let sway: CGFloat
        let armStart: CGPoint
        let armEnd: CGPoint
        let arm: CGPath
        let paw: CGPath
        let pawRect: CGRect
    }

    private static func makeSignGeometry(
        pose: WalkerPose, feet: CGPoint, wk: CGFloat, limb: CGFloat, breathe: CGFloat
    ) -> SignArmGeometry {
        let sway = sin(pose.time * 3) * 2
        let stickBottomY = feet.y - 26
        let gripY = feet.y - 49
        let gripFrac = (stickBottomY - gripY) / (stickBottomY - signBoardBottom)
        let gripX = signStickX + sway * gripFrac
        let armStart = CGPoint(x: feet.x + 1 * wk, y: feet.y - 43 + breathe)
        let armControl = CGPoint(x: feet.x + 15 * wk, y: feet.y - 31 + breathe * 0.5)
        let armEnd = CGPoint(x: gripX - 2.5 * limb, y: gripY)
        let arm = taperedLimb(from: armStart, control: armControl, to: armEnd,
                              startWidth: 11.5 * limb, endWidth: 8.0 * limb)
        let pawW = 12.2 * limb, pawH = 10.2 * limb
        let pawRect = CGRect(x: gripX - pawW * 0.48, y: gripY - pawH * 0.50, width: pawW, height: pawH)
        let paw = CGPath(ellipseIn: pawRect, transform: nil)
        return SignArmGeometry(stickBottomY: stickBottomY, sway: sway, armStart: armStart, armEnd: armEnd,
                               arm: arm, paw: paw, pawRect: pawRect)
    }

    private static func drawSignStick(
        in ctx: CGContext, geo: SignArmGeometry, pal: WalkerPalette, limb: CGFloat,
        fillLimb: (CGPath, CGPoint, CGPoint) -> Void, fillPaw: (CGPath) -> Void
    ) {
        ctx.saveGState()
        ctx.setStrokeColor(rgb(0x8B5A2B).cgColor)
        ctx.setLineWidth(3.2)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: signStickX, y: geo.stickBottomY))
        ctx.addLine(to: CGPoint(x: signStickX + geo.sway, y: signBoardBottom))
        ctx.strokePath()

        fillLimb(geo.arm, geo.armStart, geo.armEnd)
        fillPaw(geo.paw)
        let shoulderBlend = CGPath(ellipseIn: CGRect(x: geo.armStart.x - 10 * limb, y: geo.armStart.y - 10 * limb,
                                                     width: 17 * limb, height: 17 * limb), transform: nil)
        strokeOuterOutline(in: ctx, [geo.arm, geo.paw], color: pal.outline, width: 1.4, alsoOutside: [shoulderBlend])
        ctx.setStrokeColor(pal.outline.withAlphaComponent(0.55).cgColor)
        ctx.setLineWidth(0.85)
        ctx.setLineCap(.round)
        for dy: CGFloat in [0.35, 0.65] {
            let y = geo.pawRect.minY + geo.pawRect.height * dy
            ctx.move(to: CGPoint(x: geo.pawRect.maxX - 0.5, y: y))
            ctx.addQuadCurve(to: CGPoint(x: geo.pawRect.maxX - 3.6, y: y + 0.4),
                             control: CGPoint(x: geo.pawRect.maxX - 2.0, y: y - 0.5))
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawCubGrip(in ctx: CGContext, x: CGFloat, y: CGFloat, side: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: x, y: y)
        ctx.scaleBy(x: side, y: 1)
        ctx.setLineCap(.round)
        let paw = CGMutablePath()
        paw.move(to: CGPoint(x: -8, y: 1))
        paw.addCurve(to: CGPoint(x: 8, y: 1), control1: CGPoint(x: -8, y: -8.4), control2: CGPoint(x: 7, y: -8))
        paw.addCurve(to: CGPoint(x: 3, y: 4.3), control1: CGPoint(x: 8, y: 4.3), control2: CGPoint(x: 5.6, y: 6.2))
        paw.addQuadCurve(to: CGPoint(x: -2.8, y: 4.5), control: CGPoint(x: 0, y: 7))
        paw.addCurve(to: CGPoint(x: -8, y: 1), control1: CGPoint(x: -6, y: 6), control2: CGPoint(x: -8, y: 4))
        paw.closeSubpath()
        ctx.setFillColor(rgb(0x52222A).withAlphaComponent(0.24).cgColor)
        ctx.fillEllipse(in: CGRect(x: -8, y: 1, width: 17, height: 5.5))
        ctx.saveGState()
        ctx.addPath(paw)
        ctx.clip()
        let colors = [0xFFA54F, 0xFFF2D6, 0xFFFBEC, 0xE6B398].map { rgb($0).cgColor } as CFArray
        if let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
            ctx.drawLinearGradient(ramp, start: CGPoint(x: 0, y: -6), end: CGPoint(x: 0, y: 5.6),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }
        ctx.restoreGState()
        ctx.setStrokeColor(rgb(0x5B302C).cgColor)
        ctx.setLineWidth(0.72)
        ctx.addPath(paw)
        for x: CGFloat in [-2.8, 3] {
            ctx.move(to: CGPoint(x: x, y: 4.4))
            ctx.addQuadCurve(to: CGPoint(x: x - 0.4, y: 0.2), control: CGPoint(x: x + 0.4, y: 2))
        }
        ctx.strokePath()
    }

    private static func drawSignBoard(in ctx: CGContext, pose: WalkerPose) {
        guard !pose.signLines.isEmpty else { return }
        // 第一行粗体，后面的小字（送信时信的内容占两行）
        let fonts: [NSFont] = [.systemFont(ofSize: 10.5, weight: .bold), .systemFont(ofSize: 9, weight: .medium),
                               .systemFont(ofSize: 9, weight: .medium)]
        let colors: [NSColor] = [rgb(0x3A2A1A), rgb(0x7A6A5A), rgb(0x7A6A5A)]
        let lines = pose.signLines.prefix(3).enumerated().map { i, text in
            PaperArt.attributed(string: text, attributes: [.font: fonts[i], .foregroundColor: colors[i]])
        }
        let skin = VectorCatSkin(petID: pet?.id)
        let held = pet?.id == XiaoheiVector.petID || skin != nil
        let inset: CGFloat = held ? 25 : 8
        let width = min(walkerCanvas.width - (held ? 22 : 8),max(held ? 76 : 0,(lines.map { $0.size().width }.max() ?? 0) + inset*2))
        let height = lines.reduce(8) { $0 + $1.size().height }
        let stickX = held ? walkerFeet.x : (pose.facing < 0 ? walkerCanvas.width - signStickX : signStickX)
        let centerX = min(max(stickX, width / 2 + 4), walkerCanvas.width - width / 2 - 4)
        let top = held ? min(138,walkerFeet.y-height+1) : max(2, signBoardBottom - height)
        let signY = skin != nil ? min(walkerFeet.y - height, 141 - height * 0.47) : top
        let board = CGRect(x:centerX-width/2,y:signY,width:width,height:height)
        ctx.saveGState()
        // 以木棍顶端为轴轻轻晃
        let pivot = CGPoint(x: stickX, y: held ? board.midY : signBoardBottom)
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: sin(pose.time * 3) * 0.04)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)
        let path = CGPath(roundedRect: board, cornerWidth: 5, cornerHeight: 5, transform: nil)
        let shadow = NSColor(calibratedWhite: 0, alpha: 0.25).cgColor
        ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3, color: shadow)
        ctx.setFillColor(rgb(held ? 0xDCE2B7 : 0xFFF6E2).cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        let grip = skin != nil ? rgb(skin == .calico ? 0xEDD4C3 : 0x573038).cgColor : XiaoheiArtwork.coat
        ctx.setStrokeColor(held ? grip : rgb(0x8B5A2B).cgColor)
        ctx.setLineWidth(1.6)
        ctx.addPath(path)
        ctx.strokePath()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        if skin == .tiger {
            // Curl the paws around the top rail within the text insets. Both
            // follow the board's rotation, including the mirrored pose.
            for side: CGFloat in [-1, 1] {
                let offset = min(25, board.width / 2 - 11)
                drawCubGrip(in: ctx, x: board.midX + side * offset, y: board.minY - 1.5, side: side)
            }
        } else if held {
            ctx.setFillColor(grip)
            for x in [board.minX,board.maxX] {
                ctx.fillEllipse(in:CGRect(x:x-8,y:board.minY+1,width:16,height:18))
            }
        }
        var y = board.minY + 4
        for line in lines {
            let size = line.size()
            ctx.saveGState()
            let fit = held ? min(1,(width - 22)/max(1,size.width)) : 1
            ctx.translateBy(x:board.midX-size.width*fit/2,y:y)
            ctx.scaleBy(x:fit,y:1)
            line.draw(at:.zero)
            ctx.restoreGState()
            y += size.height
        }
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    // MARK: Visitor Co-op Overlays

    /// 侧身小猫的迷你耳机（随转身朝向连续过渡：正脸时双耳罩，3/4 时弯梁 + 近侧耳罩）
    static func drawSideHeadphones(in ctx: CGContext, r: CGFloat, accent: NSColor, yaw: CGFloat = 1) {
        let a = abs(yaw)
        let dir: CGFloat = yaw >= 0 ? 1 : -1
        ctx.saveGState()
        if a < 0.65 {
            // 正脸对称双耳罩 + 头顶弧线
            let frontAlpha = 1 - a / 0.65
            ctx.setAlpha(frontAlpha)
            let band = CGMutablePath()
            band.move(to: CGPoint(x: -r * 1.01, y: -r * 0.06))
            band.addQuadCurve(to: CGPoint(x: r * 1.01, y: -r * 0.06),
                              control: CGPoint(x: 0, y: -r * 1.10))
            ctx.setStrokeColor(rgb(0x23252C).cgColor)
            ctx.setLineWidth(3.0)
            ctx.setLineCap(.round)
            ctx.addPath(band)
            ctx.strokePath()
            for side: CGFloat in [-1, 1] {
                let cupRect = CGRect(x: side * r * 1.03 - r * 0.17, y: -r * 0.24, width: r * 0.34, height: r * 0.52)
                let cup = CGPath(roundedRect: cupRect, cornerWidth: r * 0.16, cornerHeight: r * 0.16, transform: nil)
                ctx.setFillColor(rgb(0x23252C).cgColor)
                ctx.addPath(cup); ctx.fillPath()
                ctx.setStrokeColor(accent.withAlphaComponent(0.9).cgColor)
                ctx.setLineWidth(1.2)
                ctx.addPath(cup); ctx.strokePath()
            }
        }
        if a > 0.2 {
            ctx.setAlpha(min(1, (a - 0.2) / 0.5))
            let cupX = -r * 0.68 * dir
            let band = CGMutablePath()
            band.move(to: CGPoint(x: cupX, y: -r * 0.05))
            band.addQuadCurve(to: CGPoint(x: r * 0.20 * dir, y: -r * 0.80),
                              control: CGPoint(x: -r * 0.42 * dir, y: -r * 0.98))
            ctx.setStrokeColor(rgb(0x23252C).cgColor)
            ctx.setLineWidth(3.2)
            ctx.setLineCap(.round)
            ctx.addPath(band)
            ctx.strokePath()

            let cupRect = CGRect(x: cupX - r * 0.21, y: -r * 0.24, width: r * 0.42, height: r * 0.56)
            let cup = CGPath(roundedRect: cupRect, cornerWidth: r * 0.21, cornerHeight: r * 0.21, transform: nil)
            ctx.setFillColor(rgb(0x23252C).cgColor)
            ctx.addPath(cup); ctx.fillPath()
            ctx.setStrokeColor(accent.withAlphaComponent(0.9).cgColor)
            ctx.setLineWidth(1.3)
            ctx.addPath(cup); ctx.strokePath()
            ctx.setFillColor(rgb(0x3A3F4B).cgColor)
            ctx.fillEllipse(in: cupRect.insetBy(dx: r * 0.09, dy: r * 0.11))
        }
        ctx.restoreGState()
    }

    /// 客人猫吃小鱼干：小鱼干从上方掉进胸前，分三口啃完 + 碎渣 + 满足爱心
    private static func drawVisitorFishOverlay(in ctx: CGContext, pose: WalkerPose, age: CGFloat, contact: CGPoint? = nil) {
        let localHoldX = walkerFeet.x + 26
        let mouth = contact ?? (pet?.id == XiaoheiVector.petID ? XiaoheiRig.state(pose).mouthPoint : nil)
        let holdX = mouth?.x ?? (pose.facing < 0 ? walkerCanvas.width - localHoldX : localHoldX)
        let holdY = (mouth?.y).map {$0+4} ?? (walkerFeet.y - 54)
        let fall: CGFloat = 0.45
        let fishY: CGFloat
        if age < fall {
            let t = age / fall, c: CGFloat = 1.6
            let e = 1 + (c + 1) * pow(t - 1, 3) + c * pow(t - 1, 2)
            fishY = 26 + (holdY - 26) * e
        } else {
            fishY = holdY
        }
        let bites: Int = age >= 2.65 ? 3 : (age >= 1.95 ? 2 : (age >= 1.25 ? 1 : 0))
        drawFish(in: ctx, at: CGPoint(x: holdX, y: fishY), bites: bites, scale: 0.92,
                 angle: pose.facing < 0 ? 0.12 : -0.12, flipX: pose.facing < 0)

        for (biteIndex, biteTime) in ([1.25, 1.95, 2.65] as [CGFloat]).enumerated() {
            let dt = age - biteTime
            guard dt >= 0, dt < 0.45 else { continue }
            let alpha = max(0, 1 - dt / 0.45)
            ctx.saveGState()
            ctx.setFillColor(rgb(0xF6C358, alpha).cgColor)
            for j in 0..<4 {
                let seed = CGFloat(biteIndex * 4 + j)
                let vx = cos(seed * 2.1) * 26
                let vy = -16 + sin(seed * 1.7) * 10
                let px = holdX + vx * dt
                let py = holdY + vy * dt + 180 * dt * dt
                ctx.fillEllipse(in: CGRect(x: px - 1.8, y: py - 1.8, width: 3.6, height: 3.6))
            }
            ctx.restoreGState()
        }

        let total = CGFloat(VisitorReaction.duration(of: .feed))
        if age >= 2.70, age < total {
            let p = (age - 2.70) / max(0.1, total - 2.70)
            let alpha = sin(min(1, p) * .pi)
            let headX = walkerFeet.x + pose.facing * 24
            drawSmallHeart(in: ctx, at: CGPoint(x: headX, y: 76 - p * 18), size: 9, alpha: alpha)
        }
    }

    /// 悬停撸客猫时从头顶飘起的爱心
    private static func drawVisitorPetHearts(in ctx: CGContext, pose: WalkerPose) {
        let headX = walkerFeet.x + pose.facing * 12
        let baseY: CGFloat = pose.pose == .curl ? 112 : 66
        for i in 0..<2 {
            let phase = (pose.time * 0.75 + CGFloat(i) * 0.5).truncatingRemainder(dividingBy: 1)
            let x = headX + (i == 0 ? -12 : 12) + sin(phase * .pi * 2) * 3
            let y = baseY - phase * 24
            let alpha = sin(phase * .pi) * min(1, pose.petting)
            drawSmallHeart(in: ctx, at: CGPoint(x: x, y: y), size: 7.5 + phase * 2, alpha: alpha)
        }
    }

    /// 听歌时从头顶飘起的小音符
    private static func drawVisitorMusicNotes(in ctx: CGContext, pose: WalkerPose, color: NSColor) {
        let headX = walkerFeet.x + pose.facing * 10
        let glyphs = ["♪", "♫"]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        for i in 0..<2 {
            let phase = (pose.time * 0.52 + CGFloat(i) * 0.5).truncatingRemainder(dividingBy: 1)
            let alpha = sin(phase * .pi) * 0.9
            guard alpha > 0.04 else { continue }
            let x = headX + (i == 0 ? -16 : 16) + sin(phase * .pi * 2) * 4
            let y = 62 - phase * 24
            let str = PaperArt.attributed(
                string: glyphs[i],
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11 + phase * 2, weight: .bold),
                    .foregroundColor: color.withAlphaComponent(alpha)
                ]
            )
            str.draw(at: CGPoint(x: x, y: y))
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func drawSmallHeart(in ctx: CGContext, at center: CGPoint, size: CGFloat, alpha: CGFloat) {
        guard alpha > 0.02 else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        let s = size / 10
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: 3.5 * s))
        p.addCurve(to: CGPoint(x: -5 * s, y: -1.5 * s),
                   control1: CGPoint(x: -3.5 * s, y: 1.5 * s),
                   control2: CGPoint(x: -5 * s, y: -0.2 * s))
        p.addArc(center: CGPoint(x: -2.5 * s, y: -2 * s), radius: 2.5 * s,
                 startAngle: .pi, endAngle: 0, clockwise: false)
        p.addArc(center: CGPoint(x: 2.5 * s, y: -2 * s), radius: 2.5 * s,
                 startAngle: .pi, endAngle: 0, clockwise: false)
        p.addCurve(to: CGPoint(x: 0, y: 3.5 * s),
                   control1: CGPoint(x: 5 * s, y: -0.2 * s),
                   control2: CGPoint(x: 3.5 * s, y: 1.5 * s))
        p.closeSubpath()
        ctx.setFillColor(rgb(0xFF6B9E, alpha).cgColor)
        ctx.addPath(p)
        ctx.fillPath()
        ctx.restoreGState()
    }
}

// Original-film-reference artwork. Cache decoded/cropped atlas cells once, never on the 60fps path.
enum XiaoheiSprites {
    struct Frame { let image: CGImage; let origin: CGPoint }
    static let human = load("xiaohei-human-v2", rects: [
        CGRect(x:146,y:17,width:268,height:484), CGRect(x:627,y:20,width:267,height:480),
        CGRect(x:1108,y:21,width:266,height:480), CGRect(x:147,y:532,width:267,height:481),
        CGRect(x:627,y:532,width:267,height:481), CGRect(x:1107,y:528,width:268,height:485)
    ], origins: Array(repeating:.zero,count:6))
    static let cat = load("xiaohei-cat-v2", rects: [
        CGRect(x:13,y:100,width:295,height:239), CGRect(x:324,y:102,width:296,height:237),
        CGRect(x:637,y:103,width:294,height:237), CGRect(x:950,y:104,width:297,height:240),
        CGRect(x:11,y:525,width:294,height:236), CGRect(x:324,y:530,width:295,height:221),
        CGRect(x:638,y:525,width:293,height:210), CGRect(x:950,y:534,width:296,height:223),
        CGRect(x:37,y:931,width:247,height:250), CGRect(x:322,y:993,width:273,height:189),
        CGRect(x:635,y:986,width:288,height:193), CGRect(x:950,y:923,width:296,height:225)
    ], origins: [CGPoint(x:145,y:237),CGPoint(x:148,y:235),CGPoint(x:148,y:235),CGPoint(x:148,y:238),
                  CGPoint(x:147,y:234),CGPoint(x:148,y:219),CGPoint(x:147,y:208),CGPoint(x:148,y:221),
                  CGPoint(x:121,y:248),CGPoint(x:150,y:187),CGPoint(x:150,y:191),CGPoint(x:148,y:223)])
    static var available: Bool { human.count == 6 && cat.count == 12 }

    private static func load(_ name: String, rects: [CGRect], origins: [CGPoint]) -> [Frame] {
        var roots = [URL]()
        if let root = Bundle.main.resourceURL { roots.append(root.appendingPathComponent("characters")) }
        // Standalone test executables keep their fixtures beside the executable.
        let executable = URL(fileURLWithPath:CommandLine.arguments[0]).standardizedFileURL
        roots.append(executable.deletingLastPathComponent().appendingPathComponent("Resources/characters"))
        for root in roots {
            guard let ns = NSImage(contentsOf:root.appendingPathComponent(name+".png")),
                  let image = ns.cgImage(forProposedRect:nil,context:nil,hints:nil) else { continue }
            let frames = zip(rects,origins).compactMap { rect, origin -> Frame? in
                guard let cropped = image.cropping(to:rect) else { return nil }
                return Frame(image:cropped,origin:origin)
            }
            if frames.count == rects.count { return frames }
        }
        return []
    }

    static func draw(_ image: CGImage, in ctx: CGContext, rect: CGRect) {
        ctx.saveGState(); ctx.interpolationQuality = .high
        ctx.translateBy(x:rect.minX,y:rect.maxY);ctx.scaleBy(x:1,y:-1)
        ctx.draw(image,in:CGRect(origin:.zero,size:rect.size));ctx.restoreGState()
    }

    static func humanFrame(_ p: CatPhysics) -> Int {
        if p.effectiveEyeClosure > 0.7 { return 4 }
        if p.leftPawTyping || p.rightPawTyping {
            let phase = Int(p.time * 12) % 6
            return [0,1,0,2,3,0][phase]
        }
        let handReach = hypot(p.leftPaw.point.x-CatPhysics.leftPawRest.x,p.leftPaw.point.y-CatPhysics.leftPawRest.y)
        if handReach > 8 && !p.leftPawOnMouse { return 3 }
        return p.headYaw.value < -0.4 ? 5 : 0
    }
}
