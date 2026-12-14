import AppKit
import CoreGraphics

// MARK: - 小黑的纯代码 2.5D 人偶引擎
//
// 不用任何位图：骨架和体块都定义在 3D 空间里（x 向右、y 向上、z 朝向屏幕外的观众），
// 每帧经相机投影到画布（y 向下），按深度从远到近逐组绘制。
// 每一组 = 若干体块的并集：先整体描边、再整体填色，内部没有接缝；
// 明暗用「整组轮廓平移」得到受光边和背光边，同一块身体的明暗是连续的。
// 转身、抬头时五官和耳朵在曲面上跟着转，四肢前后遮挡关系随深度变化——这就是“不像纸片”的来源。

struct X3 {
    var x: CGFloat, y: CGFloat, z: CGFloat
    init(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) { self.x = x; self.y = y; self.z = z }
    static let zero = X3(0, 0, 0)
    static func + (a: X3, b: X3) -> X3 { X3(a.x + b.x, a.y + b.y, a.z + b.z) }
    static func - (a: X3, b: X3) -> X3 { X3(a.x - b.x, a.y - b.y, a.z - b.z) }
    static func * (a: X3, k: CGFloat) -> X3 { X3(a.x * k, a.y * k, a.z * k) }
    static func * (k: CGFloat, a: X3) -> X3 { X3(a.x * k, a.y * k, a.z * k) }
    static prefix func - (a: X3) -> X3 { X3(-a.x, -a.y, -a.z) }
    func dot(_ b: X3) -> CGFloat { x * b.x + y * b.y + z * b.z }
    func cross(_ b: X3) -> X3 { X3(y * b.z - z * b.y, z * b.x - x * b.z, x * b.y - y * b.x) }
    var length: CGFloat { sqrt(x * x + y * y + z * z) }
    var normalized: X3 { let l = length; return l > 1e-6 ? self * (1 / l) : X3(0, 0, 1) }
    func mix(_ b: X3, _ t: CGFloat) -> X3 { self + (b - self) * t }
}

/// 3×3 旋转，按列存：M·v = c0·v.x + c1·v.y + c2·v.z
struct XRot {
    var c0: X3, c1: X3, c2: X3
    static let identity = XRot(c0: X3(1, 0, 0), c1: X3(0, 1, 0), c2: X3(0, 0, 1))
    static func x(_ a: CGFloat) -> XRot { XRot(c0: X3(1, 0, 0), c1: X3(0, cos(a), sin(a)), c2: X3(0, -sin(a), cos(a))) }
    /// 绕竖轴转：yaw > 0 时脸（+z）转向画面右边
    static func y(_ a: CGFloat) -> XRot { XRot(c0: X3(cos(a), 0, -sin(a)), c1: X3(0, 1, 0), c2: X3(sin(a), 0, cos(a))) }
    static func z(_ a: CGFloat) -> XRot { XRot(c0: X3(cos(a), sin(a), 0), c1: X3(-sin(a), cos(a), 0), c2: X3(0, 0, 1)) }
    static func * (m: XRot, v: X3) -> X3 { m.c0 * v.x + m.c1 * v.y + m.c2 * v.z }
    static func * (m: XRot, n: XRot) -> XRot { XRot(c0: m * n.c0, c1: m * n.c1, c2: m * n.c2) }
    /// 绕任意单位轴转
    static func axis(_ k: X3, _ a: CGFloat) -> XRot {
        func r(_ v: X3) -> X3 { v * cos(a) + k.cross(v) * sin(a) + k * (k.dot(v) * (1 - cos(a))) }
        return XRot(c0: r(X3(1, 0, 0)), c1: r(X3(0, 1, 0)), c2: r(X3(0, 0, 1)))
    }
}

