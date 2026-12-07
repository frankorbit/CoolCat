import AppKit

// tests/windows-core 的 Swift 那一半：按 scenarios.txt 用 Swift 渲染器把每个场景画成 PNG，
// C++ 渲染器画同样的场景，两边逐像素比。由 scripts/check-windows-core.sh 编译运行（和全部 Sources 一起，除了 main.swift）。
// 用法：golden <scenarios.txt> <输出目录> [walker-scenarios.txt [visit-scenarios.txt [visit-art-scenarios.txt]]]
//   第三个参数：满屏溜达的侧身小猫（CatRenderer.drawWalker）的场景，画到 <输出目录>/walker/ 里
//   第四个参数：串门带话的三种窗口（visit.swift）的场景，画到 <输出目录>/visit/ 里
//   第五个参数：小本本、客人猫的互动特效、打架烟尘（visit-art.swift）的场景，画到 <输出目录>/visit-art/ 里

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("用法：golden <scenarios.txt> <输出目录> [walker-scenarios.txt]")
    exit(2)
}
let outDir = URL(fileURLWithPath: arguments[2], isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let settings = CatSettings.shared
settings.persistChanges = false

/// 和 C++ 那边一样的画布：360×320 点，2 倍像素，y 向下
let cellW = 360, cellH = 320, scale = 2

func caseNamed<T: CaseIterable>(_ name: String, _ type: T.Type) -> T? {
    T.allCases.first { "\($0)" == name }
}

let springs: [String: ReferenceWritableKeyPath<CatPhysics, Spring1D>] = [
    "headYaw": \.headYaw, "headPitch": \.headPitch, "headTilt": \.headTilt, "bodyTilt": \.bodyTilt,
    "bodySquash": \.bodySquash, "headOffsetY": \.headOffsetY, "bodyShiftX": \.bodyShiftX, "earFold": \.earFold,
    "earTwitch": \.earTwitch, "hindFootActive": \.hindFootActive, "headphonesOn": \.headphonesOn,
    "huntIntensity": \.huntIntensity, "pupilScale": \.pupilScale, "mouthOpen": \.mouthOpen, "nightCap": \.nightCap,
    "crownPop": \.crownPop, "boomMic": \.boomMic, "mousePressLeft": \.mousePressLeft,
    "mousePressRight": \.mousePressRight, "spectrumVisibility": \.spectrumVisibility
]
let springs2D: [String: (ReferenceWritableKeyPath<CatPhysics, Spring2D>, Bool)] = [
    "eyeGazeX": (\.eyeGaze, true), "eyeGazeY": (\.eyeGaze, false), "leftPawX": (\.leftPaw, true),
    "leftPawY": (\.leftPaw, false), "rightPawX": (\.rightPaw, true), "rightPawY": (\.rightPaw, false),
    "hindFootX": (\.hindFoot, true), "hindFootY": (\.hindFoot, false), "mouseOffsetX": (\.mouseOffset, true),
    "mouseOffsetY": (\.mouseOffset, false)
]
let numbers: [String: ReferenceWritableKeyPath<CatPhysics, CGFloat>] = [
    "time": \.time, "tailPhase": \.tailPhase, "petHeadIntensity": \.petHeadIntensity,
    "petBodyIntensity": \.petBodyIntensity, "sleepiness": \.sleepiness
]
let flags: [String: ReferenceWritableKeyPath<CatPhysics, Bool>] = [
    "leftPawOnMouse": \.leftPawOnMouse, "leftPawTyping": \.leftPawTyping, "rightPawTyping": \.rightPawTyping
]

func render(_ name: String, _ pairs: [(String, String)]) throws {
    settings.coatTheme = .classicBlack
    settings.eyeTheme = .neonChartreuse
    settings.keyboardTheme = .classicMilk
    settings.accessory = .none
    settings.showKeyLegends = false
    PetLibrary.shared.select(nil)
    let physics = CatPhysics()
    for (key, value) in pairs {
        let number = CGFloat(Double(value) ?? 0)
        switch key {
        case "coat": settings.coatTheme = caseNamed(value, CatCoatTheme.self) ?? .classicBlack
        case "eye": settings.eyeTheme = caseNamed(value, EyeColorTheme.self) ?? .neonChartreuse
        case "keyboard": settings.keyboardTheme = caseNamed(value, KeyboardTheme.self) ?? .classicMilk
        case "accessory": settings.accessory = caseNamed(value, CatAccessory.self) ?? .none
        case "legends": settings.showKeyLegends = value == "1"
        case "allow": break
        case "power", "stamina":
            // 键盘下面的战斗力小条：写了哪个就画，另一个用默认值
            var badge = physics.combatBadge ?? CombatBadge(power: CombatPower.initial, stamina: Stamina.maximum)
            if key == "power" { badge.power = Int(number) } else { badge.stamina = Int(number) }
            physics.combatBadge = badge
        case "pet":
            guard let pet = PetLibrary.shared.pet(id: value) else { throw NSError(domain: "golden", code: 1) }
            PetLibrary.shared.select(pet)
        default:
            if let kp = springs[key] {
                physics[keyPath: kp].value = number
            } else if let (kp, isX) = springs2D[key] {
                if isX { physics[keyPath: kp].x.value = number } else { physics[keyPath: kp].y.value = number }
            } else if let kp = numbers[key] {
                physics[keyPath: kp] = number
            } else if let kp = flags[key] {
                physics[keyPath: kp] = value == "1"
            } else {
                print("未知的 key：\(key)")
                exit(2)
            }
        }
    }
    guard let ctx = CGContext(data: nil, width: cellW * scale, height: cellH * scale, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.translateBy(x: 0, y: CGFloat(cellH * scale))
    ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    // 文字（键帽字、气泡）要画出来：挂一个翻转的 NSGraphicsContext
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    CatRenderer.draw(in: ctx, physics: physics, showPermissionPill: false)
    NSGraphicsContext.restoreGraphicsState()
    guard let image = ctx.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
    try png.write(to: outDir.appendingPathComponent("\(name).png"))
}

/// 读场景文件：每行名字 + 若干 key=value（# 开头的是注释）
func scenarios(_ path: String) throws -> [(String, [(String, String)])] {
    let text = try String(contentsOfFile: path, encoding: .utf8)
    return text.split(separator: "\n").filter {
        !$0.hasPrefix("#") && !$0.trimmingCharacters(in: .whitespaces).isEmpty
    }.map { line in
        let parts = line.split(separator: " ").map(String.init)
        let pairs = parts.dropFirst().compactMap { part -> (String, String)? in
            let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
            return kv.count == 2 ? (kv[0], kv[1]) : nil
        }
        return (parts[0], pairs)
    }
}

var count = 0
for (name, pairs) in try scenarios(arguments[1]) {
    try render(name, pairs)
    count += 1
}
print("Swift 画了 \(count) 个场景")

// MARK: - 满屏溜达的侧身小猫

/// 和 C++ 那边一样的画布：侧身小猫的画布 190×190 点，2 倍像素，y 向下（同 RoamView）
let walkerW = Int(CatRenderer.walkerCanvas.width), walkerH = Int(CatRenderer.walkerCanvas.height)

let roamPoses: [String: RoamPose] = [
    "stand": .stand, "walk": .walk, "run": .run, "crouch": .crouch, "air": .air, "land": .land, "sit": .sit,
    "peek": .peek, "stalk": .stalk, "wiggle": .wiggle, "climb": .climb, "sign": .sign, "curl": .curl,
    "pawShake": .pawShake, "bodyShake": .bodyShake, "knockTap": .knockTap, "kick": .kick
]
let roamEdges: [String: RoamEdge] = ["left": .left, "right": .right, "bottom": .bottom]
let walkerNumbers: [String: WritableKeyPath<CatRenderer.WalkerPose, CGFloat>] = [
    "phase": \.phase, "facing": \.facing, "air": \.air, "time": \.time, "peekReveal": \.peekReveal, "sink": \.sink,
    "curl": \.curl, "shake": \.shake, "pawSnow": \.pawSnow, "tap": \.tap, "kickTime": \.kickTime,
    "kickAngle": \.kickAngle, "petting": \.petting
]
let walkerOptionals: [String: WritableKeyPath<CatRenderer.WalkerPose, CGFloat?>] = [
    "runBlend": \.runBlend, "moveBlend": \.moveBlend, "crouchProgress": \.crouchProgress,
    "landProgress": \.landProgress, "turnScale": \.turnScale, "focusLeft": \.focusLeft, "feedAge": \.feedAge,
    "musicBeat": \.musicBeat
]
let walkerFlags: [String: WritableKeyPath<CatRenderer.WalkerPose, Bool>] = [
    "blink": \.blink, "asleep": \.asleep, "hunting": \.hunting, "santaHat": \.santaHat, "skidding": \.skidding,
    "musicNotes": \.musicNotes, "headphones": \.headphones
]

func renderWalker(_ name: String, _ pairs: [(String, String)], into dir: URL) throws {
    settings.coatTheme = .classicBlack
    settings.eyeTheme = .neonChartreuse
    settings.accessory = .none
    PetLibrary.shared.select(nil)
    var pose = CatRenderer.WalkerPose(pose: .stand, phase: 0, facing: 1, air: 0, time: 0, blink: false)
    for (key, value) in pairs {
        let number = CGFloat(Double(value) ?? 0)
        switch key {
        case "coat": settings.coatTheme = caseNamed(value, CatCoatTheme.self) ?? .classicBlack
        case "eye": settings.eyeTheme = caseNamed(value, EyeColorTheme.self) ?? .neonChartreuse
        case "accessory": settings.accessory = caseNamed(value, CatAccessory.self) ?? .none
        case "allow": break
        case "pet":
            guard let pet = PetLibrary.shared.pet(id: value) else { throw NSError(domain: "golden", code: 1) }
            PetLibrary.shared.select(pet)
        case "pose":
            guard let kind = roamPoses[value] else { throw NSError(domain: "golden", code: 2) }
            pose.pose = kind
        case "peekEdge": pose.peekEdge = roamEdges[value]
        case "trinket": pose.trinket = caseNamed(value, Trinket.self)
        case "injuries": pose.injuries = Set(value.split(separator: ",").compactMap { FightInjury(rawValue: String($0)) })
        case "sign":
            pose.signLines = value.split(separator: "|").map { $0.replacingOccurrences(of: "_", with: " ") }
        default:
            if let kp = walkerNumbers[key] {
                pose[keyPath: kp] = number
            } else if let kp = walkerOptionals[key] {
                pose[keyPath: kp] = number
            } else if let kp = walkerFlags[key] {
                pose[keyPath: kp] = value == "1"
            } else {
                print("未知的 key：\(key)")
                exit(2)
            }
        }
    }
    guard let ctx = CGContext(data: nil, width: walkerW * scale, height: walkerH * scale, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.translateBy(x: 0, y: CGFloat(walkerH * scale))
    ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    // 牌子上的字、音符要画出来：挂一个翻转的 NSGraphicsContext（同 RoamView）
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    CatRenderer.drawWalker(in: ctx, pose: pose)
    NSGraphicsContext.restoreGraphicsState()
    guard let image = ctx.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
    try png.write(to: dir.appendingPathComponent("\(name).png"))
}

if arguments.count >= 4 {
    let walkerDir = outDir.appendingPathComponent("walker", isDirectory: true)
    try? FileManager.default.createDirectory(at: walkerDir, withIntermediateDirectories: true)
    var walkerCount = 0
    for (name, pairs) in try scenarios(arguments[3]) {
        try renderWalker(name, pairs, into: walkerDir)
        walkerCount += 1
    }
    print("Swift 画了 \(walkerCount) 个侧身小猫场景")
}

// MARK: - 串门带话的三种窗口（visit.swift）

if arguments.count >= 5 {
    try renderVisitScenes(arguments[4], into: outDir.appendingPathComponent("visit", isDirectory: true))
}

// MARK: - 小本本、客人猫的互动特效、打架烟尘（visit-art.swift）

if arguments.count >= 6 {
    try renderVisitArtScenes(arguments[5], into: outDir.appendingPathComponent("visit-art", isDirectory: true))
}
