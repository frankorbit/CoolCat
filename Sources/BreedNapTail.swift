import AppKit

extension CatRig {
    /// 用同一条曲线定位两侧毛缘、色环和尾尖。参数从臀侧沿腹部向前，纵向从背光面到亮面。
    struct NapTail {
        let hip: CGFloat
        let root: CGPoint
        let reach: CGFloat
        let radius: CGFloat
        let taper: CGFloat
        let lift: CGFloat
        let wrap: CGFloat
        let plume: Bool

        init?(rig: CatRig, rest: Rest, time: CGFloat) {
            guard rig.plumeArt == nil, rest.tuck > 0.065 else { return nil }
            let progress = (rest.tuck - 0.065) / 0.935
            let breed = rig.breed
            let long = breed.tuft
            let fine = breed == .siamese || breed == .russian || breed.largeEars
            let thickness = CGFloat(rig.spec.shape.tailWidth)
            let size = thickness * (long ? 19.5 : 14.8)
            let length: CGFloat = switch breed {
            case .siamese, .white, .russian, .sphynx: 310
            case .blue, .blueWhite, .gold, .silver: 291
            case .cream, .persian: 274
            case .maine, .ragdoll: 282
            default: 309
            }
            let curl: CGFloat = long ? 1 : (fine ? 12 : 8)
            let twitch = pow(max(0, sin(time * 1.42)), 6) * 3.5 + sin(time * 2.1) * 1.7
            hip = rest.rump
            plume = long
            radius = size
            taper = long ? 0.69 : (fine ? 0.48 : 0.72)
            wrap = min(1, progress * 5)
            reach = 26 + (length - rest.rump - 78) * (1 - pow(1 - progress, 1.45))
            lift = (curl + twitch) * progress * progress + 16 * sin(progress * .pi)
            root = rest.tailRoot
        }

        func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            let mid = 1 - along
            let depth = radius * (1 - (1 - taper) * along * along)
            let arch = 4 * along * mid
            let base = 422 - radius - radius * 0.56 * mid * mid + 3 * arch + 5 * along * along
            let center = base - lift * along * along * along
            let slope = (radius * 1.12 * mid + 12 - 14 * along - 3 * lift * along * along) / reach
            let offset = depth * across / sqrt(1 + slope * slope)
            return CGPoint(x: hip + 52 + reach * along + slope * offset, y: center - offset)
        }

        func outline() -> CGPath {
            let shape = CGMutablePath()
            shape.move(to: root)
            let bottom = point(0, -1)
            shape.addCurve(to: bottom, control1: CGPoint(x: root.x, y: root.y + (bottom.y - root.y) * 0.57),
                           control2: CGPoint(x: root.x + 11, y: bottom.y - 6))
            edge(shape, side: -1)
            let low = point(1, -1)
            let high = point(1, 1)
            let capX = (low.y - high.y) * 0.69
            let capY = (high.x - low.x) * 0.69
            shape.addCurve(to: high, control1: CGPoint(x: low.x + capX, y: low.y + capY),
                           control2: CGPoint(x: high.x + capX, y: high.y + capY))
            edge(shape, side: 1)
            return shape
        }

        private func edge(_ path: CGMutablePath, side: CGFloat) {
            let steps = plume ? 4 : 2
            let step = -side / CGFloat(steps)
            for index in 0 ..< steps {
                let start = (side > 0 ? 1 : 0) + CGFloat(index) * step
                let end = start + step
                let lock = plume && (index == 1 || index == 2)
                let outer = lock ? 1 + 0.09 * wrap : 1
                let next = point(end, side * outer)
                let delta = step / 18
                func tangent(_ position: CGFloat, _ sign: CGFloat) -> CGPoint {
                    let base = point(position, side)
                    let offset = point(position + sign * delta, side)
                    return CGPoint(x: base.x + (offset.x - base.x) * 6, y: base.y + (offset.y - base.y) * 6)
                }
                path.addCurve(to: next, control1: tangent(start, 1), control2: tangent(end, -1))
                if lock {
                    path.addQuadCurve(to: point(end - step * 0.53 * wrap, side * 0.82),
                                      control: point(end - step * 0.23, side * 0.89))
                }
            }
        }
    }
}

