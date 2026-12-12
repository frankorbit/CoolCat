import AppKit

extension CatRig {
    /// 所有坐标都在步态坐标系里，脚底固定在 425。先收腿，再把头搁到前爪上。
    struct Rest {
        let fold: CGFloat
        let tuck: CGFloat
        let drop: CGFloat
        let chin: CGFloat
        let breath: CGFloat
        let rump: CGFloat
        let tailRoot: CGPoint

        init(rig: CatRig, pose: CatRenderer.WalkerPose) {
            func ease(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
                let progress = max(0, min(1, (pose.curl - start) / (end - start)))
                return progress * progress * (3 - 2 * progress)
            }
            fold = ease(0, 0.62)
            tuck = ease(0.18, 1)
            breath = sin(pose.time * 1.8) * 2.8 * tuck
            if let art = rig.art {
                let legs = art.guide.legs
                let clearance = (art.ground - legs[8]) * BreedArt.unit
                drop = max(0, clearance - 6) * fold - breath
                rump = 245 + (legs[0] - art.center) * BreedArt.unit
                let back = art.guide.tail[art.guide.tail.count - 1] - 3
                let crest = 425 + (back - art.ground) * BreedArt.unit + drop
                let height = max(crest + 42, min(365, crest + 116))
                tailRoot = CGPoint(x: rump + 6 * BreedArt.unit, y: height)
                let jaw = art.guide.jaw
                let depth = stride(from: 1, to: jaw.count, by: 2).map { jaw[$0] }.max() ?? art.eyeLine.y
                chin = min(45, depth - art.eyeLine.y) * BreedArt.unit
            } else {
                drop = (419 - rig.backY(360)) * fold - breath
                rump = 87
                tailRoot = CGPoint(x: 87, y: 300 + drop)
                chin = 37 * CatRenderer.walkerHeadRadius(for: rig.spec) / 46 * CatRig.headAspect.height / Gait.scale
            }
        }

        func head(from standing: CGPoint) -> CGPoint {
            let horizontal = standing.x + (316 - standing.x) * tuck
            let lowered = standing.y + drop
            let pillow = 399 - chin - breath * 0.38
            return CGPoint(x: horizontal, y: lowered + (pillow - lowered) * tuck)
        }

        func paw(_ step: Step, front: Bool, near: Bool) -> Step {
            let reach: CGFloat = front ? (near ? 367 : 402) : (near ? max(183, rump + 81) : max(142, rump + 59))
            let shift = front ? 19 * tuck : 0
            let target = reach - shift
            return Step(center: CGPoint(x: step.center.x + (target - step.center.x) * fold,
                                        y: step.center.y - (front ? 0 : 8 * tuck)),
                        roll: step.roll, flex: step.flex)
        }
    }

    func restingGait(_ pose: CatRenderer.WalkerPose) -> Gait {
        let rest = Rest(rig: self, pose: pose)
        return Gait(pose: pose, profile: 1, moving: 0, running: 0,
                    bob: sin(pose.time * 2.2) * 0.6 * (1 - rest.fold) / Gait.scale, flight: 0, rest: rest)
    }
}

extension CatRig.Gait {
    func place(in ctx: CGContext) {
        let feet = CatRenderer.walkerFeet
        ctx.translateBy(x: feet.x, y: feet.y - (bob + flight) * Self.scale)
        ctx.scaleBy(x: Self.scale, y: Self.scale)
        ctx.translateBy(x: -245, y: -425)
    }

    func anchor(for rig: CatRig) -> CGPoint {
        let start = rig.art?.headPosition(self) ?? CGPoint(x: head.x, y: head.y + rig.backDrop)
        return rest?.head(from: start) ?? start
    }

    func headCenter(for rig: CatRig) -> CGPoint {
        let point = anchor(for: rig)
        let feet = CatRenderer.walkerFeet
        return CGPoint(x: feet.x + (point.x - 245) * Self.scale,
                       y: feet.y + (point.y - 425 - bob - flight) * Self.scale)
    }
}

extension CatRig {
    func drawTrailingTail(in ctx: CGContext, gait: Gait) {
        if let rest = gait.rest, rest.fold > 0, plumeArt != nil { return }
        ctx.saveGState()
        if (gait.rest?.fold ?? 0) < 1 {
            tuckTail(in: ctx, gait: gait)
            drawRaisedTail(in: ctx, gait: gait)
        }
        ctx.restoreGState()
    }

    private func tuckTail(in ctx: CGContext, gait: Gait) {
        guard let rest = gait.rest else { return }
        let pivot: CGPoint
        if let art {
            let base = art.guide.tail
            pivot = CGPoint(x: 245 + (base[2] - art.center + 4) * BreedArt.unit,
                            y: 425 + (base[3] - art.ground) * BreedArt.unit + rest.drop)
        } else {
            pivot = CGPoint(x: 132, y: 260 + rest.drop)
        }
        // 先从髋部往下摆，尾尖扫过身体后方时缩短投影。
        let swing = rest.fold
        let behind = max(0, (swing - 0.36) / 0.64)
        let angle = -2.46 * swing
        let depth = 1 - 0.51 * sin(angle) * sin(angle) - 0.26 * behind
        ctx.translateBy(x: pivot.x + 88 * behind * behind, y: pivot.y)
        ctx.scaleBy(x: depth, y: 1 - 0.71 * behind)
        ctx.rotate(by: angle)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)
    }
}

extension CatRenderer {
    static func clipRestingRuff(in ctx: CGContext, head: CGPoint) {
        // 长毛在爪背上铺开，随下巴接触地面逐步收起。
        let chin = walkerFeet.y - 3
        let ruff = CGMutablePath()
        ruff.begin(head.x - 75, chin - 200)
        ruff.edge(head.x - 75, chin - 44)
        ruff.arcTo(head.x - 54, chin - 6, head.x - 18, chin - 3)
        ruff.arcTo(head.x - 8, chin + 1, head.x + 7, chin)
        ruff.arcTo(head.x + 4, chin - 1, head.x + 3, chin - 3)
        ruff.arcTo(head.x + 17, chin, head.x + 27, chin - 6)
        ruff.edge(head.x + 23, chin - 7)
        ruff.arcTo(head.x + 38, chin - 6, head.x + 46, chin - 13)
        ruff.edge(head.x + 41, chin - 13)
        ruff.arcTo(head.x + 54, chin - 14, head.x + 61, chin - 24)
        ruff.edge(head.x + 57, chin - 23)
        ruff.arcTo(head.x + 69, chin - 29, head.x + 75, chin - 49)
        ruff.edge(head.x + 75, chin - 200)
        ruff.closeSubpath()
        ctx.addPath(ruff)
        ctx.clip()
    }
}
