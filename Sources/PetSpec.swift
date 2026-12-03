import AppKit

// MARK: - Pet Spec

/// 一只猫的外观数据：配色 + 形状参数。渲染时借用一只内置猫的画法（style.baseCoat），再按这里的数据重新上色、调形状。
/// 内置的新猫和以后用户自定义的猫都用这个格式（Codable，可存成 JSON）。
struct PetSpec: Codable, Equatable, Identifiable {
    /// 借用哪只内置猫的画法
    enum Style: String, Codable, CaseIterable {
        /// 纯色（借小黑猫）
        case solid
        /// 虎斑 + 白肚皮（借美短）
        case tabby
        /// 白底 + 色块（借橘白）
        case bicolor
        /// 浅色身体 + 深色脸/耳/爪/尾（借暹罗）
        case colorpoint

        var baseCoat: CatCoatTheme {
            switch self {
            case .solid: return .classicBlack
            case .tabby: return .shorthair
            case .bicolor: return .orangeWhite
            case .colorpoint: return .siamese
            }
        }
    }

    enum SeatedForm: String, Codable, CaseIterable { case xiaoheiHuman }

    enum FaceStyle: String, Codable, CaseIterable { case minimal }

    enum ForeheadMark: String, Codable, CaseIterable {
        case wang
    }

    enum HeadShape: String, Codable, CaseIterable {
        /// 圆脸（大多数猫）
        case round
        /// 楔形 / 倒三角（德文、东方短毛）：头顶平、颧骨宽、小尖下巴
        case wedge
    }

    enum EarStyle: String, Codable, CaseIterable {
        /// 普通立耳
        case pointed
        /// 折耳（苏格兰折耳）
        case folded
        /// 小圆耳
        case round
        /// 垂耳（狗、垂耳兔）
        case floppy
    }

    struct Shape: Codable, Equatable {
        var earStyle: EarStyle = .pointed
        /// 耳朵大小系数
        var earSize: Double = 1
        /// 身体宽度系数（胖瘦）
        var bodyWidth: Double = 1
        /// 尾巴粗细系数
        var tailWidth: Double = 1
        /// 脸宽系数（胖脸猫两颊更鼓）
        var headWidth: Double = 1
        /// 长毛：两颊蓬毛
        var fluffy = false
        /// 耳朵向外撇的角度（弧度）：德文卷毛那种招风耳
        var earFlare: Double = 0
        /// 眼睛大小系数
        var eyeScale: Double = 1
        /// 卷胡须（德文、柯尼斯卷毛猫）
        var curlyWhiskers = false
        /// 身上的卷毛纹理
        var wavyCoat = false
        /// 头部大小系数（整颗头连同五官、耳朵等比缩放）
        var headSize: Double = 1
        /// 腿粗细系数（伸出去打字、拿鼠标时的前腿）
        var limbWidth: Double = 1
        var headShape: HeadShape = .round
    }

    let id: String
    var name: String
    var style: Style
    /// 主色：纯色的毛色 / 虎斑的底色 / 双色的色块 / 重点色的脸耳爪尾
    var main: String
    /// 副色：虎斑和双色的白肚皮 / 重点色的身体
    var secondary: String
    /// 点缀色：虎斑条纹、色块上的花纹
    var accent: String
    var eye: String
    /// 鸳鸯眼：左眼的颜色（nil = 两只眼一样）
    var eye2: String?
    var shape = Shape()
    /// 三花：双色基础上再加黑色色块（只对 bicolor 生效）
    var tricolor: Bool?
    /// 大白脸：白斑从额头一道细线往下张开，盖住两眼之间和整个下半张脸（黑白德文、奶牛猫那种）
    var whiteFace: Bool?
    /// 白腿：伸出去的前腿整条用副色（白），不画深色腿
    var whiteLegs: Bool?
    /// 可选虎额纹；省略时保留原有猫咪花纹。
    var foreheadMark: ForeheadMark? = nil
    /// 简洁动画脸：小圆黑瞳，无腮红、胡须与眼部高光。
    var faceStyle: FaceStyle? = nil
    /// 在键盘前使用人形；漫游仍使用猫形。省略时完全保持原画法。
    var seatedForm: SeatedForm? = nil
    var innerEar: String? = nil
    var nose: String? = nil
    var innerEarColor: NSColor? { innerEar.map(HexColor.color) }
    var noseColor: NSColor? { nose.map(HexColor.color) }

