import AppKit
import CoreGraphics
import Darwin
import Foundation
import QuartzCore

// MARK: - Paths & Preferences

enum AgentControlPaths {
    static let appBundleID = "ai.today.coolcat"

    static var stateFileURL: URL {
        PetLibrary.dataDirectoryURL.appendingPathComponent("state.json")
    }

    static func preferences() -> UserDefaults {
        if let suite = ProcessInfo.processInfo.environment["COOLCAT_DEFAULTS_SUITE"], !suite.isEmpty {
            return UserDefaults(suiteName: suite) ?? .standard
        }
        if Bundle.main.bundleIdentifier == appBundleID {
            return .standard
        }
        return UserDefaults(suiteName: appBundleID) ?? .standard
    }
}

// MARK: - API Slugs & Parsers

extension CatCoatTheme {
    var apiName: String {
        switch self {
        case .classicBlack: return "classicBlack"
        case .siamese: return "siamese"
        case .shorthair: return "shorthair"
        case .orangeWhite: return "orangeWhite"
        }
    }

    static func parse(_ raw: String) -> CatCoatTheme? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        return allCases.first {
            $0.apiName.lowercased() == lower
                || $0.rawValue.lowercased() == lower
                || $0.breedName.lowercased() == lower
        }
    }
}

extension EyeColorTheme {
    var apiName: String {
        switch self {
        case .neonChartreuse: return "neonChartreuse"
        case .siameseBlue: return "siameseBlue"
        case .warmAmber: return "warmAmber"
        case .iceCyan: return "iceCyan"
        case .softAmber: return "softAmber"
        case .referenceHazel: return "referenceHazel"
        }
    }

    static func parse(_ raw: String) -> EyeColorTheme? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        return allCases.first {
            $0.apiName.lowercased() == lower || $0.rawValue.lowercased() == lower
        }
    }
}

extension KeyboardTheme {
    var apiName: String {
        switch self {
        case .classicMilk: return "classicMilk"
        case .midnightHacker: return "midnightHacker"
        case .retroCream: return "retroCream"
        }
    }

    static func parse(_ raw: String) -> KeyboardTheme? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        return allCases.first {
            $0.apiName.lowercased() == lower || $0.rawValue.lowercased() == lower
        }
    }
}

extension CatAccessory {
    static func parse(_ raw: String) -> CatAccessory? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allCases.first { $0.rawValue.lowercased() == lower }
    }
}

extension RoamPose {
    var apiName: String {
        switch self {
        case .stand: return "stand"
        case .walk: return "walk"
        case .run: return "run"
        case .crouch: return "crouch"
        case .air: return "air"
        case .land: return "land"
        case .sit: return "sit"
        case .peek: return "peek"
        case .stalk: return "stalk"
        case .wiggle: return "wiggle"
        case .climb: return "climb"
        case .sign: return "sign"
        case .curl: return "curl"
        case .pawShake: return "pawShake"
        case .bodyShake: return "bodyShake"
        case .knockTap: return "knockTap"
        case .kick: return "kick"
        }
    }
}

extension FocusTimer.Phase {
    var apiName: String {
        switch self {
        case .idle: return "idle"
        case .focusing: return "focusing"
        case .resting: return "resting"
        }
    }
}

extension DanceMove {
    var apiName: String {
        switch self {
        case .headBob: return "headBob"
        case .sway: return "sway"
        case .raiseTheRoof: return "raiseTheRoof"
        case .bounce: return "bounce"
        case .conductor: return "conductor"
        case .shimmy: return "shimmy"
        case .headbang: return "headbang"
        case .gentleSway: return "gentleSway"
        case .dreamyCircle: return "dreamyCircle"
        case .slowNod: return "slowNod"
        case .concertWave: return "concertWave"
        case .rocking: return "rocking"
        }
    }
}

extension IdleAction {
    var apiName: String {
        switch self {
        case .yawn: return "yawn"
        case .stretch: return "stretch"
        case .lookAround: return "lookAround"
        case .knead: return "knead"
        case .lickPaw: return "lickPaw"
        case .lookAtTail: return "lookAtTail"
        case .slowBlink: return "slowBlink"
        case .patMouse: return "patMouse"
        }
    }
}

// MARK: - State Snapshot & Publisher

struct CatStateSnapshot: Codable, Equatable {
    struct Appearance: Codable, Equatable {
        var catName: String
        var displayName: String
        var mode: String
        var coatTheme: String
        var coatThemeTitle: String
        var petId: String?
        var petName: String?
        var petIsCustom: Bool
        var eyeTheme: String
        var eyeThemeTitle: String
        var accessory: String
        var keyboardTheme: String
        var keyboardThemeTitle: String
        var scale: Double
    }

    struct FocusState: Codable, Equatable {
        var phase: String
        var remainingSeconds: Int
        var completedToday: Int
    }

    struct CodingAgentActivity: Codable, Equatable {
        var agent: String
        var project: String
        var status: String
        var detail: String
        var elapsedSeconds: Int?
    }

    struct Activity: Codable, Equatable {
        var visible: Bool
        var mode: String
        var roamPose: String?
        var holdingSign: Bool
        var dancing: Bool
        var danceMove: String?
        var idleAction: String?
        var listening: Bool
        var inMeeting: Bool
        var micActive: Bool
        var cameraActive: Bool
        var sleepy: Bool
        var focus: FocusState
        var codingAgents: [CodingAgentActivity]
        var visitorsCount: Int
    }

    struct BondState: Codable, Equatable {
        var level: Int
        var title: String
        var points: Int
        var nextLevelPoints: Int?
        var petsTotal: Int
        var fedToday: Int
        var feedDailyLimit: Int
    }

    var schemaVersion: Int = 1
    var running: Bool
    var pid: Int32?
    var updatedAt: String
    var appearance: Appearance
    var activity: Activity?
    var bond: BondState?

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    static func isoNow() -> String {
        isoFormatter.string(from: Date())
    }

