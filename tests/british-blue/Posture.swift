import AppKit

/// 以实际窗口倍率对齐脚底，测量眼睛附近连续的不透明像素，排除翘起的尾巴。
func checkPostureSize() {
    let width = 320
    let height = 240
    func measure(_ draw: (CGContext) -> Void) -> (cheeks: Int, ears: Int) {
        let image = pixels(width: width, height: height) { ctx in
            ctx.translateBy(x: 160, y: CGFloat(height) - 200)
            ctx.scaleBy(x: 1, y: -1)
            draw(ctx)
        }
        let stride = image.count / height
        var cheeks = 0
        var ears = height
        // 低于眼线 7 点后，走路时脸颊会与背部连成一片。
        for row in 0 ..< 90 {
            var run = 0
            for column in 0 ..< width {
                if image[row * stride + column * 4 + 3] > 200 {
                    run += 1
                    ears = min(ears, row)
                    if row >= 78 { cheeks = max(cheeks, run) }
                } else {
                    run = 0
                }
            }
        }
        return (cheeks, ears)
    }
    let desk = measure { ctx in
        let seat = CatPhysics.seatAnchor
        ctx.translateBy(x: -seat.x, y: -seat.y - 11)
        CatRenderer.draw(in: ctx, physics: CatPhysics(), showPermissionPill: false)
    }
    precondition((96 ... 101).contains(desk.cheeks), "桌面脸宽异常 \(desk)")
    for direction: CGFloat in [-1, 1] {
        for pose in [RoamPose.sit, .stand, .walk] {
            let result = measure { ctx in
                ctx.scaleBy(x: CatRenderer.walkerArtScale, y: CatRenderer.walkerArtScale)
                ctx.translateBy(x: -CatRenderer.walkerFeet.x, y: -CatRenderer.walkerFeet.y)
                CatRenderer.drawWalker(in: ctx, pose: .init(pose: pose, phase: 0.9, facing: direction, air: 0,
                                                            time: 1, blink: false, moveBlend: pose == .walk ? 1 : 0))
            }
            precondition(abs(result.cheeks - desk.cheeks) <= 3, "切换姿势时脸宽变化过大 \(pose) \(result)")
            precondition(abs(result.ears - desk.ears) <= 6, "切换姿势时头部高度变化过大 \(pose) \(result)")
        }
    }
}