    /// 这只大老虎的专属技能；普通虎斑、仅有王字的其他形象都不获得技能。
    var hasRoyalPresence: Bool { id == "big-tiger" && foreheadMark == .wang }

    var mainColor: NSColor { HexColor.color(main) }
    var secondaryColor: NSColor { HexColor.color(secondary) }
    var accentColor: NSColor { HexColor.color(accent) }
    var eyeColor: NSColor { HexColor.color(eye) }
    var secondEyeColor: NSColor? { eye2.map(HexColor.color) }

    static func isValidID(_ id: String) -> Bool {
        guard !id.isEmpty, id.count <= 48 else { return false }
        let scalars = id.unicodeScalars
        guard let first = scalars.first else { return false }
        let isStart = (first.value >= 97 && first.value <= 122) || (first.value >= 48 && first.value <= 57)
        guard isStart else { return false }
        return scalars.allSatisfy { s in
            (s.value >= 97 && s.value <= 122) || (s.value >= 48 && s.value <= 57) || s.value == 95 || s.value == 45
        }
    }

    /// 校验规格合法性，返回人类可读的错误列表（空数组 = 合法）
    func validate() -> [String] {
        var errors: [String] = []
        if !Self.isValidID(id) {
            errors.append("id 长度必须在 1...48 之间，只能包含小写字母、数字、'-'、'_'，且必须以小写字母或数字开头")
        }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty || trimmedName.count > 24 {
            errors.append("name 不能为空且长度不超过 24 个字符")
        }

        for (label, hex) in [("main", main), ("secondary", secondary), ("accent", accent), ("eye", eye)] {
            if !HexColor.isValid(hex) {
                errors.append("\(label) 必须是 6 位十六进制颜色（例如 \"#E9A15B\"）")
            }
        }
        for (name, color) in [("innerEar", innerEar), ("nose", nose)] {
            if let color, !HexColor.isValid(color) { errors.append("\(name) 必须是 6 位十六进制颜色") }
        }
        if let eye2, !HexColor.isValid(eye2) {
            errors.append("eye2 必须是 6 位十六进制颜色（例如 \"#E8B64A\"）")
        }

        let numericRules: [(String, Double, ClosedRange<Double>)] = [
            ("shape.earSize", shape.earSize, 0.5...2.0),
            ("shape.bodyWidth", shape.bodyWidth, 0.5...1.6),
            ("shape.tailWidth", shape.tailWidth, 0.5...1.8),
            ("shape.headWidth", shape.headWidth, 0.7...1.5),
            ("shape.earFlare", shape.earFlare, -0.3...0.9),
            ("shape.eyeScale", shape.eyeScale, 0.6...1.5),
            ("shape.headSize", shape.headSize, 0.65...1.35),
            ("shape.limbWidth", shape.limbWidth, 0.5...1.5),
        ]
        for (field, value, range) in numericRules {
            if !value.isFinite || !range.contains(value) {
                errors.append("\(field) 必须在 \(range.lowerBound)...\(range.upperBound) 范围内")
            }
        }
        return errors
    }

    func normalizedForStorage() -> PetSpec {
        var copy = self
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.main = HexColor.normalized(main)
        copy.secondary = HexColor.normalized(secondary)
        copy.accent = HexColor.normalized(accent)
        copy.eye = HexColor.normalized(eye)
        copy.eye2 = eye2.map(HexColor.normalized)
        copy.innerEar = innerEar.map(HexColor.normalized)
        copy.nose = nose.map(HexColor.normalized)
        return copy
    }
}