    static func buildAppearance(catName: String, coat: CatCoatTheme, eye: EyeColorTheme,
                                keyboard: KeyboardTheme, accessory: CatAccessory, scale: Double,
                                pet: PetSpec?, isBuiltInPet: Bool) -> Appearance {
        let trimmed = CatProfile.cleanName(catName)
        let breed = pet?.name ?? coat.breedName
        let display = trimmed.isEmpty ? breed : trimmed
        let effectiveEyeTitle = pet.map { "\($0.name) (\($0.eye))" } ?? eye.rawValue
        return Appearance(
            catName: trimmed,
            displayName: display,
            mode: pet == nil ? "classic" : "pet",
            coatTheme: coat.apiName,
            coatThemeTitle: coat.breedName,
            petId: pet?.id,
            petName: pet?.name,
            petIsCustom: pet != nil && !isBuiltInPet,
            eyeTheme: eye.apiName,
            eyeThemeTitle: effectiveEyeTitle,
            accessory: accessory.rawValue,
            keyboardTheme: keyboard.apiName,
            keyboardThemeTitle: keyboard.rawValue,
            scale: (scale * 100).rounded() / 100
        )
    }

    static func offlineSnapshot(defaults: UserDefaults = AgentControlPaths.preferences(),
                                library: PetLibrary = .shared) -> CatStateSnapshot {
        library.reloadCustomPets()
        let coat = CatCoatTheme(rawValue: defaults.string(forKey: "CoolCat.CoatTheme") ?? "") ?? .classicBlack
        let eye = EyeColorTheme.saved(defaults.string(forKey: "CoolCat.EyeTheme") ?? "")
        let keyboard = KeyboardTheme(rawValue: defaults.string(forKey: "CoolCat.KeyboardTheme") ?? "") ?? .classicMilk
        let accessory = CatAccessory(rawValue: defaults.string(forKey: "CoolCat.Accessory") ?? "") ?? .none
        let savedScale = defaults.double(forKey: "CoolCat.Scale")
        let scale = savedScale > 0.3 ? savedScale : 1.0
        let catName = defaults.string(forKey: "CoolCat.CatName") ?? ""
        let petID = defaults.string(forKey: "CoolCat.CustomPetID")
        let pet = petID.flatMap { library.pet(id: $0) }
        let appearance = buildAppearance(
            catName: catName,
            coat: pet?.style.baseCoat ?? coat,
            eye: eye,
            keyboard: keyboard,
            accessory: accessory,
            scale: scale,
            pet: pet,
            isBuiltInPet: pet.map { library.isBuiltIn(id: $0.id) } ?? false
        )
        return CatStateSnapshot(
            running: false,
            pid: nil,
            updatedAt: isoNow(),
            appearance: appearance,
            activity: nil,
            bond: nil
        )
    }
}

final class CatStatePublisher {
    private struct StateKey: Equatable {
        struct AgentKey: Equatable {
            var agent: String
            var project: String
            var status: String
            var detail: String
        }

        var running: Bool
        var pid: Int32?
        var appearance: CatStateSnapshot.Appearance
        var visible: Bool?
        var mode: String?
        var roamPose: String?
        var holdingSign: Bool?
        var dancing: Bool?
        var danceMove: String?
        var idleAction: String?
        var listening: Bool?
        var inMeeting: Bool?
        var micActive: Bool?
        var cameraActive: Bool?
        var sleepy: Bool?
        var focusPhase: String?
        var focusCompletedToday: Int?
        var codingAgents: [AgentKey]
        var visitorsCount: Int?
        var bond: CatStateSnapshot.BondState?

        init(_ snapshot: CatStateSnapshot) {
            running = snapshot.running
            pid = snapshot.pid
            appearance = snapshot.appearance
            visible = snapshot.activity?.visible
            mode = snapshot.activity?.mode
            roamPose = snapshot.activity?.roamPose
            holdingSign = snapshot.activity?.holdingSign
            dancing = snapshot.activity?.dancing
            danceMove = snapshot.activity?.danceMove
            idleAction = snapshot.activity?.idleAction
            listening = snapshot.activity?.listening
            inMeeting = snapshot.activity?.inMeeting
            micActive = snapshot.activity?.micActive
            cameraActive = snapshot.activity?.cameraActive
            sleepy = snapshot.activity?.sleepy
            focusPhase = snapshot.activity?.focus.phase
            focusCompletedToday = snapshot.activity?.focus.completedToday
            codingAgents = (snapshot.activity?.codingAgents ?? []).map {
                AgentKey(agent: $0.agent, project: $0.project, status: $0.status, detail: $0.detail)
            }
            visitorsCount = snapshot.activity?.visitorsCount
            bond = snapshot.bond
        }
    }

    private struct TimerKey: Equatable {
        var focusRemaining: Int?
        var agentElapsed: [Int?]

        init(_ snapshot: CatStateSnapshot) {
            focusRemaining = snapshot.activity?.focus.remainingSeconds
            agentElapsed = (snapshot.activity?.codingAgents ?? []).map(\.elapsedSeconds)
        }
    }

    private var lastStateKey: StateKey?
    private var lastTimerKey: TimerKey?
    private var lastWriteTime: CFTimeInterval = 0
    private let timerThrottle: CFTimeInterval = 2.0

    func publish(_ snapshot: CatStateSnapshot, now: CFTimeInterval, force: Bool = false) {
        let stateKey = StateKey(snapshot)
        let timerKey = TimerKey(snapshot)
        let discreteChanged = stateKey != lastStateKey
        let timerChanged = timerKey != lastTimerKey

        guard force || discreteChanged || (timerChanged && now - lastWriteTime >= timerThrottle) else {
            return
        }
        write(snapshot)
        lastStateKey = stateKey
        lastTimerKey = timerKey
        lastWriteTime = now
    }

    func markStopped(appearance: CatStateSnapshot.Appearance) {
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let data = try? Data(contentsOf: AgentControlPaths.stateFileURL),
           let existing = try? JSONDecoder().decode(CatStateSnapshot.self, from: data),
           existing.running,
           let owner = existing.pid,
           owner != myPID,
           AgentControlBridge.isProcessAlive(owner) {
            return
        }
        let snapshot = CatStateSnapshot(
            running: false,
            pid: nil,
            updatedAt: CatStateSnapshot.isoNow(),
            appearance: appearance,
            activity: nil,
            bond: nil
        )
        write(snapshot)
        lastStateKey = StateKey(snapshot)
        lastTimerKey = TimerKey(snapshot)
        lastWriteTime = CACurrentMediaTime()
    }

