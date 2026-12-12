import CoreGraphics
import Foundation

// 从首次回头到复位，慢走时应与刷新率无关。
for rate in [30, 60, 120] {
    var glance = RoamGlance()
    let interval = 1 / CGFloat(rate)
    for frame in 1 ... 8 * rate {
        glance.update(elapsed: interval, pose: .walk, pointer: nil, random: { 0.5 })
        switch frame {
        case 5 * rate:
            precondition(abs(glance.gaze.yaw - 0.74) < 0.01)
        case 6 * rate:
            precondition(glance.gaze.yaw < 0.14 && glance.gaze.tilt > 0.09)
        case 8 * rate:
            precondition(abs(glance.gaze.yaw - 0.74) < 0.01 && abs(glance.gaze.tilt) < 0.01)
        default:
            break
        }
    }
}

// 短步段之间保留等待时间，远处光标不占用视线，任务打断后清除残余偏移。
do {
    var glance = RoamGlance()
    let distant = CGVector(dx: 160, dy: 0)
    for _ in 0 ..< 3 {
        glance.update(elapsed: 2, pose: .walk, pointer: distant, random: { 0.99 })
        glance.update(elapsed: 0.5, pose: .sit, pointer: nil, random: { 0.99 })
        precondition(abs(glance.gaze.tilt) < 0.001)
    }
    glance.update(elapsed: 1.9, pose: .walk, pointer: distant, random: { 0.99 })
    precondition(abs(glance.gaze.yaw - 0.74) < 0.01)
    glance.update(elapsed: 0.4, pose: .walk, pointer: distant, random: { 0.99 })
    precondition(glance.gaze.yaw < 0.15 && glance.gaze.pupils == .zero)
    glance.update(elapsed: 0.3, pose: nil, pointer: .zero)
    precondition(glance.gaze.yaw > 0.99 && abs(glance.gaze.tilt) < 0.01)
}

// 停步后只抽一次概率，光标靠近时抢占回头，动作结束不要恢复过期的歪头。
do {
    var glance = RoamGlance()
    glance.update(elapsed: 1, pose: .walk, pointer: nil, random: { 0 })
    glance.update(elapsed: 0.4, pose: .stand, pointer: nil, random: { 0 })
    precondition(glance.gaze.tilt < -0.14)
    let pointer = CGVector(dx: 70, dy: -50)
    glance.update(elapsed: 0.4, pose: .sit, pointer: pointer)
    precondition(glance.gaze.tilt > -0.01 && glance.gaze.pupils.dx > 0.2 && glance.gaze.pupils.dy < -0.1)
    for _ in 0 ..< 60 {
        glance.update(elapsed: 1 / 60, pose: .sit, pointer: nil, random: { fatalError("重复抽取停步概率") })
    }
    precondition(glance.gaze.yaw > 0.99)
    for pose in [RoamPose.run, .air, .climb, .stalk, .kick, .curl] {
        glance.update(elapsed: 0.5, pose: .walk, pointer: CGVector(dx: -90, dy: 60))
        precondition(glance.gaze.yaw < 0.02 && glance.gaze.pupils.dy > 0.1)
        glance.update(elapsed: 0.3, pose: pose, pointer: pointer)
        precondition(glance.gaze.yaw > 0.99 && abs(glance.gaze.pupils.dy) < 0.01)
    }
}

/// 以相同路线分别驱动两只猫，覆盖左右行走、缩放和屏幕坐标翻转。
func checkRoute(start: CGFloat, scale: CGFloat, direction: CGFloat) {
    var world = RoamWorld(
        floor: RoamSurface(id: 0, minX: 0, maxX: 5000, y: 40),
        windowTops: [], seat: CGPoint(x: start, y: 180),
        homeRect: CGRect(x: start - 100, y: 60, width: 200, height: 200),
        keyIdle: 100, userActive: false, mustStayHome: false, scale: scale
    )
    var baseline = RoamDirector(random: { 0.5 })
    var tracked = baseline
    baseline.goOutNow()
    tracked.goOutNow()
    var frames = 0
    var sawGlance = false
    for _ in 0 ..< 720 {
        world.cursor = nil
        _ = baseline.update(dt: 1 / 60, world: world)
        world.cursor = CGPoint(x: tracked.pos.x - 40 * direction * scale, y: tracked.pos.y + 120 * scale)
        _ = tracked.update(dt: 1 / 60, world: world)
        precondition(baseline.pos == tracked.pos && baseline.gaitPhase == tracked.gaitPhase)
        precondition(baseline.facing == tracked.facing && baseline.activity == tracked.activity)
        if tracked.pose == .walk {
            frames += 1
            if frames > 30 {
                precondition(tracked.facing == direction)
                precondition(tracked.gaze.pupils.dx < -0.18 && tracked.gaze.pupils.dy < -0.1)
                precondition(baseline.gaze.pupils == .zero)
                sawGlance = sawGlance || abs(baseline.gaze.tilt) > 0.08
            }
        }
    }
    precondition(frames > 600 && sawGlance)
}

checkRoute(start: 250, scale: 0.75, direction: 1)
checkRoute(start: 4750, scale: 1.5, direction: -1)
print("漫游视线测试通过")
