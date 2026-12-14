import AppKit
import CoreGraphics

// MARK: - 小黑·猫形态（漫游）：纯代码 3D 人偶
//
// 比例照参考图：大圆头占全身一半，两只奶白色的环形大眼几乎铺满脸，绿色内耳的大三角耳，
// 黑色小短身、细腿小爪、细长尾巴贴着地往后甩、尾尖微微上翘；暖棕色描边。
// 模型坐标：原点在两脚中间的地面上，x 朝前（猫头方向）、y 向上、z 指向近侧（观众）。
// 1 个单位 = 漫游画布（190×190）上的 1pt。

enum XiaoheiCat {
    struct Palette {
        var body = xhex(0x111012)
        var bodyLight = xhex(0x2C2A2D)
        var outline = xhex(0x3A2A21)
        var earInner = xhex(0xA8C27C)
        var earInnerShade = xhex(0x8DA864)
        var eyeRing = xhex(0xF2EDD8)
        var eyeRingShade = xhex(0xD9D2B8)
        var eyeHole = xhex(0x0C0B0C)
    }

    /// 给装饰物（帽子、耳机、伤口、叼着的东西）用的位置，画布坐标
    struct Anchors {
        var head: CGPoint
        var headRadius: CGFloat
        var mouth: CGPoint
        var neckBack: CGPoint
        var neckFront: CGPoint
        var nearShoulder: CGPoint
        var headYaw: CGFloat
    }

    // MARK: 形体常量（躯干局部坐标，原点 = 躯干中心）

    static let torsoHeight: CGFloat = 36
    static let headRadii = X3(38.5, 33, 26.5)
    static let headOffset = X3(26, 42, 0)
    static let frontRoot = X3(14, -6, 7)
    static let hindRoot = X3(-18, -6, 7)
    static let legUpper: CGFloat = 16
    static let legLower: CGFloat = 15
    static let camPitch: CGFloat = 0.16
    static let sideYaw: CGFloat = 1.22

    /// 一只脚：地面坐标系里的目标位置；lifted 时爪子翻起来
    struct Foot {
        var p: X3
        var up: CGFloat = 0
        var toePitch: CGFloat = 0
    }

    struct Rig {
        var yaw: CGFloat = .pi / 2
        var lift: CGFloat = 0                 // 整只猫离地
        var torso = X3(0, torsoHeight, 0)     // 躯干中心（地面坐标系，未含 lift）
        var pitch: CGFloat = 0                // 前高后低为正
        var roll: CGFloat = 0
        var spine: CGFloat = 0                // 胸和胯前后拉开（跑步伸展）
        var chestDrop: CGFloat = 0
        var bellyScale: CGFloat = 1
        var haunch: CGFloat = 0               // 坐姿的大腿鼓包
        var loaf: CGFloat = 0                 // 香箱：身子横向变宽变圆
        // 四只脚：近前、远前、近后、远后
        var feet: [Foot] = []
        var walkWeight: CGFloat = 0
        var rootTravel: CGFloat = 0  // 步态中肩胛和髋部跟随脚掌的比例
        var footFrame: [Bool] = [false, false, false, false]   // true = 目标点跟着身体走（抬爪、踢腿）
        var hideNearFront = false
        var tuckLegs: CGFloat = 0             // 香箱：腿收进肚子底下
        var headYaw: CGFloat = 0.42
        var headPitch: CGFloat = 0            // 低头为正
        var headRoll: CGFloat = 0
        var headShift = X3(0, 0, 0)
        var tailLift: CGFloat = 0
        var tailSway: CGFloat = 0
        var tailWrap: CGFloat = 0             // 坐 / 睡时尾巴绕到身前
        var wrapCurve: [X3] = []              // 绕到身前的尾巴形状（地面坐标，三次贝塞尔四个控制点）
        var headphones = false
        var eyeClose: CGFloat = 0
        var happy = false
        var hole: CGFloat = 1                 // 黑瞳孔区域大小（盯上光标时放大）
        var gaze = CGPoint.zero
        var earBack: CGFloat = 0
        var earTwitch: CGFloat = 0
        var squint = false
    }

    // MARK: - 姿态解算

    static func rig(for pose: CatRenderer.WalkerPose, profile: CGFloat, headYawLocal: CGFloat) -> Rig {
        var r = Rig()
        let t = pose.time
        let breathe = sin(t * 2.1)
        r.yaw = max(0, min(1, profile)) * sideYaw
        r.headYaw = headYawLocal * 0.26
        r.feet = standingFeet()
        r.torso.y += breathe * 0.5
        r.tailSway = sin(t * 1.7) * 0.5
        r.tailLift = 0.15 + sin(t * 1.3) * 0.12
        r.eyeClose = pose.blink ? 1 : 0
        r.hole = pose.hunting ? 1.35 : 1
        r.gaze = CGPoint(x: sin(t * 0.37) * 0.25, y: -0.1 + sin(t * 0.23) * 0.12)
        r.earTwitch = max(0, sin(t * 0.9) - 0.96) * 12
        if pose.petting > 0.05 { r.happy = true; r.earBack = pose.petting * 0.6 }

        switch pose.pose {
        case .walk, .stalk, .climb, .run, .stand:
            applyGait(&r, pose: pose)
        case .crouch, .wiggle, .land:
            applyCrouch(&r, pose: pose)
        case .air:
            applyAir(&r, pose: pose)
        case .sit, .sign:
            applySit(&r, pose: pose, headYawLocal: headYawLocal)
        case .curl:
            applyCurl(&r, pose: pose)
        case .pawShake:
            applyPawShake(&r, pose: pose)
        case .bodyShake:
            applyBodyShake(&r, pose: pose)
        case .knockTap:
            applyKnock(&r, pose: pose)
        case .kick:
            applyKick(&r, pose: pose)
        case .peek:
            break
        }
        if let beat = pose.musicBeat, pose.pose == .stand || pose.pose == .sit {
            let b = sin(beat)
            r.headRoll += b * 0.12
            r.headPitch += abs(b) * 0.08
            r.roll += b * 0.05
            r.torso.y -= abs(b) * 1.2
            r.tailSway += b * 0.8
        }
        if pose.skidding || (pose.pose == .kick && CatRenderer.kickFocused(pose.kickTime)) { r.squint = true }
        if pose.asleep { r.eyeClose = 1 }
        // 爬窗框时整只猫被转了 90°：头反向转回来，脸保持正立
        if pose.pose == .climb { r.headRoll -= .pi / 2; r.headYaw = 0.1 }
        r.headphones = pose.headphones
        return r
    }