extension PetSpec.Shape {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        earStyle = try c.decodeIfPresent(PetSpec.EarStyle.self, forKey: .earStyle) ?? .pointed
        earSize = try c.decodeIfPresent(Double.self, forKey: .earSize) ?? 1
        bodyWidth = try c.decodeIfPresent(Double.self, forKey: .bodyWidth) ?? 1
        tailWidth = try c.decodeIfPresent(Double.self, forKey: .tailWidth) ?? 1
        headWidth = try c.decodeIfPresent(Double.self, forKey: .headWidth) ?? 1
        fluffy = try c.decodeIfPresent(Bool.self, forKey: .fluffy) ?? false
        earFlare = try c.decodeIfPresent(Double.self, forKey: .earFlare) ?? 0
        eyeScale = try c.decodeIfPresent(Double.self, forKey: .eyeScale) ?? 1
        curlyWhiskers = try c.decodeIfPresent(Bool.self, forKey: .curlyWhiskers) ?? false
        wavyCoat = try c.decodeIfPresent(Bool.self, forKey: .wavyCoat) ?? false
        headSize = try c.decodeIfPresent(Double.self, forKey: .headSize) ?? 1
        limbWidth = try c.decodeIfPresent(Double.self, forKey: .limbWidth) ?? 1
        headShape = try c.decodeIfPresent(PetSpec.HeadShape.self, forKey: .headShape) ?? .round
    }
}

extension PetSpec {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        style = try c.decode(Style.self, forKey: .style)
        main = try c.decode(String.self, forKey: .main)
        secondary = try c.decode(String.self, forKey: .secondary)
        accent = try c.decode(String.self, forKey: .accent)
        eye = try c.decode(String.self, forKey: .eye)
        eye2 = try c.decodeIfPresent(String.self, forKey: .eye2)
        shape = try c.decodeIfPresent(Shape.self, forKey: .shape) ?? Shape()
        tricolor = try c.decodeIfPresent(Bool.self, forKey: .tricolor)
        whiteFace = try c.decodeIfPresent(Bool.self, forKey: .whiteFace)
        whiteLegs = try c.decodeIfPresent(Bool.self, forKey: .whiteLegs)
        foreheadMark = try c.decodeIfPresent(ForeheadMark.self, forKey: .foreheadMark)
        seatedForm = try c.decodeIfPresent(SeatedForm.self, forKey: .seatedForm)
        faceStyle = try c.decodeIfPresent(FaceStyle.self, forKey: .faceStyle)
        innerEar = try c.decodeIfPresent(String.self, forKey: .innerEar)
        nose = try c.decodeIfPresent(String.self, forKey: .nose)
    }
}

// MARK: - Color Helpers

enum HexColor {
    private static func parseHexDigits(_ hex: String) -> String? {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 else { return nil }
        let isHex = s.unicodeScalars.allSatisfy { c in
            (c.value >= 48 && c.value <= 57) || (c.value >= 65 && c.value <= 70) || (c.value >= 97 && c.value <= 102)
        }
        return isHex ? s : nil
    }

    /// 是否是合法的 6 位十六进制颜色（允许带或不带一个前导 #）
    static func isValid(_ hex: String) -> Bool {
        parseHexDigits(hex) != nil
    }

    /// 规范化为 "#RRGGBB" 大写形式（非法值原样返回）
    static func normalized(_ hex: String) -> String {
        guard let digits = parseHexDigits(hex) else { return hex }
        return "#" + digits.uppercased()
    }

    /// "#RRGGBB" / "RRGGBB" → NSColor；格式不对返回品红，一眼能看出配置写错了
    static func color(_ hex: String) -> NSColor {
        guard let digits = parseHexDigits(hex), let value = Int(digits, radix: 16) else { return .magenta }
        return NSColor(calibratedRed: CGFloat((value >> 16) & 255) / 255,
                       green: CGFloat((value >> 8) & 255) / 255,
                       blue: CGFloat(value & 255) / 255, alpha: 1)
    }

