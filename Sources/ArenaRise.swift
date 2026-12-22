import AppKit
import ArcadeArt
import ImageIO

/// The bundle contains stage and transparent lettering only. Player appearance
/// comes from the same frozen cards as the fight, even for spectator replays.
final class ArenaRise {
    static let shared = ArenaRise()
    private let data: Data
    private var cache: [Int: CGImage] = [:]

    private init?() {
        guard let url = Bundle.main.url(forResource: "Rise", withExtension: "ccr"),
              let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
              bytes.withUnsafeBytes({ riseValid($0.bindMemory(to: UInt8.self).baseAddress, $0.count) != 0 })
        else { return nil }
        data = bytes
    }

    static let titles: [CGImage?] = (0..<Int(riseTitleCount)).map { i in
        guard let url = Bundle.main.url(forResource: "\(i)", withExtension: "webp", subdirectory: "ArenaTitles"),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
              image.width == riseTitleWidth, image.height == riseTitleHeight else { return nil }
        return image
    }

    static func drawTitle(_ name: String, age: Double, remaining: Double, left: Bool, unit: CGFloat, tigerFinale: Bool = false, icon: CGImage? = nil, in g: CGContext) {
        guard age > 0, remaining > 0 else { return }
        let title = riseTitle(name, age, remaining, shared == nil ? 0 : 1, left ? 1 : 0)
        let p = tigerFinale && shared != nil ? riseTigerFinaleTitle(title) : title
        g.saveGState()
        defer { g.restoreGState() }
        g.scaleBy(x: unit, y: unit)
        g.translateBy(x: p.x, y: p.y)
        g.setAlpha(p.alpha)
        if let icon {
            g.saveGState()
            g.scaleBy(x: 1, y: -1)
            g.draw(icon, in: CGRect(x: -p.width/2-38, y: -17, width: 34, height: 34))
            g.restoreGState()
        }
        if p.index >= 0, let image = titles[Int(p.index)] {
            g.scaleBy(x: 1, y: -1)
            g.interpolationQuality = .high
            g.draw(image, in: CGRect(x: -p.width/2, y: -p.height/2, width: p.width, height: p.height))
        } else {
            let ink = RisePaint(g)
            withExtendedLifetime(ink) {
                ink.labels = [name]
                ink.brush.label(ink.brush.ctx, 0, 0, 2, p.width, 35, 0x200d03, 1)
                ink.brush.label(ink.brush.ctx, 0, 0, 0, p.width, 35, 0xffda61, 1)
            }
        }
    }

    private func image(_ i: Int) -> CGImage? {
        if let hit = cache[i] { return hit }
        guard i >= 0, i < riseCount else { return nil }
        let range = data.withUnsafeBytes { raw -> Range<Int> in
            let p = raw.bindMemory(to: UInt8.self).baseAddress
            return Int(riseOffset(p, Int32(i)))..<Int(riseOffset(p, Int32(i+1)))
        }
        guard let source = CGImageSourceCreateWithData(data.subdata(in: range) as CFData, nil),
              let frame = CGImageSourceCreateImageAtIndex(source, 0, nil),
              frame.width == riseWidth, frame.height == riseHeight else { return nil }
        if cache.count >= 4 { cache.removeAll(keepingCapacity: true) }
        cache[i] = frame
        return frame
    }