    private static func standingFeet() -> [Foot] {
        [Foot(p: X3(frontRoot.x + 1, 0, frontRoot.z)), Foot(p: X3(frontRoot.x + 3, 0, -frontRoot.z)),
         Foot(p: X3(hindRoot.x - 1, 0, hindRoot.z)), Foot(p: X3(hindRoot.x + 1, 0, -hindRoot.z))]
    }

    /// 支撑期脚掌相对地面静止。摆动期在匀速后移上叠加一整步的前移，
    /// 让离地、触地两端的水平速度连续，竖直速度归零。
    private static func gaitFoot(_ phase: CGFloat, offset: CGFloat, duty: CGFloat, stride: CGFloat,
                                 height: CGFloat) -> (dx: CGFloat, lift: CGFloat, swing: CGFloat, progress: CGFloat) {
        let cycle = phase / (2 * .pi) + offset
        let p = cycle - floor(cycle)
        let swing = max(0, (p - duty) / (1 - duty))
        let arc = sin(.pi * swing)
        let dx = (0.5 * duty - p + xsmooth(swing)) * stride / sin(sideYaw)
        return (dx, height * arc * arc, arc * arc, swing)
    }

    // 足底在屏幕上要抵消整个窗口位移。把这段位移反投影到脚掌所在深度，
    // 近腿和远腿各自计算，转身时仍按身体朝向自然缩短。
    private static func plantedStep(_ dx: CGFloat, foot: X3, axes: XRot) -> CGFloat {
        let camera = XCamera(origin: .zero)
        let center = axes * (foot + X3(2.4, 3.2, 0))
        let screenX = camera.project(center).x + dx * axes.c0.x
        return dx * (camera.focal - center.z) * axes.c0.x /
            max(1, camera.focal * axes.c0.x + screenX * axes.c0.z)
    }

    private static func applyGait(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        let phase = pose.phase
        let stalk = pose.pose == .stalk
        let climb = pose.pose == .climb
        // 攀爬按沿墙位移推进相位，水平速度对应的 moveBlend 此时会降至零。
        let move: CGFloat = climb ? 1 : (pose.moveBlend ?? (pose.pose == .stand ? 0 : 1))
        let run: CGFloat = climb || stalk ? 0 : (pose.runBlend ?? (pose.pose == .run ? 1 : 0))
        let walkStride = climb ? RoamDirector.climbStride : (stalk ? RoamDirector.creepStride : RoamDirector.walkStride)
        r.walkWeight = pose.pose == .walk ? move * (1 - run) : 0
        let axes = XRot.x(camPitch) * XRot.y(r.yaw - .pi / 2)
        let walkOffsets: [CGFloat] = [0, 0.5, 0.22, 0.72]
        let runOffsets: [CGFloat] = [0, 0.08, 0.5, 0.58]
        for i in 0..<4 {
            let w = gaitFoot(phase, offset: walkOffsets[i], duty: 0.60, stride: walkStride, height: stalk ? 4 : 7)
            let g = gaitFoot(phase, offset: runOffsets[i], duty: 0.35, stride: RoamDirector.runStride, height: 12)
            var dx = xmix(w.dx, g.dx, run) * move
            if r.walkWeight > 0 {
                let weight = r.walkWeight * xsmooth(r.yaw / sideYaw)
                dx = xmix(dx, plantedStep(dx, foot: r.feet[i].p, axes: axes), weight)
                // 先收腕，过身体中线后伸平，着地前脚尖略翘。后脚的屈腕更轻。
                let curl: CGFloat = i < 2 ? 0.58 : 0.42
                r.feet[i].toePitch = w.swing * xmix(-curl, 0.24, xsmooth((w.progress - 0.28) / 0.50))
            }
            let lift = xmix(w.lift, g.lift, run) * move
            r.feet[i].p = r.feet[i].p + X3(dx, lift, 0)
            r.feet[i].up = xmix(w.swing, g.swing, run) * move
        }
        r.rootTravel = xmix(0.30, 0.23, run) * move
        let walkBob = -1.4 + 0.85 * cos(phase * 2 - 0.4)
        let runBob = -3.2 + 2.4 * cos(phase + 0.55)
        r.torso.y += xmix(walkBob, runBob, run) * move
        r.pitch += (-cos(phase - 0.8) * 0.10 - 0.02) * run * move
        r.spine = (1 + cos(phase + 0.6) * 5) * run * move
        r.roll += sin(phase) * 0.03 * move * (1 - run)
        r.headPitch += sin(phase * 2) * 0.03 * move - run * move * 0.05
        r.headShift = X3(run * move * 2, -r.pitch * 14 - walkBob * 0.55 * (1 - run) * move, 0)
        r.tailLift = xmix(r.tailLift, 0.35 + sin(phase - 0.7) * 0.15, run * move)
        r.tailSway += sin(phase - 0.55) * 0.6 * move
        if r.walkWeight > 0 {
            // 交替换重心时肩胛与髋部反向起伏，脖子吸收一部分俯仰。
            let nod = sin(2 * phase - 0.9) * 0.032 * r.walkWeight
            r.pitch += nod
            r.headShift.y -= nod * 16
            r.headShift.x += sin(phase * 2 - 0.4) * 0.55 * r.walkWeight
            r.headRoll += sin(phase - 0.45) * 0.022 * r.walkWeight
            r.torso.z += sin(phase - 0.65) * 0.95 * r.walkWeight
            r.tailLift += sin(phase - 1.1) * 0.13 * r.walkWeight
        }
        if stalk {
            r.torso.y -= 7
            r.pitch -= 0.05
            r.headShift = r.headShift + X3(3, -9, 0)
            r.headPitch += 0.1
            r.tailLift = -0.1
            r.earBack = max(r.earBack, -0.25)
        }
        if move > 0 { keepFeetReachable(&r) }
        if !stalk && !climb && pose.musicBeat == nil {
            r.headRoll += sin(pose.time * 0.6) * 0.05 * (1 - move)
        }
    }

