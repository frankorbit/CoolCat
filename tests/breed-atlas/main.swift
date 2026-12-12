import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let settings = CatSettings.shared
settings.persistChanges = false
settings.accessory = .none
let library = PetLibrary.shared
let options = CoatOption.all
precondition(options.count == 26 && Set(options).count == 26)

func surface(columns: Int, rows: Int, rowHeight: Int = 171) -> CGContext {
    let width = 380 * columns
    let height = 2 * rowHeight * rows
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

/// 深色尾毛之间不应残留接近白色的底图像素。
func checkTailMatte(_ image: NSBitmapImageRep) {
    for col in 5 ..< 110 {
        for row in 12 ..< 100 {
            guard let color = image.colorAt(x: col, y: row)?.usingColorSpace(.sRGB) else {
                fatalError("无法读取尾毛像素")
            }
            let isBright = color.greenComponent * color.alphaComponent >= 0.86
            let isNeutral = abs(color.redComponent - color.blueComponent) < 0.18
            precondition(!(isBright && isNeutral), "缅因猫尾毛有亮边")
        }
    }
}

/// 原画的灰绿纸纹应完全透明，眼部不能被当成同色背景。
func checkSideTexture(_ rig: CatRig) {
    guard let art = rig.art else { return }
    let image = NSBitmapImageRep(cgImage: art.image)
    func alpha(_ col: Int, _ row: Int) -> CGFloat {
        guard let color = image.colorAt(x: col, y: row) else { fatalError(rig.spec.id) }
        return color.alphaComponent
    }
    for eye in [0, 2] {
        let centerX = Int(art.guide.eyes[eye] - art.box.minX)
        let centerY = Int(art.guide.eyes[eye + 1] - art.box.minY)
        for col in centerX - 5 ... centerX + 5 {
            for row in centerY - 5 ... centerY + 5 {
                precondition(alpha(col, row) == 1, "\(rig.spec.id) 眼部透明")
            }
        }
    }
    let sky: CGRect
    switch rig.breed {
    case .sphynx: sky = CGRect(x: 80, y: 1, width: 120, height: 9)
    case .maine:
        sky = CGRect(x: 113, y: 14, width: 24, height: 25)
        checkTailMatte(image)
    default: return
    }
    for col in Int(sky.minX) ..< Int(sky.maxX) {
        for row in Int(sky.minY) ..< Int(sky.maxY) {
            precondition(alpha(col, row) == 0, "\(rig.spec.id) 背景残留 (\(col), \(row))")
        }
    }
}

/// 夹住窗框的爪子在屏幕坐标系内不滑动，换爪时同一对至少有一只接触窗框。
func checkGrip(_ rig: CatRig, phase: CGFloat, front: Bool) {
    let frame = ClimbPose(phase: phase, rig: rig)
    let next = ClimbPose(phase: phase + 0.001, rig: rig)
    var supporting = false
    for near in [false, true] {
        let paw = frame.paw(front: front, near: near)
        let after = next.paw(front: front, near: near)
        if paw.x == (near ? 3 : 1), after.x == paw.x {
            let motion = RoamDirector.climbStride * 0.001 / (2 * CGFloat.pi)
            precondition(abs(after.y - paw.y - motion) < 0.0001, rig.spec.id)
            supporting = true
        }
    }
    precondition(supporting, rig.spec.id)
}

/// 检查实际漫游画布的四条边，尤其是蓬松尾尖和上探的前爪。
func checkClimbing(_ rig: CatRig) {
    let ctx = surface(columns: 1, rows: 2)
    guard let data = ctx.data else { fatalError("无法读取爬墙帧") }
    let pixels = data.assumingMemoryBound(to: UInt8.self)
    let side = Int(CatRenderer.walkerCanvas.width * 2)
    func alpha(_ col: Int, _ row: Int) -> UInt8 {
        pixels[row * ctx.bytesPerRow + col * 4 + 3]
    }
    for index in 0 ..< 16 {
        let phase = CGFloat(index) * .pi / 8
        checkGrip(rig, phase: phase, front: true)
        checkGrip(rig, phase: phase, front: false)
        let facing: CGFloat = index.isMultiple(of: 2) ? 1 : -1
        var pose = CatRenderer.WalkerPose(pose: .climb, phase: phase, facing: facing, air: 0, time: 0, blink: false)
        ctx.clear(ctx.boundingBoxOfClipPath)
        CatRenderer.drawWalker(in: ctx, pose: pose)
        for point in 0 ..< side {
            for edge in [0, side - 1] {
                precondition(alpha(edge, point) == 0 && alpha(point, edge) == 0, "\(rig.spec.id) 爬墙越界 \(index)")
            }
        }
        guard index < 2 else { continue }
        let count = ctx.bytesPerRow * side
        let still = Data(bytes: pixels, count: count)
        pose.gaze.pupils = CGVector(dx: -1, dy: 1)
        pose.gaze.tilt = 0.3
        ctx.clear(ctx.boundingBoxOfClipPath)
        CatRenderer.drawWalker(in: ctx, pose: pose)
        precondition(still == Data(bytes: pixels, count: count), "\(rig.spec.id) 爬墙时视线被光标带偏")
    }
}

/// 比较有无颈饰的实际渲染，防止把整片披肩毛当作颈宽，或让颈饰完全消失。
func checkRuffCollar(_ rig: CatRig) {
    guard rig.breed.tuft, let seat = rig.art?.seated else { return }
    let previous = settings.accessory
    defer { settings.accessory = previous }
    let ctx = surface(columns: 1, rows: 1)
    ctx.scaleBy(x: 0.5, y: 0.5)
    let physics = CatPhysics()
    func frame(_ accessory: CatAccessory) -> [UInt32] {
        settings.accessory = accessory
        ctx.clear(ctx.boundingBoxOfClipPath)
        CatRenderer.draw(in: ctx, physics: physics, showPermissionPill: false)
        guard let pixels = ctx.data else { fatalError("无法读取颈饰") }
        let count = ctx.height * ctx.bytesPerRow / 4
        return Array(UnsafeBufferPointer(start: pixels.assumingMemoryBound(to: UInt32.self), count: count))
    }
    for tilt: CGFloat in [-0.19, 0, 0.19] {
        physics.headTilt.value = tilt
        let original = frame(.none)
        for accessory: CatAccessory in [.bell, .scarf] {
            let dressed = frame(accessory)
            var left = ctx.width
            var right = 0
            for index in dressed.indices where dressed[index] != original[index] {
                let column = index % (ctx.bytesPerRow / 4)
                left = min(left, column)
                right = max(right, column)
            }
            let fraction = CGFloat(right - left) / seat.collar.width
            precondition((0.15 ... 0.83).contains(fraction),
                         "毛领遮挡异常 \(rig.spec.id) \(accessory) \(tilt) \(fraction)")
        }
    }
}

/// 不画围巾和底色，直接检查歪头时下颌到肩膀之间的透明度。
func checkSeatedNeck(_ rig: CatRig) {
    guard let seat = rig.art?.seated else { return }
    let ctx = surface(columns: 1, rows: 1)
    guard let pixels = ctx.data else { fatalError("读取颈部失败") }
    let bytes = pixels.assumingMemoryBound(to: UInt8.self)
    let band = seat.collar
    precondition(band.width > 20 && band.minX < 0 && band.maxX > 0, rig.spec.id)
    for direction: CGFloat in [-1, -0.5, 0, 0.5, 1] {
        let center = CGPoint(x: 95 + direction * 10, y: 54 + rig.shortDrop)
        let tilt = direction * 0.2
        let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: tilt)
        ctx.clear(ctx.boundingBoxOfClipPath)
        seat.body(in: ctx, feet: CGPoint(x: 95, y: 172), center: center, tilt: tilt)
        // 毛尖处的外轮廓会随高度收窄，接缝检查覆盖颈部中间八成。
        let margin = band.width * 0.10
        for offset in -3 ... 6 {
            for pos in stride(from: band.minX + margin, through: band.maxX - margin, by: 0.5) {
                let point = CGPoint(x: pos, y: band.minY + CGFloat(offset)).applying(transform)
                let index = Int(point.y * 2) * ctx.bytesPerRow + 4 * Int(point.x * 2) + 3
                precondition(bytes[index] > 180, "颈部断口 \(rig.spec.id) \(tilt) \(pos) \(offset)")
            }
        }
    }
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
let atlas = surface(columns: 7, rows: 4, rowHeight: atlasRowHeight)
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
    checkSideTexture(rig)
    checkSeatedNeck(rig)
    checkRuffCollar(rig)
    checkClimbing(rig)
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
    drawAtlasEntry(in: atlas, pose: pose, name: pet.name, column: column, row: row)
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
try save(atlas, "Atlas")
try save(beatChart(english: false), "beat-snap")
try save(beatChart(english: true), "beat-snap.en")
try save(sit, "Sit")
try save(rest, "Rest")
try save(nap, "Nap")
try save(pivot, "Turn")
print("26 种猫的选择、绘制、缩略图边界与步幅检查通过")
