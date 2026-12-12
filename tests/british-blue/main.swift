import AppKit

let url = URL(fileURLWithPath: "Resources/pets/british-blue.json")
let spec = try JSONDecoder().decode(PetSpec.self, from: Data(contentsOf: url))
precondition(spec.validate().isEmpty)
let settings = CatSettings.shared
settings.persistChanges = false
settings.coatTheme = spec.style.baseCoat
settings.accessory = .none
PetLibrary.shared.previewOverride = spec

/// 同名的旧版名片仍走通用纯色画法。
var legacy = spec
legacy.shape.earStyle = .pointed
precondition(CatRig(legacy) == nil)
guard let blue = CatRig(spec), let thumbnail = blue.thumbnail() else { fatalError("无法生成英短缩略图") }
let bitmap = NSBitmapImageRep(cgImage: thumbnail)
let size = bitmap.pixelsWide
precondition(size == bitmap.pixelsHigh)
for index in 0 ..< size {
    for edge in [0, size - 1] {
        precondition(bitmap.colorAt(x: index, y: edge)?.alphaComponent == 0)
        precondition(bitmap.colorAt(x: edge, y: index)?.alphaComponent == 0)
    }
}

precondition(bitmap.colorAt(x: size / 2, y: size / 2)?.alphaComponent == 1)

let physics = CatPhysics()
func hit(_ point: CGPoint) -> CatHitZone {
    CatRenderer.hitTest(point: point, physics: physics, showPermissionPill: false)
}

precondition(hit(CGPoint(x: 215, y: 85)) == .head)
precondition(hit(CGPoint(x: 231, y: 122)) == .head)
precondition(hit(CGPoint(x: 237, y: 122)) == .none)
precondition(hit(KeyboardLayout.canvasPoint(for: .j)) == .body)

precondition(hit(CatPhysics.mouseBaseCenter) == .body)
precondition(hit(CGPoint(x: 180, y: 285)) == .none)
for cap in KeyboardLayout.keycaps {
    let point = KeyboardLayout.canvasPoint(for: cap.key)
    precondition(CatRig.deskBounds.contains(point))
    precondition(hit(point) == .body)
    let center = cap.normalizedCenter
    precondition(point == CatRig.keyPoint(column: 1 - center.x, row: 1 - center.y))
}

// 切回旧版或其他猫时，原键盘与鼠标的坐标不受影响。
PetLibrary.shared.previewOverride = legacy
precondition(KeyboardLayout.canvasPoint(for: .escape).y > 270)
precondition(CatPhysics.mouseBaseCenter == CGPoint(x: 78, y: 258))
PetLibrary.shared.previewOverride = spec

func pixels(width: Int = 360, height: Int = 320, _ draw: (CGContext) -> Void) -> Data {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
        let buffer = context.data else { fatalError("无法创建离屏画布") }
    draw(context)
    return Data(bytes: buffer, count: context.bytesPerRow * context.height)
}

func desk() -> Data {
    pixels { CatRenderer.draw(in: $0, physics: physics, showPermissionPill: false) }
}

let seated = desk()
let key = KeyboardLayout.canvasPoint(for: .j)
physics.leftPaw.x.value = key.x
physics.leftPaw.y.value = key.y
let typing = desk()
physics.leftPaw.x.value = CatPhysics.mouseBaseCenter.x
physics.leftPaw.y.value = CatPhysics.mouseBaseCenter.y
precondition(seated != typing && typing != desk())

// 固定四肢与时间，只改变朝向，检查左右行走时的斜脸和眨眼。
for direction: CGFloat in [-1, 1] {
    var pose = CatRenderer.WalkerPose(pose: .walk, phase: 1, facing: direction, air: 0, time: 1, blink: false)
    let forward = pixels { CatRenderer.drawWalker(in: $0, pose: pose) }
    pose.gaze.yaw = 0.12
    let turned = pixels { CatRenderer.drawWalker(in: $0, pose: pose) }
    pose.blink = true
    let closed = pixels { CatRenderer.drawWalker(in: $0, pose: pose) }
    precondition(forward != turned && turned != closed)
}

// 两爪按相邻键时，接触点仍落在各自的趾尖内。
let adjacent = CatPhysics()
let left = KeyboardLayout.canvasPoint(for: .h)
let right = KeyboardLayout.canvasPoint(for: .g)
adjacent.leftPaw.x.value = left.x
adjacent.leftPaw.y.value = left.y
adjacent.rightPaw.x.value = right.x
adjacent.rightPaw.y.value = right.y
let leftCenter = CatRig.pawContact(target: left, side: -1, physics: adjacent)
let rightCenter = CatRig.pawContact(target: right, side: 1, physics: adjacent)
precondition(rightCenter.x - leftCenter.x >= 34)
precondition(abs(leftCenter.x - left.x) <= 14 && abs(rightCenter.x - right.x) <= 14)