    private static func legRoot(_ r: Rig, _ i: Int) -> X3 {
        var root = i < 2 ? frontRoot : hindRoot
        if i % 2 == 1 { root.z = -root.z }
        root.x += i < 2 ? r.spine : -r.spine
        root.x += (r.feet[i].p.x - root.x) * r.rootTravel
        if r.walkWeight > 0 {
            // 抬腿时肩胛前移、髋部后收，给同侧两腿交错腾出空间。
            let swing = r.feet[i].up * r.walkWeight
            root.y += 6 * swing
            root.x += (i < 2 ? 1 : -1) * 5.5 * swing
        }
        return root
    }

    // IK 超出腿长会把着地的爪子拉离地面。先按四条腿的可达高度调整重心，
    // 在极限前的 1.5pt 内平滑过渡，并由颈部抵消一部分垂直位移。
    private static func keepFeetReachable(_ r: inout Rig) {
        let rotation = XRot.z(r.pitch) * XRot.x(r.roll)
        let reach = legUpper + legLower - 0.15
        var height = r.torso.y
        for i in 0..<4 {
            let delta = r.feet[i].p - rotation * legRoot(r, i) - X3(r.torso.x, 0, r.torso.z)
            let vertical = sqrt(max(0, reach * reach - delta.x * delta.x - delta.z * delta.z))
            let limit = delta.y + vertical
            let overlap = max(0, 1.5 - abs(height - limit))
            height = min(height, limit) - overlap * overlap / 6
        }
        r.headShift.y += (r.torso.y - height) * 0.55
        r.torso.y = height
    }

    private static let landingCompression: CGFloat = 0.32

    private static func applyCrouch(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        var amount: CGFloat = 1
        if pose.pose == .land, let p = pose.landProgress {
            // 接触后继续屈腿缓冲，随后完整回到站立高度。
            let initial: CGFloat = pose.skidding ? 0.65 : landingCompression
            amount = xmix(initial, 1, xsmooth(p / 0.26)) * (1 - xsmooth((p - 0.26) / 0.74))
        }
        if pose.pose == .crouch, let p = pose.crouchProgress { amount = xsmooth(p) }
        compress(&r, amount)
        if pose.pose == .land || pose.pose == .crouch {
            r.headRoll += sin(pose.time * 0.6) * 0.05 * (1 - amount) *
                (pose.pose == .land ? xsmooth(pose.landProgress ?? 0) : 1)
        }
        if pose.pose == .wiggle {
            let w = sin(pose.time * 15)
            r.roll += w * 0.09
            r.tailSway += w * 1.4
            r.torso.z += w * 1.6
        }
    }

    private static func compress(_ r: inout Rig, _ amount: CGFloat) {
        r.torso.y -= 11 * amount
        r.pitch -= 0.08 * amount
        r.headShift = X3(4 * amount, -10 * amount, 0)
        r.headPitch += 0.12 * amount
        r.feet[0].p.x += 6 * amount
        r.feet[1].p.x += 7 * amount
        r.feet[2].p.x -= 3 * amount
        r.feet[3].p.x -= 2 * amount
        r.tailLift = xmix(r.tailLift, -0.05, amount)
        r.earBack = xmix(r.earBack, -0.3, amount)
        r.hole = max(r.hole, 1 + 0.25 * amount)
    }