/// 一个局部坐标系（骨骼）
struct XFrame {
    var origin: X3
    var rot: XRot
    static let identity = XFrame(origin: .zero, rot: .identity)
    func point(_ p: X3) -> X3 { origin + rot * p }
    func dir(_ d: X3) -> X3 { rot * d }
    func child(_ p: X3, _ r: XRot = .identity) -> XFrame { XFrame(origin: point(p), rot: rot * r) }
}

/// 相机：正交投影 + 很轻的透视（离观众近的部分略大），世界原点落在画布 origin
struct XCamera {
    var origin: CGPoint
    var scale: CGFloat = 1
    var focal: CGFloat = 900
    func k(_ z: CGFloat) -> CGFloat { scale * focal / max(focal * 0.3, focal - z) }
    func project(_ p: X3) -> CGPoint {
        let k = k(p.z)
        return CGPoint(x: origin.x + p.x * k, y: origin.y - p.y * k)
    }
    func radius(_ r: CGFloat, at p: X3) -> CGFloat { r * k(p.z) }
    /// 画布上一点在深度 z 处对应的 3D 点
    func unproject(_ s: CGPoint, z: CGFloat) -> X3 {
        let k = k(z)
        return X3((s.x - origin.x) / k, (origin.y - s.y) / k, z)
    }
}

// MARK: - 体块投影（全部输出成方向统一的多边形，填充 / 裁剪用非零规则也不会抠出洞）

enum XShape {
    /// 闭合多边形：统一成同一个绕向
    static func polygon(_ pts: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard pts.count > 2 else { return path }
        var area: CGFloat = 0
        for i in 0..<pts.count {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            area += a.x * b.y - b.x * a.y
        }
        path.addLines(between: area >= 0 ? pts : pts.reversed())
        path.closeSubpath()
        return path
    }

    static func ellipsePoints(center: CGPoint, a: CGVector, b: CGVector, steps: Int = 56) -> [CGPoint] {
        (0..<steps).map { i in
            let t = CGFloat(i) / CGFloat(steps) * .pi * 2
            return CGPoint(x: center.x + a.dx * cos(t) + b.dx * sin(t), y: center.y + a.dy * cos(t) + b.dy * sin(t))
        }
    }

    /// 任意朝向的椭球投影：正交投影下轮廓仍是椭圆（二次型对 z 取舒尔补），透视按中心深度缩放
    static func ellipsoid(_ cam: XCamera, center: X3, rot: XRot, radii: X3) -> CGPath {
        polygon(ellipsoidPoints(cam, center: center, rot: rot, radii: radii))
    }

    static func ellipsoidPoints(_ cam: XCamera, center: X3, rot: XRot, radii: X3, steps: Int = 56) -> [CGPoint] {
        let axes = [rot.c0, rot.c1, rot.c2], r = [radii.x, radii.y, radii.z]
        var axx: CGFloat = 0, axy: CGFloat = 0, axz: CGFloat = 0, ayy: CGFloat = 0, ayz: CGFloat = 0, azz: CGFloat = 0
        for i in 0..<3 {
            let c = axes[i], w = 1 / max(0.01, r[i] * r[i])
            axx += c.x * c.x * w; axy += c.x * c.y * w; axz += c.x * c.z * w
            ayy += c.y * c.y * w; ayz += c.y * c.z * w; azz += c.z * c.z * w
        }
        let sxx = axx - axz * axz / azz, sxy = axy - axz * ayz / azz, syy = ayy - ayz * ayz / azz
        // 屏幕 y 向下：交叉项变号；再按透视缩放
        let k = cam.k(center.z)
        let a = sxx / (k * k), b = -sxy / (k * k), c = syy / (k * k)
        let mid = (a + c) / 2, diff = sqrt(max(0, (a - c) * (a - c) / 4 + b * b))
        let l1 = max(1e-6, mid + diff), l2 = max(1e-6, mid - diff)
        let theta = 0.5 * atan2(2 * b, a - c)
        let r1 = 1 / sqrt(l1), r2 = 1 / sqrt(l2)
        let u = CGVector(dx: cos(theta) * r1, dy: sin(theta) * r1)
        let v = CGVector(dx: -sin(theta) * r2, dy: cos(theta) * r2)
        return ellipsePoints(center: cam.project(center), a: u, b: v, steps: steps)
    }

