import AppKit

/// 排除低透明度的接地阴影，测量整只猫的实色面积，避免只测脸宽漏掉躯干突然缩小。
private func jumpArea(_ pose: CatRenderer.WalkerPose) -> CGFloat {
    let size = Int(CatRenderer.walkerCanvas.width)
    let image = pixels(width: size, height: size) { ctx in
        CatRenderer.drawWalker(in: ctx, pose: pose)
    }
    var area = 0
    let rowBytes = image.count / size
    for row in 0 ..< size {
        for column in 0 ..< size where image[row * rowBytes + column * 4 + 3] > 160 {
            precondition(row > 0 && row < size - 1 && column > 0 && column < size - 1, "跳跃轮廓被裁切")
            area += 1
        }
    }
    return CGFloat(area)
}

/// 从键盘两侧实际出发，连续检查蓄力、离地、着地和迈出第一步。
func checkDeskJump(direction: CGFloat, rate: CGFloat) {
    let start: CGFloat = direction < 0 ? 1060 : 190
    let world = RoamWorld(floor: RoamSurface(id: 0, minX: 0, maxX: 1600, y: 40), windowTops: [],
                          seat: CGPoint(x: start, y: 140),
                          homeRect: CGRect(x: start - 184, y: 46, width: 360, height: 320),
                          keyIdle: 100, userActive: false, mustStayHome: false,
                          scale: CatRenderer.walkerArtScale, gait: CatRig.roamGait())
    var director = RoamDirector(random: { 0.5 })
    director.goOutNow()
    let standing = jumpArea(.init(pose: .stand, phase: 0, facing: direction, air: 0, time: 0, blink: false))
    var last = standing
    var poses = [RoamPose]()
    for frame in 0 ..< Int(2 * rate) {
        _ = director.update(dt: 1 / rate, world: world)
        let pose = CatRenderer.WalkerPose(
            pose: director.pose, phase: director.gaitPhase, facing: director.facing, air: director.airProgress,
            time: CGFloat(frame) / rate, blink: false, runBlend: director.runBlend, moveBlend: director.moveBlend,
            crouchProgress: director.crouchProgress, landProgress: director.landProgress,
            skidding: director.isSkidding,
            turnScale: director.turnScale, pivot: director.pivot, gaze: director.gaze
        )
        if poses.last != pose.pose { poses.append(pose.pose) }
        let area = jumpArea(pose)
        precondition(abs(area / standing - 1) < 0.15, "跳跃体型异常 \(frame) \(pose.pose) \(area / standing)")
        precondition(abs(area / last - 1) < 0.08, "相邻帧突变 \(frame) \(pose.pose) \(area / last)")
        last = area
        if pose.pose == .walk { break }
        precondition(pose.facing == direction)
    }
    precondition(poses == [.crouch, .air, .land, .stand, .walk] || poses == [.crouch, .air, .land, .walk])
}