    private func write(_ snapshot: CatStateSnapshot) {
        var copy = snapshot
        if copy.updatedAt.isEmpty {
            copy.updatedAt = CatStateSnapshot.isoNow()
        }
        let url = AgentControlPaths.stateFileURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard var data = try? encoder.encode(copy) else { return }
        data.append(0x0A)
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - Live Control Bridge

struct AgentControlMessage: Codable {
    var reloadPets: Bool = false
    var invalidatedPetID: String? = nil
    var selectClassicCoat: String? = nil
    var selectPetID: String? = nil
    var catName: String? = nil
    var accessory: String? = nil
    var eyeTheme: String? = nil
    var keyboardTheme: String? = nil
    var scale: Double? = nil
}

enum AgentControlBridge {
    static let notificationName = Notification.Name("ai.today.coolcat.ctl-command")

    static func isProcessAlive(_ pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    static func isAppRunning() -> Bool {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let env = ProcessInfo.processInfo.environment
        let hasOverride = !(env["COOLCAT_DATA_DIR"] ?? "").isEmpty || !(env["COOLCAT_DEFAULTS_SUITE"] ?? "").isEmpty
        if !hasOverride {
            let runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: AgentControlPaths.appBundleID)
                .filter { $0.processIdentifier != myPID }
            if !runningApps.isEmpty { return true }
        }

        if let data = try? Data(contentsOf: AgentControlPaths.stateFileURL),
           let snap = try? JSONDecoder().decode(CatStateSnapshot.self, from: data),
           snap.running, let pid = snap.pid, pid != myPID, isProcessAlive(pid) {
            return true
        }
        return false
    }

    static func post(_ message: AgentControlMessage) {
        guard let data = try? JSONEncoder().encode(message),
              let json = String(data: data, encoding: .utf8) else { return }
        DistributedNotificationCenter.default().postNotificationName(
            notificationName,
            object: nil,
            userInfo: ["json": json],
            deliverImmediately: true
        )
    }

    static func readStatusSnapshot() -> CatStateSnapshot {
        if let data = try? Data(contentsOf: AgentControlPaths.stateFileURL),
           let snap = try? JSONDecoder().decode(CatStateSnapshot.self, from: data),
           snap.running,
           let pid = snap.pid,
           isProcessAlive(pid) {
            return snap
        }
        return CatStateSnapshot.offlineSnapshot()
    }

    static func applyOffline(_ message: AgentControlMessage, defaults: UserDefaults = AgentControlPaths.preferences()) {
        if let petID = message.selectPetID, let pet = PetLibrary.shared.pet(id: petID) {
            defaults.set(pet.id, forKey: "CoolCat.CustomPetID")
            defaults.set(pet.style.baseCoat.rawValue, forKey: "CoolCat.CoatTheme")
        } else if let coatRaw = message.selectClassicCoat, let coat = CatCoatTheme.parse(coatRaw) {
            defaults.removeObject(forKey: "CoolCat.CustomPetID")
            defaults.set(coat.rawValue, forKey: "CoolCat.CoatTheme")
            if message.eyeTheme == nil {
                defaults.set(coat.signatureEye.rawValue, forKey: "CoolCat.EyeTheme")
            }
        }
        if let name = message.catName {
            defaults.set(CatProfile.cleanName(name), forKey: "CoolCat.CatName")
        }
        if let accRaw = message.accessory, let acc = CatAccessory.parse(accRaw) {
            defaults.set(acc.rawValue, forKey: "CoolCat.Accessory")
        }
        if let eyeRaw = message.eyeTheme, let eye = EyeColorTheme.parse(eyeRaw) {
            defaults.set(eye.rawValue, forKey: "CoolCat.EyeTheme")
        }
        if let kbRaw = message.keyboardTheme, let kb = KeyboardTheme.parse(kbRaw) {
            defaults.set(kb.rawValue, forKey: "CoolCat.KeyboardTheme")
        }
        if let scale = message.scale {
            defaults.set(max(0.5, min(2.0, scale)), forKey: "CoolCat.Scale")
        }
        defaults.synchronize()
    }
}

// MARK: - Self-Describing Schema

enum PetSpecSchema {
    struct FieldDoc: Codable {
        var name: String
        var type: String
        var required: Bool
        var values: [String]?
        var range: String?
        var defaultValue: String?
        var description: String
    }

    struct AppearanceOptionsDoc: Codable {
        var coatThemes: [String]
        var eyeThemes: [String]
        var keyboardThemes: [String]
        var accessories: [String]
    }

    struct SaveTargetDoc: Codable {
        var name: String
        var directory: String
        var needsRebuild: Bool
        var description: String
    }

    struct Document: Codable {
        var schemaVersion: Int
        var storageDirectory: String
        var builtInStorageDirectory: String
        var saveTargets: [SaveTargetDoc]
        var fields: [FieldDoc]
        var shapeFields: [FieldDoc]
        var appearanceOptions: AppearanceOptionsDoc
        var example: PetSpec
    }

    static func build() -> Document {
        let builtInDir = PetLibrary.findRepoBuiltInDirectory()?.path ?? "Resources/pets"
        return Document(
            schemaVersion: 1,
            storageDirectory: PetLibrary.customDirectoryURL.path,
            builtInStorageDirectory: builtInDir,
            saveTargets: [
                SaveTargetDoc(
                    name: "local",
                    directory: PetLibrary.customDirectoryURL.path,
                    needsRebuild: false,
                    description: "默认目标：保存到本机自定义目录，支持 --select 立即热重载，不改动仓库代码"
                ),
                SaveTargetDoc(
                    name: "builtin",
                    directory: builtInDir,
                    needsRebuild: true,
                    description: "写入项目默认内置猫目录 Resources/pets/<id>.json，需重新运行 ./build.sh 后生效"
                ),
            ],
            fields: [
                FieldDoc(name: "id", type: "string", required: true, values: nil, range: "1...48 chars, ^[a-z0-9][a-z0-9_-]*$", defaultValue: nil,
                         description: "唯一标识符，同时用作文件名 <id>.json（不能与内置猫 ID 重复）"),
                FieldDoc(name: "name", type: "string", required: true, values: nil, range: "1...24 chars", defaultValue: nil,
                         description: "猫咪展示名称（品种名/昵称）"),
                FieldDoc(name: "style", type: "enum", required: true, values: PetSpec.Style.allCases.map(\.rawValue), range: nil, defaultValue: nil,
                         description: "底层画法模板：solid=纯色，tabby=虎斑+白肚，bicolor=白底+色块，colorpoint=重点色面罩/耳爪尾"),
                FieldDoc(name: "main", type: "hexColor", required: true, values: nil, range: "#RRGGBB", defaultValue: nil,
                         description: "主色：solid/tabby 的毛色，bicolor 的色块色，colorpoint 的重点色（脸/耳/爪/尾）"),
                FieldDoc(name: "secondary", type: "hexColor", required: true, values: nil, range: "#RRGGBB", defaultValue: nil,
                         description: "副色：tabby/bicolor 的白肚皮与底色，colorpoint 的身体浅色"),
                FieldDoc(name: "accent", type: "hexColor", required: true, values: nil, range: "#RRGGBB", defaultValue: nil,
                         description: "点缀色：虎斑条纹、色块阴影或三花第二色块"),
                FieldDoc(name: "eye", type: "hexColor", required: true, values: nil, range: "#RRGGBB", defaultValue: nil,
                         description: "瞳色（右眼，以及未设 eye2 时的双眼）"),
                FieldDoc(name: "eye2", type: "hexColor?", required: false, values: nil, range: "#RRGGBB", defaultValue: "null",
                         description: "鸳鸯眼左眼瞳色；省略或 null 表示双眼同色"),
                FieldDoc(name: "shape", type: "object", required: false, values: nil, range: nil, defaultValue: "{}",
                         description: "体型与五官参数对象，可省略任意字段使用默认值"),
                FieldDoc(name: "tricolor", type: "boolean?", required: false, values: nil, range: nil, defaultValue: "false",
                         description: "是否在 bicolor 基础上叠加黑色/accent 色块（三花效果，仅 bicolor 生效）"),
                FieldDoc(name: "whiteFace", type: "boolean?", required: false, values: nil, range: nil, defaultValue: "false",
                         description: "大白脸遮罩：白色从额头细线向下覆盖两眼之间与下半张脸"),
                FieldDoc(name: "seatedForm", type: "enum?", required: false,
                         values: PetSpec.SeatedForm.allCases.map(\.rawValue), range: nil, defaultValue: "null",
                         description: "xiaoheiHuman=键盘前的小黑人形，离座漫游变猫；省略保持猫形"),
                FieldDoc(name: "faceStyle", type: "enum?", required: false,
                         values: PetSpec.FaceStyle.allCases.map(\.rawValue), range: nil, defaultValue: "null",
                         description: "minimal=简洁动画脸，小圆瞳、无胡须/腮红/眼部高光；省略保留原画法"),
                FieldDoc(name: "innerEar", type: "hexColor?", required: false, values: nil, range: "#RRGGBB", defaultValue: "null",
                         description: "自定义耳内颜色，省略使用模板颜色"),
                FieldDoc(name: "nose", type: "hexColor?", required: false, values: nil, range: "#RRGGBB", defaultValue: "null",
                         description: "自定义鼻子颜色，省略使用模板颜色"),
                FieldDoc(name: "whiteLegs", type: "boolean?", required: false, values: nil, range: nil, defaultValue: "false",
                         description: "前腿整条使用副色（白色），适用于白袜/双色猫"),
            ],
            shapeFields: [
                FieldDoc(name: "earStyle", type: "enum", required: false, values: PetSpec.EarStyle.allCases.map(\.rawValue), range: nil, defaultValue: "pointed",
                         description: "耳朵形态：pointed=立耳，folded=折耳，round=圆耳，floppy=垂耳"),
                FieldDoc(name: "headShape", type: "enum", required: false, values: PetSpec.HeadShape.allCases.map(\.rawValue), range: nil, defaultValue: "round",
                         description: "脸型：round=圆脸，wedge=楔形尖下巴（德文/东短风格）"),
                FieldDoc(name: "earSize", type: "number", required: false, values: nil, range: "0.5...2.0", defaultValue: "1.0",
                         description: "耳朵大小系数"),
                FieldDoc(name: "earFlare", type: "number", required: false, values: nil, range: "-0.3...0.9", defaultValue: "0.0",
                         description: "耳朵向外撇开的角度（弧度，正值更像招风耳）"),
                FieldDoc(name: "headSize", type: "number", required: false, values: nil, range: "0.65...1.35", defaultValue: "1.0",
                         description: "整颗头连同五官耳朵的等比缩放"),
                FieldDoc(name: "headWidth", type: "number", required: false, values: nil, range: "0.7...1.5", defaultValue: "1.0",
                         description: "脸宽系数（两颊鼓起程度）"),
                FieldDoc(name: "bodyWidth", type: "number", required: false, values: nil, range: "0.5...1.6", defaultValue: "1.0",
                         description: "身体胖瘦系数"),
                FieldDoc(name: "tailWidth", type: "number", required: false, values: nil, range: "0.5...1.8", defaultValue: "1.0",
                         description: "尾巴粗细系数"),
                FieldDoc(name: "limbWidth", type: "number", required: false, values: nil, range: "0.5...1.5", defaultValue: "1.0",
                         description: "四肢粗细系数"),
                FieldDoc(name: "eyeScale", type: "number", required: false, values: nil, range: "0.6...1.5", defaultValue: "1.0",
                         description: "眼睛大小系数"),
                FieldDoc(name: "fluffy", type: "boolean", required: false, values: nil, range: nil, defaultValue: "false",
                         description: "长毛两颊蓬毛"),
                FieldDoc(name: "curlyWhiskers", type: "boolean", required: false, values: nil, range: nil, defaultValue: "false",
                         description: "卷胡须（德文卷毛风）"),
                FieldDoc(name: "wavyCoat", type: "boolean", required: false, values: nil, range: nil, defaultValue: "false",
                         description: "身体卷毛纹理"),
            ],
            appearanceOptions: AppearanceOptionsDoc(
                coatThemes: CatCoatTheme.allCases.map(\.apiName),
                eyeThemes: EyeColorTheme.allCases.map(\.apiName),
                keyboardThemes: KeyboardTheme.allCases.map(\.apiName),
                accessories: CatAccessory.allCases.map(\.rawValue)
            ),
            example: PetSpec(
                id: "mint-agent",
                name: "薄荷小猫",
                style: .bicolor,
                main: "#4FA69A",
                secondary: "#F8FAF7",
                accent: "#2D6B62",
                eye: "#FFD166",
                eye2: "#6EC1E4",
                shape: .init(earStyle: .pointed, earSize: 1.12, bodyWidth: 0.96, tailWidth: 1.05, headWidth: 1.02, fluffy: true),
                whiteFace: true,
                whiteLegs: true
            )
        )
    }
}

// MARK: - Single-Pet Offscreen Preview

enum CustomPetPreviewRenderer {
    static func render(_ spec: PetSpec, to path: String,
                       accessory: CatAccessory = .none,
                       keyboard: KeyboardTheme = .classicMilk) throws {
        let normalized = spec.normalizedForStorage()
        let settings = CatSettings.shared
        let savedPersist = settings.persistChanges
        let saved = (settings.coatTheme, settings.eyeTheme, settings.customPetID, settings.keyboardTheme, settings.accessory)
        let savedOverride = PetLibrary.shared.previewOverride
        defer {
            PetLibrary.shared.previewOverride = savedOverride
            settings.coatTheme = saved.0
            settings.eyeTheme = saved.1
            settings.customPetID = saved.2
            settings.keyboardTheme = saved.3
            settings.accessory = saved.4
            settings.persistChanges = savedPersist
        }

        settings.persistChanges = false
        PetLibrary.shared.previewOverride = normalized
        settings.coatTheme = normalized.style.baseCoat
        settings.eyeTheme = normalized.style.baseCoat.signatureEye
        settings.keyboardTheme = keyboard
        settings.accessory = accessory

        let seatedPoses: [(String, (CatPhysics) -> Void)] = [
            ("正脸", { _ in }),
            ("侧头 · 耳机", { p in
                p.headphonesOn.value = 1
                if normalized.id == SiamesePet.id {
                    p.previewSiameseTurn()
                    return
                }
                p.headYaw.value = -0.7
                p.headPitch.value = -0.2
                p.headTilt.value = -0.08
            }),
            ("打字", { p in
                if normalized.id == SiamesePet.id {
                    p.previewSiameseTyping()
                    return
                }
                let l = KeyboardLayout.canvasPoint(for: .j)
                let r = KeyboardLayout.canvasPoint(for: .f)
                p.leftPaw.x.value = l.x; p.leftPaw.y.value = l.y
                p.rightPaw.x.value = r.x; p.rightPaw.y.value = r.y
                p.headPitch.value = 0.5
            })
        ]

        let walkerPoses: [(String, CatRenderer.WalkerPose)] = [
            ("漫步", .init(pose: .walk, phase: 0.9, facing: 1, air: 0, time: 1.0, blink: false,
                           runBlend: 0, moveBlend: 1)),
            ("飞奔", .init(pose: .run, phase: 1.6, facing: 1, air: 0, time: 1.0, blink: false,
                           runBlend: 1, moveBlend: 1)),
            ("打盹", .init(pose: .curl, phase: 0, facing: 1, air: 0, time: 1.0, blink: false,
                           curl: 1, asleep: true))
        ]

        let cols = 3
        let cellW = 360
        let seatedH = 320
        let walkerH = 230
        let totalW = cellW * cols
        let totalH = seatedH + walkerH
        let scale = 2

        guard let ctx = CGContext(
            data: nil,
            width: totalW * scale,
            height: totalH * scale,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw PetLibraryError.ioError("无法创建离屏画布")
        }

        ctx.translateBy(x: 0, y: CGFloat(totalH * scale))
        ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
        ctx.setFillColor(NSColor(calibratedRed: 0.66, green: 0.70, blue: 0.68, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: totalW, height: totalH))

        // Row 1: Seated poses
        for (col, item) in seatedPoses.enumerated() {
            let physics = CatPhysics()
            item.1(physics)
            let x0 = CGFloat(col * cellW)
            ctx.saveGState()
            ctx.translateBy(x: x0, y: 0)
            ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.25).cgColor)
            ctx.stroke(CGRect(x: 0.5, y: 0.5, width: CGFloat(cellW) - 1, height: CGFloat(seatedH) - 1))
            CatRenderer.draw(in: ctx, physics: physics, showPermissionPill: false)
            drawLabel("\(normalized.name) · \(item.0)", at: CGPoint(x: 12, y: CGFloat(seatedH) - 24), in: ctx)
            ctx.restoreGState()
        }

        // Row 2: Roaming walker poses
        let previewProfile = CatProfile(
            name: normalized.name,
            breed: normalized.name,
            coat: normalized.style.baseCoat.rawValue,
            eye: normalized.style.baseCoat.signatureEye.rawValue,
            petID: normalized.id,
            accessory: accessory.rawValue,
            petSpec: normalized
        )

        CatRenderer.drawing(as: previewProfile) {
            for (col, item) in walkerPoses.enumerated() {
                let x0 = CGFloat(col * cellW)
                let y0 = CGFloat(seatedH)
                ctx.saveGState()
                ctx.translateBy(x: x0, y: y0)
                ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.25).cgColor)
                ctx.stroke(CGRect(x: 0.5, y: 0.5, width: CGFloat(cellW) - 1, height: CGFloat(walkerH) - 1))

                let groundY: CGFloat = 196
                ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: 0.22).cgColor)
                ctx.setLineWidth(1)
                ctx.move(to: CGPoint(x: 36, y: groundY))
                ctx.addLine(to: CGPoint(x: CGFloat(cellW) - 36, y: groundY))
                ctx.strokePath()

                ctx.saveGState()
                let feet = CGPoint(x: CGFloat(cellW) / 2, y: groundY)
                ctx.translateBy(x: feet.x - CatRenderer.walkerFeet.x, y: feet.y - CatRenderer.walkerFeet.y)
                CatRenderer.drawWalker(in: ctx, pose: item.1)
                ctx.restoreGState()

                drawLabel("漫游 · \(item.0)", at: CGPoint(x: 12, y: CGFloat(walkerH) - 24), in: ctx)
                ctx.restoreGState()
            }
        }

        guard let image = ctx.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            throw PetLibraryError.ioError("PNG 编码失败")
        }
        let outURL = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: outURL, options: .atomic)
    }

    private static func drawLabel(_ text: String, at pt: CGPoint, in ctx: CGContext) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]).draw(at: pt)
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - CLI Dispatcher

