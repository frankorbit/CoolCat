import AppKit

/// 腹线和阴影都应被近前腿挡住。沿小臂中线取样，与同一色彩空间中的实色毛皮比较。
func checkForelegOcclusion(_ blue: CatRig) {
    let furSample = pixels(width: 1, height: 1) { ctx in
        ctx.setFillColor(blue.fur.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    for tick in 30 ... 78 {
        let yaw = CGFloat(tick) / 100
        var pose = CatRenderer.WalkerPose(pose: .walk, phase: 0, facing: 1, air: 0, time: 0, blink: false)
        pose.turnScale = yaw
        let profile = 1.5 * yaw - 0.5 * yaw * yaw * yaw
        let frame = CatRig.Gait(pose: pose, profile: profile, moving: 0, running: 0, bob: 0, flight: 0)
        let foot = frame.step(front: true, near: true)
        let (back, tip) = frame.legRoot(front: true, near: true, foot: foot)
        let shoulder = (back.x + tip.x) / 2
        for row: CGFloat in [339, 349, 359, 369] {
            let fraction = (row - back.y) / (foot.center.y - 26 - back.y)
            let sample = pixels(width: 1, height: 1) { ctx in
                ctx.translateBy(x: -shoulder - (foot.center.x - shoulder) * fraction, y: -row)
                blue.drawStride(in: ctx, gait: frame)
            }
            precondition(sample[3] == 255 && sample[0] >= furSample[0] - 1, "近前腿被腹线穿过，转身进度为 \(yaw)")
        }
    }
}

/// 远肩换层时应当已经藏在近肩下。跨过这一瞬间，前腿区域不应有可见的像素跳变。
func checkShoulderCrossing(_ blue: CatRig) {
    let crossing = CatRig.Gait.foreCrossing
    for direction: CGFloat in [-1, 1] {
        func render(_ turn: CGFloat) -> Data {
            let yaw = 1 - turn
            var pose = CatRenderer.WalkerPose(pose: .walk, phase: 0, facing: direction, air: 0, time: 0, blink: false)
            pose.turnScale = direction * yaw
            let frame = CatRig.Gait(pose: pose, profile: 1.5 * yaw - 0.5 * yaw * yaw * yaw,
                                    moving: 0, running: 0, bob: 0, flight: 0)
            let planted = frame.step(front: true, near: false)
            let passing = frame.step(front: true, near: true)
            precondition(abs(planted.center.x - passing.center.x) < 3)
            precondition(frame.chestExposure == (turn > crossing ? 1 : 0))
            return pixels(width: 400, height: 280) { ctx in
                ctx.scaleBy(x: 2, y: 2)
                ctx.translateBy(x: -164, y: -291)
                blue.drawStride(in: ctx, gait: frame)
            }
        }

        let before = render(crossing + 0.0000001)
        let after = render(crossing - 0.0000001)
        // 允许光栅化取整，腹线或描边如果穿过前腿，色差会远大于这个值。
        precondition(zip(before, after).allSatisfy { abs(Int($0) - Int($1)) <= 4 })
    }
}

/// 后爪坐标连续仍可能整块露出大腿。沿膝盖内侧找第一行深色描边，追踪腹线向腿根的过渡。
func checkHindContour(_ blue: CatRig) {
    for direction: CGFloat in [-1, 1] {
        var pose = CatRenderer.WalkerPose(pose: .walk, phase: 0, facing: direction, air: 0, time: 0, blink: false)
        var rows = [Int]()
        for tick in 50 ... 100 {
            let yaw = CGFloat(tick) / 100
            pose.turnScale = direction * yaw
            let frame = CatRig.Gait(pose: pose, profile: 1.5 * yaw - 0.5 * yaw * yaw * yaw,
                                    moving: 0, running: 0, bob: 0, flight: 0)
            let width = 40
            let height = 90
            let sample = pixels(width: width, height: height) { ctx in
                ctx.translateBy(x: -156, y: CGFloat(height) + 291)
                ctx.scaleBy(x: 1, y: -1)
                blue.drawStride(in: ctx, gait: frame)
            }
            let stride = sample.count / height
            let row = (0 ..< height).first { line in
                (0 ..< width).contains { column in
                    let offset = line * stride + column * 4
                    return sample[offset + 3] > 200 && sample[offset] < 90
                }
            }
            guard let row else { preconditionFailure("后腿内侧轮廓中断，转身进度为 \(yaw)") }
            rows.append(row)
        }
        precondition(rows[0] - rows[rows.count - 1] > 30)
        // 每次采样间隔约为正常转身的五分之一帧。
        for (start, end) in zip(rows, rows.dropFirst()) {
            precondition(abs(end - start) <= 8, "后腿内侧轮廓跳变")
        }
    }
}

/// 出弯时两只后爪可以交错，支撑爪露出时必须仍在近侧。绘图坐标向下为正。
func checkHindDepth(_ frame: CatRig.Gait, support: CGPoint, passing: CGPoint) {
    guard frame.travel > 0 else { return }
    precondition(support.y > passing.y, "支撑爪与绕行爪的远近关系反转")
    func hipCenter(near: Bool) -> CGFloat {
        let step = frame.step(front: false, near: near)
        let (back, tip) = frame.legRoot(front: false, near: near, foot: step)
        return (back.x + tip.x) / 2
    }
    // 坐标已镜像到朝右。即使远后爪落在更靠左的位置，两侧腿根也不能对调。
    precondition(hipCenter(near: true) < hipCenter(near: false), "转身时左右胯出现交叉")
}