/// 支撑期爪子的后移应与漫游窗口的前移抵消。
func gait(_ cycle: CGFloat, profile: CGFloat = 1, running: CGFloat = 0) -> CatRig.Gait {
    let pose = CatRenderer.WalkerPose(pose: .walk, phase: cycle * 2 * .pi, facing: 1, air: 0, time: 0, blink: false)
    return CatRig.Gait(pose: pose, profile: profile, moving: 1, running: running, bob: 0, flight: 0)
}

let strideLength = CatRig.roamGait().walkStride
precondition(strideLength == 72)
let first = gait(0.1).step(front: true, near: true)
let next = gait(0.5).step(front: true, near: true)
precondition(abs((first.center.x - next.center.x) * CatRig.Gait.scale - strideLength * 0.4) < 0.001)
let raised = gait(0.35).step(front: true, near: false)
precondition(raised.center.y < first.center.y - 35 && raised.flex > 0.8)

for near in [false, true] {
    let cycle: CGFloat = near ? 0 : 0.5
    let fore = gait(cycle).step(front: true, near: near)
    let hind = gait(cycle + 0.78).step(front: false, near: near)
    precondition(abs((fore.center.x - hind.center.x) * CatRig.Gait.scale - 0.78 * strideLength) < 0.001)
    precondition(abs(fore.center.y - hind.center.y) < 0.001)
}

// 两侧脚掌都要交替领先，慢走期间始终至少两脚着地。
for front in [false, true] {
    var previous: Bool?
    var changes = 0
    for index in 0 ... 1000 {
        let frame = gait(CGFloat(index) / 1000)
        let near = frame.step(front: front, near: true)
        let far = frame.step(front: front, near: false)
        let leading = near.center.x > far.center.x
        if let previous, leading != previous { changes += 1 }
        previous = leading
        precondition(min(near.flex, far.flex) < 0.001)
    }
    precondition(changes == 2)
}

// 独立正面站姿没有转向目标，两爪并排，后爪收在胸后。
for index in 0 ..< 32 {
    for running: CGFloat in [0, 0.5, 1] {
        let frame = gait(CGFloat(index) / 32, profile: 0, running: running)
        let left = frame.step(front: true, near: true).center
        let right = frame.step(front: true, near: false).center
        precondition(left.y == right.y && right.x - left.x > 60 && left.x + right.x == 490)
        for near in [false, true] {
            precondition(frame.step(front: false, near: near).center.y <= left.y - 24)
        }
    }
}

let extended = gait(0.375, running: 1).step(front: false, near: true)
precondition(extended.roll > 0.5 && extended.center.y < 400)

func visitorStride(_ pet: PetSpec) -> CGFloat {
    let profile = CatProfile(name: pet.name, breed: pet.name, coat: pet.style.baseCoat.rawValue,
                             eye: pet.style.baseCoat.signatureEye.rawValue, petID: pet.id,
                             accessory: CatAccessory.none.rawValue, petSpec: pet)
    return CatRig.roamGait(for: profile).walkStride
}

precondition(visitorStride(legacy) == 44)
PetLibrary.shared.previewOverride = legacy
precondition(CatRig.roamGait().walkStride == 44 && visitorStride(spec) == strideLength)
PetLibrary.shared.previewOverride = spec

for scale: CGFloat in [0.75, 1, 1.5] {
    let world = RoamWorld(floor: RoamSurface(id: 0, minX: 0, maxX: 5000, y: 40), windowTops: [],
                          seat: CGPoint(x: 250, y: 180), homeRect: CGRect(x: 150, y: 60, width: 200, height: 200),
                          keyIdle: 100, userActive: false, mustStayHome: false, scale: scale,
                          gait: CatRig.roamGait())
    var director = RoamDirector(random: { 0.5 })
    director.goOutNow()
    var samples = 0
    for _ in 0 ..< 1200 {
        let start = director.pos.x
        let phase = director.gaitPhase
        _ = director.update(dt: 1 / 60, world: world)
        if director.pose == .walk, director.moveBlend > 0.99 {
            let expected = (director.gaitPhase - phase) * strideLength * scale / (2 * .pi)
            precondition(abs(abs(director.pos.x - start) - expected) < 0.001)
            samples += 1
            if samples == 90 { break }
        }
    }
    precondition(samples == 90)
}

