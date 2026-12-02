import AppKit

// tests/windows-core 的 Swift 那一半（小本本、客人猫的互动特效、打架烟尘）：按 visit-art-scenarios.txt 画成 2 倍 PNG，
// C++ 那边用 NotebookArt / VisitorEffectArt / FightArt 画同样的场景，两边逐像素比（VisitArtScenes.hpp）。
//   · kind=notebook：小本本整本，放进真窗口（不显示）的翻转视图里 cacheDisplay（和 NotebookWindow 一样：阴影往下、按点算）
//   · kind=effect：RoamView 的 drawEffects(front: false) → drawWalker → drawEffects(front: true)，190×190
//   · kind=brawl / tension / settling：FightArt 的扭打烟尘、对峙闪电、散场尘团，360×320
// 小本本的手写体：check-windows-core.sh 编 golden 时把 NotebookArt.hand() 换成系统字体（Windows 上也只有系统字体），
// 两边字的度量才一样；其余一行不改。

/// 测试里的「现在」：两边一样（小本本上的日期、日记的时刻按本地时区算，两边同一台机器）
let visitArtNow = Date(timeIntervalSince1970: 1_796_100_000)

/// 和 C++ 那边一样的两只打架猫
let visitArtFighters = (
    FightArt.Fighter(fur: NSColor(calibratedRed: 0.96, green: 0.66, blue: 0.32, alpha: 1),
                     dark: NSColor(calibratedRed: 0.62, green: 0.36, blue: 0.16, alpha: 1),
                     eye: NSColor(calibratedRed: 0.95, green: 0.72, blue: 0.2, alpha: 1)),
    FightArt.Fighter(fur: NSColor(calibratedRed: 0.42, green: 0.44, blue: 0.48, alpha: 1),
                     dark: NSColor(calibratedRed: 0.2, green: 0.21, blue: 0.24, alpha: 1),
                     eye: NSColor(calibratedRed: 0.45, green: 0.85, blue: 0.4, alpha: 1))
)

/// NotebookWindow.swift 里 private 的样本数据（samplePage / emptyPage），照抄一份、「现在」用固定的时刻
func visitArtSampleCat(_ name: String, petID: String, accessory: CatAccessory) -> CatProfile {
    let pet = PetLibrary.shared.pet(id: petID)
    return CatProfile(name: name, breed: pet?.name ?? "", coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                      eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id, accessory: accessory.rawValue)
}

let visitArtHost = CatProfile(name: "团子", breed: "暹罗", coat: CatCoatTheme.siamese.rawValue,
                              eye: EyeColorTheme.siameseBlue.rawValue, petID: nil,
                              accessory: CatAccessory.none.rawValue)

func visitArtSamplePage(_ now: Date) -> NotebookPage {
    let orange = visitArtSampleCat("阿橘", petID: "orange-tabby", accessory: .scarf)
    let coal = visitArtSampleCat("煤球", petID: "tuxedo", accessory: .bell)
    let snow = visitArtSampleCat("蓝胖", petID: "british-blue", accessory: .none)
    var book = VisitNotebook()
    for _ in 0..<3 { book.guestArrived(orange, at: now.addingTimeInterval(-600)) }
    book.guestArrived(coal, at: now.addingTimeInterval(-300))
    book.guestArrived(snow, at: now)
    book.did(.hit, toGuest: "阿橘")
    book.did(.leash, toGuest: "阿橘")
    book.did(.feed, toGuest: "煤球")
    book.did(.feed, toGuest: "煤球")
    book.did(.bully, toGuest: "蓝胖")
    book.fought(won: true, guest: "阿橘")
    book.fought(won: true, guest: nil)
    book.fought(won: false, guest: nil)
    let friends = [
        VisitMemory.Friend(host: "a", name: "阿橘", grudgeMinutes: 42, fish: 0, urge: VisitMemory.grudgeWeight),
        VisitMemory.Friend(host: "b", name: "煤球", grudgeMinutes: nil, fish: 3, urge: 3.25),
        VisitMemory.Friend(host: "c", name: "大黄", grudgeMinutes: nil, fish: 1, urge: 1.75)
    ]
    let diary = [
        VisitTripRecord(date: now.addingTimeInterval(-900), host: "阿橘",
                        lines: ["👊 挨了一拳", "🪢 被拴了 2 分钟"], gotHurt: true),
        VisitTripRecord(date: now.addingTimeInterval(-3000), host: "煤球",
                        lines: ["🐟 吃了 2 条小鱼干", "🏆 和它家的猫打了一架，打赢了"], gotHurt: false)
    ]
    var looks: [String: CatProfile] = [:]
    book.recentGuests.forEach { looks[$0.name] = $0.profile }
    return NotebookPage(catName: "团子", date: now, injuries: [.bump, .limp], healMinutes: 12, friends: friends,
                        guests: book.recentGuests, fightsWon: 7, fightsLost: 3, diary: diary, looks: looks,
                        myLook: visitArtHost)
}

/// 和 NotebookWindow 里的 NotebookView 一样：翻转视图，整本画满
final class VisitArtNotebookView: NSView {
    var page: NotebookPage?
    var closeHovered = false
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) {
        guard let page, let ctx = NSGraphicsContext.current?.cgContext else { return }
        NotebookArt.draw(page, size: bounds.size, closeHovered: closeHovered, in: ctx)
    }
}

/// 视图离屏画成 2 倍 PNG
func cacheVisitArtView(_ view: NSView, to url: URL) throws {
    let size = view.bounds.size
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                                     pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
                                     bitsPerPixel: 0) else { throw NSError(domain: "golden", code: 8) }
    rep.size = size
    view.cacheDisplay(in: view.bounds, to: rep)
    guard let png = rep.representation(using: .png, properties: [:]) else { throw NSError(domain: "golden", code: 9) }
    try png.write(to: url)
}

