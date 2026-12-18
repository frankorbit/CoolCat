import AppKit
import ArcadeArt

/// Source coordinates are those of the 3:2 artwork, expressed in logical points.
enum HomeArt {
    static func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(
            srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
    }
    static let ink = color(0x513325)
    static let cream = color(0xfffae9)
    static let accent = color(0xffcb54)
    static let teal = color(0x176660)
    private static func image(_ name: String) -> NSImage? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("Home/\(name).png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }
    static let town = image("Town")
    static let room = image("LivingRoom")
    static let houses = image("Houses")
    static let sea = image("Sea")
    static let sprites = image("Sprites")
    // The desktop tank draws several tiny fish per frame. Decode each tile
    // once rather than repeatedly resampling the full nine-tile source image.
    private static let tankFish: [CGImage] = {
        guard let atlas = sprites?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let side = atlas.width / 3
        var tiles: [CGImage] = []
        for i in 0..<6 {
            let crop = CGRect(x: i % 3 * side, y: i / 3 * side, width: side, height: side)
            guard let source = atlas.cropping(to: crop),
                  let bitmap = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(),
                                         bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
            bitmap.interpolationQuality = .high
            bitmap.draw(source, in: CGRect(x: 0, y: 0, width: 96, height: 96))
            guard let image = bitmap.makeImage() else { return [] }
            tiles.append(image)
        }
        return tiles
    }()
    static func sprite(_ index: Int, _ rect: NSRect, flip: Bool = false, special: Bool = false) {
        guard let sprites, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let tile = sprites.size.width / 3
        let crop = NSRect(
            x: CGFloat(index % 3) * tile, y: CGFloat(2 - index / 3) * tile, width: tile, height: tile)
        ctx.saveGState()
        ctx.interpolationQuality = .high
        if flip {
            ctx.translateBy(x: rect.midX * 2, y: 0)
            ctx.scaleBy(x: -1, y: 1)
        }
        if index < 6 && rect.width <= 40 && tankFish.indices.contains(index) {
            ctx.saveGState()
            ctx.translateBy(x: rect.minX, y: rect.maxY)
            ctx.scaleBy(x: 1, y: -1)
            ctx.draw(tankFish[index], in: CGRect(origin: .zero, size: rect.size))
            ctx.restoreGState()
        } else {
            sprites.draw(in: rect, from: crop, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        if special {
            let mark = NSRect(
                x: rect.minX + rect.width * 0.12, y: rect.midY - rect.height * 0.095,
                width: rect.width * 0.2,
                height: rect.height * 0.2)
            symbol("star.fill", mark, accent)
        }
        ctx.restoreGState()
    }
    static func symbol(_ name: String, _ rect: NSRect, _ tint: NSColor) {
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil),
            let ctx = NSGraphicsContext.current?.cgContext
        else { return }
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        let k = min(rect.width / image.size.width, rect.height / image.size.height)
        let w = image.size.width * k
        let h = image.size.height * k
        image.draw(
            in: NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h), from: .zero,
            operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        ctx.setBlendMode(.sourceIn)
        ctx.setFillColor(tint.cgColor)
        ctx.fill(rect)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
    static func round(
        _ r: NSRect, _ radius: CGFloat, _ fill: NSColor, _ shadow: Bool = false,
        _ stroke: NSColor? = nil
    ) {
        let p = NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        if shadow {
            let s = NSShadow()
            s.shadowBlurRadius = 7
            s.shadowOffset = NSSize(width: 0, height: -2)
            s.shadowColor = color(0x392310, 0.32)
            s.set()
        }
        fill.setFill()
        p.fill()
        NSGraphicsContext.restoreGraphicsState()
        if let stroke {
            stroke.setStroke()
            p.lineWidth = 1.4
            p.stroke()
        }
    }
    static func text(
        _ value: String, _ frame: NSRect, _ size: CGFloat, _ weight: NSFont.Weight = .semibold,
        _ tint: NSColor = ink, _ alignment: NSTextAlignment = .center
    ) {
        let p = NSMutableParagraphStyle()
        p.alignment = alignment
        p.lineBreakMode = .byTruncatingTail
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let s = NSAttributedString(
            string: value, attributes: [.font: font, .foregroundColor: tint, .paragraphStyle: p])
        let height = ceil(s.size().height) + 2
        s.draw(
            in: NSRect(
                x: frame.minX, y: floor(frame.midY - height / 2 + 1), width: frame.width, height: height))
    }
}

final class HomeScene: NSView {
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
    enum Mode { case room, fishing, catchCard, mouse }
    var mode = Mode.room
    var clock: () -> TimeInterval = { CACurrentMediaTime() }
    var zone = HomeProfile.Zone.shallow
    var cast: HomeCast?
    var trail = 0
    var lureSpecies = 0
    var blockedHole: Int?
    var guardHole: Int?
    var residents: [HomeProfile.Fish] = []
    var placed: Set<HomeProfile.Furniture> = []
    var featured: HomeProfile.Fish?
    var ballStart: TimeInterval?
    var petStart: TimeInterval?
    var card: NSRect?
    var paint: () -> Void = {}
    var reduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static func hole(_ i: Int) -> NSRect { NSRect(x: 54 + i * 191, y: 113, width: 170, height: 187) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        NSBezierPath(roundedRect: bounds, xRadius: 23, yRadius: 23).addClip()
        let sea = mode == .fishing || mode == .catchCard
        HomeArt.cream.setFill()
        bounds.fill()
        let backdrop = mode == .mouse ? HomeArt.houses : (sea ? HomeArt.sea : HomeArt.room)
        backdrop?.draw(
            in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
        )
        let t = reduced ? CGFloat(3) : CGFloat(clock().truncatingRemainder(dividingBy: 3600))
        if sea { lagoon(ctx, t) } else if mode == .mouse { mouse(ctx, t) } else { room(ctx, t) }
        if let card {
            if mode != .catchCard {
                HomeArt.color(0x352011, 0.23).setFill()
                bounds.fill()
            }
            let skin = ArcadeView.skin(Int32(CatSettings.shared.shortcutTheme))
            ccMarketTile(skin,Int32(card.minX),Int32(card.minY),Int32(card.width),Int32(card.height),0,0,0)
            let c = ccMarketColors(skin.theme)
            for x in [card.minX+23,card.maxX-23] {
                ccMarketStar(skin,Int32(x),Int32(card.minY+24),7,c.awning)
            }
        }
        paint()
    }

    var play = RoomPlay()
    var hover: String?
    var onStep: () -> Void = {}
    func advance() {
        play.advance(
            now: clock(), reduced: reduced, cushion: placed.contains(.cushion), pet: petStart != nil)
        onStep()
        needsDisplay = true
    }

    private func room(_ ctx: CGContext, _ t: CGFloat) {
        let cushion = placed.contains(.cushion)
        let isResting = cushion && (play.pose == .curl || reduced || (play.age == 0 && !play.dragging))
        let watching = !residents.isEmpty
        let star = play.star
        let floating = play.age
        for i in 0..<26 {
            let a = CGFloat(i) * 4.5
            let x = 225 + CGFloat(i * 37 % 181) + sin(t * 0.44 + a) * 12
            let y = 288 - (t * 7 + a * 14).truncatingRemainder(dividingBy: 137)
            ctx.setFillColor(HomeArt.color(0xfff7d3, 0.45 + 0.3 * cos(t + a)).cgColor)
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: 1.6, height: 1.6))
        }
        if placed.contains(.tunnel) { HomeArt.sprite(8, CGRect(x: 45, y: 245, width: 103, height: 97)) }
        if (hover == "打开纸箱" || play.visit == .mouse) && card == nil {
            let x: CGFloat = placed.contains(.tunnel) ? 98 : 112
            let emerge = min(1, play.visitAge * 2, max(0, 6 - play.visitAge) * 2)
            let out = hover == "打开纸箱" ? 1 : emerge
            HomeArt.sprite(7, CGRect(x: x - 14 + out * 8, y: 309 - out * 14 + sin(t * 4) * 1.5, width: 30, height: 30))
        }
        if cushion { HomeArt.sprite(6, CGRect(x: 261, y: 281, width: 114, height: 82)) }
        if card == nil {
            ctx.move(to: CGPoint(x: 404, y: 69))
            ctx.addQuadCurve(to: star, control: CGPoint(x: 404 + (star.x - 404) * 0.37, y: 69 + (star.y - 69) * 0.7))
            ctx.setStrokeColor(HomeArt.color(0x885125, 0.78).cgColor)
            ctx.setLineWidth(1.05)
            ctx.strokePath()
        }
        guard card == nil else { return }
        if play.visit == .butterfly {
            let p = play.butterfly
            HomeSky.glow(ctx, p.x, p.y, 18, 0xffda65, 0.68)
            ctx.saveGState()
            ctx.translateBy(x: p.x, y: p.y)
            ctx.rotate(by: sin(t * 4) * 0.46)
            for direction: CGFloat in [-1, 1] {
                let w = 4 + abs(sin(t * 12)) * 6
                ctx.setFillColor(HomeArt.color(0xee7433).cgColor)
                ctx.setStrokeColor(HomeArt.ink.cgColor)
                ctx.setLineWidth(1.2)
                let wing = CGRect(x: direction < 0 ? -w : 0, y: -7, width: w, height: 11)
                ctx.fillEllipse(in: wing)
                ctx.strokeEllipse(in: wing)
                ctx.fillEllipse(in: CGRect(x: direction < 0 ? -6 : 0, y: 2, width: 6, height: 6))
            }
            ctx.restoreGState()
        }
        let petTime = clock() - (petStart ?? -.infinity)
        let petting = petTime < 1.3
        let pose = CatRenderer.WalkerPose(
            pose: isResting ? .curl : play.pose, phase: play.stride, facing: play.facing,
            air: play.progress,
            time: t, blink: petting || (!reduced && floating.truncatingRemainder(dividingBy: 5) > 4.85),
            curl: watching ? 0 : 0.92, asleep: isResting && !watching && !petting,
            hunting: play.visit != nil || watching || play.chasing || hover == "逗猫星",
            tap: play.progress, crouchProgress: play.pose == .crouch ? play.progress : nil,
            landProgress: play.pose == .land ? play.progress : nil, petting: petting ? 0.8 : 0)
        let foot: CGFloat = 326 - (cushion ? 10 * max(0, 1 - abs(play.catX - 318) / 82) : 0)
        let width = 78 - play.jump * 0.52
        ctx.setFillColor(HomeArt.color(0x281434, 0.38 - play.jump * 0.002).cgColor)
        ctx.fillEllipse(in: CGRect(x: play.catX - width / 2, y: foot - 6, width: width, height: 13))
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 8, color: HomeArt.color(0xffc472, 0.62).cgColor)
        NotebookArt.drawCat(
            pose, profile: nil, feet: CGPoint(x: play.catX, y: foot - play.jump), scale: 0.69, in: ctx)
        ctx.restoreGState()
        if petting {
            for i in 0..<3 {
                let u = reduced ? 0.4 : petTime - Double(i) * 0.18
                if u < 0 || u > 1 { continue }
                HomeArt.symbol(
                    "heart.fill",
                    NSRect(x: play.catX - 38 + CGFloat(i) * 31, y: 226 - u * 40, width: 16, height: 16),
                    HomeArt.color(0xff7794, 1 - u * u))
            }
        }
        for i in 0..<8 {
            let f = (t * 0.36 + CGFloat(i) * 0.23).truncatingRemainder(dividingBy: 1)
            let w = 1.4 + f * 3
            let x = CGFloat(i % 2 == 0 ? 566 : 617) + sin(t * 3 + CGFloat(i)) * 6
            ctx.setStrokeColor(HomeArt.color(0xbeffff, 0.85 - f * 0.6).cgColor)
            ctx.setLineWidth(0.9)
            ctx.strokeEllipse(in: CGRect(x: x, y: 207 - f * 37, width: w, height: w))
        }
        for (i, item) in residents.enumerated() {
            let u = t * 1.06 + CGFloat(i) * 2.1
            let wide = residents.count > 3
            let w: CGFloat = wide ? 17 : residents.count == 1 ? 31 : 22
            let y: CGFloat = wide ? 177 + CGFloat(i % 3) * 14 : residents.count == 1 ? 191 : 178 + CGFloat(i) * 13
            let x: CGFloat = wide ? (i < 3 ? 575 : 608) + sin(u)*7 : 591 + sin(u) * 24
            HomeArt.sprite(
                item.species, NSRect(x: x - w / 2, y: y + cos(2 * u) * 3 - w / 2, width: w, height: w),
                flip: cos(u) < 0, special: item.special)
        }
        if let start = ballStart, clock() - start < 4 {
            let u = CGFloat(clock() - start)
            let x = 222 + (reduced ? 0 : cos(u * 4) * 33)
            let y = 329 - (reduced ? 0 : abs(sin(u * 6)) * 24 * exp(-u))
            HomeArt.round(NSRect(x: x, y: y, width: 21, height: 20), 10, HomeArt.cream, true)
            HomeArt.symbol(
                "scribble", NSRect(x: x + 3, y: y + 3, width: 15, height: 15), HomeArt.color(0xbba997))
        }
        if let b = play.burst {
            let u = (clock() - b.time) / 0.72
            if u >= 0 && u < 1 {
                for i in 0..<14 {
                    let a = CGFloat(i) * 2.4
                    let radius = CGFloat(54 + 3 * i) * u
                    HomeSky.star(
                        ctx, b.point.x + cos(a) * radius, b.point.y + sin(a) * radius + u * u * 48, 5 * (1 - u),
                        i % 2 == 0 ? HomeArt.accent : HomeArt.cream)
                }
            }
        }
        let lit = hover == "逗猫星" || play.dragging
        HomeSky.glow(ctx, star.x, star.y, lit ? 28 : 19, 0xffb935, 0.79)
        ctx.saveGState()
        ctx.translateBy(x: star.x, y: star.y)
        ctx.rotate(by: (404 - star.x) / 290)
        HomeSky.star(ctx, 0, 0, lit ? 15 : 12, HomeArt.color(0xffb234), points: 5)
        HomeSky.star(ctx, 0, -1, lit ? 12 : 9, HomeArt.color(0xffed91), points: 5)
        HomeSky.star(ctx, -3, -4, 4, .white)
        ctx.restoreGState()
    }
    private func lagoon(_ ctx: CGContext, _ t: CGFloat) {
        if zone == .night {
            ctx.saveGState()
            // Follow the timber silhouette so the pier stays in front of the far shore.
            ctx.move(to: .zero)
            for p in [
                CGPoint(x: 660, y: 0), CGPoint(x: 660, y: 119), CGPoint(x: 151, y: 116),
                CGPoint(x: 151, y: 103), CGPoint(x: 146, y: 102), CGPoint(x: 146, y: 80),
                CGPoint(x: 138, y: 77), CGPoint(x: 125, y: 80), CGPoint(x: 125, y: 98),
                CGPoint(x: 56, y: 90), CGPoint(x: 56, y: 57), CGPoint(x: 44, y: 54),
                CGPoint(x: 29, y: 56), CGPoint(x: 29, y: 89), CGPoint(x: 0, y: 86),
            ] {
                ctx.addLine(to: p)
            }
            ctx.closePath()
            ctx.clip()
            HomeSky.harbor(ctx, time: t)
            ctx.restoreGState()
        }
        HomeArt.color(0x0b2760, 0.11).setFill()
        bounds.fill()
        if zone != .shallow {
            HomeArt.color(zone == .night ? 0x19164b : 0x134888, zone == .night ? 0.62 : 0.33).setFill()
            bounds.fill()
        }
        if zone == .night {
            HomeArt.symbol("moon.stars.fill", NSRect(x: 395, y: 63, width: 33, height: 33), HomeArt.cream)
        }
        for i in 0..<65 {
            let a = CGFloat(i) * 1.73
            let x = CGFloat(i * 143 % 655) + cos(a + t) * 6
            let y = 121 + CGFloat(i * i % 163) + sin(a + t * 1.3) * 3
            let w = CGFloat(3 + i % 13)
            HomeArt.round(
                CGRect(x: x, y: y, width: w, height: 1.4), 0.7,
                HomeArt.color(0xaafaff, 0.35 + 0.3 * cos(a + t * 2)))
        }
        if mode == .catchCard, let item = featured {
            HomeArt.round(
                NSRect(x: 245, y: 76, width: 170, height: 170), 85, HomeArt.cream, true, HomeArt.accent)
            HomeArt.sprite(
                item.species, NSRect(x: 267, y: 96, width: 126, height: 126), special: item.special)
            return
        }
        let pose = CatRenderer.WalkerPose(
            pose: cast?.phase == .reeling ? .crouch : .sit, phase: 0, facing: 1, air: 0, time: t, blink: false,
            hunting: true)
        NotebookArt.drawCat(pose, profile: nil, feet: CGPoint(x: 106, y: 102), scale: 0.58, in: ctx)
        if let cast { fishingLine(ctx, cast, t) }
    }
    private func fishingLine(_ c: CGContext, _ cast: HomeCast, _ t: CGFloat) {
        let reeling = cast.phase == .reeling
        let bite = cast.phase == .bite
        let tap = cast.phase == .nibble
        let lost = cast.phase == .escaped
        let color = bite ? HomeArt.accent : HomeArt.color(0x76f1d1)
        let pull = reduced ? 0 : cast.progress
        let splash = bite || (reeling && pull < 0.25)
        let waterX = 330.0
        let x = waterX - 166 * pull * pull
        let bob = tap ? 149.0 : 139 + 2 * sin(t * 3)
        let y = bite || reeling ? 169 - 85 * pull - 26 * sin(.pi * pull) : bob
        let tip = CGPoint(x: 315 - 126 * pull, y: 60 - 3 * pull)
        c.setLineCap(.round)
        c.move(to: CGPoint(x: 113, y: 95))
        c.addQuadCurve(to: tip, control: CGPoint(x: 202 - 45 * pull, y: 49 + 5 * pull))
        c.setStrokeColor(HomeArt.ink.cgColor)
        c.setLineWidth(4)
        c.strokePath()
        c.move(to: CGPoint(x: 113, y: 94))
        c.addQuadCurve(to: tip, control: CGPoint(x: 202 - 45 * pull, y: 48 + 5 * pull))
        c.setStrokeColor(HomeArt.accent.cgColor)
        c.setLineWidth(2)
        c.strokePath()
        if !lost {
            // Swim in, mouth the bait, retreat, then come back for the real bite.
            // The line ends at the bait until the hook sets, then follows the fish's mouth.
            let w: CGFloat = reeling || bite ? 54 : 45
            let angle = (0.19 + pull * 0.55) * cast.side
            let timeToBite = max(0, cast.biteAt - cast.start - cast.elapsed)
            let first = cast.nibbles.first ?? 0
            let before = max(0, first - cast.elapsed)
            var gap = min(174, before * 114)
            if let tapTime = cast.nibbles.last(where: { $0 <= cast.elapsed }) {
                let end = cast.nibbles.first(where: { $0 > tapTime }) ?? (cast.biteAt - cast.start)
                let range = max(0.1, end - tapTime - 0.35)
                let f = min(1, max(0, (cast.elapsed - tapTime - 0.35) / range))
                gap = 48 * sin(f * .pi)
            }
            let fishY = reeling ? y + 35 : 204 + cos(t * 4) * 4
            let mouth = w * 0.41 * cast.side
            let offset = reduced ? (tap || bite || reeling ? 0.0 : 48.0) : (timeToBite > 0 ? gap : 0)
            let fishX = x + mouth * cos(angle) + offset * cast.side
            let hook = CGPoint(x: fishX - mouth * cos(angle), y: fishY - mouth * sin(angle))
            let bait = (bite || reeling || tap) ? hook : CGPoint(x: x, y: 200)
            c.move(to: tip)
            c.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: (tip.x + x) / 2 + 5, y: (tip.y + y) / 2))
            c.addLine(to: bait)
            if !reeling && !bite {
                c.setFillColor(HomeArt.accent.cgColor)
                c.fillEllipse(in: CGRect(x: bait.x - 3, y: bait.y - 3, width: 6, height: 6))
            }
            c.setStrokeColor(HomeArt.cream.withAlphaComponent(0.85).cgColor)
            c.setLineWidth(1.2)
            c.strokePath()