/// 同一只猫可以在任意一步掉头。领先的前爪先支撑，之后另一只接替。
func checkPivotContacts() {
    var sawFar = false
    var sawNear = false
    for index in 0 ..< 32 {
        let angle = CGFloat(index) * .pi / 16
        let pivot = RoamDirector.Pivot(phase: angle, moving: 1, running: 0)
        var pose = CatRenderer.WalkerPose(pose: .walk, phase: angle, facing: -1, air: 0, time: 0, blink: false)
        pose.pivot = pivot
        func frame(_ turn: CGFloat) -> CatRig.Gait {
            pose.turnScale = 1 - turn
            let yaw = 1 - turn
            let profile = 1.5 * yaw - 0.5 * yaw * yaw * yaw
            return CatRig.Gait(pose: pose, profile: profile, moving: 1 - turn, running: 0, bob: 0, flight: 0)
        }
        let start = frame(0)
        let near = start.step(front: true, near: true).center.x
        let far = start.step(front: true, near: false).center.x
        let lead = near >= far
        sawNear = sawNear || lead
        sawFar = sawFar || !lead
        let firstLanding = frame(0.48).step(front: true, near: !lead).center.x
        // 先抬哪只脚由步相决定，近侧始终落在局部坐标的左边。
        precondition(abs(firstLanding - (lead ? 302 : 232)) < 0.001)
        precondition(abs(frame(0.88).step(front: true, near: lead).center.x - (lead ? 232 : 302)) < 0.001)
        let hind = start.step(front: false, near: true).center.x
        for tick in 1 ..< 100 {
            let current = frame(CGFloat(tick) / 100)
            let supportingNear = tick <= 88 && (tick <= 48 ? lead : !lead)
            let support = current.step(front: true, near: supportingNear)
            let landing = tick <= 88 ? firstLanding : 302
            let expected = tick <= 48 ? max(near, far) : landing
            precondition(abs(support.center.x - expected) < 0.001)
            if tick > 48 { precondition(abs(support.center.y - 425) < 0.001) }
            if tick >= 88 {
                // 远侧后爪应在承重的前腿后面落地，不能从两条前腿的缝里冒出来。
                let tucked = current.step(front: false, near: false).center
                let planted = current.step(front: true, near: false).center
                precondition(abs(tucked.x - planted.x) < 1 && tucked.y < planted.y)
            }
            if tick <= 70 {
                let back = current.step(front: false, near: true)
                precondition(abs(back.center.x - hind) < 0.001)
            }
        }
    }
    precondition(sawNear && sawFar)
}

/// 按屏幕坐标比较转身中点两侧。同一只爪在镜像前后的远近标记可能不同。
func checkMidTurn(direction: CGFloat, phase: CGFloat) {
    func sample(_ time: CGFloat) -> (head: CGFloat, feet: [CGPoint]) {
        let yaw = time * direction
        let mirror: CGFloat = yaw < 0 ? -1 : 1
        var pose = CatRenderer.WalkerPose(pose: .walk, phase: phase, facing: direction, air: 0, time: 0, blink: false)
        pose.turnScale = yaw
        if time <= 0 { pose.pivot = RoamDirector.Pivot(phase: phase, moving: 1, running: 0) }
        let profile = abs(1.5 * yaw - 0.5 * yaw * yaw * yaw)
        let frame = CatRig.Gait(pose: pose, profile: profile, moving: 0, running: 0, bob: 0, flight: 0)
        let feet = [true, false].flatMap { front in
            // 追踪真实左右肢，排序会掩盖两只爪子互换的错误。
            [true, false].map { left in
                let point = frame.step(front: front, near: left == (mirror > 0)).center
                return CGPoint(x: (point.x - 245) * mirror, y: point.y)
            }
        }
        return ((frame.head.x - 245) * mirror, feet)
    }

    let before = sample(-0.0001)
    let after = sample(0.0001)
    precondition(abs(before.head - after.head) < 0.1)
    for (first, second) in zip(before.feet, after.feet) {
        precondition(hypot(first.x - second.x, first.y - second.y) < 0.1)
    }
    let center = sample(0)
    let support = direction > 0 ? 0 : 1
    precondition(center.head * direction > 0)
    precondition((sample(0.05).head - sample(-0.05).head) * direction > 10)
    precondition(abs(center.feet[support].y - 425) < 0.001)
    precondition(center.feet[1 - support].y < 415)
    // 探路爪继续抬起，臀部下方的后爪则沿相反方向收进来。
    let next = sample(0.15)
    let inner = 1 - support
    precondition(next.feet[inner].y < center.feet[inner].y)
    precondition(abs(next.feet[support].x - center.feet[support].x) < 0.001)
    precondition((after.feet[inner].x - before.feet[inner].x) * direction > 0.01)
    precondition((after.feet[inner + 2].x - before.feet[inner + 2].x) * direction < -0.03)
    precondition(center.feet[inner + 2].y < center.feet[support + 2].y - 10)
    precondition(center.feet[support + 2].y > 380)
}