enum AgentControlCLI {
    private struct ErrorResponse: Codable {
        var ok: Bool = false
        var error: String
        var details: [String]? = nil
    }

    private struct PetListResponse: Codable {
        struct ClassicEntry: Codable {
            var id: String
            var name: String
            var defaultEye: String
        }

        struct CustomEntry: Codable {
            var spec: PetSpec
            var filePath: String
        }

        var active: CatStateSnapshot.Appearance
        var classics: [ClassicEntry]
        var builtInPets: [PetSpec]
        var customPets: [CustomEntry]
    }

    private struct PetSaveResponse: Codable {
        var ok: Bool = true
        var target: String
        var pet: PetSpec
        var path: String
        var selected: Bool
        var notifiedRunningApp: Bool
        var needsRebuild: Bool
        var note: String? = nil
    }

    private struct PetSelectResponse: Codable {
        var ok: Bool = true
        var mode: String
        var selected: String
        var notifiedRunningApp: Bool
    }

    private struct PetDeleteResponse: Codable {
        var ok: Bool = true
        var id: String
        var deleted: Bool
        var notifiedRunningApp: Bool
    }

    private struct PetPreviewResponse: Codable {
        var ok: Bool = true
        var petId: String
        var path: String
    }

    private struct AppearanceResponse: Codable {
        var ok: Bool = true
        var applied: AgentControlMessage
        var notifiedRunningApp: Bool
        var note: String? = nil
    }