    static func sphere(_ cam: XCamera, _ c: X3, _ r: CGFloat) -> CGPath {
        let rr = cam.radius(r, at: c)
        return polygon(ellipsePoints(center: cam.project(c), a: CGVector(dx: rr, dy: 0), b: CGVector(dx: 0, dy: rr), steps: 40))
    }

    private static func arc(_ c: CGPoint, _ r: CGFloat, from a0: CGFloat, to a1: CGFloat, steps: Int) -> [CGPoint] {
        (0...steps).map { i in
            let a = a0 + (a1 - a0) * CGFloat(i) / CGFloat(steps)
            return CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
        }
    }

    /// 锥形胶囊（两端球半径不同）：两圆的外公切线 + 两段圆弧
    static func capsulePoints(_ c0: CGPoint, _ r0: CGFloat, _ c1: CGPoint, _ r1: CGFloat) -> [CGPoint] {
        let dx = c1.x - c0.x, dy = c1.y - c0.y, d = hypot(dx, dy)
        if d <= abs(r0 - r1) + 0.01 {
            let (c, r) = r0 >= r1 ? (c0, r0) : (c1, r1)
            return ellipsePoints(center: c, a: CGVector(dx: r, dy: 0), b: CGVector(dx: 0, dy: r), steps: 40)
        }
        let phi = atan2(dy, dx), alpha = acos(max(-1, min(1, (r0 - r1) / d)))
        // 远端圆弧经过 phi，近端圆弧经过 phi + π；两段弧之间就是两条外公切线
        return arc(c1, r1, from: phi + alpha, to: phi - alpha, steps: 16)
            + arc(c0, r0, from: phi - alpha, to: phi + alpha - 2 * .pi, steps: 22)
    }

    static func capsule(_ cam: XCamera, _ a: X3, _ ra: CGFloat, _ b: X3, _ rb: CGFloat) -> CGPath {
        polygon(capsulePoints(cam.project(a), cam.radius(ra, at: a), cam.project(b), cam.radius(rb, at: b)))
    }

    /// 沿一串 3D 点的软管（尾巴、袖子）：相邻两点各成一段锥形胶囊，同组并集后外轮廓连续
    static func tube(_ cam: XCamera, _ pts: [X3], _ radii: [CGFloat]) -> [CGPath] {
        guard pts.count > 1 else { return [] }
        return (0..<(pts.count - 1)).map { capsule(cam, pts[$0], radii[$0], pts[$0 + 1], radii[$0 + 1]) }
    }

    /// 曲面上的一块“贴片”（眼睛、嘴、耳内毛）：先在切平面里画出轮廓，再逐点压回椭球表面，然后投影。
    /// 这样转头时贴片会跟着曲面压扁、弯过去，而不是一张平贴的纸
    static func surfacePatch(_ cam: XCamera, head: XFrame, radii: X3, outline: [CGPoint],
                             center: X3) -> (path: CGPath, facing: CGFloat) {
        let n0 = X3(center.x / (radii.x * radii.x), center.y / (radii.y * radii.y), center.z / (radii.z * radii.z)).normalized
        let u = X3(0, 1, 0).cross(n0).normalized
        let v = n0.cross(u).normalized
        var pts: [CGPoint] = []
        pts.reserveCapacity(outline.count)
        for o in outline {
            let q = center + u * o.x + v * o.y
            let s = sqrt(pow(q.x / radii.x, 2) + pow(q.y / radii.y, 2) + pow(q.z / radii.z, 2))
            pts.append(cam.project(head.point(q * (1 / max(0.001, s)))))
        }
        return (polygon(pts), head.dir(n0).z)
    }

