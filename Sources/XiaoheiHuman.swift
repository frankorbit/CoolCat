import AppKit
import CoreGraphics

// MARK: - 小黑·人形态（键盘前打字）：纯代码 3D 人偶
//
// 照参考图：蓬松的深棕卷发、两侧黑色猫耳里冒出浅绿色的云朵绒毛、绿眼睛，
// 橄榄绿连帽外套（米白帽衫领、亮绿拉链、袖子外侧黑色拼块、黑袖口、胸前绿标签），
// 里面黑 T 恤，米白裤子蹲着——腿和鞋藏在键盘后面，两只手按在真实的按键上。
// 模型坐标：原点在座位地面（画布 seatX, 288），x 向右、y 向上、z 朝向观众；1 单位 = 主画布 1pt。

enum XiaoheiHuman {
    struct Palette {
        var skin = xhex(0xF1DACE)
        var skinShade = xhex(0xDDBDB0)
        var skinLine = xhex(0x5A3E35)
        var blush = xhex(0xF0A39A, 0.28)
        var hair = xhex(0x2E2725)
        var hairLight = xhex(0x4B403C)
        var hairLine = xhex(0x140E0D)
        var earInner = xhex(0xB0DA92)
        var earInnerLight = xhex(0xD3F0BE)
        var earInnerLine = xhex(0x5D8A49)
        var iris = xhex(0x4F7A4C)
        var irisLight = xhex(0x7FAE74)
        var pupil = xhex(0x1F3320)
        var sclera = xhex(0xFCF9F3)
        var lid = xhex(0x231916)
        var jacket = xhex(0x626243)
        var jacketLight = xhex(0x77785A)
        var jacketShade = xhex(0x4B4B32)
        var jacketLine = xhex(0x1E1F16)
        var panel = xhex(0x1D1D18)
        var cuff = xhex(0x242320)
        var hood = xhex(0xEAE3D9)
        var hoodShade = xhex(0xCBC2B5)
        var zipper = xhex(0xA3AC46)
        var tee = xhex(0x161615)
        var pants = xhex(0xEEE6DE)
        var pantsShade = xhex(0xD3CAC0)
        var stripe = xhex(0x9CA245)
    }

    struct Anchors {
        var head: CGPoint
        var headRadius: CGFloat
        var mouth: CGPoint
    }

    struct Model {
        /// 键盘后面：头发、耳朵、脸、身子、腿
        var back: [XGroup]
        /// 键盘上面：两条胳膊和手
        var front: [XGroup]
        var anchors: Anchors
    }

    static let skull = X3(26, 26, 23.5)
    static let camPitch: CGFloat = 0.1
    static let keyboardDepth: CGFloat = 34

    // MARK: - 建模

    static func build(physics p: CatPhysics, seatX: CGFloat, pal: Palette = Palette()) -> Model {
        let cam = XCamera(origin: CGPoint(x: seatX, y: 288), scale: 1)
        let world = XFrame(origin: .zero, rot: XRot.x(camPitch))
        let t = p.time
        let breath = sin(t * 2.1)
        let squash = max(0.8, min(1.15, p.bodySquash.value))
        let lean = -p.bodyTilt.value
        let hips = world.child(X3(0, 58, -4), XRot.z(lean * 0.9))
        let torso = hips.child(X3(0, 46 * squash + breath * 0.5, 4))

        // 头：挂在脖子上，跟着物理里的转头 / 抬头 / 歪头
        let neck = torso.point(X3(0, 22, -2))
        let headCenter = neck + world.dir(X3(lean * 6, 30 - p.headOffsetY.value * 0.55, 2))
        let yaw = p.headYaw.value * 0.55
        let pitch = p.headPitch.value * 0.24
        let head = XFrame(origin: headCenter,
                          rot: world.rot * XRot.z(lean * 0.5) * XRot.y(yaw) * XRot.x(pitch) * XRot.z(-p.headTilt.value))

        var back: [XGroup] = []
        let hz = headCenter.z
        back += hairBack(cam: cam, head: head, depth: hz - 6, pal: pal)
        back += catEars(p, cam: cam, head: head, depth: hz - 8, pal: pal)
        back.append(face(p, cam: cam, head: head, depth: hz, pal: pal))
        back.append(bangs(cam: cam, head: head, depth: hz + 3, pal: pal))
        back.append(XGroup("neck", depth: torso.origin.z - 1,
                           paths: [XShape.capsule(cam, neck + world.dir(X3(0, -6, 0)), 7.5, headCenter + world.dir(X3(0, -14, -2)), 7.5)],
                           look: XLook(fill: pal.skinShade, outline: pal.skinLine, line: 1)))
        back += jacket(p, cam: cam, world: world, torso: torso, breath: breath, pal: pal)
        back += legs(cam: cam, hips: hips, pal: pal)

        // 胳膊：肩膀 → 爪子（按键）位置，两节 IK；够不着鼠标时袖子像卡通一样稍微拉长
        var front: [XGroup] = []
        for side: CGFloat in [-1, 1] {
            let paw = side < 0 ? p.leftPaw.point : p.rightPaw.point
            front += arm(cam: cam, world: world, torso: torso, side: side, paw: paw, pal: pal)
        }
        let anchors = Anchors(head: cam.project(headCenter), headRadius: cam.radius(34, at: headCenter),
                              mouth: cam.project(XShape.surfacePoint(head: head, radii: skull, local: X3(0, -0.46, 0.88))))
        return Model(back: back, front: front, anchors: anchors)
    }

