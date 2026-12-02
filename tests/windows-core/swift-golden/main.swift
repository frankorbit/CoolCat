import AppKit

// tests/windows-core 的 Swift 那一半：按 scenarios.txt 用 Swift 渲染器把每个场景画成 PNG，
// C++ 渲染器画同样的场景，两边逐像素比。由 scripts/check-windows-core.sh 编译运行（和全部 Sources 一起，除了 main.swift）。
// 用法：golden <scenarios.txt> <输出目录>

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    print("用法：golden <scenarios.txt> <输出目录>")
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

let text = try String(contentsOfFile: arguments[1], encoding: .utf8)
var count = 0
for line in text.split(separator: "\n") where !line.hasPrefix("#") && !line.trimmingCharacters(in: .whitespaces).isEmpty {
    let parts = line.split(separator: " ").map(String.init)
    let pairs = parts.dropFirst().compactMap { part -> (String, String)? in
        let kv = part.split(separator: "=", maxSplits: 1).map(String.init)
        return kv.count == 2 ? (kv[0], kv[1]) : nil
    }
    try render(parts[0], pairs)
    count += 1
}
print("Swift 画了 \(count) 个场景")
