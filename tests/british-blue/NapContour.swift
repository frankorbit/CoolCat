import AppKit

/// 在臀部与尾根交界处，从画布外侧逐行检查实色描边，排除投影和毛色。
func checkNapContour() {
    let width = 128
    let height = 68
    for direction: CGFloat in [-1, 1] {
        for curl: CGFloat in [0.4, 0.65, 0.85, 1] {
            for time: CGFloat in [0.9, 2.6] {
                let pose = CatRenderer.WalkerPose(pose: .curl, phase: 0, facing: direction, air: 0,
                                                  time: time, blink: false, curl: curl, asleep: curl == 1)
                let sample = pixels(width: width, height: height) { ctx in
                    ctx.scaleBy(x: 4, y: 4)
                    ctx.translateBy(x: direction > 0 ? -26 : -132, y: -152)
                    CatRenderer.drawWalker(in: ctx, pose: pose)
                }
                let stride = sample.count / height
                for row in 0 ..< height {
                    let outlined = (0 ..< width).contains { column in
                        let pixel = row * stride + column * 4
                        return sample[pixel + 3] > 220 && sample[pixel] < 95
                    }
                    precondition(outlined, "尾根轮廓断开，蜷缩进度为 \(curl)，采样行为 \(row)")
                }
            }
        }
    }
}
