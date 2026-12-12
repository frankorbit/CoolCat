import AppKit

extension CatRig {
    var plumeArt: BreedArt? {
        breed.tuft ? art : nil
    }

    func drawFoldedPlume(in ctx: CGContext, gait: Gait) {
        guard let rest = gait.rest, rest.fold > 0, let plumeArt else { return }
        plumeArt.sleepingPlume(in: ctx, gait: gait, rest: rest, rig: self)
    }
}

extension BreedArt {
    /// 同一束长毛从臀侧扫到爪边。尾尖随骨盆降低，落地时只压扁接触地面的绒毛。
    fileprivate func sleepingPlume(in ctx: CGContext, gait: CatRig.Gait, rest: CatRig.Rest, rig: CatRig) {
        let pose = gait.pose
        let base = CGPoint(x: guide.tail[2], y: guide.tail[3])
        let root = CGPoint(x: 245 + (base.x - center + 4) * Self.unit,
                           y: 425 + (base.y - ground) * Self.unit + rest.drop)
        let swing = rest.fold * 0.48 + rest.tuck * 0.52
        let sway = sin(pose.time * 3) * 0.065 + sin(pose.phase) * 0.024
        let angle = sway * (1 - swing) + (.pi * 0.395 + 0.014 * sin(pose.time * 1.7)) * swing
        // 原画中尾毛下缘距转轴的高度，以及卧姿时向前爪方向的偏移量。
        let (span, shift): (CGFloat, CGFloat) = switch rig.breed {
        case .persian: (61, 52)
        case .maine: (34, 42)
        case .ragdoll: (42, 19)
        default: (28, 19)
        }
        let depth = 1 - 0.235 * swing
        let floor = 424 - span * Self.unit * depth
        ctx.saveGState()
        defer { ctx.restoreGState() }
        plumeRoot(in: ctx, rig: rig, rest: rest, swing: swing)
        // 仅在尾毛图层内交叠底绒，避免影响身体和后腿的透明度。
        ctx.beginTransparencyLayer(in: CGRect(x: -65, y: -70, width: 475, height: 530), auxiliaryInfo: nil)
        ctx.saveGState()
        ctx.translateBy(x: root.x + (rest.tailRoot.x - root.x + shift) * swing,
                        y: root.y + (floor - root.y) * swing)
        ctx.scaleBy(x: Self.unit, y: Self.unit * depth)
        ctx.rotate(by: angle)
        ctx.translateBy(x: -base.x, y: -base.y)
        draw(in: ctx, clip: plumeMask)
        ctx.restoreGState()
        let fade = [NSColor.clear.cgColor, NSColor.black.cgColor]
        let edge = 397 + 91 * (1 - swing)
        if let ramp = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: fade as CFArray,
            locations: [0, 1]
        ) {
            ctx.setBlendMode(.destinationOut)
            ctx.drawLinearGradient(ramp, start: CGPoint(x: 65, y: edge - 52), end: CGPoint(x: 82, y: edge),
                                   options: .drawsAfterEndLocation)
        }
        ctx.endTransparencyLayer()
    }

    private var plumeMask: CGPath {
        let mask = CGMutablePath()
        let end = guide.tail.count - 2
        mask.begin(box.minX, box.minY)
        mask.edge(box.minX, guide.tail[1])
        for index in Swift.stride(from: 0, through: end, by: 2) {
            mask.edge(guide.tail[index], guide.tail[index + 1])
        }
        mask.edge(guide.tail[end], guide.tail[end + 1] - 16)
        mask.edge(guide.jaw[0] - 2, guide.tail[end + 1] - 19)
        mask.edge(guide.jaw[0] - 2, box.minY)
        mask.closeSubpath()
        return mask
    }

    private func plumeRoot(in ctx: CGContext, rig: CatRig, rest: CatRig.Rest, swing: CGFloat) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        let phase = min(1, max(0, (swing - 0.21) / 0.64))
        guard phase > 0 else { return }
        let spread = phase * phase * (3 - 2 * phase)
        let left = rest.tailRoot.x - 11 * spread + 22 * (1 - spread)
        let top = rest.tailRoot.y - 38 - 83 * (1 - spread)
        ctx.translateBy(x: left, y: top)
        let width = rig.breed == .cream ? 0.83 : 1
        ctx.scaleBy(x: spread * width, y: spread * (424 - top - 75 * (1 - spread)) / 132)
        let root = CGMutablePath()
        root.begin(37, 2)
        root.arcTo(3, 20, 7, 78)
        root.arcTo(10, 71, 14, 68)
        root.arcTo(7, 112, 65, 124)
        root.arcTo(57, 120, 51, 111)
        root.arcTo(84, 138, 150, 129)
        root.arcTo(134, 125, 124, 117)
        root.arcTo(192, 142, 245, 86)
        root.arcTo(235, 92, 215, 93)
        root.arcTo(241, 74, 233, 28)
        let base = rig.breed == .maine ? HexColor.mix(rig.tailTint, rig.marking, 0.55) : rumpColor
        let dark = HexColor.mix(base, rig.ink, 0.3)
        ctx.saveGState()
        ctx.addPath(root)
        ctx.clip()
        let colors = [base.cgColor, dark.cgColor]
        let space = CGColorSpaceCreateDeviceRGB()
        if let ramp = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(ramp, start: CGPoint(x: 112, y: 46), end: CGPoint(x: 100, y: 141),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        } else {
            rig.paint(root, in: ctx, color: base)
        }
        let lock = CGMutablePath()
        lock.begin(15, 33)
        lock.arcTo(30, 112, 125, 130)
        lock.arcTo(94, 114, 81, 80)
        lock.arcTo(125, 120, 195, 115)
        lock.arcTo(130, 117, 82, 38)
        lock.arcTo(77, 64, 83, 79)
        lock.arcTo(47, 70, 15, 33)
        rig.paint(lock, in: ctx, color: rig.ink.withAlphaComponent(0.16))
        ctx.restoreGState()
        rig.stroke(root, in: ctx, width: 2.5)
    }
}