    private static func applyAir(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        let a = max(0, min(1, pose.air))
        let launch = xsmooth(a / 0.24)
        let touch = xsmooth((a - 0.70) / 0.30)
        let free = launch * (1 - touch)
        compress(&r, 1 - launch + landingCompression * touch)
        r.lift = 8 * free
        r.pitch += xmix(0.32, -0.3, xsmooth(a)) * free
        r.spine = 5 * free
        // 腾空目标先从躯干坐标变回地面坐标，再插值，避免切换参考系时脚掌弹跳。
        let rotation = XRot.z(r.pitch) * XRot.x(r.roll)
        let targets = [X3(frontRoot.x + 20 - 6 * a, -16 - 6 * a, frontRoot.z),
                       X3(frontRoot.x + 17 - 6 * a, -14 - 6 * a, -frontRoot.z),
                       X3(hindRoot.x - 22 + 8 * a, -12 - 2 * a, hindRoot.z),
                       X3(hindRoot.x - 19 + 8 * a, -13 - 2 * a, -hindRoot.z)]
        for i in 0..<4 {
            r.feet[i].p = r.feet[i].p.mix(r.torso + rotation * targets[i], free)
            r.feet[i].up = (i < 2 ? 0.4 : 0.8) * free
        }
        r.headShift = r.headShift + X3(2, -2, 0) * free
        r.headPitch += (-0.1 + 0.25 * a) * free
        r.tailLift = xmix(r.tailLift, 0.5 * (1 - a), free)
        r.earBack = xmix(r.earBack, -0.2, free)
    }

    private static func applySit(_ r: inout Rig, pose: CatRenderer.WalkerPose, headYawLocal: CGFloat) {
        let breathe = sin(pose.time * 2.1)
        r.yaw = 0.36
        r.headYaw = headYawLocal * 0.24
        r.torso = X3(-4, 26.5 + breathe * 0.5, 0)
        r.pitch = 0.85
        r.bellyScale = 1.06
        r.haunch = 1
        r.feet = [Foot(p: X3(8, 0, 6)), Foot(p: X3(8, 0, -6)),
                  Foot(p: X3(1, 0, 11)), Foot(p: X3(1, 0, -11))]
        r.tuckLegs = 0
        r.headShift = X3(0, -2, 0)
        r.tailWrap = 1
        r.tailLift = 0
        // 尾巴从屁股后面甩到近侧，贴地往前伸，尾尖翘起来
        r.wrapCurve = [X3(-18, 6, -2), X3(-22, 3, 24), X3(4, 3, 30), X3(16, 9, 27)]
        if pose.pose == .sign { r.hideNearFront = true }
    }

    private static func applyCurl(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        let c = xsmooth(pose.curl)
        let breathe = sin(pose.time * (pose.asleep ? 1.4 : 2.1))
        r.yaw = xmix(1.0, 0.62, c)
        r.headYaw = xmix(0.35, -0.08, c)
        r.torso = X3(-2, 17 + breathe * (pose.asleep ? 1.1 : 0.4), 0)
        r.loaf = 1
        r.tuckLegs = 1
        r.pitch = 0.02
        r.headShift = X3(xmix(0, -4, c), xmix(-8, -23, c), 0)
        r.headPitch = xmix(0.05, 0.38, c)
        r.headRoll = xmix(0, -0.08, c)
        r.tailWrap = c
        r.tailLift = 0
        r.wrapCurve = [X3(-30, 8, 0), X3(-30, 5, 26), X3(4, 5, 30), X3(24, 6, 18)]
        r.feet = [Foot(p: X3(15, 0, 6)), Foot(p: X3(17, 0, -6)),
                  Foot(p: X3(-10, 0, 9)), Foot(p: X3(-8, 0, -9))]
        r.earBack = c * 0.25
        if c > 0.6 || pose.asleep { r.eyeClose = 1 }
    }

    private static func applyPawShake(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        let s = sin(.pi * max(0, min(1, pose.shake)))
        let wob = sin(pose.time * 34) * 3 * s
        r.footFrame[0] = true
        r.feet[0] = Foot(p: X3(frontRoot.x + 14 + wob * 0.4, -13 + 5 * s + wob, frontRoot.z + 1), up: 1)
        r.pitch += 0.05 * s
        r.headPitch += 0.12 * s
        r.headYaw += 0.2 * s
        r.roll -= 0.04 * s
    }

    private static func applyBodyShake(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        let env = sin(.pi * max(0, min(1, pose.shake)))
        let w = sin(pose.time * 32) * env
        r.roll += w * 0.32
        r.headYaw -= w * 0.5
        r.headRoll += w * 0.22
        r.earTwitch += abs(w) * 0.8
        r.tailSway += w * 2
        r.torso.y += abs(w) * 1.5
        r.eyeClose = max(r.eyeClose, env * 0.7)
    }

    private static func applyKnock(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        let tap = max(0, min(1, pose.tap))
        let reach = sin(.pi * min(1, tap * 1.25))
        r.footFrame[0] = true
        r.feet[0] = Foot(p: X3(frontRoot.x + 12 + 14 * reach, -24 + 13 * reach - 4 * sin(.pi * tap * 3) * reach,
                               frontRoot.z), up: 1)
        r.pitch += 0.08 * reach
        r.headPitch += 0.1
        r.headShift = r.headShift + X3(2 * reach, -2 * reach, 0)
    }

    private static func applyKick(_ r: inout Rig, pose: CatRenderer.WalkerPose) {
        let body = CatRenderer.kickBody(pose.kickTime)
        r.pitch -= body.tilt
        r.torso.y -= body.drop
        let rest = torsoHeight + frontRoot.y
        let leg = CatRenderer.kickLegEnd(.zero, groundY: rest, time: pose.kickTime, angle: pose.kickAngle)
        r.footFrame[0] = true
        r.feet[0] = Foot(p: X3(frontRoot.x + leg.end.x, frontRoot.y - leg.end.y, frontRoot.z), up: leg.fold)
    }