    /// 曲面上的一点（压回椭球表面）
    static func surfacePoint(head: XFrame, radii: X3, local q: X3) -> X3 {
        let s = sqrt(pow(q.x / radii.x, 2) + pow(q.y / radii.y, 2) + pow(q.z / radii.z, 2))
        return head.point(q * (1 / max(0.001, s)))
    }

    /// 椭球表面一点在局部坐标里的方向
    static func onEllipsoid(_ dir: X3, _ radii: X3) -> X3 {
        let d = dir.normalized
        let s = sqrt(pow(d.x / radii.x, 2) + pow(d.y / radii.y, 2) + pow(d.z / radii.z, 2))
        return d * (1 / max(0.001, s))
    }

    /// 平滑闭合曲线（经过各边中点的二次曲线）
    static func smoothClosed(_ pts: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard pts.count > 2 else { return path }
        var area: CGFloat = 0
        for i in 0..<pts.count {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            area += a.x * b.y - b.x * a.y
        }
        let p = area >= 0 ? pts : pts.reversed()
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        path.move(to: mid(p[p.count - 1], p[0]))
        for i in 0..<p.count { path.addQuadCurve(to: mid(p[i], p[(i + 1) % p.count]), control: p[i]) }
        path.closeSubpath()
        return path
    }

    /// 二维两节 IK：从 root 到 target，第一节长 l1、第二节长 l2，膝/肘往 bend 那一侧弯
    static func ik(root: X3, target: X3, l1: CGFloat, l2: CGFloat, bend: X3) -> (joint: X3, end: X3) {
        var d = target - root
        let maxLen = (l1 + l2) * 0.999, minLen = abs(l1 - l2) + 0.5
        var len = d.length
        if len > maxLen { d = d * (maxLen / len); len = maxLen }
        if len < minLen { d = d.normalized * minLen; len = minLen }
        let dir = d.normalized
        let a = (l1 * l1 - l2 * l2 + len * len) / (2 * len)
        let h = sqrt(max(0, l1 * l1 - a * a))
        var side = bend - dir * bend.dot(dir)
        if side.length < 1e-4 { side = X3(0, 0, 1).cross(dir) }
        return (root + dir * a + side.normalized * h, root + d)
    }
}

// MARK: - 分组渲染

struct XLook {
    var fill: NSColor
    var outline: NSColor
    var line: CGFloat
    /// 受光边（左上）的颜色与宽度；背光边（右下）的颜色与宽度
    var light: NSColor? = nil
    var lightWidth: CGFloat = 0
    var shade: NSColor? = nil
    var shadeWidth: CGFloat = 0
}

final class XGroup {
    let name: String
    var depth: CGFloat
    var paths: [CGPath]
    var look: XLook
    /// 只在这块区域里描边（填色不受影响）：nil = 全部。让近侧腿的线条从身体里“长”出来，而不是画一个完整圆头
    var clip: CGPath?
    /// 填色、明暗之后在组内（已裁剪到组轮廓）再画的东西：投影、花纹
    var inside: ((CGContext) -> Void)?
    /// 组画完之后紧跟着画的东西（不裁剪）：五官、线条
    var after: ((CGContext) -> Void)?

    init(_ name: String, depth: CGFloat, paths: [CGPath], look: XLook, clip: CGPath? = nil,
         inside: ((CGContext) -> Void)? = nil, after: ((CGContext) -> Void)? = nil) {
        self.name = name; self.depth = depth; self.paths = paths; self.look = look
        self.clip = clip; self.inside = inside; self.after = after
    }

    var union: CGPath {
        let u = CGMutablePath()
        for p in paths { u.addPath(p) }
        return u
    }
}