    // MARK: 头发

    private static func hairBack(cam: XCamera, head: XFrame, depth: CGFloat, pal: Palette) -> [XGroup] {
        let look = XLook(fill: pal.hair, outline: pal.hairLine, line: 1.25, light: pal.hairLight, lightWidth: 2.2)
        var paths = [XShape.ellipsoid(cam, center: head.point(X3(0, 4, -3)), rot: head.rot, radii: X3(33, 33, 29))]
        // 一圈垂到下巴的卷毛（下半圈）+ 头顶几团大卷 + 两根翘起来的呆毛
        for i in 0..<9 {
            let a = (CGFloat(196) + CGFloat(i) * 18.5) * .pi / 180
            let c = X3(cos(a) * 31, sin(a) * 21 - 6, -7 + abs(cos(a)) * 6)
            paths.append(XShape.sphere(cam, head.point(c), 8.6 - CGFloat(abs(i - 4)) * 0.15))
        }
        let tops: [(X3, CGFloat)] = [(X3(0, 32, 2), 9), (X3(-15, 30, 1), 8.5), (X3(15, 30, 1), 8.5),
                                     (X3(-28, 19, -1), 8.5), (X3(28, 19, -1), 8.5), (X3(-33, 4, -2), 8), (X3(33, 4, -2), 8),
                                     (X3(-31, -10, 0), 8.5), (X3(31, -10, 0), 8.5), (X3(-26, -22, -2), 8), (X3(26, -22, -2), 8),
                                     (X3(4, 41, 3), 4.6), (X3(-6, 40, 2), 3.8)]
        for (c, r) in tops { paths.append(XShape.sphere(cam, head.point(c), r)) }
        return [XGroup("hairBack", depth: depth, paths: paths, look: look, after: { ctx in
            // 几道卷发的小弧线
            for c in [X3(-14, 30, 9.5), X3(16, 28, 9), X3(-30, 2, 8)] {
                let s = cam.project(head.point(c)), r = cam.radius(3.4, at: head.point(c))
                let arc = CGMutablePath()
                arc.addArc(center: s, radius: r, startAngle: 0.4, endAngle: 4.6, clockwise: false)
                XRender.stroke(ctx, arc, pal.hairLight, 1.0)
            }
        })]
    }