    static func run(arguments: [String]) -> Never {
        // 避免 CLI 过程里的 PetLibrary 副作用改写真实 UserDefaults
        CatSettings.shared.persistChanges = false

        guard let cmd = arguments.first, !["help", "--help", "-h"].contains(cmd) else {
            printUsage()
            exit(0)
        }

        let rest = Array(arguments.dropFirst())
        switch cmd {
        case "status":
            guard rest.isEmpty else { fail("status 命令不接受额外参数") }
            printJSON(AgentControlBridge.readStatusSnapshot())
            exit(0)
        case "pet":
            runPetCommand(rest)
        case "appearance":
            runAppearanceCommand(rest)
        default:
            fail("未知子命令 '\(cmd)'。运行 `CoolCat ctl --help` 查看用法。")
        }
    }

    private static func runPetCommand(_ args: [String]) -> Never {
        guard let sub = args.first else {
            fail("缺少 pet 子命令（schema / list / get / save / select / delete / preview）")
        }
        if ["help", "--help", "-h"].contains(sub) {
            printUsage()
            exit(0)
        }
        let rest = Array(args.dropFirst())
        switch sub {
        case "schema":
            guard rest.isEmpty else { fail("pet schema 不接受额外参数") }
            printJSON(PetSpecSchema.build())
            exit(0)

        case "list":
            guard rest.isEmpty else { fail("pet list 不接受额外参数") }
            PetLibrary.shared.reloadCustomPets()
            let snap = AgentControlBridge.readStatusSnapshot()
            let classics = CatCoatTheme.allCases.map {
                PetListResponse.ClassicEntry(id: $0.apiName, name: $0.breedName, defaultEye: $0.signatureEye.apiName)
            }
            let customs = PetLibrary.shared.customPets.map {
                PetListResponse.CustomEntry(spec: $0, filePath: PetLibrary.shared.customFileURL(id: $0.id).path)
            }
            printJSON(PetListResponse(
                active: snap.appearance,
                classics: classics,
                builtInPets: PetLibrary.builtIns,
                customPets: customs
            ))
            exit(0)

        case "get":
            guard rest.count == 1 else { fail("用法: CoolCat ctl pet get <id>") }
            PetLibrary.shared.reloadCustomPets()
            guard let pet = PetLibrary.shared.pet(id: rest[0]) else {
                fail("找不到 id 为 '\(rest[0])' 的猫咪（仅查询 PetSpec 猫，经典猫请用 pet list 查看）")
            }
            printJSON(pet)
            exit(0)

        case "save":
            let usage = "用法: CoolCat ctl pet save <file.json|-> [--target local|builtin] [--builtin-dir <dir>] [--select]"
            var fileArg: String?
            var selectAfter = false
            var target = "local"
            var builtinDirArg: String?
            var idx = 0
            while idx < rest.count {
                let arg = rest[idx]
                switch arg {
                case "--select":
                    selectAfter = true
                case "--target":
                    idx += 1
                    guard idx < rest.count else { fail("--target 缺少参数（local 或 builtin）。\(usage)") }
                    target = rest[idx].lowercased()
                    guard target == "local" || target == "builtin" else {
                        fail("未知 --target '\(rest[idx])'（仅支持 local 或 builtin）。\(usage)")
                    }
                case "--builtin-dir":
                    idx += 1
                    guard idx < rest.count else { fail("--builtin-dir 缺少目录路径。\(usage)") }
                    builtinDirArg = rest[idx]
                default:
                    if arg.hasPrefix("-") && arg != "-" {
                        fail("未知参数 '\(arg)'。\(usage)")
                    } else if fileArg == nil {
                        fileArg = arg
                    } else {
                        fail("参数过多：只能指定一个输入文件")
                    }
                }
                idx += 1
            }
            guard let fileArg else { fail(usage) }
            if target == "local", builtinDirArg != nil {
                fail("--builtin-dir 仅配合 --target builtin 使用")
            }
            if target == "builtin", selectAfter {
                fail("--target builtin 写入项目 Resources/pets/，需运行 ./build.sh 重新构建后才能选中；若想立即热重载使用请改用 --target local --select")
            }
            let spec = decodePetSpec(from: fileArg)
            do {
                if target == "builtin" {
                    let targetDir: URL
                    if let builtinDirArg {
                        targetDir = URL(fileURLWithPath: builtinDirArg, isDirectory: true)
                    } else if let envDir = ProcessInfo.processInfo.environment["COOLCAT_BUILTIN_PETS_DIR"], !envDir.isEmpty {
                        targetDir = URL(fileURLWithPath: envDir, isDirectory: true)
                    } else if let repoDir = PetLibrary.findRepoBuiltInDirectory() {
                        targetDir = repoDir
                    } else {
                        fail("未找到项目内置猫目录 Resources/pets（请在 CoolCat 仓库目录内运行，或通过 --builtin-dir 指定目录）")
                    }
                    let url = try PetLibrary.shared.saveBuiltInPet(spec, in: targetDir)
                    let saved = spec.normalizedForStorage()
                    printJSON(PetSaveResponse(
                        ok: true,
                        target: "builtin",
                        pet: saved,
                        path: url.path,
                        selected: false,
                        notifiedRunningApp: false,
                        needsRebuild: true,
                        note: "已写入项目默认内置猫目录，运行 ./build.sh 重新构建后生效"
                    ))
                    exit(0)
                }

                let url = try PetLibrary.shared.saveCustomPet(spec)
                let saved = PetLibrary.shared.pet(id: spec.id) ?? spec.normalizedForStorage()
                let msg = AgentControlMessage(
                    reloadPets: true,
                    invalidatedPetID: saved.id,
                    selectPetID: selectAfter ? saved.id : nil
                )
                let running = AgentControlBridge.isAppRunning()
                if running {
                    AgentControlBridge.post(msg)
                } else if selectAfter {
                    AgentControlBridge.applyOffline(msg)
                } else {
                    let prefs = AgentControlPaths.preferences()
                    if prefs.string(forKey: "CoolCat.CustomPetID") == saved.id {
                        prefs.set(saved.style.baseCoat.rawValue, forKey: "CoolCat.CoatTheme")
                        prefs.synchronize()
                    }
                }
                printJSON(PetSaveResponse(
                    ok: true,
                    target: "local",
                    pet: saved,
                    path: url.path,
                    selected: selectAfter,
                    notifiedRunningApp: running,
                    needsRebuild: false
                ))
                exit(0)
            } catch let error as PetLibraryError {
                if case .validationFailed(let details) = error {
                    fail("猫咪配置校验失败", details: details)
                }
                fail(error.localizedDescription)
            } catch {
                fail(error.localizedDescription)
            }

        case "select":
            guard rest.count == 1 else { fail("用法: CoolCat ctl pet select <id>") }
            PetLibrary.shared.reloadCustomPets()
            let target = rest[0]
            let classicInput = target.hasPrefix("classic:") ? String(target.dropFirst("classic:".count)) : target
            var msg = AgentControlMessage()
            let mode: String
            let selectedID: String
            if let pet = PetLibrary.shared.pet(id: target) {
                msg.selectPetID = pet.id
                mode = "pet"
                selectedID = pet.id
            } else if let coat = CatCoatTheme.parse(classicInput) {
                msg.selectClassicCoat = coat.apiName
                mode = "classic"
                selectedID = coat.apiName
            } else {
                fail("找不到猫咪 '\(target)'。可先运行 `CoolCat ctl pet list` 查看所有可用 ID。")
            }
            let running = AgentControlBridge.isAppRunning()
            if running {
                AgentControlBridge.post(msg)
            } else {
                AgentControlBridge.applyOffline(msg)
            }
            printJSON(PetSelectResponse(mode: mode, selected: selectedID, notifiedRunningApp: running))
            exit(0)

        case "delete":
            guard rest.count == 1 else { fail("用法: CoolCat ctl pet delete <id>") }
            let id = rest[0]
            do {
                let deleted = try PetLibrary.shared.deleteCustomPet(id: id)
                guard deleted else {
                    fail("找不到自定义猫咪 '\(id)'")
                }
                let msg = AgentControlMessage(reloadPets: true, invalidatedPetID: id)
                let running = AgentControlBridge.isAppRunning()
                if running {
                    AgentControlBridge.post(msg)
                } else {
                    let prefs = AgentControlPaths.preferences()
                    if prefs.string(forKey: "CoolCat.CustomPetID") == id {
                        prefs.removeObject(forKey: "CoolCat.CustomPetID")
                        prefs.synchronize()
                    }
                }
                printJSON(PetDeleteResponse(id: id, deleted: true, notifiedRunningApp: running))
                exit(0)
            } catch {
                fail(error.localizedDescription)
            }

        case "preview":
            var positionals: [String] = []
            var accessory: CatAccessory = .none
            var keyboard: KeyboardTheme = .classicMilk
            var i = 0
            while i < rest.count {
                let arg = rest[i]
                switch arg {
                case "--accessory":
                    i += 1
                    guard i < rest.count, let parsed = CatAccessory.parse(rest[i]) else {
                        fail("--accessory 无效，可选值: \(CatAccessory.allCases.map(\.rawValue).joined(separator: ", "))")
                    }
                    accessory = parsed
                case "--keyboard":
                    i += 1
                    guard i < rest.count, let parsed = KeyboardTheme.parse(rest[i]) else {
                        fail("--keyboard 无效，可选值: \(KeyboardTheme.allCases.map(\.apiName).joined(separator: ", "))")
                    }
                    keyboard = parsed
                default:
                    if arg.hasPrefix("-") && arg != "-" {
                        fail("未知参数 '\(arg)'。用法: CoolCat ctl pet preview <file.json|-> <out.png> [--accessory <acc>] [--keyboard <kb>]")
                    }
                    positionals.append(arg)
                }
                i += 1
            }
            guard positionals.count == 2 else {
                fail("用法: CoolCat ctl pet preview <file.json|-> <out.png> [--accessory <acc>] [--keyboard <kb>]")
            }
            let spec = decodePetSpec(from: positionals[0])
            let errors = spec.validate()
            if !errors.isEmpty {
                fail("猫咪配置校验失败", details: errors)
            }
            do {
                try CustomPetPreviewRenderer.render(spec, to: positionals[1], accessory: accessory, keyboard: keyboard)
                printJSON(PetPreviewResponse(petId: spec.id, path: positionals[1]))
                exit(0)
            } catch {
                fail(error.localizedDescription)
            }

        default:
            fail("未知 pet 子命令 '\(sub)'（支持 schema / list / get / save / select / delete / preview）")
        }
    }