            c.saveGState()
            c.translateBy(x: fishX, y: fishY)
            c.rotate(by: angle)
            c.setAlpha(reeling || bite ? 1 : 0.58)
            HomeArt.sprite(lureSpecies, CGRect(x: -w / 2, y: -w / 2, width: w, height: w), flip: cast.side > 0)
            c.restoreGState()
            HomeArt.round(CGRect(x: x - 6, y: y - 13, width: 12, height: 23), 6, HomeArt.cream, true)
            HomeArt.round(CGRect(x: x - 6, y: y - 14, width: 12, height: 12), 5, HomeArt.color(0xe3492a))
            if bite {
                HomeSky.glow(c, x, 110, 36, 0xffbc18, 0.85)
                HomeArt.round(CGRect(x: x - 14, y: 92, width: 28, height: 31), 14, HomeArt.accent, true)
                HomeArt.text("!", CGRect(x: x - 12, y: 91, width: 24, height: 32), 21, .heavy)
            }
        } else {
            let u = min(1, cast.phaseTime / 0.88)
            if !reduced && u < 1 {
                c.saveGState()
                c.setAlpha(1 - u)
                HomeArt.sprite(
                    lureSpecies,
                    CGRect(x: x - 43 + cast.side * (20 + u * 225), y: 125 + u * 115, width: 52, height: 52),
                    flip: cast.side < 0)
                c.restoreGState()
            }
        }
        for i in 0..<3 {
            let u = (t * (splash ? 1.9 : 0.75) + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
            let r: CGFloat = splash ? 62 : (tap ? 42 : 30)
            c.setStrokeColor(HomeArt.cream.withAlphaComponent(1 - u).cgColor)
            c.setLineWidth(splash ? 2 : 1)
            c.strokeEllipse(in: CGRect(x: waterX - u * r, y: 148 - u * r * 0.2, width: u * r * 2, height: u * r * 0.4))
        }
        if splash {
            for i in 0..<11 {
                let u = (t * 1.94 + CGFloat(i) * 0.17).truncatingRemainder(dividingBy: 1)
                let a = CGFloat(i - 5)
                c.setFillColor(HomeArt.cream.withAlphaComponent(1 - u).cgColor)
                c.fillEllipse(
                    in: CGRect(x: waterX + u * a * 13, y: 148 - 4 * u * (1 - u) * (25 + sin(a) * 17), width: 3, height: 5))
            }
        }
        let hint: String
        switch cast.phase {
        case .waiting: hint = "等浮漂沉下去…"
        case .nibble: hint = "浮漂动了，鱼在试饵"
        case .bite: hint = "咬钩了！点水面或按空格提竿"
        case .reeling: hint = "小猫在收线…"
        case .escaped: hint = "鱼溜走了，再试一次吧"
        case .landed: hint = "鱼已上岸"
        }
        let r = CGRect(x: 196, y: 315, width: 268, height: 39)
        HomeArt.round(r, 19, HomeArt.color(0x0a2539, 0.92), true, color.withAlphaComponent(0.68))
        HomeArt.text(hint, r, 15, .bold, bite ? color : HomeArt.cream)
    }
    private func mouse(_ ctx: CGContext, _ t: CGFloat) {
        HomeArt.color(0x121448, 0.44).setFill()
        bounds.fill()
        for i in 0..<3 {
            HomeSky.glow(ctx, Self.hole(i).midX, 238, 106, 0xff9f32, 0.38 + sin(t * 2 + CGFloat(i)) * 0.08)
        }
        if let blockedHole {
            let x = Self.hole(blockedHole).midX
            HomeArt.round(NSRect(x: x - 39, y: 202, width: 78, height: 78), 39, HomeArt.cream, true)
            HomeArt.symbol(
                "scribble", NSRect(x: x - 24, y: 216, width: 48, height: 48), HomeArt.color(0xb69768))
        }
        let x = Self.hole(trail).midX
        for j in 0..<3 {
            let mark = NSRect(
                x: x - 14 + CGFloat(j % 2) * 16, y: 297 + CGFloat(j) * 20, width: 19, height: 19)
            let phase = (t * 2.5 + CGFloat(j)).truncatingRemainder(dividingBy: 3)
            HomeArt.symbol("pawprint.fill", mark, HomeArt.cream.withAlphaComponent(reduced ? 1 : 1 - 0.19 * phase))
        }
        if let guardHole {
            let center = Self.hole(guardHole).midX
            let offset: CGFloat = guardHole == 2 ? -55 : 55
            let pose = CatRenderer.WalkerPose(
                pose: .sit, phase: 0, facing: offset < 0 ? 1 : -1, air: 0, time: t, blink: false,
                hunting: true)
            NotebookArt.drawCat(
                pose, profile: nil, feet: CGPoint(x: center + offset, y: 305), scale: 0.78, in: ctx)
            HomeArt.sprite(7, NSRect(x: x - 35, y: 211, width: 70, height: 72))
        }
    }
}