    func draw(_ match: ArenaMatch, time t: Double, width: CGFloat, dodge: SiameseArena.Cue? = nil, in g: CGContext) -> Bool {
        let camera = riseCamera(t)
        guard let back = image(Int(camera.frame)) else { return false }
        let frame = CGRect(x: 0, y: 0, width: 1280, height: 720)
        func layer(_ image: CGImage) {
            g.saveGState()
            g.translateBy(x: 0, y: 720)
            g.scaleBy(x: 1, y: -1)
            g.draw(image, in: frame)
            g.restoreGState()
        }
        g.saveGState()
        defer { g.restoreGState() }
        let scale = width / 1280
        g.scaleBy(x: scale, y: scale)
        g.translateBy(x: 0, y: 176)
        g.clip(to: frame)
        if camera.opacity < 1 {
            g.setAlpha(camera.opacity)
            g.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        g.translateBy(x: camera.x, y: camera.y)
        g.scaleBy(x: camera.zoom, y: camera.zoom)
        g.translateBy(x: -640, y: -360)
        layer(back)
        // The cinematic owns the entire face-off. Use its jab instead of
        // playing the dodge invisibly underneath, including on late seeks.
        let home = match.leftCat ?? match.localCard
        let actor = dodge?.side == match.mySide ? home : match.opponent
        let tiger = ArenaLibrary.pet(actor) == VectorCatSkin.tiger.rawValue
        let step = dodge != nil && (tiger || dodge?.xiaohei == true) && t >= 9.92 && t < 10.94
        let left = step && dodge?.side == match.mySide
        fighter(match.leftCat ?? match.localCard, name: match.myName, side: -1, time: t, hideBody: left, in: g)
        fighter(match.opponent, name: match.opponent.displayName, side: 1, time: t, hideBody: step && !left, in: g)
        if step, tiger, let cue = dodge {
            // The regular combat layer is hidden during the opening shot.
            // Evaluate the actual dodge at the cinematic clock, including seeks.
            let u = (t - 10.43) / 0.51
            let at = cue.hit + u * (u < 0 ? cue.hit - cue.start : cue.end - cue.hit)
            let cameraPose = riseTigerDodge(t, u, left ? 1 : -1)
            var mat = ArenaArt.Layout(unit: cameraPose.scale, size: frame.size)
            mat.center = CGPoint(x: cameraPose.x, y: 486)
            var art = SiameseArenaArt(g: g, m: .init(cue: cue, time: at), layout: mat,
                                       facing: left ? 1 : -1, dress: SiameseDress(actor, time: at), skin: .tiger)
            art.behind()
            art.layout.center.y += cameraPose.lift
            art.fighter()
        } else if step {
            let ink = RisePaint(g)
            withExtendedLifetime(ink) {
                g.saveGState()
                g.translateBy(x: 640, y: 486)
                g.scaleBy(x: left ? 2.2 : -2.2, y: 2.2)
                let u = (t-10.43)/0.51
                g.translateBy(x: -39 * u * u, y: 0)
                xhDraw(ink.brush, Int32(XHStep), u, t-10.43, 1, 0)
                xhDraw(ink.brush, Int32(XHStep), u, t-10.43, 1, 1)
                g.restoreGState()
            }
        }
        if camera.frame >= riseFront, let overlay = image(Int(camera.frame) + riseFrames - riseFront) {
            layer(overlay)
        }
        if camera.opacity < 1 { g.endTransparencyLayer() }
        return true
    }

    private func fighter(_ card: CatProfile?, name: String, side: Int32, time t: Double, hideBody: Bool, in g: CGContext) {
        let p = riseActor(t, side)
        guard p.age >= -0.76 else { return }
        if !hideBody {
            let action: RoamPose = p.age < 0 ? .air : p.land < 1 ? .land :
                (p.tap > 0 && p.tap < 1 ? .knockTap : .stand)
            var pose = CatRenderer.WalkerPose(pose: action, poseAge: max(0, p.age), phase: t*8,
                                              facing: -CGFloat(side), air: p.air, time: t, blink: false)
            pose.tap = p.tap
            pose.landProgress = p.land
            pose.injuries = Set((card?.injuries ?? []).compactMap(FightInjury.init(rawValue:)))
            pose.santaHat = card?.siameseSanta == true
            g.saveGState()
            g.setFillColor(CatRenderer.rgb(0x090622, 0.56 * riseEase((p.age+0.41)/0.41)).cgColor)
            g.fillEllipse(in: CGRect(x: p.x-124, y: 465, width: 248, height: 44))
            g.translateBy(x: p.x, y: p.y)
            let scale = riseScale(t,VectorCatSkin.supports(ArenaLibrary.pet(card)) ? 1 : 0)
            g.scaleBy(x: scale, y: scale)
            g.translateBy(x: -CatRenderer.walkerFeet.x, y: -CatRenderer.walkerFeet.y)
            if xhPet(ArenaLibrary.pet(card) ?? "") != 0 {
                RisePaint.drawXiaohei(g, pose)
            } else {
                CatRenderer.drawing(as: card) { CatRenderer.drawWalker(in: g, pose: pose) }
            }
            g.restoreGState()
        }

        if p.age >= 0.04 {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingTail
            let text = NSAttributedString(string: name, attributes: [
                .font: NSFont.systemFont(ofSize: 30, weight: .heavy), .foregroundColor: NSColor.white.withAlphaComponent(riseEase((p.age-0.04)/0.18)),
                .paragraphStyle: style, .obliqueness: 0.15])
            text.draw(in: CGRect(x: p.tagX - 90, y: 78, width: 180, height: 40))
        }
    }
}

// The shared painter runs synchronously and never retains platform contexts.
final class RisePaint {
    let g: CGContext
    var labels: [String] = []
    init(_ context: CGContext) { g = context }

    static func drawXiaohei(_ g: CGContext, _ pose: CatRenderer.WalkerPose) {
        let ink = RisePaint(g)
        g.saveGState()
        g.translateBy(x: CatRenderer.walkerFeet.x, y: CatRenderer.walkerFeet.y)
        withExtendedLifetime(ink) {
            xhStance(ink.brush, pose.time, pose.facing, pose.pose == .air ? 1 : 0,
                     pose.crouchProgress ?? 0, pose.shake, pose.tap)
        }
        g.restoreGState()
    }

