import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let settings = CatSettings.shared
settings.persistChanges = false
settings.accessory = .none
let library = PetLibrary.shared
let options = CoatOption.all
precondition(options.count == 26 && Set(options).count == 26)

func surface(columns: Int, rows: Int) -> CGContext {
    let width = 380 * columns
    let height = 342 * rows
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fatalError("无法创建预览画布") }
    ctx.setFillColor(CatRenderer.rgb(0xD0D8D0).cgColor)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.translateBy(x: 0, y: CGFloat(height))
    ctx.scaleBy(x: 2, y: -2)
    return ctx
}

func save(_ ctx: CGContext, _ name: String) throws {
    guard let image = ctx.makeImage(),
          let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { fatalError("预览编码失败") }
    try data.write(to: folder.appendingPathComponent(name + ".png"))
}

func render(_ ctx: CGContext, column: Int, row: Int, pose: CatRenderer.WalkerPose) {
    ctx.saveGState()
    ctx.translateBy(x: CGFloat(column * 190), y: CGFloat(row * 171 - 22))
    CatRenderer.drawWalker(in: ctx, pose: pose)
    ctx.restoreGState()
}

/// 起卧的接缝必须保持同一比例和落点，包含阴影、毛领、尾巴和反向镜像。
func checkNapEntry(_ input: CatRenderer.WalkerPose, id: String) {
    for direction: CGFloat in [-1, 1] {
        func frame(_ kind: RoamPose) -> Data {
            var pose = input
            pose.facing = direction
            pose.pose = kind
            let ctx = surface(columns: 1, rows: 1)
            render(ctx, column: 0, row: 0, pose: pose)
            guard let pixels = ctx.data else { fatalError("读取预览失败") }
            return Data(bytes: pixels, count: ctx.height * ctx.bytesPerRow)
        }
        let standing = frame(.stand)
        let entering = frame(.curl)
        precondition(standing == entering, "入睡首帧跳变 \(id) \(direction)")
    }
}

/// 沿臀部与尾根的接缝检查真透明像素，避免底色和投影掩盖断口。
func checkTailJoin(_ input: CatRenderer.WalkerPose, rig: CatRig) {
    for facing: CGFloat in [-1, 1] {
        for curl: CGFloat in [0.60, 0.78, 1] {
            var pose = input
            pose.pose = .curl
            pose.facing = facing
            pose.curl = curl
            let rest = CatRig.Rest(rig: rig, pose: pose)
            let ctx = surface(columns: 1, rows: 1)
            ctx.clear(ctx.boundingBoxOfClipPath)
            render(ctx, column: 0, row: 0, pose: pose)
            guard let pixels = ctx.data else { fatalError("读取尾根失败") }
            let bytes = pixels.assumingMemoryBound(to: UInt8.self)
            let feet = CatRenderer.walkerFeet
            let scale = CatRig.Gait.scale
            let col = Int((feet.x + facing * (rest.tailRoot.x + 12 - 245) * scale) * 2)
            let row = Int((feet.y - 22 + (rest.tailRoot.y - 425) * scale) * 2)
            for scan in (row - 4) ... (row + 4) {
                let alpha = bytes[scan * ctx.bytesPerRow + 4 * col + 3]
                precondition(alpha > 180, "尾根出现断口 \(rig.spec.id) \(facing) \(curl) \(scan - row)")
            }
        }
    }
}

/// 单独渲染躯干，避免耳朵、睡眠气泡或地面投影遮住裁剪痕迹。
func checkRestingBack(_ input: CatRenderer.WalkerPose, rig: CatRig) {
    guard let art = rig.art else { return }
    var pose = input
    pose.pose = .curl
    pose.curl = 1
    let gait = rig.restingGait(pose)
    guard let root = gait.rest?.tailRoot else { fatalError("缺少睡姿尾根") }
    let ctx = surface(columns: 3, rows: 3)
    ctx.clear(ctx.boundingBoxOfClipPath)
    _ = art.torso(in: ctx, gait: gait, rig: rig)
    guard let pixels = ctx.data else { fatalError("读取背线失败") }
    let bytes = pixels.assumingMemoryBound(to: UInt8.self)
    func opaque(_ col: Int, _ row: Int) -> Bool {
        bytes[row * ctx.bytesPerRow + 4 * col + 3] > 180
    }
    let start = Int(root.x * 2)
    let bottom = Int(root.y * 2)
    let columns = (start + 12) ..< 560
    let rows = 200 ..< bottom
    let top = columns.compactMap { col in rows.first { opaque(col, $0) } }
    let side = rows.compactMap { row in (0 ..< 560).first { opaque($0, row) } }
    guard let peak = top.min(), let rear = side.min() else { fatalError("缺少睡姿躯干") }
    let flat = top.filter { $0 <= peak + 1 }.count
    let vertical = side.filter { $0 <= rear + 1 }.count
    // 抗锯齿允许相邻两行相近，但背峰不能出现占整段四分之一的平台。
    precondition(top.count == columns.count && flat * 4 < top.count, "睡姿背峰被削平 \(rig.spec.id)")
    precondition(vertical * 5 < side.count, "睡姿臀部出现直切边 \(rig.spec.id)")
}