    // MARK: - 建模 + 投影

    struct Built {
        var groups: [XGroup]
        var anchors: Anchors
    }

    static func build(_ r: Rig, origin: CGPoint, scale: CGFloat = 1, pal: Palette = Palette()) -> Built {
        let cam = XCamera(origin: origin, scale: scale)
        let line: CGFloat = 1.8
        let world = XFrame(origin: .zero, rot: XRot.x(camPitch))
        let ground = world.child(X3(0, r.lift, 0), XRot.y(r.yaw - .pi / 2))
        let torso = ground.child(r.torso, XRot.z(r.pitch) * XRot.x(r.roll))
        let bodyLook = XLook(fill: pal.body, outline: pal.outline, line: line, light: pal.bodyLight, lightWidth: 1.6)
        var groups: [XGroup] = []

        // 躯干：胸、肚子、胯三块椭球的并集 + 脖子；香箱时横向变宽
        let loafW = 1 + r.loaf * 0.32
        let chest = X3(13 + r.spine, 1 - r.chestDrop, 0)
        let hips = X3(-17 - r.spine, 1, 0)
        var body: [CGPath] = [
            XShape.ellipsoid(cam, center: torso.point(chest), rot: torso.rot,
                             radii: X3(15.5, 15.5, 15.5 * loafW)),
            XShape.ellipsoid(cam, center: torso.point(X3(-2, -1, 0)), rot: torso.rot,
                             radii: X3(24 + r.spine, 14 * r.bellyScale, 13.5 * loafW * r.bellyScale)),
            XShape.ellipsoid(cam, center: torso.point(hips), rot: torso.rot,
                             radii: X3(15, 15, 15 * loafW)),
            XShape.ellipsoid(cam, center: torso.point(X3(20 + r.spine, 13, 0)), rot: torso.rot * XRot.z(-0.5),
                             radii: X3(10, 13, 9.5)),
        ]
        if r.haunch > 0 {
            // 坐着：两条后腿折起来鼓在屁股两边
            for s: CGFloat in [1, -1] {
                body.append(XShape.ellipsoid(cam, center: torso.point(X3(-14, -4, 9 * s)), rot: torso.rot * XRot.z(-0.9),
                                             radii: X3(15 * r.haunch, 10 * r.haunch, 7.5)))
            }
        }
        groups.append(XGroup("body", depth: torso.origin.z, paths: body, look: bodyLook))

        // 四条腿：两节 IK + 小爪子；近侧腿压在身子前面，线条从身子里长出来
        var nearShoulder = cam.project(torso.point(legRoot(r, 0)))
        for i in 0..<4 {
            if i == 0 && r.hideNearFront { continue }
            let front = i < 2
            var root = torso.point(legRoot(r, i))
            if r.tuckLegs > 0 { root = root + world.dir(X3(0, -2 * r.tuckLegs, 0)) }
            let target = r.footFrame[i] ? torso.point(r.feet[i].p) : ground.point(r.feet[i].p)
            let bend = torso.dir(front ? X3(-1, 0.15, 0) : X3(1, 0.1, 0))
            let leg = XShape.ik(root: root, target: target, l1: legUpper, l2: legLower, bend: bend)
            if i == 0 { nearShoulder = cam.project(root) }
            let foot = leg.end
            // 爪子：贴地时平放朝前；抬起时跟着小腿方向翻上来
            let shin = (foot - leg.joint).normalized
            let flat = ground.dir(X3(1, 0, 0))
            let up = max(0, min(1, r.feet[i].up))
            var pawFwd = flat.mix(shin, up * 0.7).normalized
            if r.walkWeight > 0 {
                let angle = r.feet[i].toePitch
                let forward = ground.dir(X3(cos(angle), sin(angle), 0))
                pawFwd = pawFwd.mix(forward, r.walkWeight).normalized
            }
            let pawUp = pawFwd.cross(ground.dir(X3(0, 0, 1))).normalized * -1
            let pawRot = XRot(c0: pawFwd, c1: pawUp, c2: pawFwd.cross(pawUp).normalized * -1)
            let pawCenter = foot + pawFwd * 2.4 + pawUp * 3.2
            var paths = [XShape.capsule(cam, root, 5.0, leg.joint, 4.5),
                         XShape.capsule(cam, leg.joint, 4.5, foot + pawUp * 2, 4.3),
                         XShape.ellipsoid(cam, center: pawCenter, rot: pawRot, radii: X3(6.0, 3.6, 5.0))]
            if r.tuckLegs > 0.5 {
                paths = [XShape.ellipsoid(cam, center: pawCenter, rot: pawRot, radii: X3(6.0, 3.6, 5.0))]
            }
            // 线条只从关节下面一点开始画（不在身子里画出一个圆头）
            let rootS = cam.project(root), jointS = cam.project(leg.joint)
            let clip = halfPlane(from: rootS, toward: jointS, offset: r.tuckLegs > 0.5 ? -40 : 6)
            let depth = root.z + (i % 2 == 0 ? 0.5 : -0.5)
            let toe = pawCenter, toeFwd = pawFwd, toeSide = ground.dir(X3(0, 0, 1))
            let showToes = up < 0.3 && r.tuckLegs < 0.5
            groups.append(XGroup(front ? "front\(i)" : "hind\(i)", depth: depth, paths: paths, look: bodyLook,
                                 clip: clip, after: { ctx in
                // 爪尖两道小缝（爪子贴地时才看得到）
                guard showToes else { return }
                for s: CGFloat in [-1.5, 1.5] {
                    let a = cam.project(toe + toeFwd * 5.0 + toeSide * s + pawUp * 0.4)
                    let b = cam.project(toe + toeFwd * 3.0 + toeSide * s + pawUp * 1.6)
                    let p = CGMutablePath(); p.move(to: a); p.addLine(to: b)
                    XRender.stroke(ctx, p, pal.outline, 1.0)
                }
            }))
        }

        // 尾巴：从屁股后面出发贴地往后甩、尾尖上翘；坐 / 睡时绕到身前
        groups.append(tail(r, cam: cam, world: world, torso: torso, ground: ground, look: bodyLook))

        // 头 + 耳朵 + 五官
        // 头挂在脖子上、始终保持直立（不跟着躯干俯仰一起歪）
        let neck = torso.point(X3(22 + r.spine, 12, 0))
        let headCenter = neck + ground.dir(X3(4, 30, 0) + r.headShift)
        let head = XFrame(origin: headCenter, rot: world.rot * XRot.y(r.headYaw) * XRot.x(r.headPitch) * XRot.z(r.headRoll))
        let headDepth = torso.origin.z + 60
        groups += headGroups(r, cam: cam, head: head, depth: headDepth, pal: pal, line: line)

        let hc = cam.project(headCenter)
        let anchors = Anchors(
            head: hc, headRadius: cam.radius(headRadii.x, at: headCenter),
            mouth: cam.project(XShape.surfacePoint(head: head, radii: headRadii, local: X3(0, -0.62, 0.78))),
            neckBack: cam.project(torso.point(X3(14 + r.spine, 18, 0))),
            neckFront: cam.project(torso.point(X3(28 + r.spine, 9, 0))),
            nearShoulder: nearShoulder, headYaw: r.headYaw)
        return Built(groups: groups, anchors: anchors)
    }