    private static func runAppearanceCommand(_ args: [String]) -> Never {
        if args.isEmpty {
            fail("用法: CoolCat ctl appearance [--name <str>] [--accessory <acc>] [--eye <theme>] [--keyboard <theme>] [--scale <0.5..2.0>] [--pet <id>] [--coat <theme>]")
        }
        if args.count == 1 && ["help", "--help", "-h"].contains(args[0]) {
            printUsage()
            exit(0)
        }
        PetLibrary.shared.reloadCustomPets()
        var msg = AgentControlMessage()
        var hasChange = false
        var i = 0
        while i < args.count {
            let arg = args[i]
            switch arg {
            case "--name":
                i += 1
                guard i < args.count else { fail("--name 缺少参数值") }
                msg.catName = CatProfile.cleanName(args[i])
                hasChange = true
            case "--accessory":
                i += 1
                guard i < args.count, let acc = CatAccessory.parse(args[i]) else {
                    fail("--accessory 无效，可选值: \(CatAccessory.allCases.map(\.rawValue).joined(separator: ", "))")
                }
                msg.accessory = acc.rawValue
                hasChange = true
            case "--eye":
                i += 1
                guard i < args.count, let eye = EyeColorTheme.parse(args[i]) else {
                    fail("--eye 无效，可选值: \(EyeColorTheme.allCases.map(\.apiName).joined(separator: ", "))")
                }
                msg.eyeTheme = eye.apiName
                hasChange = true
            case "--keyboard":
                i += 1
                guard i < args.count, let kb = KeyboardTheme.parse(args[i]) else {
                    fail("--keyboard 无效，可选值: \(KeyboardTheme.allCases.map(\.apiName).joined(separator: ", "))")
                }
                msg.keyboardTheme = kb.apiName
                hasChange = true
            case "--scale":
                i += 1
                guard i < args.count, let value = Double(args[i]), value.isFinite, (0.5...2.0).contains(value) else {
                    fail("--scale 必须是 0.5 到 2.0 之间的数字")
                }
                msg.scale = value
                hasChange = true
            case "--pet":
                i += 1
                guard i < args.count else { fail("--pet 缺少 id") }
                guard let pet = PetLibrary.shared.pet(id: args[i]) else {
                    fail("找不到 PetSpec 猫咪 '\(args[i])'")
                }
                msg.selectPetID = pet.id
                hasChange = true
            case "--coat":
                i += 1
                guard i < args.count, let coat = CatCoatTheme.parse(args[i]) else {
                    fail("--coat 无效，可选值: \(CatCoatTheme.allCases.map(\.apiName).joined(separator: ", "))")
                }
                msg.selectClassicCoat = coat.apiName
                hasChange = true
            default:
                fail("未知参数 '\(arg)'")
            }
            i += 1
        }

        guard hasChange else { fail("请至少提供一个外观修改参数") }
        if msg.selectPetID != nil && msg.selectClassicCoat != nil {
            fail("--pet 与 --coat 不能同时指定")
        }

        let running = AgentControlBridge.isAppRunning()
        if running {
            AgentControlBridge.post(msg)
        } else {
            AgentControlBridge.applyOffline(msg)
        }

        let currentAfter = running ? nil : AgentControlBridge.readStatusSnapshot()
        let activePetMode: Bool = {
            if msg.selectPetID != nil { return true }
            if msg.selectClassicCoat != nil { return false }
            if let currentAfter { return currentAfter.appearance.mode == "pet" }
            return AgentControlBridge.readStatusSnapshot().appearance.mode == "pet"
        }()
        let note = (msg.eyeTheme != nil && activePetMode)
            ? "当前为 PetSpec 模式，小猫实际使用 PetSpec 自带的 eye 颜色；切换到经典猫或在 PetSpec 中修改 eye 后即可看到新瞳色。"
            : nil

        printJSON(AppearanceResponse(applied: msg, notifiedRunningApp: running, note: note))
        exit(0)
    }