    var brush: RiseBrush {
        RiseBrush(ctx: Unmanaged.passUnretained(self).toOpaque(), polygon: { raw, pts, n, rgb, alpha in
            guard let raw, let pts, n > 2 else { return }
            let g = Unmanaged<RisePaint>.fromOpaque(raw).takeUnretainedValue().g
            g.beginPath()
            g.move(to: CGPoint(x: pts[0], y: pts[1]))
            for i in 1..<Int(n) { g.addLine(to: CGPoint(x: pts[i*2], y: pts[i*2+1])) }
            g.closePath()
            g.setFillColor(CatRenderer.rgb(Int(rgb), alpha).cgColor)
            g.fillPath()
        }, label: { raw, id, x, y, width, size, rgb, alpha in
            guard let raw else { return }
            let paint = Unmanaged<RisePaint>.fromOpaque(raw).takeUnretainedValue()
            let text = paint.labels[Int(id)]
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingTail
            let font = NSFont.systemFont(ofSize: size, weight: .heavy)
            let measured = (text as NSString).size(withAttributes: [.font: font]).width
            let fitted = size * max(0.68, min(1, width/max(1, measured)))
            let line = NSAttributedString(string: text, attributes: [
                .font: NSFont.systemFont(ofSize: fitted, weight: .heavy),
                .foregroundColor: CatRenderer.rgb(Int(rgb),alpha), .paragraphStyle: style,
                .obliqueness: id < 7 ? 0.10 : 0.0])
            line.draw(in: CGRect(x: x - width/2, y: y - line.size().height/2, width: width, height: line.size().height+2))
        })
    }
}

extension ArenaRise {
    // Same transform as the last frame of the entrance, including its 1.034 zoom.
    func live(_ match: ArenaMatch, time t: Double, width: CGFloat, skill: String?,
              plates: (ArenaArt.Plate, ArenaArt.Plate)? = nil, chain: Int32? = nil, in g: CGContext) {
        let script = match.script
        let hit = script.strikes.last { $0.time <= t }
        let round = script.round(at: t)
        let exit = t - script.awardEnd
        let beat = RiseBeat(time: t, hitAge: hit.map { t - $0.time } ?? -1,
            roundAge: round?.age ?? -1, koAge: script.isKO ? t - script.fightEnd : -1,
            resultAge: t - script.verdictEnd, exitAge: exit, heavy: hit?.heavy == true ? 1 : 0,
            skill: skill == nil ? 0 : 1, winner: match.iWon ? -1 : 1,
            rows: Int32(match.resultLines.count), combo: chain ?? (script.cloudTime(at: t) == nil ? Int32(script.strikeCount(at: t)) : 0))
        let ink = RisePaint(g)
        defer { withExtendedLifetime(ink) {} }
        g.saveGState()
        defer { g.restoreGState() }
        g.scaleBy(x: width/1280, y: width/1280)
        g.translateBy(x: 0, y: 176)
        let frame = CGRect(x: 0, y: 0, width: 1280, height: 720)
        g.clip(to: frame)
        g.translateBy(x: 640, y: 360)
        g.scaleBy(x: 1.034, y: 1.034)
        g.translateBy(x: -640, y: -360)
        func layer(_ index: Int) {
            guard let picture = image(index) else { return }
            g.saveGState()
            g.translateBy(x: 0, y: 720)
            g.scaleBy(x: 1, y: -1)
            g.draw(picture, in: frame)
            g.restoreGState()
        }
        guard let (left,right) = plates else {
            layer(Int(riseStageFrame(t - ArenaScript.faceOffEnd, exit)))
            riseLights(ink.brush, beat)
            return
        }
        guard exit < 0 else { return }
        let title = match.spectatorResult?.title ?? (match.iWon ? "你赢了！" : "你输了")
        let index = round?.index ?? 0
        let roundTitle = script.report == nil && index == 2 ? "决胜回合" : index == 5 ? "加赛" : "第 \(index+1) 回合"
        let lines = match.resultLines.map { $0.replacingOccurrences(of: "⚔️", with: "战力") }
        ink.labels = [left.name, "战力 \(left.power)", right.name, "战力 \(right.power)",
                      skill ?? "", roundTitle, title, lines[0], lines[1], lines.count > 2 ? lines[2] : "",
                      "\(beat.combo) 连击"]
        if beat.resultAge < 0 && beat.koAge < 0 {
            layer(riseHUD)
            risePlate(ink.brush,-1,left.health,left.trailing,Double(left.rage ?? 0))
            risePlate(ink.brush,1,right.health,right.trailing,Double(right.rage ?? 0))
        }
        riseTitles(ink.brush,beat)
    }
}