/// 自己建一张 2 倍、y 朝下的位图画（同 walker 场景），挂上翻转的 NSGraphicsContext（emoji、文字要画出来）
func drawVisitArtBitmap(width: Int, height: Int, to url: URL, _ body: (CGContext) -> Void) throws {
    guard let ctx = CGContext(data: nil, width: width * scale, height: height * scale, bitsPerComponent: 8,
                              bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    ctx.translateBy(x: 0, y: CGFloat(height * scale))
    ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    body(ctx)
    NSGraphicsContext.restoreGraphicsState()
    guard let image = ctx.makeImage(),
          let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
    try png.write(to: url)
}

func visitArtNumber(_ values: [String: String], _ key: String, _ fallback: Double) -> CGFloat {
    CGFloat(Double(values[key] ?? "") ?? fallback)
}

func renderVisitArtScenes(_ path: String, into dir: URL) throws {
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    settings.coatTheme = .classicBlack
    settings.eyeTheme = .neonChartreuse
    settings.accessory = .none
    PetLibrary.shared.select(nil)
    var count = 0
    for (name, pairs) in try scenarios(path) {
        let values = Dictionary(pairs, uniquingKeysWith: { _, last in last })
        let url = dir.appendingPathComponent("\(name).png")
        switch values["kind"] {
        case "notebook":
            let page = values["page"] == "empty"
                ? NotebookPage(catName: "团子", date: visitArtNow, myLook: visitArtHost) : visitArtSamplePage(visitArtNow)
            let height = NotebookArt.height(for: page)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: NotebookArt.width, height: height),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            let view = VisitArtNotebookView(frame: NSRect(x: 0, y: 0, width: NotebookArt.width, height: height))
            view.page = page
            view.closeHovered = values["hover"] == "1"
            window.contentView = view
            try cacheVisitArtView(view, to: url)
            // C++ 那边要知道整本多高（量出来的高度两边要一样）
            try "\(Int(NotebookArt.width)) \(Int(height))".write(to: dir.appendingPathComponent("\(name).size"),
                                                                  atomically: true, encoding: .utf8)
        case "effect":
            let pet = PetLibrary.shared.pet(id: "orange-tabby")
            let profile = CatProfile(name: "阿橘", breed: pet?.name ?? "大橘",
                                     coat: (pet?.style.baseCoat ?? .orangeWhite).rawValue,
                                     eye: EyeColorTheme.warmAmber.rawValue, petID: pet?.id,
                                     accessory: CatAccessory.scarf.rawValue)
            let time = visitArtNumber(values, "time", 0)
            let facing = visitArtNumber(values, "facing", 1)
            var pose = CatRenderer.WalkerPose(pose: .stand, phase: 0, facing: facing, air: 0, time: time, blink: false)
            var effects: [VisitorEffect] = []
            if let raw = values["event"] ?? (values["leashed"] == "1" ? "none" : nil) {
                let reaction = VisitEvent(rawValue: raw).map {
                    VisitorReaction(event: $0, start: 0)
                }
                let leash = values["leashed"] == "1"
                    ? VisitorLeash(stake: .zero, surfaceID: 0, until: 600, unit: 1) : nil
                if let look = VisitorLook.make(reaction: reaction, leash: leash, facing: facing,
                                               now: Double(visitArtNumber(values, "moment", 0)), time: time) {
                    pose.apply(look)
                    effects = look.effects
                }
            }
            for raw in (values["effects"] ?? "").split(separator: ",") {
                switch raw {
                case "hackles": effects.append(.hackles)
                case "tear": effects.append(.tear)
                case "victory": effects.append(.victory)
                default: break
                }
            }
            pose.injuries = Set((values["injuries"] ?? "").split(separator: ",")
                .compactMap { FightInjury(rawValue: String($0)) })
            let view = RoamView(frame: NSRect(x: 0, y: 0, width: 190, height: 190))
            view.pose = pose
            view.effects = effects
            try drawVisitArtBitmap(width: walkerW, height: walkerH, to: url) { ctx in
                view.drawEffects(in: ctx, front: false)
                CatRenderer.drawing(as: profile) {
                    CatRenderer.drawWalker(in: ctx, pose: pose)
                }
                view.drawEffects(in: ctx, front: true)
            }
        case "brawl", "tension", "settling":
            let stage = FightArt.BrawlStage(center: CGPoint(x: 180, y: 170),
                                            radius: visitArtNumber(values, "radius", 92), fighters: visitArtFighters)
            try drawVisitArtBitmap(width: cellW, height: cellH, to: url) { ctx in
                switch values["kind"] {
                case "brawl":
                    let brawl = BrawlFX(seed: UInt64(values["seed"] ?? "") ?? 42,
                                        duration: visitArtNumber(values, "duration", 3))
                    FightArt.drawBrawl(brawl, time: visitArtNumber(values, "time", 0), stage: stage, in: ctx)
                case "tension":
                    FightArt.drawTension(time: visitArtNumber(values, "time", 0), from: CGPoint(x: 110, y: 150),
                                         to: CGPoint(x: 250, y: 160), in: ctx)
                default:
                    FightArt.drawSettling(progress: visitArtNumber(values, "progress", 0), stage: stage, in: ctx)
                }
            }
        default:
            print("未知的 kind：\(values["kind"] ?? "")")
            exit(2)
        }
        count += 1
    }
    print("Swift 画了 \(count) 个小本本 / 互动特效 / 打架场景")
}