extension CatRig {
    func napTail(in ctx: CGContext, rest: Rest, time: CGFloat) {
        guard let tail = NapTail(rig: self, rest: rest, time: time) else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        // 刚绕过髋部时只露出尾尖，落地后保持厚度，让弧度逐渐展开。
        ctx.translateBy(x: tail.hip + 27, y: 372)
        ctx.scaleBy(x: tail.wrap, y: tail.wrap)
        ctx.translateBy(x: -tail.hip - 27, y: -372)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        let path = tail.outline()
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        napFur(in: ctx, tail: tail)
        napMarkings(in: ctx, tail: tail)
        furLight(in: ctx, center: tail.point(0.72, 0.7), radius: 116)
        ctx.translateBy(x: 3, y: -tail.radius * 0.41)
        ctx.addRect(ctx.boundingBoxOfClipPath)
        ctx.addPath(path)
        ctx.setFillColor(ink.withAlphaComponent(0.20).cgColor)
        ctx.fillPath(using: .evenOdd)
        ctx.restoreGState()
        // 内缘在接近臀部时收细，避免横向描边把尾巴切成独立的一块。
        let bounds = path.boundingBoxOfPath
        ctx.addPath(path)
        ctx.setLineWidth(2.65)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        let start = tail.point(0, 1)
        let colors = [ink.withAlphaComponent(0.04).cgColor, ink.cgColor]
        let space = CGColorSpaceCreateDeviceRGB()
        if let fade = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(fade, startCenter: start, startRadius: 0, endCenter: start,
                                   endRadius: min(32, tail.reach * 0.3), options: .drawsAfterEndLocation)
        } else {
            ctx.setFillColor(ink.cgColor)
            ctx.fill(bounds.insetBy(dx: -2, dy: -2))
        }
    }

    private func napFur(in ctx: CGContext, tail: NapTail) {
        let rump = art?.rumpColor ?? fur
        let base: NSColor = switch breed {
        case .russian, .blueWhite, .gold, .silver, .sphynx, .smoke, .devon:
            HexColor.mix(rump, tailTint, 0.19)
        case .black, .tuxedo: HexColor.mix(tailTint, rump, 0.55)
        default: tailTint
        }
        let colors = [rump.cgColor, base.cgColor, HexColor.mix(base, ink, 0.075).cgColor]
        let end: CGFloat = breed.isPoint ? 0.68 : 0.55
        guard let ramp = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                    locations: [0, end, 1])
        else {
            ctx.setFillColor(base.cgColor)
            ctx.fill(ctx.boundingBoxOfClipPath)
            return
        }
        ctx.drawLinearGradient(ramp, start: CGPoint(x: tail.root.x + 25, y: tail.root.y),
                               end: tail.point(1, -1), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    private func napMarkings(in ctx: CGContext, tail: NapTail) {
        guard breed.striped || breed == .tortie || breed == .calico else { return }
        let patch = breed == .calico || breed == .tortie
        let color = breed == .tortie ? light : marking
        let alpha: CGFloat = switch breed {
        case .cream: 0.26
        case .exotic, .orangeWhite: 0.52
        case .orange, .fold, .maine: 0.78
        default: 0.95
        }
        let width: CGFloat = patch ? 0.22 : 0.12
        let count = patch ? 2 : 4
        for index in 0 ..< count {
            let along = (CGFloat(index) + 0.29) / CGFloat(count)
            let band = CGMutablePath()
            band.move(to: tail.point(along, -1.5))
            band.addCurve(to: tail.point(along + 0.04, 1.5), control1: tail.point(along - 0.14, -0.4),
                          control2: tail.point(along - 0.07, 0.65))
            band.addLine(to: tail.point(along + width, 1.5))
            band.addCurve(to: tail.point(along + width, -1.5), control1: tail.point(along + width * 0.44, 0.5),
                          control2: tail.point(along + width * 0.52, -0.6))
            paint(band, in: ctx, color: color.withAlphaComponent(alpha))
        }
    }
}