    /// 线性混色：t = 0 → a，t = 1 → b
    static func mix(_ a: NSColor, _ b: NSColor, _ t: CGFloat, alpha: CGFloat = 1) -> NSColor {
        let ca = a.usingColorSpace(.deviceRGB) ?? a, cb = b.usingColorSpace(.deviceRGB) ?? b
        func lerp(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        return NSColor(calibratedRed: lerp(ca.redComponent, cb.redComponent),
                       green: lerp(ca.greenComponent, cb.greenComponent),
                       blue: lerp(ca.blueComponent, cb.blueComponent), alpha: alpha)
    }

    /// 相对亮度（0 黑 … 1 白）：决定描线、胡须用深色还是浅色
    static func luminance(_ color: NSColor) -> CGFloat {
        let c = color.usingColorSpace(.deviceRGB) ?? color
        return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
    }
}

// MARK: - Library

enum PetLibraryError: LocalizedError {
    case validationFailed([String])
    case reservedBuiltInID(String)
    case cannotDeleteBuiltIn(String)
    case ioError(String)

    var errorDescription: String? {
        switch self {
        case .validationFailed(let errors):
            return "猫咪配置不合法：" + errors.joined(separator: "；")
        case .reservedBuiltInID(let id):
            return "id '\(id)' 是内置猫咪保留 ID，请换一个自定义 id"
        case .cannotDeleteBuiltIn(let id):
            return "'\(id)' 是内置猫咪，不能删除"
        case .ioError(let detail):
            return "读写自定义猫咪文件失败：\(detail)"
        }
    }
}

/// 可选的猫：内置的 4 只经典猫（不走 PetSpec，画面和以前逐像素一致）+ 内置新猫 + 外部自定义 JSON 猫。
final class PetLibrary {
    static let shared = PetLibrary()

    static var dataDirectoryURL: URL {
        if let dir = ProcessInfo.processInfo.environment["COOLCAT_DATA_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("CoolCat", isDirectory: true)
    }

    static var customDirectoryURL: URL {
        dataDirectoryURL.appendingPathComponent("pets", isDirectory: true)
    }

    /// 保持既有 10 只内置猫在设置页与展示图里的顺序；新增内置猫按 id 排在后面
    private static let defaultBuiltInOrder = [
        "orange-tabby", "dragon-li", "tuxedo", "calico", "british-blue",
        "scottish-fold", "ragdoll", "white", "golden", "devon-rex",
    ]

    /// 定位仓库源码里的 Resources/pets 目录（用于 CLI `--target builtin` 或未打包运行）
    static func findRepoBuiltInDirectory(startingAt path: String = FileManager.default.currentDirectoryPath) -> URL? {
        let fm = FileManager.default
        var current = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        while true {
            let petsDir = current.appendingPathComponent("Resources/pets", isDirectory: true)
            let marker = current.appendingPathComponent("Sources/PetSpec.swift")
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: petsDir.path, isDirectory: &isDir), isDir.boolValue,
               fm.fileExists(atPath: marker.path) {
                return petsDir
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { return nil }
            current = parent
        }
    }

    static var builtInDirectoryURL: URL? {
        let fm = FileManager.default
        if let dir = ProcessInfo.processInfo.environment["COOLCAT_BUILTIN_PETS_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("pets", isDirectory: true) {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: bundled.path, isDirectory: &isDir), isDir.boolValue {
                return bundled
            }
        }
        return findRepoBuiltInDirectory()
    }

    static var builtIns: [PetSpec] { shared.builtInPets }

    private(set) var builtInPets: [PetSpec] = []
    private(set) var customPets: [PetSpec] = []
    private var customFileURLs: [String: URL] = [:]
    /// 离屏单猫预览时的临时覆盖（不读写 CatSettings）
    var previewOverride: PetSpec? {
        didSet { activeCache = nil }
    }

    private init() {
        reloadBuiltInPets()
        reloadCustomPets()
    }

    var all: [PetSpec] { builtInPets + customPets }

    func isBuiltIn(id: String) -> Bool {
        builtInPets.contains { $0.id == id }
    }

    func customFileURL(id: String) -> URL {
        customFileURLs[id] ?? Self.customDirectoryURL.appendingPathComponent("\(id).json")
    }

    func pet(id: String) -> PetSpec? { all.first { $0.id == id } }