/// 分层采样真实尾毛在画布上的投影面积，避免遮挡或底色掩盖突然变细、消失或多画一条尾巴。
func checkPlume(_ input: CatRenderer.WalkerPose, rig: CatRig) {
    guard rig.plumeArt != nil else { return }
    let ctx = surface(columns: 1, rows: 1)
    ctx.scaleBy(x: 0.25, y: 0.25)
    ctx.translateBy(x: 100, y: 80)
    guard let pixels = ctx.data else { fatalError("读取蓬尾失败") }
    let bytes = pixels.assumingMemoryBound(to: UInt8.self)
    var baseline = 0
    for frame in 0 ... 24 {
        var pose = input
        pose.pose = .curl
        pose.curl = CGFloat(frame) / 24
        let gait = rig.restingGait(pose)
        ctx.clear(ctx.boundingBoxOfClipPath)
        rig.drawTrailingTail(in: ctx, gait: gait)
        rig.drawFoldedPlume(in: ctx, gait: gait)
        if let rest = gait.rest { rig.napTail(in: ctx, rest: rest, time: pose.time) }
        var area = 0
        for row in 0 ..< ctx.height {
            for column in 0 ..< ctx.width where bytes[row * ctx.bytesPerRow + 4 * column + 3] > 128 {
                area += 1
            }
        }
        if frame == 0 { baseline = area }
        // 转到侧面时允许透视缩短，铺开的底绒也会增加投影。
        precondition(baseline > 0 && area * 3 >= baseline * 2 && area * 2 <= baseline * 3,
                     "睡姿尾毛面积异常 \(rig.spec.id) 第 \(frame) 帧")
    }
}

let desk = surface(columns: 7, rows: 4)
let walk = surface(columns: 7, rows: 4)
let comparison = surface(columns: 8, rows: 7)
let sit = surface(columns: 7, rows: 4)
let rest = surface(columns: 6, rows: 6)
let nap = surface(columns: 7, rows: 4)
let pivot = surface(columns: 8, rows: 5)
for (index, option) in options.enumerated() {
    switch option {
    case let .classic(theme):
        library.select(nil)
        settings.coatTheme = theme
        settings.eyeTheme = theme.signatureEye
    case let .pet(identifier):
        library.select(library.pet(id: identifier))
    }
    guard let pet = library.renderedSpec(for: settings.coatTheme), let rig = CatRig(pet),
          let thumbnail = CoatThumbnails.shared.image(for: option) else { fatalError(option.name) }
    precondition(rig.breed == CatBreed.allCases[index] && pet.validate().isEmpty && option == CoatOption.current)
    precondition(BreedArt.load(pet.id) != nil, pet.id)
    precondition(CatRig.roamGait().walkStride == CatRig.Gait.stride)
    let bitmap = NSBitmapImageRep(cgImage: thumbnail)
    for pos in 0 ..< bitmap.pixelsWide {
        for edge in [0, bitmap.pixelsWide - 1] {
            precondition(bitmap.colorAt(x: pos, y: edge)?.alphaComponent == 0, pet.id)
            precondition(bitmap.colorAt(x: edge, y: pos)?.alphaComponent == 0, pet.id)
        }
    }
    let column = index % 7 + (index >= 21 ? 1 : 0)
    let row = index / 7
    desk.saveGState()
    desk.translateBy(x: CGFloat(column * 190 + 5), y: CGFloat(row * 171 + 7))
    desk.scaleBy(x: 0.5, y: 0.5)
    let typing = CatPhysics()
    typing.leftPaw.x.value = KeyboardLayout.canvasPoint(for: .j).x
    typing.leftPaw.y.value = KeyboardLayout.canvasPoint(for: .j).y
    CatRenderer.draw(in: desk, physics: typing, showPermissionPill: false)
    desk.restoreGState()
    var pose = CatRenderer.WalkerPose(pose: .walk, phase: 2.17 + CGFloat(index % 4) * 0.018,
                                      facing: 1, air: 0, time: 1, blink: false)
    pose.gaze.yaw = 0.13
    let pair = index % 4 * 2 + (index >= 24 ? 2 : 0)
    render(walk, column: column, row: row, pose: pose)
    render(comparison, column: pair + 1, row: index / 4, pose: pose)
    precondition(CatRenderer.pet?.id == pet.id)
    checkNapEntry(pose, id: pet.id)
    checkTailJoin(pose, rig: rig)
    checkPlume(pose, rig: rig)
    checkRestingBack(pose, rig: rig)
    pose.pose = .sit
    render(sit, column: column, row: row, pose: pose)
    render(comparison, column: pair, row: index / 4, pose: pose)
    pose.pose = .curl
    pose.curl = 1
    pose.asleep = true
    render(nap, column: column, row: row, pose: pose)
    let samples: [CatBreed] = [.blue, .siamese, .silverTabby, .ragdoll, .cream, .russian]
    if let slot = samples.firstIndex(of: rig.breed) {
        for (col, kind) in [RoamPose.stand, .sit, .curl, .curl, .curl, .curl].enumerated() {
            var frame = pose
            frame.pose = kind
            frame.curl = [0, 0, 0, 0.28, 0.64, 1][col]
            frame.asleep = frame.curl == 1
            render(rest, column: col, row: slot, pose: frame)
        }
    }
    let turnBreeds: [CatBreed] = [.ragdoll, .siamese, .silverTabby, .cream, .smoke]
    if let slot = turnBreeds.firstIndex(of: rig.breed) {
        pose.pose = .walk
        pose.asleep = false
        pose.curl = 0
        for (frame, scale) in [-1.0, -0.5, -0.12, 0, 0.15, 0.44, 0.62, 1].enumerated() {
            pose.turnScale = scale
            render(pivot, column: frame, row: slot, pose: pose)
        }
    }
}

try save(comparison, "Comparison")
try save(desk, "Desk")
try save(walk, "Walk")
try save(sit, "Sit")
try save(rest, "Rest")
try save(nap, "Nap")
try save(pivot, "Turn")
print("26 种猫的选择、绘制、缩略图边界与步幅检查通过")