    /// 半平面裁剪：保留从 a 往 b 方向、离 a 超过 offset 的那一侧
    static func halfPlane(from a: CGPoint, toward b: CGPoint, offset: CGFloat) -> CGPath {
        let dx = b.x - a.x, dy = b.y - a.y, l = max(0.001, hypot(dx, dy))
        let ux = dx / l, uy = dy / l, px = -uy, py = ux
        let o = CGPoint(x: a.x + ux * offset, y: a.y + uy * offset)
        let big: CGFloat = 400
        return XShape.polygon([
            CGPoint(x: o.x + px * big, y: o.y + py * big), CGPoint(x: o.x - px * big, y: o.y - py * big),
            CGPoint(x: o.x - px * big + ux * big, y: o.y - py * big + uy * big),
            CGPoint(x: o.x + px * big + ux * big, y: o.y + py * big + uy * big)])
    }

    private static func tail(_ r: Rig, cam: XCamera, world: XFrame, torso: XFrame, ground: XFrame,
                             look: XLook) -> XGroup {
        let n = 11
        var pts: [X3] = [], radii: [CGFloat] = []
        let base = torso.point(X3(-29 - r.spine, 5, 0))
        for i in 0...n {
            let t = CGFloat(i) / CGFloat(n)
            // 甩在身后的形状（地面坐标）：先往后下方垂，贴着地往后伸，尾尖翘起
            let lazyX = -30 - 56 * t - 4 * t * t
            let lazyY = max(6, 34 - 44 * t + 16 * t * t * t + r.tailLift * 22 * t * t)
            let sway = sin(r.tailSway + t * 2.4) * 6 * t * t
            let behind = ground.point(X3(lazyX, lazyY, sway))
            // 绕到身前的形状：每个姿态给一条贴地的贝塞尔曲线，尾尖跟着呼吸轻轻摆
            var wrapped = behind
            if r.wrapCurve.count == 4 {
                let c = r.wrapCurve, u = 1 - t
                let b = c[0] * (u * u * u) + c[1] * (3 * u * u * t) + c[2] * (3 * u * t * t) + c[3] * (t * t * t)
                wrapped = ground.point(b + X3(0, sin(r.tailSway * 0.7) * 2 * t * t, sin(r.tailSway * 0.5) * 1.5 * t * t))
            }
            var p = behind.mix(wrapped, r.tailWrap)
            if i == 0 { p = base }
            else if i == 1 { p = base.mix(p, 0.6) }
            pts.append(p)
            radii.append(5.0 - 1.0 * t)
        }
        let depth = pts.map { $0.z }.reduce(0, +) / CGFloat(pts.count) - (r.tailWrap > 0.5 ? -2 : 3)
        return XGroup("tail", depth: depth, paths: XShape.tube(cam, pts, radii), look: look)
    }

    // MARK: 头