    /// 刘海和鬓角：贴着额头 / 脸颊曲面的一串卷毛，转头时跟着曲面转
    private static func bangs(cam: XCamera, head: XFrame, depth: CGFloat, pal: Palette) -> XGroup {
        let look = XLook(fill: pal.hair, outline: pal.hairLine, line: 1.25, light: pal.hairLight, lightWidth: 2.0)
        let spots: [(X3, CGFloat, CGFloat)] = [
            (X3(-0.62, 0.5, 0.6), 8.2, 2), (X3(-0.3, 0.64, 0.7), 8.8, 2.5), (X3(0.02, 0.68, 0.73), 8.8, 2.5),
            (X3(0.33, 0.62, 0.7), 8.6, 2.5), (X3(0.64, 0.48, 0.6), 8.2, 2),
            (X3(-0.93, 0.1, 0.36), 7.4, 1.5), (X3(0.93, 0.1, 0.36), 7.4, 1.5),
            (X3(-0.94, -0.32, 0.12), 7.2, 1.5), (X3(0.94, -0.32, 0.12), 7.2, 1.5),
            (X3(-0.86, -0.62, 0.02), 6.4, 1), (X3(0.86, -0.62, 0.02), 6.4, 1),
        ]
        var paths: [CGPath] = []
        var centers: [X3] = []
        for (d, r, lift) in spots {
            let s = XShape.onEllipsoid(d, skull)
            let n = X3(s.x / (skull.x * skull.x), s.y / (skull.y * skull.y), s.z / (skull.z * skull.z)).normalized
            let c = head.point(s + n * (lift - 1))
            centers.append(c)
            paths.append(XShape.sphere(cam, c, r))
        }
        return XGroup("bangs", depth: depth, paths: paths, look: look, after: { ctx in
            // 刘海上两个圆圈卷（参考图的标志性小卷）
            for i in [1, 3] {
                let c = centers[i], s = cam.project(c + head.dir(X3(0, -2, 4)))
                let r = cam.radius(2.6, at: c)
                ctx.saveGState()
                ctx.setStrokeColor(pal.hairLine.cgColor); ctx.setLineWidth(1.1)
                ctx.strokeEllipse(in: CGRect(x: s.x - r, y: s.y - r, width: r * 2, height: r * 2))
                ctx.restoreGState()
            }
        })
    }

    /// 猫耳：黑色三角耳壳，耳根里冒出一团浅绿色的云朵绒毛，往两边蓬出去
    private static func catEars(_ p: CatPhysics, cam: XCamera, head: XFrame, depth: CGFloat, pal: Palette) -> [XGroup] {
        var groups: [XGroup] = []
        for side: CGFloat in [-1, 1] {
            let fold = p.earFold.value * 0.5 + (side > 0 ? max(0, p.earTwitch.value) * 0.25 : 0)
            let base = head.point(X3(25 * side, 18, -6))
            let up = head.dir(XRot.z(-side * fold) * X3(0.62 * side, 1, -0.1)).normalized
            let normal = head.dir(X3(0.35 * side, 0.1, 1)).normalized
            let across = up.cross(normal).normalized * side
            let shape: [(CGFloat, CGFloat)] = [(-1, 0), (-0.9, 0.5), (-0.45, 0.92), (-0.1, 1.0), (0.2, 0.9), (0.62, 0.5), (1, 0.05), (0, -0.25)]
            let pts = shape.map { cam.project(base + across * ($0.0 * 11) + up * ($0.1 * 21)) }
            groups.append(XGroup("catEar\(Int(side))", depth: depth, paths: [XShape.smoothClosed(pts)],
                                 look: XLook(fill: xhex(0x0E0D0E), outline: pal.hairLine, line: 1.2, light: xhex(0x2E2B2C), lightWidth: 1.2)))
            // 云朵绒毛：一串小球沿着耳根往外、往下蓬开
            let out = head.dir(X3(side, 0, 0.15)).normalized, dn = head.dir(X3(0, -1, 0))
            let puffs: [(CGFloat, CGFloat, CGFloat)] = [(2, 2, 6.2), (8, -1, 6.4), (13, -6, 5.8), (14, -12, 5.2),
                                                       (10, -16, 4.8), (4, -14, 5), (6, -7, 5.6)]
            let fluff = puffs.map { XShape.sphere(cam, base + out * $0.0 + dn * (-$0.1) + normal * 3, $0.2) }
            groups.append(XGroup("earFluff\(Int(side))", depth: depth + 1, paths: fluff,
                                 look: XLook(fill: pal.earInner, outline: pal.earInnerLine, line: 1.1,
                                             light: pal.earInnerLight, lightWidth: 1.8)))
        }
        return groups
    }

    // MARK: 脸