    private static func loadSpecs(in dir: URL, excluding reservedIDs: Set<String> = []) -> ([PetSpec], [String: URL]) {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) else {
            return ([], [:])
        }
        let decoder = JSONDecoder()
        var loaded: [PetSpec] = []
        var fileMap: [String: URL] = [:]
        var seenIDs = reservedIDs
        for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let spec = try? decoder.decode(PetSpec.self, from: data),
                  spec.validate().isEmpty,
                  !seenIDs.contains(spec.id) else { continue }
            seenIDs.insert(spec.id)
            loaded.append(spec)
            fileMap[spec.id] = url
        }
        return (loaded, fileMap)
    }

    func reloadBuiltInPets() {
        guard let dir = Self.builtInDirectoryURL else {
            builtInPets = []
            activeCache = nil
            return
        }
        let (loaded, _) = Self.loadSpecs(in: dir)
        let orderIndex = Dictionary(uniqueKeysWithValues: Self.defaultBuiltInOrder.enumerated().map { ($1, $0) })
        builtInPets = loaded.sorted { a, b in
            let ia = orderIndex[a.id] ?? Int.max
            let ib = orderIndex[b.id] ?? Int.max
            return ia != ib ? ia < ib : a.id < b.id
        }
        activeCache = nil
    }

    func reloadCustomPets() {
        let (loaded, fileMap) = Self.loadSpecs(in: Self.customDirectoryURL, excluding: Set(builtInPets.map(\.id)))
        customPets = loaded
        customFileURLs = fileMap
        activeCache = nil
    }

    private func writeSpec(_ spec: PetSpec, to url: URL) throws {
        let errors = spec.validate()
        if !errors.isEmpty {
            throw PetLibraryError.validationFailed(errors)
        }
        let normalized = spec.normalizedForStorage()
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var data = try encoder.encode(normalized)
            data.append(0x0A)
            try data.write(to: url, options: .atomic)
        } catch {
            throw PetLibraryError.ioError(error.localizedDescription)
        }
    }

    @discardableResult
    func saveCustomPet(_ spec: PetSpec) throws -> URL {
        if isBuiltIn(id: spec.id) {
            throw PetLibraryError.reservedBuiltInID(spec.id)
        }
        let url = customFileURL(id: spec.id)
        try writeSpec(spec, to: url)
        reloadCustomPets()
        return url
    }

    @discardableResult
    func saveBuiltInPet(_ spec: PetSpec, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent("\(spec.id).json")
        try writeSpec(spec, to: url)
        return url
    }

    func deleteCustomPet(id: String) throws -> Bool {
        if isBuiltIn(id: id) {
            throw PetLibraryError.cannotDeleteBuiltIn(id)
        }
        guard PetSpec.isValidID(id) else {
            throw PetLibraryError.validationFailed(["id 长度必须在 1...48 之间，只能包含小写字母、数字、'-'、'_'，且必须以小写字母或数字开头"])
        }
        reloadCustomPets()
        let url = customFileURL(id: id).standardizedFileURL
        guard url.deletingLastPathComponent() == Self.customDirectoryURL.standardizedFileURL else {
            throw PetLibraryError.validationFailed(["非法路径"])
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            return false
        }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw PetLibraryError.ioError(error.localizedDescription)
        }
        reloadCustomPets()
        if CatSettings.shared.customPetID == id {
            select(nil)
        }
        return true
    }

    /// 当前选中的 PetSpec 猫；选的是经典猫时为 nil
    var active: PetSpec? {
        if let previewOverride { return previewOverride }
        guard let id = CatSettings.shared.customPetID else { return nil }
        if let cached = activeCache, cached.id == id { return cached }
        activeCache = pet(id: id)
        return activeCache
    }

    private var activeCache: PetSpec?

    /// 切换到某只猫：PetSpec 猫同时把 coatTheme 切到它借用的那只（渲染器靠这个选画法）
    func select(_ pet: PetSpec?) {
        let settings = CatSettings.shared
        if let pet {
            settings.coatTheme = pet.style.baseCoat
            settings.customPetID = pet.id
        } else {
            settings.customPetID = nil
        }
    }
}