    static func headGroups(_ r: Rig, cam: XCamera, head: XFrame, depth: CGFloat, pal: Palette,
                           line: CGFloat) -> [XGroup] {
        let R = headRadii
        let headPath = XShape.ellipsoid(cam, center: head.origin, rot: head.rot, radii: R)
        let look = XLook(fill: pal.body, outline: pal.outline, line: line, light: pal.bodyLight, lightWidth: 2.0)
        var groups: [XGroup] = []
        // 耳朵：在头顶两侧的大三角耳壳，正面朝前时露出绿色内耳；画在头后面，耳根被头盖住
        for side: CGFloat in [-1, 1] {
            let ear = earShape(r, cam: cam, head: head, side: side, pal: pal)
            let near = head.dir(X3(side, 0, 0)).z
            groups.append(XGroup("ear\(Int(side))", depth: depth - 1 + near * 0.1, paths: [ear.outer],
                                 look: XLook(fill: pal.body, outline: pal.outline, line: line, light: pal.bodyLight,
                                             lightWidth: 1.2),
                                 inside: { ctx in
                if let inner = ear.inner, ear.facing > 0.05 {
                    ctx.saveGState()
                    ctx.setAlpha(min(1, ear.facing * 3))
                    XRender.fill(ctx, inner, pal.earInner)
                    // 内耳靠耳根的一侧压一点暗
                    ctx.addPath(inner); ctx.clip()
                    let b = inner.boundingBoxOfPath
                    ctx.setFillColor(pal.earInnerShade.cgColor)
                    ctx.fill(CGRect(x: b.minX, y: b.maxY - b.height * 0.22, width: b.width, height: b.height * 0.3))
                    ctx.restoreGState()
                    XRender.stroke(ctx, inner, pal.outline.withAlphaComponent(0.9 * min(1, ear.facing * 3)), 1.1)
                }
            }))
        }
        groups.append(XGroup("head", depth: depth, paths: [headPath], look: look, after: { ctx in
            ctx.saveGState()
            ctx.addPath(headPath); ctx.clip()
            drawEyes(r, ctx: ctx, cam: cam, head: head, pal: pal)
            ctx.restoreGState()
        }))
        if r.headphones { groups += headphoneGroups(cam: cam, head: head, depth: depth, line: line) }
        return groups
    }

    /// 小耳机：头梁从头顶两耳之间跨过去，耳罩贴在头部椭球两侧；远侧耳罩被头挡住一半
    static func headphoneGroups(cam: XCamera, head: XFrame, depth: CGFloat, line: CGFloat) -> [XGroup] {
        let R = headRadii
        let dark = XLook(fill: xhex(0x2B2E33), outline: xhex(0x15161A), line: line * 0.8, light: xhex(0x4A4F57), lightWidth: 1.2)
        let accent = xhex(0xA9CB8A)
        var groups: [XGroup] = []
        let band = (0...10).map { i -> X3 in
            let a = CGFloat(i) / 10 * .pi
            return head.point(X3(cos(a) * (R.x + 2.5), 4 + sin(a) * (R.y + 3.5), -3))
        }
        groups.append(XGroup("phonesBand", depth: depth + 0.5, paths: XShape.tube(cam, band, Array(repeating: 2.2, count: band.count)),
                             look: dark))
        for side: CGFloat in [-1, 1] {
            let c = head.point(X3(side * (R.x + 1.5), -1, -1))
            let axis = head.dir(X3(side, 0, 0))
            let u = head.dir(X3(0, 0, 1)), v = head.dir(X3(0, 1, 0))
            let rim = XShape.polygon(XShape.ellipsePoints(center: cam.project(c),
                a: CGVector(dx: (u.x * 8.5) * cam.k(c.z) + axis.x * 0, dy: -(u.y * 8.5) * cam.k(c.z)),
                b: CGVector(dx: v.x * 11 * cam.k(c.z), dy: -v.y * 11 * cam.k(c.z))))
            let outer = XShape.ellipsoid(cam, center: c, rot: head.rot, radii: X3(5, 11, 8.5))
            let facing = axis.z
            let cup = cam.project(c + axis * 4)
            groups.append(XGroup("phonesCup\(Int(side))", depth: depth + (facing > 0 ? 1 : -2), paths: [outer, rim], look: dark,
                                 after: { ctx in
                guard facing > 0.05 else { return }
                let rr = cam.radius(4.6, at: c) * max(0.35, facing)
                ctx.setFillColor(accent.withAlphaComponent(0.9).cgColor)
                ctx.fillEllipse(in: CGRect(x: cup.x - rr * 0.8, y: cup.y - rr, width: rr * 1.6, height: rr * 2))
            }))
        }
        return groups
    }

    struct Ear { var outer: CGPath; var inner: CGPath?; var facing: CGFloat }

    static func earShape(_ r: Rig, cam: XCamera, head: XFrame, side: CGFloat, pal: Palette) -> Ear {
        let R = headRadii
        // 耳根在头顶偏外侧的曲面上
        let anchor = XShape.onEllipsoid(X3(0.64 * side, 0.7, -0.04), R) * 0.9
        var upDir = X3(0.62 * side, 1, -0.08).normalized
        var normal = X3(0.2 * side, 0.2, 1).normalized
        // 抖耳朵 / 往后压：绕耳根的横轴转
        let fold = r.earBack + sin(r.earTwitch) * 0.25 * (side > 0 ? 1 : 0.4)
        let hinge = upDir.cross(normal).normalized
        let rot = XRot.axis(hinge, -fold * 0.9 * side * side)
        upDir = rot * upDir; normal = rot * normal
        let across = upDir.cross(normal).normalized
        let h: CGFloat = 29, w: CGFloat = 19
        // 耳朵外形：底边宽、两侧微鼓、圆尖，尖略往外偏；表面向内微凹（耳窝）
        let outline: [(CGFloat, CGFloat)] = [(-1, 0), (-1.02, 0.28), (-0.9, 0.6), (-0.55, 0.9), (-0.18, 1.0), (0.12, 0.96),
                                             (0.42, 0.72), (0.74, 0.42), (0.98, 0.12), (1, 0), (0.4, -0.12), (-0.4, -0.12)]
        func p(_ s: CGFloat, _ t: CGFloat, inset: CGFloat = 1, lift: CGFloat = 0) -> CGPoint {
            let cup = -(1 - s * s) * (1 - t) * 3.2
            let q = anchor + across * (s * w * inset * side) + upDir * (t * h * inset + (1 - inset) * h * 0.12)
                + normal * (cup + lift)
            return cam.project(head.point(q))
        }
        let outer = XShape.smoothClosed(outline.map { p($0.0, $0.1) })
        let facing = head.dir(normal).z
        let inner = XShape.smoothClosed(outline.filter { $0.1 >= 0 }.map { p($0.0 * 0.9, max(0.12, $0.1), inset: 0.72, lift: 0.6) })
        return Ear(outer: outer, inner: inner, facing: facing)
    }