/// 按入弯时的身份追踪后爪，先到位的一只撑住，另一只从它后面绕过一次。
func checkHindHandoff(direction: CGFloat, phase: CGFloat) {
    var pose = CatRenderer.WalkerPose(pose: .walk, phase: phase, facing: direction, air: 0, time: 0, blink: false)
    var contact: CGPoint?
    var crossed = false
    var previousGap: CGFloat = 0
    for tick in 70 ... 200 {
        let time = CGFloat(tick) / 100 - 1
        let yaw = time * direction
        pose.turnScale = yaw
        pose.pivot = time <= 0 ? RoamDirector.Pivot(phase: phase, moving: 1, running: 0) : nil
        let profile = abs(1.5 * yaw - 0.5 * yaw * yaw * yaw)
        let frame = CatRig.Gait(pose: pose, profile: profile, moving: 0, running: 0, bob: 0, flight: 0)
        func paw(near: Bool) -> CGPoint {
            let point = frame.step(front: false, near: near).center
            return CGPoint(x: (point.x - 245) * frame.travel, y: point.y)
        }
        let first = paw(near: frame.travel > 0)
        let second = paw(near: frame.travel <= 0)
        if tick == 70 { contact = first }
        if tick <= 140, let contact {
            precondition(hypot(first.x - contact.x, first.y - contact.y) < 0.001)
        }
        if first.x > second.x {
            crossed = true
        } else {
            precondition(!crossed)
        }
        if tick >= 140 { precondition(abs(second.y - 418) < 0.001) }
        checkHindDepth(frame, support: first, passing: second)
        // 远肩和近胯不能同时画在腹线外；近侧前爪迈过远前爪时，后者已落地。
        precondition(frame.chestExposure == 0 || frame.hipOcclusion == 1)
        if tick >= 128 {
            let planted = frame.step(front: true, near: false).center
            precondition(abs(planted.x - 278) < 0.001 && abs(planted.y - 418) < 0.001)
        }
        if (128 ... 162).contains(tick) {
            let fore = frame.step(front: true, near: true).center.x - 245
            let gap = fore - first.x
            precondition(gap >= previousGap && gap - previousGap < 5)
            if tick == 140 { precondition(gap > 10) }
            if tick == 150 { precondition(gap > 35) }
            if tick == 158 { precondition(gap > 58) }
            previousGap = gap
        }
    }
    precondition(crossed)
}

for index in 0 ..< 32 {
    for direction: CGFloat in [-1, 1] {
        checkMidTurn(direction: direction, phase: CGFloat(index) * .pi / 16)
        checkHindHandoff(direction: direction, phase: CGFloat(index) * .pi / 16)
    }
}

checkForelegOcclusion(blue)
checkShoulderCrossing(blue)
checkHindContour(blue)
checkNapContour()
checkPostureSize()
for rate: CGFloat in [30, 60, 120] {
    checkDeskJump(direction: -1, rate: rate)
    checkDeskJump(direction: 1, rate: rate)
}

/// 走远后模拟按键召回，检查两个方向的原地转向与出弯加速。
func checkReturn(direction: CGFloat, rate: CGFloat) {
    let start: CGFloat = direction > 0 ? 250 : 4750
    var world = RoamWorld(floor: RoamSurface(id: 0, minX: 0, maxX: 5000, y: 40), windowTops: [],
                          seat: CGPoint(x: start, y: 180),
                          homeRect: CGRect(x: start - 100, y: 60, width: 200, height: 200),
                          keyIdle: 100, userActive: false, mustStayHome: false, gait: CatRig.roamGait())
    var director = RoamDirector(random: { 0.5 })
    director.goOutNow()
    for _ in 0 ..< Int(rate * 16) {
        _ = director.update(dt: 1 / rate, world: world)
        if director.pose == .walk, abs(director.pos.x - start) > 620 { break }
    }
    precondition(director.pose == .walk && director.turnScale == direction)
    let phase = director.gaitPhase
    let origin = director.pos.x
    world.userActive = true
    var elapsed: CGFloat = 0
    for _ in 0 ..< Int(rate) {
        let previous = director.turnScale
        _ = director.update(dt: 1 / rate, world: world)
        elapsed += 1 / rate
        precondition(director.pos.x == origin && director.gaitPhase == phase)
        precondition((previous - director.turnScale) * direction > 0)
        if director.turnScale * direction > 0 { precondition(director.pivot?.phase == phase) }
        if director.turnScale == -direction { break }
    }
    precondition(abs(elapsed - world.gait.pivotDuration * 2 / 3) <= 1 / rate)
    _ = director.update(dt: 1 / rate, world: world)
    precondition(director.pivot == nil && (director.pos.x - origin) * direction < 0)
}

checkPivotContacts()
for rate: CGFloat in [30, 60, 120] {
    checkReturn(direction: 1, rate: rate)
    checkReturn(direction: -1, rate: rate)
}

print("英短蓝猫缩略图、触摸、键鼠落点、眨眼、步态、双向转身与召回检查通过")