enum XRender {
    /// 光从左上方来；画布被水平镜像（朝左走）时光源跟着翻回来，保证明暗方向始终一致
    static func lightDirection(_ ctx: CGContext) -> CGVector {
        let m = ctx.ctm
        let mirrored = (m.a * m.d - m.b * m.c) > 0   // 位图上下文默认 y 向上，flipped 绘制时行列式 < 0
        return CGVector(dx: mirrored ? -0.62 : 0.62, dy: 0.78)
    }

    static func draw(_ groups: [XGroup], in ctx: CGContext) {
        let light = lightDirection(ctx)
        for g in groups.sorted(by: { $0.depth < $1.depth }) { draw(g, in: ctx, light: light) }
    }

    static func draw(_ g: XGroup, in ctx: CGContext, light: CGVector) {
        guard !g.paths.isEmpty else { g.after?(ctx); return }
        let union = g.union
        ctx.saveGState()
        // 1. 整组外描边（压在填色下面，只露出外侧一半）；clip 只限制描边，填色始终完整
        ctx.saveGState()
        if let clip = g.clip { ctx.addPath(clip); ctx.clip() }
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.setStrokeColor(g.look.outline.cgColor)
        ctx.setLineWidth(g.look.line * 2)
        for p in g.paths { ctx.addPath(p) }
        ctx.strokePath()
        ctx.restoreGState()
        // 2. 填色 + 明暗
        ctx.addPath(union)
        ctx.clip()
        let box = union.boundingBoxOfPath.insetBy(dx: -4, dy: -4)
        if let lc = g.look.light, g.look.lightWidth > 0 {
            ctx.setFillColor(lc.cgColor); ctx.fill(box)
            ctx.saveGState()
            ctx.translateBy(x: light.dx * g.look.lightWidth, y: light.dy * g.look.lightWidth)
            ctx.setFillColor(g.look.fill.cgColor); ctx.addPath(union); ctx.fillPath()
            ctx.restoreGState()
        } else {
            ctx.setFillColor(g.look.fill.cgColor); ctx.fill(box)
        }
        if let sc = g.look.shade, g.look.shadeWidth > 0 {
            ctx.saveGState()
            let shifted = CGMutablePath()
            shifted.addRect(box.insetBy(dx: -40, dy: -40))
            shifted.addPath(union, transform: CGAffineTransform(translationX: -light.dx * g.look.shadeWidth,
                                                                y: -light.dy * g.look.shadeWidth))
            ctx.addPath(shifted)
            ctx.clip(using: .evenOdd)
            ctx.setFillColor(sc.cgColor); ctx.fill(box)
            ctx.restoreGState()
        }
        g.inside?(ctx)
        ctx.restoreGState()
        g.after?(ctx)
    }

    /// 柔和的接触投影（头压在身子上、手按在键盘上）
    static func softShadow(_ ctx: CGContext, center: CGPoint, rx: CGFloat, ry: CGFloat, alpha: CGFloat) {
        guard alpha > 0.005, rx > 0.5, ry > 0.5 else { return }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.scaleBy(x: 1, y: ry / rx)
        let colors = [NSColor(calibratedWhite: 0, alpha: alpha).cgColor, NSColor(calibratedWhite: 0, alpha: 0).cgColor] as CFArray
        if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawRadialGradient(grad, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rx, options: [])
        }
        ctx.restoreGState()
    }

    static func stroke(_ ctx: CGContext, _ path: CGPath, _ color: NSColor, _ width: CGFloat) {
        ctx.saveGState()
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.setStrokeColor(color.cgColor); ctx.setLineWidth(width)
        ctx.addPath(path); ctx.strokePath()
        ctx.restoreGState()
    }

    static func fill(_ ctx: CGContext, _ path: CGPath, _ color: NSColor) {
        ctx.setFillColor(color.cgColor); ctx.addPath(path); ctx.fillPath()
    }
}

/// 十六进制取色
func xhex(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: a)
}

func xsmooth(_ t: CGFloat) -> CGFloat { let c = max(0, min(1, t)); return c * c * (3 - 2 * c) }
func xmix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