    private static func face(_ p: CatPhysics, cam: XCamera, head: XFrame, depth: CGFloat, pal: Palette) -> XGroup {
        let facePath = XShape.ellipsoid(cam, center: head.origin, rot: head.rot, radii: skull)
        let look = XLook(fill: pal.skin, outline: pal.skinLine, line: 1.1, shade: pal.skinShade, shadeWidth: 2.2)
        return XGroup("face", depth: depth, paths: [facePath], look: look, after: { ctx in
            ctx.saveGState()
            ctx.addPath(facePath); ctx.clip()
            func patch(_ c: X3, _ pts: [CGPoint]) -> CGPath {
                XShape.surfacePatch(cam, head: head, radii: skull, outline: pts, center: c).path
            }
            func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ n: Int = 32) -> [CGPoint] {
                (0..<n).map { i in let a = CGFloat(i) / CGFloat(n) * .pi * 2; return CGPoint(x: cx + cos(a) * rx, y: cy + sin(a) * ry) }
            }
            // 腮红
            for side: CGFloat in [-1, 1] {
                XRender.fill(ctx, patch(XShape.onEllipsoid(X3(0.5 * side, -0.34, 0.8), skull), oval(0, 0, 4.6, 2.6)), pal.blush)
            }
            // 眼睛
            let happy = p.petHeadIntensity > 0.25
            let close = happy ? 1 : max(0, min(1, p.effectiveEyeClosure + p.petBodyIntensity * 0.45))
            let gaze = p.eyeGaze.point
            let pupilK = max(0.7, min(1.5, p.pupilScale.value)) * (1 + p.huntIntensity.value * 0.3)
            for side: CGFloat in [-1, 1] {
                let c = XShape.onEllipsoid(X3(0.37 * side, -0.04, 0.93), skull)
                let rx: CGFloat = 7.6, ry: CGFloat = 8.6
                if close > 0.82 {
                    let bow: CGFloat = happy ? 1 : -1
                    let line = (0...10).map { i -> CGPoint in
                        let s = CGFloat(i) / 10 * 2 - 1
                        return CGPoint(x: s * rx * 0.9, y: -2 + bow * (1 - s * s) * 3)
                    }
                    let path = CGMutablePath()
                    path.addLines(between: line.map { cam.project(XShape.surfacePoint(head: head, radii: skull, local: c + X3($0.x, $0.y, 0))) })
                    XRender.stroke(ctx, path, pal.lid, 1.6)
                    continue
                }
                let open = 1 - close
                // 眼皮从上往下合：整只眼睛按下沿压扁
                func squash(_ pts: [CGPoint]) -> [CGPoint] { pts.map { CGPoint(x: $0.x, y: -ry + ($0.y + ry) * open) } }
                let white = patch(c, squash(oval(0, 0, rx, ry, 40)))
                XRender.fill(ctx, white, pal.sclera)
                ctx.saveGState()
                ctx.addPath(white); ctx.clip()
                let ix = max(-2.2, min(2.2, gaze.x * 2.2)), iy = max(-1.8, min(1.6, -gaze.y * 1.8)) - 0.6
                XRender.fill(ctx, patch(c, squash(oval(ix, iy, 6.4, 7.6))), pal.iris)
                XRender.fill(ctx, patch(c, squash(oval(ix, iy - 2.4, 5.0, 4.0))), pal.irisLight)
                XRender.fill(ctx, patch(c, squash(oval(ix, iy + 0.6, 3.0 * pupilK, 3.8 * pupilK))), pal.pupil)
                XRender.fill(ctx, patch(c, squash(oval(ix - 2.3, iy + 3.0, 1.8, 2.0))), NSColor(calibratedWhite: 1, alpha: 0.95))
                XRender.fill(ctx, patch(c, squash(oval(ix + 2.4, iy - 2.6, 0.9, 0.9))), NSColor(calibratedWhite: 1, alpha: 0.85))
                XRender.stroke(ctx, patch(c, squash(oval(ix, iy, 6.4, 7.6))), pal.pupil.withAlphaComponent(0.7), 0.7)
                ctx.restoreGState()
                // 上眼线：粗一点、外眼角翘一下；下眼线很淡
                let lidPts = (0...12).map { i -> CGPoint in
                    let a = CGFloat(i) / 12 * .pi
                    return CGPoint(x: cos(a) * rx * 1.04, y: -ry + (ry + sin(a) * ry * 1.02) * open)
                }
                let lid = CGMutablePath()
                lid.addLines(between: lidPts.map { cam.project(XShape.surfacePoint(head: head, radii: skull, local: c + X3($0.x, $0.y, 0))) })
                let flick = cam.project(XShape.surfacePoint(head: head, radii: skull, local: c + X3(rx * 1.25 * side, -ry + ry * open + 1.6, 0)))
                lid.move(to: cam.project(XShape.surfacePoint(head: head, radii: skull, local: c + X3(rx * 1.0 * side, -ry + ry * 0.92 * open, 0))))
                lid.addLine(to: flick)
                XRender.stroke(ctx, lid, pal.lid, 1.9)
                XRender.stroke(ctx, patch(c, squash(oval(0, 0, rx, ry, 40))), pal.skinLine.withAlphaComponent(0.35), 0.6)
            }
            // 小鼻子、小嘴
            let nose = patch(XShape.onEllipsoid(X3(0, -0.3, 0.95), skull), oval(0, 0, 0.9, 0.7, 12))
            XRender.fill(ctx, nose, pal.skinLine.withAlphaComponent(0.55))
            let mc = XShape.onEllipsoid(X3(0, -0.5, 0.86), skull)
            let open = max(0, min(1, p.mouthOpen.value))
            if open > 0.08 {
                XRender.fill(ctx, patch(mc, oval(0, -0.5, 1.8 + open * 0.8, 1.0 + open * 2.0, 20)), xhex(0x6E3B36))
            } else {
                let m = CGMutablePath()
                m.addLines(between: [CGPoint(x: -1.6, y: 0), CGPoint(x: 0, y: -0.5), CGPoint(x: 1.6, y: 0)].map {
                    cam.project(XShape.surfacePoint(head: head, radii: skull, local: mc + X3($0.x, $0.y, 0))) })
                XRender.stroke(ctx, m, pal.skinLine, 1.1)
            }
            ctx.restoreGState()
        })
    }

    // MARK: 身子

    /// 外套前襟的曲面：近似成一段竖着的椭圆柱
    private static func front(_ torso: XFrame, _ x: CGFloat, _ y: CGFloat, lift: CGFloat = 0.6) -> X3 {
        let z = 19.5 * sqrt(max(0.12, 1 - pow(x / 31, 2))) + 1.5 + lift
        return torso.point(X3(x, y, z))
    }

    private static func jacket(_ p: CatPhysics, cam: XCamera, world: XFrame, torso: XFrame, breath: CGFloat,
                               pal: Palette) -> [XGroup] {
        var groups: [XGroup] = []
        // 帽衫领：一圈白色软管绕着脖子，后面堆着帽子
        let hoodLook = XLook(fill: pal.hood, outline: pal.jacketLine, line: 1.1, shade: pal.hoodShade, shadeWidth: 2.2)
        let ring = (0...14).map { i -> X3 in
            let a = (CGFloat(205) + CGFloat(i) * (130 / 14)) * .pi / 180   // 从左前方绕到背后再到右前方
            let ang = a + .pi
            return torso.point(X3(cos(ang) * 17, 19 + sin(ang * 2) * 0.5, sin(ang) * -12 + 2))
        }
        var hood = XShape.tube(cam, ring, ring.map { _ in 6.2 })
        hood.append(XShape.ellipsoid(cam, center: torso.point(X3(0, 22, -12)), rot: torso.rot, radii: X3(23, 10, 9)))
        for side: CGFloat in [-1, 1] {
            hood.append(XShape.capsule(cam, torso.point(X3(14 * side, 19, 6)), 6.2, front(torso, 8.5 * side, 8), 4))
        }
        groups.append(XGroup("hood", depth: torso.origin.z + 2, paths: hood, look: hoodLook))

        let look = XLook(fill: pal.jacket, outline: pal.jacketLine, line: 1.25, light: pal.jacketLight, lightWidth: 2.2,
                         shade: pal.jacketShade, shadeWidth: 3.2)
        let k = 1 + breath * 0.012
        let body = [
            XShape.ellipsoid(cam, center: torso.point(X3(0, 2, 0)), rot: torso.rot, radii: X3(29 * k, 21, 19 * k)),
            XShape.ellipsoid(cam, center: torso.point(X3(0, -20, 2)), rot: torso.rot, radii: X3(31 * k, 15, 20 * k)),
            XShape.sphere(cam, torso.point(X3(-27, 11, -1)), 12.5),
            XShape.sphere(cam, torso.point(X3(27, 11, -1)), 12.5),
        ]
        groups.append(XGroup("jacket", depth: torso.origin.z, paths: body, look: look, inside: { ctx in
            // 敞开的前襟里露出黑 T 恤（上面有白色涂鸦印花）
            let tee = XShape.smoothClosed([front(torso, -8.5, 17), front(torso, -5.5, -14), front(torso, -4.5, -34),
                                           front(torso, 6, -34), front(torso, 6.5, -14), front(torso, 9, 17)].map { cam.project($0) })
            XRender.fill(ctx, tee, pal.tee)
            let print = CGMutablePath()
            for (a, b) in [((-2.5, 2.0), (2.5, 0.5)), ((-2.0, -2.0), (3.0, -3.5)), ((-1.0, -6.0), (3.5, -5.0)),
                           ((0.5, 1.5), (-0.5, -6.5)), ((-2.5, -9.5), (3.0, -10.5))] as [((CGFloat, CGFloat), (CGFloat, CGFloat))] {
                print.move(to: cam.project(front(torso, a.0, a.1, lift: 1)))
                print.addLine(to: cam.project(front(torso, b.0, b.1, lift: 1)))
            }
            XRender.stroke(ctx, print, xhex(0xDCD8CF), 1.3)
            // 前襟边：左边亮绿拉链，右边一道暗线
            let zip = CGMutablePath()
            zip.addLines(between: [front(torso, -7.6, 15), front(torso, -5.6, -10), front(torso, -5.2, -34)].map { cam.project($0) })
            XRender.stroke(ctx, zip, pal.jacketLine, 3.6)
            XRender.stroke(ctx, zip, pal.zipper, 2.2)
            let edge = CGMutablePath()
            edge.addLines(between: [front(torso, 8.4, 15), front(torso, 6.6, -10), front(torso, 6.2, -34)].map { cam.project($0) })
            XRender.stroke(ctx, edge, pal.jacketLine, 1.3)
            // 右胸的亮绿小标签
            let tag = XShape.smoothClosed([front(torso, 15, 2.4), front(torso, 21, 2.4), front(torso, 21, -0.4), front(torso, 15, -0.4)]
                .map { cam.project($0) })
            XRender.fill(ctx, tag, pal.zipper)
            // 两根白色抽绳
            for x: CGFloat in [-6.2, 7.4] {
                let s = CGMutablePath()
                s.move(to: cam.project(front(torso, x, 16, lift: 2)))
                s.addQuadCurve(to: cam.project(front(torso, x + 0.4, -3 + breath * 0.3, lift: 2)),
                               control: cam.project(front(torso, x - 0.6, 7, lift: 2.5)))
                XRender.stroke(ctx, s, pal.jacketLine, 2.6)
                XRender.stroke(ctx, s, pal.hood, 1.4)
            }
        }))
        return groups
    }

    private static func legs(cam: XCamera, hips: XFrame, pal: Palette) -> [XGroup] {
        let look = XLook(fill: pal.pants, outline: xhex(0x3B3530), line: 1.2, shade: pal.pantsShade, shadeWidth: 3)
        var groups: [XGroup] = []
        for side: CGFloat in [-1, 1] {
            let hip = hips.point(X3(11 * side, 0, 0))
            let knee = hips.point(X3(27 * side, -12, 30))
            let ankle = hips.point(X3(19 * side, -54, 28))
            let paths = [XShape.capsule(cam, hip, 15, knee, 16.5), XShape.capsule(cam, knee, 15, ankle, 11)]
            groups.append(XGroup("leg\(Int(side))", depth: knee.z - 20, paths: paths, look: look, inside: { ctx in
                // 裤腿外侧的绿条
                let s = CGMutablePath()
                s.move(to: cam.project(hip + hips.dir(X3(13 * side, 2, 2))))
                s.addQuadCurve(to: cam.project(ankle + hips.dir(X3(10 * side, 0, 0))),
                               control: cam.project(knee + hips.dir(X3(17 * side, 4, -2))))
                XRender.stroke(ctx, s, pal.stripe, 3.2)
            }))
        }
        return groups
    }

    // MARK: 胳膊和手

    private static func arm(cam: XCamera, world: XFrame, torso: XFrame, side: CGFloat, paw: CGPoint, pal: Palette) -> [XGroup] {
        let shoulder = torso.point(X3(26 * side, 9, 0))
        let target = cam.unproject(paw, z: keyboardDepth)
        var l1: CGFloat = 37, l2: CGFloat = 35
        let need = (target - shoulder).length
        if need > (l1 + l2) * 0.97 {
            let k = min(1.55, need / ((l1 + l2) * 0.97)); l1 *= k; l2 *= k
        }
        let bend = world.dir(X3(side * 1.0, -0.55, -0.6)).normalized
        let ik = XShape.ik(root: shoulder, target: target, l1: l1, l2: l2, bend: bend)
        let elbow = ik.joint, hand = ik.end
        let fore = (hand - elbow).normalized
        let wrist = hand - fore * 5
        let look = XLook(fill: pal.jacket, outline: pal.jacketLine, line: 1.25, light: pal.jacketLight, lightWidth: 2,
                         shade: pal.jacketShade, shadeWidth: 2.6)
        let upper = (elbow - shoulder).normalized
        let outward = upper.cross(fore).length > 0.05 ? world.dir(X3(side, 0, 0)) : world.dir(X3(side, 0, 0))
        var groups: [XGroup] = []
        let sleeve = [XShape.capsule(cam, shoulder, 13, elbow, 12), XShape.capsule(cam, elbow, 12, wrist - fore * 3, 10.8)]
        let clip = XiaoheiCat.halfPlane(from: cam.project(shoulder), toward: cam.project(elbow), offset: 9)
        groups.append(XGroup("sleeve\(Int(side))", depth: elbow.z, paths: sleeve, look: look, clip: clip, inside: { ctx in
            // 袖子外侧的黑色拼块
            let a = shoulder + upper * 7 + outward * 8.5, b = shoulder + upper * 27 + outward * 8
            XRender.fill(ctx, XShape.capsule(cam, a, 6.5, b, 5.5), pal.panel)
        }))
        // 黑色罗纹袖口
        groups.append(XGroup("cuff\(Int(side))", depth: elbow.z + 0.5,
                             paths: [XShape.capsule(cam, wrist - fore * 5, 10.2, wrist + fore * 0.5, 9.4)],
                             look: XLook(fill: pal.cuff, outline: pal.jacketLine, line: 1.1, light: xhex(0x3A3935), lightWidth: 1.2)))
        // 手：手背 + 四根往下扣的手指 + 拇指；先在键盘上落一块软影子
        let down = world.dir(X3(0, -1, 0)), across = fore.cross(down).normalized
        let palm = hand + fore * 1.5
        let fingers = (0..<4).map { i -> CGPath in
            let o = (CGFloat(i) - 1.5) * 3.3
            let base = palm + fore * 4.5 + across * o
            return XShape.capsule(cam, base, 2.3, base + fore * 3.6 + down * 2.6, 2.0)
        }
        let thumbBase = palm + across * (-5.8 * side) + fore * 1
        let thumb = XShape.capsule(cam, thumbBase, 2.4, thumbBase + fore * 4 + across * (-1.5 * side) + down * 1.5, 2.1)
        let palmRot = XRot(c0: across, c1: fore.cross(across).normalized, c2: fore)
        let palmPath = XShape.ellipsoid(cam, center: palm, rot: palmRot, radii: X3(7.4, 4.6, 7.2))
        let shadowC = cam.project(hand + down * 4 + fore * 2), shadowR = cam.radius(11, at: hand)
        groups.append(XGroup("hand\(Int(side))", depth: elbow.z + 1, paths: [palmPath, thumb] + fingers,
                             look: XLook(fill: pal.skin, outline: pal.skinLine, line: 1.05, shade: pal.skinShade, shadeWidth: 1.8),
                             after: { ctx in
            // 指缝
            for i in 0..<3 {
                let o = (CGFloat(i) - 1) * 3.3
                let s = CGMutablePath()
                s.move(to: cam.project(palm + fore * 4.2 + across * o))
                s.addLine(to: cam.project(palm + fore * 7.4 + across * o + down * 2))
                XRender.stroke(ctx, s, pal.skinLine.withAlphaComponent(0.7), 0.8)
            }
        }))
        groups.insert(XGroup("handShadow\(Int(side))", depth: -1000, paths: [], look: look, after: { ctx in
            XRender.softShadow(ctx, center: shadowC, rx: shadowR, ry: shadowR * 0.42, alpha: 0.22)
        }), at: 0)
        return groups
    }

    // MARK: - 入口

    static func draw(_ groups: [XGroup], in ctx: CGContext) { XRender.draw(groups, in: ctx) }
}