    /// 两只大环眼：奶白色粗圈、中间是和脸一样黑的大瞳孔区；全部贴在头部椭球上
    static func drawEyes(_ r: Rig, ctx: CGContext, cam: XCamera, head: XFrame, pal: Palette) {
        let R = headRadii
        for side: CGFloat in [-1, 1] {
            let c = XShape.onEllipsoid(X3(0.52 * side, 0.1, 0.85), R)
            let rx: CGFloat = 17.4, ry: CGFloat = 21
            let close = max(0, min(1, r.squint ? max(r.eyeClose, 0.55) : r.eyeClose))
            if r.happy || close > 0.86 {
                // 闭眼：弯弯一道线（开心时往上拱，睡着时往下弯）
                let bow: CGFloat = r.happy ? 1 : -1
                let pts = (0...12).map { i -> CGPoint in
                    let s = CGFloat(i) / 12 * 2 - 1
                    return CGPoint(x: s * rx * 0.78, y: -2 + bow * (1 - s * s) * 6)
                }
                let path = CGMutablePath()
                let proj = pts.map { o -> CGPoint in
                    cam.project(XShape.surfacePoint(head: head, radii: R, local: c + X3(o.x, o.y, 0)))
                }
                path.addLines(between: proj)
                XRender.stroke(ctx, path, pal.eyeRing.withAlphaComponent(0.92), 2.0)
                continue
            }
            let open = 1 - close
            let ring = (0..<48).map { i -> CGPoint in
                let a = CGFloat(i) / 48 * .pi * 2
                return CGPoint(x: cos(a) * rx, y: sin(a) * ry * open - (1 - open) * ry * 0.35)
            }
            let ringPatch = XShape.surfacePatch(cam, head: head, radii: R, outline: ring, center: c)
            guard ringPatch.facing > -0.2 else { continue }
            XRender.fill(ctx, ringPatch.path, pal.eyeRing)
            // 背光一侧（右下）压一道暗边，眼圈像嵌在脸上的一圈釉
            ctx.saveGState()
            ctx.addPath(ringPatch.path); ctx.clip()
            let l = XRender.lightDirection(ctx)
            let cut = CGMutablePath()
            cut.addRect(ringPatch.path.boundingBoxOfPath.insetBy(dx: -30, dy: -30))
            cut.addPath(ringPatch.path, transform: CGAffineTransform(translationX: -l.dx * 2.4, y: -l.dy * 2.4))
            ctx.addPath(cut); ctx.clip(using: .evenOdd)
            ctx.setFillColor(pal.eyeRingShade.cgColor); ctx.fill(ringPatch.path.boundingBoxOfPath)
            ctx.restoreGState()
            // 黑瞳孔区：偏向视线方向，圈一侧变厚
            let hole = r.hole
            let hx = min(rx - 3.2, (rx - 6.4) * hole), hy = min(ry - 3.2, (ry - 7.0) * hole)
            let gx = (r.gaze.x * 2.2 + side * -0.9), gy = (r.gaze.y * 2.4 + 1.2)
            let holePts = (0..<40).map { i -> CGPoint in
                let a = CGFloat(i) / 40 * .pi * 2
                return CGPoint(x: gx + cos(a) * hx, y: (gy + sin(a) * hy) * open - (1 - open) * ry * 0.35)
            }
            let holePatch = XShape.surfacePatch(cam, head: head, radii: R, outline: holePts, center: c)
            XRender.fill(ctx, holePatch.path, pal.eyeHole)
            XRender.stroke(ctx, holePatch.path, pal.outline, 1.2)
            XRender.stroke(ctx, ringPatch.path, pal.outline, 1.6)
        }
    }

    // MARK: - 入口

    /// 漫游小猫：在画布上的 feet 点（脚底中点）画一只完整的小黑
    @discardableResult
    static func draw(in ctx: CGContext, rig: Rig, feet: CGPoint) -> Anchors {
        let built = build(rig, origin: feet)
        XRender.draw(built.groups, in: ctx)
        return built.anchors
    }

    /// 只画一个正脸的头（扒着屏幕边偷看）
    static func drawHead(in ctx: CGContext, center: CGPoint, radius: CGFloat, tilt: CGFloat, blink: Bool,
                         look: CGPoint) {
        var r = Rig()
        r.eyeClose = blink ? 1 : 0
        r.gaze = CGPoint(x: look.x, y: -look.y)
        r.headYaw = 0
        let scale = radius / headRadii.x
        let cam = XCamera(origin: center, scale: scale)
        let head = XFrame(origin: .zero, rot: XRot.x(0.08) * XRot.z(-tilt))
        XRender.draw(headGroups(r, cam: cam, head: head, depth: 0, pal: Palette(), line: 1.45 / max(0.6, scale)),
                     in: ctx)
    }
}