    private static func decodePetSpec(from source: String) -> PetSpec {
        let data: Data
        if source == "-" {
            data = FileHandle.standardInput.readDataToEndOfFile()
        } else {
            do {
                data = try Data(contentsOf: URL(fileURLWithPath: source))
            } catch {
                fail("读取文件 '\(source)' 失败：\(error.localizedDescription)")
            }
        }
        do {
            return try JSONDecoder().decode(PetSpec.self, from: data)
        } catch {
            fail("解析 PetSpec JSON 失败：\(error.localizedDescription)")
        }
    }

    private static func printJSON<T: Encodable>(_ value: T) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(value),
              let str = String(data: data, encoding: .utf8) else {
            fail("JSON 编码失败")
        }
        print(str)
    }

    private static func fail(_ message: String, details: [String]? = nil) -> Never {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(ErrorResponse(error: message, details: details)) {
            FileHandle.standardError.write(data)
            FileHandle.standardError.write(Data("\n".utf8))
        } else {
            FileHandle.standardError.write(Data("{\"ok\":false,\"error\":\"\(message)\"}\n".utf8))
        }
        exit(1)
    }

    private static func printUsage() {
        let text = """
        CoolCat Agent CLI (`CoolCat ctl`)

        Usage:
          CoolCat ctl status
              读取当前猫咪状态 JSON（实时状态文件：\(AgentControlPaths.stateFileURL.path)）

          CoolCat ctl pet schema
              输出自定义猫咪 PetSpec 的 JSON Schema 与字段说明

          CoolCat ctl pet list
              列出当前选中状态、4 只经典猫、内置新猫与自定义 JSON 猫（\(PetLibrary.customDirectoryURL.path)）

          CoolCat ctl pet get <id>
              查看指定 PetSpec 猫咪的 JSON

          CoolCat ctl pet preview <file.json|-> <out.png> [--accessory <acc>] [--keyboard <kb>]
              离屏渲染单只猫预览图（坐姿正脸/侧头/打字 + 漫步/飞奔/打盹）

          CoolCat ctl pet save <file.json|-> [--target local|builtin] [--builtin-dir <dir>] [--select]
              校验并保存猫咪 JSON：默认 --target local 写入本机 pets/<id>.json（支持 --select 立即热重载）；
              --target builtin 写入项目默认目录 Resources/pets/<id>.json（需重新运行 ./build.sh 后生效）

          CoolCat ctl pet select <id>
              切换到指定猫咪（PetSpec id 或经典猫 classicBlack/siamese/shorthair/orangeWhite）

          CoolCat ctl pet delete <id>
              删除自定义猫咪 JSON

          CoolCat ctl appearance [--name <str>] [--accessory <acc>] [--eye <theme>]
                                 [--keyboard <theme>] [--scale <0.5..2.0>] [--pet <id>] [--coat <theme>]
              修改小猫名字、装扮、瞳色、键盘配色、缩放或切换猫咪
        """
        print(text)
    }
}
